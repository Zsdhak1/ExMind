#!/usr/bin/env python3
"""Zero-dependency stateless GitHub OAuth 2.0 Authorization Code server for ExMind Web.

Designed to sit behind Caddy on the same domain (e.g. https://exmind.hljup.cn)
and run under systemd with minimal memory overhead (~15-20 MB RSS).

Security properties:
- Client Secret stays strictly in server environment variables; never returned or logged.
- Access tokens are never written to disk, database, or logs.
- CSRF protection via HMAC-SHA256-signed HttpOnly; Secure; SameSite=Lax state cookie.
- Cross-tab / login-CSRF protection via caller-supplied nonce echoed back over postMessage.
- postMessage strictly targets a validated origin in ALLOWED_ORIGINS (never '*').
- Strict Content-Security-Policy, Referrer-Policy: no-referrer, and Cache-Control: no-store.
"""

from __future__ import annotations

import base64
from collections import deque
import hashlib
import hmac
import html
import json
import os
import re
import secrets
import sys
import tempfile
import threading
import time
from datetime import datetime, timezone
from http import HTTPStatus
from http.cookies import SimpleCookie
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from typing import Any, Callable
from urllib.error import HTTPError, URLError
from urllib.parse import parse_qs, quote, unquote, urlencode, urlparse
from urllib.request import Request, urlopen

from admin_ui import render_admin_dashboard_html, render_admin_login_html
from telemetry_store import TelemetryStore

GITHUB_AUTHORIZE_URL = "https://github.com/login/oauth/authorize"
GITHUB_TOKEN_URL = "https://github.com/login/oauth/access_token"
GITHUB_USER_URL = "https://api.github.com/user"
STATE_COOKIE_NAME = "exmind_oauth_state"
NATIVE_VERIFY_CSRF_COOKIE_NAME = "exmind_native_verify_csrf"
ADMIN_SESSION_COOKIE_NAME = "exmind_admin_session"
ADMIN_LOGIN_CSRF_COOKIE_NAME = "exmind_admin_login_csrf"
ADMIN_SESSION_TTL_SECONDS = 86400
ADMIN_LOGIN_RATE_LIMIT_PER_MIN = 15
TELEMETRY_HEARTBEAT_MAX_BYTES = 8192
TELEMETRY_ERROR_MAX_BYTES = 24576
ADMIN_ERROR_FP_PATH_PATTERN = re.compile(r"^/admin/api/errors/([A-Za-z0-9_-]{1,64})$")
ADMIN_ERROR_STATUS_PATH_PATTERN = re.compile(
    r"^/admin/api/errors/([A-Za-z0-9_-]{1,64})/status$"
)
ADMIN_LOGIN_CSP = (
    "default-src 'none'; style-src 'unsafe-inline'; "
    "base-uri 'none'; form-action 'self'; frame-ancestors 'none'"
)
ADMIN_CSP = (
    "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; "
    "img-src 'self' data:; connect-src 'self'; base-uri 'none'; form-action 'self'"
)
STATE_TTL_SECONDS = 600
NATIVE_SESSION_TTL_SECONDS = 300
NATIVE_COMPLETED_TTL_SECONDS = 120
NATIVE_MAX_SESSIONS = 2000
NATIVE_POLL_INTERVAL_MS = 1200
NATIVE_USER_CODE_ALPHABET = "0123456789ABCDEFGHJKMNPQRSTVWXYZ"
NATIVE_USER_CODE_LENGTH = 8
NATIVE_VERIFY_MAX_FAILURES_PER_CSRF_SESSION = 5
NATIVE_VERIFY_FAILURE_WINDOW_SECONDS = 300.0
NATIVE_VERIFY_MAX_BACKOFF_SECONDS = 60.0
NONCE_PATTERN = re.compile(r"^[A-Za-z0-9_-]{8,128}$")
NATIVE_SESSION_ID_PATTERN = re.compile(r"^[A-Za-z0-9_-]{16,96}$")


def _generate_native_user_code() -> str:
    raw = "".join(
        secrets.choice(NATIVE_USER_CODE_ALPHABET) for _ in range(NATIVE_USER_CODE_LENGTH)
    )
    return f"{raw[:4]}-{raw[4:]}"


def _normalize_native_user_code(raw: str) -> str:
    return re.sub(r"[\s-]+", "", (raw or "").strip().upper())
SHARE_ID_PATTERN = re.compile(r"^[A-Za-z0-9_-]{6,32}$")
SHARE_PRUNE_INTERVAL_SECONDS = 60.0
SAFE_INLINE_FILE_MIMES = frozenset(
    {
        "application/pdf",
        "image/png",
        "image/jpeg",
        "image/webp",
        "image/gif",
        "text/plain",
        "text/markdown",
        "application/json",
        "text/csv",
    }
)
DEFAULT_MIME_BY_EXT = {
    ".pdf": "application/pdf",
    ".png": "image/png",
    ".jpg": "image/jpeg",
    ".jpeg": "image/jpeg",
    ".webp": "image/webp",
    ".gif": "image/gif",
    ".txt": "text/plain",
    ".md": "text/markdown",
    ".markdown": "text/markdown",
    ".json": "application/json",
    ".csv": "text/csv",
}


def _sanitize_share_file_name(raw_name: str) -> str:
    decoded = unquote(raw_name or "").replace("\\", "/").strip()
    if "/" in decoded:
        decoded = decoded.rsplit("/", 1)[-1]
    cleaned = re.sub(r"[\x00-\x1f\x7f<>:\"/\\|?*]+", "_", decoded).strip()
    while ".." in cleaned:
        cleaned = cleaned.replace("..", "_")
    cleaned = cleaned.strip(". ")
    if not cleaned:
        return "file.bin"
    if len(cleaned) <= 180:
        return cleaned
    dot = cleaned.rfind(".")
    if 0 < dot and len(cleaned) - dot <= 16:
        ext = cleaned[dot:]
        return f"{cleaned[:180 - len(ext)]}{ext}"
    return cleaned[:180]


def _normalize_share_mime(raw_mime: str, file_name: str) -> str:
    base = (raw_mime or "").split(";", 1)[0].strip().lower()
    if base and re.match(r"^[a-z0-9.+-]+/[a-z0-9.+-]+$", base):
        if base == "text/x-markdown":
            return "text/markdown"
        return base
    dot = file_name.rfind(".")
    if dot >= 0:
        ext = file_name[dot:].lower()
        inferred = DEFAULT_MIME_BY_EXT.get(ext)
        if inferred:
            return inferred
    return "application/octet-stream"

TokenExchanger = Callable[[str, str, str, str], dict[str, Any]]
GithubUserFetcher = Callable[[str], str]
ReleaseFetcher = Callable[
    [str, str | None, str | None],
    tuple[int, list[dict[str, Any]] | None, str | None],
]


def default_fetch_github_user(access_token: str) -> str:
    req = Request(
        GITHUB_USER_URL,
        method="GET",
        headers={
            "Authorization": f"Bearer {access_token}",
            "Accept": "application/vnd.github+json",
            "User-Agent": "ExMind-OAuth-Server",
        },
    )
    with urlopen(req, timeout=8) as resp:
        raw = resp.read().decode("utf-8")
    data = json.loads(raw)
    if not isinstance(data, dict):
        return ""
    return str(data.get("login") or "").strip()


def _trim_release_payload(raw_items: list[Any]) -> list[dict[str, Any]]:
    trimmed: list[dict[str, Any]] = []
    for item in raw_items:
        if not isinstance(item, dict):
            continue
        raw_assets = item.get("assets")
        assets: list[dict[str, Any]] = []
        if isinstance(raw_assets, list):
            for asset in raw_assets:
                if not isinstance(asset, dict):
                    continue
                entry: dict[str, Any] = {
                    "name": str(asset.get("name") or ""),
                    "browser_download_url": str(
                        asset.get("browser_download_url") or ""
                    ),
                    "size": int(asset.get("size") or 0),
                }
                digest = asset.get("digest")
                if isinstance(digest, str) and digest.strip():
                    entry["digest"] = digest.strip()
                assets.append(entry)
        trimmed.append(
            {
                "tag_name": str(item.get("tag_name") or ""),
                "name": str(item.get("name") or ""),
                "body": str(item.get("body") or ""),
                "published_at": str(item.get("published_at") or ""),
                "html_url": str(item.get("html_url") or ""),
                "prerelease": bool(item.get("prerelease")),
                "draft": bool(item.get("draft")),
                "assets": assets,
            }
        )
    return trimmed


def default_fetch_releases(
    repo: str,
    etag: str | None = None,
    token: str | None = None,
) -> tuple[int, list[dict[str, Any]] | None, str | None]:
    headers = {
        "Accept": "application/vnd.github+json",
        "User-Agent": "ExMind-Release-Cache/1.0",
    }
    if etag:
        headers["If-None-Match"] = etag
    if token:
        headers["Authorization"] = f"Bearer {token.strip()}"
    url = f"https://api.github.com/repos/{repo.strip()}/releases?per_page=20"
    req = Request(url, method="GET", headers=headers)
    try:
        with urlopen(req, timeout=12) as resp:
            raw = resp.read().decode("utf-8")
            new_etag = resp.headers.get("ETag")
        decoded = json.loads(raw)
        if not isinstance(decoded, list):
            return 502, None, None
        return 200, _trim_release_payload(decoded), new_etag
    except HTTPError as exc:
        if exc.code == HTTPStatus.NOT_MODIFIED:
            return 304, None, exc.headers.get("ETag") or etag
        return exc.code, None, None
    except (URLError, TimeoutError, ValueError, OSError):
        return 502, None, None


class ReleaseCacheStore:
    """Thread-safe in-memory cache proxy for GitHub Releases with ETag/304 & stale fallback."""

    def __init__(
        self,
        repo: str,
        *,
        ttl_seconds: int = 180,
        token: str = "",
        fetcher: ReleaseFetcher = default_fetch_releases,
        clock: Callable[[], float] = time.monotonic,
    ) -> None:
        self._repo = repo.strip() or "Zsdhak1/ExMind"
        self._ttl_seconds = max(5, int(ttl_seconds))
        self._token = token.strip()
        self._fetcher = fetcher
        self._clock = clock
        self._lock = threading.Lock()
        self._cached_releases: list[dict[str, Any]] | None = None
        self._upstream_etag: str | None = None
        self._fetched_at: float | None = None
        self._refreshing = False
        self._refresh_event: threading.Event | None = None
        self._last_error_status = int(HTTPStatus.BAD_GATEWAY)

    @staticmethod
    def _etag_matches(client_etag: str | None, current_etag: str) -> bool:
        if not client_etag:
            return False
        target = current_etag.strip()
        if target.startswith("W/"):
            target = target[2:].strip()
        for part in client_etag.split(","):
            candidate = part.strip()
            if candidate == "*":
                return True
            if candidate.startswith("W/"):
                candidate = candidate[2:].strip()
            if candidate == target:
                return True
        return False

    def get_releases(
        self,
        *,
        latest_only: bool = False,
        per_page: int = 20,
        client_etag: str | None = None,
    ) -> tuple[int, Any, str | None, str]:
        safe_per_page = max(1, min(20, int(per_page)))
        do_fetch = False
        refresh_event: threading.Event | None = None
        wait_event: threading.Event | None = None
        upstream_etag: str | None = None
        cache_state = "hit"
        releases: list[dict[str, Any]] = []

        with self._lock:
            now = self._clock()
            has_cache = self._cached_releases is not None
            is_fresh = (
                has_cache
                and self._fetched_at is not None
                and (now - self._fetched_at) < self._ttl_seconds
            )
            if is_fresh:
                cache_state = "hit"
                releases = self._cached_releases or []
            elif self._refreshing:
                if has_cache:
                    cache_state = "stale"
                    releases = self._cached_releases or []
                else:
                    wait_event = self._refresh_event
            else:
                self._refreshing = True
                refresh_event = threading.Event()
                self._refresh_event = refresh_event
                upstream_etag = self._upstream_etag
                do_fetch = True

        if wait_event is not None:
            wait_event.wait()
            with self._lock:
                if self._cached_releases is not None:
                    now_after = self._clock()
                    is_fresh_after = (
                        self._fetched_at is not None
                        and (now_after - self._fetched_at) < self._ttl_seconds
                    )
                    cache_state = "hit" if is_fresh_after else "stale"
                    releases = self._cached_releases
                else:
                    err_status = self._last_error_status
                    return (
                        HTTPStatus.BAD_GATEWAY,
                        {
                            "ok": False,
                            "error": "upstream_failed",
                            "message": f"获取 GitHub 发布列表失败（HTTP {err_status}）",
                        },
                        None,
                        "error",
                    )
        elif do_fetch:
            assert refresh_event is not None
            try:
                status, fetched, new_etag = self._fetcher(
                    self._repo,
                    upstream_etag,
                    self._token or None,
                )
                trimmed = (
                    _trim_release_payload(fetched)
                    if status == 200 and isinstance(fetched, list)
                    else None
                )
            except Exception:
                with self._lock:
                    self._refreshing = False
                    if self._refresh_event is refresh_event:
                        self._refresh_event = None
                    refresh_event.set()
                raise

            error_status: int | None = None
            with self._lock:
                finish_now = self._clock()
                has_cache_now = self._cached_releases is not None
                if status == 304 and has_cache_now:
                    self._fetched_at = finish_now
                    if new_etag:
                        self._upstream_etag = new_etag
                    cache_state = "revalidated"
                    releases = self._cached_releases or []
                elif status == 200 and trimmed is not None:
                    self._cached_releases = trimmed
                    self._upstream_etag = new_etag
                    self._fetched_at = finish_now
                    cache_state = "miss"
                    releases = trimmed
                elif has_cache_now:
                    cache_state = "stale"
                    releases = self._cached_releases or []
                else:
                    self._last_error_status = status
                    error_status = status
                self._refreshing = False
                if self._refresh_event is refresh_event:
                    self._refresh_event = None
                refresh_event.set()

            if error_status is not None:
                return (
                    HTTPStatus.BAD_GATEWAY,
                    {
                        "ok": False,
                        "error": "upstream_failed",
                        "message": f"获取 GitHub 发布列表失败（HTTP {error_status}）",
                    },
                    None,
                    "error",
                )

        if latest_only:
            chosen: dict[str, Any] | None = None
            for item in releases:
                if item.get("draft") or item.get("prerelease"):
                    continue
                chosen = item
                break
            if chosen is None:
                payload: Any = {
                    "ok": False,
                    "error": "not_found",
                    "message": "No stable release found",
                }
                raw_bytes = json.dumps(
                    payload, ensure_ascii=False, sort_keys=True
                ).encode("utf-8")
                etag = f'"{hashlib.sha256(raw_bytes).hexdigest()[:24]}"'
                return HTTPStatus.NOT_FOUND, payload, etag, cache_state
            payload = chosen
        else:
            payload = releases[:safe_per_page]

        raw_bytes = json.dumps(
            payload, ensure_ascii=False, sort_keys=True
        ).encode("utf-8")
        etag = f'"{hashlib.sha256(raw_bytes).hexdigest()[:24]}"'
        if self._etag_matches(client_etag, etag):
            return HTTPStatus.NOT_MODIFIED, None, etag, cache_state
        return HTTPStatus.OK, payload, etag, cache_state

    def is_warm(self) -> bool:
        with self._lock:
            return self._cached_releases is not None


def _b64u_encode(raw: bytes) -> str:
    return base64.urlsafe_b64encode(raw).rstrip(b"=").decode("ascii")


def _b64u_decode(text: str) -> bytes:
    padding = "=" * (-len(text) % 4)
    return base64.urlsafe_b64decode(text + padding)


def _safe_json_for_script(obj: dict[str, Any]) -> str:
    # Escape characters that could break out of an inline <script> block.
    return (
        json.dumps(obj, ensure_ascii=True)
        .replace("<", "\\u003c")
        .replace(">", "\\u003e")
        .replace("&", "\\u0026")
        .replace("\u2028", "\\u2028")
        .replace("\u2029", "\\u2029")
    )


def _normalize_origin(raw: str) -> str | None:
    parsed = urlparse(raw.strip())
    if parsed.scheme not in ("http", "https") or not parsed.netloc:
        return None
    if parsed.path not in ("", "/") or parsed.query or parsed.fragment:
        return None
    return f"{parsed.scheme}://{parsed.netloc}"


