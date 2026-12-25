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
from urllib.parse import parse_qs, unquote, urlencode, urlparse
from urllib.request import Request, urlopen

GITHUB_AUTHORIZE_URL = "https://github.com/login/oauth/authorize"
GITHUB_TOKEN_URL = "https://github.com/login/oauth/access_token"
STATE_COOKIE_NAME = "exmind_oauth_state"
STATE_TTL_SECONDS = 600
NONCE_PATTERN = re.compile(r"^[A-Za-z0-9_-]{8,128}$")
SHARE_ID_PATTERN = re.compile(r"^[A-Za-z0-9_-]{6,32}$")
SHARE_PRUNE_INTERVAL_SECONDS = 60.0

TokenExchanger = Callable[[str, str, str, str], dict[str, Any]]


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
        share_default_ttl_hours: int = 72,
        share_max_ttl_hours: int = 168,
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
        self.share_default_ttl_hours = max(1, int(share_default_ttl_hours))
        self.share_max_ttl_hours = max(
            self.share_default_ttl_hours, int(share_max_ttl_hours)
        )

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
            share_default_ttl_hours=int(os.environ.get("SHARE_DEFAULT_TTL_HOURS", "72")),
            share_max_ttl_hours=int(os.environ.get("SHARE_MAX_TTL_HOURS", "168")),
        )


def _format_utc_iso(epoch: float) -> str:
    return (
        datetime.fromtimestamp(epoch, tz=timezone.utc)
        .replace(microsecond=0)
        .isoformat()
        .replace("+00:00", "Z")
    )


