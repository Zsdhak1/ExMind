#!/usr/bin/env python3
"""Precompress static Web assets into .br (Brotli-11), .zst (Zstd-19), and .gz (Gzip-9).

Designed for Caddy `file_server { precompressed br zstd gzip }`.
Uses Python native bindings when available and falls back to CLI tools.
"""

from __future__ import annotations

import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
import gzip
import os
from pathlib import Path
import shutil
import subprocess
import sys

COMPRESSIBLE_EXTS = {
    ".html",
    ".htm",
    ".js",
    ".mjs",
    ".css",
    ".json",
    ".wasm",
    ".ttf",
    ".otf",
    ".svg",
    ".xml",
    ".txt",
    ".frag",
    ".ico",
    ".webmanifest",
    ".map",
}

SIDECAR_EXTS = (".br", ".zst", ".gz")
MIN_BYTES = 256


def _load_brotli():
    try:
        import brotli  # type: ignore

        return lambda data: brotli.compress(data, quality=11)
    except Exception:
        pass
    try:
        import brotlicffi  # type: ignore

        return lambda data: brotlicffi.compress(data, quality=11)
    except Exception:
        pass
    cli = shutil.which("brotli")
    if cli:
        def _cli_br(data: bytes) -> bytes:
            proc = subprocess.run(
                [cli, "-q", "11", "-c"],
                input=data,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                check=True,
            )
            return proc.stdout

        return _cli_br
    return None


def _load_zstd():
    try:
        import zstandard  # type: ignore

        def _py_zstd(data: bytes) -> bytes:
            cctx = zstandard.ZstdCompressor(level=19)
            return cctx.compress(data)

        return _py_zstd
    except Exception:
        pass
    try:
        from compression import zstd as std_zstd  # type: ignore

        return lambda data: std_zstd.compress(data, level=19)
    except Exception:
        pass
    cli = shutil.which("zstd")
    if cli:
        def _cli_zstd(data: bytes) -> bytes:
            proc = subprocess.run(
                [cli, "-19", "--quiet", "-c"],
                input=data,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                check=True,
            )
            return proc.stdout

        return _cli_zstd
    return None


def _compress_gzip(data: bytes) -> bytes:
    return gzip.compress(data, compresslevel=9, mtime=0)


def _write_sidecar(src: Path, ext: str, payload: bytes, raw_len: int) -> int:
    dst = Path(f"{src}{ext}")
    if len(payload) >= raw_len - 16:
        if dst.exists():
            dst.unlink()
        return raw_len
    dst.write_bytes(payload)
    st = src.stat()
    os.utime(dst, (st.st_atime, st.st_mtime))
    return len(payload)


def _process_file(
    path: Path,
    br_fn,
    zst_fn,
) -> tuple[Path, int, int, int, int]:
    raw = path.read_bytes()
    raw_len = len(raw)

    br_len = raw_len
    if br_fn is not None:
        br_len = _write_sidecar(path, ".br", br_fn(raw), raw_len)

    zst_len = raw_len
    if zst_fn is not None:
        zst_len = _write_sidecar(path, ".zst", zst_fn(raw), raw_len)

    gz_len = _write_sidecar(path, ".gz", _compress_gzip(raw), raw_len)
    return path, raw_len, br_len, zst_len, gz_len


def _fmt_size(n: int) -> str:
    if n >= 1024 * 1024:
        return f"{n / (1024 * 1024):.2f} MiB"
    if n >= 1024:
        return f"{n / 1024:.1f} KiB"
    return f"{n} B"


def main() -> int:
    parser = argparse.ArgumentParser(description="Precompress web assets for Caddy.")
    parser.add_argument(
        "directory",
        nargs="?",
        default="build/web",
        help="Target web directory (default: build/web)",
    )
    parser.add_argument(
        "--require-brotli",
        action="store_true",
        help="Fail if Brotli encoder is unavailable",
    )
    args = parser.parse_args()

    root = Path(args.directory).resolve()
    if not root.is_dir():
        print(f"ERROR: directory not found: {root}", file=sys.stderr)
        return 1

    br_fn = _load_brotli()
    zst_fn = _load_zstd()
    if br_fn is None and args.require_brotli:
        print("ERROR: Brotli encoder not available (install python brotli or brotli CLI).", file=sys.stderr)
        return 1

    # Remove stale sidecars whose base file was deleted, ineligible, or encoder unavailable.
    for p in root.rglob("*"):
        if not p.is_file():
            continue
        suf = p.suffix.lower()
        if suf in SIDECAR_EXTS:
            base = Path(str(p)[: -len(p.suffix)])
            if (
                not base.is_file()
                or base.suffix.lower() not in COMPRESSIBLE_EXTS
                or base.stat().st_size < MIN_BYTES
                or (suf == ".br" and br_fn is None)
                or (suf == ".zst" and zst_fn is None)
            ):
                p.unlink()

    targets: list[Path] = []
    for p in sorted(root.rglob("*")):
        if not p.is_file():
            continue
        suf = p.suffix.lower()
        if suf in SIDECAR_EXTS:
            continue
        if suf not in COMPRESSIBLE_EXTS:
            continue
        if p.stat().st_size < MIN_BYTES:
            continue
        targets.append(p)

    if not targets:
        print(f"[precompress] No compressible files found under {root}")
        return 0

    workers = min(8, max(1, (os.cpu_count() or 2)))
    totals = [0, 0, 0, 0]  # raw, br, zst, gz
    results: list[tuple[Path, int, int, int, int]] = []

    with ThreadPoolExecutor(max_workers=workers) as pool:
        futs = [pool.submit(_process_file, p, br_fn, zst_fn) for p in targets]
        for fut in as_completed(futs):
            res = fut.result()
            results.append(res)
            totals[0] += res[1]
            totals[1] += res[2]
            totals[2] += res[3]
            totals[3] += res[4]

    results.sort(key=lambda r: r[1], reverse=True)
    print(
        f"[precompress] {len(results)} files in {root} "
        f"(br={'yes' if br_fn else 'no'}, zst={'yes' if zst_fn else 'no'}, gz=yes)"
    )
    for path, raw_len, br_len, zst_len, gz_len in results[:8]:
        rel = path.relative_to(root).as_posix()
        pct = (1.0 - br_len / raw_len) * 100.0 if raw_len else 0.0
        print(
            f"  {rel:<46} raw={_fmt_size(raw_len):>9}  "
            f"br={_fmt_size(br_len):>9} (-{pct:4.1f}%)  "
            f"zst={_fmt_size(zst_len):>9}  gz={_fmt_size(gz_len):>9}"
        )

    raw_sum, br_sum, zst_sum, gz_sum = totals
    br_save = (1.0 - br_sum / raw_sum) * 100.0 if raw_sum else 0.0
    print(
        f"[precompress] TOTAL: raw={_fmt_size(raw_sum)} -> "
        f"br={_fmt_size(br_sum)} (-{br_save:.1f}%), "
        f"zst={_fmt_size(zst_sum)}, gz={_fmt_size(gz_sum)}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
