"""Compile the bundled REVOLVIX artwork into native icons with FFmpeg."""
from pathlib import Path
import struct
import subprocess

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "assets/branding/revolvix_mark.png"
RES = ROOT / "android/app/src/main/res"


def png(size, padding=0):
    filters = f"scale={size}:{size}:flags=lanczos,format=rgba"
    if padding:
        filters += f",pad={padding}:{padding}:(ow-iw)/2:(oh-ih)/2:black@0"
    return subprocess.check_output([
        "ffmpeg", "-v", "error", "-i", str(SOURCE), "-vf", filters,
        "-c:v", "png", "-f", "image2pipe", "-"
    ])


def main():
    for density, size in zip(("m", "h", "xh", "xxh", "xxxh"), (48, 72, 96, 144, 192)):
        (RES / f"mipmap-{density}dpi/ic_launcher.png").write_bytes(png(size))

    # Keep the entire square inside Android 12's 192 dp circular safe zone.
    (RES / "drawable-nodpi/launch_orb.png").write_bytes(png(528, 1152))

    sizes = (16, 20, 24, 32, 40, 48, 64, 128, 256)
    directory = bytearray(struct.pack("<HHH", 0, 1, len(sizes)))
    payload = bytearray()
    for size in sizes:
        data = png(size)
        offset = 6 + 16 * len(sizes) + len(payload)
        directory.extend(struct.pack("<BBBBHHII", size % 256, size % 256,
                                     0, 0, 1, 32, len(data), offset))
        payload.extend(data)
    (ROOT / "windows/runner/resources/app_icon.ico").write_bytes(directory + payload)


if __name__ == "__main__":
    main()
