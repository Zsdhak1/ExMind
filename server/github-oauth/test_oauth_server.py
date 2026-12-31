import json
import os
import re
import tempfile
import threading
import time
import unittest
from http.cookies import SimpleCookie
from urllib.error import HTTPError
from urllib.parse import parse_qs, urlencode, urlparse
from urllib.request import HTTPRedirectHandler, Request, build_opener, urlopen
from http.server import ThreadingHTTPServer
from unittest import mock

from oauth_server import (
    NativeOAuthSessionStore,
    OAuthConfig,
    ReleaseCacheStore,
    ShareFileStore,
    ShareStorageFullError,
    ShareStore,
    _VerifyFailureTracker,
    build_handler_class,
)
from telemetry_store import TelemetryStore


class _NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


class OAuthServerTest(unittest.TestCase):
    def _start_server(
        self,
        *,
        client_id="cid_test",
        client_secret="csec_test",
        exchanger=None,
        share_store_dir=None,
        share_max_bytes=5 * 1024 * 1024,
        share_max_count=500,
        share_max_total_bytes=256 * 1024 * 1024,
        share_rate_limit_per_min=20,
        native_start_rate_limit_per_min=30,
        native_verify_rate_limit_per_min=30,
        allow_legacy_native_oauth=False,
        share_file_max_bytes=15 * 1024 * 1024,
        share_file_max_count=300,
        share_file_max_total_bytes=512 * 1024 * 1024,
        release_fetcher=None,
        release_cache=None,
        verify_failure_tracker=None,
    ):
        cfg = OAuthConfig(
            client_id=client_id,
            client_secret=client_secret,
            public_base_url="https://exmind.hljup.cn",
            allowed_origins=["https://exmind.hljup.cn"],
            cookie_secret=b"test-cookie-secret-1234567890",
            bind_host="127.0.0.1",
            port=0,
            secure_cookie=False,
            share_store_dir=share_store_dir,
            share_max_bytes=share_max_bytes,
            share_max_count=share_max_count,
            share_max_total_bytes=share_max_total_bytes,
            share_rate_limit_per_min=share_rate_limit_per_min,
            native_start_rate_limit_per_min=native_start_rate_limit_per_min,
            native_verify_rate_limit_per_min=native_verify_rate_limit_per_min,
            allow_legacy_native_oauth=allow_legacy_native_oauth,
            share_file_max_bytes=share_file_max_bytes,
            share_file_max_count=share_file_max_count,
            share_file_max_total_bytes=share_file_max_total_bytes,
        )
        kw = {}
        if exchanger is not None:
            kw["exchanger"] = exchanger
        if release_fetcher is not None:
            kw["release_fetcher"] = release_fetcher
        if release_cache is not None:
            kw["release_cache"] = release_cache
        if verify_failure_tracker is not None:
            kw["verify_failure_tracker"] = verify_failure_tracker
        kw["telemetry_store"] = TelemetryStore(":memory:")
        server = ThreadingHTTPServer(("127.0.0.1", 0), build_handler_class(cfg, **kw))
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        base = f"http://127.0.0.1:{server.server_port}"
        return server, base

    def _extract_verify_csrf(self, headers, html_text):
        set_cookie = headers.get("Set-Cookie", "")
        jar = SimpleCookie()
        jar.load(set_cookie)
        self.assertIn("exmind_native_verify_csrf", jar)
        csrf_cookie = (
            f"exmind_native_verify_csrf={jar['exmind_native_verify_csrf'].value}"
        )
        match = re.search(r'name="csrf_token"\s+value="([^"]+)"', html_text)
        self.assertIsNotNone(match)
        return csrf_cookie, match.group(1)

    def _fetch_verify_csrf(self, base, *, headers=None):
        req = Request(f"{base}/auth/github/native/verify", headers=headers or {})
        with urlopen(req) as resp:
            self.assertEqual(resp.status, 200)
            self.assertEqual(resp.headers.get("X-Frame-Options"), "DENY")
            csp = resp.headers.get("Content-Security-Policy", "")
            self.assertIn("frame-ancestors 'none'", csp)
            self.assertIn("form-action 'self' https://github.com", csp)
            html_text = resp.read().decode("utf-8")
            resp_headers = resp.headers
        return self._extract_verify_csrf(resp_headers, html_text)

    def test_health_unconfigured(self):
        server, base = self._start_server(client_id="", client_secret="")
        try:
            with urlopen(f"{base}/auth/github/health") as resp:
                data = json.loads(resp.read().decode("utf-8"))
            self.assertTrue(data["ok"])
            self.assertFalse(data["configured"])
            self.assertEqual(
                data["callbackUrl"], "https://exmind.hljup.cn/auth/github/callback"
            )
        finally:
            server.shutdown()
            server.server_close()

    def test_login_rejects_disallowed_origin(self):
        server, base = self._start_server()
        try:
            with self.assertRaises(HTTPError) as ctx:
                urlopen(f"{base}/auth/github/login?origin=https://evil.example.com")
            self.assertEqual(ctx.exception.code, 403)
        finally:
            server.shutdown()
            server.server_close()

    def test_login_and_callback_round_trip(self):
        captured = {}

        def fake_exchange(client_id, client_secret, code, redirect_uri):
            captured["args"] = (client_id, client_secret, code, redirect_uri)
            return {"access_token": "gho_test_token_123"}

        server, base = self._start_server(exchanger=fake_exchange)
        opener = build_opener(_NoRedirect)
        try:
            # 1. Start login
            nonce = "nonce_abc12345"
            with self.assertRaises(HTTPError) as redir_ctx:
                opener.open(
                    f"{base}/auth/github/login?origin=https://exmind.hljup.cn&nonce={nonce}"
                )
            self.assertEqual(redir_ctx.exception.code, 302)
            location = redir_ctx.exception.headers["Location"]
            parsed = urlparse(location)
            qs = parse_qs(parsed.query)
            self.assertEqual(parsed.netloc, "github.com")
            self.assertEqual(qs["client_id"], ["cid_test"])
            self.assertEqual(qs["scope"], ["repo"])
            state = qs["state"][0]

            raw_cookie = redir_ctx.exception.headers["Set-Cookie"]
            jar = SimpleCookie()
            jar.load(raw_cookie)
            cookie_header = f"exmind_oauth_state={jar['exmind_oauth_state'].value}"

            # 2. CSRF mismatch rejected
            bad_req = Request(
                f"{base}/auth/github/callback?code=temp_code&state=wrong_state",
                headers={"Cookie": cookie_header},
            )
            with self.assertRaises(HTTPError) as bad_ctx:
                urlopen(bad_req)
            self.assertEqual(bad_ctx.exception.code, 400)

            # 3. Valid callback exchanges code and emits scoped postMessage
            good_req = Request(
                f"{base}/auth/github/callback?code=temp_code_ok&state={state}",
                headers={"Cookie": cookie_header},
            )
            with urlopen(good_req) as resp:
                html_text = resp.read().decode("utf-8")
                self.assertIn("Max-Age=0", resp.headers["Set-Cookie"])
            self.assertEqual(
                captured["args"],
                (
                    "cid_test",
                    "csec_test",
                    "temp_code_ok",
                    "https://exmind.hljup.cn/auth/github/callback",
                ),
            )
            self.assertIn("gho_test_token_123", html_text)
            self.assertIn(nonce, html_text)
            self.assertIn("https://exmind.hljup.cn", html_text)
            self.assertIn("BroadcastChannel('exmind_github_oauth')", html_text)
            self.assertIn("exmind_github_oauth_result_", html_text)
            self.assertIn("window.opener.postMessage", html_text)
            self.assertIn("if (!primaryDelivered)", html_text)
            self.assertIn("window.addEventListener('pagehide', clearFallback)", html_text)
            self.assertIn("window.addEventListener('beforeunload', clearFallback)", html_text)
            self.assertNotIn("15000", html_text)
            self.assertNotIn("'*'", html_text)
        finally:
            server.shutdown()
            server.server_close()

    def test_callback_escapes_script_injection(self):
        def fake_exchange(client_id, client_secret, code, redirect_uri):
            return {"error_description": "</script><script>alert(1)</script>"}

        server, base = self._start_server(exchanger=fake_exchange)
        opener = build_opener(_NoRedirect)
        try:
            with self.assertRaises(HTTPError) as redir_ctx:
                opener.open(f"{base}/auth/github/login?nonce=safe_nonce_123")
            state = parse_qs(urlparse(redir_ctx.exception.headers["Location"]).query)["state"][0]
            jar = SimpleCookie()
            jar.load(redir_ctx.exception.headers["Set-Cookie"])
            cookie_header = f"exmind_oauth_state={jar['exmind_oauth_state'].value}"
            req = Request(
                f"{base}/auth/github/callback?code=abc&state={state}",
                headers={"Cookie": cookie_header},
            )
            with self.assertRaises(HTTPError) as ctx:
                urlopen(req)
            body = ctx.exception.read().decode("utf-8")
            self.assertNotIn("<script>alert(1)</script>", body)
            self.assertIn("\\u003c/script\\u003e", body)
        finally:
            server.shutdown()
            server.server_close()

    def test_share_cors_preflight(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            server, base = self._start_server(share_store_dir=tmpdir)
            try:
                for path in ("/api/share", "/api/share/abcDEF123"):
                    # Matching origin is reflected with Vary: Origin
                    req = Request(
                        f"{base}{path}",
                        method="OPTIONS",
                        headers={"Origin": "https://exmind.hljup.cn"},
                    )
                    with urlopen(req) as resp:
                        self.assertEqual(resp.status, 204)
                        self.assertEqual(
                            resp.headers["Access-Control-Allow-Origin"],
                            "https://exmind.hljup.cn",
                        )
                        self.assertEqual(resp.headers["Vary"], "Origin")
                        self.assertIn("POST", resp.headers["Access-Control-Allow-Methods"])
                        self.assertIn("HEAD", resp.headers["Access-Control-Allow-Methods"])
                        self.assertIn("DELETE", resp.headers["Access-Control-Allow-Methods"])
                        self.assertIn(
                            "X-Share-Delete-Token",
                            resp.headers["Access-Control-Allow-Headers"],
                        )

                    # Disallowed origin omits CORS allow headers
                    evil_req = Request(
                        f"{base}{path}",
                        method="OPTIONS",
                        headers={"Origin": "https://evil.example.com"},
                    )
                    with urlopen(evil_req) as resp:
                        self.assertEqual(resp.status, 204)
                        self.assertIsNone(resp.headers.get("Access-Control-Allow-Origin"))

                    # Absent origin (native clients) omits CORS allow headers
                    no_origin_req = Request(f"{base}{path}", method="OPTIONS")
                    with urlopen(no_origin_req) as resp:
                        self.assertEqual(resp.status, 204)
                        self.assertIsNone(resp.headers.get("Access-Control-Allow-Origin"))
            finally:
                server.shutdown()
                server.server_close()

    def test_share_create_get_and_revoke_lifecycle(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            server, base = self._start_server(share_store_dir=tmpdir)
            try:
                sample_project = {
                    "id": "proj_1",
                    "name": "测试导图",
                    "rootNodeId": "root",
                    "nodes": {
                        "root": {"id": "root", "title": "中心主题", "childrenIds": []}
                    },
                }
                body = json.dumps(
                    {"project": sample_project, "title": "测试分享", "ttlHours": 24}
                ).encode("utf-8")
                create_req = Request(
                    f"{base}/api/share",
                    data=body,
                    method="POST",
                    headers={
                        "Content-Type": "application/json",
                        "Origin": "https://exmind.hljup.cn",
                    },
                )
                with urlopen(create_req) as resp:
                    self.assertEqual(resp.status, 201)
                    self.assertEqual(
                        resp.headers["Access-Control-Allow-Origin"],
                        "https://exmind.hljup.cn",
                    )
                    self.assertEqual(resp.headers["Vary"], "Origin")
                    created = json.loads(resp.read().decode("utf-8"))

                self.assertTrue(created["ok"])
                share_id = created["shareId"]
                delete_token = created["deleteToken"]
                self.assertEqual(
                    created["shareUrl"], f"https://exmind.hljup.cn/?share={share_id}"
                )
                self.assertGreater(created["sizeBytes"], 0)

                # Confirm raw delete token is never stored on disk
                stored_path = os.path.join(tmpdir, f"{share_id}.json")
                with open(stored_path, "r", encoding="utf-8") as fh:
                    raw_disk = fh.read()
                self.assertNotIn(delete_token, raw_disk)
                self.assertIn("deleteTokenHash", raw_disk)

                # GET returns exact project without deleteTokenHash (disallowed origin gets no ACAO)
                with urlopen(
                    Request(
                        f"{base}/api/share/{share_id}",
                        headers={"Origin": "https://evil.example.com"},
                    )
                ) as resp:
                    self.assertEqual(resp.status, 200)
                    self.assertIsNone(resp.headers.get("Access-Control-Allow-Origin"))
                    fetched = json.loads(resp.read().decode("utf-8"))
                self.assertTrue(fetched["ok"])
                self.assertEqual(fetched["title"], "测试分享")
                self.assertEqual(fetched["project"], sample_project)
                self.assertNotIn("deleteTokenHash", fetched)
                self.assertNotIn("deleteToken", fetched)

                # Wrong token rejected with 403
                bad_del = Request(
                    f"{base}/api/share/{share_id}",
                    method="DELETE",
                    headers={"X-Share-Delete-Token": "wrong-token"},
                )
                with self.assertRaises(HTTPError) as bad_ctx:
                    urlopen(bad_del)
                self.assertEqual(bad_ctx.exception.code, 403)

                # Valid token deletes share (200), subsequent GET returns 404
                ok_del = Request(
                    f"{base}/api/share/{share_id}",
                    method="DELETE",
                    headers={"X-Share-Delete-Token": delete_token},
                )
                with urlopen(ok_del) as resp:
                    self.assertEqual(resp.status, 200)
                    self.assertTrue(json.loads(resp.read().decode("utf-8"))["deleted"])
                self.assertFalse(os.path.exists(stored_path))

                with self.assertRaises(HTTPError) as missing_ctx:
                    urlopen(f"{base}/api/share/{share_id}")
                self.assertEqual(missing_ctx.exception.code, 404)
            finally:
                server.shutdown()
                server.server_close()

    def test_share_expired_returns_410_and_removes_file(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            server, base = self._start_server(share_store_dir=tmpdir)
            try:
                share_id = "expired_id_123"
                stored_path = os.path.join(tmpdir, f"{share_id}.json")
                with open(stored_path, "w", encoding="utf-8") as fh:
                    json.dump(
                        {
                            "shareId": share_id,
                            "title": "过期导图",
                            "createdAt": "2020-01-01T00:00:00Z",
                            "expiresAt": "2020-01-02T00:00:00Z",
                            "expiresAtEpoch": time.time() - 10,
                            "deleteTokenHash": "deadbeef",
                            "project": {"nodes": {}},
                        },
                        fh,
                    )

                with self.assertRaises(HTTPError) as ctx:
                    urlopen(f"{base}/api/share/{share_id}")
                self.assertEqual(ctx.exception.code, 410)
                payload = json.loads(ctx.exception.read().decode("utf-8"))
                self.assertEqual(payload["error"], "expired")
                self.assertFalse(os.path.exists(stored_path))
            finally:
                server.shutdown()
                server.server_close()

    def test_share_validation_and_size_limit(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            server, base = self._start_server(
                share_store_dir=tmpdir, share_max_bytes=1024
            )
            try:
                # Path traversal & invalid IDs rejected with 400
                for bad_id in ("abc", "..%2Fsecret", "a/b/c", "bad!id!chars"):
                    with self.assertRaises(HTTPError) as ctx:
                        urlopen(f"{base}/api/share/{bad_id}")
                    self.assertEqual(ctx.exception.code, 400)

                # Missing valid ID returns 404
                with self.assertRaises(HTTPError) as missing_ctx:
                    urlopen(f"{base}/api/share/ValidMissing99")
                self.assertEqual(missing_ctx.exception.code, 404)

                # Oversized body rejected with 413
                big_body = json.dumps(
                    {"project": {"nodes": {"r": {"title": "x" * 2048}}}}
                ).encode("utf-8")
                big_req = Request(
                    f"{base}/api/share",
                    data=big_body,
                    method="POST",
                    headers={
                        "Content-Type": "application/json",
                        "Origin": "https://exmind.hljup.cn",
                    },
                )
                with self.assertRaises(HTTPError) as big_ctx:
                    urlopen(big_req)
                self.assertEqual(big_ctx.exception.code, 413)
                # Ensure allowed CORS header is also included on error responses
                self.assertEqual(
                    big_ctx.exception.headers["Access-Control-Allow-Origin"],
                    "https://exmind.hljup.cn",
                )
                self.assertEqual(big_ctx.exception.headers["Vary"], "Origin")

                # Invalid project payload rejected with 400
                bad_req = Request(
                    f"{base}/api/share",
                    data=json.dumps({"project": {"nodes": []}}).encode("utf-8"),
                    method="POST",
                    headers={"Content-Type": "application/json"},
                )
                with self.assertRaises(HTTPError) as bad_ctx:
                    urlopen(bad_req)
                self.assertEqual(bad_ctx.exception.code, 400)
            finally:
                server.shutdown()
                server.server_close()

    def test_share_delete_accepts_query_token(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            server, base = self._start_server(share_store_dir=tmpdir)
            try:
                body = json.dumps(
                    {"project": {"name": "Query Del", "nodes": {"root": {"id": "root"}}}}
                ).encode("utf-8")
                req = Request(
                    f"{base}/api/share",
                    data=body,
                    method="POST",
                    headers={"Content-Type": "application/json"},
                )
                with urlopen(req) as resp:
                    created = json.loads(resp.read().decode("utf-8"))
                del_req = Request(
                    f"{base}/api/share/{created['shareId']}?deleteToken={created['deleteToken']}",
                    method="DELETE",
                )
                with urlopen(del_req) as resp:
                    self.assertEqual(resp.status, 200)
            finally:
                server.shutdown()
                server.server_close()

    def test_native_oauth_round_trip_one_time_poll_and_no_token_leak(self):
        def fake_exchange(client_id, client_secret, code, redirect_uri):
            return {"access_token": "gho_native_android_secret_999"}

        server, base = self._start_server(exchanger=fake_exchange)
        opener = build_opener(_NoRedirect)
        try:
            # 1. Health reports nativeSupported=True and nativeV2Supported=True
            with urlopen(f"{base}/auth/github/health") as resp:
                health = json.loads(resp.read().decode("utf-8"))
            self.assertTrue(health["nativeSupported"])
            self.assertTrue(health["nativeV2Supported"])
            self.assertFalse(health["legacyNativeSupported"])

            # 2. Start native v2 session
            start_req = Request(
                f"{base}/auth/github/native/v2/start",
                data=json.dumps({"platform": "android"}).encode("utf-8"),
                method="POST",
                headers={"Content-Type": "application/json"},
            )
            with urlopen(start_req) as resp:
                self.assertEqual(resp.status, 201)
                started = json.loads(resp.read().decode("utf-8"))
            session_id = started["sessionId"]
            poll_secret = started["pollSecret"]
            user_code = started["userCode"]
            self.assertEqual(
                started["verificationUrl"],
                "https://exmind.hljup.cn/auth/github/native/verify",
            )
            self.assertNotIn("loginUrl", started)
            self.assertNotIn(session_id, started["verificationUrl"])
            self.assertRegex(user_code, r"^[0-9A-HJKMNP-TV-Z]{4}-[0-9A-HJKMNP-TV-Z]{4}$")

            # 3. Poll while pending returns pending; wrong secret rejected with 403
            bad_poll = Request(
                f"{base}/auth/github/native/poll",
                data=json.dumps(
                    {"sessionId": session_id, "pollSecret": "wrong_secret"}
                ).encode("utf-8"),
                method="POST",
                headers={"Content-Type": "application/json"},
            )
            with self.assertRaises(HTTPError) as bad_ctx:
                urlopen(bad_poll)
            self.assertEqual(bad_ctx.exception.code, 403)

            poll_body = json.dumps(
                {"sessionId": session_id, "pollSecret": poll_secret}
            ).encode("utf-8")
            with urlopen(
                Request(
                    f"{base}/auth/github/native/poll",
                    data=poll_body,
                    method="POST",
                    headers={"Content-Type": "application/json"},
                )
            ) as resp:
                pending_res = json.loads(resp.read().decode("utf-8"))
            self.assertEqual(pending_res["status"], "pending")

            # 4. Browser visits /auth/github/native/verify and submits normalized userCode
            csrf_cookie, csrf_token = self._fetch_verify_csrf(base)
            verify_req = Request(
                f"{base}/auth/github/native/verify",
                data=urlencode(
                    {
                        "csrf_token": csrf_token,
                        "user_code": f"  {user_code.replace('-', ' ').lower()}  ",
                    }
                ).encode("utf-8"),
                method="POST",
                headers={
                    "Content-Type": "application/x-www-form-urlencoded",
                    "Cookie": csrf_cookie,
                },
            )
            with self.assertRaises(HTTPError) as redir_ctx:
                opener.open(verify_req)
            self.assertEqual(redir_ctx.exception.code, 302)
            state = parse_qs(urlparse(redir_ctx.exception.headers["Location"]).query)[
                "state"
            ][0]
            jar = SimpleCookie()
            for cookie_line in redir_ctx.exception.headers.get_all("Set-Cookie") or []:
                jar.load(cookie_line)
            cookie_header = f"exmind_oauth_state={jar['exmind_oauth_state'].value}"

            # 4b. Reusing the same userCode is rejected
            csrf_cookie_2, csrf_token_2 = self._fetch_verify_csrf(base)
            reuse_req = Request(
                f"{base}/auth/github/native/verify",
                data=urlencode(
                    {"csrf_token": csrf_token_2, "user_code": user_code}
                ).encode("utf-8"),
                method="POST",
                headers={
                    "Content-Type": "application/x-www-form-urlencoded",
                    "Cookie": csrf_cookie_2,
                },
            )
            with self.assertRaises(HTTPError) as reuse_ctx:
                opener.open(reuse_req)
            self.assertEqual(reuse_ctx.exception.code, 400)

            # 5. GitHub callback redirects via exmind:// scheme WITHOUT leaking raw access token
            cb_req = Request(
                f"{base}/auth/github/callback?code=native_code_1&state={state}",
                headers={"Cookie": cookie_header},
            )
            with urlopen(cb_req) as resp:
                html_text = resp.read().decode("utf-8")
            self.assertIn(f"exmind://auth/github/callback?session={session_id}", html_text)
            self.assertNotIn("gho_native_android_secret_999", html_text)

            # 6. First poll receives token and atomically purges session
            with urlopen(
                Request(
                    f"{base}/auth/github/native/poll",
                    data=poll_body,
                    method="POST",
                    headers={"Content-Type": "application/json"},
                )
            ) as resp:
                claimed = json.loads(resp.read().decode("utf-8"))
            self.assertTrue(claimed["ok"])
            self.assertEqual(claimed["status"], "authorized")
            self.assertEqual(claimed["accessToken"], "gho_native_android_secret_999")

            # 7. Second poll returns 404 (one-time consume verified)
            with self.assertRaises(HTTPError) as replay_ctx:
                urlopen(
                    Request(
                        f"{base}/auth/github/native/poll",
                        data=poll_body,
                        method="POST",
                        headers={"Content-Type": "application/json"},
                    )
                )
            self.assertEqual(replay_ctx.exception.code, 404)
        finally:
            server.shutdown()
            server.server_close()

    def test_native_oauth_error_propagates_and_consumes_session(self):
        server, base = self._start_server()
        opener = build_opener(_NoRedirect)
        try:
            with urlopen(
                Request(
                    f"{base}/auth/github/native/v2/start",
                    data=json.dumps({"platform": "desktop"}).encode("utf-8"),
                    method="POST",
                    headers={"Content-Type": "application/json"},
                )
            ) as resp:
                started = json.loads(resp.read().decode("utf-8"))
            session_id = started["sessionId"]
            poll_secret = started["pollSecret"]
            user_code = started["userCode"]

            csrf_cookie, csrf_token = self._fetch_verify_csrf(base)
            verify_req = Request(
                f"{base}/auth/github/native/verify",
                data=urlencode(
                    {"csrf_token": csrf_token, "user_code": user_code}
                ).encode("utf-8"),
                method="POST",
                headers={
                    "Content-Type": "application/x-www-form-urlencoded",
                    "Cookie": csrf_cookie,
                },
            )
            with self.assertRaises(HTTPError) as redir_ctx:
                opener.open(verify_req)
            self.assertEqual(redir_ctx.exception.code, 302)
            state = parse_qs(urlparse(redir_ctx.exception.headers["Location"]).query)[
                "state"
            ][0]
            jar = SimpleCookie()
            for cookie_line in redir_ctx.exception.headers.get_all("Set-Cookie") or []:
                jar.load(cookie_line)
            cookie_header = f"exmind_oauth_state={jar['exmind_oauth_state'].value}"

            cb_req = Request(
                f"{base}/auth/github/callback?error=access_denied&error_description=User+denied&state={state}",
                headers={"Cookie": cookie_header},
            )
            with urlopen(cb_req) as resp:
                html_text = resp.read().decode("utf-8")
            self.assertNotIn("exmind://auth/github/callback", html_text)

            with urlopen(
                Request(
                    f"{base}/auth/github/native/poll",
                    data=json.dumps(
                        {"sessionId": session_id, "pollSecret": poll_secret}
                    ).encode("utf-8"),
                    method="POST",
                    headers={"Content-Type": "application/json"},
                )
            ) as resp:
                err_res = json.loads(resp.read().decode("utf-8"))
            self.assertFalse(err_res["ok"])
            self.assertEqual(err_res["status"], "error")
            self.assertEqual(err_res["error"], "User denied")
        finally:
            server.shutdown()
            server.server_close()

    def test_legacy_native_v1_compat_and_v2_downgrade_blocked(self):
        def fake_exchange(client_id, client_secret, code, redirect_uri):
            return {"access_token": "gho_legacy_v1_token_111"}

        server, base = self._start_server(
            exchanger=fake_exchange,
            allow_legacy_native_oauth=True,
        )
        opener = build_opener(_NoRedirect)
        try:
            # 1. Legacy v1 start returns loginUrl and works end-to-end for v1.0.1-beta.x clients
            with urlopen(
                Request(
                    f"{base}/auth/github/native/start",
                    data=json.dumps({"platform": "android"}).encode("utf-8"),
                    method="POST",
                    headers={"Content-Type": "application/json"},
                )
            ) as resp:
                self.assertEqual(resp.status, 201)
                v1 = json.loads(resp.read().decode("utf-8"))
            self.assertIn("loginUrl", v1)
            self.assertNotIn("userCode", v1)
            v1_sid = v1["sessionId"]

            with self.assertRaises(HTTPError) as redir_ctx:
                opener.open(f"{base}/auth/github/login?mode=native&session={v1_sid}")
            self.assertEqual(redir_ctx.exception.code, 302)
            state = parse_qs(urlparse(redir_ctx.exception.headers["Location"]).query)[
                "state"
            ][0]
            jar = SimpleCookie()
            for cookie_line in redir_ctx.exception.headers.get_all("Set-Cookie") or []:
                jar.load(cookie_line)
            cookie_header = f"exmind_oauth_state={jar['exmind_oauth_state'].value}"

            with urlopen(
                Request(
                    f"{base}/auth/github/callback?code=v1_code&state={state}",
                    headers={"Cookie": cookie_header},
                )
            ) as resp:
                self.assertEqual(resp.status, 200)

            with urlopen(
                Request(
                    f"{base}/auth/github/native/poll",
                    data=json.dumps(
                        {"sessionId": v1_sid, "pollSecret": v1["pollSecret"]}
                    ).encode("utf-8"),
                    method="POST",
                    headers={"Content-Type": "application/json"},
                )
            ) as resp:
                claimed = json.loads(resp.read().decode("utf-8"))
            self.assertTrue(claimed["ok"])
            self.assertEqual(claimed["status"], "authorized")
            self.assertEqual(claimed["accessToken"], "gho_legacy_v1_token_111")

            # 2. A v2 session ID MUST NOT be allowed to downgrade onto legacy /auth/github/login?mode=native
            with urlopen(
                Request(
                    f"{base}/auth/github/native/v2/start",
                    data=json.dumps({"platform": "android"}).encode("utf-8"),
                    method="POST",
                    headers={"Content-Type": "application/json"},
                )
            ) as resp:
                v2 = json.loads(resp.read().decode("utf-8"))
            v2_sid = v2["sessionId"]

            with self.assertRaises(HTTPError) as downgrade_ctx:
                opener.open(f"{base}/auth/github/login?mode=native&session={v2_sid}")
            self.assertEqual(downgrade_ctx.exception.code, 400)
            self.assertIsNone(downgrade_ctx.exception.headers.get("Location"))
            self.assertIsNone(downgrade_ctx.exception.headers.get("Set-Cookie"))
            self.assertIn(
                "/auth/github/native/verify",
                downgrade_ctx.exception.read().decode("utf-8"),
            )
        finally:
            server.shutdown()
            server.server_close()

        # 3. Disabling allow_legacy_native_oauth rejects both v1 start (410) and v1 login (400)
        server_off, base_off = self._start_server(allow_legacy_native_oauth=False)
        try:
            with self.assertRaises(HTTPError) as start_off_ctx:
                urlopen(
                    Request(
                        f"{base_off}/auth/github/native/start",
                        data=json.dumps({"platform": "android"}).encode("utf-8"),
                        method="POST",
                        headers={"Content-Type": "application/json"},
                    )
                )
            self.assertEqual(start_off_ctx.exception.code, 410)

            with self.assertRaises(HTTPError) as login_off_ctx:
                opener.open(
                    f"{base_off}/auth/github/login?mode=native&session=sess_legacy_disabled_1234"
                )
            self.assertEqual(login_off_ctx.exception.code, 400)
            self.assertIn(
                "/auth/github/native/verify",
                login_off_ctx.exception.read().decode("utf-8"),
            )
        finally:
            server_off.shutdown()
            server_off.server_close()

    def test_legacy_native_oauth_disabled_by_default_and_from_env_fails_closed(self):
        cfg_direct = OAuthConfig(
            client_id="cid_test",
            client_secret="csec_test",
            public_base_url="https://exmind.hljup.cn",
            allowed_origins=["https://exmind.hljup.cn"],
            cookie_secret=b"test-cookie-secret-1234567890",
        )
        self.assertFalse(cfg_direct.allow_legacy_native_oauth)

        base_env = {
            "GITHUB_CLIENT_ID": "cid_env",
            "GITHUB_CLIENT_SECRET": "csec_env",
            "PUBLIC_BASE_URL": "https://exmind.hljup.cn",
            "ALLOWED_ORIGINS": "https://exmind.hljup.cn",
            "COOKIE_SECRET": "env-cookie-secret-1234567890",
            "SECURE_COOKIE": "false",
            "PORT": "0",
        }

        with mock.patch.dict(os.environ, base_env, clear=True):
            cfg_default = OAuthConfig.from_env()
        self.assertFalse(cfg_default.allow_legacy_native_oauth)

        for disabled_val in ("", "   ", "0", "false", "FALSE", "no", "maybe", "on", "2"):
            with mock.patch.dict(
                os.environ,
                {**base_env, "ALLOW_LEGACY_NATIVE_OAUTH": disabled_val},
                clear=True,
            ):
                self.assertFalse(
                    OAuthConfig.from_env().allow_legacy_native_oauth,
                    f"Expected fail-closed False for ALLOW_LEGACY_NATIVE_OAUTH={disabled_val!r}",
                )

        for enabled_val in ("1", "true", "TRUE", "yes", " Yes "):
            with mock.patch.dict(
                os.environ,
                {**base_env, "ALLOW_LEGACY_NATIVE_OAUTH": enabled_val},
                clear=True,
            ):
                self.assertTrue(
                    OAuthConfig.from_env().allow_legacy_native_oauth,
                    f"Expected True for ALLOW_LEGACY_NATIVE_OAUTH={enabled_val!r}",
                )

        # Verify HTTP behavior when started from OAuthConfig.from_env() with ALLOW_LEGACY_NATIVE_OAUTH unset
        server = ThreadingHTTPServer(
            ("127.0.0.1", 0),
            build_handler_class(cfg_default, telemetry_store=TelemetryStore(":memory:")),
        )
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        base = f"http://127.0.0.1:{server.server_port}"
        opener = build_opener(_NoRedirect)
        try:
            with urlopen(f"{base}/auth/github/health") as resp:
                health = json.loads(resp.read().decode("utf-8"))
            self.assertFalse(health["legacyNativeSupported"])
            self.assertTrue(health["nativeV2Supported"])

            with self.assertRaises(HTTPError) as start_ctx:
                urlopen(
                    Request(
                        f"{base}/auth/github/native/start",
                        data=json.dumps({"platform": "android"}).encode("utf-8"),
                        method="POST",
                        headers={"Content-Type": "application/json"},
                    )
                )
            self.assertEqual(start_ctx.exception.code, 410)
            start_body = json.loads(start_ctx.exception.read().decode("utf-8"))
            self.assertFalse(start_body["ok"])
            self.assertEqual(start_body["error"], "legacy_native_disabled")

            with self.assertRaises(HTTPError) as login_ctx:
                opener.open(
                    f"{base}/auth/github/login?mode=native&session=sess_default_disabled_1234"
                )
            self.assertEqual(login_ctx.exception.code, 400)
            self.assertIsNone(login_ctx.exception.headers.get("Location"))
            self.assertIsNone(login_ctx.exception.headers.get("Set-Cookie"))
        finally:
            server.shutdown()
            server.server_close()

    def test_native_verify_csrf_per_ip_backoff_per_csrf_lockout_without_global_dos(self):
        fake_now = [1000.0]
        tracker = _VerifyFailureTracker(clock=lambda: fake_now[0])
        server, base = self._start_server(
            native_verify_rate_limit_per_min=100,
            verify_failure_tracker=tracker,
        )
        opener = build_opener(_NoRedirect)
        try:
            # Victim starts a legitimate v2 native session
            with urlopen(
                Request(
                    f"{base}/auth/github/native/v2/start",
                    data=json.dumps({"platform": "android"}).encode("utf-8"),
                    method="POST",
                    headers={
                        "Content-Type": "application/json",
                        "X-Forwarded-For": "198.51.100.7",
                    },
                )
            ) as resp:
                victim = json.loads(resp.read().decode("utf-8"))
            victim_code = victim["userCode"]

            # Missing CSRF cookie -> 403
            with self.assertRaises(HTTPError) as no_cookie_ctx:
                opener.open(
                    Request(
                        f"{base}/auth/github/native/verify",
                        data=urlencode(
                            {"csrf_token": "anything", "user_code": victim_code}
                        ).encode("utf-8"),
                        method="POST",
                        headers={
                            "Content-Type": "application/x-www-form-urlencoded",
                            "X-Forwarded-For": "203.0.113.99",
                        },
                    )
                )
            self.assertEqual(no_cookie_ctx.exception.code, 403)

            # Mismatched CSRF token -> 403
            att_cookie, att_token = self._fetch_verify_csrf(
                base, headers={"X-Forwarded-For": "203.0.113.99"}
            )
            with self.assertRaises(HTTPError) as bad_csrf_ctx:
                opener.open(
                    Request(
                        f"{base}/auth/github/native/verify",
                        data=urlencode(
                            {"csrf_token": "wrong_token", "user_code": victim_code}
                        ).encode("utf-8"),
                        method="POST",
                        headers={
                            "Content-Type": "application/x-www-form-urlencoded",
                            "Cookie": att_cookie,
                            "X-Forwarded-For": "203.0.113.99",
                        },
                    )
                )
            self.assertEqual(bad_csrf_ctx.exception.code, 403)

            # Attacker submits 3 wrong codes -> 400 each, 3rd triggers 2s IP backoff
            for idx in range(3):
                with self.assertRaises(HTTPError) as bad_ctx:
                    opener.open(
                        Request(
                            f"{base}/auth/github/native/verify",
                            data=urlencode(
                                {"csrf_token": att_token, "user_code": f"BAD0-000{idx}"}
                            ).encode("utf-8"),
                            method="POST",
                            headers={
                                "Content-Type": "application/x-www-form-urlencoded",
                                "Cookie": att_cookie,
                                "X-Forwarded-For": "203.0.113.99",
                            },
                        )
                    )
                self.assertEqual(bad_ctx.exception.code, 400)
                if idx == 2:
                    self.assertEqual(bad_ctx.exception.headers.get("Retry-After"), "2")
                att_cookie, att_token = self._extract_verify_csrf(
                    bad_ctx.exception.headers,
                    bad_ctx.exception.read().decode("utf-8"),
                )

            # Immediate 4th attempt from attacker IP is rejected by per-IP backoff (429 + Retry-After)
            with self.assertRaises(HTTPError) as backoff_ctx:
                opener.open(
                    Request(
                        f"{base}/auth/github/native/verify",
                        data=urlencode(
                            {"csrf_token": att_token, "user_code": "BAD0-0003"}
                        ).encode("utf-8"),
                        method="POST",
                        headers={
                            "Content-Type": "application/x-www-form-urlencoded",
                            "Cookie": att_cookie,
                            "X-Forwarded-For": "203.0.113.99",
                        },
                    )
                )
            self.assertEqual(backoff_ctx.exception.code, 429)
            self.assertEqual(backoff_ctx.exception.headers.get("Retry-After"), "2")
            att_cookie, att_token = self._extract_verify_csrf(
                backoff_ctx.exception.headers,
                backoff_ctx.exception.read().decode("utf-8"),
            )

            # Advance clock past backoff: 4th miss -> 400 (4s backoff), advance -> 5th miss -> 429 (CSRF session locked)
            fake_now[0] += 3.0
            with self.assertRaises(HTTPError) as fourth_ctx:
                opener.open(
                    Request(
                        f"{base}/auth/github/native/verify",
                        data=urlencode(
                            {"csrf_token": att_token, "user_code": "BAD0-0004"}
                        ).encode("utf-8"),
                        method="POST",
                        headers={
                            "Content-Type": "application/x-www-form-urlencoded",
                            "Cookie": att_cookie,
                            "X-Forwarded-For": "203.0.113.99",
                        },
                    )
                )
            self.assertEqual(fourth_ctx.exception.code, 400)
            self.assertEqual(fourth_ctx.exception.headers.get("Retry-After"), "4")
            att_cookie, att_token = self._extract_verify_csrf(
                fourth_ctx.exception.headers,
                fourth_ctx.exception.read().decode("utf-8"),
            )

            fake_now[0] += 5.0
            with self.assertRaises(HTTPError) as fifth_ctx:
                opener.open(
                    Request(
                        f"{base}/auth/github/native/verify",
                        data=urlencode(
                            {"csrf_token": att_token, "user_code": "BAD0-0005"}
                        ).encode("utf-8"),
                        method="POST",
                        headers={
                            "Content-Type": "application/x-www-form-urlencoded",
                            "Cookie": att_cookie,
                            "X-Forwarded-For": "203.0.113.99",
                        },
                    )
                )
            self.assertEqual(fifth_ctx.exception.code, 429)
            att_cookie, att_token = self._extract_verify_csrf(
                fifth_ctx.exception.headers,
                fifth_ctx.exception.read().decode("utf-8"),
            )

            # Even after IP backoff expires, the locked CSRF session stays locked (429)
            fake_now[0] += 30.0
            with self.assertRaises(HTTPError) as csrf_locked_ctx:
                opener.open(
                    Request(
                        f"{base}/auth/github/native/verify",
                        data=urlencode(
                            {"csrf_token": att_token, "user_code": victim_code}
                        ).encode("utf-8"),
                        method="POST",
                        headers={
                            "Content-Type": "application/x-www-form-urlencoded",
                            "Cookie": att_cookie,
                            "X-Forwarded-For": "203.0.113.99",
                        },
                    )
                )
            self.assertEqual(csrf_locked_ctx.exception.code, 429)

            # CRITICAL ANTI-DOS CHECK: Victim's pending session on another IP is completely unaffected!
            vic_cookie, vic_token = self._fetch_verify_csrf(
                base, headers={"X-Forwarded-For": "198.51.100.7"}
            )
            with self.assertRaises(HTTPError) as vic_redir_ctx:
                opener.open(
                    Request(
                        f"{base}/auth/github/native/verify",
                        data=urlencode(
                            {"csrf_token": vic_token, "user_code": victim_code}
                        ).encode("utf-8"),
                        method="POST",
                        headers={
                            "Content-Type": "application/x-www-form-urlencoded",
                            "Cookie": vic_cookie,
                            "X-Forwarded-For": "198.51.100.7",
                        },
                    )
                )
            self.assertEqual(vic_redir_ctx.exception.code, 302)
            self.assertIn(
                "https://github.com/login/oauth/authorize",
                vic_redir_ctx.exception.headers.get("Location", ""),
            )
        finally:
            server.shutdown()
            server.server_close()

    def test_native_verify_rate_limiting_returns_429(self):
        server, base = self._start_server(native_verify_rate_limit_per_min=2)
        opener = build_opener(_NoRedirect)
        try:
            csrf_cookie, csrf_token = self._fetch_verify_csrf(base)
            for _ in range(2):
                with self.assertRaises(HTTPError) as ctx:
                    opener.open(
                        Request(
                            f"{base}/auth/github/native/verify",
                            data=urlencode(
                                {"csrf_token": csrf_token, "user_code": "ZZZZ-ZZZZ"}
                            ).encode("utf-8"),
                            method="POST",
                            headers={
                                "Content-Type": "application/x-www-form-urlencoded",
                                "Cookie": csrf_cookie,
                            },
                        )
                    )
                self.assertEqual(ctx.exception.code, 400)

            with self.assertRaises(HTTPError) as limited_ctx:
                opener.open(
                    Request(
                        f"{base}/auth/github/native/verify",
                        data=urlencode(
                            {"csrf_token": csrf_token, "user_code": "ZZZZ-ZZZZ"}
                        ).encode("utf-8"),
                        method="POST",
                        headers={
                            "Content-Type": "application/x-www-form-urlencoded",
                            "Cookie": csrf_cookie,
                        },
                    )
                )
            self.assertEqual(limited_ctx.exception.code, 429)
        finally:
            server.shutdown()
            server.server_close()

    def test_share_quota_cap_returns_507(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            server, base = self._start_server(
                share_store_dir=tmpdir, share_max_count=1
            )
            try:
                body = json.dumps(
                    {"project": {"name": "One", "nodes": {"root": {"id": "root"}}}}
                ).encode("utf-8")
                with urlopen(
                    Request(
                        f"{base}/api/share",
                        data=body,
                        method="POST",
                        headers={
                            "Content-Type": "application/json",
                            "Origin": "https://exmind.hljup.cn",
                        },
                    )
                ) as resp:
                    self.assertEqual(resp.status, 201)
                    created = json.loads(resp.read().decode("utf-8"))

                with self.assertRaises(HTTPError) as full_ctx:
                    urlopen(
                        Request(
                            f"{base}/api/share",
                            data=body,
                            method="POST",
                            headers={
                                "Content-Type": "application/json",
                                "Origin": "https://exmind.hljup.cn",
                            },
                        )
                    )
                self.assertEqual(full_ctx.exception.code, 507)
                err_payload = json.loads(full_ctx.exception.read().decode("utf-8"))
                self.assertEqual(err_payload["error"], "storage_full")
                self.assertEqual(
                    full_ctx.exception.headers["Access-Control-Allow-Origin"],
                    "https://exmind.hljup.cn",
                )

                # Deleting frees quota immediately
                with urlopen(
                    Request(
                        f"{base}/api/share/{created['shareId']}",
                        method="DELETE",
                        headers={"X-Share-Delete-Token": created["deleteToken"]},
                    )
                ) as resp:
                    self.assertEqual(resp.status, 200)

                with urlopen(
                    Request(
                        f"{base}/api/share",
                        data=body,
                        method="POST",
                        headers={"Content-Type": "application/json"},
                    )
                ) as resp:
                    self.assertEqual(resp.status, 201)
            finally:
                server.shutdown()
                server.server_close()

        # Total-bytes quota cap also enforces 507
        with tempfile.TemporaryDirectory() as tmpdir:
            server, base = self._start_server(
                share_store_dir=tmpdir,
                share_max_count=10,
                share_max_total_bytes=400,
            )
            try:
                big_body = json.dumps(
                    {"project": {"name": "Large", "nodes": {"root": {"title": "x" * 350}}}}
                ).encode("utf-8")
                with self.assertRaises(HTTPError) as full_ctx:
                    urlopen(
                        Request(
                            f"{base}/api/share",
                            data=big_body,
                            method="POST",
                            headers={"Content-Type": "application/json"},
                        )
                    )
                self.assertEqual(full_ctx.exception.code, 507)
            finally:
                server.shutdown()
                server.server_close()

    def test_rate_limiting_returns_429(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            server, base = self._start_server(
                share_store_dir=tmpdir,
                share_rate_limit_per_min=2,
                native_start_rate_limit_per_min=2,
                allow_legacy_native_oauth=True,
            )
            try:
                share_body = json.dumps(
                    {"project": {"name": "RL", "nodes": {"root": {"id": "root"}}}}
                ).encode("utf-8")
                for spoofed_left in ("198.51.100.99", "198.51.100.77"):
                    with urlopen(
                        Request(
                            f"{base}/api/share",
                            data=share_body,
                            method="POST",
                            headers={
                                "Content-Type": "application/json",
                                "X-Forwarded-For": f"{spoofed_left}, 203.0.113.10",
                            },
                        )
                    ) as resp:
                        self.assertEqual(resp.status, 201)

                with self.assertRaises(HTTPError) as rl_ctx:
                    urlopen(
                        Request(
                            f"{base}/api/share",
                            data=share_body,
                            method="POST",
                            headers={
                                "Content-Type": "application/json",
                                "X-Forwarded-For": "203.0.113.10",
                            },
                        )
                    )
                self.assertEqual(rl_ctx.exception.code, 429)

                # Different rightmost proxy-appended IP in X-Forwarded-For has its own bucket
                with urlopen(
                    Request(
                        f"{base}/api/share",
                        data=share_body,
                        method="POST",
                        headers={
                            "Content-Type": "application/json",
                            "X-Forwarded-For": "203.0.113.10, 203.0.113.20",
                        },
                    )
                ) as resp:
                    self.assertEqual(resp.status, 201)

                # Native start endpoint rate limit
                start_body = json.dumps({"platform": "android"}).encode("utf-8")
                for _ in range(2):
                    with urlopen(
                        Request(
                            f"{base}/auth/github/native/start",
                            data=start_body,
                            method="POST",
                            headers={
                                "Content-Type": "application/json",
                                "X-Forwarded-For": "198.51.100.5",
                            },
                        )
                    ) as resp:
                        self.assertEqual(resp.status, 201)

                with self.assertRaises(HTTPError) as native_rl_ctx:
                    urlopen(
                        Request(
                            f"{base}/auth/github/native/start",
                            data=start_body,
                            method="POST",
                            headers={
                                "Content-Type": "application/json",
                                "X-Forwarded-For": "198.51.100.5",
                            },
                        )
                    )
                self.assertEqual(native_rl_ctx.exception.code, 429)
            finally:
                server.shutdown()
                server.server_close()

    def test_share_index_prune_skips_reading_files(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            expired_id = "expired_idx_1"
            active_id = "active_idx_02"
            expired_path = os.path.join(tmpdir, f"{expired_id}.json")
            active_path = os.path.join(tmpdir, f"{active_id}.json")
            now = time.time()
            with open(expired_path, "w", encoding="utf-8") as fh:
                json.dump(
                    {
                        "shareId": expired_id,
                        "expiresAtEpoch": now - 30,
                        "project": {"nodes": {}},
                    },
                    fh,
                )
            with open(active_path, "w", encoding="utf-8") as fh:
                json.dump(
                    {
                        "shareId": active_id,
                        "expiresAtEpoch": now + 3600,
                        "project": {"nodes": {}},
                    },
                    fh,
                )
            # Corrupt file is safely ignored during lazy indexing
            corrupt_path = os.path.join(tmpdir, "corrupt_idx_3.json")
            with open(corrupt_path, "w", encoding="utf-8") as fh:
                fh.write("{not valid json")

            store = ShareStore(tmpdir)
            abs_dir = os.path.abspath(tmpdir)
            # Prime index once via production _ensure_index
            store._ensure_index(abs_dir)
            self.assertIn(expired_id, store._index)
            self.assertIn(active_id, store._index)

            # Pruning must use the in-memory index without calling open() on any JSON file
            with mock.patch("builtins.open", side_effect=AssertionError("open() should not be called")):
                with store._lock:
                    expired_paths = store._collect_expired_locked(abs_dir, now, force=True)
                for path in expired_paths:
                    os.unlink(path)

            self.assertFalse(os.path.exists(expired_path))
            self.assertTrue(os.path.exists(active_path))
            self.assertNotIn(expired_id, store._index)
            self.assertIn(active_id, store._index)

    def test_rate_limiter_evicts_and_bounds_above_4096_active_keys(self):
        from oauth_server import _RateLimiter

        limiter = _RateLimiter(max_requests=10, window_seconds=60.0)
        for i in range(4200):
            self.assertTrue(limiter.allow(f"198.51.100.{i}", now=100.0))
        self.assertLessEqual(len(limiter._hits), 4096)

    def test_share_file_upload_safe_inline_and_dangerous_attachment(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            server, base = self._start_server(
                share_store_dir=tmpdir,
                share_file_max_bytes=2048,
            )
            try:
                # 1. Safe PDF -> inline + sandbox CSP
                pdf_bytes = b"%PDF-1.4\nhello exmind\n%%EOF"
                with urlopen(
                    Request(
                        f"{base}/api/share/files",
                        data=pdf_bytes,
                        method="POST",
                        headers={
                            "Content-Type": "application/octet-stream",
                            "X-File-Name": "..%2Fdocs%2Fspec.pdf",
                            "X-File-Mime": "application/pdf",
                            "Origin": "https://exmind.hljup.cn",
                        },
                    )
                ) as resp:
                    self.assertEqual(resp.status, 201)
                    created = json.loads(resp.read().decode("utf-8"))
                file_id = created["fileId"]
                delete_token = created["deleteToken"]
                self.assertEqual(created["fileName"], "spec.pdf")
                self.assertIn(f"/api/share/files/{file_id}", created["viewUrl"])

                with urlopen(f"{base}/api/share/files/{file_id}") as resp:
                    self.assertEqual(resp.status, 200)
                    self.assertEqual(resp.headers["Content-Type"], "application/pdf")
                    self.assertTrue(
                        resp.headers["Content-Disposition"].startswith("inline;")
                    )
                    self.assertEqual(
                        resp.headers["Content-Security-Policy"],
                        "default-src 'none'; sandbox",
                    )
                    self.assertEqual(resp.headers["X-Content-Type-Options"], "nosniff")
                    self.assertEqual(resp.read(), pdf_bytes)

                # 2. Force download with ?download=1
                with urlopen(f"{base}/api/share/files/{file_id}?download=1") as resp:
                    self.assertEqual(
                        resp.headers["Content-Type"], "application/octet-stream"
                    )
                    self.assertTrue(
                        resp.headers["Content-Disposition"].startswith("attachment;")
                    )

                # 3. Dangerous HTML / SVG -> forced attachment + octet-stream
                for bad_name, bad_mime, payload in [
                    ("evil.html", "text/html", b"<script>alert(1)</script>"),
                    ("xss.svg", "image/svg+xml", b"<svg onload=alert(1)></svg>"),
                ]:
                    with urlopen(
                        Request(
                            f"{base}/api/share/files",
                            data=payload,
                            method="POST",
                            headers={
                                "Content-Type": "application/octet-stream",
                                "X-File-Name": bad_name,
                                "X-File-Mime": bad_mime,
                            },
                        )
                    ) as resp:
                        bad_meta = json.loads(resp.read().decode("utf-8"))
                    with urlopen(
                        f"{base}/api/share/files/{bad_meta['fileId']}"
                    ) as resp:
                        self.assertEqual(
                            resp.headers["Content-Type"], "application/octet-stream"
                        )
                        self.assertTrue(
                            resp.headers["Content-Disposition"].startswith(
                                "attachment;"
                            )
                        )
                        self.assertEqual(resp.read(), payload)

                # 4. Oversize upload -> 413
                with self.assertRaises(HTTPError) as big_ctx:
                    urlopen(
                        Request(
                            f"{base}/api/share/files",
                            data=b"x" * 3000,
                            method="POST",
                            headers={
                                "Content-Type": "application/octet-stream",
                                "X-File-Name": "big.bin",
                            },
                        )
                    )
                self.assertEqual(big_ctx.exception.code, 413)

                # 5. Revoke wrong token -> 403, right token -> 200, then GET -> 404
                with self.assertRaises(HTTPError) as bad_tok_ctx:
                    urlopen(
                        Request(
                            f"{base}/api/share/files/{file_id}",
                            method="DELETE",
                            headers={"X-Share-Delete-Token": "wrong"},
                        )
                    )
                self.assertEqual(bad_tok_ctx.exception.code, 403)

                with urlopen(
                    Request(
                        f"{base}/api/share/files/{file_id}",
                        method="DELETE",
                        headers={"X-Share-Delete-Token": delete_token},
                    )
                ) as resp:
                    self.assertEqual(resp.status, 200)

                with self.assertRaises(HTTPError) as gone_ctx:
                    urlopen(f"{base}/api/share/files/{file_id}")
                self.assertEqual(gone_ctx.exception.code, 404)

                # 6. Expired metadata -> 410
                expired_id = "expired_file_1"
                meta_path = os.path.join(tmpdir, "files", f"{expired_id}.meta.json")
                bin_path = os.path.join(tmpdir, "files", f"{expired_id}.bin")
                os.makedirs(os.path.dirname(meta_path), exist_ok=True)
                with open(bin_path, "wb") as fh:
                    fh.write(b"old")
                with open(meta_path, "w", encoding="utf-8") as fh:
                    json.dump(
                        {
                            "fileId": expired_id,
                            "fileName": "old.txt",
                            "mimeType": "text/plain",
                            "sizeBytes": 3,
                            "expiresEpoch": time.time() - 60,
                            "deleteTokenHash": "abc",
                        },
                        fh,
                    )
                with self.assertRaises(HTTPError) as exp_ctx:
                    urlopen(f"{base}/api/share/files/{expired_id}")
                self.assertEqual(exp_ctx.exception.code, 410)
            finally:
                server.shutdown()
                server.server_close()

    def test_head_share_and_file_probes(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            server, base = self._start_server(share_store_dir=tmpdir)
            try:
                # 1. Create a share snapshot and verify HEAD 200 (empty body, positive Content-Length, CORS)
                sample_project = {
                    "id": "proj_head",
                    "name": "探测导图",
                    "rootNodeId": "root",
                    "nodes": {
                        "root": {"id": "root", "title": "根节点", "childrenIds": []}
                    },
                }
                with urlopen(
                    Request(
                        f"{base}/api/share",
                        data=json.dumps(
                            {"project": sample_project, "title": "探测导图", "ttlHours": 24}
                        ).encode("utf-8"),
                        method="POST",
                        headers={"Content-Type": "application/json"},
                    )
                ) as resp:
                    created_share = json.loads(resp.read().decode("utf-8"))
                share_id = created_share["shareId"]

                with urlopen(
                    Request(
                        f"{base}/api/share/{share_id}",
                        method="HEAD",
                        headers={"Origin": "https://exmind.hljup.cn"},
                    )
                ) as resp:
                    self.assertEqual(resp.status, 200)
                    self.assertGreater(int(resp.headers["Content-Length"]), 0)
                    self.assertEqual(
                        resp.headers["Access-Control-Allow-Origin"],
                        "https://exmind.hljup.cn",
                    )
                    self.assertEqual(resp.read(), b"")

                # Missing share -> HEAD 404
                with self.assertRaises(HTTPError) as miss_share_ctx:
                    urlopen(Request(f"{base}/api/share/missing_id_123", method="HEAD"))
                self.assertEqual(miss_share_ctx.exception.code, 404)

                # Expired share -> HEAD 410 and unlinks file
                exp_share_id = "exp_head_share"
                exp_share_path = os.path.join(tmpdir, f"{exp_share_id}.json")
                with open(exp_share_path, "w", encoding="utf-8") as fh:
                    json.dump(
                        {
                            "shareId": exp_share_id,
                            "title": "过期",
                            "expiresAtEpoch": time.time() - 5,
                            "deleteTokenHash": "abc",
                            "project": {"nodes": {}},
                        },
                        fh,
                    )
                with self.assertRaises(HTTPError) as exp_share_ctx:
                    urlopen(Request(f"{base}/api/share/{exp_share_id}", method="HEAD"))
                self.assertEqual(exp_share_ctx.exception.code, 410)
                self.assertFalse(os.path.exists(exp_share_path))

                # 2. Upload a temp file and verify HEAD 200 / 404 / 410
                file_bytes = b"%PDF-1.4\nhello world\n"
                with urlopen(
                    Request(
                        f"{base}/api/share/files",
                        data=file_bytes,
                        method="POST",
                        headers={
                            "Content-Type": "application/octet-stream",
                            "X-File-Name": "probe.pdf",
                            "X-File-Mime": "application/pdf",
                        },
                    )
                ) as resp:
                    created_file = json.loads(resp.read().decode("utf-8"))
                file_id = created_file["fileId"]

                with urlopen(
                    Request(
                        f"{base}/api/share/files/{file_id}",
                        method="HEAD",
                        headers={"Origin": "https://exmind.hljup.cn"},
                    )
                ) as resp:
                    self.assertEqual(resp.status, 200)
                    self.assertEqual(resp.headers["Content-Type"], "application/pdf")
                    self.assertEqual(int(resp.headers["Content-Length"]), len(file_bytes))
                    self.assertEqual(
                        resp.headers["Access-Control-Allow-Origin"],
                        "https://exmind.hljup.cn",
                    )
                    self.assertEqual(resp.read(), b"")

                with self.assertRaises(HTTPError) as miss_file_ctx:
                    urlopen(
                        Request(f"{base}/api/share/files/missing_file_1", method="HEAD")
                    )
                self.assertEqual(miss_file_ctx.exception.code, 404)

                exp_file_id = "exp_head_file1"
                meta_path = os.path.join(tmpdir, "files", f"{exp_file_id}.meta.json")
                bin_path = os.path.join(tmpdir, "files", f"{exp_file_id}.bin")
                os.makedirs(os.path.dirname(meta_path), exist_ok=True)
                with open(bin_path, "wb") as fh:
                    fh.write(b"old-data")
                with open(meta_path, "w", encoding="utf-8") as fh:
                    json.dump(
                        {
                            "fileId": exp_file_id,
                            "fileName": "old.pdf",
                            "mimeType": "application/pdf",
                            "sizeBytes": 8,
                            "expiresEpoch": time.time() - 5,
                            "deleteTokenHash": "abc",
                        },
                        fh,
                    )
                with self.assertRaises(HTTPError) as exp_file_ctx:
                    urlopen(
                        Request(f"{base}/api/share/files/{exp_file_id}", method="HEAD")
                    )
                self.assertEqual(exp_file_ctx.exception.code, 410)
                self.assertFalse(os.path.exists(meta_path))
                self.assertFalse(os.path.exists(bin_path))
            finally:
                server.shutdown()
                server.server_close()

    def test_release_cache_proxy_hit_304_stale_and_latest(self):
        fake_now = [100.0]
        calls = []
        mode = {"status": 200, "releases": [
            {
                "tag_name": "v1.0.1-beta.8",
                "name": "ExMind v1.0.1-beta.8",
                "body": "beta notes",
                "published_at": "2026-12-27T13:20:00Z",
                "html_url": "https://github.com/Zsdhak1/ExMind/releases/tag/v1.0.1-beta.8",
                "prerelease": True,
                "draft": False,
                "assets": [
                    {
                        "name": "ExMind-v1.0.1-beta.8-windows-x64.zip",
                        "browser_download_url": "https://github.com/Zsdhak1/ExMind/releases/download/v1.0.1-beta.8/ExMind-v1.0.1-beta.8-windows-x64.zip",
                        "size": 22000000,
                        "digest": "sha256:abc123",
                        "uploader": {"login": "should-be-trimmed"},
                    }
                ],
            }
        ], "etag": '"up_etag_1"'}

        def fake_fetcher(repo, etag, token):
            calls.append((repo, etag))
            if mode["status"] == 304:
                return 304, None, mode["etag"]
            if mode["status"] == 200:
                return 200, mode["releases"], mode["etag"]
            return mode["status"], None, None

        cache = ReleaseCacheStore(
            "Zsdhak1/ExMind",
            ttl_seconds=180,
            fetcher=fake_fetcher,
            clock=lambda: fake_now[0],
        )
        server, base = self._start_server(release_cache=cache)
        try:
            # 1. First call fetches upstream (miss) and trims unused fields
            with urlopen(f"{base}/api/releases?per_page=5") as resp:
                self.assertEqual(resp.status, 200)
                self.assertEqual(resp.headers["X-ExMind-Cache"], "miss")
                etag = resp.headers["ETag"]
                data = json.loads(resp.read().decode("utf-8"))
            self.assertEqual(len(calls), 1)
            self.assertEqual(len(data), 1)
            self.assertEqual(data[0]["tag_name"], "v1.0.1-beta.8")
            self.assertNotIn("uploader", data[0]["assets"][0])

            # 2. Second call within TTL hits cache without calling upstream
            with urlopen(f"{base}/api/releases?per_page=5") as resp:
                self.assertEqual(resp.status, 200)
                self.assertEqual(resp.headers["X-ExMind-Cache"], "hit")
            self.assertEqual(len(calls), 1)

            # 3. Matching If-None-Match returns 304 with empty body
            with self.assertRaises(HTTPError) as not_mod_ctx:
                urlopen(
                    Request(
                        f"{base}/api/releases?per_page=5",
                        headers={"If-None-Match": etag},
                    )
                )
            self.assertEqual(not_mod_ctx.exception.code, 304)

            # 4. /api/releases/latest returns 404 when only prereleases exist
            with self.assertRaises(HTTPError) as latest_404_ctx:
                urlopen(f"{base}/api/releases/latest")
            self.assertEqual(latest_404_ctx.exception.code, 404)

            # 5. After TTL expires, upstream 304 revalidates cache cleanly
            fake_now[0] += 200.0
            mode["status"] = 304
            with urlopen(f"{base}/api/releases") as resp:
                self.assertEqual(resp.status, 200)
                self.assertEqual(resp.headers["X-ExMind-Cache"], "revalidated")
            self.assertEqual(len(calls), 2)
            self.assertEqual(calls[1][1], '"up_etag_1"')

            # 6. After TTL expires again, upstream 502 serves stale cache
            fake_now[0] += 200.0
            mode["status"] = 502
            with urlopen(f"{base}/api/releases") as resp:
                self.assertEqual(resp.status, 200)
                self.assertEqual(resp.headers["X-ExMind-Cache"], "stale")

            # 7. Fresh stable release makes /api/releases/latest return 200
            fake_now[0] += 200.0
            mode["status"] = 200
            mode["etag"] = '"up_etag_2"'
            mode["releases"].append(
                {
                    "tag_name": "v1.0.0",
                    "name": "ExMind v1.0.0",
                    "body": "stable",
                    "published_at": "2026-12-20T00:00:00Z",
                    "html_url": "https://github.com/Zsdhak1/ExMind/releases/tag/v1.0.0",
                    "prerelease": False,
                    "draft": False,
                    "assets": [],
                }
            )
            with urlopen(f"{base}/api/releases/latest") as resp:
                self.assertEqual(resp.status, 200)
                latest_data = json.loads(resp.read().decode("utf-8"))
            self.assertEqual(latest_data["tag_name"], "v1.0.0")
        finally:
            server.shutdown()
            server.server_close()

    def test_release_cache_warm_concurrent_readers_do_not_block_during_refresh(self):
        fake_now = [100.0]
        fetch_started = threading.Event()
        allow_finish = threading.Event()
        calls = []
        sample_releases = [
            {
                "tag_name": "v1.2.0",
                "name": "ExMind v1.2.0",
                "body": "notes",
                "published_at": "2026-12-27T00:00:00Z",
                "html_url": "https://github.com/Zsdhak1/ExMind/releases/tag/v1.2.0",
                "prerelease": False,
                "draft": False,
                "assets": [],
            }
        ]

        def slow_fetcher(repo, etag, token):
            calls.append((repo, etag))
            if len(calls) == 1:
                return 200, sample_releases, '"etag_v1"'
            fetch_started.set()
            allow_finish.wait(timeout=2.0)
            return 304, None, '"etag_v1"'

        cache = ReleaseCacheStore(
            "Zsdhak1/ExMind",
            ttl_seconds=60,
            fetcher=slow_fetcher,
            clock=lambda: fake_now[0],
        )
        # Warm cache
        status, payload, _etag, state = cache.get_releases()
        self.assertEqual(status, 200)
        self.assertEqual(state, "miss")
        self.assertEqual(len(payload), 1)

        # Expire TTL and start slow refresh on a background thread
        fake_now[0] += 120.0
        refresher_result = []

        def run_refresh():
            refresher_result.append(cache.get_releases())

        refresher = threading.Thread(target=run_refresh, daemon=True)
        refresher.start()
        self.assertTrue(fetch_started.wait(timeout=1.0))

        # Concurrent readers must receive stale snapshot immediately without blocking
        reader_results = []
        reader_errors = []

        def run_reader():
            try:
                t0 = time.perf_counter()
                res = cache.get_releases()
                elapsed_ms = (time.perf_counter() - t0) * 1000.0
                reader_results.append((res, elapsed_ms))
            except Exception as exc:  # pragma: no cover
                reader_errors.append(exc)

        readers = [threading.Thread(target=run_reader, daemon=True) for _ in range(4)]
        for t in readers:
            t.start()
        for t in readers:
            t.join(timeout=0.5)
            self.assertFalse(
                t.is_alive(),
                "Warm concurrent reader blocked on ReleaseCacheStore lock during refresh",
            )

        allow_finish.set()
        refresher.join(timeout=2.0)

        self.assertFalse(reader_errors)
        self.assertEqual(len(reader_results), 4)
        for (r_status, r_payload, _r_etag, r_state), elapsed_ms in reader_results:
            self.assertEqual(r_status, 200)
            self.assertEqual(r_state, "stale")
            self.assertEqual(r_payload[0]["tag_name"], "v1.2.0")
            self.assertLess(elapsed_ms, 200.0)

        self.assertEqual(len(refresher_result), 1)
        self.assertEqual(refresher_result[0][0], 200)
        self.assertEqual(refresher_result[0][3], "revalidated")
        self.assertEqual(len(calls), 2)

    def test_release_cache_cold_misses_coalesce_singleflight(self):
        # 1. Cold-cache success coalesces to a single upstream fetch
        fetch_started = threading.Event()
        allow_finish = threading.Event()
        calls = []
        sample_releases = [
            {
                "tag_name": "v2.0.0",
                "name": "ExMind v2.0.0",
                "body": "stable",
                "published_at": "2026-12-28T00:00:00Z",
                "html_url": "https://github.com/Zsdhak1/ExMind/releases/tag/v2.0.0",
                "prerelease": False,
                "draft": False,
                "assets": [],
            }
        ]

        def cold_fetcher(repo, etag, token):
            calls.append((repo, etag))
            fetch_started.set()
            allow_finish.wait(timeout=2.0)
            return 200, sample_releases, '"etag_cold"'

        cache = ReleaseCacheStore(
            "Zsdhak1/ExMind",
            ttl_seconds=60,
            fetcher=cold_fetcher,
            clock=lambda: 100.0,
        )
        barrier = threading.Barrier(6)
        results = []
        lock = threading.Lock()

        def worker():
            barrier.wait()
            res = cache.get_releases()
            with lock:
                results.append(res)

        threads = [threading.Thread(target=worker, daemon=True) for _ in range(6)]
        for t in threads:
            t.start()
        self.assertTrue(fetch_started.wait(timeout=1.0))
        time.sleep(0.05)
        allow_finish.set()
        for t in threads:
            t.join(timeout=2.0)
            self.assertFalse(t.is_alive())

        self.assertEqual(len(calls), 1)
        self.assertEqual(len(results), 6)
        states = [r[3] for r in results]
        self.assertEqual(states.count("miss"), 1)
        self.assertEqual(states.count("hit"), 5)
        for r_status, r_payload, _etag, _state in results:
            self.assertEqual(r_status, 200)
            self.assertEqual(r_payload[0]["tag_name"], "v2.0.0")

        # 2. Cold-cache error also coalesces to a single upstream fetch and returns 502
        err_started = threading.Event()
        err_allow = threading.Event()
        err_calls = []

        def failing_fetcher(repo, etag, token):
            err_calls.append(repo)
            err_started.set()
            err_allow.wait(timeout=2.0)
            return 503, None, None

        err_cache = ReleaseCacheStore(
            "Zsdhak1/ExMind",
            ttl_seconds=60,
            fetcher=failing_fetcher,
            clock=lambda: 100.0,
        )
        err_barrier = threading.Barrier(4)
        err_results = []

        def err_worker():
            err_barrier.wait()
            res = err_cache.get_releases()
            with lock:
                err_results.append(res)

        err_threads = [threading.Thread(target=err_worker, daemon=True) for _ in range(4)]
        for t in err_threads:
            t.start()
        self.assertTrue(err_started.wait(timeout=1.0))
        time.sleep(0.05)
        err_allow.set()
        for t in err_threads:
            t.join(timeout=2.0)
            self.assertFalse(t.is_alive())

        self.assertEqual(len(err_calls), 1)
        self.assertEqual(len(err_results), 4)
        for r_status, r_payload, _etag, r_state in err_results:
            self.assertEqual(r_status, 502)
            self.assertEqual(r_state, "error")
            self.assertEqual(r_payload["error"], "upstream_failed")

    def test_share_store_concurrent_read_and_head_during_slow_write(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            store = ShareStore(tmpdir)
            small = store.create_share(
                project={"id": "p_small", "nodes": {}},
                title="Small Share",
            )
            small_id = small["shareId"]

            # 1. Index fast path for head_share does not open/parse the JSON file
            with mock.patch(
                "builtins.open",
                side_effect=AssertionError("open() should not be called on indexed head_share"),
            ):
                head_status, head_size = store.head_share(small_id)
            self.assertEqual(head_status, 200)
            self.assertGreater(head_size, 0)

            # 2. Concurrent get_share and head_share must not block during slow create_share I/O
            write_in_progress = threading.Event()
            allow_replace = threading.Event()
            real_replace = os.replace

            def gated_replace(src, dst):
                if ".tmp_share_" in os.path.basename(src):
                    write_in_progress.set()
                    allow_replace.wait(timeout=2.0)
                return real_replace(src, dst)

            writer_result = []
            with mock.patch("oauth_server.os.replace", side_effect=gated_replace):
                writer = threading.Thread(
                    target=lambda: writer_result.append(
                        store.create_share(
                            project={"id": "p_big", "blob": "A" * 65536},
                            title="Big Share",
                        )
                    ),
                    daemon=True,
                )
                writer.start()
                self.assertTrue(write_in_progress.wait(timeout=1.0))

                read_results = []

                def concurrent_reads():
                    read_results.append(("get", store.get_share(small_id)))
                    read_results.append(("head", store.head_share(small_id)))

                reader = threading.Thread(target=concurrent_reads, daemon=True)
                reader.start()
                reader.join(timeout=0.5)
                blocked = reader.is_alive()
                allow_replace.set()
                writer.join(timeout=2.0)
                if blocked:
                    reader.join(timeout=1.0)
                self.assertFalse(
                    blocked,
                    "ShareStore get_share/head_share blocked on lock during concurrent create_share",
                )

            self.assertEqual(read_results[0][1][0], 200)
            self.assertEqual(read_results[0][1][1]["shareId"], small_id)
            self.assertEqual(read_results[1][1][0], 200)
            self.assertGreater(read_results[1][1][1], 0)
            self.assertEqual(len(writer_result), 1)
            new_status, new_payload = store.get_share(writer_result[0]["shareId"])
            self.assertEqual(new_status, 200)
            self.assertEqual(new_payload["title"], "Big Share")

            # 3. Failed os.replace rolls back reserved index entry and total_bytes
            before_count = len(store._index)
            before_bytes = store._total_bytes
            with mock.patch("oauth_server.os.replace", side_effect=OSError("disk full")):
                with self.assertRaises(OSError):
                    store.create_share(project={"id": "p_fail"}, title="Fail Share")
            self.assertEqual(len(store._index), before_count)
            self.assertEqual(store._total_bytes, before_bytes)

    def test_share_file_store_concurrent_read_and_head_during_slow_write(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            store = ShareFileStore(tmpdir)
            small = store.create_file(
                raw_bytes=b"hello small relay",
                file_name="small.txt",
                mime_type="text/plain",
                ttl_hours=24,
            )
            small_id = small["fileId"]

            write_in_progress = threading.Event()
            allow_replace = threading.Event()
            replace_order = []
            real_replace = os.replace

            def gated_replace(src, dst):
                replace_order.append(dst)
                if dst.endswith(".bin"):
                    write_in_progress.set()
                    allow_replace.wait(timeout=2.0)
                return real_replace(src, dst)

            writer_result = []
            with mock.patch("oauth_server.os.replace", side_effect=gated_replace):
                writer = threading.Thread(
                    target=lambda: writer_result.append(
                        store.create_file(
                            raw_bytes=b"B" * 131072,
                            file_name="big.bin",
                            mime_type="application/octet-stream",
                            ttl_hours=24,
                        )
                    ),
                    daemon=True,
                )
                writer.start()
                self.assertTrue(write_in_progress.wait(timeout=1.0))

                read_results = []

                def concurrent_reads():
                    read_results.append(("get", store.get_file(small_id)))
                    read_results.append(("head", store.head_file(small_id)))

                reader = threading.Thread(target=concurrent_reads, daemon=True)
                reader.start()
                reader.join(timeout=0.5)
                blocked = reader.is_alive()
                allow_replace.set()
                writer.join(timeout=2.0)
                if blocked:
                    reader.join(timeout=1.0)
                self.assertFalse(
                    blocked,
                    "ShareFileStore get_file/head_file blocked on lock during concurrent create_file",
                )

            self.assertEqual(read_results[0][1][0], 200)
            self.assertEqual(read_results[0][1][2], b"hello small relay")
            self.assertEqual(read_results[1][1][0], 200)
            self.assertEqual(read_results[1][1][1]["sizeBytes"], len(b"hello small relay"))
            # Verify atomic publication order: .bin replaced before .meta.json
            self.assertEqual(len(replace_order), 2)
            self.assertTrue(replace_order[0].endswith(".bin"))
            self.assertTrue(replace_order[1].endswith(".meta.json"))

            # Verify rollback when .meta.json replace fails
            before_count = len(store._index)
            before_bytes = store._total_bytes

            def fail_meta_replace(src, dst):
                if dst.endswith(".meta.json"):
                    raise OSError("meta replace failed")
                return real_replace(src, dst)

            with mock.patch("oauth_server.os.replace", side_effect=fail_meta_replace):
                with self.assertRaises(OSError):
                    store.create_file(
                        raw_bytes=b"orphan check",
                        file_name="fail.bin",
                        mime_type="application/octet-stream",
                        ttl_hours=24,
                    )
            self.assertEqual(len(store._index), before_count)
            self.assertEqual(store._total_bytes, before_bytes)

    def test_share_file_store_inflight_protected_from_quota_eviction(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            store = ShareFileStore(tmpdir, max_count=1, max_total_bytes=1024)
            write_started = threading.Event()
            allow_finish = threading.Event()
            real_replace = os.replace

            def gated_replace(src, dst):
                if dst.endswith(".bin"):
                    write_started.set()
                    allow_finish.wait(timeout=2.0)
                return real_replace(src, dst)

            first_result = []
            with mock.patch("oauth_server.os.replace", side_effect=gated_replace):
                writer = threading.Thread(
                    target=lambda: first_result.append(
                        store.create_file(
                            raw_bytes=b"first-inflight-payload",
                            file_name="first.txt",
                            mime_type="text/plain",
                            ttl_hours=24,
                        )
                    ),
                    daemon=True,
                )
                writer.start()
                self.assertTrue(write_started.wait(timeout=1.0))

                # Concurrent create_file cannot evict the inflight reservation and raises 507 error
                with self.assertRaises(ShareStorageFullError):
                    store.create_file(
                        raw_bytes=b"second-blocked-payload",
                        file_name="second.txt",
                        mime_type="text/plain",
                        ttl_hours=24,
                    )

                allow_finish.set()
                writer.join(timeout=2.0)
                self.assertFalse(writer.is_alive())

            self.assertEqual(len(first_result), 1)
            first_id = first_result[0]["fileId"]
            status, _meta, body = store.get_file(first_id)
            self.assertEqual(status, 200)
            self.assertEqual(body, b"first-inflight-payload")

            # Oversized single upload raises ShareStorageFullError without wiping existing files
            with self.assertRaises(ShareStorageFullError):
                store.create_file(
                    raw_bytes=b"x" * 2048,
                    file_name="too_big.bin",
                    mime_type="application/octet-stream",
                    ttl_hours=24,
                )
            status_after, _meta_after, body_after = store.get_file(first_id)
            self.assertEqual(status_after, 200)
            self.assertEqual(body_after, b"first-inflight-payload")

            # Once first write completes, unexpired files are not evicted and overflow raises 507 error
            with self.assertRaises(ShareStorageFullError):
                store.create_file(
                    raw_bytes=b"replacement-payload",
                    file_name="replacement.txt",
                    mime_type="text/plain",
                    ttl_hours=24,
                )
            status_final, _meta_final, body_final = store.get_file(first_id)
            self.assertEqual(status_final, 200)
            self.assertEqual(body_final, b"first-inflight-payload")

            # Expired files are still pruned with force=True so stale entries do not block new uploads
            with store._lock:
                _, first_size = store._index[first_id]
                store._index[first_id] = (time.time() - 10, first_size)
                store._last_prune_at = time.time()
            second = store.create_file(
                raw_bytes=b"after-expiry-payload",
                file_name="after_expiry.txt",
                mime_type="text/plain",
                ttl_hours=24,
            )
            self.assertEqual(store.get_file(first_id)[0], 404)
            self.assertEqual(store.get_file(second["fileId"])[0], 200)

    def test_share_file_quota_cap_returns_507(self):
        # Count quota cap (SHARE_FILE_MAX_COUNT)
        with tempfile.TemporaryDirectory() as tmpdir:
            server, base = self._start_server(
                share_store_dir=tmpdir,
                share_file_max_bytes=2048,
                share_file_max_count=2,
            )
            try:
                def upload_file(data: bytes, name: str):
                    return urlopen(
                        Request(
                            f"{base}/api/share/files",
                            data=data,
                            method="POST",
                            headers={
                                "Content-Type": "application/octet-stream",
                                "X-File-Name": name,
                                "X-Share-Ttl-Hours": "24",
                                "Origin": "https://exmind.hljup.cn",
                            },
                        )
                    )

                with upload_file(b"victim-attachment-data", "victim.txt") as resp:
                    self.assertEqual(resp.status, 201)
                    victim = json.loads(resp.read().decode("utf-8"))

                with upload_file(b"fill-1", "fill1.txt") as resp:
                    self.assertEqual(resp.status, 201)
                    second = json.loads(resp.read().decode("utf-8"))

                with self.assertRaises(HTTPError) as full_ctx:
                    upload_file(b"fill-2", "fill2.txt")
                self.assertEqual(full_ctx.exception.code, 507)
                err_payload = json.loads(full_ctx.exception.read().decode("utf-8"))
                self.assertEqual(err_payload["error"], "storage_full")
                self.assertEqual(
                    full_ctx.exception.headers["Access-Control-Allow-Origin"],
                    "https://exmind.hljup.cn",
                )

                # Unexpired victim file must remain intact and readable
                with urlopen(f"{base}/api/share/files/{victim['fileId']}") as resp:
                    self.assertEqual(resp.status, 200)
                    self.assertEqual(resp.read(), b"victim-attachment-data")

                # Deleting via deleteToken frees count quota immediately
                with urlopen(
                    Request(
                        f"{base}/api/share/files/{second['fileId']}",
                        method="DELETE",
                        headers={"X-Share-Delete-Token": second["deleteToken"]},
                    )
                ) as resp:
                    self.assertEqual(resp.status, 200)

                with upload_file(b"fill-2", "fill2.txt") as resp:
                    self.assertEqual(resp.status, 201)
            finally:
                server.shutdown()
                server.server_close()

        # Total-bytes quota cap (SHARE_FILE_MAX_TOTAL_BYTES)
        with tempfile.TemporaryDirectory() as tmpdir:
            server, base = self._start_server(
                share_store_dir=tmpdir,
                share_file_max_bytes=2048,
                share_file_max_count=10,
                share_file_max_total_bytes=32,
            )
            try:
                def upload_bytes(data: bytes, name: str):
                    return urlopen(
                        Request(
                            f"{base}/api/share/files",
                            data=data,
                            method="POST",
                            headers={
                                "Content-Type": "application/octet-stream",
                                "X-File-Name": name,
                                "X-Share-Ttl-Hours": "24",
                                "Origin": "https://exmind.hljup.cn",
                            },
                        )
                    )

                with upload_bytes(b"a" * 20, "first.bin") as resp:
                    self.assertEqual(resp.status, 201)
                    first = json.loads(resp.read().decode("utf-8"))

                # Exceeding remaining byte quota returns 507 without evicting first file
                with self.assertRaises(HTTPError) as full_ctx:
                    upload_bytes(b"b" * 20, "second.bin")
                self.assertEqual(full_ctx.exception.code, 507)
                err_payload = json.loads(full_ctx.exception.read().decode("utf-8"))
                self.assertEqual(err_payload["error"], "storage_full")
                self.assertEqual(
                    full_ctx.exception.headers["Access-Control-Allow-Origin"],
                    "https://exmind.hljup.cn",
                )

                with urlopen(f"{base}/api/share/files/{first['fileId']}") as resp:
                    self.assertEqual(resp.status, 200)
                    self.assertEqual(resp.read(), b"a" * 20)

                # Deleting via deleteToken frees byte quota immediately
                with urlopen(
                    Request(
                        f"{base}/api/share/files/{first['fileId']}",
                        method="DELETE",
                        headers={"X-Share-Delete-Token": first["deleteToken"]},
                    )
                ) as resp:
                    self.assertEqual(resp.status, 200)

                with upload_bytes(b"b" * 20, "second.bin") as resp:
                    self.assertEqual(resp.status, 201)
            finally:
                server.shutdown()
                server.server_close()

    def test_share_file_upload_inflight_quota_returns_507(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            server, base = self._start_server(
                share_store_dir=tmpdir,
                share_file_max_bytes=2048,
            )
            try:
                with mock.patch.object(
                    ShareFileStore,
                    "create_file",
                    side_effect=ShareStorageFullError("full"),
                ):
                    with self.assertRaises(HTTPError) as ctx:
                        urlopen(
                            Request(
                                f"{base}/api/share/files",
                                data=b"hello",
                                method="POST",
                                headers={
                                    "Content-Type": "application/octet-stream",
                                    "X-File-Name": "a.txt",
                                    "Origin": "https://exmind.hljup.cn",
                                },
                            )
                        )
                self.assertEqual(ctx.exception.code, 507)
                payload = json.loads(ctx.exception.read().decode("utf-8"))
                self.assertEqual(payload["error"], "storage_full")
            finally:
                server.shutdown()
                server.server_close()

    def test_share_store_ensure_index_singleflight_and_delete_mid_scan(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            share_id = "midscan_sh_1"
            share_path = os.path.join(tmpdir, f"{share_id}.json")
            delete_token = "tok_midscan_delete_123"
            delete_hash = __import__("hashlib").sha256(
                delete_token.encode("utf-8")
            ).hexdigest()
            with open(share_path, "w", encoding="utf-8") as fh:
                json.dump(
                    {
                        "shareId": share_id,
                        "expiresAtEpoch": time.time() + 3600,
                        "deleteTokenHash": delete_hash,
                        "project": {"nodes": {}},
                    },
                    fh,
                )

            store = ShareStore(tmpdir)
            abs_dir = os.path.abspath(tmpdir)
            scan_started = threading.Event()
            allow_scan_finish = threading.Event()
            scan_calls = []
            real_scan = ShareStore._scan_directory

            def slow_scan(directory):
                scan_calls.append(directory)
                result = real_scan(directory)
                scan_started.set()
                allow_scan_finish.wait(timeout=2.0)
                return result

            with mock.patch.object(ShareStore, "_scan_directory", side_effect=slow_scan):
                threads = [
                    threading.Thread(target=store._ensure_index, args=(abs_dir,), daemon=True)
                    for _ in range(5)
                ]
                for t in threads:
                    t.start()
                self.assertTrue(scan_started.wait(timeout=1.0))

                # Delete share while cold-start scan is in flight
                del_status, _del_payload = store.delete_share(share_id, delete_token)
                self.assertEqual(del_status, 200)

                allow_scan_finish.set()
                for t in threads:
                    t.join(timeout=2.0)
                    self.assertFalse(t.is_alive())

            self.assertEqual(len(scan_calls), 1)
            self.assertNotIn(share_id, store._index)
            self.assertEqual(store._total_bytes, 0)

    def test_share_file_store_ensure_index_singleflight_and_delete_mid_scan(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            files_dir = os.path.join(tmpdir, "files")
            os.makedirs(files_dir, exist_ok=True)
            file_id = "midscan_fl_1"
            delete_token = "tok_midscan_file_123"
            delete_hash = __import__("hashlib").sha256(
                delete_token.encode("utf-8")
            ).hexdigest()
            with open(os.path.join(files_dir, f"{file_id}.bin"), "wb") as fh:
                fh.write(b"payload")
            with open(os.path.join(files_dir, f"{file_id}.meta.json"), "w", encoding="utf-8") as fh:
                json.dump(
                    {
                        "fileId": file_id,
                        "sizeBytes": 7,
                        "expiresEpoch": time.time() + 3600,
                        "deleteTokenHash": delete_hash,
                    },
                    fh,
                )

            store = ShareFileStore(files_dir)
            scan_started = threading.Event()
            allow_scan_finish = threading.Event()
            scan_calls = []
            real_scan = ShareFileStore._scan_directory

            def slow_scan(directory):
                scan_calls.append(directory)
                result = real_scan(directory)
                scan_started.set()
                allow_scan_finish.wait(timeout=2.0)
                return result

            with mock.patch.object(ShareFileStore, "_scan_directory", side_effect=slow_scan):
                threads = [
                    threading.Thread(target=store._ensure_index, args=(files_dir,), daemon=True)
                    for _ in range(5)
                ]
                for t in threads:
                    t.start()
                self.assertTrue(scan_started.wait(timeout=1.0))

                del_status, _del_payload = store.delete_file(file_id, delete_token)
                self.assertEqual(del_status, 200)

                allow_scan_finish.set()
                for t in threads:
                    t.join(timeout=2.0)
                    self.assertFalse(t.is_alive())

            self.assertEqual(len(scan_calls), 1)
            self.assertNotIn(file_id, store._index)
            self.assertEqual(store._total_bytes, 0)

    def test_native_oauth_poll_at_max_sessions_and_v2_requires_consumed_code(self):
        store = NativeOAuthSessionStore(max_sessions=16)
        sessions = [
            store.create_session(platform="android", require_user_code=True)
            for _ in range(16)
        ]
        oldest = sessions[0]
        # Polling at exact max_sessions must NOT evict any active session
        for s in sessions:
            status, payload = store.poll_session(s["sessionId"], s["pollSecret"])
            self.assertEqual(status, 200)
            self.assertEqual(payload["status"], "pending")
        self.assertEqual(len(store._sessions), 16)

        # Completing a v2 session whose userCode was never consumed MUST be refused
        self.assertFalse(
            store.complete_session(oldest["sessionId"], access_token="gho_should_reject")
        )
        status, payload = store.poll_session(oldest["sessionId"], oldest["pollSecret"])
        self.assertEqual(status, 200)
        self.assertEqual(payload["status"], "pending")

        # Creating the 17th session evicts the oldest session
        store.create_session(platform="android", require_user_code=True)
        self.assertEqual(len(store._sessions), 16)
        evicted_status, _ = store.poll_session(oldest["sessionId"], oldest["pollSecret"])
        self.assertEqual(evicted_status, 404)

    def test_verify_failure_tracker_overflow_watermark_and_burst_slot(self):
        fake_now = [1000.0]
        tracker = _VerifyFailureTracker(
            max_backoff_seconds=60.0,
            clock=lambda: fake_now[0],
        )
        # 1100 failures exceed 2**1024; must not raise OverflowError and must stay capped
        for _ in range(1100):
            _csrf_locked, retry_after = tracker.record_failure("203.0.113.5", "csrf_1")
            self.assertLessEqual(retry_after, 60)
        self.assertEqual(retry_after, 60)

        # Concurrent verify slot prevents burst bypass from same IP
        self.assertEqual(tracker.acquire_ip_attempt("198.51.100.1"), 0)
        self.assertGreaterEqual(tracker.acquire_ip_attempt("198.51.100.1"), 1)
        tracker.release_ip_attempt("198.51.100.1")
        self.assertEqual(tracker.acquire_ip_attempt("198.51.100.1"), 0)
        tracker.release_ip_attempt("198.51.100.1")

        # Reads do not trigger pruning; writes evict down to watermark (3840) when hitting 4096
        for i in range(4095):
            tracker.record_failure(f"10.0.{i // 256}.{i % 256}", f"sid_{i}")
        with mock.patch.object(tracker, "_prune_locked", wraps=tracker._prune_locked) as prune_spy:
            tracker.ip_retry_after("10.0.0.1")
            tracker.is_csrf_locked("sid_1")
            self.assertEqual(prune_spy.call_count, 0)
        tracker.record_failure("10.99.99.99", "sid_overflow")
        self.assertLessEqual(len(tracker._ip_state), 3841)
        self.assertLessEqual(len(tracker._csrf_state), 3841)

        # HTTP integration: concurrent burst POSTs from the same IP serialize via IP slot
        fake_now_http = [2000.0]
        http_tracker = _VerifyFailureTracker(clock=lambda: fake_now_http[0])
        server, base = self._start_server(
            native_verify_rate_limit_per_min=100,
            verify_failure_tracker=http_tracker,
        )
        opener = build_opener(_NoRedirect)
        try:
            csrf_cookie_1, csrf_token_1 = self._fetch_verify_csrf(
                base, headers={"X-Forwarded-For": "203.0.113.88"}
            )
            csrf_cookie_2, csrf_token_2 = self._fetch_verify_csrf(
                base, headers={"X-Forwarded-For": "203.0.113.88"}
            )
            entered = threading.Event()
            release = threading.Event()

            from oauth_server import NativeOAuthSessionStore as _NSS

            real_verify = _NSS.verify_and_consume_user_code

            def slow_verify(self_store, raw_code):
                if raw_code == "SLOW-CODE":
                    entered.set()
                    release.wait(timeout=2.0)
                return real_verify(self_store, raw_code)

            statuses = []
            with mock.patch.object(_NSS, "verify_and_consume_user_code", slow_verify):
                def send_post(cookie, token, code):
                    try:
                        opener.open(
                            Request(
                                f"{base}/auth/github/native/verify",
                                data=urlencode(
                                    {"csrf_token": token, "user_code": code}
                                ).encode("utf-8"),
                                method="POST",
                                headers={
                                    "Content-Type": "application/x-www-form-urlencoded",
                                    "Cookie": cookie,
                                    "X-Forwarded-For": "203.0.113.88",
                                },
                            )
                        )
                        statuses.append(200)
                    except HTTPError as exc:
                        statuses.append(exc.code)

                t1 = threading.Thread(
                    target=send_post,
                    args=(csrf_cookie_1, csrf_token_1, "SLOW-CODE"),
                    daemon=True,
                )
                t1.start()
                self.assertTrue(entered.wait(timeout=1.0))

                send_post(csrf_cookie_2, csrf_token_2, "FAST-CODE")
                release.set()
                t1.join(timeout=2.0)
                self.assertFalse(t1.is_alive())

            self.assertEqual(sorted(statuses), [400, 429])
        finally:
            server.shutdown()
            server.server_close()


if __name__ == "__main__":
    unittest.main()
