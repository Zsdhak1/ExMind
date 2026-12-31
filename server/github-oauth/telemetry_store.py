#!/usr/bin/env python3
"""Thread-safe, zero-dependency SQLite telemetry & error aggregation store for ExMind.

Stores anonymized device activity (random install_id only, no PII/tokens),
sanitized error reports with deterministic fingerprinting, and lightweight
daily server metric counters. Designed to run comfortably inside MemoryMax=128M.
"""

from __future__ import annotations

from collections.abc import Iterator
import contextlib
from datetime import datetime, timedelta, timezone
import hashlib
import json
import os
from pathlib import Path
import re
import sqlite3
import threading
import time
from typing import Any
import weakref

INSTALL_ID_PATTERN = re.compile(r"^[A-Za-z0-9_-]{8,64}$")
FINGERPRINT_PATTERN = re.compile(r"^[0-9a-f]{16}$")
VERSION_PREFIX_PATTERN = re.compile(r"^[vV](?=\d)")
SEMVER_PATTERN = re.compile(
    r"^(\d+)\.(\d+)\.(\d+)(?:-([0-9A-Za-z.-]+))?(?:\+[0-9A-Za-z.-]+)?$"
)
METRIC_PATTERN = re.compile(r"^[a-z0-9_]{1,48}$")

ALLOWED_PLATFORMS = frozenset(
    {"windows", "android", "web", "macos", "linux", "ios", "unknown"}
)
ALLOWED_CHANNELS = frozenset({"stable", "beta", "unknown"})
ALLOWED_STATUSES = frozenset({"open", "resolved", "ignored"})

MAX_BUILD_ID_LEN = 64
MAX_OS_VERSION_LEN = 64
MAX_LOCALE_LEN = 24
MAX_SOURCE_LEN = 48
MAX_ERROR_TYPE_LEN = 120
MAX_MESSAGE_LEN = 512
MAX_STACK_LEN = 6000
MAX_CONTEXT_JSON_LEN = 1500
MAX_VERSION_LEN = 48
MAX_AGG_MAP_KEYS = 50

ERROR_EVENTS_MAX_AGE_SECONDS = 30 * 86400.0
ERROR_EVENTS_MAX_ROWS = 10000
DAILY_ACTIVE_MAX_AGE_DAYS = 90
SERVER_METRICS_MAX_AGE_DAYS = 180
DEVICES_MAX_AGE_SECONDS = 180 * 86400.0  # >= DAILY_ACTIVE_MAX_AGE_DAYS (90d)
DEVICES_MAX_ROWS = 50000
ERROR_GROUPS_MAX_AGE_SECONDS = 90 * 86400.0
ERROR_GROUPS_MAX_ROWS = 2000
ERROR_GROUP_DEVICES_MAX_PER_GROUP = 1000
PRUNE_INTERVAL_SECONDS = 3600.0
METRICS_FLUSH_INTERVAL_SECONDS = 2.0

# Defense-in-depth scrubbers (order matters: specific tokens/headers before URLs).
_RE_BEARER = re.compile(r"(?i)\bbearer\s+[A-Za-z0-9._\-~+/]+=*")
_RE_GH_TOKEN = re.compile(r"\b(?:ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{8,}\b")
_RE_GH_PAT = re.compile(r"\bgithub_pat_[A-Za-z0-9_]{12,}\b")
_RE_SK_TOKEN = re.compile(r"\bsk-[A-Za-z0-9_-]{12,}\b")
_RE_WIN_USER_PATH = re.compile(r"(?i)([A-Za-z]:[\\/]+Users[\\/]+)([^\\/:*?\"<>|\s\r\n]+)")
_RE_MAC_USER_PATH = re.compile(r"(/Users/)([^/\s:;,)'\"<>]+)")
_RE_LINUX_USER_PATH = re.compile(r"(/home/)([^/\s:;,)'\"<>]+)")
_RE_EMAIL = re.compile(r"\b[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}\b")
_RE_URL_QUERY = re.compile(r"\?[A-Za-z0-9_.\-%]+=[^#\s\"'<>)]*")
_RE_CONTROL_CHARS = re.compile(r"[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]")

_RE_UUID = re.compile(
    r"\b[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\b",
    re.IGNORECASE,
)
_RE_HEX_ADDR = re.compile(r"\b0x[0-9a-f]+\b", re.IGNORECASE)
_RE_NUMBER = re.compile(r"\b\d+\b")
_RE_STACK_FRAME_HINT = re.compile(r"(?:^#\d+\b|^\s*at\s+|\.dart\b|package:|File\s+\")")


def sanitize_text(value: Any, max_len: int) -> str:
    """Scrub secrets, user paths, emails, and URL query strings, then cap length."""
    if value is None:
        return ""
    raw = value if isinstance(value, str) else str(value)
    if max_len <= 0:
        return ""
    # Bound input before running regexes to keep CPU predictable.
    capped = raw[: max(max_len * 4, 8192)]
    text = capped.replace("\r\n", "\n").replace("\r", "\n")
    text = _RE_CONTROL_CHARS.sub("", text)
    text = _RE_BEARER.sub("Bearer [REDACTED]", text)
    text = _RE_GH_TOKEN.sub("[REDACTED_TOKEN]", text)
    text = _RE_GH_PAT.sub("[REDACTED_TOKEN]", text)
    text = _RE_SK_TOKEN.sub("[REDACTED_TOKEN]", text)
    text = _RE_WIN_USER_PATH.sub(r"\1<USER>", text)
    text = _RE_MAC_USER_PATH.sub(r"\1<USER>", text)
    text = _RE_LINUX_USER_PATH.sub(r"\1<USER>", text)
    text = _RE_EMAIL.sub("[REDACTED_EMAIL]", text)
    text = _RE_URL_QUERY.sub("", text)
    return text[:max_len]


def _sanitize_context_value(value: Any, depth: int = 0) -> Any:
    if depth >= 4:
        return "[DEPTH_LIMIT]"
    if value is None or isinstance(value, (bool, int, float)):
        return value
    if isinstance(value, str):
        return sanitize_text(value, 256)
    if isinstance(value, list):
        return [_sanitize_context_value(item, depth + 1) for item in value[:20]]
    if isinstance(value, dict):
        cleaned: dict[str, Any] = {}
        for idx, (k, v) in enumerate(value.items()):
            if idx >= 30:
                break
            key = sanitize_text(k, 64)
            if not key:
                continue
            cleaned[key] = _sanitize_context_value(v, depth + 1)
        return cleaned
    return sanitize_text(value, 128)