class OAuthConfig:
    def __init__(
        self,
        *,
        client_id: str,
        client_secret: str,
        public_base_url: str,
        allowed_origins: list[str],
        cookie_secret: bytes,
        scope: str = "repo",
        bind_host: str = "127.0.0.1",
        port: int = 8788,
        secure_cookie: bool = True,
        share_store_dir: str | None = None,
        share_max_bytes: int = 5 * 1024 * 1024,
        share_max_count: int = 500,
        share_max_total_bytes: int = 256 * 1024 * 1024,
        share_rate_limit_per_min: int = 20,
        native_start_rate_limit_per_min: int = 30,
        native_verify_rate_limit_per_min: int = 15,
        allow_legacy_native_oauth: bool = True,
        share_default_ttl_hours: int = 72,
        share_max_ttl_hours: int = 168,
        share_file_store_dir: str | None = None,
        share_file_max_bytes: int = 15 * 1024 * 1024,
        share_file_max_count: int = 300,
        share_file_max_total_bytes: int = 512 * 1024 * 1024,
        share_file_rate_limit_per_min: int = 30,
        release_repo: str = "Zsdhak1/ExMind",
        release_cache_ttl_seconds: int = 180,
        github_release_token: str = "",
        admin_github_logins: list[str] | None = None,
        admin_password_hash: str = "",
        admin_token: str = "",
        telemetry_db_path: str | None = None,
        telemetry_rate_limit_per_min: int = 60,
    ) -> None:
        self.client_id = client_id.strip()
        self.client_secret = client_secret.strip()
        self.public_base_url = public_base_url.strip().rstrip("/")
        self.allowed_origins = allowed_origins
        self.cookie_secret = cookie_secret
        self.scope = scope.strip() or "repo"
        self.bind_host = bind_host
        self.port = port
        self.secure_cookie = secure_cookie
        default_dir = os.environ.get("SHARE_STORE_DIR", "/var/lib/exmind-shares")
        self.share_store_dir = (
            share_store_dir.strip() if share_store_dir is not None else default_dir.strip()
        ) or os.path.join(tempfile.gettempdir(), "exmind-shares")
        self.share_max_bytes = max(1024, int(share_max_bytes))
        self.share_max_count = max(1, int(share_max_count))
        self.share_max_total_bytes = max(1, int(share_max_total_bytes))
        self.share_rate_limit_per_min = max(1, int(share_rate_limit_per_min))
        self.native_start_rate_limit_per_min = max(1, int(native_start_rate_limit_per_min))
        self.native_verify_rate_limit_per_min = max(1, int(native_verify_rate_limit_per_min))
        self.allow_legacy_native_oauth = bool(allow_legacy_native_oauth)
        self.share_default_ttl_hours = max(1, int(share_default_ttl_hours))
        self.share_max_ttl_hours = max(
            self.share_default_ttl_hours, int(share_max_ttl_hours)
        )
        default_file_dir = os.environ.get("SHARE_FILE_STORE_DIR", "").strip()
        resolved_file_dir = (
            share_file_store_dir.strip()
            if share_file_store_dir is not None
            else default_file_dir
        )
        self.share_file_store_dir = resolved_file_dir or os.path.join(
            self.share_store_dir, "files"
        )
        self.share_file_max_bytes = max(1024, int(share_file_max_bytes))
        self.share_file_max_count = max(1, int(share_file_max_count))
        self.share_file_max_total_bytes = max(1, int(share_file_max_total_bytes))
        self.share_file_rate_limit_per_min = max(1, int(share_file_rate_limit_per_min))
        self.release_repo = release_repo.strip() or "Zsdhak1/ExMind"
        self.release_cache_ttl_seconds = max(5, int(release_cache_ttl_seconds))
        self.github_release_token = github_release_token.strip()
        raw_logins = ["zsdhak1"] if admin_github_logins is None else admin_github_logins
        self.admin_github_logins = [
            item.strip().lower() for item in raw_logins if item and item.strip()
        ]
        self.admin_password_hash = admin_password_hash.strip()
        self.admin_token = admin_token.strip()
        resolved_telemetry = (
            telemetry_db_path.strip() if telemetry_db_path is not None else ""
        )
        self.telemetry_db_path = resolved_telemetry or os.path.join(
            self.share_store_dir, "telemetry.db"
        )
        self.telemetry_rate_limit_per_min = max(1, int(telemetry_rate_limit_per_min))

    @property
    def admin_github_enabled(self) -> bool:
        return bool(self.is_configured and self.admin_github_logins)

    @property
    def admin_password_enabled(self) -> bool:
        return bool(self.admin_password_hash or self.admin_token)

    def _admin_signing_key(self) -> bytes:
        return hmac.new(
            self.cookie_secret, b"exmind-admin-session-v1", hashlib.sha256
        ).digest()

    def sign_admin_session(
        self,
        *,
        sub: str,
        method: str,
        csrf: str | None = None,
        ttl_seconds: int = ADMIN_SESSION_TTL_SECONDS,
    ) -> str:
        payload = {
            "typ": "admin",
            "sub": sub,
            "method": method,
            "csrf": csrf or secrets.token_urlsafe(32),
            "exp": int(time.time()) + ttl_seconds,
        }
        raw = json.dumps(payload, separators=(",", ":"), sort_keys=True).encode("utf-8")
        encoded = _b64u_encode(raw)
        sig = hmac.new(
            self._admin_signing_key(), encoded.encode("ascii"), hashlib.sha256
        ).digest()
        return f"{encoded}.{_b64u_encode(sig)}"

    def verify_admin_session(self, token: str) -> dict[str, Any] | None:
        if "." not in token:
            return None
        encoded, sig_b64 = token.split(".", 1)
        expected_sig = _b64u_encode(
            hmac.new(
                self._admin_signing_key(), encoded.encode("ascii"), hashlib.sha256
            ).digest()
        )
        if not hmac.compare_digest(expected_sig, sig_b64):
            return None
        try:
            payload = json.loads(_b64u_decode(encoded).decode("utf-8"))
        except (ValueError, UnicodeDecodeError):
            return None
        if not isinstance(payload, dict) or payload.get("typ") != "admin":
            return None
        exp = payload.get("exp")
        if not isinstance(exp, (int, float)) or time.time() > exp:
            return None
        if (
            not isinstance(payload.get("sub"), str)
            or not payload["sub"]
            or not isinstance(payload.get("method"), str)
            or not payload["method"]
            or not isinstance(payload.get("csrf"), str)
            or not payload["csrf"]
        ):
            return None
        return payload

    def verify_admin_password(self, candidate: str) -> bool:
        if not candidate:
            return False
        matched = False
        pw_hash = self.admin_password_hash
        if pw_hash.startswith("pbkdf2_sha256$"):
            parts = pw_hash.split("$")
            if len(parts) == 4:
                try:
                    iters = int(parts[1])
                    salt = parts[2]
                    expected_hex = parts[3].lower()
                    if 1000 <= iters <= 2_000_000 and salt and expected_hex:
                        derived = hashlib.pbkdf2_hmac(
                            "sha256",
                            candidate.encode("utf-8"),
                            salt.encode("utf-8"),
                            iters,
                        ).hex()
                        if hmac.compare_digest(derived, expected_hex):
                            matched = True
                except (ValueError, OverflowError):
                    pass
        elif pw_hash.startswith("sha256:"):
            expected_hex = pw_hash[len("sha256:"):].strip().lower()
            if expected_hex:
                actual_hex = hashlib.sha256(candidate.encode("utf-8")).hexdigest()
                if hmac.compare_digest(actual_hex, expected_hex):
                    matched = True
        if self.admin_token and hmac.compare_digest(self.admin_token, candidate):
            matched = True
        return matched

    @property
    def is_configured(self) -> bool:
        return bool(self.client_id and self.client_secret and self.public_base_url)

    @property
    def callback_url(self) -> str:
        return f"{self.public_base_url}/auth/github/callback"

    def resolve_allowed_origin(self, candidate: str | None) -> str | None:
        if not self.allowed_origins:
            return None
        if candidate is None or not candidate.strip():
            return self.allowed_origins[0]
        normalized = _normalize_origin(candidate)
        if normalized is None:
            return None
        if normalized in self.allowed_origins:
            return normalized
        return None

    def sign_state_cookie(self, payload: dict[str, Any]) -> str:
        raw = json.dumps(payload, separators=(",", ":"), sort_keys=True).encode("utf-8")
        encoded = _b64u_encode(raw)
        sig = hmac.new(self.cookie_secret, encoded.encode("ascii"), hashlib.sha256).digest()
        return f"{encoded}.{_b64u_encode(sig)}"

    def verify_state_cookie(self, token: str) -> dict[str, Any] | None:
        if "." not in token:
            return None
        encoded, sig_b64 = token.split(".", 1)
        expected_sig = _b64u_encode(
            hmac.new(self.cookie_secret, encoded.encode("ascii"), hashlib.sha256).digest()
        )
        if not hmac.compare_digest(expected_sig, sig_b64):
            return None
        try:
            payload = json.loads(_b64u_decode(encoded).decode("utf-8"))
        except (ValueError, UnicodeDecodeError):
            return None
        if not isinstance(payload, dict):
            return None
        exp = payload.get("exp")
        if not isinstance(exp, (int, float)) or time.time() > exp:
            return None
        return payload

    @classmethod
    def from_env(cls) -> "OAuthConfig":
        public_base = os.environ.get("PUBLIC_BASE_URL", "https://exmind.hljup.cn").strip().rstrip("/")
        raw_origins = os.environ.get("ALLOWED_ORIGINS", public_base)
        allowed: list[str] = []
        for item in raw_origins.split(","):
            norm = _normalize_origin(item)
            if norm and norm not in allowed:
                allowed.append(norm)
        if not allowed:
            norm_base = _normalize_origin(public_base)
            if norm_base:
                allowed.append(norm_base)

        raw_cookie_secret = os.environ.get("COOKIE_SECRET", "").strip()
        cookie_secret = (
            raw_cookie_secret.encode("utf-8")
            if raw_cookie_secret
            else secrets.token_bytes(32)
        )
        secure_flag = os.environ.get("SECURE_COOKIE", "").strip().lower()
        secure_cookie = (
            secure_flag not in ("0", "false", "no")
            if secure_flag
            else public_base.startswith("https://")
        )
        legacy_native_flag = (
            os.environ.get("ALLOW_LEGACY_NATIVE_OAUTH", "true").strip().lower()
        )
        allow_legacy_native_oauth = legacy_native_flag not in ("0", "false", "no")
        return cls(
            client_id=os.environ.get("GITHUB_CLIENT_ID", ""),
            client_secret=os.environ.get("GITHUB_CLIENT_SECRET", ""),
            public_base_url=public_base,
            allowed_origins=allowed,
            cookie_secret=cookie_secret,
            scope=os.environ.get("OAUTH_SCOPE", "repo"),
            bind_host=os.environ.get("BIND_HOST", "127.0.0.1"),
            port=int(os.environ.get("PORT", "8788")),
            secure_cookie=secure_cookie,
            share_store_dir=os.environ.get("SHARE_STORE_DIR", "/var/lib/exmind-shares"),
            share_max_bytes=int(os.environ.get("SHARE_MAX_BYTES", str(5 * 1024 * 1024))),
            share_max_count=int(os.environ.get("SHARE_MAX_COUNT", "500")),
            share_max_total_bytes=int(
                os.environ.get("SHARE_MAX_TOTAL_BYTES", str(256 * 1024 * 1024))
            ),
            share_rate_limit_per_min=int(os.environ.get("SHARE_RATE_LIMIT_PER_MIN", "20")),
            native_start_rate_limit_per_min=int(
                os.environ.get("NATIVE_START_RATE_LIMIT_PER_MIN", "30")
            ),
            native_verify_rate_limit_per_min=int(
                os.environ.get("NATIVE_VERIFY_RATE_LIMIT_PER_MIN", "15")
            ),
            allow_legacy_native_oauth=allow_legacy_native_oauth,
            share_default_ttl_hours=int(os.environ.get("SHARE_DEFAULT_TTL_HOURS", "72")),
            share_max_ttl_hours=int(os.environ.get("SHARE_MAX_TTL_HOURS", "168")),
            share_file_store_dir=os.environ.get("SHARE_FILE_STORE_DIR", "").strip() or None,
            share_file_max_bytes=int(
                os.environ.get("SHARE_FILE_MAX_BYTES", str(15 * 1024 * 1024))
            ),
            share_file_max_count=int(os.environ.get("SHARE_FILE_MAX_COUNT", "300")),
            share_file_max_total_bytes=int(
                os.environ.get("SHARE_FILE_MAX_TOTAL_BYTES", str(512 * 1024 * 1024))
            ),
            share_file_rate_limit_per_min=int(
                os.environ.get("SHARE_FILE_RATE_LIMIT_PER_MIN", "30")
            ),
            release_repo=os.environ.get("RELEASE_REPO", "Zsdhak1/ExMind"),
            release_cache_ttl_seconds=int(
                os.environ.get("RELEASE_CACHE_TTL_SECONDS", "180")
            ),
            github_release_token=os.environ.get("GITHUB_RELEASE_TOKEN", ""),
            admin_github_logins=(
                [
                    x.strip().lower()
                    for x in os.environ["ADMIN_GITHUB_LOGINS"].split(",")
                    if x.strip()
                ]
                if "ADMIN_GITHUB_LOGINS" in os.environ
                else None
            ),
            admin_password_hash=os.environ.get("ADMIN_PASSWORD_HASH", ""),
            admin_token=os.environ.get("ADMIN_TOKEN", ""),
            telemetry_db_path=os.environ.get("TELEMETRY_DB_PATH", "").strip() or None,
            telemetry_rate_limit_per_min=int(
                os.environ.get("TELEMETRY_RATE_LIMIT_PER_MIN", "60")
            ),
        )


def _format_utc_iso(epoch: float) -> str:
    return (
        datetime.fromtimestamp(epoch, tz=timezone.utc)
        .replace(microsecond=0)
        .isoformat()
        .replace("+00:00", "Z")
    )


class NativeOAuthSessionStore:
    """Thread-safe in-memory one-time session store for Android / Desktop OAuth.

    Access tokens are kept strictly in RAM for at most NATIVE_COMPLETED_TTL_SECONDS,
    never written to disk or logs, and deleted atomically on first successful poll.
    """

    def __init__(
        self,
        *,
        pending_ttl_seconds: int = NATIVE_SESSION_TTL_SECONDS,
        completed_ttl_seconds: int = NATIVE_COMPLETED_TTL_SECONDS,
        max_sessions: int = NATIVE_MAX_SESSIONS,
    ) -> None:
        self._pending_ttl = max(30, int(pending_ttl_seconds))
        self._completed_ttl = max(15, int(completed_ttl_seconds))
        self._max_sessions = max(16, int(max_sessions))
        self._lock = threading.Lock()
        self._sessions: dict[str, dict[str, Any]] = {}

    def _prune_locked(self, now: float) -> None:
        expired = [
            sid
            for sid, item in self._sessions.items()
            if now > float(item.get("expiresAt", 0))
        ]
        for sid in expired:
            self._sessions.pop(sid, None)

    def create_session(
        self,
        *,
        platform: str = "android",
        require_user_code: bool = True,
    ) -> dict[str, Any]:
        norm_platform = platform.strip().lower()
        if norm_platform not in ("android", "desktop", "ios"):
            norm_platform = "android"
        now = time.time()
        session_id = secrets.token_urlsafe(24)
        poll_secret = secrets.token_urlsafe(32)
        poll_secret_hash = hashlib.sha256(poll_secret.encode("utf-8")).hexdigest()
        user_code: str | None = None
        user_code_hash = ""
        with self._lock:
            self._prune_locked(now)
            if len(self._sessions) >= self._max_sessions:
                ordered = sorted(
                    self._sessions.items(),
                    key=lambda kv: float(kv[1].get("createdAt", 0)),
                )
                drop_count = len(self._sessions) - self._max_sessions + 1
                for sid, _ in ordered[:drop_count]:
                    self._sessions.pop(sid, None)
            if require_user_code:
                active_code_hashes = {
                    str(item.get("userCodeHash", ""))
                    for item in self._sessions.values()
                    if item.get("userCodeHash")
                }
                user_code = _generate_native_user_code()
                user_code_hash = hashlib.sha256(
                    _normalize_native_user_code(user_code).encode("utf-8")
                ).hexdigest()
                while user_code_hash in active_code_hashes:
                    user_code = _generate_native_user_code()
                    user_code_hash = hashlib.sha256(
                        _normalize_native_user_code(user_code).encode("utf-8")
                    ).hexdigest()
            self._sessions[session_id] = {
                "sessionId": session_id,
                "pollSecretHash": poll_secret_hash,
                "requireUserCode": bool(require_user_code),
                "userCodeHash": user_code_hash,
                "codeConsumed": False,
                "platform": norm_platform,
                "status": "pending",
                "accessToken": None,
                "error": None,
                "createdAt": now,
                "expiresAt": now + self._pending_ttl,
            }
        result: dict[str, Any] = {
            "sessionId": session_id,
            "pollSecret": poll_secret,
            "platform": norm_platform,
            "expiresIn": self._pending_ttl,
            "pollIntervalMs": NATIVE_POLL_INTERVAL_MS,
        }
        if user_code is not None:
            result["userCode"] = user_code
        return result

    def verify_and_consume_user_code(
        self,
        raw_user_code: str,
    ) -> tuple[str, dict[str, Any] | None]:
        normalized = _normalize_native_user_code(raw_user_code)
        if not normalized:
            return ("empty", None)
        submitted_hash = hashlib.sha256(normalized.encode("utf-8")).hexdigest()
        now = time.time()
        with self._lock:
            self._prune_locked(now)
            matched_sid: str | None = None
            for sid, item in self._sessions.items():
                if (
                    item.get("status") != "pending"
                    or not item.get("requireUserCode")
                    or item.get("codeConsumed")
                ):
                    continue
                expected_hash = str(item.get("userCodeHash") or "")
                if not expected_hash:
                    continue
                if hmac.compare_digest(expected_hash, submitted_hash):
                    matched_sid = sid

            if matched_sid is not None:
                matched = self._sessions[matched_sid]
                matched["codeConsumed"] = True
                matched["userCodeHash"] = ""
                return (
                    "ok",
                    {
                        "sessionId": matched["sessionId"],
                        "platform": matched["platform"],
                    },
                )

            # Never mutate or invalidate other users' pending sessions on mismatch.
            return ("invalid", None)

    def get_pending(self, session_id: str) -> dict[str, Any] | None:
        if not NATIVE_SESSION_ID_PATTERN.match(session_id):
            return None
        now = time.time()
        with self._lock:
            self._prune_locked(now)
            item = self._sessions.get(session_id)
            if item is None or item.get("status") != "pending":
                return None
            # Never allow v2 userCode-protected sessions to downgrade onto legacy login.
            if item.get("requireUserCode"):
                return None
            return {
                "sessionId": item["sessionId"],
                "platform": item["platform"],
            }

    def is_v2_pending(self, session_id: str) -> bool:
        if not NATIVE_SESSION_ID_PATTERN.match(session_id):
            return False
        now = time.time()
        with self._lock:
            self._prune_locked(now)
            item = self._sessions.get(session_id)
            return bool(
                item is not None
                and item.get("status") == "pending"
                and item.get("requireUserCode")
            )

    def complete_session(
        self,
        session_id: str,
        *,
        access_token: str | None = None,
        error: str | None = None,
    ) -> bool:
        if not NATIVE_SESSION_ID_PATTERN.match(session_id):
            return False
        now = time.time()
        with self._lock:
            self._prune_locked(now)
            item = self._sessions.get(session_id)
            if item is None or item.get("status") != "pending":
                return False
            if item.get("requireUserCode") and not item.get("codeConsumed"):
                return False
            if access_token:
                item["status"] = "authorized"
                item["accessToken"] = access_token
                item["error"] = None
            else:
                item["status"] = "error"
                item["accessToken"] = None
                item["error"] = error or "GitHub 授权未完成"
            item["expiresAt"] = now + self._completed_ttl
            return True

    def poll_session(self, session_id: str, poll_secret: str) -> tuple[int, dict[str, Any]]:
        if not NATIVE_SESSION_ID_PATTERN.match(session_id):
            return (
                HTTPStatus.BAD_REQUEST,
                {"ok": False, "error": "invalid_session", "message": "无效的登录会话 ID"},
            )
        now = time.time()
        with self._lock:
            self._prune_locked(now)
            item = self._sessions.get(session_id)
            if item is None:
                return (
                    HTTPStatus.NOT_FOUND,
                    {
                        "ok": False,
                        "status": "expired",
                        "error": "session_not_found",
                        "message": "登录会话不存在或已过期，请重新点击登录",
                    },
                )
            expected_hash = str(item.get("pollSecretHash", ""))
            actual_hash = hashlib.sha256(poll_secret.encode("utf-8")).hexdigest()
            if (
                not poll_secret
                or not expected_hash
                or not hmac.compare_digest(expected_hash, actual_hash)
            ):
                return (
                    HTTPStatus.FORBIDDEN,
                    {"ok": False, "error": "forbidden", "message": "会话密钥校验失败"},
                )

            status = item.get("status")
            if status == "pending":
                return (HTTPStatus.OK, {"ok": True, "status": "pending"})

            # One-time read: purge token/result from RAM immediately on claim.
            self._sessions.pop(session_id, None)
            if status == "authorized":
                return (
                    HTTPStatus.OK,
                    {
                        "ok": True,
                        "status": "authorized",
                        "accessToken": str(item.get("accessToken") or ""),
                    },
                )
            return (
                HTTPStatus.OK,
                {
                    "ok": False,
                    "status": "error",
                    "error": str(item.get("error") or "GitHub 授权未完成"),
                },
            )


class ShareStorageFullError(Exception):
    """Raised when the share store reaches its configured count or byte quota."""


class _RateLimiter:
    """Thread-safe sliding-window per-IP rate limiter with bounded memory."""

    def __init__(self, max_requests: int, window_seconds: float = 60.0) -> None:
        self.max_requests = max(1, int(max_requests))
        self.window_seconds = max(1.0, float(window_seconds))
        self._lock = threading.Lock()
        self._hits: dict[str, deque[float]] = {}
        self._last_prune_at = 0.0

    def allow(self, key: str, *, now: float | None = None) -> bool:
        ts = time.monotonic() if now is None else now
        cutoff = ts - self.window_seconds
        with self._lock:
            if ts - self._last_prune_at >= self.window_seconds:
                self._last_prune_at = ts
                stale_keys = []
                for k, dq in self._hits.items():
                    while dq and dq[0] <= cutoff:
                        dq.popleft()
                    if not dq:
                        stale_keys.append(k)
                for k in stale_keys:
                    self._hits.pop(k, None)

            dq = self._hits.get(key)
            if dq is None:
                while len(self._hits) >= 4096:
                    self._hits.pop(next(iter(self._hits)))
                dq = deque()
                self._hits[key] = dq
            else:
                while dq and dq[0] <= cutoff:
                    dq.popleft()
            if len(dq) >= self.max_requests:
                return False
            dq.append(ts)
            return True


