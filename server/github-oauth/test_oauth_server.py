import json
import os
import tempfile
import threading
import time
import unittest
from http.cookies import SimpleCookie
from urllib.error import HTTPError
from urllib.parse import parse_qs, urlparse
from urllib.request import HTTPRedirectHandler, Request, build_opener, urlopen
from http.server import ThreadingHTTPServer
from unittest import mock

from oauth_server import OAuthConfig, ShareStore, build_handler_class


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
        )
        kw = {}
        if exchanger is not None:
            kw["exchanger"] = exchanger
        server = ThreadingHTTPServer(("127.0.0.1", 0), build_handler_class(cfg, **kw))
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        base = f"http://127.0.0.1:{server.server_port}"
        return server, base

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
            # 1. Health reports nativeSupported=True
            with urlopen(f"{base}/auth/github/health") as resp:
                health = json.loads(resp.read().decode("utf-8"))
            self.assertTrue(health["nativeSupported"])

            # 2. Start native session
            start_req = Request(
                f"{base}/auth/github/native/start",
                data=json.dumps({"platform": "android"}).encode("utf-8"),
                method="POST",
                headers={"Content-Type": "application/json"},
            )
            with urlopen(start_req) as resp:
                self.assertEqual(resp.status, 201)
                started = json.loads(resp.read().decode("utf-8"))
            session_id = started["sessionId"]
            poll_secret = started["pollSecret"]
            self.assertIn(f"mode=native&session={session_id}", started["loginUrl"])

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

            # 4. Browser hits /auth/github/login?mode=native&session=...
            with self.assertRaises(HTTPError) as redir_ctx:
                opener.open(f"{base}/auth/github/login?mode=native&session={session_id}")
            self.assertEqual(redir_ctx.exception.code, 302)
            state = parse_qs(urlparse(redir_ctx.exception.headers["Location"]).query)[
                "state"
            ][0]
            jar = SimpleCookie()
            jar.load(redir_ctx.exception.headers["Set-Cookie"])
            cookie_header = f"exmind_oauth_state={jar['exmind_oauth_state'].value}"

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
                    f"{base}/auth/github/native/start",
                    data=json.dumps({"platform": "desktop"}).encode("utf-8"),
                    method="POST",
                    headers={"Content-Type": "application/json"},
                )
            ) as resp:
                started = json.loads(resp.read().decode("utf-8"))
            session_id = started["sessionId"]
            poll_secret = started["pollSecret"]

            with self.assertRaises(HTTPError) as redir_ctx:
                opener.open(f"{base}/auth/github/login?mode=native&session={session_id}")
            state = parse_qs(urlparse(redir_ctx.exception.headers["Location"]).query)[
                "state"
            ][0]
            jar = SimpleCookie()
            jar.load(redir_ctx.exception.headers["Set-Cookie"])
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
            )
            try:
                share_body = json.dumps(
                    {"project": {"name": "RL", "nodes": {"root": {"id": "root"}}}}
                ).encode("utf-8")
                for _ in range(2):
                    with urlopen(
                        Request(
                            f"{base}/api/share",
                            data=share_body,
                            method="POST",
                            headers={
                                "Content-Type": "application/json",
                                "X-Forwarded-For": "203.0.113.10, 10.0.0.1",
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

                # Different client IP in X-Forwarded-For has its own bucket
                with urlopen(
                    Request(
                        f"{base}/api/share",
                        data=share_body,
                        method="POST",
                        headers={
                            "Content-Type": "application/json",
                            "X-Forwarded-For": "203.0.113.20",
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
            # Prime index once
            with store._lock:
                store._ensure_index_locked(os.path.abspath(tmpdir))
            self.assertIn(expired_id, store._index)
            self.assertIn(active_id, store._index)

            # Pruning must use the in-memory index without calling open() on any JSON file
            with mock.patch("builtins.open", side_effect=AssertionError("open() should not be called")):
                with store._lock:
                    store._prune_expired_locked(os.path.abspath(tmpdir), now, force=True)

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


if __name__ == "__main__":
    unittest.main()