def _serialize_context(raw_context: Any) -> str:
    if raw_context is None or raw_context == "" or raw_context == {}:
        return "{}"
    if isinstance(raw_context, str):
        try:
            decoded = json.loads(raw_context)
            cleaned = _sanitize_context_value(decoded)
        except (ValueError, TypeError):
            cleaned = {"raw": sanitize_text(raw_context, MAX_CONTEXT_JSON_LEN)}
    else:
        cleaned = _sanitize_context_value(raw_context)
    serialized = json.dumps(cleaned, ensure_ascii=False, separators=(",", ":"))
    if len(serialized) <= MAX_CONTEXT_JSON_LEN:
        return serialized
    preview_budget = MAX_CONTEXT_JSON_LEN - 40
    return json.dumps(
        {"truncated": True, "preview": serialized[:preview_budget]},
        ensure_ascii=False,
        separators=(",", ":"),
    )[:MAX_CONTEXT_JSON_LEN]


def _pick(payload: dict[str, Any], *keys: str, default: Any = None) -> Any:
    for key in keys:
        if key in payload and payload[key] is not None:
            return payload[key]
    return default


def _normalize_install_id(raw: Any) -> str:
    if not isinstance(raw, str):
        raise ValueError("installId must be a string")
    value = raw.strip()
    if not INSTALL_ID_PATTERN.match(value):
        raise ValueError("installId must be 8-64 chars matching [A-Za-z0-9_-]")
    return value


def _normalize_version(raw: Any) -> str:
    if not isinstance(raw, str):
        raise ValueError("version must be a non-empty string")
    value = _RE_CONTROL_CHARS.sub("", raw).strip()
    value = VERSION_PREFIX_PATTERN.sub("", value)
    if not value or len(value) > MAX_VERSION_LEN:
        raise ValueError("version must be 1-48 chars")
    return value


def _normalize_platform(raw: Any) -> str:
    if not isinstance(raw, str):
        return "unknown"
    value = raw.strip().lower()
    return value if value in ALLOWED_PLATFORMS else "unknown"


def _normalize_channel(raw: Any) -> str:
    if not isinstance(raw, str):
        return "unknown"
    value = raw.strip().lower()
    return value if value in ALLOWED_CHANNELS else "unknown"


def _utc_day(epoch: float) -> str:
    return datetime.fromtimestamp(epoch, tz=timezone.utc).strftime("%Y-%m-%d")


def _utc_day_start(epoch: float) -> float:
    dt = datetime.fromtimestamp(epoch, tz=timezone.utc)
    return datetime(dt.year, dt.month, dt.day, tzinfo=timezone.utc).timestamp()


def _day_offset(epoch: float, delta_days: int) -> str:
    dt = datetime.fromtimestamp(epoch, tz=timezone.utc) + timedelta(days=delta_days)
    return dt.strftime("%Y-%m-%d")


def _semver_sort_key(version: str) -> tuple[int, int, int, int, tuple[tuple[int, int | str], ...], str]:
    match = SEMVER_PATTERN.match(version)
    if not match:
        return (-1, -1, -1, 0, (), version.lower())
    major, minor, patch = int(match.group(1)), int(match.group(2)), int(match.group(3))
    prerelease = match.group(4)
    if prerelease is None:
        return (major, minor, patch, 1, (), version)
    parts: list[tuple[int, int | str]] = []
    for token in prerelease.split("."):
        if token.isdigit():
            parts.append((0, int(token)))
        else:
            parts.append((1, token.lower()))
    return (major, minor, patch, 0, tuple(parts), version)


def _normalize_fingerprint_part(text: str) -> str:
    lowered = text.strip().lower()
    lowered = _RE_UUID.sub("<uuid>", lowered)
    lowered = _RE_HEX_ADDR.sub("<addr>", lowered)
    lowered = _RE_NUMBER.sub("<n>", lowered)
    lowered = re.sub(r"\s+", " ", lowered)
    return lowered[:160]


def _extract_top_stack_frame(stack: str) -> str:
    if not stack:
        return ""
    lines = [line.strip() for line in stack.split("\n") if line.strip()]
    if not lines:
        return ""
    chosen = lines[0]
    for line in lines:
        if _RE_STACK_FRAME_HINT.search(line):
            chosen = line
            break
    normalized = chosen.lower()
    normalized = _RE_UUID.sub("<uuid>", normalized)
    normalized = _RE_HEX_ADDR.sub("<addr>", normalized)
    normalized = re.sub(r"\s+", " ", normalized)
    return normalized[:160]


def compute_error_fingerprint(
    source: str,
    error_type: str,
    message: str,
    stack: str,
) -> str:
    """Compute a stable 16-hex-char fingerprint for error aggregation."""
    first_msg_line = message.split("\n", 1)[0] if message else ""
    msg_head = _normalize_fingerprint_part(first_msg_line)
    top_frame = _extract_top_stack_frame(stack)
    raw = f"{source.lower()}|{error_type.lower()}|{msg_head}|{top_frame}"
    return hashlib.sha256(raw.encode("utf-8")).hexdigest()[:16]


def _escape_like(value: str) -> str:
    return value.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")


def _bump_count_map(raw_json: str | None, key: str) -> str:
    try:
        mapping = json.loads(raw_json) if raw_json else {}
    except (ValueError, TypeError):
        mapping = {}
    if not isinstance(mapping, dict):
        mapping = {}
    if key in mapping:
        mapping[key] = int(mapping[key] or 0) + 1
    elif len(mapping) < MAX_AGG_MAP_KEYS:
        mapping[key] = 1
    else:
        mapping["other"] = int(mapping.get("other", 0)) + 1
    return json.dumps(mapping, ensure_ascii=False, separators=(",", ":"))


def _parse_count_map(raw_json: str | None) -> dict[str, int]:
    try:
        data = json.loads(raw_json) if raw_json else {}
    except (ValueError, TypeError):
        return {}
    if not isinstance(data, dict):
        return {}
    out: dict[str, int] = {}
    for k, v in data.items():
        try:
            out[str(k)] = int(v)
        except (ValueError, TypeError):
            continue
    return out


def _share_pct(count: int, total: int) -> float:
    if total <= 0:
        return 0.0
    return round(count * 100.0 / total, 1)


