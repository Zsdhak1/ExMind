#!/usr/bin/env python3
"""Subset MiSans Regular & Semibold TTFs for fast Web & Desktop loading.

Keeps:
- Basic Latin + Latin-1 Supplement (U+0020..007E, U+00A0..00FF)
- General punctuation, currency, arrows, math, geometric/box/check symbols
- CJK symbols & punctuation (U+3000..303F) + Fullwidth ASCII/punctuation (U+FF00..FFEF)
- All 6,763 GB2312 Level-1 + Level-2 Hanzi characters
- Every Unicode codepoint present in ExMind's lib/ and web/ source files
"""

from __future__ import annotations

import pathlib
from fontTools.subset import Options, Subsetter, load_font, save_font


def collect_gb2312_hanzi() -> set[int]:
    chars: set[int] = set()
    for lead in range(0xB0, 0xF8):
        for trail in range(0xA1, 0xFF):
            try:
                ch = bytes([lead, trail]).decode("gb2312")
                if len(ch) == 1:
                    chars.add(ord(ch))
            except UnicodeDecodeError:
                pass
    return chars


def collect_project_chars(repo_root: pathlib.Path) -> set[int]:
    chars: set[int] = set()
    for folder in ("lib", "web"):
        root = repo_root / folder
        if not root.exists():
            continue
        for p in root.rglob("*"):
            if not p.is_file() or p.suffix.lower() not in {".dart", ".html", ".js", ".json"}:
                continue
            try:
                text = p.read_text(encoding="utf-8", errors="ignore")
            except OSError:
                continue
            for ch in text:
                cp = ord(ch)
                if cp >= 0x20:
                    chars.add(cp)
    return chars


def build_target_unicodes(repo_root: pathlib.Path) -> set[int]:
    unicodes: set[int] = set()
    ranges = [
        (0x0020, 0x007E),  # ASCII
        (0x00A0, 0x00FF),  # Latin-1 Supplement
        (0x2000, 0x206F),  # General Punctuation (—, –, …, ·, quotes, bullets)
        (0x20A0, 0x20CF),  # Currency symbols
        (0x2100, 0x214F),  # Letterlike symbols
        (0x2190, 0x21FF),  # Arrows
        (0x2200, 0x22FF),  # Math operators
        (0x2460, 0x24FF),  # Enclosed alphanumerics
        (0x25A0, 0x25FF),  # Geometric shapes
        (0x2600, 0x26FF),  # Misc symbols
        (0x2700, 0x27BF),  # Dingbats (checkmarks, crosses)
        (0x3000, 0x303F),  # CJK symbols & punctuation
        (0xFF00, 0xFFEF),  # Halfwidth & Fullwidth forms
    ]
    for start, end in ranges:
        unicodes.update(range(start, end + 1))
    unicodes.update(collect_gb2312_hanzi())
    unicodes.update(collect_project_chars(repo_root))
    return unicodes


def subset_font(src: pathlib.Path, dst: pathlib.Path, unicodes: set[int]) -> None:
    font = load_font(str(src), Options())
    opts = Options()
    opts.layout_features = ["kern", "liga", "ccmp", "locl", "tnum", "pnum"]
    opts.hinting = True
    opts.desubroutinize = False
    opts.notdef_outline = True
    opts.name_IDs = ["*"]
    subsetter = Subsetter(options=opts)
    subsetter.populate(unicodes=unicodes)
    subsetter.subset(font)
    save_font(font, str(dst), opts)
    font.close()


def main() -> None:
    repo_root = pathlib.Path(__file__).resolve().parent.parent
    fonts_dir = repo_root / "assets" / "fonts"
    unicodes = build_target_unicodes(repo_root)
    print(f"Target Unicode codepoints: {len(unicodes)}")

    pairs = [
        ("MiSans-Regular.ttf", "MiSans-Regular.subset.ttf"),
        ("MiSans-Semibold.ttf", "MiSans-Semibold.subset.ttf"),
    ]
    for src_name, dst_name in pairs:
        src = fonts_dir / src_name
        dst = fonts_dir / dst_name
        subset_font(src, dst, unicodes)
        src_kb = src.stat().st_size / 1024
        dst_kb = dst.stat().st_size / 1024
        ratio = (1.0 - dst_kb / src_kb) * 100.0
        print(f"{src_name} ({src_kb:.1f} KB) -> {dst_name} ({dst_kb:.1f} KB) [{ratio:.1f}% smaller]")


if __name__ == "__main__":
    main()