class _VerifyFailureTracker:
    """Thread-safe per-IP progressive backoff and per-CSRF-session failure limiter.

    Protects /auth/github/native/verify against brute-force guessing without
    ever mutating or locking unrelated users' pending OAuth sessions.
    """

    def __init__(
        self,
        *,
        max_csrf_failures: int = NATIVE_VERIFY_MAX_FAILURES_PER_CSRF_SESSION,
        window_seconds: float = NATIVE_VERIFY_FAILURE_WINDOW_SECONDS,
        max_backoff_seconds: float = NATIVE_VERIFY_MAX_BACKOFF_SECONDS,
        clock: Callable[[], float] = time.monotonic,
    ) -> None:
        self._max_csrf_failures = max(1, int(max_csrf_failures))
        self._window_seconds = max(10.0, float(window_seconds))
        self._max_backoff_seconds = max(1.0, float(max_backoff_seconds))
        self._clock = clock
        self._lock = threading.Lock()
        # ip -> (failure_count, last_failure_at, blocked_until)
        self._ip_state: dict[str, tuple[int, float, float]] = {}
        # csrf_sid -> (failure_count, last_failure_at)
        self._csrf_state: dict[str, tuple[int, float]] = {}
        self._inflight_ips: set[str] = set()
        self._last_prune_at = 0.0

    def _prune_locked(self, now: float) -> None:
        if now - self._last_prune_at < 60.0 and len(self._ip_state) < 4096 and len(self._csrf_state) < 4096:
            return
        self._last_prune_at = now
        cutoff = now - self._window_seconds
        for ip in [k for k, (_, last_at, blocked_until) in self._ip_state.items() if last_at < cutoff and blocked_until <= now]:
            self._ip_state.pop(ip, None)
        for sid in [k for k, (_, last_at) in self._csrf_state.items() if last_at < cutoff]:
            self._csrf_state.pop(sid, None)
        if len(self._ip_state) >= 4096:
            drop_ip = len(self._ip_state) - 3840
            for k in list(self._ip_state.keys())[:drop_ip]:
                self._ip_state.pop(k, None)
        if len(self._csrf_state) >= 4096:
            drop_csrf = len(self._csrf_state) - 3840
            for k in list(self._csrf_state.keys())[:drop_csrf]:
                self._csrf_state.pop(k, None)

    def acquire_ip_attempt(self, ip: str) -> int:
        """Atomically check per-IP backoff and reserve an in-flight verify slot.

        Returns 0 when acquired (caller must call release_ip_attempt(ip) in finally).
        Returns >= 1 (Retry-After seconds) when blocked by backoff or a concurrent attempt.
        """
        now = self._clock()
        with self._lock:
            entry = self._ip_state.get(ip)
            if entry is not None:
                _, _, blocked_until = entry
                remaining = blocked_until - now
                if remaining > 0:
                    return max(1, int(remaining + 0.999))
            if ip in self._inflight_ips:
                return 1
            self._inflight_ips.add(ip)
            return 0

    def release_ip_attempt(self, ip: str) -> None:
        with self._lock:
            self._inflight_ips.discard(ip)

    def ip_retry_after(self, ip: str) -> int:
        now = self._clock()
        with self._lock:
            entry = self._ip_state.get(ip)
            if entry is None:
                return 0
            _, _, blocked_until = entry
            remaining = blocked_until - now
            if remaining <= 0:
                return 0
            return max(1, int(remaining + 0.999))

    def is_csrf_locked(self, csrf_sid: str) -> bool:
        if not csrf_sid:
            return False
        now = self._clock()
        with self._lock:
            entry = self._csrf_state.get(csrf_sid)
            if entry is None:
                return False
            count, last_at = entry
            if now - last_at > self._window_seconds:
                self._csrf_state.pop(csrf_sid, None)
                return False
            return count >= self._max_csrf_failures

    def record_failure(self, ip: str, csrf_sid: str) -> tuple[bool, int]:
        """Records a failed userCode attempt.

        Returns (csrf_locked, ip_retry_after_seconds).
        """
        now = self._clock()
        with self._lock:
            self._prune_locked(now)

            prev_ip = self._ip_state.get(ip)
            if prev_ip is None or (now - prev_ip[1]) > self._window_seconds:
                ip_count = 1
            else:
                ip_count = prev_ip[0] + 1
            backoff = 0.0
            if ip_count >= 3:
                backoff = min(self._max_backoff_seconds, float(1 << min(ip_count - 2, 10)))
            blocked_until = now + backoff
            self._ip_state[ip] = (ip_count, now, blocked_until)

            csrf_locked = False
            if csrf_sid:
                prev_csrf = self._csrf_state.get(csrf_sid)
                if prev_csrf is None or (now - prev_csrf[1]) > self._window_seconds:
                    csrf_count = 1
                else:
                    csrf_count = prev_csrf[0] + 1
                self._csrf_state[csrf_sid] = (csrf_count, now)
                csrf_locked = csrf_count >= self._max_csrf_failures

            retry_after = max(1, int(backoff + 0.999)) if backoff > 0 else 0
            return (csrf_locked, retry_after)

    def record_success(self, ip: str, csrf_sid: str) -> None:
        with self._lock:
            self._ip_state.pop(ip, None)
            if csrf_sid:
                self._csrf_state.pop(csrf_sid, None)


class ShareStore:
    """Thread-safe filesystem store for temporary shared mind-map snapshots."""

    def __init__(
        self,
        store_dir: str,
        *,
        default_ttl_hours: int = 72,
        max_ttl_hours: int = 168,
        max_count: int = 500,
        max_total_bytes: int = 256 * 1024 * 1024,
    ) -> None:
        self._configured_dir = store_dir
        self._active_dir: str | None = None
        self.default_ttl_hours = max(1, int(default_ttl_hours))
        self.max_ttl_hours = max(self.default_ttl_hours, int(max_ttl_hours))
        self.max_count = max(1, int(max_count))
        self.max_total_bytes = max(1, int(max_total_bytes))
        self._lock = threading.Lock()
        self._last_prune_at = 0.0
        self._indexed_dir: str | None = None
        self._init_in_progress = False
        self._init_event: threading.Event | None = None
        self._deleted_during_init: set[str] = set()
        self._index: dict[str, tuple[float, int]] = {}
        self._total_bytes = 0

    def _ensure_dir(self) -> str:
        with self._lock:
            if self._active_dir is not None:
                return self._active_dir
        try:
            os.makedirs(self._configured_dir, exist_ok=True)
            resolved = os.path.abspath(self._configured_dir)
        except OSError:
            resolved = os.path.abspath(
                os.path.join(tempfile.gettempdir(), "exmind-shares")
            )
            os.makedirs(resolved, exist_ok=True)
        with self._lock:
            if self._active_dir is None:
                self._active_dir = resolved
            return self._active_dir

    def _existing_dir(self) -> str | None:
        with self._lock:
            active = self._active_dir
        if active is not None:
            return active if os.path.isdir(active) else None
        if os.path.isdir(self._configured_dir):
            return os.path.abspath(self._configured_dir)
        fallback = os.path.abspath(
            os.path.join(tempfile.gettempdir(), "exmind-shares")
        )
        if os.path.isdir(fallback):
            return fallback
        return None

    def _path_for_id(self, directory: str, share_id: str) -> str | None:
        if not SHARE_ID_PATTERN.match(share_id):
            return None
        candidate = os.path.abspath(os.path.join(directory, f"{share_id}.json"))
        try:
            if os.path.commonpath([directory, candidate]) != directory:
                return None
        except ValueError:
            return None
        return candidate

    @staticmethod
    def _scan_directory(directory: str) -> tuple[dict[str, tuple[float, int]], int]:
        index: dict[str, tuple[float, int]] = {}
        total_bytes = 0
        try:
            with os.scandir(directory) as entries:
                for entry in entries:
                    if not entry.is_file() or not entry.name.endswith(".json"):
                        continue
                    stem = entry.name[:-5]
                    if not SHARE_ID_PATTERN.match(stem):
                        continue
                    try:
                        size = entry.stat().st_size
                        with open(entry.path, "r", encoding="utf-8") as fh:
                            data = json.load(fh)
                        exp = data.get("expiresAtEpoch") if isinstance(data, dict) else None
                        if isinstance(exp, (int, float)):
                            index[stem] = (float(exp), size)
                            total_bytes += size
                    except (OSError, ValueError):
                        continue
        except OSError:
            pass
        return index, total_bytes

    def _ensure_index(self, directory: str) -> None:
        while True:
            with self._lock:
                if self._indexed_dir == directory:
                    return
                if self._init_in_progress:
                    event = self._init_event
                else:
                    self._init_in_progress = True
                    event = threading.Event()
                    self._init_event = event
                    self._deleted_during_init.clear()
                    break
            if event is not None:
                event.wait()

        try:
            scanned_index, _scanned_total = self._scan_directory(directory)
        except Exception:
            with self._lock:
                self._init_in_progress = False
                done_event = self._init_event
                self._init_event = None
                self._deleted_during_init.clear()
                if done_event is not None:
                    done_event.set()
            raise

        with self._lock:
            if self._indexed_dir != directory:
                deleted = self._deleted_during_init
                if self._indexed_dir is not None:
                    self._index = {
                        sid: val
                        for sid, val in scanned_index.items()
                        if sid not in deleted
                    }
                    self._total_bytes = sum(size for _, size in self._index.values())
                else:
                    for sid, val in scanned_index.items():
                        if sid not in self._index and sid not in deleted:
                            self._index[sid] = val
                            self._total_bytes += val[1]
                self._indexed_dir = directory
            self._init_in_progress = False
            done_event = self._init_event
            self._init_event = None
            self._deleted_during_init.clear()
            if done_event is not None:
                done_event.set()

    def _set_index_entry_locked(self, share_id: str, expires_epoch: float, size_bytes: int) -> None:
        prev = self._index.pop(share_id, None)
        if prev is not None:
            self._total_bytes = max(0, self._total_bytes - prev[1])
        self._index[share_id] = (expires_epoch, size_bytes)
        self._total_bytes += size_bytes

    def _remove_from_index_locked(self, share_id: str) -> None:
        if self._init_in_progress:
            self._deleted_during_init.add(share_id)
        prev = self._index.pop(share_id, None)
        if prev is not None:
            self._total_bytes = max(0, self._total_bytes - prev[1])

    def _collect_expired_locked(
        self, directory: str, now: float, *, force: bool = False
    ) -> list[str]:
        if not force and now - self._last_prune_at < SHARE_PRUNE_INTERVAL_SECONDS:
            return []
        self._last_prune_at = now
        expired_ids = [
            sid for sid, (exp, _size) in self._index.items() if now > exp
        ]
        paths: list[str] = []
        for sid in expired_ids:
            path = self._path_for_id(directory, sid)
            if path is not None:
                paths.append(path)
            self._remove_from_index_locked(sid)
        return paths

    def create_share(
        self,
        *,
        project: dict[str, Any],
        title: str,
        ttl_hours: int | None = None,
    ) -> dict[str, Any]:
        requested_ttl = self.default_ttl_hours if ttl_hours is None else ttl_hours
        clamped_ttl = max(1, min(self.max_ttl_hours, int(requested_ttl)))
        now = time.time()
        expires_epoch = now + clamped_ttl * 3600
        created_at = _format_utc_iso(now)
        expires_at = _format_utc_iso(expires_epoch)
        delete_token = secrets.token_urlsafe(24)
        delete_token_hash = hashlib.sha256(delete_token.encode("utf-8")).hexdigest()
        # Serialize project once and splice it into the envelope to avoid double encoding.
        project_raw = json.dumps(
            project, ensure_ascii=False, separators=(",", ":")
        ).encode("utf-8")
        project_bytes = len(project_raw)

        target_dir = self._ensure_dir()
        self._ensure_index(target_dir)

        expired_paths: list[str] = []
        quota_exceeded = False
        share_id = ""
        dest_path = ""
        meta_prefix = b""

        with self._lock:
            for _ in range(8):
                candidate_id = secrets.token_urlsafe(9)
                candidate_path = self._path_for_id(target_dir, candidate_id)
                if candidate_path and candidate_id not in self._index:
                    share_id = candidate_id
                    dest_path = candidate_path
                    break
            if not share_id or not dest_path:
                raise OSError("Failed to allocate unique share ID")

            meta = {
                "shareId": share_id,
                "title": title,
                "createdAt": created_at,
                "expiresAt": expires_at,
                "expiresAtEpoch": expires_epoch,
                "deleteTokenHash": delete_token_hash,
            }
            meta_prefix = json.dumps(
                meta, ensure_ascii=False, separators=(",", ":")
            )[:-1].encode("utf-8")
            record_size = len(meta_prefix) + len(b',"project":') + project_bytes + 1

            near_or_over_cap = (
                len(self._index) >= self.max_count
                or self._total_bytes + record_size > self.max_total_bytes
            )
            expired_paths = self._collect_expired_locked(
                target_dir, now, force=near_or_over_cap
            )
            if (
                len(self._index) >= self.max_count
                or self._total_bytes + record_size > self.max_total_bytes
            ):
                quota_exceeded = True
            else:
                self._set_index_entry_locked(share_id, expires_epoch, record_size)

        for exp_path in expired_paths:
            try:
                os.unlink(exp_path)
            except OSError:
                pass

        if quota_exceeded:
            raise ShareStorageFullError("Share storage quota exceeded")

        tmp_path = ""
        try:
            fd, tmp_path = tempfile.mkstemp(
                prefix=".tmp_share_", suffix=".json", dir=target_dir
            )
            with os.fdopen(fd, "wb") as fh:
                fh.write(meta_prefix)
                fh.write(b',"project":')
                fh.write(project_raw)
                fh.write(b"}")
                fh.flush()
            os.replace(tmp_path, dest_path)
            tmp_path = ""
        except Exception:
            if tmp_path:
                try:
                    os.unlink(tmp_path)
                except OSError:
                    pass
            with self._lock:
                self._remove_from_index_locked(share_id)
            raise

        return {
            "shareId": share_id,
            "title": title,
            "createdAt": created_at,
            "expiresAt": expires_at,
            "deleteToken": delete_token,
            "sizeBytes": project_bytes,
        }

    def get_share(self, share_id: str) -> tuple[int, dict[str, Any]]:
        if not SHARE_ID_PATTERN.match(share_id):
            return (
                HTTPStatus.BAD_REQUEST,
                {"ok": False, "error": "invalid_id", "message": "分享链接 ID 格式不正确"},
            )
        target_dir = self._existing_dir()
        if not target_dir:
            return (
                HTTPStatus.NOT_FOUND,
                {"ok": False, "error": "not_found", "message": "分享链接不存在或已被撤销"},
            )
        path = self._path_for_id(target_dir, share_id)
        if not path:
            return (
                HTTPStatus.NOT_FOUND,
                {"ok": False, "error": "not_found", "message": "分享链接不存在或已被撤销"},
            )
        try:
            with open(path, "r", encoding="utf-8") as fh:
                record = json.load(fh)
        except FileNotFoundError:
            with self._lock:
                self._remove_from_index_locked(share_id)
            return (
                HTTPStatus.NOT_FOUND,
                {"ok": False, "error": "not_found", "message": "分享链接不存在或已被撤销"},
            )
        except (OSError, ValueError):
            return (
                HTTPStatus.NOT_FOUND,
                {"ok": False, "error": "not_found", "message": "分享链接不存在或已被撤销"},
            )
        if not isinstance(record, dict):
            return (
                HTTPStatus.NOT_FOUND,
                {"ok": False, "error": "not_found", "message": "分享链接不存在或已被撤销"},
            )
        exp = record.get("expiresAtEpoch")
        if not isinstance(exp, (int, float)) or time.time() > exp:
            try:
                os.unlink(path)
            except OSError:
                pass
            with self._lock:
                self._remove_from_index_locked(share_id)
            return (
                HTTPStatus.GONE,
                {"ok": False, "error": "expired", "message": "分享链接已过期"},
            )
        return (
            HTTPStatus.OK,
            {
                "ok": True,
                "shareId": str(record.get("shareId", share_id)),
                "title": str(record.get("title", "未命名导图")),
                "createdAt": str(record.get("createdAt", "")),
                "expiresAt": str(record.get("expiresAt", "")),
                "project": record.get("project"),
            },
        )

    def head_share(self, share_id: str) -> tuple[int, int]:
        if not SHARE_ID_PATTERN.match(share_id):
            return (HTTPStatus.BAD_REQUEST, 0)
        target_dir = self._existing_dir()
        if not target_dir:
            return (HTTPStatus.NOT_FOUND, 0)
        path = self._path_for_id(target_dir, share_id)
        if not path:
            return (HTTPStatus.NOT_FOUND, 0)

        with self._lock:
            entry = self._index.get(share_id)

        if entry is not None:
            exp, _indexed_size = entry
            if time.time() > exp:
                try:
                    os.unlink(path)
                except OSError:
                    pass
                with self._lock:
                    self._remove_from_index_locked(share_id)
                return (HTTPStatus.GONE, 0)
            try:
                size_bytes = os.path.getsize(path)
            except OSError:
                with self._lock:
                    self._remove_from_index_locked(share_id)
                return (HTTPStatus.NOT_FOUND, 0)
            return (HTTPStatus.OK, size_bytes)

        try:
            size_bytes = os.path.getsize(path)
            with open(path, "r", encoding="utf-8") as fh:
                record = json.load(fh)
        except FileNotFoundError:
            with self._lock:
                self._remove_from_index_locked(share_id)
            return (HTTPStatus.NOT_FOUND, 0)
        except (OSError, ValueError):
            return (HTTPStatus.NOT_FOUND, 0)
        if not isinstance(record, dict):
            return (HTTPStatus.NOT_FOUND, 0)
        exp = record.get("expiresAtEpoch")
        if not isinstance(exp, (int, float)) or time.time() > exp:
            try:
                os.unlink(path)
            except OSError:
                pass
            with self._lock:
                self._remove_from_index_locked(share_id)
            return (HTTPStatus.GONE, 0)
        return (HTTPStatus.OK, size_bytes)

    def delete_share(self, share_id: str, delete_token: str) -> tuple[int, dict[str, Any]]:
        if not SHARE_ID_PATTERN.match(share_id):
            return (
                HTTPStatus.BAD_REQUEST,
                {"ok": False, "error": "invalid_id", "message": "分享链接 ID 格式不正确"},
            )
        target_dir = self._existing_dir()
        if not target_dir:
            return (
                HTTPStatus.NOT_FOUND,
                {"ok": False, "error": "not_found", "message": "分享链接不存在或已被撤销"},
            )
        path = self._path_for_id(target_dir, share_id)
        if not path:
            return (
                HTTPStatus.NOT_FOUND,
                {"ok": False, "error": "not_found", "message": "分享链接不存在或已被撤销"},
            )
        try:
            with open(path, "r", encoding="utf-8") as fh:
                record = json.load(fh)
        except FileNotFoundError:
            with self._lock:
                self._remove_from_index_locked(share_id)
            return (
                HTTPStatus.NOT_FOUND,
                {"ok": False, "error": "not_found", "message": "分享链接不存在或已被撤销"},
            )
        except (OSError, ValueError):
            return (
                HTTPStatus.NOT_FOUND,
                {"ok": False, "error": "not_found", "message": "分享链接不存在或已被撤销"},
            )
        expected_hash = (
            str(record.get("deleteTokenHash", ""))
            if isinstance(record, dict)
            else ""
        )
        actual_hash = hashlib.sha256(delete_token.encode("utf-8")).hexdigest()
        if (
            not delete_token
            or not expected_hash
            or not hmac.compare_digest(expected_hash, actual_hash)
        ):
            return (
                HTTPStatus.FORBIDDEN,
                {"ok": False, "error": "forbidden", "message": "撤销令牌无效"},
            )
        try:
            os.unlink(path)
        except FileNotFoundError:
            with self._lock:
                self._remove_from_index_locked(share_id)
            return (
                HTTPStatus.NOT_FOUND,
                {"ok": False, "error": "not_found", "message": "分享链接不存在或已被撤销"},
            )
        with self._lock:
            self._remove_from_index_locked(share_id)
        return (
            HTTPStatus.OK,
            {"ok": True, "shareId": share_id, "deleted": True},
        )

    def stats(self) -> dict[str, int]:
        with self._lock:
            return {
                "count": len(self._index),
                "totalBytes": self._total_bytes,
            }


