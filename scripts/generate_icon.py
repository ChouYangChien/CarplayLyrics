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
GREEN = (29, 200, 90)
WHITE = (255, 255, 255)
GRAY = (110, 115, 125)
BARS = [(229, 139, 885, GRAY), (456, 365, 885, WHITE), (683, 139, 885, GRAY)]


def _in_rounded(x, y, x0, y0, x1, y1, r):
    if not (x0 <= x < x1 and y0 <= y < y1):
        return False
    cx = min(max(x, x0 + r), x1 - r)
    cy = min(max(y, y0 + r), y1 - r)
    return (x - cx) ** 2 + (y - cy) ** 2 <= r * r


def pixel(x: int, y: int):
    # music note at left of middle line (left edges aligned at 260)
    nx, ny, s = 139, 383, 1.533
    if ((x - (nx + 35 * s)) / (35 * s)) ** 2 + ((y - (ny + 85 * s)) / (30 * s)) ** 2 <= 1:
        return GREEN
    if nx + 56 * s <= x < nx + 72 * s and ny <= y < ny + 88 * s:
        return GREEN
    if _in_rounded(x, y, nx + 56 * s, ny, nx + 115 * s, ny + 30 * s, 16):
        return GREEN
    for bar_y, x0, x1, color in BARS:
        if _in_rounded(x, y, x0, bar_y, x1, bar_y + 113, 56):
            return color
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
        "CarplayLyrics/Assets.xcassets/AppIcon.appiconset/icon-1024.png"
    )
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_bytes(png)
    print(f"wrote {out} ({len(png)} bytes)")


if __name__ == "__main__":
    main()
