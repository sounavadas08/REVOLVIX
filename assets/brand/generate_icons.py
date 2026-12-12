"""Build the REVOLVIX launcher assets using only Python's standard library."""

import math
from pathlib import Path
import struct
import zlib


ROOT = Path(__file__).resolve().parents[2]
ARCS = (
    (0.300, -0.29 * math.pi, 1.46 * math.pi, (170, 156, 251)),
    (0.221, 0.40 * math.pi, 1.38 * math.pi, (194, 184, 255)),
    (0.143, 1.09 * math.pi, 1.30 * math.pi, (128, 216, 221)),
)


def pixel(x, y):
    radius = math.hypot(x, y)
    light = max(0.0, 1 - math.hypot(x + 0.20, y + 0.34))
    base = (int(9 + 29 * light), int(13 + 19 * light), int(22 + 41 * light))
    if radius < 0.026:
        return (241, 244, 252)
    angle = math.atan2(y, x)
    for orbit, start, sweep, color in ARCS:
        if abs(orbit - radius) <= 0.016:
            if (angle - start) % math.tau <= sweep:
                return color
        for point in (start, start + sweep, start + sweep + 0.42):
            if math.hypot(x - orbit * math.cos(point), y - orbit * math.sin(point)) <= 0.016:
                return color
    return base


def png(size):
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))

    output = bytearray()
    for row in range(size):
        output.append(0)
        for col in range(size):
            points = [
                pixel((col + dx) / size - 0.5, (row + dy) / size - 0.5)
                for dx, dy in ((0.25, 0.25), (0.75, 0.25), (0.25, 0.75), (0.75, 0.75))
            ]
            output.extend(sum(colors) // 4 for colors in zip(*points))
    header = struct.pack(">2I5B", size, size, 8, 2, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(output)) + chunk(b"IEND", b"")


def build():
    android = ROOT / "android/app/src/main/res"
    for density, size in (("mdpi", 48), ("hdpi", 72), ("xhdpi", 96), ("xxhdpi", 144), ("xxxhdpi", 192)):
        (android / f"mipmap-{density}/ic_launcher.png").write_bytes(png(size))

    sizes = (16, 24, 32, 48, 64, 128, 256)
    payload = bytearray(struct.pack("<3H", 0, 1, len(sizes)))
    images = bytearray()
    for size in sizes:
        icon = png(size)
        payload.extend(struct.pack("<4B2H2I", size % 256, size % 256, 0, 0, 1, 24, len(icon), 6 + 16 * len(sizes) + len(images)))
        images.extend(icon)
    (ROOT / "windows/runner/resources/app_icon.ico").write_bytes(payload + images)


if __name__ == "__main__":
    build()