class ShareFileStore:
    """File-backed temporary online file relay store with TTL, quota, and safe MIME policy."""

    def __init__(
        self,
        store_dir: str,
        *,
        default_ttl_hours: int = 72,
        max_ttl_hours: int = 168,
        max_count: int = 300,
        max_total_bytes: int = 512 * 1024 * 1024,
    ) -> None:
        self._store_dir = store_dir
        self._default_ttl_hours = max(1, int(default_ttl_hours))
        self._max_ttl_hours = max(self._default_ttl_hours, int(max_ttl_hours))
        self._max_count = max(1, int(max_count))
        self._max_total_bytes = max(1, int(max_total_bytes))
        self._lock = threading.Lock()
        self._index: dict[str, tuple[float, int]] = {}
        self._total_bytes = 0
        self._index_ready = False
        self._init_in_progress = False
        self._init_event: threading.Event | None = None
        self._deleted_during_init: set[str] = set()
        self._inflight: set[str] = set()
        self._last_prune_at = 0.0

    def _ensure_dir(self) -> str:
        target = os.path.abspath(self._store_dir)
        os.makedirs(target, mode=0o700, exist_ok=True)
        return target

    def _paths_for_id(self, directory: str, file_id: str) -> tuple[str, str] | None:
        if not SHARE_ID_PATTERN.match(file_id):
            return None
        meta_path = os.path.abspath(os.path.join(directory, f"{file_id}.meta.json"))
        bin_path = os.path.abspath(os.path.join(directory, f"{file_id}.bin"))
        if (
            os.path.commonpath([directory, meta_path]) != directory
            or os.path.commonpath([directory, bin_path]) != directory
        ):
            return None
        return meta_path, bin_path

    @staticmethod
    def _scan_directory(target_dir: str) -> tuple[dict[str, tuple[float, int]], int]:
        index: dict[str, tuple[float, int]] = {}
        total_bytes = 0
        try:
            with os.scandir(target_dir) as it:
                for entry in it:
                    if not entry.is_file() or not entry.name.endswith(".meta.json"):
                        continue
                    file_id = entry.name[: -len(".meta.json")]
                    if not SHARE_ID_PATTERN.match(file_id):
                        continue
                    try:
                        with open(entry.path, "r", encoding="utf-8") as fh:
                            meta = json.load(fh)
                        exp = float(meta.get("expiresEpoch", 0))
                        size = int(meta.get("sizeBytes", 0))
                    except (OSError, ValueError, TypeError, json.JSONDecodeError):
                        exp = 0.0
                        size = 0
                    safe_size = max(0, size)
                    index[file_id] = (exp, safe_size)
                    total_bytes += safe_size
        except OSError:
            pass
        return index, total_bytes

    def _ensure_index(self, target_dir: str) -> None:
        while True:
            with self._lock:
                if self._index_ready:
                    return
                if self._init_in_progress:
                    event = self._init_event
                else:
                    self._init_in_progress = True
                    event = threading.Event()
                    self._init_event = event
                    self._deleted_during_init.clear()
                    break
            if event is not None:
                event.wait()

        try:
            scanned_index, _scanned_total = self._scan_directory(target_dir)
        except Exception:
            with self._lock:
                self._init_in_progress = False
                done_event = self._init_event
                self._init_event = None
                self._deleted_during_init.clear()
                if done_event is not None:
                    done_event.set()
            raise

        with self._lock:
            if not self._index_ready:
                deleted = self._deleted_during_init
                for fid, val in scanned_index.items():
                    if fid not in self._index and fid not in deleted:
                        self._index[fid] = val
                        self._total_bytes += val[1]
                self._index_ready = True
            self._init_in_progress = False
            done_event = self._init_event
            self._init_event = None
            self._deleted_during_init.clear()
            if done_event is not None:
                done_event.set()

    def _set_index_locked(self, file_id: str, expires_epoch: float, size_bytes: int) -> None:
        prev = self._index.pop(file_id, None)
        if prev is not None:
            self._total_bytes = max(0, self._total_bytes - prev[1])
        safe_size = max(0, size_bytes)
        self._index[file_id] = (expires_epoch, safe_size)
        self._total_bytes += safe_size

    def _remove_index_locked(self, file_id: str) -> None:
        if self._init_in_progress:
            self._deleted_during_init.add(file_id)
        prev = self._index.pop(file_id, None)
        if prev is not None:
            self._total_bytes = max(0, self._total_bytes - prev[1])

    def _unlink_pair(self, directory: str, file_id: str) -> None:
        paths = self._paths_for_id(directory, file_id)
        if paths is None:
            return
        for p in paths:
            try:
                os.unlink(p)
            except OSError:
                pass

    def _collect_expired_locked(self, now: float, *, force: bool = False) -> list[str]:
        if not force and now - self._last_prune_at < SHARE_PRUNE_INTERVAL_SECONDS:
            return []
        self._last_prune_at = now
        expired = [
            fid
            for fid, (exp, _) in self._index.items()
            if exp <= now and fid not in self._inflight
        ]
        for fid in expired:
            self._remove_index_locked(fid)
        return expired

    def create_file(
        self,
        *,
        raw_bytes: bytes,
        file_name: str,
        mime_type: str,
        ttl_hours: int | None,
    ) -> dict[str, Any]:
        safe_name = _sanitize_share_file_name(file_name)
        safe_mime = _normalize_share_mime(mime_type, safe_name)
        ttl = self._default_ttl_hours if ttl_hours is None else max(
            1, min(self._max_ttl_hours, int(ttl_hours))
        )
        now = time.time()
        expires_epoch = now + ttl * 3600
        delete_token = secrets.token_urlsafe(24)
        delete_token_hash = hashlib.sha256(delete_token.encode("utf-8")).hexdigest()
        size_bytes = len(raw_bytes)

        target_dir = self._ensure_dir()
        self._ensure_index(target_dir)

        evict_ids: list[str] = []
        quota_exceeded = False
        file_id = ""
        meta_path = ""
        bin_path = ""

        with self._lock:
            evict_ids.extend(self._collect_expired_locked(now))
            if size_bytes > self._max_total_bytes:
                quota_exceeded = True
            else:
                if (
                    len(self._index) >= self._max_count
                    or self._total_bytes + size_bytes > self._max_total_bytes
                ):
                    evict_ids.extend(self._collect_expired_locked(now, force=True))

                while (
                    len(self._index) >= self._max_count
                    or self._total_bytes + size_bytes > self._max_total_bytes
                ):
                    evictable = [
                        item
                        for item in self._index.items()
                        if item[0] not in self._inflight
                    ]
                    if not evictable:
                        quota_exceeded = True
                        break
                    oldest_id = min(evictable, key=lambda item: item[1][0])[0]
                    self._remove_index_locked(oldest_id)
                    evict_ids.append(oldest_id)

            if not quota_exceeded:
                for _ in range(12):
                    candidate = _b64u_encode(secrets.token_bytes(9))
                    paths = self._paths_for_id(target_dir, candidate)
                    if paths is not None and candidate not in self._index:
                        file_id = candidate
                        meta_path, bin_path = paths
                        break
                if not file_id:
                    raise RuntimeError("failed to allocate file id")

                self._set_index_locked(file_id, expires_epoch, size_bytes)
                self._inflight.add(file_id)

        for fid in evict_ids:
            self._unlink_pair(target_dir, fid)

        if quota_exceeded:
            raise ShareStorageFullError("Share file storage quota exceeded")

        meta = {
            "fileId": file_id,
            "fileName": safe_name,
            "mimeType": safe_mime,
            "sizeBytes": size_bytes,
            "createdAt": _format_utc_iso(now),
            "expiresAt": _format_utc_iso(expires_epoch),
            "expiresEpoch": expires_epoch,
            "deleteTokenHash": delete_token_hash,
        }
        meta_bytes = json.dumps(meta, ensure_ascii=False).encode("utf-8")

        tmp_bin = ""
        tmp_meta = ""
        bin_replaced = False
        try:
            fd_b, tmp_bin = tempfile.mkstemp(
                prefix=".tmp_fbin_", suffix=".bin", dir=target_dir
            )
            with os.fdopen(fd_b, "wb") as fh:
                fh.write(raw_bytes)
            fd_m, tmp_meta = tempfile.mkstemp(
                prefix=".tmp_fmeta_", suffix=".json", dir=target_dir
            )
            with os.fdopen(fd_m, "wb") as fh:
                fh.write(meta_bytes)
            os.replace(tmp_bin, bin_path)
            tmp_bin = ""
            bin_replaced = True
            os.replace(tmp_meta, meta_path)
            tmp_meta = ""
        except Exception:
            for leftover in (tmp_bin, tmp_meta):
                if leftover:
                    try:
                        os.unlink(leftover)
                    except OSError:
                        pass
            if bin_replaced:
                try:
                    os.unlink(bin_path)
                except OSError:
                    pass
            with self._lock:
                self._remove_index_locked(file_id)
            raise
        finally:
            with self._lock:
                self._inflight.discard(file_id)

        return {
            "fileId": file_id,
            "fileName": safe_name,
            "mimeType": safe_mime,
            "sizeBytes": size_bytes,
            "createdAt": meta["createdAt"],
            "expiresAt": meta["expiresAt"],
            "deleteToken": delete_token,
        }

    def get_file(
        self, file_id: str
    ) -> tuple[int, dict[str, Any] | None, bytes | dict[str, Any]]:
        if not SHARE_ID_PATTERN.match(file_id):
            return (
                HTTPStatus.BAD_REQUEST,
                None,
                {"ok": False, "error": "invalid_file_id", "message": "文件 ID 格式不正确"},
            )
        target_dir = self._ensure_dir()
        self._ensure_index(target_dir)
        paths = self._paths_for_id(target_dir, file_id)
        if paths is None:
            return (
                HTTPStatus.BAD_REQUEST,
                None,
                {"ok": False, "error": "invalid_file_id", "message": "文件 ID 格式不正确"},
            )
        meta_path, bin_path = paths
        try:
            with open(meta_path, "r", encoding="utf-8") as fh:
                meta = json.load(fh)
        except FileNotFoundError:
            with self._lock:
                self._remove_index_locked(file_id)
            return (
                HTTPStatus.NOT_FOUND,
                None,
                {"ok": False, "error": "not_found", "message": "文件不存在或已被撤销"},
            )
        except (OSError, json.JSONDecodeError):
            return (
                HTTPStatus.NOT_FOUND,
                None,
                {"ok": False, "error": "not_found", "message": "文件元信息已损坏"},
            )
        expires_epoch = float(meta.get("expiresEpoch", 0))
        if expires_epoch <= time.time():
            self._unlink_pair(target_dir, file_id)
            with self._lock:
                self._remove_index_locked(file_id)
            return (
                HTTPStatus.GONE,
                None,
                {"ok": False, "error": "expired", "message": "在线文件链接已过期"},
            )
        try:
            with open(bin_path, "rb") as fh:
                raw = fh.read()
        except OSError:
            self._unlink_pair(target_dir, file_id)
            with self._lock:
                self._remove_index_locked(file_id)
            return (
                HTTPStatus.NOT_FOUND,
                None,
                {"ok": False, "error": "not_found", "message": "文件数据不存在"},
            )
        return HTTPStatus.OK, meta, raw

    def head_file(self, file_id: str) -> tuple[int, dict[str, Any] | None]:
        if not SHARE_ID_PATTERN.match(file_id):
            return HTTPStatus.BAD_REQUEST, None
        target_dir = self._ensure_dir()
        self._ensure_index(target_dir)
        paths = self._paths_for_id(target_dir, file_id)
        if paths is None:
            return HTTPStatus.BAD_REQUEST, None
        meta_path, bin_path = paths
        try:
            with open(meta_path, "r", encoding="utf-8") as fh:
                meta = json.load(fh)
        except FileNotFoundError:
            with self._lock:
                self._remove_index_locked(file_id)
            return HTTPStatus.NOT_FOUND, None
        except (OSError, json.JSONDecodeError):
            return HTTPStatus.NOT_FOUND, None
        expires_epoch = float(meta.get("expiresEpoch", 0))
        if expires_epoch <= time.time():
            self._unlink_pair(target_dir, file_id)
            with self._lock:
                self._remove_index_locked(file_id)
            return HTTPStatus.GONE, None
        try:
            meta["sizeBytes"] = os.path.getsize(bin_path)
        except OSError:
            self._unlink_pair(target_dir, file_id)
            with self._lock:
                self._remove_index_locked(file_id)
            return HTTPStatus.NOT_FOUND, None
        return HTTPStatus.OK, meta

    def delete_file(self, file_id: str, delete_token: str) -> tuple[int, dict[str, Any]]:
        if not SHARE_ID_PATTERN.match(file_id):
            return (
                HTTPStatus.BAD_REQUEST,
                {"ok": False, "error": "invalid_file_id", "message": "文件 ID 格式不正确"},
            )
        target_dir = self._ensure_dir()
        self._ensure_index(target_dir)
        paths = self._paths_for_id(target_dir, file_id)
        if paths is None:
            return (
                HTTPStatus.BAD_REQUEST,
                {"ok": False, "error": "invalid_file_id", "message": "文件 ID 格式不正确"},
            )
        meta_path, bin_path = paths
        try:
            with open(meta_path, "r", encoding="utf-8") as fh:
                meta = json.load(fh)
        except FileNotFoundError:
            with self._lock:
                self._remove_index_locked(file_id)
            return (
                HTTPStatus.NOT_FOUND,
                {"ok": False, "error": "not_found", "message": "文件不存在或已被撤销"},
            )
        except (OSError, json.JSONDecodeError):
            self._unlink_pair(target_dir, file_id)
            with self._lock:
                self._remove_index_locked(file_id)
            return (
                HTTPStatus.NOT_FOUND,
                {"ok": False, "error": "not_found", "message": "文件不存在或已被撤销"},
            )
        expected_hash = (
            str(meta.get("deleteTokenHash", ""))
            if isinstance(meta, dict)
            else ""
        )
        actual_hash = hashlib.sha256(delete_token.encode("utf-8")).hexdigest()
        if (
            not delete_token
            or not expected_hash
            or not hmac.compare_digest(expected_hash, actual_hash)
        ):
            return (
                HTTPStatus.FORBIDDEN,
                {"ok": False, "error": "forbidden", "message": "撤销令牌无效"},
            )
        try:
            os.unlink(meta_path)
        except FileNotFoundError:
            with self._lock:
                self._remove_index_locked(file_id)
            return (
                HTTPStatus.NOT_FOUND,
                {"ok": False, "error": "not_found", "message": "文件不存在或已被撤销"},
            )
        try:
            os.unlink(bin_path)
        except OSError:
            pass
        with self._lock:
            self._remove_index_locked(file_id)
        return (
            HTTPStatus.OK,
            {"ok": True, "fileId": file_id, "deleted": True},
        )

    def stats(self) -> dict[str, int]:
        with self._lock:
            return {
                "count": len(self._index),
                "totalBytes": self._total_bytes,
            }


def default_exchange_code(
    client_id: str,
    client_secret: str,
    code: str,
    redirect_uri: str,
) -> dict[str, Any]:
    form = urlencode(
        {
            "client_id": client_id,
            "client_secret": client_secret,
            "code": code,
            "redirect_uri": redirect_uri,
        }
    ).encode("utf-8")
    req = Request(
        GITHUB_TOKEN_URL,
        data=form,
        method="POST",
        headers={
            "Accept": "application/json",
            "Content-Type": "application/x-www-form-urlencoded",
            "User-Agent": "ExMind-OAuth-Server/1.0",
        },
    )
    with urlopen(req, timeout=12) as resp:
        raw = resp.read().decode("utf-8")
    data = json.loads(raw)
    if not isinstance(data, dict):
        raise ValueError("Unexpected response from GitHub token endpoint")
    return data


def _render_result_html(
    *,
    title: str,
    message: str,
    is_error: bool,
    post_payload: dict[str, Any] | None = None,
    target_origin: str | None = None,
) -> bytes:
    accent = "#dc2626" if is_error else "#059669"
    escaped_title = html.escape(title)
    escaped_message = html.escape(message)

    script_block = ""
    if post_payload is not None and target_origin is not None:
        safe_payload = _safe_json_for_script(post_payload)
        safe_origin = _safe_json_for_script({"o": target_origin})
        script_block = f"""
<script>
(function() {{
  var payload = {safe_payload};
  var targetOrigin = ({safe_origin}).o;
  var nonceKey = 'exmind_github_oauth_result_' + (payload.nonce || 'latest');
  var primaryDelivered = false;
  var usedFallbackStorage = false;
  var clearFallback = function() {{
    if (!usedFallbackStorage) return;
    try {{ window.localStorage.removeItem(nonceKey); }} catch (_) {{}}
  }};
  try {{
    if (typeof BroadcastChannel !== 'undefined') {{
      var ch = new BroadcastChannel('exmind_github_oauth');
      ch.postMessage(payload);
      setTimeout(function() {{ try {{ ch.close(); }} catch (_) {{}} }}, 300);
      primaryDelivered = true;
    }}
  }} catch (_) {{}}
  try {{
    if (window.opener && !window.opener.closed) {{
      window.opener.postMessage(payload, targetOrigin);
      primaryDelivered = true;
    }}
  }} catch (_) {{}}
  if (!primaryDelivered) {{
    try {{
      window.localStorage.setItem(nonceKey, JSON.stringify(payload));
      usedFallbackStorage = true;
      window.addEventListener('pagehide', clearFallback);
      window.addEventListener('beforeunload', clearFallback);
    }} catch (_) {{}}
  }}
  if (payload.ok && primaryDelivered) {{
    setTimeout(function() {{
      try {{ window.close(); }} catch (_) {{}}
    }}, 250);
  }} else if (payload.ok && usedFallbackStorage) {{
    var attempts = 0;
    var waitForConsume = function() {{
      attempts += 1;
      var remaining = null;
      try {{ remaining = window.localStorage.getItem(nonceKey); }} catch (_) {{}}
      if (remaining === null || attempts >= 25) {{
        clearFallback();
        try {{ window.close(); }} catch (_) {{}}
        return;
      }}
      setTimeout(waitForConsume, 150);
    }};
    setTimeout(waitForConsume, 150);
  }}
}})();
</script>"""

    page = f"""<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{escaped_title} - ExMind</title>
<style>
  body {{
    margin: 0; min-height: 100vh; display: flex; align-items: center; justify-content: center;
    font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", "PingFang SC", sans-serif;
    background: #0f1117; color: #e5e7eb; padding: 24px; box-sizing: border-box;
  }}
  .card {{
    max-width: 420px; width: 100%; padding: 28px 24px; border-radius: 16px;
    background: #171b24; border: 1px solid rgba(255,255,255,0.08); text-align: center;
  }}
  h1 {{ margin: 0 0 10px; font-size: 18px; color: {accent}; }}
  p {{ margin: 0; font-size: 14px; line-height: 1.6; color: #cbd5e1; }}
  button {{
    margin-top: 18px; padding: 8px 18px; border-radius: 8px; border: 1px solid rgba(255,255,255,0.16);
    background: #232936; color: #f8fafc; font-size: 13px; cursor: pointer;
  }}
</style>
</head>
<body>
  <div class="card">
    <h1>{escaped_title}</h1>
    <p>{escaped_message}</p>
    <button type="button" onclick="window.close()">关闭窗口</button>
  </div>
  {script_block}
</body>
</html>"""
    return page.encode("utf-8")


