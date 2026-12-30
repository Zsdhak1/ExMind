import hashlib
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
from urllib.request import HTTPRedirectHandler, Request, urlopen

from admin_ui import render_admin_dashboard_html, render_admin_login_html
from oauth_server import (
    OAuthConfig,
    _VerifyFailureTracker,
    create_server,
)
from telemetry_store import TelemetryStore, sanitize_text


class _NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def _build_opener():
    from urllib.request import build_opener

    return build_opener(_NoRedirect)


def _pbkdf2_hash(password: str, salt: str = "testsalt123", iters: int = 10000) -> str:
    digest = hashlib.pbkdf2_hmac(
        "sha256", password.encode("utf-8"), salt.encode("utf-8"), iters
    ).hex()
    return f"pbkdf2_sha256${iters}${salt}${digest}"


class TelemetryStoreTest(unittest.TestCase):
    def setUp(self):
        self.tmpdir = tempfile.TemporaryDirectory()
        self.db_path = os.path.join(self.tmpdir.name, "nested", "telemetry.db")
        self.store = TelemetryStore(self.db_path)

    def tearDown(self):
        self.store.close()
        self.tmpdir.cleanup()

    def test_heartbeat_validation_dedup_and_overview(self):
        # Reject bad payloads
        for bad in (
            {"installId": "short", "version": "1.0.0"},
            {"installId": "bad id spaces!", "version": "1.0.0"},
            {"installId": "device_ok_0001", "version": "   "},
            {"installId": "device_ok_0001"},
            "not-a-dict",
        ):
            with self.assertRaises(ValueError):
                self.store.record_heartbeat(bad)  # type: ignore[arg-type]

        day0 = 1_760_000_000.0  # Fixed UTC timestamp
        day1 = day0 + 86400.0
        day10 = day0 + 10 * 86400.0
        day25 = day0 + 25 * 86400.0
        now = day25

        # Same device multiple times on same day -> deduped in DAU & versionBreakdown
        self.store.record_heartbeat(
            {
                "installId": "dev_win_0001",
                "version": "v1.0.1-beta.2",
                "platform": "Windows",
                "channel": "beta",
            },
            now=day25,
        )
        self.store.record_heartbeat(
            {
                "installId": "dev_win_0001",
                "version": "v1.0.1-beta.12",
                "platform": "windows",
                "channel": "beta",
            },
            now=day25 + 60,
        )
        # Another device seen 10 days ago (counts in MAU, not WAU/DAU)
        self.store.record_heartbeat(
            {
                "installId": "dev_and_0002",
                "version": "1.0.1-beta.2",
                "platform": "android",
                "channel": "beta",
            },
            now=day25 - 10 * 86400.0,
        )
        # Device seen 2 days ago (counts in WAU & MAU, not DAU)
        self.store.record_heartbeat(
            {
                "installId": "dev_web_0003",
                "version": "1.0.1-beta.12",
                "platform": "web",
                "channel": "beta",
            },
            now=day25 - 2 * 86400.0,
        )
        # Upgraded device: older day on beta.2, newer day on beta.12 -> counted once on beta.12
        self.store.record_heartbeat(
            {
                "installId": "dev_web_0003",
                "version": "1.0.1-beta.2",
                "platform": "web",
                "channel": "beta",
            },
            now=day25 - 4 * 86400.0,
        )
        # Old device outside 30d window
        self.store.record_heartbeat(
            {
                "installId": "dev_old_0004",
                "version": "0.9.9",
                "platform": "mysteryos",
                "channel": "nightly",
            },
            now=day25 - 45 * 86400.0,
        )
        # Ensure day0/day1 vars exercised cleanly
        self.assertLess(day0, day1)
        self.assertLess(day1, day10)

        ov7 = self.store.get_overview(days=7, now=now)
        self.assertEqual(ov7["dau"], 1)
        self.assertEqual(ov7["wau"], 2)
        self.assertEqual(ov7["mau"], 3)
        self.assertEqual(ov7["totalDevices"], 4)
        self.assertEqual(ov7["activeDevicesInRange"], 2)
        # Semver ranking picks 1.0.1-beta.12 over 1.0.1-beta.2
        self.assertEqual(ov7["latestVersion"], "1.0.1-beta.12")
        self.assertEqual(ov7["latestVersionPct"], 100.0)
        self.assertEqual(len(ov7["trend14d"]), 14)
        self.assertEqual(
            {(x["version"], x["platform"], x["count"]) for x in ov7["versionBreakdown"]},
            {("1.0.1-beta.12", "windows", 1), ("1.0.1-beta.12", "web", 1)},
        )

        ov_all = self.store.get_overview(days=0, now=now)
        self.assertEqual(ov_all["activeDevicesInRange"], 4)
        self.assertEqual(ov_all["latestVersion"], "1.0.1-beta.12")
        self.assertEqual(ov_all["latestVersionPct"], 50.0)
        platforms = {x["platform"]: x["count"] for x in ov_all["platformBreakdown"]}
        self.assertEqual(platforms["unknown"], 1)
        self.assertGreater(self.store.get_db_size_bytes(), 0)

    def test_error_scrubbing_grouping_status_and_prune(self):
        raw_secret = (
            "Failed auth Bearer eyJhbGciOiJIUzI1NiJ9.abc.def "
            "ghp_1234567890abcdef1234 gho_abcdef1234567890 "
            "github_pat_1234567890_abcdef sk-proj-1234567890abcdef "
            r"C:\Users\alice\Documents\secret.txt "
            "/Users/bob/Desktop/a.md /home/carol/.config/exmind "
            "owner@example.com https://example.com/api?token=xyz&foo=bar"
        )
        scrubbed = sanitize_text(raw_secret, 2000)
        for leak in (
            "eyJhbGciOiJIUzI1NiJ9",
            "ghp_1234567890abcdef1234",
            "gho_abcdef1234567890",
            "github_pat_1234567890_abcdef",
            "sk-proj-1234567890abcdef",
            "alice",
            "bob",
            "carol",
            "owner@example.com",
            "token=xyz",
            "foo=bar",
        ):
            self.assertNotIn(leak, scrubbed)
        self.assertIn("Bearer [REDACTED]", scrubbed)
        self.assertIn("[REDACTED_EMAIL]", scrubbed)
        self.assertIn("https://example.com/api", scrubbed)

        now = 1_760_000_000.0
        fp1 = self.store.record_error(
            {
                "installId": "dev_err_0001",
                "version": "1.0.1-beta.12",
                "platform": "windows",
                "source": "flutter",
                "errorType": "StateError",
                "message": "Bad state at id 12345 addr 0x7fff1234 uuid 11111111-2222-3333-4444-555555555555",
                "stack": "#0 foo (package:exmind/main.dart:12:3)\n" + raw_secret,
                "context": {"email": "me@test.com", "path": r"C:\Users\alice\map.em"},
            },
            now=now - 10,
        )
        # Same error with different numeric ID/addr/UUID from same device
        fp2 = self.store.record_error(
            {
                "installId": "dev_err_0001",
                "version": "1.0.1-beta.12",
                "platform": "windows",
                "source": "flutter",
                "errorType": "StateError",
                "message": "Bad state at id 99999 addr 0xdeadbeef uuid aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee",
                "stack": "#0 foo (package:exmind/main.dart:12:3)",
            },
            now=now - 5,
        )
        # Same error from a second device on android
        fp3 = self.store.record_error(
            {
                "installId": "dev_err_0002",
                "version": "1.0.1-beta.13",
                "platform": "android",
                "source": "flutter",
                "errorType": "StateError",
                "message": "Bad state at id 7 addr 0x1 uuid 00000000-0000-0000-0000-000000000000",
                "stack": "#0 foo (package:exmind/main.dart:12:3)",
            },
            now=now,
        )
        self.assertEqual(fp1, fp2)
        self.assertEqual(fp1, fp3)

        detail = self.store.get_error_group_detail(fp1)
        self.assertIsNotNone(detail)
        assert detail is not None
        self.assertEqual(detail["occurrenceCount"], 3)
        self.assertEqual(detail["affectedDevices"], 2)
        self.assertEqual(detail["status"], "open")
        self.assertNotIn("alice", detail["sampleStack"])
        self.assertNotIn("me@test.com", json.dumps(detail["sampleContext"]))
        self.assertNotIn("dev_err_0001", json.dumps(detail["events"]))
        self.assertEqual(detail["events"][0]["installIdShort"], "dev_err_")

        # Status transitions
        self.assertTrue(self.store.update_error_group_status(fp1, "resolved"))
        self.assertEqual(
            self.store.list_error_groups(status="resolved")["total"], 1
        )
        self.assertTrue(self.store.update_error_group_status(fp1, "ignored"))
        self.assertEqual(
            self.store.list_error_groups(status="ignored", platform="android", version="v1.0.1-beta.13")["total"],
            1,
        )
        self.assertEqual(self.store.list_error_groups(q="StateError")["total"], 1)
        self.assertTrue(self.store.update_error_group_status(fp1, "open"))
        with self.assertRaises(ValueError):
            self.store.update_error_group_status(fp1, "bogus")

        # Retention prune: 30d error_events, 10000 cap, 90d daily_active, 180d server_metrics_daily
        self.store.record_heartbeat(
            {"installId": "old_da_dev1", "version": "1.0.0", "platform": "windows"},
            now=now - 100 * 86400.0,
        )
        self.store.record_server_metric("oauth_v1_start", 3, now=now - 200 * 86400.0)
        self.store.record_server_metric("oauth_v2_start", 5, now=now)
        self.store.record_error(
            {
                "installId": "old_er_dev1",
                "version": "1.0.0",
                "platform": "windows",
                "source": "app",
                "errorType": "OldError",
                "message": "expired",
            },
            now=now - 31 * 86400.0,
        )
        pruned = self.store.prune(now=now)
        self.assertEqual(pruned["deletedOldErrors"], 1)
        self.assertEqual(pruned["deletedDailyActive"], 1)
        self.assertEqual(pruned["deletedServerMetrics"], 1)

        # Cap enforcement (> 10000 rows)
        with self.store._lock:
            rows = [
                (
                    fp1,
                    "dev_cap_0001",
                    "1.0.0",
                    "",
                    "windows",
                    "",
                    "stable",
                    "app",
                    "BulkErr",
                    f"msg {i}",
                    "",
                    "{}",
                    now - 100 + i * 0.001,
                )
                for i in range(10020)
            ]
            self.store._conn.executemany(
                """
                INSERT INTO error_events (
                    fingerprint, install_id, version, build_id, platform,
                    os_version, channel, source, error_type, message,
                    stack, context_json, created_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                rows,
            )
        pruned_cap = self.store.prune(now=now)
        self.assertEqual(pruned_cap["deletedCappedErrors"], 23)
        with self.store._lock:
            remaining = self.store._conn.execute(
                "SELECT COUNT(*) FROM error_events"
            ).fetchone()[0]
        self.assertEqual(remaining, 10000)

    def test_concurrent_reads_and_batched_metrics_do_not_block_on_lock(self):
        now = 1_760_000_000.0
        self.store.record_heartbeat(
            {"installId": "conc_dev_001", "version": "1.0.0", "platform": "windows"},
            now=now,
        )
        fp = self.store.record_error(
            {
                "installId": "conc_dev_001",
                "version": "1.0.0",
                "platform": "windows",
                "source": "app",
                "errorType": "RuntimeError",
                "message": "slow read test",
            },
            now=now,
        )

        # Verify read-only WAL connection enforces query_only=ON
        with self.store._read_connection() as read_conn:
            query_only = read_conn.execute("PRAGMA query_only").fetchone()[0]
            self.assertEqual(int(query_only), 1)

        # Holding self._lock must NOT block WAL reads or record_server_metric()
        read_errors: list[BaseException] = []
        read_results: dict[str, object] = {}

        def _run_reads_and_metric() -> None:
            try:
                self.store.record_server_metric("oauth_v2_start", 2, now=now)
                read_results["overview"] = self.store.get_overview(days=7, now=now)
                read_results["groups"] = self.store.list_error_groups()
                read_results["detail"] = self.store.get_error_group_detail(fp)
            except BaseException as exc:  # pragma: no cover - assertion path
                read_errors.append(exc)

        with self.store._lock:
            worker = threading.Thread(target=_run_reads_and_metric)
            worker.start()
            worker.join(timeout=2.0)
            finished_while_locked = not worker.is_alive()

        self.assertTrue(
            finished_while_locked,
            "WAL reads or record_server_metric() blocked while self._lock was held",
        )
        self.assertEqual(read_errors, [])
        self.assertEqual(read_results["overview"]["oauthStats"]["today_v2"], 2)  # type: ignore[index]
        self.assertEqual(read_results["groups"]["total"], 1)  # type: ignore[index]
        self.assertEqual(read_results["detail"]["fingerprint"], fp)  # type: ignore[index]

        # Holding a slow read-only connection must NOT delay record_server_metric()
        read_started = threading.Event()
        release_read = threading.Event()
        orig_open = self.store._open_read_conn

        def _slow_open_read_conn():
            conn = orig_open()
            read_started.set()
            release_read.wait(timeout=2.0)
            return conn

        self.store._open_read_conn = _slow_open_read_conn  # type: ignore[method-assign]
        try:
            reader = threading.Thread(
                target=lambda: self.store.get_overview(days=7, now=now)
            )
            reader.start()
            self.assertTrue(read_started.wait(timeout=2.0))

            t0 = time.perf_counter()
            for _ in range(50):
                self.store.record_server_metric("releases_fetch", 1, now=now)
            elapsed_ms = (time.perf_counter() - t0) * 1000.0
            self.assertLess(elapsed_ms, 50.0)
        finally:
            release_read.set()
            self.store._open_read_conn = orig_open  # type: ignore[method-assign]
            reader.join(timeout=2.0)

    def test_batched_metrics_immediate_overview_and_lossless_close(self):
        db_path = os.path.join(self.tmpdir.name, "batched.db")
        store = TelemetryStore(db_path, flush_interval_seconds=60.0)
        now = 1_760_000_000.0
        try:
            with self.assertRaises(ValueError):
                store.record_server_metric("BAD METRIC!")
            store.record_server_metric("oauth_v1_start", 0, now=now)

            store.record_server_metric("oauth_v1_start", 2, now=now)
            store.record_server_metric("oauth_v1_start", 3, now=now - 3 * 86400.0)
            store.record_server_metric("oauth_v1_start", 4, now=now - 15 * 86400.0)
            store.record_server_metric("oauth_v1_start", 9, now=now - 40 * 86400.0)
            store.record_server_metric("oauth_v2_start", 5, now=now)
            store.record_server_metric("oauth_web_login", 1, now=now - 2 * 86400.0)
            store.record_server_metric("share_create", 7, now=now)

            # Still buffered in memory before flush interval elapses
            with store._lock:
                persisted_before = store._conn.execute(
                    "SELECT COUNT(*) FROM server_metrics_daily"
                ).fetchone()[0]
            self.assertEqual(persisted_before, 0)

            ov = store.get_overview(days=7, now=now)
            self.assertEqual(ov["oauthStats"]["today_v1"], 2)
            self.assertEqual(ov["oauthStats"]["today_v2"], 5)
            self.assertEqual(ov["oauthStats"]["v1_7d"], 5)
            self.assertEqual(ov["oauthStats"]["v2_7d"], 5)
            self.assertEqual(ov["oauthStats"]["web_7d"], 1)
            self.assertEqual(ov["oauthStats"]["v1_30d"], 9)
            self.assertEqual(ov["oauthStats"]["v2_30d"], 5)
            self.assertEqual(ov["serverMetrics7d"]["oauth_v1_start"], 5)
            self.assertEqual(ov["serverMetrics7d"]["oauth_v2_start"], 5)
            self.assertEqual(ov["serverMetrics7d"]["oauth_web_login"], 1)
            self.assertEqual(ov["serverMetrics7d"]["share_create"], 7)
            self.assertEqual(ov["trend14d"][-1]["oauthV1"], 2)
            self.assertEqual(ov["trend14d"][-1]["oauthV2"], 5)
            self.assertEqual(ov["trend14d"][-4]["oauthV1"], 3)
        finally:
            store.close()

        self.assertFalse(store._maintenance_thread.is_alive())
        # close() is idempotent
        store.close()

        # Re-open and confirm all buffered metrics were durably flushed
        reopened = TelemetryStore(db_path, flush_interval_seconds=60.0)
        try:
            ov2 = reopened.get_overview(days=7, now=now)
            self.assertEqual(ov2["oauthStats"]["today_v1"], 2)
            self.assertEqual(ov2["oauthStats"]["v1_7d"], 5)
            self.assertEqual(ov2["oauthStats"]["v1_30d"], 9)
            self.assertEqual(ov2["oauthStats"]["today_v2"], 5)
            self.assertEqual(ov2["serverMetrics7d"]["share_create"], 7)
        finally:
            reopened.close()

    def test_background_metrics_flush_without_double_counting(self):
        db_path = os.path.join(self.tmpdir.name, "bg_flush.db")
        store = TelemetryStore(db_path, flush_interval_seconds=0.05)
        now = time.time()
        try:
            store.record_server_metric("oauth_v2_start", 4, now=now)
            store.record_server_metric("share_create", 3, now=now)

            deadline = time.time() + 2.0
            persisted = 0
            while time.time() < deadline:
                with store._lock:
                    persisted = int(
                        store._conn.execute(
                            "SELECT COALESCE(SUM(count), 0) FROM server_metrics_daily"
                        ).fetchone()[0]
                    )
                if persisted == 7:
                    break
                time.sleep(0.02)

            self.assertEqual(persisted, 7)
            ov = store.get_overview(days=7, now=now)
            self.assertEqual(ov["oauthStats"]["today_v2"], 4)
            self.assertEqual(ov["serverMetrics7d"]["share_create"], 3)
        finally:
            store.close()

    def test_memory_store_fallback(self):
        mem = TelemetryStore(":memory:", flush_interval_seconds=60.0)
        now = 1_760_000_000.0
        try:
            mem.record_heartbeat(
                {"installId": "mem_dev_0001", "version": "1.0.0", "platform": "linux"},
                now=now,
            )
            fp = mem.record_error(
                {
                    "installId": "mem_dev_0001",
                    "version": "1.0.0",
                    "platform": "linux",
                    "source": "app",
                    "errorType": "MemErr",
                    "message": "in-memory test",
                },
                now=now,
            )
            mem.record_server_metric("oauth_v1_start", 2, now=now)
            ov = mem.get_overview(days=7, now=now)
            self.assertEqual(ov["dau"], 1)
            self.assertEqual(ov["oauthStats"]["today_v1"], 2)
            self.assertEqual(mem.list_error_groups()["total"], 1)
            self.assertIsNotNone(mem.get_error_group_detail(fp))
            pruned = mem.prune(now=now)
            self.assertEqual(pruned["deletedServerMetrics"], 0)
        finally:
            mem.close()
        self.assertFalse(mem._maintenance_thread.is_alive())


class TelemetryAndAdminHttpTest(unittest.TestCase):
    def setUp(self):
        self.tmpdir = tempfile.TemporaryDirectory()
        self.share_dir = os.path.join(self.tmpdir.name, "shares")
        self.telemetry = TelemetryStore(os.path.join(self.tmpdir.name, "telemetry.db"))

    def tearDown(self):
        self.telemetry.close()
        self.tmpdir.cleanup()

    def _start(
        self,
        *,
        github_user_fetcher=None,
        exchanger=None,
        admin_password_hash="",
        admin_token="",
        telemetry_rate_limit_per_min=60,
        admin_failure_tracker=None,
    ):
        cfg = OAuthConfig(
            client_id="cid_admin_test",
            client_secret="csec_admin_test",
            public_base_url="https://exmind.hljup.cn",
            allowed_origins=["https://exmind.hljup.cn"],
            cookie_secret=b"admin-test-cookie-secret-987654",
            bind_host="127.0.0.1",
            port=0,
            secure_cookie=False,
            share_store_dir=self.share_dir,
            admin_github_logins=["zsdhak1"],
            admin_password_hash=admin_password_hash,
            admin_token=admin_token,
            telemetry_rate_limit_per_min=telemetry_rate_limit_per_min,
        )
        kw = {"telemetry_store": self.telemetry}
        if github_user_fetcher is not None:
            kw["github_user_fetcher"] = github_user_fetcher
        if exchanger is not None:
            kw["exchanger"] = exchanger
        if admin_failure_tracker is not None:
            kw["admin_failure_tracker"] = admin_failure_tracker
        server = create_server(cfg, **kw)
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        return server, f"http://127.0.0.1:{server.server_port}", cfg

    @staticmethod
    def _extract_cookies(headers):
        jar = SimpleCookie()
        for line in headers.get_all("Set-Cookie") or []:
            jar.load(line)
        return jar

    def test_telemetry_http_cors_limits_and_validation(self):
        server, base, _ = self._start(telemetry_rate_limit_per_min=3)
        try:
            # OPTIONS preflight allowed vs disallowed
            req_ok = Request(
                f"{base}/api/telemetry/heartbeat",
                method="OPTIONS",
                headers={"Origin": "https://exmind.hljup.cn"},
            )
            with urlopen(req_ok) as resp:
                self.assertEqual(resp.status, 204)
                self.assertEqual(
                    resp.headers["Access-Control-Allow-Origin"],
                    "https://exmind.hljup.cn",
                )
                self.assertIn("POST", resp.headers["Access-Control-Allow-Methods"])

            req_evil = Request(
                f"{base}/api/telemetry/error",
                method="OPTIONS",
                headers={"Origin": "https://evil.example"},
            )
            with urlopen(req_evil) as resp:
                self.assertEqual(resp.status, 204)
                self.assertIsNone(resp.headers.get("Access-Control-Allow-Origin"))

            # 1: valid heartbeat
            with urlopen(
                Request(
                    f"{base}/api/telemetry/heartbeat",
                    data=json.dumps(
                        {
                            "installId": "http_dev_0001",
                            "version": "1.0.1-beta.12",
                            "platform": "windows",
                            "channel": "beta",
                        }
                    ).encode("utf-8"),
                    method="POST",
                    headers={
                        "Content-Type": "application/json",
                        "Origin": "https://exmind.hljup.cn",
                    },
                )
            ) as resp:
                self.assertEqual(resp.status, 200)
                self.assertTrue(json.loads(resp.read().decode("utf-8"))["ok"])

            # 2: valid error
            with urlopen(
                Request(
                    f"{base}/api/telemetry/error",
                    data=json.dumps(
                        {
                            "installId": "http_dev_0001",
                            "version": "1.0.1-beta.12",
                            "platform": "windows",
                            "source": "sync",
                            "errorType": "HttpError",
                            "message": "502 ghp_secretToken123456",
                        }
                    ).encode("utf-8"),
                    method="POST",
                    headers={"Content-Type": "application/json"},
                )
            ) as resp:
                self.assertEqual(resp.status, 200)
                data = json.loads(resp.read().decode("utf-8"))
                self.assertTrue(data["ok"])
                self.assertRegex(data["fingerprint"], r"^[0-9a-f]{16}$")

            # 3: invalid payload -> 400
            with self.assertRaises(HTTPError) as bad_ctx:
                urlopen(
                    Request(
                        f"{base}/api/telemetry/heartbeat",
                        data=json.dumps({"installId": "x", "version": ""}).encode("utf-8"),
                        method="POST",
                        headers={"Content-Type": "application/json"},
                    )
                )
            self.assertEqual(bad_ctx.exception.code, 400)

            # 4: rate limited -> 429
            with self.assertRaises(HTTPError) as rl_ctx:
                urlopen(
                    Request(
                        f"{base}/api/telemetry/heartbeat",
                        data=json.dumps(
                            {"installId": "http_dev_0001", "version": "1.0.1"}
                        ).encode("utf-8"),
                        method="POST",
                        headers={"Content-Type": "application/json"},
                    )
                )
            self.assertEqual(rl_ctx.exception.code, 429)
        finally:
            server.shutdown()
            server.server_close()

    def test_telemetry_oversized_body_returns_413(self):
        server, base, _ = self._start()
        try:
            with self.assertRaises(HTTPError) as ctx_hb:
                urlopen(
                    Request(
                        f"{base}/api/telemetry/heartbeat",
                        data=b"x" * 9000,
                        method="POST",
                        headers={"Content-Type": "application/json"},
                    )
                )
            self.assertEqual(ctx_hb.exception.code, 413)

            with self.assertRaises(HTTPError) as ctx_err:
                urlopen(
                    Request(
                        f"{base}/api/telemetry/error",
                        data=b"x" * 25000,
                        method="POST",
                        headers={"Content-Type": "application/json"},
                    )
                )
            self.assertEqual(ctx_err.exception.code, 413)
        finally:
            server.shutdown()
            server.server_close()

    def test_admin_unauthenticated_and_github_oauth_allowlist(self):
        fake_login = ["Zsdhak1"]
        server, base, _ = self._start(
            exchanger=lambda cid, sec, code, redir: {"access_token": "gho_admin_tok"},
            github_user_fetcher=lambda tok: fake_login[0],
        )
        opener = _build_opener()
        try:
            # Unauthenticated /admin -> 302 /admin/login
            for path in ("/admin", "/admin/"):
                with self.assertRaises(HTTPError) as ctx:
                    opener.open(f"{base}{path}")
                self.assertEqual(ctx.exception.code, 302)
                self.assertEqual(ctx.exception.headers["Location"], "/admin/login")

            # Unauthenticated APIs -> 401
            for path in (
                "/admin/api/overview",
                "/admin/api/errors",
                "/admin/api/errors/0123456789abcdef",
            ):
                with self.assertRaises(HTTPError) as ctx:
                    urlopen(f"{base}{path}")
                self.assertEqual(ctx.exception.code, 401)
            with self.assertRaises(HTTPError) as ctx_post:
                urlopen(
                    Request(
                        f"{base}/admin/api/errors/0123456789abcdef/status",
                        data=b'{"status":"resolved"}',
                        method="POST",
                        headers={"Content-Type": "application/json"},
                    )
                )
            self.assertEqual(ctx_post.exception.code, 401)

            # Login page renders GitHub button with hint and no CDN links
            with urlopen(f"{base}/admin/login") as resp:
                self.assertEqual(resp.status, 200)
                self.assertEqual(resp.headers["X-Frame-Options"], "DENY")
                login_html = resp.read().decode("utf-8")
            self.assertIn("/admin/auth/github/start", login_html)
            self.assertIn("@Zsdhak1", login_html)
            self.assertNotIn("http://", login_html)
            self.assertNotIn("https://", login_html)

            # Allowed GitHub user (Zsdhak1 case-insensitive) succeeds
            with self.assertRaises(HTTPError) as start_ctx:
                opener.open(f"{base}/admin/auth/github/start")
            self.assertEqual(start_ctx.exception.code, 302)
            gh_loc = start_ctx.exception.headers["Location"]
            qs = parse_qs(urlparse(gh_loc).query)
            self.assertEqual(qs["scope"], ["read:user"])
            state = qs["state"][0]
            state_jar = self._extract_cookies(start_ctx.exception.headers)
            state_cookie = f"exmind_oauth_state={state_jar['exmind_oauth_state'].value}"

            with self.assertRaises(HTTPError) as cb_ctx:
                opener.open(
                    Request(
                        f"{base}/auth/github/callback?code=ok_code&state={state}",
                        headers={"Cookie": state_cookie},
                    )
                )
            self.assertEqual(cb_ctx.exception.code, 302)
            self.assertEqual(cb_ctx.exception.headers["Location"], "/admin")
            sess_jar = self._extract_cookies(cb_ctx.exception.headers)
            self.assertIn("exmind_admin_session", sess_jar)
            sess_cookie = (
                f"exmind_admin_session={sess_jar['exmind_admin_session'].value}"
            )

            # Dashboard renders cleanly with CSRF meta & CSP
            with urlopen(
                Request(f"{base}/admin", headers={"Cookie": sess_cookie})
            ) as resp:
                self.assertEqual(resp.status, 200)
                self.assertEqual(resp.headers["X-Frame-Options"], "DENY")
                csp = resp.headers["Content-Security-Policy"]
                self.assertIn("connect-src 'self'", csp)
                dash_html = resp.read().decode("utf-8")
            self.assertIn("ExMind 控制台", dash_html)
            self.assertIn("Zsdhak1", dash_html)
            self.assertIsNotNone(re.search(r'<meta name="admin-csrf" content="[^"]+">', dash_html))

            # Unauthorized GitHub user rejected with 403 and no session cookie
            fake_login[0] = "eviluser"
            with self.assertRaises(HTTPError) as start2_ctx:
                opener.open(f"{base}/admin/auth/github/start")
            state2 = parse_qs(urlparse(start2_ctx.exception.headers["Location"]).query)["state"][0]
            jar2 = self._extract_cookies(start2_ctx.exception.headers)
            cookie2 = f"exmind_oauth_state={jar2['exmind_oauth_state'].value}"
            with self.assertRaises(HTTPError) as cb2_ctx:
                opener.open(
                    Request(
                        f"{base}/auth/github/callback?code=ok_code&state={state2}",
                        headers={"Cookie": cookie2},
                    )
                )
            self.assertEqual(cb2_ctx.exception.code, 403)
            jar_after = self._extract_cookies(cb2_ctx.exception.headers)
            self.assertNotIn("exmind_admin_session", jar_after)
            self.assertIn("eviluser", cb2_ctx.exception.read().decode("utf-8"))
        finally:
            server.shutdown()
            server.server_close()

    def test_admin_password_login_csrf_lockout_metrics_and_error_actions(self):
        pw_hash = _pbkdf2_hash("s3cret-pass!")
        fake_now = [5000.0]
        tracker = _VerifyFailureTracker(clock=lambda: fake_now[0])
        server, base, cfg = self._start(
            admin_password_hash=pw_hash,
            admin_failure_tracker=tracker,
        )
        opener = _build_opener()
        try:
            # Verify sha256: and admin_token helpers too
            cfg_sha = OAuthConfig(
                client_id="",
                client_secret="",
                public_base_url="https://exmind.hljup.cn",
                allowed_origins=["https://exmind.hljup.cn"],
                cookie_secret=b"k",
                admin_password_hash="sha256:" + hashlib.sha256(b"abc").hexdigest(),
                admin_token="tok_xyz",
            )
            self.assertTrue(cfg_sha.verify_admin_password("abc"))
            self.assertTrue(cfg_sha.verify_admin_password("tok_xyz"))
            self.assertFalse(cfg_sha.verify_admin_password(""))
            self.assertFalse(cfg_sha.verify_admin_password("wrong"))
            self.assertTrue(cfg.verify_admin_password("s3cret-pass!"))

            # Fetch login CSRF
            with urlopen(f"{base}/admin/login") as resp:
                login_html = resp.read().decode("utf-8")
                jar = self._extract_cookies(resp.headers)
            csrf_cookie = (
                f"exmind_admin_login_csrf={jar['exmind_admin_login_csrf'].value}"
            )
            csrf_token = re.search(
                r'name="csrf_token"\s+value="([^"]+)"', login_html
            ).group(1)

            # CSRF mismatch -> 403
            with self.assertRaises(HTTPError) as csrf_ctx:
                opener.open(
                    Request(
                        f"{base}/admin/login",
                        data=urlencode(
                            {"csrf_token": "wrong", "password": "s3cret-pass!"}
                        ).encode("utf-8"),
                        method="POST",
                        headers={
                            "Content-Type": "application/x-www-form-urlencoded",
                            "Cookie": csrf_cookie,
                        },
                    )
                )
            self.assertEqual(csrf_ctx.exception.code, 403)

            # Wrong passwords -> 401 (with IP backoff from 3rd failure), then 429 on 5th (CSRF lockout)
            for i in range(5):
                with self.assertRaises(HTTPError) as bad_ctx:
                    opener.open(
                        Request(
                            f"{base}/admin/login",
                            data=urlencode(
                                {"csrf_token": csrf_token, "password": "nope"}
                            ).encode("utf-8"),
                            method="POST",
                            headers={
                                "Content-Type": "application/x-www-form-urlencoded",
                                "Cookie": csrf_cookie,
                            },
                        )
                    )
                if i < 2:
                    self.assertEqual(bad_ctx.exception.code, 401)
                elif i < 4:
                    self.assertEqual(bad_ctx.exception.code, 401)
                    self.assertIsNotNone(bad_ctx.exception.headers.get("Retry-After"))
                else:
                    self.assertEqual(bad_ctx.exception.code, 429)
                # Refresh CSRF token while keeping same sid cookie
                bad_jar = self._extract_cookies(bad_ctx.exception.headers)
                csrf_cookie = (
                    f"exmind_admin_login_csrf={bad_jar['exmind_admin_login_csrf'].value}"
                )
                csrf_token = re.search(
                    r'name="csrf_token"\s+value="([^"]+)"',
                    bad_ctx.exception.read().decode("utf-8"),
                ).group(1)
                if i == 2:
                    # Immediate retry while IP backoff is active -> 429
                    with self.assertRaises(HTTPError) as backoff_ctx:
                        opener.open(
                            Request(
                                f"{base}/admin/login",
                                data=urlencode(
                                    {"csrf_token": csrf_token, "password": "nope"}
                                ).encode("utf-8"),
                                method="POST",
                                headers={
                                    "Content-Type": "application/x-www-form-urlencoded",
                                    "Cookie": csrf_cookie,
                                },
                            )
                        )
                    self.assertEqual(backoff_ctx.exception.code, 429)
                    bk_jar = self._extract_cookies(backoff_ctx.exception.headers)
                    csrf_cookie = (
                        f"exmind_admin_login_csrf={bk_jar['exmind_admin_login_csrf'].value}"
                    )
                    csrf_token = re.search(
                        r'name="csrf_token"\s+value="([^"]+)"',
                        backoff_ctx.exception.read().decode("utf-8"),
                    ).group(1)
                fake_now[0] += 120.0

            # Correct password succeeds on a fresh login page
            with urlopen(f"{base}/admin/login") as resp:
                fresh_html = resp.read().decode("utf-8")
                fresh_jar = self._extract_cookies(resp.headers)
            fresh_cookie = (
                f"exmind_admin_login_csrf={fresh_jar['exmind_admin_login_csrf'].value}"
            )
            fresh_csrf = re.search(
                r'name="csrf_token"\s+value="([^"]+)"', fresh_html
            ).group(1)

            with self.assertRaises(HTTPError) as ok_ctx:
                opener.open(
                    Request(
                        f"{base}/admin/login",
                        data=urlencode(
                            {"csrf_token": fresh_csrf, "password": "s3cret-pass!"}
                        ).encode("utf-8"),
                        method="POST",
                        headers={
                            "Content-Type": "application/x-www-form-urlencoded",
                            "Cookie": fresh_cookie,
                        },
                    )
                )
            self.assertEqual(ok_ctx.exception.code, 302)
            self.assertEqual(ok_ctx.exception.headers["Location"], "/admin")
            sess_jar = self._extract_cookies(ok_ctx.exception.headers)
            sess_cookie = (
                f"exmind_admin_session={sess_jar['exmind_admin_session'].value}"
            )

            # Extract dashboard CSRF
            with urlopen(
                Request(f"{base}/admin", headers={"Cookie": sess_cookie})
            ) as resp:
                dash_html = resp.read().decode("utf-8")
            admin_csrf = re.search(
                r'<meta name="admin-csrf" content="([^"]+)">', dash_html
            ).group(1)

            # Trigger real server metrics across endpoints
            urlopen(
                Request(
                    f"{base}/auth/github/native/start",
                    data=b'{"platform":"android"}',
                    method="POST",
                    headers={"Content-Type": "application/json"},
                )
            ).close()
            urlopen(
                Request(
                    f"{base}/auth/github/native/v2/start",
                    data=b'{"platform":"windows"}',
                    method="POST",
                    headers={"Content-Type": "application/json"},
                )
            ).close()
            urlopen(
                Request(
                    f"{base}/api/share",
                    data=json.dumps(
                        {"project": {"nodes": {"r": {"id": "r"}}}, "title": "t"}
                    ).encode("utf-8"),
                    method="POST",
                    headers={"Content-Type": "application/json"},
                )
            ).close()

            # Check /admin/api/overview
            with urlopen(
                Request(
                    f"{base}/admin/api/overview?days=7",
                    headers={"Cookie": sess_cookie},
                )
            ) as resp:
                ov = json.loads(resp.read().decode("utf-8"))
            self.assertTrue(ov["ok"])
            self.assertEqual(ov["oauthStats"]["v1_7d"], 1)
            self.assertEqual(ov["oauthStats"]["v2_7d"], 1)
            self.assertEqual(ov["serverMetrics7d"]["oauth_v1_start"], 1)
            self.assertEqual(ov["serverMetrics7d"]["oauth_v2_start"], 1)
            self.assertEqual(ov["serverMetrics7d"]["share_create"], 1)
            self.assertEqual(ov["shareCount"], 1)
            self.assertGreater(ov["shareBytes"], 0)
            for key in (
                "uptimeSeconds",
                "shareFileCount",
                "shareFileBytes",
                "telemetryDbBytes",
                "allowLegacyNativeOAuth",
                "releaseCacheWarm",
                "now",
            ):
                self.assertIn(key, ov)

            # Ingest error and test detail + CSRF-protected status update
            fp = self.telemetry.record_error(
                {
                    "installId": "admin_err_001",
                    "version": "1.0.1-beta.12",
                    "platform": "windows",
                    "source": "sync",
                    "errorType": "SyncError",
                    "message": "boom",
                }
            )
            with urlopen(
                Request(
                    f"{base}/admin/api/errors/{fp}",
                    headers={"Cookie": sess_cookie},
                )
            ) as resp:
                detail = json.loads(resp.read().decode("utf-8"))
            self.assertEqual(detail["fingerprint"], fp)

            with self.assertRaises(HTTPError) as missing_fp_ctx:
                urlopen(
                    Request(
                        f"{base}/admin/api/errors/0000000000000000",
                        headers={"Cookie": sess_cookie},
                    )
                )
            self.assertEqual(missing_fp_ctx.exception.code, 404)

            # Missing CSRF -> 403
            with self.assertRaises(HTTPError) as no_csrf_ctx:
                urlopen(
                    Request(
                        f"{base}/admin/api/errors/{fp}/status",
                        data=b'{"status":"resolved"}',
                        method="POST",
                        headers={
                            "Content-Type": "application/json",
                            "Cookie": sess_cookie,
                        },
                    )
                )
            self.assertEqual(no_csrf_ctx.exception.code, 403)

            # Valid CSRF -> 200
            with urlopen(
                Request(
                    f"{base}/admin/api/errors/{fp}/status",
                    data=b'{"status":"resolved"}',
                    method="POST",
                    headers={
                        "Content-Type": "application/json",
                        "Cookie": sess_cookie,
                        "X-Admin-Csrf": admin_csrf,
                    },
                )
            ) as resp:
                res = json.loads(resp.read().decode("utf-8"))
            self.assertTrue(res["ok"])
            self.assertEqual(res["status"], "resolved")

            # Logout without CSRF -> 403; with CSRF -> 200 & Max-Age=0
            with self.assertRaises(HTTPError) as lo_bad_ctx:
                urlopen(
                    Request(
                        f"{base}/admin/logout",
                        data=b"",
                        method="POST",
                        headers={"Cookie": sess_cookie},
                    )
                )
            self.assertEqual(lo_bad_ctx.exception.code, 403)

            with urlopen(
                Request(
                    f"{base}/admin/logout",
                    data=b"",
                    method="POST",
                    headers={"Cookie": sess_cookie, "X-Admin-Csrf": admin_csrf},
                )
            ) as resp:
                self.assertEqual(resp.status, 200)
                self.assertIn("Max-Age=0", resp.headers["Set-Cookie"])
        finally:
            server.shutdown()
            server.server_close()

    def test_admin_ui_escapes_html_injection(self):
        login_html = render_admin_login_html(
            github_enabled=True,
            password_enabled=True,
            csrf_token='a" onclick="alert(1)',
            error_message="<script>alert(1)</script>",
            admin_github_hint="<img src=x onerror=alert(2)>",
        ).decode("utf-8")
        self.assertNotIn("<script>alert(1)</script>", login_html)
        self.assertNotIn("<img src=x onerror=alert(2)>", login_html)
        self.assertNotIn('" onclick="alert(1)', login_html)
        self.assertIn("&lt;script&gt;", login_html)

        dash_html = render_admin_dashboard_html(
            admin_sub="<b>sub</b>",
            auth_method="<i>m</i>",
            csrf_token='t"><script>x</script>',
        ).decode("utf-8")
        self.assertNotIn("<b>sub</b>", dash_html)
        self.assertNotIn("<i>m</i>", dash_html)
        self.assertNotIn('"><script>x</script>', dash_html)


if __name__ == "__main__":
    unittest.main()