class ShareStore:
    """Thread-safe filesystem store for temporary shared mind-map snapshots."""

    def __init__(
        self,
        store_dir: str,
        *,
        default_ttl_hours: int = 72,
        max_ttl_hours: int = 168,
    ) -> None:
        self._configured_dir = store_dir
        self._active_dir: str | None = None
        self.default_ttl_hours = max(1, int(default_ttl_hours))
        self.max_ttl_hours = max(self.default_ttl_hours, int(max_ttl_hours))
        self._lock = threading.Lock()
        self._last_prune_at = 0.0

    def _ensure_dir_locked(self) -> str:
        if self._active_dir is not None:
            os.makedirs(self._active_dir, exist_ok=True)
            return self._active_dir
        try:
            os.makedirs(self._configured_dir, exist_ok=True)
            self._active_dir = os.path.abspath(self._configured_dir)
        except OSError:
            fallback = os.path.abspath(
                os.path.join(tempfile.gettempdir(), "exmind-shares")
            )
            os.makedirs(fallback, exist_ok=True)
            self._active_dir = fallback
        return self._active_dir

    def _existing_dir_locked(self) -> str | None:
        if self._active_dir is not None:
            return self._active_dir if os.path.isdir(self._active_dir) else None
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

    def _prune_expired_locked(self, directory: str, now: float) -> None:
        if now - self._last_prune_at < SHARE_PRUNE_INTERVAL_SECONDS:
            return
        self._last_prune_at = now
        try:
            with os.scandir(directory) as entries:
                for entry in entries:
                    if not entry.is_file() or not entry.name.endswith(".json"):
                        continue
                    stem = entry.name[:-5]
                    if not SHARE_ID_PATTERN.match(stem):
                        continue
                    try:
                        with open(entry.path, "r", encoding="utf-8") as fh:
                            data = json.load(fh)
                        exp = data.get("expiresAtEpoch") if isinstance(data, dict) else None
                        if isinstance(exp, (int, float)) and now > exp:
                            os.unlink(entry.path)
                    except (OSError, ValueError):
                        continue
        except OSError:
            return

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
        project_bytes = len(
            json.dumps(project, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
        )

        with self._lock:
            target_dir = self._ensure_dir_locked()
            self._prune_expired_locked(target_dir, now)
            share_id = ""
            dest_path = ""
            for _ in range(8):
                candidate_id = secrets.token_urlsafe(9)
                candidate_path = self._path_for_id(target_dir, candidate_id)
                if candidate_path and not os.path.exists(candidate_path):
                    share_id = candidate_id
                    dest_path = candidate_path
                    break
            if not share_id or not dest_path:
                raise OSError("Failed to allocate unique share ID")

            record = {
                "shareId": share_id,
                "title": title,
                "createdAt": created_at,
                "expiresAt": expires_at,
                "expiresAtEpoch": expires_epoch,
                "deleteTokenHash": delete_token_hash,
                "project": project,
            }
            payload_bytes = json.dumps(
                record, ensure_ascii=False, separators=(",", ":")
            ).encode("utf-8")
            fd, tmp_path = tempfile.mkstemp(
                prefix=".tmp_share_", suffix=".json", dir=target_dir
            )
            try:
                with os.fdopen(fd, "wb") as fh:
                    fh.write(payload_bytes)
                    fh.flush()
                os.replace(tmp_path, dest_path)
            except Exception:
                try:
                    os.unlink(tmp_path)
                except OSError:
                    pass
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
        with self._lock:
            target_dir = self._existing_dir_locked()
            if not target_dir:
                return (
                    HTTPStatus.NOT_FOUND,
                    {"ok": False, "error": "not_found", "message": "分享链接不存在或已被撤销"},
                )
            path = self._path_for_id(target_dir, share_id)
            if not path or not os.path.isfile(path):
                return (
                    HTTPStatus.NOT_FOUND,
                    {"ok": False, "error": "not_found", "message": "分享链接不存在或已被撤销"},
                )
            try:
                with open(path, "r", encoding="utf-8") as fh:
                    record = json.load(fh)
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

    def delete_share(self, share_id: str, delete_token: str) -> tuple[int, dict[str, Any]]:
        if not SHARE_ID_PATTERN.match(share_id):
            return (
                HTTPStatus.BAD_REQUEST,
                {"ok": False, "error": "invalid_id", "message": "分享链接 ID 格式不正确"},
            )
        with self._lock:
            target_dir = self._existing_dir_locked()
            if not target_dir:
                return (
                    HTTPStatus.NOT_FOUND,
                    {"ok": False, "error": "not_found", "message": "分享链接不存在或已被撤销"},
                )
            path = self._path_for_id(target_dir, share_id)
            if not path or not os.path.isfile(path):
                return (
                    HTTPStatus.NOT_FOUND,
                    {"ok": False, "error": "not_found", "message": "分享链接不存在或已被撤销"},
                )
            try:
                with open(path, "r", encoding="utf-8") as fh:
                    record = json.load(fh)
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
                return (
                    HTTPStatus.NOT_FOUND,
                    {"ok": False, "error": "not_found", "message": "分享链接不存在或已被撤销"},
                )
            return (
                HTTPStatus.OK,
                {"ok": True, "shareId": share_id, "deleted": True},
            )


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
  var delivered = false;
  try {{
    if (typeof BroadcastChannel !== 'undefined') {{
      var ch = new BroadcastChannel('exmind_github_oauth');
      ch.postMessage(payload);
      setTimeout(function() {{ try {{ ch.close(); }} catch (_) {{}} }}, 300);
      delivered = true;
    }}
  }} catch (_) {{}}
  try {{
    var nonceKey = 'exmind_github_oauth_result_' + (payload.nonce || 'latest');
    window.localStorage.setItem(nonceKey, JSON.stringify(payload));
    setTimeout(function() {{
      try {{ window.localStorage.removeItem(nonceKey); }} catch (_) {{}}
    }}, 15000);
    delivered = true;
  }} catch (_) {{}}
  try {{
    if (window.opener && !window.opener.closed) {{
      window.opener.postMessage(payload, targetOrigin);
      delivered = true;
    }}
  }} catch (_) {{}}
  if (payload.ok && delivered) {{
    setTimeout(function() {{
      try {{ window.close(); }} catch (_) {{}}
    }}, 250);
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


def build_handler_class(
    config: OAuthConfig,
    exchanger: TokenExchanger = default_exchange_code,
    share_store: ShareStore | None = None,
) -> type[BaseHTTPRequestHandler]:
    store = share_store or ShareStore(
        config.share_store_dir,
        default_ttl_hours=config.share_default_ttl_hours,
        max_ttl_hours=config.share_max_ttl_hours,
    )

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

        def _send_share_cors_headers(self) -> None:
            self.send_header("Access-Control-Allow-Origin", "*")
            self.send_header("Access-Control-Allow-Methods", "GET, POST, DELETE, OPTIONS")
            self.send_header("Access-Control-Allow-Headers", "Content-Type, X-Share-Delete-Token")

        @staticmethod
        def _is_share_path(path: str) -> bool:
            return path == "/api/share" or path.startswith("/api/share/")

        def _send_json(
            self,
            status: int,
            payload: dict[str, Any],
            cors_origin: str | None = None,
            *,
            allow_share_cors: bool = False,
        ) -> None:
            body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
            self.send_response(status)
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self._send_common_security_headers()
            if allow_share_cors:
                self._send_share_cors_headers()
            elif cors_origin:
                self.send_header("Access-Control-Allow-Origin", cors_origin)
                self.send_header("Vary", "Origin")
            self.end_headers()
            self.wfile.write(body)

        def _send_html(
            self,
            status: int,
            body: bytes,
            *,
            clear_cookie: bool = False,
            set_cookie: str | None = None,
        ) -> None:
            self.send_response(status)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.send_header(
                "Content-Security-Policy",
                "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'",
            )
            self._send_common_security_headers()
            if set_cookie:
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
            if parsed.path != "/api/share":
                self._send_json(HTTPStatus.NOT_FOUND, {"ok": False, "error": "not_found"})
                return
            self._handle_share_create()

        def do_DELETE(self) -> None:
            parsed = urlparse(self.path)
            if not parsed.path.startswith("/api/share/"):
                self._send_json(HTTPStatus.NOT_FOUND, {"ok": False, "error": "not_found"})
                return
            query = parse_qs(parsed.query, keep_blank_values=False)
            share_id = unquote(parsed.path[len("/api/share/"):])
            delete_token = (
                self.headers.get("X-Share-Delete-Token", "").strip()
                or (query.get("deleteToken") or [""])[0].strip()
            )
            status, payload = store.delete_share(share_id, delete_token)
            self._send_json(status, payload, allow_share_cors=True)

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
                        "loginUrl": f"{config.public_base_url}/auth/github/login",
                        "callbackUrl": config.callback_url,
                        "scope": config.scope,
                    },
                    cors_origin=self._cors_origin_for_request(),
                )
                return

            if path == "/auth/github/login":
                self._handle_login(query)
                return

            if path == "/auth/github/callback":
                self._handle_callback(query)
                return

            if path.startswith("/api/share/"):
                share_id = unquote(path[len("/api/share/"):])
                status, payload = store.get_share(share_id)
                self._send_json(status, payload, allow_share_cors=True)
                return

            self._send_json(HTTPStatus.NOT_FOUND, {"ok": False, "error": "not_found"})

        def _handle_share_create(self) -> None:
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

            raw_body = self.rfile.read(min(content_length, config.share_max_bytes + 1))
            if len(raw_body) > config.share_max_bytes:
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
            except OSError:
                self._send_json(
                    HTTPStatus.INTERNAL_SERVER_ERROR,
                    {"ok": False, "error": "storage_error", "message": "服务器保存分享快照失败"},
                    allow_share_cors=True,
                )
                return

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
            location = f"{GITHUB_AUTHORIZE_URL}?{authorize_params}"
            self.send_response(HTTPStatus.FOUND)
            self.send_header("Location", location)
            self.send_header(
                "Set-Cookie",
                self._format_state_cookie(cookie_token, max_age=STATE_TTL_SECONDS),
            )
            self._send_common_security_headers()
            self.end_headers()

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

    return ExMindOAuthHandler


def main() -> None:
    config = OAuthConfig.from_env()
    handler_cls = build_handler_class(config)
    server = ThreadingHTTPServer((config.bind_host, config.port), handler_cls)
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


if __name__ == "__main__":
    main()
