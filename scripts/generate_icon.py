#!/usr/bin/env python3
"""Generate the 1024x1024 app icon with only the Python standard library.

The PNG is generated at build time (CI) instead of being committed, so the
repository stays text-only.
"""
import struct
import zlib
from pathlib import Path

S = 1024
BG = (18, 18, 18)
GREEN = (30, 215, 96)
BARS = [(360, 520), (500, 620), (640, 430)]  # (y, width), height 64, radius 32


def pixel(x: int, y: int):
    cx = cy = S / 2
    if (x - cx) ** 2 + (y - cy) ** 2 <= 400**2:
        for bar_y, bar_w in BARS:
            x0 = (S - bar_w) // 2
            x1 = x0 + bar_w
            if bar_y <= y < bar_y + 64:
                # rounded ends
                if x0 + 32 <= x < x1 - 32:
                    return BG
                for ex in (x0 + 32, x1 - 32):
                    if (x - ex) ** 2 + (y - (bar_y + 32)) ** 2 <= 32**2:
                        return BG
        return GREEN
    return BG


def chunk(tag: bytes, data: bytes) -> bytes:
    return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)


def main() -> None:
    raw = bytearray()
    for y in range(S):
        raw.append(0)  # filter: none
        for x in range(S):
            raw.extend(pixel(x, y))
    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", S, S, 8, 2, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(bytes(raw), 6))
    png += chunk(b"IEND", b"")
    out = Path(__file__).resolve().parent.parent / (
        "SpotifyLyrics/Assets.xcassets/AppIcon.appiconset/icon-1024.png"
    )
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_bytes(png)
    print(f"wrote {out} ({len(png)} bytes)")


if __name__ == "__main__":
    main()