def _render_native_result_html(
    *,
    title: str,
    message: str,
    is_error: bool,
    app_redirect_url: str | None = None,
) -> bytes:
    accent = "#dc2626" if is_error else "#059669"
    escaped_title = html.escape(title)
    escaped_message = html.escape(message)

    action_html = ""
    script_block = ""
    if app_redirect_url:
        escaped_href = html.escape(app_redirect_url, quote=True)
        safe_url = _safe_json_for_script({"u": app_redirect_url})
        action_html = (
            f'<a class="btn primary" href="{escaped_href}">返回 ExMind</a>'
            '<p class="hint">如未自动跳转，请点击上方按钮或直接切回 ExMind 应用即可完成登录。</p>'
        )
        script_block = f"""
<script>
(function() {{
  var target = ({safe_url}).u;
  setTimeout(function() {{
    try {{ window.location.href = target; }} catch (_) {{}}
  }}, 120);
}})();
</script>"""
    else:
        action_html = (
            '<p class="hint">现在可以直接切回 ExMind 应用继续操作，此浏览器标签页可关闭。</p>'
        )

    page = f"""<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{escaped_title} - ExMind</title>
<style>
  body {{
    margin: 0; min-height: 100vh; display: flex; align-items: center; justify-content: center;
    font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", "PingFang SC", sans-serif;
    background: #0f1117; color: #e5e7eb; padding: 24px; box-sizing: border-box;
  }}
  .card {{
    max-width: 420px; width: 100%; padding: 28px 24px; border-radius: 16px;
    background: #171b24; border: 1px solid rgba(255,255,255,0.08); text-align: center;
  }}
  h1 {{ margin: 0 0 10px; font-size: 18px; color: {accent}; }}
  p {{ margin: 0; font-size: 14px; line-height: 1.6; color: #cbd5e1; }}
  .hint {{ margin-top: 14px; font-size: 12.5px; color: #94a3b8; }}
  .btn {{
    display: inline-block; margin-top: 18px; padding: 10px 22px; border-radius: 10px;
    text-decoration: none; font-size: 14px; font-weight: 600;
  }}
  .btn.primary {{ background: #2563eb; color: #ffffff; }}
</style>
</head>
<body>
  <div class="card">
    <h1>{escaped_title}</h1>
    <p>{escaped_message}</p>
    {action_html}
  </div>
  {script_block}
</body>
</html>"""
    return page.encode("utf-8")


def _render_native_verify_html(
    *,
    csrf_token: str,
    error_message: str | None = None,
) -> bytes:
    escaped_csrf = html.escape(csrf_token, quote=True)
    error_html = ""
    if error_message:
        error_html = f'<div class="alert" role="alert">{html.escape(error_message)}</div>'

    page = f"""<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>验证 ExMind 登录授权码 - ExMind</title>
<style>
  body {{
    margin: 0; min-height: 100vh; display: flex; align-items: center; justify-content: center;
    font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", "PingFang SC", sans-serif;
    background: #0f1117; color: #e5e7eb; padding: 24px; box-sizing: border-box;
  }}
  .card {{
    max-width: 420px; width: 100%; padding: 28px 24px; border-radius: 16px;
    background: #171b24; border: 1px solid rgba(255,255,255,0.08); text-align: center;
  }}
  h1 {{ margin: 0 0 10px; font-size: 19px; color: #f8fafc; }}
  p {{ margin: 0; font-size: 14px; line-height: 1.6; color: #cbd5e1; }}
  .alert {{
    margin-top: 14px; padding: 10px 12px; border-radius: 10px;
    background: rgba(220, 38, 38, 0.14); border: 1px solid rgba(248, 113, 113, 0.35);
    color: #fca5a5; font-size: 13px; line-height: 1.5; text-align: left;
  }}
  form {{ margin-top: 18px; display: flex; flex-direction: column; gap: 12px; }}
  label {{
    text-align: left; font-size: 12.5px; color: #94a3b8; font-weight: 500;
  }}
  input[type="text"] {{
    width: 100%; box-sizing: border-box; padding: 12px 14px; border-radius: 10px;
    border: 1px solid rgba(255,255,255,0.16); background: #0f131c; color: #f8fafc;
    font-size: 20px; font-weight: 700; letter-spacing: 3px; text-align: center;
    text-transform: uppercase; font-family: "Cascadia Mono", Consolas, monospace;
    outline: none;
  }}
  input[type="text"]:focus {{
    border-color: #3b82f6; box-shadow: 0 0 0 3px rgba(59, 130, 246, 0.25);
  }}
  .btn {{
    display: inline-block; width: 100%; padding: 11px 22px; border-radius: 10px;
    border: none; font-size: 14px; font-weight: 600; cursor: pointer;
  }}
  .btn.primary {{ background: #2563eb; color: #ffffff; }}
  .btn.primary:hover {{ background: #1d4ed8; }}
  .hint {{ margin-top: 14px; font-size: 12px; color: #94a3b8; line-height: 1.5; }}
</style>
</head>
<body>
  <div class="card">
    <h1>验证 ExMind 登录授权码</h1>
    <p>请输入 ExMind 应用中显示的 8 位一次性授权码，以确认本次登录由本人设备发起。</p>
    {error_html}
    <form method="post" action="/auth/github/native/verify" autocomplete="off">
      <input type="hidden" name="csrf_token" value="{escaped_csrf}">
      <label for="user_code">一次性授权码</label>
      <input id="user_code" name="user_code" type="text" inputmode="text"
             autocomplete="one-time-code" autocapitalize="characters"
             spellcheck="false" maxlength="16" placeholder="ABCD-EFGH" required autofocus>
      <button type="submit" class="btn primary">验证并前往 GitHub 授权</button>
    </form>
    <p class="hint">若您未在 ExMind 中发起登录，请直接关闭此页面。</p>
  </div>
</body>
</html>"""
    return page.encode("utf-8")


