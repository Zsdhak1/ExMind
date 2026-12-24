import json
import threading
import unittest
from http.cookies import SimpleCookie
from urllib.error import HTTPError
from urllib.parse import parse_qs, urlparse
from urllib.request import HTTPRedirectHandler, Request, build_opener, urlopen
from http.server import ThreadingHTTPServer

from oauth_server import OAuthConfig, build_handler_class


class _NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


class OAuthServerTest(unittest.TestCase):
    def _start_server(self, *, client_id="cid_test", client_secret="csec_test", exchanger=None):
        cfg = OAuthConfig(
            client_id=client_id,
            client_secret=client_secret,
            public_base_url="https://exmind.hljup.cn",
            allowed_origins=["https://exmind.hljup.cn"],
            cookie_secret=b"test-cookie-secret-1234567890",
            bind_host="127.0.0.1",
            port=0,
            secure_cookie=False,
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


if __name__ == "__main__":
    unittest.main()
