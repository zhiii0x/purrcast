#!/usr/bin/env python3
"""Build app icon assets from the Grok-generated pixel-art cat sources.

- Removes the white background by flood-filling from the image border only,
  so the cat's cream chest/muzzle pixels survive.
- Menu bar icons: crop to content, scale to 36px tall (18pt @2x).
- App icon: cat centered on a warm-cream macOS squircle, exported as .icns.

Usage: python3 Scripts/make-icons.py
"""
from PIL import Image, ImageDraw
from collections import deque
import subprocess, tempfile, os, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "Assets", "source")
OUT_RES = os.path.join(ROOT, "Sources", "PurrcastCore", "Resources")
OUT_ASSETS = os.path.join(ROOT, "Assets")
WHITE_TOL = 235          # channel floor considered "background white"
SQUIRCLE_BG = (255, 241, 222, 255)   # warm cream behind the app-icon cat
SQUIRCLE_RADIUS_FRAC = 0.2285        # ≈ macOS icon corner radius


def remove_border_white(img: Image.Image) -> Image.Image:
    """Alpha-out near-white pixels connected to the border (flood fill)."""
    img = img.convert("RGBA")
    w, h = img.size
    px = img.load()

    def is_white(x, y):
        r, g, b, a = px[x, y]
        return a > 0 and r >= WHITE_TOL and g >= WHITE_TOL and b >= WHITE_TOL

    seen = bytearray(w * h)
    q = deque()
    for x in range(w):
        for y in (0, h - 1):
            if is_white(x, y) and not seen[y * w + x]:
                seen[y * w + x] = 1
                q.append((x, y))
    for y in range(h):
        for x in (0, w - 1):
            if is_white(x, y) and not seen[y * w + x]:
                seen[y * w + x] = 1
                q.append((x, y))
    while q:
        x, y = q.popleft()
        px[x, y] = (0, 0, 0, 0)
        for nx, ny in ((x-1, y), (x+1, y), (x, y-1), (x, y+1)):
            if 0 <= nx < w and 0 <= ny < h and not seen[ny * w + nx] and is_white(nx, ny):
                seen[ny * w + nx] = 1
                q.append((nx, ny))
    return img


def crop_content(img: Image.Image, pad: int = 8) -> Image.Image:
    bbox = img.getbbox()
    if not bbox:
        sys.exit("empty image after background removal")
    l, t, r, b = bbox
    return img.crop((max(0, l - pad), max(0, t - pad),
                     min(img.width, r + pad), min(img.height, b + pad)))


def make_menubar(src_name: str, out_name: str, target_h: int = 36):
    img = crop_content(remove_border_white(Image.open(os.path.join(SRC, src_name))))
    scale = target_h / img.height
    img = img.resize((max(1, round(img.width * scale)), target_h), Image.LANCZOS)
    os.makedirs(OUT_RES, exist_ok=True)
    out = os.path.join(OUT_RES, out_name)
    img.save(out)
    print(f"{out_name}: {img.width}x{img.height}")


def rounded_mask(size: int) -> Image.Image:
    m = Image.new("L", (size, size), 0)
    d = ImageDraw.Draw(m)
    r = round(size * SQUIRCLE_RADIUS_FRAC)
    d.rounded_rectangle((0, 0, size - 1, size - 1), radius=r, fill=255)
    return m


def make_appicon():
    cat = crop_content(remove_border_white(Image.open(os.path.join(SRC, "appicon-src.png"))), pad=0)
    size = 1024
    # Warm-cream squircle plate with the cat centered at ~78% height.
    plate = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    bg = Image.new("RGBA", (size, size), SQUIRCLE_BG)
    plate.paste(bg, (0, 0), rounded_mask(size))
    target_h = round(size * 0.78)
    scale = target_h / cat.height
    cat = cat.resize((round(cat.width * scale), target_h), Image.LANCZOS)
    plate.alpha_composite(cat, ((size - cat.width) // 2, (size - cat.height) // 2 + round(size * 0.02)))

    with tempfile.TemporaryDirectory() as tmp:
        iconset = os.path.join(tmp, "AppIcon.iconset")
        os.makedirs(iconset)
        for pt in (16, 32, 128, 256, 512):
            for mult in (1, 2):
                px = pt * mult
                suffix = "" if mult == 1 else "@2x"
                plate.resize((px, px), Image.LANCZOS).save(
                    os.path.join(iconset, f"icon_{pt}x{pt}{suffix}.png"))
        out = os.path.join(OUT_ASSETS, "AppIcon.icns")
        subprocess.run(["iconutil", "-c", "icns", iconset, "-o", out], check=True)
        print(f"AppIcon.icns: {os.path.getsize(out)} bytes")


def make_large(src_name: str, out_name: str, target_h: int = 480):
    """Large transparent crop of the source art (README/marketing + onboarding)."""
    img = crop_content(remove_border_white(Image.open(os.path.join(SRC, src_name))), pad=12)
    scale = target_h / img.height
    img = img.resize((max(1, round(img.width * scale)), target_h), Image.LANCZOS)
    for out_dir in (OUT_ASSETS, OUT_RES):
        img.save(os.path.join(out_dir, out_name))
    print(f"{out_name}: {img.width}x{img.height}")


make_menubar("menubar-idle-src.png", "menubar-idle.png")
make_menubar("menubar-recording-src.png", "menubar-recording.png")
make_appicon()
make_large("menubar-idle-src.png", "cat-idle-large.png")
make_large("menubar-recording-src.png", "cat-recording-large.png")
print("done")