def build_handler_class(
    config: OAuthConfig,
    exchanger: TokenExchanger = default_exchange_code,
    share_store: ShareStore | None = None,
    share_file_store: ShareFileStore | None = None,
    native_store: NativeOAuthSessionStore | None = None,
    release_fetcher: ReleaseFetcher | None = None,
    release_cache: ReleaseCacheStore | None = None,
    verify_failure_tracker: _VerifyFailureTracker | None = None,
    telemetry_store: TelemetryStore | None = None,
    github_user_fetcher: GithubUserFetcher = default_fetch_github_user,
    admin_failure_tracker: _VerifyFailureTracker | None = None,
) -> type[BaseHTTPRequestHandler]:
    server_started_at = time.time()
    store = share_store or ShareStore(
        config.share_store_dir,
        default_ttl_hours=config.share_default_ttl_hours,
        max_ttl_hours=config.share_max_ttl_hours,
        max_count=config.share_max_count,
        max_total_bytes=config.share_max_total_bytes,
    )
    file_store = share_file_store or ShareFileStore(
        config.share_file_store_dir,
        default_ttl_hours=config.share_default_ttl_hours,
        max_ttl_hours=config.share_max_ttl_hours,
        max_count=config.share_file_max_count,
        max_total_bytes=config.share_file_max_total_bytes,
    )
    releases_store = release_cache or ReleaseCacheStore(
        config.release_repo,
        ttl_seconds=config.release_cache_ttl_seconds,
        token=config.github_release_token,
        fetcher=release_fetcher or default_fetch_releases,
    )
    telemetry = telemetry_store or TelemetryStore(config.telemetry_db_path)
    native_sessions = native_store or NativeOAuthSessionStore()
    share_limiter = _RateLimiter(config.share_rate_limit_per_min, window_seconds=60.0)
    share_file_limiter = _RateLimiter(
        config.share_file_rate_limit_per_min, window_seconds=60.0
    )
    native_start_limiter = _RateLimiter(
        config.native_start_rate_limit_per_min, window_seconds=60.0
    )
    native_verify_limiter = _RateLimiter(
        config.native_verify_rate_limit_per_min, window_seconds=60.0
    )
    telemetry_limiter = _RateLimiter(
        config.telemetry_rate_limit_per_min, window_seconds=60.0
    )
    admin_login_limiter = _RateLimiter(
        ADMIN_LOGIN_RATE_LIMIT_PER_MIN, window_seconds=60.0
    )
    failure_tracker = verify_failure_tracker or _VerifyFailureTracker()
    admin_tracker = admin_failure_tracker or _VerifyFailureTracker()

    def _safe_metric(metric: str) -> None:
        try:
            telemetry.record_server_metric(metric)
        except Exception:
            pass

    class ExMindOAuthHandler(BaseHTTPRequestHandler):
        # Never log query strings (which contain temporary OAuth codes) or tokens.
        def log_message(self, format: str, *args: Any) -> None:
            path = urlparse(self.path).path
            sys.stderr.write(f"[exmind-oauth] {self.command} {path} -> {args[1] if len(args) > 1 else ''}\n")

        def _send_common_security_headers(self) -> None:
            self.send_header("Cache-Control", "no-store")
            self.send_header("Pragma", "no-cache")
            self.send_header("Referrer-Policy", "no-referrer")
            self.send_header("X-Content-Type-Options", "nosniff")

        def _client_ip(self) -> str:
            peer = self.client_address[0] if self.client_address else ""
            if peer in ("127.0.0.1", "::1"):
                xff = self.headers.get("X-Forwarded-For", "").strip()
                if xff:
                    last = xff.rsplit(",", 1)[-1].strip()
                    if last:
                        return last
            return peer or "unknown"

        def _send_share_cors_headers(self) -> None:
            cors_origin = self._cors_origin_for_request()
            if not cors_origin:
                return
            self.send_header("Access-Control-Allow-Origin", cors_origin)
            self.send_header("Vary", "Origin")
            self.send_header("Access-Control-Allow-Methods", "GET, HEAD, POST, DELETE, OPTIONS")
            self.send_header(
                "Access-Control-Allow-Headers",
                "Content-Type, X-Share-Delete-Token, X-File-Name, X-File-Mime, X-Share-Ttl-Hours",
            )
            self.send_header(
                "Access-Control-Expose-Headers",
                "Content-Disposition, Content-Type",
            )

        @staticmethod
        def _is_share_path(path: str) -> bool:
            return path == "/api/share" or path.startswith("/api/share/")

        def _send_telemetry_cors_headers(self) -> None:
            cors_origin = self._cors_origin_for_request()
            if not cors_origin:
                return
            self.send_header("Access-Control-Allow-Origin", cors_origin)
            self.send_header("Vary", "Origin")
            self.send_header("Access-Control-Allow-Methods", "POST, OPTIONS")
            self.send_header("Access-Control-Allow-Headers", "Content-Type")

        def _send_json(
            self,
            status: int,
            payload: dict[str, Any],
            cors_origin: str | None = None,
            *,
            allow_share_cors: bool = False,
            allow_telemetry_cors: bool = False,
            extra_cookies: list[str] | None = None,
        ) -> None:
            body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
            self.send_response(status)
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self._send_common_security_headers()
            if allow_share_cors:
                self._send_share_cors_headers()
            elif allow_telemetry_cors:
                self._send_telemetry_cors_headers()
            elif cors_origin:
                self.send_header("Access-Control-Allow-Origin", cors_origin)
                self.send_header("Vary", "Origin")
            if extra_cookies:
                for cookie_str in extra_cookies:
                    self.send_header("Set-Cookie", cookie_str)
            self.end_headers()
            self.wfile.write(body)

        def _send_html(
            self,
            status: int,
            body: bytes,
            *,
            clear_cookie: bool = False,
            set_cookie: str | None = None,
            extra_cookies: list[str] | None = None,
            csp: str | None = None,
            frame_deny: bool = False,
            retry_after: int | None = None,
        ) -> None:
            self.send_response(status)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.send_header(
                "Content-Security-Policy",
                csp
                or "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'",
            )
            if frame_deny:
                self.send_header("X-Frame-Options", "DENY")
            if retry_after is not None and retry_after > 0:
                self.send_header("Retry-After", str(int(retry_after)))
            self._send_common_security_headers()
            if extra_cookies:
                for cookie_str in extra_cookies:
                    self.send_header("Set-Cookie", cookie_str)
            elif set_cookie:
                self.send_header("Set-Cookie", set_cookie)
            elif clear_cookie:
                self.send_header("Set-Cookie", self._format_state_cookie("", max_age=0))
            self.end_headers()
            self.wfile.write(body)

        def _format_state_cookie(self, value: str, *, max_age: int) -> str:
            parts = [
                f"{STATE_COOKIE_NAME}={value}",
                "Path=/auth/github",
                f"Max-Age={max_age}",
                "HttpOnly",
                "SameSite=Lax",
            ]
            if config.secure_cookie:
                parts.append("Secure")
            return "; ".join(parts)

        def _format_verify_csrf_cookie(self, value: str, *, max_age: int) -> str:
            parts = [
                f"{NATIVE_VERIFY_CSRF_COOKIE_NAME}={value}",
                "Path=/auth/github/native/verify",
                f"Max-Age={max_age}",
                "HttpOnly",
                "SameSite=Lax",
            ]
            if config.secure_cookie:
                parts.append("Secure")
            return "; ".join(parts)

        def _format_admin_session_cookie(self, value: str, *, max_age: int) -> str:
            parts = [
                f"{ADMIN_SESSION_COOKIE_NAME}={value}",
                "Path=/admin",
                f"Max-Age={max_age}",
                "HttpOnly",
                "SameSite=Lax",
            ]
            if config.secure_cookie:
                parts.append("Secure")
            return "; ".join(parts)

        def _format_admin_login_csrf_cookie(self, value: str, *, max_age: int) -> str:
            parts = [
                f"{ADMIN_LOGIN_CSRF_COOKIE_NAME}={value}",
                "Path=/admin/login",
                f"Max-Age={max_age}",
                "HttpOnly",
                "SameSite=Lax",
            ]
            if config.secure_cookie:
                parts.append("Secure")
            return "; ".join(parts)

        def _parse_cookie_jar(self) -> SimpleCookie:
            jar = SimpleCookie()
            try:
                jar.load(self.headers.get("Cookie", ""))
            except Exception:
                jar = SimpleCookie()
            return jar

        def _read_admin_session(self) -> dict[str, Any] | None:
            morsel = self._parse_cookie_jar().get(ADMIN_SESSION_COOKIE_NAME)
            if morsel is None:
                return None
            return config.verify_admin_session(morsel.value)

        def _verify_admin_csrf(self, session: dict[str, Any]) -> bool:
            header_csrf = self.headers.get("X-Admin-Csrf", "").strip()
            expected_csrf = str(session.get("csrf", ""))
            return bool(
                header_csrf
                and expected_csrf
                and hmac.compare_digest(expected_csrf, header_csrf)
            )

        def _admin_github_hint(self) -> str:
            if not config.admin_github_logins:
                return ""
            labels = []
            for login in config.admin_github_logins:
                labels.append("@Zsdhak1" if login == "zsdhak1" else f"@{login}")
            return "仅限 " + ", ".join(labels)

        def _cors_origin_for_request(self) -> str | None:
            req_origin = self.headers.get("Origin")
            if not req_origin:
                return None
            return config.resolve_allowed_origin(req_origin)

        def do_OPTIONS(self) -> None:
            parsed = urlparse(self.path)
            if self._is_share_path(parsed.path):
                self.send_response(HTTPStatus.NO_CONTENT)
                self._send_share_cors_headers()
                self._send_common_security_headers()
                self.end_headers()
                return
            if parsed.path.startswith("/api/telemetry/"):
                self.send_response(HTTPStatus.NO_CONTENT)
                self._send_telemetry_cors_headers()
                self._send_common_security_headers()
                self.end_headers()
                return
            if parsed.path != "/auth/github/health":
                self.send_response(HTTPStatus.NOT_FOUND)
                self.end_headers()
                return
            cors_origin = self._cors_origin_for_request()
            self.send_response(HTTPStatus.NO_CONTENT)
            if cors_origin:
                self.send_header("Access-Control-Allow-Origin", cors_origin)
                self.send_header("Access-Control-Allow-Methods", "GET, OPTIONS")
                self.send_header("Vary", "Origin")
            self.end_headers()

        def do_POST(self) -> None:
            parsed = urlparse(self.path)
            if parsed.path == "/api/telemetry/heartbeat":
                self._handle_telemetry_heartbeat()
                return
            if parsed.path == "/api/telemetry/error":
                self._handle_telemetry_error()
                return
            if parsed.path == "/admin/login":
                self._handle_admin_login_post()
                return
            if parsed.path == "/admin/logout":
                self._handle_admin_logout()
                return
            status_match = ADMIN_ERROR_STATUS_PATH_PATTERN.match(parsed.path)
            if status_match:
                self._handle_admin_error_status(status_match.group(1))
                return
            if parsed.path == "/api/share/files":
                self._handle_share_file_upload()
                return
            if parsed.path == "/api/share":
                self._handle_share_create()
                return
            if parsed.path == "/auth/github/native/start":
                self._handle_native_start(v2=False)
                return
            if parsed.path == "/auth/github/native/v2/start":
                self._handle_native_start(v2=True)
                return
            if parsed.path == "/auth/github/native/verify":
                self._handle_native_verify_post()
                return
            if parsed.path == "/auth/github/native/poll":
                self._handle_native_poll()
                return
            self._send_json(HTTPStatus.NOT_FOUND, {"ok": False, "error": "not_found"})

        def do_DELETE(self) -> None:
            parsed = urlparse(self.path)
            query = parse_qs(parsed.query, keep_blank_values=False)
            delete_token = (
                self.headers.get("X-Share-Delete-Token", "").strip()
                or (query.get("deleteToken") or [""])[0].strip()
            )
            if parsed.path.startswith("/api/share/files/"):
                file_id = unquote(parsed.path[len("/api/share/files/"):])
                status, payload = file_store.delete_file(file_id, delete_token)
                self._send_json(status, payload, allow_share_cors=True)
                return
            if not parsed.path.startswith("/api/share/"):
                self._send_json(HTTPStatus.NOT_FOUND, {"ok": False, "error": "not_found"})
                return
            share_id = unquote(parsed.path[len("/api/share/"):])
            status, payload = store.delete_share(share_id, delete_token)
            self._send_json(status, payload, allow_share_cors=True)

        def do_HEAD(self) -> None:
            parsed = urlparse(self.path)
            path = parsed.path
            if path.startswith("/api/share/files/"):
                file_id = unquote(path[len("/api/share/files/"):])
                status, meta = file_store.head_file(file_id)
                self.send_response(status)
                if status == HTTPStatus.OK and meta is not None:
                    mime_type = str(
                        meta.get("mimeType", "application/octet-stream")
                    ).lower()
                    content_type = (
                        mime_type
                        if mime_type in SAFE_INLINE_FILE_MIMES
                        else "application/octet-stream"
                    )
                    self.send_header("Content-Type", content_type)
                    self.send_header(
                        "Content-Length", str(int(meta.get("sizeBytes", 0)))
                    )
                else:
                    self.send_header("Content-Type", "application/json; charset=utf-8")
                    self.send_header("Content-Length", "0")
                self._send_common_security_headers()
                self._send_share_cors_headers()
                self.end_headers()
                return

            if path.startswith("/api/share/"):
                share_id = unquote(path[len("/api/share/"):])
                status, size_bytes = store.head_share(share_id)
                self.send_response(status)
                self.send_header("Content-Type", "application/json; charset=utf-8")
                self.send_header("Content-Length", str(size_bytes if status == HTTPStatus.OK else 0))
                self._send_common_security_headers()
                self._send_share_cors_headers()
                self.end_headers()
                return

            self.send_response(HTTPStatus.NOT_FOUND)
            self.send_header("Content-Length", "0")
            self._send_common_security_headers()
            self.end_headers()

        def do_GET(self) -> None:
            parsed = urlparse(self.path)
            path = parsed.path
            query = parse_qs(parsed.query, keep_blank_values=False)

            if path == "/auth/github/health":
                self._send_json(
                    HTTPStatus.OK,
                    {
                        "ok": True,
                        "configured": config.is_configured,
                        "nativeSupported": True,
                        "nativeV2Supported": True,
                        "legacyNativeSupported": config.allow_legacy_native_oauth,
                        "loginUrl": f"{config.public_base_url}/auth/github/login",
                        "nativeStartUrl": f"{config.public_base_url}/auth/github/native/start",
                        "nativeV2StartUrl": f"{config.public_base_url}/auth/github/native/v2/start",
                        "nativeVerifyUrl": f"{config.public_base_url}/auth/github/native/verify",
                        "callbackUrl": config.callback_url,
                        "scope": config.scope,
                    },
                    cors_origin=self._cors_origin_for_request(),
                )
                return

            if path == "/auth/github/login":
                self._handle_login(query)
                return

            if path == "/auth/github/native/verify":
                self._handle_native_verify_get()
                return

            if path == "/auth/github/callback":
                self._handle_callback(query)
                return

            if path == "/api/releases/latest":
                self._handle_releases_proxy(latest_only=True, query=query)
                return

            if path == "/api/releases":
                self._handle_releases_proxy(latest_only=False, query=query)
                return

            if path in ("/admin", "/admin/"):
                self._handle_admin_dashboard()
                return

            if path == "/admin/login":
                self._handle_admin_login_get()
                return

            if path == "/admin/auth/github/start":
                self._handle_admin_github_start()
                return

            if path == "/admin/api/overview":
                self._handle_admin_overview(query)
                return

            if path == "/admin/api/errors":
                self._handle_admin_errors_list(query)
                return

            err_match = ADMIN_ERROR_FP_PATH_PATTERN.match(path)
            if err_match:
                self._handle_admin_error_detail(err_match.group(1), query)
                return

            if path.startswith("/api/share/files/"):
                file_id = unquote(path[len("/api/share/files/"):])
                self._handle_share_file_get(file_id, query)
                return

            if path.startswith("/api/share/"):
                share_id = unquote(path[len("/api/share/"):])
                status, payload = store.get_share(share_id)
                self._send_json(status, payload, allow_share_cors=True)
                return

            self._send_json(HTTPStatus.NOT_FOUND, {"ok": False, "error": "not_found"})

        def _handle_releases_proxy(
            self,
            *,
            latest_only: bool,
            query: dict[str, list[str]],
        ) -> None:
            per_page = 20
            raw_pp = (query.get("per_page") or [""])[0].strip()
            if raw_pp:
                try:
                    per_page = max(1, min(20, int(raw_pp)))
                except ValueError:
                    per_page = 20
            client_etag = self.headers.get("If-None-Match", "").strip() or None
            status, payload, etag, cache_state = releases_store.get_releases(
                latest_only=latest_only,
                per_page=per_page,
                client_etag=client_etag,
            )
            if status == HTTPStatus.NOT_MODIFIED:
                _safe_metric("releases_hit")
                self.send_response(HTTPStatus.NOT_MODIFIED)
                if etag:
                    self.send_header("ETag", etag)
                self.send_header("Cache-Control", "public, max-age=60")
                self.send_header("X-ExMind-Cache", cache_state)
                self.send_header("X-Content-Type-Options", "nosniff")
                self.end_headers()
                return
            if status == HTTPStatus.OK:
                _safe_metric("releases_hit")
            body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
            self.send_response(status)
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            if etag:
                self.send_header("ETag", etag)
            self.send_header("Cache-Control", "public, max-age=60")
            self.send_header("X-ExMind-Cache", cache_state)
            self.send_header("X-Content-Type-Options", "nosniff")
            self.send_header("Referrer-Policy", "no-referrer")
            self.end_headers()
            self.wfile.write(body)

        def _handle_share_file_upload(self) -> None:
            if not share_file_limiter.allow(self._client_ip()):
                self._send_json(
                    HTTPStatus.TOO_MANY_REQUESTS,
                    {
                        "ok": False,
                        "error": "rate_limited",
                        "message": "上传文件过于频繁，请稍后再试",
                    },
                    allow_share_cors=True,
                )
                return
            raw_len = self.headers.get("Content-Length", "").strip()
            if not raw_len:
                self._send_json(
                    HTTPStatus.LENGTH_REQUIRED,
                    {
                        "ok": False,
                        "error": "missing_content_length",
                        "message": "缺少 Content-Length 请求头",
                    },
                    allow_share_cors=True,
                )
                return
            try:
                content_length = int(raw_len)
            except ValueError:
                self._send_json(
                    HTTPStatus.BAD_REQUEST,
                    {
                        "ok": False,
                        "error": "invalid_content_length",
                        "message": "Content-Length 格式不正确",
                    },
                    allow_share_cors=True,
                )
                return
            if content_length <= 0:
                self._send_json(
                    HTTPStatus.BAD_REQUEST,
                    {
                        "ok": False,
                        "error": "empty_file",
                        "message": "上传内容不能为空",
                    },
                    allow_share_cors=True,
                )
                return
            if content_length > config.share_file_max_bytes:
                limit_mb = config.share_file_max_bytes // (1024 * 1024)
                self._send_json(
                    HTTPStatus.REQUEST_ENTITY_TOO_LARGE,
                    {
                        "ok": False,
                        "error": "payload_too_large",
                        "message": f"单个在线文件超过 {limit_mb} MB 上限",
                    },
                    allow_share_cors=True,
                )
                return

            raw_bytes = self.rfile.read(content_length)
            if len(raw_bytes) != content_length:
                self._send_json(
                    HTTPStatus.BAD_REQUEST,
                    {
                        "ok": False,
                        "error": "incomplete_upload",
                        "message": "上传数据不完整，请重试",
                    },
                    allow_share_cors=True,
                )
                return

            raw_name = self.headers.get("X-File-Name", "file.bin")
            raw_mime = self.headers.get("X-File-Mime", "") or self.headers.get(
                "Content-Type", ""
            )
            ttl_raw = self.headers.get("X-Share-Ttl-Hours", "").strip()
            ttl_hours: int | None = None
            if ttl_raw:
                try:
                    ttl_hours = int(ttl_raw)
                except ValueError:
                    ttl_hours = None

            try:
                created = file_store.create_file(
                    raw_bytes=raw_bytes,
                    file_name=raw_name,
                    mime_type=raw_mime,
                    ttl_hours=ttl_hours,
                )
            except ShareStorageFullError:
                self._send_json(
                    HTTPStatus.INSUFFICIENT_STORAGE,
                    {
                        "ok": False,
                        "error": "storage_full",
                        "message": "服务器临时文件存储空间已达上限，请稍后再试或撤销旧文件",
                    },
                    allow_share_cors=True,
                )
                return
            except Exception:
                self._send_json(
                    HTTPStatus.INTERNAL_SERVER_ERROR,
                    {
                        "ok": False,
                        "error": "store_failed",
                        "message": "保存临时文件失败，请稍后重试",
                    },
                    allow_share_cors=True,
                )
                return

            file_id = created["fileId"]
            base = config.public_base_url or ""
            view_url = f"{base}/api/share/files/{file_id}"
            download_url = f"{view_url}?download=1"
            _safe_metric("share_file_upload")
            self._send_json(
                HTTPStatus.CREATED,
                {
                    "ok": True,
                    **created,
                    "viewUrl": view_url,
                    "downloadUrl": download_url,
                },
                allow_share_cors=True,
            )

        def _handle_share_file_get(
            self, file_id: str, query: dict[str, list[str]]
        ) -> None:
            status, meta, data_or_err = file_store.get_file(file_id)
            if status != HTTPStatus.OK or meta is None or not isinstance(data_or_err, bytes):
                payload = (
                    data_or_err
                    if isinstance(data_or_err, dict)
                    else {"ok": False, "error": "not_found", "message": "文件不存在"}
                )
                self._send_json(status, payload, allow_share_cors=True)
                return

            force_download = (query.get("download") or [""])[0].strip() in ("1", "true")
            file_name = _sanitize_share_file_name(str(meta.get("fileName", "file.bin")))
            mime_type = str(meta.get("mimeType", "application/octet-stream")).lower()
            can_inline = not force_download and mime_type in SAFE_INLINE_FILE_MIMES
            encoded_name = quote(file_name, safe="")

            self.send_response(HTTPStatus.OK)
            if can_inline:
                self.send_header("Content-Type", mime_type)
                self.send_header(
                    "Content-Disposition",
                    f"inline; filename*=UTF-8''{encoded_name}",
                )
                self.send_header(
                    "Content-Security-Policy",
                    "default-src 'none'; sandbox",
                )
            else:
                self.send_header("Content-Type", "application/octet-stream")
                self.send_header(
                    "Content-Disposition",
                    f"attachment; filename*=UTF-8''{encoded_name}",
                )
            self.send_header("Content-Length", str(len(data_or_err)))
            self.send_header("X-Content-Type-Options", "nosniff")
            self.send_header("Referrer-Policy", "no-referrer")
            self.send_header("Cache-Control", "private, max-age=300")
            self._send_share_cors_headers()
            self.end_headers()
            self.wfile.write(data_or_err)

        def _handle_share_create(self) -> None:
            if not share_limiter.allow(self._client_ip()):
                self._send_json(
                    HTTPStatus.TOO_MANY_REQUESTS,
                    {
                        "ok": False,
                        "error": "rate_limited",
                        "message": "创建分享过于频繁，请稍后再试",
                    },
                    allow_share_cors=True,
                )
                return
            raw_len = self.headers.get("Content-Length")
            if raw_len is None:
                self._send_json(
                    HTTPStatus.BAD_REQUEST,
                    {"ok": False, "error": "missing_content_length", "message": "缺少请求体长度"},
                    allow_share_cors=True,
                )
                return
            try:
                content_length = int(raw_len.strip())
            except ValueError:
                self._send_json(
                    HTTPStatus.BAD_REQUEST,
                    {"ok": False, "error": "invalid_content_length", "message": "请求体长度无效"},
                    allow_share_cors=True,
                )
                return
            if content_length < 0:
                self._send_json(
                    HTTPStatus.BAD_REQUEST,
                    {"ok": False, "error": "invalid_content_length", "message": "请求体长度无效"},
                    allow_share_cors=True,
                )
                return
            if content_length > config.share_max_bytes:
                self.close_connection = True
                self._send_json(
                    HTTPStatus.REQUEST_ENTITY_TOO_LARGE,
                    {
                        "ok": False,
                        "error": "payload_too_large",
                        "message": "导图体积超过 5 MB 限制",
                    },
                    allow_share_cors=True,
                )
                return

            raw_body = self.rfile.read(content_length)

            try:
                body = json.loads(raw_body.decode("utf-8"))
            except (UnicodeDecodeError, ValueError):
                self._send_json(
                    HTTPStatus.BAD_REQUEST,
                    {"ok": False, "error": "invalid_json", "message": "请求 JSON 格式不正确"},
                    allow_share_cors=True,
                )
                return

            if not isinstance(body, dict):
                self._send_json(
                    HTTPStatus.BAD_REQUEST,
                    {"ok": False, "error": "invalid_body", "message": "请求体必须是 JSON 对象"},
                    allow_share_cors=True,
                )
                return

            project = body.get("project")
            if not isinstance(project, dict) or not isinstance(project.get("nodes"), dict):
                self._send_json(
                    HTTPStatus.BAD_REQUEST,
                    {"ok": False, "error": "invalid_project", "message": "缺少有效的导图 project.nodes 数据"},
                    allow_share_cors=True,
                )
                return

            raw_ttl = body.get("ttlHours")
            ttl_hours: int | None = None
            if raw_ttl is not None:
                if isinstance(raw_ttl, bool) or not isinstance(raw_ttl, int):
                    self._send_json(
                        HTTPStatus.BAD_REQUEST,
                        {"ok": False, "error": "invalid_ttl", "message": "ttlHours 必须是整数"},
                        allow_share_cors=True,
                    )
                    return
                ttl_hours = raw_ttl

            raw_title = body.get("title")
            if raw_title is None:
                raw_title = project.get("name")
            title = str(raw_title or "未命名导图").strip()[:120] or "未命名导图"

            try:
                created = store.create_share(
                    project=project,
                    title=title,
                    ttl_hours=ttl_hours,
                )
            except ShareStorageFullError:
                self._send_json(
                    HTTPStatus.INSUFFICIENT_STORAGE,
                    {
                        "ok": False,
                        "error": "storage_full",
                        "message": "服务器分享存储空间已达上限，请稍后再试或撤销旧分享",
                    },
                    allow_share_cors=True,
                )
                return
            except OSError:
                self._send_json(
                    HTTPStatus.INTERNAL_SERVER_ERROR,
                    {"ok": False, "error": "storage_error", "message": "服务器保存分享快照失败"},
                    allow_share_cors=True,
                )
                return

            _safe_metric("share_create")
            self._send_json(
                HTTPStatus.CREATED,
                {
                    "ok": True,
                    "shareId": created["shareId"],
                    "shareUrl": f"{config.public_base_url}/?share={created['shareId']}",
                    "title": created["title"],
                    "createdAt": created["createdAt"],
                    "expiresAt": created["expiresAt"],
                    "deleteToken": created["deleteToken"],
                    "sizeBytes": created["sizeBytes"],
                },
                allow_share_cors=True,
            )

        def _read_small_json_body(self, max_bytes: int = 8192) -> dict[str, Any] | None:
            raw_len = self.headers.get("Content-Length")
            if raw_len is None:
                return {}
            try:
                content_length = int(raw_len.strip())
            except ValueError:
                return None
            if content_length < 0 or content_length > max_bytes:
                return None
            if content_length == 0:
                return {}
            raw = self.rfile.read(content_length)
            try:
                parsed = json.loads(raw.decode("utf-8"))
            except (UnicodeDecodeError, ValueError):
                return None
            return parsed if isinstance(parsed, dict) else None

        def _handle_native_start(self, *, v2: bool = True) -> None:
            if not native_start_limiter.allow(self._client_ip()):
                self._send_json(
                    HTTPStatus.TOO_MANY_REQUESTS,
                    {
                        "ok": False,
                        "error": "rate_limited",
                        "message": "发起登录过于频繁，请稍后再试",
                    },
                )
                return
            if not config.is_configured:
                self._send_json(
                    HTTPStatus.SERVICE_UNAVAILABLE,
                    {
                        "ok": False,
                        "error": "not_configured",
                        "message": "服务端尚未配置 GitHub OAuth 凭据",
                    },
                )
                return
            if not v2 and not config.allow_legacy_native_oauth:
                self._send_json(
                    HTTPStatus.GONE,
                    {
                        "ok": False,
                        "error": "legacy_native_disabled",
                        "message": "旧版原生 OAuth 登录协议已下线，请更新至最新版 ExMind 客户端",
                    },
                )
                return
            body = self._read_small_json_body()
            if body is None:
                self._send_json(
                    HTTPStatus.BAD_REQUEST,
                    {"ok": False, "error": "invalid_json", "message": "请求体格式无效"},
                )
                return
            platform = str(body.get("platform") or "android")
            created = native_sessions.create_session(
                platform=platform,
                require_user_code=v2,
            )
            if v2:
                _safe_metric("oauth_v2_start")
                verification_url = f"{config.public_base_url}/auth/github/native/verify"
                self._send_json(
                    HTTPStatus.CREATED,
                    {
                        "ok": True,
                        "sessionId": created["sessionId"],
                        "pollSecret": created["pollSecret"],
                        "userCode": created["userCode"],
                        "verificationUrl": verification_url,
                        "expiresIn": created["expiresIn"],
                        "pollIntervalMs": created["pollIntervalMs"],
                    },
                )
                return

            _safe_metric("oauth_v1_start")
            login_url = (
                f"{config.public_base_url}/auth/github/login?"
                + urlencode({"mode": "native", "session": created["sessionId"]})
            )
            self._send_json(
                HTTPStatus.CREATED,
                {
                    "ok": True,
                    "sessionId": created["sessionId"],
                    "pollSecret": created["pollSecret"],
                    "loginUrl": login_url,
                    "expiresIn": created["expiresIn"],
                    "pollIntervalMs": created["pollIntervalMs"],
                },
            )

        def _send_verify_form(
            self,
            status: int,
            *,
            error_message: str | None = None,
            csrf_sid: str | None = None,
            retry_after: int | None = None,
        ) -> None:
            sid = csrf_sid or secrets.token_urlsafe(16)
            csrf_token = secrets.token_urlsafe(32)
            csrf_cookie_val = config.sign_state_cookie(
                {
                    "sid": sid,
                    "csrf": csrf_token,
                    "exp": int(time.time()) + STATE_TTL_SECONDS,
                }
            )
            body = _render_native_verify_html(
                csrf_token=csrf_token,
                error_message=error_message,
            )
            self._send_html(
                status,
                body,
                set_cookie=self._format_verify_csrf_cookie(
                    csrf_cookie_val, max_age=STATE_TTL_SECONDS
                ),
                csp=(
                    "default-src 'none'; style-src 'unsafe-inline'; "
                    "base-uri 'none'; form-action 'self'; frame-ancestors 'none'"
                ),
                frame_deny=True,
                retry_after=retry_after,
            )

        def _read_small_form_body(self, max_bytes: int = 4096) -> dict[str, list[str]] | None:
            raw_len = self.headers.get("Content-Length")
            if raw_len is None:
                return {}
            try:
                content_length = int(raw_len.strip())
            except ValueError:
                return None
            if content_length < 0 or content_length > max_bytes:
                return None
            if content_length == 0:
                return {}
            raw = self.rfile.read(content_length)
            try:
                text = raw.decode("utf-8")
            except UnicodeDecodeError:
                return None
            return parse_qs(text, keep_blank_values=True)

        def _handle_native_verify_get(self) -> None:
            if not config.is_configured:
                body = _render_result_html(
                    title="OAuth 尚未配置完成",
                    message=(
                        "服务端尚未填写 GITHUB_CLIENT_ID / GITHUB_CLIENT_SECRET。"
                        "请在服务器 /etc/exmind-oauth.env 中补齐并重启 exmind-oauth 服务。"
                    ),
                    is_error=True,
                )
                self._send_html(HTTPStatus.SERVICE_UNAVAILABLE, body, frame_deny=True)
                return
            self._send_verify_form(HTTPStatus.OK)

        def _handle_native_verify_post(self) -> None:
            client_ip = self._client_ip()
            if not native_verify_limiter.allow(client_ip):
                self._send_verify_form(
                    HTTPStatus.TOO_MANY_REQUESTS,
                    error_message="验证请求过于频繁，请稍后再试。",
                )
                return
            if not config.is_configured:
                body = _render_result_html(
                    title="OAuth 尚未配置完成",
                    message=(
                        "服务端尚未填写 GITHUB_CLIENT_ID / GITHUB_CLIENT_SECRET。"
                        "请在服务器 /etc/exmind-oauth.env 中补齐并重启 exmind-oauth 服务。"
                    ),
                    is_error=True,
                )
                self._send_html(HTTPStatus.SERVICE_UNAVAILABLE, body, frame_deny=True)
                return

            form = self._read_small_form_body()
            if form is None:
                self._send_verify_form(
                    HTTPStatus.BAD_REQUEST,
                    error_message="提交的数据格式无效，请重试。",
                )
                return

            raw_cookie_header = self.headers.get("Cookie", "")
            cookie_jar = SimpleCookie()
            try:
                cookie_jar.load(raw_cookie_header)
            except Exception:
                cookie_jar = SimpleCookie()
            csrf_morsel = cookie_jar.get(NATIVE_VERIFY_CSRF_COOKIE_NAME)
            csrf_payload = (
                config.verify_state_cookie(csrf_morsel.value)
                if csrf_morsel is not None
                else None
            )
            form_csrf = (form.get("csrf_token") or [""])[0].strip()
            cookie_csrf = (
                str(csrf_payload.get("csrf", ""))
                if isinstance(csrf_payload, dict)
                else ""
            )
            csrf_sid = (
                str(csrf_payload.get("sid", ""))
                if isinstance(csrf_payload, dict)
                else ""
            )
            if (
                not cookie_csrf
                or not csrf_sid
                or not form_csrf
                or not hmac.compare_digest(cookie_csrf, form_csrf)
            ):
                self._send_verify_form(
                    HTTPStatus.FORBIDDEN,
                    error_message="安全校验失败或页面已过期，请重新输入授权码。",
                )
                return

            ip_wait = failure_tracker.acquire_ip_attempt(client_ip)
            if ip_wait > 0:
                self._send_verify_form(
                    HTTPStatus.TOO_MANY_REQUESTS,
                    error_message=f"验证错误次数过多，请在 {ip_wait} 秒后重试。",
                    csrf_sid=csrf_sid,
                    retry_after=ip_wait,
                )
                return

            verify_error_response: tuple[int, str, int | None] | None = None
            pending: dict[str, Any] | None = None
            try:
                if failure_tracker.is_csrf_locked(csrf_sid):
                    verify_error_response = (
                        HTTPStatus.TOO_MANY_REQUESTS,
                        "当前验证页面错误次数过多，请刷新页面后重新输入授权码。",
                        None,
                    )
                else:
                    raw_user_code = (form.get("user_code") or [""])[0]
                    outcome, pending = native_sessions.verify_and_consume_user_code(
                        raw_user_code
                    )
                    if outcome == "empty":
                        verify_error_response = (
                            HTTPStatus.BAD_REQUEST,
                            "请输入 ExMind 中显示的 8 位授权码。",
                            None,
                        )
                    elif outcome != "ok" or pending is None:
                        csrf_locked, retry_after = failure_tracker.record_failure(
                            client_ip, csrf_sid
                        )
                        if csrf_locked:
                            verify_error_response = (
                                HTTPStatus.TOO_MANY_REQUESTS,
                                "当前验证页面错误次数过多，请刷新页面后重新输入授权码。",
                                retry_after or None,
                            )
                        else:
                            verify_error_response = (
                                HTTPStatus.BAD_REQUEST,
                                "授权码无效或已过期，请核对 ExMind 中显示的授权码后重试。",
                                retry_after or None,
                            )
                    else:
                        failure_tracker.record_success(client_ip, csrf_sid)
            finally:
                failure_tracker.release_ip_attempt(client_ip)

            if verify_error_response is not None or pending is None:
                status, err_msg, retry_after = verify_error_response or (
                    HTTPStatus.BAD_REQUEST,
                    "授权码无效或已过期，请核对 ExMind 中显示的授权码后重试。",
                    None,
                )
                self._send_verify_form(
                    status,
                    error_message=err_msg,
                    csrf_sid=csrf_sid,
                    retry_after=retry_after,
                )
                return

            state = secrets.token_urlsafe(32)
            cookie_token = config.sign_state_cookie(
                {
                    "state": state,
                    "mode": "native",
                    "sessionId": pending["sessionId"],
                    "platform": pending["platform"],
                    "exp": int(time.time()) + STATE_TTL_SECONDS,
                }
            )
            authorize_params = urlencode(
                {
                    "client_id": config.client_id,
                    "redirect_uri": config.callback_url,
                    "scope": config.scope,
                    "state": state,
                }
            )
            location = f"{GITHUB_AUTHORIZE_URL}?{authorize_params}"
            self.send_response(HTTPStatus.FOUND)
            self.send_header("Location", location)
            self.send_header(
                "Set-Cookie",
                self._format_state_cookie(cookie_token, max_age=STATE_TTL_SECONDS),
            )
            self.send_header(
                "Set-Cookie",
                self._format_verify_csrf_cookie("", max_age=0),
            )
            self.send_header("X-Frame-Options", "DENY")
            self._send_common_security_headers()
            self.end_headers()

        def _handle_native_poll(self) -> None:
            body = self._read_small_json_body()
            if body is None:
                self._send_json(
                    HTTPStatus.BAD_REQUEST,
                    {"ok": False, "error": "invalid_json", "message": "请求体格式无效"},
                )
                return
            session_id = str(body.get("sessionId") or "").strip()
            poll_secret = str(body.get("pollSecret") or "").strip()
            status, payload = native_sessions.poll_session(session_id, poll_secret)
            self._send_json(status, payload)

        def _handle_login(self, query: dict[str, list[str]]) -> None:
            if not config.is_configured:
                body = _render_result_html(
                    title="OAuth 尚未配置完成",
                    message=(
                        "服务端尚未填写 GITHUB_CLIENT_ID / GITHUB_CLIENT_SECRET。"
                        "请在服务器 /etc/exmind-oauth.env 中补齐并重启 exmind-oauth 服务。"
                    ),
                    is_error=True,
                )
                self._send_html(HTTPStatus.SERVICE_UNAVAILABLE, body)
                return

            mode = (query.get("mode") or ["web"])[0].strip().lower()
            if mode == "native":
                if not config.allow_legacy_native_oauth:
                    body = _render_native_result_html(
                        title="请更新 ExMind 客户端",
                        message=(
                            "旧版直跳授权链接已停用。请更新至最新版 ExMind，并通过授权码验证页面"
                            "（/auth/github/native/verify）输入应用内显示的一次性授权码完成登录。"
                        ),
                        is_error=True,
                    )
                    self._send_html(HTTPStatus.BAD_REQUEST, body, frame_deny=True)
                    return

                session_id = (query.get("session") or [""])[0].strip()
                if native_sessions.is_v2_pending(session_id):
                    body = _render_native_result_html(
                        title="请通过授权码页面验证",
                        message=(
                            "当前登录会话需在授权码验证页面（/auth/github/native/verify）"
                            "输入 ExMind 中显示的 8 位一次性授权码后继续。"
                        ),
                        is_error=True,
                    )
                    self._send_html(HTTPStatus.BAD_REQUEST, body, frame_deny=True)
                    return

                pending = native_sessions.get_pending(session_id)
                if pending is None:
                    body = _render_native_result_html(
                        title="登录会话已失效",
                        message="此次授权链接已过期或已完成，请返回 ExMind 重新点击登录。",
                        is_error=True,
                    )
                    self._send_html(HTTPStatus.BAD_REQUEST, body, frame_deny=True)
                    return

                state = secrets.token_urlsafe(32)
                cookie_token = config.sign_state_cookie(
                    {
                        "state": state,
                        "mode": "native",
                        "sessionId": pending["sessionId"],
                        "platform": pending["platform"],
                        "exp": int(time.time()) + STATE_TTL_SECONDS,
                    }
                )
                authorize_params = urlencode(
                    {
                        "client_id": config.client_id,
                        "redirect_uri": config.callback_url,
                        "scope": config.scope,
                        "state": state,
                    }
                )
                location = f"{GITHUB_AUTHORIZE_URL}?{authorize_params}"
                self.send_response(HTTPStatus.FOUND)
                self.send_header("Location", location)
                self.send_header(
                    "Set-Cookie",
                    self._format_state_cookie(cookie_token, max_age=STATE_TTL_SECONDS),
                )
                self._send_common_security_headers()
                self.end_headers()
                return

            requested_origin = (query.get("origin") or [None])[0]
            target_origin = config.resolve_allowed_origin(requested_origin)
            if target_origin is None:
                body = _render_result_html(
                    title="来源域名未获允许",
                    message="请求的 origin 不在服务器 ALLOWED_ORIGINS 白名单内。",
                    is_error=True,
                )
                self._send_html(HTTPStatus.FORBIDDEN, body)
                return

            raw_nonce = (query.get("nonce") or [""])[0].strip()
            if raw_nonce and not NONCE_PATTERN.match(raw_nonce):
                body = _render_result_html(
                    title="无效的授权请求",
                    message="nonce 参数格式不正确，请关闭此窗口后重试。",
                    is_error=True,
                )
                self._send_html(HTTPStatus.BAD_REQUEST, body)
                return

            state = secrets.token_urlsafe(32)
            cookie_token = config.sign_state_cookie(
                {
                    "state": state,
                    "origin": target_origin,
                    "nonce": raw_nonce,
                    "exp": int(time.time()) + STATE_TTL_SECONDS,
                }
            )
            authorize_params = urlencode(
                {
                    "client_id": config.client_id,
                    "redirect_uri": config.callback_url,
                    "scope": config.scope,
                    "state": state,
                }
            )
            _safe_metric("oauth_web_login")
            location = f"{GITHUB_AUTHORIZE_URL}?{authorize_params}"
            self.send_response(HTTPStatus.FOUND)
            self.send_header("Location", location)
            self.send_header(
                "Set-Cookie",
                self._format_state_cookie(cookie_token, max_age=STATE_TTL_SECONDS),
            )
            self._send_common_security_headers()
            self.end_headers()

        def _read_bounded_json_body(
            self, max_bytes: int, *, allow_telemetry_cors: bool = False
        ) -> dict[str, Any] | None:
            raw_len = self.headers.get("Content-Length")
            if raw_len is None:
                self._send_json(
                    HTTPStatus.LENGTH_REQUIRED,
                    {"ok": False, "error": "missing_content_length"},
                    allow_telemetry_cors=allow_telemetry_cors,
                )
                return None
            try:
                content_length = int(raw_len.strip())
            except ValueError:
                self._send_json(
                    HTTPStatus.BAD_REQUEST,
                    {"ok": False, "error": "invalid_content_length"},
                    allow_telemetry_cors=allow_telemetry_cors,
                )
                return None
            if content_length <= 0:
                self._send_json(
                    HTTPStatus.BAD_REQUEST,
                    {"ok": False, "error": "empty_body"},
                    allow_telemetry_cors=allow_telemetry_cors,
                )
                return None
            if content_length > max_bytes:
                self.close_connection = True
                self._send_json(
                    HTTPStatus.REQUEST_ENTITY_TOO_LARGE,
                    {"ok": False, "error": "payload_too_large"},
                    allow_telemetry_cors=allow_telemetry_cors,
                )
                return None
            raw = self.rfile.read(content_length)
            try:
                parsed = json.loads(raw.decode("utf-8"))
            except (UnicodeDecodeError, ValueError):
                self._send_json(
                    HTTPStatus.BAD_REQUEST,
                    {"ok": False, "error": "invalid_json"},
                    allow_telemetry_cors=allow_telemetry_cors,
                )
                return None
            if not isinstance(parsed, dict):
                self._send_json(
                    HTTPStatus.BAD_REQUEST,
                    {"ok": False, "error": "invalid_body"},
                    allow_telemetry_cors=allow_telemetry_cors,
                )
                return None
            return parsed

        def _handle_telemetry_heartbeat(self) -> None:
            if not telemetry_limiter.allow(self._client_ip()):
                self._send_json(
                    HTTPStatus.TOO_MANY_REQUESTS,
                    {"ok": False, "error": "rate_limited"},
                    allow_telemetry_cors=True,
                )
                return
            payload = self._read_bounded_json_body(
                TELEMETRY_HEARTBEAT_MAX_BYTES, allow_telemetry_cors=True
            )
            if payload is None:
                return
            try:
                telemetry.record_heartbeat(payload)
            except ValueError as exc:
                self._send_json(
                    HTTPStatus.BAD_REQUEST,
                    {"ok": False, "error": "invalid_payload", "message": str(exc)},
                    allow_telemetry_cors=True,
                )
                return
            except Exception:
                self._send_json(
                    HTTPStatus.INTERNAL_SERVER_ERROR,
                    {"ok": False, "error": "store_failed"},
                    allow_telemetry_cors=True,
                )
                return
            self._send_json(
                HTTPStatus.OK, {"ok": True}, allow_telemetry_cors=True
            )

        def _handle_telemetry_error(self) -> None:
            if not telemetry_limiter.allow(self._client_ip()):
                self._send_json(
                    HTTPStatus.TOO_MANY_REQUESTS,
                    {"ok": False, "error": "rate_limited"},
                    allow_telemetry_cors=True,
                )
                return
            payload = self._read_bounded_json_body(
                TELEMETRY_ERROR_MAX_BYTES, allow_telemetry_cors=True
            )
            if payload is None:
                return
            try:
                fingerprint = telemetry.record_error(payload)
            except ValueError as exc:
                self._send_json(
                    HTTPStatus.BAD_REQUEST,
                    {"ok": False, "error": "invalid_payload", "message": str(exc)},
                    allow_telemetry_cors=True,
                )
                return
            except Exception:
                self._send_json(
                    HTTPStatus.INTERNAL_SERVER_ERROR,
                    {"ok": False, "error": "store_failed"},
                    allow_telemetry_cors=True,
                )
                return
            self._send_json(
                HTTPStatus.OK,
                {"ok": True, "fingerprint": fingerprint},
                allow_telemetry_cors=True,
            )

        def _send_admin_login_page(
            self,
            status: int,
            *,
            error_message: str = "",
            csrf_sid: str | None = None,
            retry_after: int | None = None,
            clear_state_cookie: bool = False,
        ) -> None:
            sid = csrf_sid or secrets.token_urlsafe(16)
            csrf_token = secrets.token_urlsafe(32)
            csrf_cookie_val = config.sign_state_cookie(
                {
                    "sid": sid,
                    "csrf": csrf_token,
                    "exp": int(time.time()) + STATE_TTL_SECONDS,
                }
            )
            cookies = [
                self._format_admin_login_csrf_cookie(
                    csrf_cookie_val, max_age=STATE_TTL_SECONDS
                )
            ]
            if clear_state_cookie:
                cookies.append(self._format_state_cookie("", max_age=0))
            body = render_admin_login_html(
                github_enabled=config.admin_github_enabled,
                password_enabled=config.admin_password_enabled,
                csrf_token=csrf_token,
                error_message=error_message,
                admin_github_hint=self._admin_github_hint(),
            )
            self._send_html(
                status,
                body,
                extra_cookies=cookies,
                csp=ADMIN_LOGIN_CSP,
                frame_deny=True,
                retry_after=retry_after,
            )

        def _redirect_admin(
            self, location: str, *, extra_cookies: list[str] | None = None
        ) -> None:
            self.send_response(HTTPStatus.FOUND)
            self.send_header("Location", location)
            self.send_header("X-Frame-Options", "DENY")
            if extra_cookies:
                for cookie_str in extra_cookies:
                    self.send_header("Set-Cookie", cookie_str)
            self._send_common_security_headers()
            self.end_headers()

        def _handle_admin_login_get(self) -> None:
            if self._read_admin_session() is not None:
                self._redirect_admin("/admin")
                return
            self._send_admin_login_page(HTTPStatus.OK)

        def _handle_admin_login_post(self) -> None:
            client_ip = self._client_ip()
            if not admin_login_limiter.allow(client_ip):
                self._send_admin_login_page(
                    HTTPStatus.TOO_MANY_REQUESTS,
                    error_message="登录尝试过于频繁，请稍后再试。",
                )
                return
            if not config.admin_password_enabled:
                self._send_admin_login_page(
                    HTTPStatus.FORBIDDEN,
                    error_message="服务端未启用管理员口令登录。",
                )
                return

            form = self._read_small_form_body()
            if form is None:
                self._send_admin_login_page(
                    HTTPStatus.BAD_REQUEST,
                    error_message="提交的数据格式无效。",
                )
                return

            morsel = self._parse_cookie_jar().get(ADMIN_LOGIN_CSRF_COOKIE_NAME)
            csrf_payload = (
                config.verify_state_cookie(morsel.value) if morsel is not None else None
            )
            form_csrf = (form.get("csrf_token") or [""])[0].strip()
            cookie_csrf = (
                str(csrf_payload.get("csrf", ""))
                if isinstance(csrf_payload, dict)
                else ""
            )
            csrf_sid = (
                str(csrf_payload.get("sid", ""))
                if isinstance(csrf_payload, dict)
                else ""
            )
            if (
                not cookie_csrf
                or not csrf_sid
                or not form_csrf
                or not hmac.compare_digest(cookie_csrf, form_csrf)
            ):
                self._send_admin_login_page(
                    HTTPStatus.FORBIDDEN,
                    error_message="安全校验失败或页面已过期，请刷新后重试。",
                )
                return

            ip_wait = admin_tracker.acquire_ip_attempt(client_ip)
            if ip_wait > 0:
                self._send_admin_login_page(
                    HTTPStatus.TOO_MANY_REQUESTS,
                    error_message=f"口令错误次数过多，请在 {ip_wait} 秒后重试。",
                    csrf_sid=csrf_sid,
                    retry_after=ip_wait,
                )
                return

            password = (form.get("password") or [""])[0]
            auth_ok = False
            error_resp: tuple[int, str, int | None] | None = None
            try:
                if admin_tracker.is_csrf_locked(csrf_sid):
                    error_resp = (
                        HTTPStatus.TOO_MANY_REQUESTS,
                        "当前页面错误次数过多，请刷新页面后重试。",
                        None,
                    )
                elif not config.verify_admin_password(password):
                    csrf_locked, retry_after = admin_tracker.record_failure(
                        client_ip, csrf_sid
                    )
                    if csrf_locked:
                        error_resp = (
                            HTTPStatus.TOO_MANY_REQUESTS,
                            "当前页面错误次数过多，请刷新页面后重试。",
                            retry_after or None,
                        )
                    else:
                        error_resp = (
                            HTTPStatus.UNAUTHORIZED,
                            "管理员口令不正确。",
                            retry_after or None,
                        )
                else:
                    admin_tracker.record_success(client_ip, csrf_sid)
                    auth_ok = True
            finally:
                admin_tracker.release_ip_attempt(client_ip)

            if not auth_ok:
                status, err_msg, retry_after = error_resp or (
                    HTTPStatus.UNAUTHORIZED,
                    "管理员口令不正确。",
                    None,
                )
                self._send_admin_login_page(
                    status,
                    error_message=err_msg,
                    csrf_sid=csrf_sid,
                    retry_after=retry_after,
                )
                return

            session_cookie = config.sign_admin_session(
                sub="admin",
                method="password",
            )
            self._redirect_admin(
                "/admin",
                extra_cookies=[
                    self._format_admin_session_cookie(
                        session_cookie, max_age=ADMIN_SESSION_TTL_SECONDS
                    ),
                    self._format_admin_login_csrf_cookie("", max_age=0),
                ],
            )

        def _handle_admin_logout(self) -> None:
            session = self._read_admin_session()
            if session is None:
                self._send_json(
                    HTTPStatus.UNAUTHORIZED,
                    {"ok": False, "error": "unauthorized"},
                )
                return
            if not self._verify_admin_csrf(session):
                self._send_json(
                    HTTPStatus.FORBIDDEN,
                    {"ok": False, "error": "csrf_mismatch"},
                )
                return
            self._send_json(
                HTTPStatus.OK,
                {"ok": True},
                extra_cookies=[self._format_admin_session_cookie("", max_age=0)],
            )

        def _handle_admin_github_start(self) -> None:
            if not config.admin_github_enabled:
                self._send_admin_login_page(
                    HTTPStatus.SERVICE_UNAVAILABLE,
                    error_message="服务端尚未配置 GitHub OAuth 管理员登录。",
                )
                return
            state = secrets.token_urlsafe(32)
            cookie_token = config.sign_state_cookie(
                {
                    "state": state,
                    "mode": "admin",
                    "exp": int(time.time()) + STATE_TTL_SECONDS,
                }
            )
            authorize_params = urlencode(
                {
                    "client_id": config.client_id,
                    "redirect_uri": config.callback_url,
                    "scope": "read:user",
                    "state": state,
                }
            )
            location = f"{GITHUB_AUTHORIZE_URL}?{authorize_params}"
            self._redirect_admin(
                location,
                extra_cookies=[
                    self._format_state_cookie(cookie_token, max_age=STATE_TTL_SECONDS)
                ],
            )

        def _handle_admin_callback(self, query: dict[str, list[str]]) -> None:
            if not config.admin_github_enabled:
                self._send_admin_login_page(
                    HTTPStatus.SERVICE_UNAVAILABLE,
                    error_message="服务端未启用 GitHub OAuth 管理员登录。",
                    clear_state_cookie=True,
                )
                return
            gh_error = (query.get("error") or [""])[0]
            if gh_error:
                desc = (query.get("error_description") or [gh_error])[0]
                self._send_admin_login_page(
                    HTTPStatus.UNAUTHORIZED,
                    error_message=f"GitHub 授权未完成：{desc}",
                    clear_state_cookie=True,
                )
                return
            code = (query.get("code") or [""])[0].strip()
            if not code:
                self._send_admin_login_page(
                    HTTPStatus.BAD_REQUEST,
                    error_message="GitHub 未返回授权码（code）。",
                    clear_state_cookie=True,
                )
                return
            try:
                token_data = exchanger(
                    config.client_id,
                    config.client_secret,
                    code,
                    config.callback_url,
                )
            except (HTTPError, URLError, TimeoutError, ValueError) as exc:
                self._send_admin_login_page(
                    HTTPStatus.BAD_GATEWAY,
                    error_message=f"向 GitHub 换取令牌失败：{type(exc).__name__}",
                    clear_state_cookie=True,
                )
                return

            access_token = str(token_data.get("access_token", "")).strip()
            if not access_token:
                self._send_admin_login_page(
                    HTTPStatus.BAD_REQUEST,
                    error_message="GitHub 未返回有效的 access_token。",
                    clear_state_cookie=True,
                )
                return

            login = ""
            try:
                login = str(github_user_fetcher(access_token) or "").strip()
            except (HTTPError, URLError, TimeoutError, ValueError, OSError):
                self._send_admin_login_page(
                    HTTPStatus.BAD_GATEWAY,
                    error_message="获取 GitHub 账号信息失败，请重试。",
                    clear_state_cookie=True,
                )
                return
            finally:
                access_token = ""

            if not login or login.lower() not in config.admin_github_logins:
                label = f"@{login}" if login else "未知账号"
                self._send_admin_login_page(
                    HTTPStatus.FORBIDDEN,
                    error_message=f"{label} 不在控制台管理员白名单内。",
                    clear_state_cookie=True,
                )
                return

            session_cookie = config.sign_admin_session(
                sub=login,
                method="github",
            )
            self._redirect_admin(
                "/admin",
                extra_cookies=[
                    self._format_admin_session_cookie(
                        session_cookie, max_age=ADMIN_SESSION_TTL_SECONDS
                    ),
                    self._format_state_cookie("", max_age=0),
                ],
            )

        def _handle_admin_dashboard(self) -> None:
            session = self._read_admin_session()
            if session is None:
                self._redirect_admin("/admin/login")
                return
            body = render_admin_dashboard_html(
                admin_sub=str(session["sub"]),
                auth_method=str(session["method"]),
                csrf_token=str(session["csrf"]),
            )
            self._send_html(
                HTTPStatus.OK,
                body,
                csp=ADMIN_CSP,
                frame_deny=True,
            )

        def _handle_admin_overview(self, query: dict[str, list[str]]) -> None:
            if self._read_admin_session() is None:
                self._send_json(
                    HTTPStatus.UNAUTHORIZED,
                    {"ok": False, "error": "unauthorized"},
                )
                return
            raw_days = (query.get("days") or ["7"])[0].strip()
            try:
                days = int(raw_days)
            except ValueError:
                days = 7
            if days not in (0, 7, 30):
                days = 7
            overview = telemetry.get_overview(days=days)
            share_stats = store.stats()
            file_stats = file_store.stats()
            now_epoch = time.time()
            payload = {
                "ok": True,
                **overview,
                "uptimeSeconds": max(0, int(now_epoch - server_started_at)),
                "shareCount": share_stats["count"],
                "shareBytes": share_stats["totalBytes"],
                "shareFileCount": file_stats["count"],
                "shareFileBytes": file_stats["totalBytes"],
                "telemetryDbBytes": telemetry.get_db_size_bytes(),
                "allowLegacyNativeOAuth": config.allow_legacy_native_oauth,
                "releaseCacheWarm": releases_store.is_warm(),
                "now": int(now_epoch),
            }
            self._send_json(HTTPStatus.OK, payload)

        def _handle_admin_errors_list(self, query: dict[str, list[str]]) -> None:
            if self._read_admin_session() is None:
                self._send_json(
                    HTTPStatus.UNAUTHORIZED,
                    {"ok": False, "error": "unauthorized"},
                )
                return
            raw_limit = (query.get("limit") or ["50"])[0].strip()
            raw_offset = (query.get("offset") or ["0"])[0].strip()
            try:
                limit = int(raw_limit)
            except ValueError:
                limit = 50
            try:
                offset = int(raw_offset)
            except ValueError:
                offset = 0
            data = telemetry.list_error_groups(
                status=(query.get("status") or [None])[0],
                version=(query.get("version") or [None])[0],
                platform=(query.get("platform") or [None])[0],
                q=(query.get("q") or [None])[0],
                limit=limit,
                offset=offset,
            )
            self._send_json(HTTPStatus.OK, {"ok": True, **data})

        def _handle_admin_error_detail(
            self,
            fingerprint: str,
            query: dict[str, list[str]] | None = None,
        ) -> None:
            if self._read_admin_session() is None:
                self._send_json(
                    HTTPStatus.UNAUTHORIZED,
                    {"ok": False, "error": "unauthorized"},
                )
                return
            raw_include = ((query or {}).get("includeEventDetails") or [""])[0].strip().lower()
            include_event_details = raw_include in {"1", "true"}
            detail = telemetry.get_error_group_detail(
                fingerprint,
                include_event_details=include_event_details,
            )
            if detail is None:
                self._send_json(
                    HTTPStatus.NOT_FOUND,
                    {"ok": False, "error": "not_found"},
                )
                return
            self._send_json(HTTPStatus.OK, {"ok": True, **detail})

        def _handle_admin_error_status(self, fingerprint: str) -> None:
            session = self._read_admin_session()
            if session is None:
                self._send_json(
                    HTTPStatus.UNAUTHORIZED,
                    {"ok": False, "error": "unauthorized"},
                )
                return
            if not self._verify_admin_csrf(session):
                self._send_json(
                    HTTPStatus.FORBIDDEN,
                    {"ok": False, "error": "csrf_mismatch"},
                )
                return
            payload = self._read_bounded_json_body(1024)
            if payload is None:
                return
            new_status = str(payload.get("status") or "").strip().lower()
            try:
                updated = telemetry.update_error_group_status(fingerprint, new_status)
            except ValueError as exc:
                self._send_json(
                    HTTPStatus.BAD_REQUEST,
                    {"ok": False, "error": "invalid_status", "message": str(exc)},
                )
                return
            if not updated:
                self._send_json(
                    HTTPStatus.NOT_FOUND,
                    {"ok": False, "error": "not_found"},
                )
                return
            self._send_json(
                HTTPStatus.OK,
                {"ok": True, "fingerprint": fingerprint.lower(), "status": new_status},
            )

        def _handle_callback(self, query: dict[str, list[str]]) -> None:
            if not config.is_configured:
                body = _render_result_html(
                    title="OAuth 尚未配置完成",
                    message="服务端缺少 GitHub OAuth 凭据，请先完成服务器配置。",
                    is_error=True,
                )
                self._send_html(HTTPStatus.SERVICE_UNAVAILABLE, body, clear_cookie=True)
                return

            cookie_header = self.headers.get("Cookie", "")
            jar = SimpleCookie()
            try:
                jar.load(cookie_header)
            except Exception:
                jar = SimpleCookie()
            morsel = jar.get(STATE_COOKIE_NAME)
            cookie_payload = (
                config.verify_state_cookie(morsel.value) if morsel else None
            )

            query_state = (query.get("state") or [""])[0]
            if (
                cookie_payload is None
                or not query_state
                or not hmac.compare_digest(str(cookie_payload.get("state", "")), query_state)
            ):
                body = _render_result_html(
                    title="登录校验失败",
                    message="授权状态（state）无效或已过期，请返回 ExMind 重新点击登录。",
                    is_error=True,
                )
                self._send_html(HTTPStatus.BAD_REQUEST, body, clear_cookie=True)
                return

            if str(cookie_payload.get("mode", "web")) == "native":
                self._handle_native_callback(query, cookie_payload)
                return

            if str(cookie_payload.get("mode", "web")) == "admin":
                self._handle_admin_callback(query)
                return

            target_origin = config.resolve_allowed_origin(str(cookie_payload.get("origin", "")))
            if target_origin is None:
                body = _render_result_html(
                    title="来源域名无效",
                    message="回调目标域名不在白名单内，已拒绝回传。",
                    is_error=True,
                )
                self._send_html(HTTPStatus.FORBIDDEN, body, clear_cookie=True)
                return

            nonce = str(cookie_payload.get("nonce", ""))
            gh_error = (query.get("error") or [""])[0]
            if gh_error:
                desc = (query.get("error_description") or [gh_error])[0]
                body = _render_result_html(
                    title="已取消或授权失败",
                    message=desc,
                    is_error=True,
                    post_payload={
                        "type": "exmind_github_oauth",
                        "ok": False,
                        "nonce": nonce,
                        "error": desc,
                    },
                    target_origin=target_origin,
                )
                self._send_html(HTTPStatus.OK, body, clear_cookie=True)
                return

            code = (query.get("code") or [""])[0].strip()
            if not code:
                msg = "GitHub 未返回授权码（code），请重新发起登录。"
                body = _render_result_html(
                    title="缺少授权码",
                    message=msg,
                    is_error=True,
                    post_payload={
                        "type": "exmind_github_oauth",
                        "ok": False,
                        "nonce": nonce,
                        "error": msg,
                    },
                    target_origin=target_origin,
                )
                self._send_html(HTTPStatus.BAD_REQUEST, body, clear_cookie=True)
                return

            try:
                token_data = exchanger(
                    config.client_id,
                    config.client_secret,
                    code,
                    config.callback_url,
                )
            except (HTTPError, URLError, TimeoutError, ValueError) as exc:
                msg = f"向 GitHub 换取令牌失败：{type(exc).__name__}"
                body = _render_result_html(
                    title="令牌交换失败",
                    message=msg,
                    is_error=True,
                    post_payload={
                        "type": "exmind_github_oauth",
                        "ok": False,
                        "nonce": nonce,
                        "error": msg,
                    },
                    target_origin=target_origin,
                )
                self._send_html(HTTPStatus.BAD_GATEWAY, body, clear_cookie=True)
                return

            access_token = str(token_data.get("access_token", "")).strip()
            if not access_token:
                err_desc = str(
                    token_data.get("error_description")
                    or token_data.get("error")
                    or "GitHub 未返回 access_token，请检查 OAuth App 配置。"
                )
                body = _render_result_html(
                    title="登录失败",
                    message=err_desc,
                    is_error=True,
                    post_payload={
                        "type": "exmind_github_oauth",
                        "ok": False,
                        "nonce": nonce,
                        "error": err_desc,
                    },
                    target_origin=target_origin,
                )
                self._send_html(HTTPStatus.BAD_REQUEST, body, clear_cookie=True)
                return

            body = _render_result_html(
                title="GitHub 登录成功",
                message="正在把授权交回 ExMind，此窗口将自动关闭…",
                is_error=False,
                post_payload={
                    "type": "exmind_github_oauth",
                    "ok": True,
                    "nonce": nonce,
                    "accessToken": access_token,
                },
                target_origin=target_origin,
            )
            self._send_html(HTTPStatus.OK, body, clear_cookie=True)

        def _handle_native_callback(
            self,
            query: dict[str, list[str]],
            cookie_payload: dict[str, Any],
        ) -> None:
            session_id = str(cookie_payload.get("sessionId", "")).strip()
            platform = str(cookie_payload.get("platform", "android")).strip().lower()
            use_app_scheme = platform in ("android", "ios")

            def _app_redirect(ok_flag: bool) -> str | None:
                if not use_app_scheme or not session_id:
                    return None
                return (
                    "exmind://auth/github/callback?"
                    + urlencode({"session": session_id, "ok": "1" if ok_flag else "0"})
                )

            gh_error = (query.get("error") or [""])[0]
            if gh_error:
                desc = (query.get("error_description") or [gh_error])[0]
                native_sessions.complete_session(session_id, error=desc)
                body = _render_native_result_html(
                    title="已取消或授权失败",
                    message=desc,
                    is_error=True,
                    app_redirect_url=_app_redirect(False),
                )
                self._send_html(HTTPStatus.OK, body, clear_cookie=True)
                return

            code = (query.get("code") or [""])[0].strip()
            if not code:
                msg = "GitHub 未返回授权码（code），请返回 ExMind 重新发起登录。"
                native_sessions.complete_session(session_id, error=msg)
                body = _render_native_result_html(
                    title="缺少授权码",
                    message=msg,
                    is_error=True,
                    app_redirect_url=_app_redirect(False),
                )
                self._send_html(HTTPStatus.BAD_REQUEST, body, clear_cookie=True)
                return

            try:
                token_data = exchanger(
                    config.client_id,
                    config.client_secret,
                    code,
                    config.callback_url,
                )
            except (HTTPError, URLError, TimeoutError, ValueError) as exc:
                msg = f"向 GitHub 换取令牌失败：{type(exc).__name__}"
                native_sessions.complete_session(session_id, error=msg)
                body = _render_native_result_html(
                    title="令牌交换失败",
                    message=msg,
                    is_error=True,
                    app_redirect_url=_app_redirect(False),
                )
                self._send_html(HTTPStatus.BAD_GATEWAY, body, clear_cookie=True)
                return

            access_token = str(token_data.get("access_token", "")).strip()
            if not access_token:
                err_desc = str(
                    token_data.get("error_description")
                    or token_data.get("error")
                    or "GitHub 未返回 access_token，请检查 OAuth App 配置。"
                )
                native_sessions.complete_session(session_id, error=err_desc)
                body = _render_native_result_html(
                    title="登录失败",
                    message=err_desc,
                    is_error=True,
                    app_redirect_url=_app_redirect(False),
                )
                self._send_html(HTTPStatus.BAD_REQUEST, body, clear_cookie=True)
                return

            saved = native_sessions.complete_session(
                session_id, access_token=access_token
            )
            if not saved:
                body = _render_native_result_html(
                    title="登录会话已过期",
                    message="授权耗时过长，登录会话已失效，请返回 ExMind 重新点击登录。",
                    is_error=True,
                    app_redirect_url=_app_redirect(False),
                )
                self._send_html(HTTPStatus.GONE, body, clear_cookie=True)
                return

            body = _render_native_result_html(
                title="GitHub 登录成功",
                message="授权已完成，正在带你返回 ExMind 并自动配置私有云端库…",
                is_error=False,
                app_redirect_url=_app_redirect(True),
            )
            self._send_html(HTTPStatus.OK, body, clear_cookie=True)

    return ExMindOAuthHandler