class TelemetryStore:
    """Thread-safe SQLite store for heartbeats, error groups, and server metrics."""

    def __init__(
        self,
        db_path: str,
        *,
        flush_interval_seconds: float = METRICS_FLUSH_INTERVAL_SECONDS,
    ) -> None:
        self._db_path = db_path
        self._is_memory = db_path == ":memory:"
        self._read_uri = (
            ""
            if self._is_memory
            else f"{Path(os.path.abspath(db_path)).as_uri()}?mode=ro"
        )
        self._lock = threading.Lock()
        self._metrics_lock = threading.Lock()
        self._pending_metrics: dict[tuple[str, str], int] = {}
        self._flushing_metrics: dict[tuple[str, str], int] = {}
        self._last_prune_at = 0.0
        self._closed = False
        self._flush_interval_seconds = max(0.01, float(flush_interval_seconds))
        self._stop_event = threading.Event()
        if not self._is_memory:
            parent = os.path.dirname(db_path)
            if parent:
                os.makedirs(parent, exist_ok=True)
        self._conn = sqlite3.connect(
            db_path,
            check_same_thread=False,
            isolation_level=None,
        )
        self._conn.row_factory = sqlite3.Row
        self._init_schema()
        self._maintenance_thread = threading.Thread(
            target=self._maintenance_loop,
            args=(weakref.ref(self), self._stop_event, self._flush_interval_seconds),
            name="telemetry-maintenance",
            daemon=True,
        )
        self._maintenance_thread.start()

    def _open_read_conn(self) -> sqlite3.Connection:
        conn = sqlite3.connect(
            self._read_uri,
            uri=True,
            check_same_thread=False,
            isolation_level=None,
        )
        try:
            conn.row_factory = sqlite3.Row
            conn.execute("PRAGMA query_only=ON")
            conn.execute("PRAGMA cache_size=-2000")
            conn.execute("PRAGMA busy_timeout=5000")
        except Exception:
            conn.close()
            raise
        return conn

    @contextlib.contextmanager
    def _read_connection(self) -> Iterator[sqlite3.Connection]:
        if self._is_memory:
            with self._lock:
                yield self._conn
            return
        conn = self._open_read_conn()
        try:
            yield conn
        finally:
            conn.close()

    @staticmethod
    def _maintenance_loop(
        store_ref: weakref.ref[TelemetryStore],
        stop_event: threading.Event,
        interval_seconds: float,
    ) -> None:
        while not stop_event.wait(interval_seconds):
            store = store_ref()
            if store is None:
                return
            try:
                store._run_maintenance_tick()
            except Exception:
                pass
            finally:
                del store

    def _run_maintenance_tick(self) -> None:
        self._flush_pending_metrics()
        self._maybe_prune_background()

    def _flush_pending_metrics(self) -> int:
        with self._lock:
            if self._closed:
                return 0
            return self._flush_pending_metrics_locked()

    def _flush_pending_metrics_locked(self) -> int:
        """Flush buffered server metric deltas. Caller must hold self._lock."""
        with self._metrics_lock:
            if not self._pending_metrics:
                return 0
            batch = self._pending_metrics
            self._pending_metrics = {}
            self._flushing_metrics = batch

        items = [
            (day, metric, delta)
            for (day, metric), delta in batch.items()
            if delta != 0
        ]
        if not items:
            with self._metrics_lock:
                self._flushing_metrics = {}
            return 0

        self._conn.execute("BEGIN IMMEDIATE")
        try:
            self._conn.executemany(
                """
                INSERT INTO server_metrics_daily (day, metric, count)
                VALUES (?, ?, ?)
                ON CONFLICT(day, metric) DO UPDATE SET
                    count = count + excluded.count
                """,
                items,
            )
            self._conn.execute("COMMIT")
        except Exception:
            try:
                self._conn.execute("ROLLBACK")
            except sqlite3.Error:
                pass
            with self._metrics_lock:
                for key, delta in batch.items():
                    new_val = self._pending_metrics.get(key, 0) + delta
                    if new_val == 0:
                        self._pending_metrics.pop(key, None)
                    else:
                        self._pending_metrics[key] = new_val
                self._flushing_metrics = {}
            raise

        with self._metrics_lock:
            self._flushing_metrics = {}
        return len(items)

    def _snapshot_pending_metrics(self) -> dict[tuple[str, str], int]:
        with self._metrics_lock:
            if not self._pending_metrics and not self._flushing_metrics:
                return {}
            snapshot = dict(self._flushing_metrics)
            for key, delta in self._pending_metrics.items():
                new_val = snapshot.get(key, 0) + delta
                if new_val == 0:
                    snapshot.pop(key, None)
                else:
                    snapshot[key] = new_val
            return snapshot

    def _init_schema(self) -> None:
        with self._lock:
            cur = self._conn.cursor()
            cur.execute("PRAGMA journal_mode=WAL")
            cur.execute("PRAGMA synchronous=NORMAL")
            cur.execute("PRAGMA cache_size=-2000")
            cur.execute("PRAGMA busy_timeout=5000")
            cur.execute(
                """
                CREATE TABLE IF NOT EXISTS devices (
                    install_id TEXT PRIMARY KEY,
                    version TEXT,
                    build_id TEXT,
                    platform TEXT,
                    os_version TEXT,
                    channel TEXT,
                    locale TEXT,
                    first_seen_at REAL,
                    last_seen_at REAL,
                    heartbeat_count INTEGER
                )
                """
            )
            cur.execute(
                """
                CREATE INDEX IF NOT EXISTS idx_devices_last_seen
                ON devices(last_seen_at DESC)
                """
            )
            cur.execute(
                """
                CREATE TABLE IF NOT EXISTS daily_active (
                    day TEXT,
                    install_id TEXT,
                    version TEXT,
                    platform TEXT,
                    channel TEXT,
                    PRIMARY KEY(day, install_id)
                )
                """
            )
            cur.execute(
                """
                CREATE TABLE IF NOT EXISTS error_groups (
                    fingerprint TEXT PRIMARY KEY,
                    error_type TEXT,
                    message TEXT,
                    source TEXT,
                    sample_stack TEXT,
                    sample_context TEXT,
                    first_seen_at REAL,
                    last_seen_at REAL,
                    occurrence_count INTEGER,
                    affected_devices INTEGER,
                    last_version TEXT,
                    last_platform TEXT,
                    versions_json TEXT,
                    platforms_json TEXT,
                    status TEXT DEFAULT 'open'
                )
                """
            )
            cur.execute(
                """
                CREATE INDEX IF NOT EXISTS idx_error_groups_status_last_seen
                ON error_groups(status, last_seen_at DESC)
                """
            )
            cur.execute(
                """
                CREATE INDEX IF NOT EXISTS idx_error_groups_last_seen
                ON error_groups(last_seen_at DESC)
                """
            )
            cur.execute(
                """
                CREATE TABLE IF NOT EXISTS error_events (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    fingerprint TEXT,
                    install_id TEXT,
                    version TEXT,
                    build_id TEXT,
                    platform TEXT,
                    os_version TEXT,
                    channel TEXT,
                    source TEXT,
                    error_type TEXT,
                    message TEXT,
                    stack TEXT,
                    context_json TEXT,
                    created_at REAL
                )
                """
            )
            cur.execute(
                """
                CREATE INDEX IF NOT EXISTS idx_error_events_fp_created
                ON error_events(fingerprint, created_at DESC)
                """
            )
            cur.execute(
                """
                CREATE INDEX IF NOT EXISTS idx_error_events_created
                ON error_events(created_at DESC)
                """
            )
            cur.execute(
                """
                CREATE TABLE IF NOT EXISTS error_group_devices (
                    fingerprint TEXT,
                    install_id TEXT,
                    PRIMARY KEY(fingerprint, install_id)
                )
                """
            )
            cur.execute(
                """
                CREATE TABLE IF NOT EXISTS server_metrics_daily (
                    day TEXT,
                    metric TEXT,
                    count INTEGER,
                    PRIMARY KEY(day, metric)
                )
                """
            )

    def _maybe_prune_background(self) -> None:
        now = time.time()
        if now - self._last_prune_at < PRUNE_INTERVAL_SECONDS:
            return
        with self._lock:
            if self._closed:
                return
            if now - self._last_prune_at < PRUNE_INTERVAL_SECONDS:
                return
            self._conn.execute("BEGIN IMMEDIATE")
            try:
                self._prune_locked(now)
                self._conn.execute("COMMIT")
            except Exception:
                self._conn.execute("ROLLBACK")
                raise

    def _prune_locked(self, now: float) -> dict[str, int]:
        self._last_prune_at = now
        error_cutoff = now - ERROR_EVENTS_MAX_AGE_SECONDS
        daily_cutoff = _day_offset(now, -DAILY_ACTIVE_MAX_AGE_DAYS)
        metrics_cutoff = _day_offset(now, -SERVER_METRICS_MAX_AGE_DAYS)
        devices_cutoff = now - DEVICES_MAX_AGE_SECONDS
        groups_cutoff = now - ERROR_GROUPS_MAX_AGE_SECONDS

        managed_tx = not self._conn.in_transaction
        if managed_tx:
            self._conn.execute("BEGIN IMMEDIATE")
        try:
            cur = self._conn.cursor()
            cur.execute("DELETE FROM error_events WHERE created_at < ?", (error_cutoff,))
            deleted_old_errors = cur.rowcount if cur.rowcount >= 0 else 0

            cur.execute(
                """
                DELETE FROM error_events
                WHERE id NOT IN (
                    SELECT id FROM error_events
                    ORDER BY created_at DESC, id DESC
                    LIMIT ?
                )
                """,
                (ERROR_EVENTS_MAX_ROWS,),
            )
            deleted_capped_errors = cur.rowcount if cur.rowcount >= 0 else 0

            cur.execute("DELETE FROM daily_active WHERE day < ?", (daily_cutoff,))
            deleted_daily = cur.rowcount if cur.rowcount >= 0 else 0

            cur.execute("DELETE FROM server_metrics_daily WHERE day < ?", (metrics_cutoff,))
            deleted_metrics = cur.rowcount if cur.rowcount >= 0 else 0

            cur.execute("DELETE FROM devices WHERE last_seen_at < ?", (devices_cutoff,))
            deleted_old_devices = cur.rowcount if cur.rowcount >= 0 else 0

            cur.execute(
                """
                DELETE FROM devices
                WHERE install_id NOT IN (
                    SELECT install_id FROM devices
                    ORDER BY last_seen_at DESC, install_id DESC
                    LIMIT ?
                )
                """,
                (DEVICES_MAX_ROWS,),
            )
            deleted_capped_devices = cur.rowcount if cur.rowcount >= 0 else 0

            cur.execute("DELETE FROM error_groups WHERE last_seen_at < ?", (groups_cutoff,))
            deleted_old_error_groups = cur.rowcount if cur.rowcount >= 0 else 0

            cur.execute(
                """
                DELETE FROM error_groups
                WHERE fingerprint NOT IN (
                    SELECT fingerprint FROM error_groups
                    ORDER BY CASE WHEN status = 'open' THEN 0 ELSE 1 END ASC,
                             last_seen_at DESC,
                             fingerprint DESC
                    LIMIT ?
                )
                """,
                (ERROR_GROUPS_MAX_ROWS,),
            )
            deleted_capped_error_groups = cur.rowcount if cur.rowcount >= 0 else 0

            cur.execute(
                """
                DELETE FROM error_group_devices
                WHERE fingerprint NOT IN (
                    SELECT fingerprint FROM error_groups
                )
                """
            )
            deleted_orphaned_group_devices = cur.rowcount if cur.rowcount >= 0 else 0

            deleted_capped_group_devices = 0
            overflow_fps = cur.execute(
                """
                SELECT fingerprint
                FROM error_group_devices
                GROUP BY fingerprint
                HAVING COUNT(*) > ?
                """,
                (ERROR_GROUP_DEVICES_MAX_PER_GROUP,),
            ).fetchall()
            for row in overflow_fps:
                fp = row[0]
                cur.execute(
                    """
                    DELETE FROM error_group_devices
                    WHERE fingerprint = ?
                      AND rowid NOT IN (
                          SELECT rowid FROM error_group_devices
                          WHERE fingerprint = ?
                          ORDER BY rowid DESC
                          LIMIT ?
                      )
                    """,
                    (fp, fp, ERROR_GROUP_DEVICES_MAX_PER_GROUP),
                )
                if cur.rowcount >= 0:
                    deleted_capped_group_devices += cur.rowcount

            if managed_tx:
                self._conn.execute("COMMIT")
        except Exception:
            if managed_tx:
                self._conn.execute("ROLLBACK")
            raise

        return {
            "deletedOldErrors": deleted_old_errors,
            "deletedCappedErrors": deleted_capped_errors,
            "deletedDailyActive": deleted_daily,
            "deletedServerMetrics": deleted_metrics,
            "deletedOldDevices": deleted_old_devices,
            "deletedCappedDevices": deleted_capped_devices,
            "deletedOldErrorGroups": deleted_old_error_groups,
            "deletedCappedErrorGroups": deleted_capped_error_groups,
            "deletedOrphanedErrorGroupDevices": deleted_orphaned_group_devices,
            "deletedCappedErrorGroupDevices": deleted_capped_group_devices,
        }

    def prune(self, *, now: float | None = None) -> dict[str, int]:
        ts = time.time() if now is None else float(now)
        with self._lock:
            self._flush_pending_metrics_locked()
            self._conn.execute("BEGIN IMMEDIATE")
            try:
                result = self._prune_locked(ts)
                self._conn.execute("COMMIT")
                return result
            except Exception:
                self._conn.execute("ROLLBACK")
                raise

    def record_heartbeat(
        self, payload: dict[str, Any], *, now: float | None = None
    ) -> None:
        if not isinstance(payload, dict):
            raise ValueError("payload must be an object")
        install_id = _normalize_install_id(_pick(payload, "installId", "install_id"))
        version = _normalize_version(_pick(payload, "version"))
        build_id = sanitize_text(_pick(payload, "buildId", "build_id", default=""), MAX_BUILD_ID_LEN).strip()
        platform = _normalize_platform(_pick(payload, "platform"))
        os_version = sanitize_text(_pick(payload, "osVersion", "os_version", default=""), MAX_OS_VERSION_LEN).strip()
        channel = _normalize_channel(_pick(payload, "channel"))
        locale = sanitize_text(_pick(payload, "locale", default=""), MAX_LOCALE_LEN).strip()
        ts = time.time() if now is None else float(now)
        day = _utc_day(ts)

        with self._lock:
            self._conn.execute("BEGIN IMMEDIATE")
            try:
                self._conn.execute(
                    """
                    INSERT INTO devices (
                        install_id, version, build_id, platform, os_version,
                        channel, locale, first_seen_at, last_seen_at, heartbeat_count
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 1)
                    ON CONFLICT(install_id) DO UPDATE SET
                        version = CASE WHEN excluded.last_seen_at >= devices.last_seen_at THEN excluded.version ELSE devices.version END,
                        build_id = CASE WHEN excluded.last_seen_at >= devices.last_seen_at THEN excluded.build_id ELSE devices.build_id END,
                        platform = CASE WHEN excluded.last_seen_at >= devices.last_seen_at THEN excluded.platform ELSE devices.platform END,
                        os_version = CASE WHEN excluded.last_seen_at >= devices.last_seen_at THEN excluded.os_version ELSE devices.os_version END,
                        channel = CASE WHEN excluded.last_seen_at >= devices.last_seen_at THEN excluded.channel ELSE devices.channel END,
                        locale = CASE WHEN excluded.last_seen_at >= devices.last_seen_at THEN excluded.locale ELSE devices.locale END,
                        first_seen_at = MIN(devices.first_seen_at, excluded.first_seen_at),
                        last_seen_at = MAX(devices.last_seen_at, excluded.last_seen_at),
                        heartbeat_count = devices.heartbeat_count + 1
                    """,
                    (
                        install_id,
                        version,
                        build_id,
                        platform,
                        os_version,
                        channel,
                        locale,
                        ts,
                        ts,
                    ),
                )
                self._conn.execute(
                    """
                    INSERT INTO daily_active (day, install_id, version, platform, channel)
                    VALUES (?, ?, ?, ?, ?)
                    ON CONFLICT(day, install_id) DO UPDATE SET
                        version = excluded.version,
                        platform = excluded.platform,
                        channel = excluded.channel
                    """,
                    (day, install_id, version, platform, channel),
                )
                self._conn.execute("COMMIT")
            except Exception:
                self._conn.execute("ROLLBACK")
                raise

    def record_error(
        self, payload: dict[str, Any], *, now: float | None = None
    ) -> str:
        if not isinstance(payload, dict):
            raise ValueError("payload must be an object")
        install_id = _normalize_install_id(_pick(payload, "installId", "install_id"))
        version = _normalize_version(_pick(payload, "version"))
        build_id = sanitize_text(_pick(payload, "buildId", "build_id", default=""), MAX_BUILD_ID_LEN).strip()
        platform = _normalize_platform(_pick(payload, "platform"))
        os_version = sanitize_text(_pick(payload, "osVersion", "os_version", default=""), MAX_OS_VERSION_LEN).strip()
        channel = _normalize_channel(_pick(payload, "channel"))
        source = sanitize_text(_pick(payload, "source", default="app"), MAX_SOURCE_LEN).strip() or "app"
        error_type = sanitize_text(_pick(payload, "errorType", "error_type", default="Error"), MAX_ERROR_TYPE_LEN).strip() or "Error"
        message = sanitize_text(_pick(payload, "message", default=""), MAX_MESSAGE_LEN).strip()
        stack = sanitize_text(_pick(payload, "stack", default=""), MAX_STACK_LEN)
        context_json = _serialize_context(
            _pick(payload, "context", "contextJson", "context_json")
        )
        ts = time.time() if now is None else float(now)
        fingerprint = compute_error_fingerprint(source, error_type, message, stack)

        with self._lock:
            self._conn.execute("BEGIN IMMEDIATE")
            try:
                self._conn.execute(
                    """
                    INSERT INTO error_events (
                        fingerprint, install_id, version, build_id, platform,
                        os_version, channel, source, error_type, message,
                        stack, context_json, created_at
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                    (
                        fingerprint,
                        install_id,
                        version,
                        build_id,
                        platform,
                        os_version,
                        channel,
                        source,
                        error_type,
                        message,
                        stack,
                        context_json,
                        ts,
                    ),
                )
                self._conn.execute(
                    """
                    INSERT OR IGNORE INTO error_group_devices (fingerprint, install_id)
                    VALUES (?, ?)
                    """,
                    (fingerprint, install_id),
                )
                affected_row = self._conn.execute(
                    "SELECT COUNT(*) FROM error_group_devices WHERE fingerprint = ?",
                    (fingerprint,),
                ).fetchone()
                affected_devices = int(affected_row[0]) if affected_row else 1

                existing = self._conn.execute(
                    """
                    SELECT sample_stack, sample_context, first_seen_at, last_seen_at,
                           occurrence_count, versions_json, platforms_json
                    FROM error_groups
                    WHERE fingerprint = ?
                    """,
                    (fingerprint,),
                ).fetchone()

                if existing is None:
                    versions_json = _bump_count_map("{}", version)
                    platforms_json = _bump_count_map("{}", platform)
                    self._conn.execute(
                        """
                        INSERT INTO error_groups (
                            fingerprint, error_type, message, source,
                            sample_stack, sample_context, first_seen_at, last_seen_at,
                            occurrence_count, affected_devices, last_version, last_platform,
                            versions_json, platforms_json, status
                        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, 1, ?, ?, ?, ?, ?, 'open')
                        """,
                        (
                            fingerprint,
                            error_type,
                            message,
                            source,
                            stack,
                            context_json,
                            ts,
                            ts,
                            affected_devices,
                            version,
                            platform,
                            versions_json,
                            platforms_json,
                        ),
                    )
                else:
                    versions_json = _bump_count_map(existing["versions_json"], version)
                    platforms_json = _bump_count_map(existing["platforms_json"], platform)
                    sample_stack = existing["sample_stack"] or stack
                    sample_context = (
                        existing["sample_context"]
                        if existing["sample_context"] and existing["sample_context"] != "{}"
                        else context_json
                    )
                    first_seen = min(float(existing["first_seen_at"]), ts)
                    last_seen = max(float(existing["last_seen_at"]), ts)
                    occ_count = int(existing["occurrence_count"]) + 1
                    self._conn.execute(
                        """
                        UPDATE error_groups
                        SET sample_stack = ?,
                            sample_context = ?,
                            first_seen_at = ?,
                            last_seen_at = ?,
                            occurrence_count = ?,
                            affected_devices = ?,
                            last_version = ?,
                            last_platform = ?,
                            versions_json = ?,
                            platforms_json = ?
                        WHERE fingerprint = ?
                        """,
                        (
                            sample_stack,
                            sample_context,
                            first_seen,
                            last_seen,
                            occ_count,
                            affected_devices,
                            version,
                            platform,
                            versions_json,
                            platforms_json,
                            fingerprint,
                        ),
                    )
                self._conn.execute("COMMIT")
            except Exception:
                self._conn.execute("ROLLBACK")
                raise
        return fingerprint

    def record_server_metric(
        self, metric: str, delta: int = 1, *, now: float | None = None
    ) -> None:
        key = (metric or "").strip().lower()
        if not METRIC_PATTERN.match(key):
            raise ValueError("invalid metric name")
        inc = int(delta)
        if inc == 0:
            return
        ts = time.time() if now is None else float(now)
        day = _utc_day(ts)
        pending_key = (day, key)
        with self._metrics_lock:
            new_val = self._pending_metrics.get(pending_key, 0) + inc
            if new_val == 0:
                self._pending_metrics.pop(pending_key, None)
            else:
                self._pending_metrics[pending_key] = new_val

    def get_overview(
        self, days: int = 7, *, now: float | None = None
    ) -> dict[str, Any]:
        ts = time.time() if now is None else float(now)
        today = _utc_day(ts)
        today_start = _utc_day_start(ts)
        day_7_cutoff = _day_offset(ts, -6)
        day_30_cutoff = _day_offset(ts, -29)
        day_14_cutoff = _day_offset(ts, -13)

        safe_days = 0 if days == 0 else max(1, min(365, int(days)))
        range_cutoff = _day_offset(ts, -(safe_days - 1)) if safe_days > 0 else ""

        # 14-day trend oldest -> newest
        trend_days = [_day_offset(ts, offset) for offset in range(-13, 1)]
        trend_map: dict[str, dict[str, Any]] = {
            d: {
                "day": d,
                "activeDevices": 0,
                "errors": 0,
                "oauthV1": 0,
                "oauthV2": 0,
            }
            for d in trend_days
        }
        trend_start_epoch = _utc_day_start(ts - 13 * 86400.0)

        with self._read_connection() as conn:
            for row in conn.execute(
                """
                SELECT day, COUNT(*) AS cnt
                FROM daily_active
                WHERE day >= ? AND day <= ?
                GROUP BY day
                """,
                (day_14_cutoff, today),
            ).fetchall():
                if row["day"] in trend_map:
                    trend_map[row["day"]]["activeDevices"] = int(row["cnt"])
            dau = int(trend_map[today]["activeDevices"])

            if safe_days == 0:
                wm_row = conn.execute(
                    """
                    SELECT
                        COUNT(DISTINCT CASE WHEN day >= ? THEN install_id END) AS wau,
                        COUNT(DISTINCT install_id) AS mau
                    FROM daily_active
                    WHERE day >= ? AND day <= ?
                    """,
                    (day_7_cutoff, day_30_cutoff, today),
                ).fetchone()
                wau = int(wm_row["wau"]) if wm_row else 0
                mau = int(wm_row["mau"]) if wm_row else 0

                breakdown_rows = conn.execute(
                    """
                    SELECT version, platform, channel, COUNT(*) AS cnt
                    FROM devices
                    GROUP BY version, platform, channel
                    """
                ).fetchall()
                total_devices = sum(int(r["cnt"]) for r in breakdown_rows)
                active_in_range = total_devices
            elif safe_days == 30:
                total_devices = int(
                    conn.execute("SELECT COUNT(*) FROM devices").fetchone()[0]
                )
                breakdown_rows = conn.execute(
                    """
                    SELECT
                        da.version,
                        da.platform,
                        da.channel,
                        CASE WHEN latest.max_day >= ? THEN 1 ELSE 0 END AS in_7d,
                        COUNT(*) AS cnt
                    FROM daily_active da
                    INNER JOIN (
                        SELECT install_id, MAX(day) AS max_day
                        FROM daily_active
                        WHERE day >= ? AND day <= ?
                        GROUP BY install_id
                    ) latest
                    ON da.install_id = latest.install_id AND da.day = latest.max_day
                    GROUP BY da.version, da.platform, da.channel, in_7d
                    """,
                    (day_7_cutoff, day_30_cutoff, today),
                ).fetchall()
                active_in_range = sum(int(r["cnt"]) for r in breakdown_rows)
                mau = active_in_range
                wau = sum(int(r["cnt"]) for r in breakdown_rows if r["in_7d"])
            elif safe_days == 7:
                total_devices = int(
                    conn.execute("SELECT COUNT(*) FROM devices").fetchone()[0]
                )
                mau = int(
                    conn.execute(
                        "SELECT COUNT(DISTINCT install_id) FROM daily_active WHERE day >= ? AND day <= ?",
                        (day_30_cutoff, today),
                    ).fetchone()[0]
                )
                breakdown_rows = conn.execute(
                    """
                    SELECT da.version, da.platform, da.channel, COUNT(*) AS cnt
                    FROM daily_active da
                    INNER JOIN (
                        SELECT install_id, MAX(day) AS max_day
                        FROM daily_active
                        WHERE day >= ? AND day <= ?
                        GROUP BY install_id
                    ) latest
                    ON da.install_id = latest.install_id AND da.day = latest.max_day
                    GROUP BY da.version, da.platform, da.channel
                    """,
                    (day_7_cutoff, today),
                ).fetchall()
                active_in_range = sum(int(r["cnt"]) for r in breakdown_rows)
                wau = active_in_range
            else:
                total_devices = int(
                    conn.execute("SELECT COUNT(*) FROM devices").fetchone()[0]
                )
                wm_row = conn.execute(
                    """
                    SELECT
                        COUNT(DISTINCT CASE WHEN day >= ? THEN install_id END) AS wau,
                        COUNT(DISTINCT install_id) AS mau
                    FROM daily_active
                    WHERE day >= ? AND day <= ?
                    """,
                    (day_7_cutoff, day_30_cutoff, today),
                ).fetchone()
                wau = int(wm_row["wau"]) if wm_row else 0
                mau = int(wm_row["mau"]) if wm_row else 0
                breakdown_rows = conn.execute(
                    """
                    SELECT da.version, da.platform, da.channel, COUNT(*) AS cnt
                    FROM daily_active da
                    INNER JOIN (
                        SELECT install_id, MAX(day) AS max_day
                        FROM daily_active
                        WHERE day >= ? AND day <= ?
                        GROUP BY install_id
                    ) latest
                    ON da.install_id = latest.install_id AND da.day = latest.max_day
                    GROUP BY da.version, da.platform, da.channel
                    """,
                    (range_cutoff, today),
                ).fetchall()
                active_in_range = sum(int(r["cnt"]) for r in breakdown_rows)

            today_end = today_start + 86400.0
            today_errors = 0
            today_error_devices = 0
            for row in conn.execute(
                """
                SELECT
                    CASE
                        WHEN created_at >= ? THEN '__today_all__'
                        ELSE strftime('%Y-%m-%d', created_at, 'unixepoch')
                    END AS bucket,
                    COUNT(*) AS cnt,
                    SUM(CASE WHEN created_at >= ? AND created_at < ? THEN 1 ELSE 0 END) AS today_exact_cnt,
                    COUNT(DISTINCT CASE WHEN created_at >= ? THEN install_id END) AS devs
                FROM error_events
                WHERE created_at >= ?
                GROUP BY bucket
                """,
                (today_start, today_start, today_end, today_start, trend_start_epoch),
            ).fetchall():
                bucket = row["bucket"]
                if bucket == "__today_all__":
                    today_errors = int(row["cnt"] or 0)
                    today_error_devices = int(row["devs"] or 0)
                    trend_map[today]["errors"] = int(row["today_exact_cnt"] or 0)
                elif bucket in trend_map:
                    trend_map[bucket]["errors"] = int(row["cnt"] or 0)

            open_error_groups = int(
                conn.execute(
                    "SELECT COUNT(*) FROM error_groups WHERE status = 'open'"
                ).fetchone()[0]
            )

            pending_metrics = self._snapshot_pending_metrics()

            oauth_stats = {
                "v1_7d": 0,
                "v2_7d": 0,
                "web_7d": 0,
                "v1_30d": 0,
                "v2_30d": 0,
                "today_v1": 0,
                "today_v2": 0,
            }
            server_metrics_7d_raw: dict[str, int] = {}
            for row in conn.execute(
                """
                SELECT day, metric, count
                FROM server_metrics_daily
                WHERE day >= ? AND day <= ?
                """,
                (day_30_cutoff, today),
            ).fetchall():
                day = str(row["day"])
                metric = str(row["metric"])
                cnt = int(row["count"] or 0)
                if metric == "oauth_v1_start":
                    oauth_stats["v1_30d"] += cnt
                    if day >= day_7_cutoff:
                        oauth_stats["v1_7d"] += cnt
                    if day == today:
                        oauth_stats["today_v1"] += cnt
                    entry = trend_map.get(day)
                    if entry is not None:
                        entry["oauthV1"] = cnt
                elif metric == "oauth_v2_start":
                    oauth_stats["v2_30d"] += cnt
                    if day >= day_7_cutoff:
                        oauth_stats["v2_7d"] += cnt
                    if day == today:
                        oauth_stats["today_v2"] += cnt
                    entry = trend_map.get(day)
                    if entry is not None:
                        entry["oauthV2"] = cnt
                elif metric == "oauth_web_login" and day >= day_7_cutoff:
                    oauth_stats["web_7d"] += cnt
                if day >= day_7_cutoff:
                    server_metrics_7d_raw[metric] = (
                        server_metrics_7d_raw.get(metric, 0) + cnt
                    )

            server_metrics_7d = dict(sorted(server_metrics_7d_raw.items()))

        vp_counts: dict[tuple[str | None, str | None], int] = {}
        plat_counts: dict[str | None, int] = {}
        chan_counts: dict[str | None, int] = {}
        for r in breakdown_rows:
            raw_ver = r["version"]
            raw_plat = r["platform"]
            raw_chan = r["channel"]
            cnt = int(r["cnt"])
            vp_key = (raw_ver, raw_plat)
            vp_counts[vp_key] = vp_counts.get(vp_key, 0) + cnt
            plat_counts[raw_plat] = plat_counts.get(raw_plat, 0) + cnt
            chan_counts[raw_chan] = chan_counts.get(raw_chan, 0) + cnt

        vp_items = list(vp_counts.items())
        vp_items.sort(key=lambda item: (item[0][1] is not None, item[0][1] or ""))
        vp_items.sort(
            key=lambda item: (item[0][0] is not None, item[0][0] or ""), reverse=True
        )
        vp_items.sort(key=lambda item: item[1], reverse=True)

        plat_items = sorted(
            plat_counts.items(),
            key=lambda item: (-item[1], item[0] is not None, item[0] or ""),
        )
        chan_items = sorted(
            chan_counts.items(),
            key=lambda item: (-item[1], item[0] is not None, item[0] or ""),
        )

        if pending_metrics:
            for (day, metric), delta in pending_metrics.items():
                if day > today or delta == 0:
                    continue
                entry = trend_map.get(day)
                if entry is not None:
                    if metric == "oauth_v1_start":
                        entry["oauthV1"] += delta
                    elif metric == "oauth_v2_start":
                        entry["oauthV2"] += delta
                if metric == "oauth_v1_start":
                    if day >= day_7_cutoff:
                        oauth_stats["v1_7d"] += delta
                    if day >= day_30_cutoff:
                        oauth_stats["v1_30d"] += delta
                    if day == today:
                        oauth_stats["today_v1"] += delta
                elif metric == "oauth_v2_start":
                    if day >= day_7_cutoff:
                        oauth_stats["v2_7d"] += delta
                    if day >= day_30_cutoff:
                        oauth_stats["v2_30d"] += delta
                    if day == today:
                        oauth_stats["today_v2"] += delta
                elif metric == "oauth_web_login":
                    if day >= day_7_cutoff:
                        oauth_stats["web_7d"] += delta
                if day >= day_7_cutoff:
                    server_metrics_7d[metric] = server_metrics_7d.get(metric, 0) + delta
            server_metrics_7d = dict(sorted(server_metrics_7d.items()))

        version_counts: dict[str, int] = {}
        version_breakdown: list[dict[str, Any]] = []
        for (raw_ver, raw_plat), cnt in vp_items:
            ver = str(raw_ver or "unknown")
            version_counts[ver] = version_counts.get(ver, 0) + cnt
            version_breakdown.append(
                {
                    "version": ver,
                    "platform": str(raw_plat or "unknown"),
                    "count": cnt,
                    "sharePct": _share_pct(cnt, active_in_range),
                }
            )

        platform_breakdown = [
            {
                "platform": str(raw_plat or "unknown"),
                "count": cnt,
                "sharePct": _share_pct(cnt, active_in_range),
            }
            for raw_plat, cnt in plat_items
        ]
        channel_breakdown = [
            {
                "channel": str(raw_chan or "unknown"),
                "count": cnt,
                "sharePct": _share_pct(cnt, active_in_range),
            }
            for raw_chan, cnt in chan_items
        ]

        latest_version = ""
        latest_version_pct = 0.0
        if version_counts:
            latest_version = max(version_counts.keys(), key=_semver_sort_key)
            latest_version_pct = _share_pct(
                version_counts[latest_version], active_in_range
            )

        return {
            "dau": dau,
            "wau": wau,
            "mau": mau,
            "totalDevices": total_devices,
            "activeDevicesInRange": active_in_range,
            "todayErrors": today_errors,
            "todayErrorDevices": today_error_devices,
            "openErrorGroups": open_error_groups,
            "versionBreakdown": version_breakdown,
            "platformBreakdown": platform_breakdown,
            "channelBreakdown": channel_breakdown,
            "latestVersion": latest_version,
            "latestVersionPct": latest_version_pct,
            "trend14d": [trend_map[d] for d in trend_days],
            "oauthStats": oauth_stats,
            "serverMetrics7d": server_metrics_7d,
        }

    def list_error_groups(
        self,
        *,
        status: str | None = None,
        version: str | None = None,
        platform: str | None = None,
        q: str | None = None,
        limit: int = 50,
        offset: int = 0,
    ) -> dict[str, Any]:
        safe_limit = max(1, min(200, int(limit)))
        safe_offset = max(0, int(offset))
        clauses: list[str] = []
        params: list[Any] = []

        if status:
            norm_status = status.strip().lower()
            if norm_status in ALLOWED_STATUSES:
                clauses.append("status = ?")
                params.append(norm_status)

        if version:
            clean_ver = VERSION_PREFIX_PATTERN.sub("", version.strip())
            if clean_ver:
                escaped = _escape_like(clean_ver)
                clauses.append("(last_version = ? OR versions_json LIKE ? ESCAPE '\\')")
                params.extend([clean_ver, f'%"{escaped}":%'])

        if platform:
            norm_plat = platform.strip().lower()
            if norm_plat and norm_plat != "all" and norm_plat in ALLOWED_PLATFORMS:
                clauses.append("(last_platform = ? OR platforms_json LIKE ? ESCAPE '\\')")
                params.extend([norm_plat, f'%"{_escape_like(norm_plat)}":%'])

        if q:
            clean_q = q.strip()
            if clean_q:
                pattern = f"%{_escape_like(clean_q)}%"
                clauses.append(
                    "(error_type LIKE ? ESCAPE '\\' OR message LIKE ? ESCAPE '\\' "
                    "OR source LIKE ? ESCAPE '\\' OR fingerprint LIKE ? ESCAPE '\\')"
                )
                params.extend([pattern, pattern, pattern, pattern])

        where_sql = f"WHERE {' AND '.join(clauses)}" if clauses else ""
        with self._read_connection() as conn:
            total_row = conn.execute(
                f"SELECT COUNT(*) FROM error_groups {where_sql}",
                tuple(params),
            ).fetchone()
            total = int(total_row[0]) if total_row else 0
            rows = conn.execute(
                f"""
                SELECT fingerprint, error_type, message, source,
                       first_seen_at, last_seen_at, occurrence_count,
                       affected_devices, last_version, last_platform,
                       versions_json, platforms_json, status
                FROM error_groups
                {where_sql}
                ORDER BY last_seen_at DESC
                LIMIT ? OFFSET ?
                """,
                tuple(params) + (safe_limit, safe_offset),
            ).fetchall()

        items = [
            {
                "fingerprint": str(r["fingerprint"]),
                "errorType": str(r["error_type"] or ""),
                "message": str(r["message"] or ""),
                "source": str(r["source"] or ""),
                "firstSeenAt": float(r["first_seen_at"] or 0.0),
                "lastSeenAt": float(r["last_seen_at"] or 0.0),
                "occurrenceCount": int(r["occurrence_count"] or 0),
                "affectedDevices": int(r["affected_devices"] or 0),
                "lastVersion": str(r["last_version"] or ""),
                "lastPlatform": str(r["last_platform"] or ""),
                "versions": _parse_count_map(r["versions_json"]),
                "platforms": _parse_count_map(r["platforms_json"]),
                "status": str(r["status"] or "open"),
            }
            for r in rows
        ]
        return {"items": items, "total": total}

    def get_error_group_detail(
        self,
        fingerprint: str,
        *,
        limit: int = 20,
        include_event_details: bool = False,
    ) -> dict[str, Any] | None:
        fp = (fingerprint or "").strip().lower()
        if not FINGERPRINT_PATTERN.match(fp):
            return None
        safe_limit = max(1, min(100, int(limit)))
        event_query = (
            """
            SELECT id, install_id, version, build_id, platform, os_version,
                   channel, source, error_type, message, stack, context_json,
                   created_at
            FROM error_events
            WHERE fingerprint = ?
            ORDER BY created_at DESC, id DESC
            LIMIT ?
            """
            if include_event_details
            else """
            SELECT id, install_id, version, build_id, platform, os_version,
                   channel, source, error_type, message, created_at
            FROM error_events
            WHERE fingerprint = ?
            ORDER BY created_at DESC, id DESC
            LIMIT ?
            """
        )
        with self._read_connection() as conn:
            grp = conn.execute(
                """
                SELECT fingerprint, error_type, message, source,
                       sample_stack, sample_context,
                       first_seen_at, last_seen_at, occurrence_count,
                       affected_devices, last_version, last_platform,
                       versions_json, platforms_json, status
                FROM error_groups
                WHERE fingerprint = ?
                """,
                (fp,),
            ).fetchone()
            if grp is None:
                return None
            event_rows = conn.execute(
                event_query,
                (fp, safe_limit),
            ).fetchall()

        events = []
        for ev in event_rows:
            event_item: dict[str, Any] = {
                "id": int(ev["id"]),
                "installIdShort": str(ev["install_id"] or "")[:8],
                "version": str(ev["version"] or ""),
                "buildId": str(ev["build_id"] or ""),
                "platform": str(ev["platform"] or ""),
                "osVersion": str(ev["os_version"] or ""),
                "channel": str(ev["channel"] or ""),
                "source": str(ev["source"] or ""),
                "errorType": str(ev["error_type"] or ""),
                "message": str(ev["message"] or ""),
                "createdAt": float(ev["created_at"] or 0.0),
            }
            if include_event_details:
                try:
                    ctx_obj = json.loads(ev["context_json"] or "{}")
                except (ValueError, TypeError):
                    ctx_obj = {}
                event_item["stack"] = str(ev["stack"] or "")
                event_item["context"] = ctx_obj
            events.append(event_item)

        try:
            sample_context = json.loads(grp["sample_context"] or "{}")
        except (ValueError, TypeError):
            sample_context = {}

        return {
            "fingerprint": str(grp["fingerprint"]),
            "errorType": str(grp["error_type"] or ""),
            "message": str(grp["message"] or ""),
            "source": str(grp["source"] or ""),
            "sampleStack": str(grp["sample_stack"] or ""),
            "sampleContext": sample_context,
            "firstSeenAt": float(grp["first_seen_at"] or 0.0),
            "lastSeenAt": float(grp["last_seen_at"] or 0.0),
            "occurrenceCount": int(grp["occurrence_count"] or 0),
            "affectedDevices": int(grp["affected_devices"] or 0),
            "lastVersion": str(grp["last_version"] or ""),
            "lastPlatform": str(grp["last_platform"] or ""),
            "versions": _parse_count_map(grp["versions_json"]),
            "platforms": _parse_count_map(grp["platforms_json"]),
            "status": str(grp["status"] or "open"),
            "events": events,
        }

    def update_error_group_status(self, fingerprint: str, status: str) -> bool:
        fp = (fingerprint or "").strip().lower()
        norm_status = (status or "").strip().lower()
        if norm_status not in ALLOWED_STATUSES:
            raise ValueError("status must be one of: open, resolved, ignored")
        if not FINGERPRINT_PATTERN.match(fp):
            return False
        with self._lock:
            cur = self._conn.execute(
                "UPDATE error_groups SET status = ? WHERE fingerprint = ?",
                (norm_status, fp),
            )
            return cur.rowcount > 0

    def get_db_size_bytes(self) -> int:
        if self._is_memory:
            return 0
        total = 0
        for suffix in ("", "-wal", "-shm"):
            path = f"{self._db_path}{suffix}"
            try:
                total += os.path.getsize(path)
            except OSError:
                continue
        return total

    def close(self) -> None:
        self._stop_event.set()
        thread = self._maintenance_thread
        if thread.is_alive() and thread is not threading.current_thread():
            thread.join(timeout=5.0)
        with self._lock:
            if self._closed:
                return
            try:
                self._flush_pending_metrics_locked()
            finally:
                self._closed = True
                self._conn.close()
