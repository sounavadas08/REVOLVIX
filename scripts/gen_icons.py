#!/usr/bin/env python3
"""Generate REVOLVIX launcher icons and the transparent in-app brand mark
from reference/Neon Green R Play Icon.png.

Outputs:
  - android/app/src/main/res/mipmap-{mdpi,hdpi,xhdpi,xxhdpi,xxxhdpi}/ic_launcher.png
    (black tile crop, full-bleed square so launcher masks blend seamlessly)
  - windows/runner/resources/app_icon.ico (multi-resolution)
  - assets/branding/revolvix_mark.png (background cut to transparency,
    glow preserved via unpremultiplying against black)
"""
import os
import sys

import numpy as np
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "reference", "Neon Green R Play Icon.png")

# Measured on the 1254x1254 source: neon (green-excess) bounds of the tile.
# x 162..1106 (w 944), y 133..1096 (h 963) at green-excess threshold 6.
TILE_CENTER = (634.0, 614.5)
TILE_SIDE = 975  # a touch larger than the tile so its border/glow stays inside


def crop_tile(img: Image.Image) -> Image.Image:
    cx, cy = TILE_CENTER
    half = TILE_SIDE // 2
    x0, y0 = int(round(cx - half)), int(round(cy - half))
    x1, y1 = x0 + TILE_SIDE, y0 + TILE_SIDE
    return img.crop((x0, y0, x1, y1))


def launcher_icons(tile: Image.Image) -> None:
    densities = {
        "mipmap-mdpi": 48,
        "mipmap-hdpi": 72,
        "mipmap-xhdpi": 96,
        "mipmap-xxhdpi": 144,
        "mipmap-xxxhdpi": 192,
    }
    res_dir = os.path.join(ROOT, "android", "app", "src", "main", "res")
    for folder, px in densities.items():
        out = os.path.join(res_dir, folder, "ic_launcher.png")
        resized = tile.resize((px, px), Image.LANCZOS)
        resized.save(out, "PNG")
        print(f"  {folder}/ic_launcher.png  {px}x{px}")

    ico_path = os.path.join(ROOT, "windows", "runner", "resources", "app_icon.ico")
    sizes = [(16, 16), (20, 20), (24, 24), (32, 32), (40, 40),
             (48, 48), (64, 64), (128, 128), (256, 256)]
    tile.save(ico_path, format="ICO", sizes=sizes)
    print(f"  windows/runner/resources/app_icon.ico  sizes={[s[0] for s in sizes]}")


def transparent_mark(src: Image.Image) -> Image.Image:
    """Cut the black background, keeping only the neon R glyph.

    The glyph is the only bright, strongly green-dominant region (measured
    luminance ~100-180, green excess ~80-165), while the tile border and
    corner haze sit at luminance <= ~32.  Alpha therefore keys on that
    range, and is additionally confined to the glyph's own connected strong
    core (dilated slightly) so the border ring and corner glow can never
    leak in.  The source is artwork composited over black, so RGB is
    un-premultiplied against black — but with a capped gain, because fully
    dividing by low edge alpha blows the ribbon's specular highlights out
    to cyan/white.
    """
    a = np.asarray(src.convert("RGB")).astype(np.float32)
    lum = 0.2126 * a[..., 0] + 0.7152 * a[..., 1] + 0.0722 * a[..., 2]
    excess = a[..., 1] - (a[..., 0] + a[..., 2]) / 2.0
    gate = np.clip((excess - 30.0) / 40.0, 0.0, 1.0)
    alpha = np.clip((lum - 35.0) / 35.0, 0.0, 1.0) * gate

    # Confine alpha to the glyph itself: flood-fill the connectivity core
    # from its brightest pixel and keep only that connected component,
    # dilated a little for the soft edge glow.  The core thresholds are set
    # just low enough to bridge the ribbon's shadowed fold (at lum > 70 the
    # fold disconnects the diagonal leg); the tile border/haze (max lum ~32,
    # excess ~29) still fails them and is disconnected from the R regardless.
    from collections import deque

    core_np = (lum > 38.0) & (excess > 22.0)
    seed_y, seed_x = np.unravel_index(
        int(np.argmax(np.where(core_np, lum, 0.0))), lum.shape)
    core = core_np.tolist()
    h, w = lum.shape
    glyph = [[False] * w for _ in range(h)]
    queue = deque([(int(seed_y), int(seed_x))])
    glyph[int(seed_y)][int(seed_x)] = True
    while queue:
        y, x = queue.popleft()
        for ny, nx in ((y - 1, x), (y + 1, x), (y, x - 1), (y, x + 1)):
            if 0 <= ny < h and 0 <= nx < w and core[ny][nx] and not glyph[ny][nx]:
                glyph[ny][nx] = True
                queue.append((ny, nx))
    mask = np.asarray(glyph, dtype=bool)
    # Dilate ~24px so the glyph's soft self-glow survives the cut.  The
    # border ring sits ~100px+ away from the glyph across the tile interior,
    # so this stays well clear of it.
    for _ in range(24):
        p = np.pad(mask, 1, mode="constant")
        mask = (p[:-2, :-2] | p[:-2, 1:-1] | p[:-2, 2:] |
                p[1:-1, :-2] | p[1:-1, 1:-1] | p[1:-1, 2:] |
                p[2:, :-2] | p[2:, 1:-1] | p[2:, 2:])
    alpha *= mask

    # Gentle 3x3 box blur on alpha to feather the glyph edge.
    p = np.pad(alpha, 1, mode="edge")
    alpha = (p[:-2, :-2] + p[:-2, 1:-1] + p[:-2, 2:] +
             p[1:-1, :-2] + p[1:-1, 1:-1] + p[1:-1, 2:] +
             p[2:, :-2] + p[2:, 1:-1] + p[2:, 2:]) / 9.0
    alpha = np.clip((alpha - 0.04) / 0.96, 0.0, 1.0)

    # Un-premultiply against black with the gain capped at 2.5x: enough to
    # keep the feathered edge saturated, not enough to blow out highlights.
    fg = np.clip(a / np.maximum(alpha, 0.4)[..., None], 0.0, 255.0)
    fg[alpha <= 0] = 0.0
    rgba = np.dstack([fg, alpha * 255.0]).astype(np.uint8)

    ys, xs = np.where(alpha > 0.02)
    pad = int(round(0.03 * rgba.shape[1]))
    x0 = max(0, xs.min() - pad)
    x1 = min(rgba.shape[1], xs.max() + 1 + pad)
    y0 = max(0, ys.min() - pad)
    y1 = min(rgba.shape[0], ys.max() + 1 + pad)
    cropped = rgba[y0:y1, x0:x1]
    return Image.fromarray(cropped, "RGBA")


def main() -> int:
    if not os.path.exists(SRC):
        print(f"ERROR: source logo not found: {SRC}", file=sys.stderr)
        return 1
    src = Image.open(SRC)
    print(f"source: {SRC}  {src.size} {src.mode}")

    tile = crop_tile(src.convert("RGB"))
    print(f"tile crop: {tile.size} centered at {TILE_CENTER}")
    launcher_icons(tile)

    mark = transparent_mark(src)
    mark_path = os.path.join(ROOT, "assets", "branding", "revolvix_mark.png")
    os.makedirs(os.path.dirname(mark_path), exist_ok=True)
    mark.save(mark_path, "PNG")
    alpha = np.asarray(mark)[..., 3]
    print(f"  assets/branding/revolvix_mark.png  {mark.size} "
          f"transparent={(alpha == 0).mean() * 100:.1f}% "
          f"opaque={(alpha == 255).mean() * 100:.1f}%")
    print("done")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