def create_server(
    config: OAuthConfig,
    *,
    exchanger: TokenExchanger = default_exchange_code,
    share_store: ShareStore | None = None,
    share_file_store: ShareFileStore | None = None,
    native_store: NativeOAuthSessionStore | None = None,
    release_fetcher: ReleaseFetcher | None = None,
    release_cache: ReleaseCacheStore | None = None,
    verify_failure_tracker: _VerifyFailureTracker | None = None,
    telemetry_store: TelemetryStore | None = None,
    github_user_fetcher: GithubUserFetcher = default_fetch_github_user,
    admin_failure_tracker: _VerifyFailureTracker | None = None,
) -> ThreadingHTTPServer:
    handler_cls = build_handler_class(
        config,
        exchanger=exchanger,
        share_store=share_store,
        share_file_store=share_file_store,
        native_store=native_store,
        release_fetcher=release_fetcher,
        release_cache=release_cache,
        verify_failure_tracker=verify_failure_tracker,
        telemetry_store=telemetry_store,
        github_user_fetcher=github_user_fetcher,
        admin_failure_tracker=admin_failure_tracker,
    )
    return ThreadingHTTPServer((config.bind_host, config.port), handler_cls)


def main() -> None:
    config = OAuthConfig.from_env()
    telemetry = TelemetryStore(config.telemetry_db_path)
    server = create_server(config, telemetry_store=telemetry)
    status = "configured" if config.is_configured else "awaiting_credentials"
    sys.stderr.write(
        f"[exmind-oauth] listening on http://{config.bind_host}:{config.port} ({status})\n"
    )
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
        telemetry.close()


if __name__ == "__main__":
    main()
