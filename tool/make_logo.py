"""The master logo, assets/branding/logo_master.png: the artwork with an
empty name plate (tool/branding/logo_plate.png) and the app's name set on
the plate in IBM Plex Serif (OFL, store/fonts).

Every other picture is made from the master afterwards:
  python tool/make_logo.py
  python tool/make_icons.py
  python tool/make_msix_assets.py
  python tool/store/make_store_art.py

`python tool/make_logo.py --erase <logo.png>` empties the plate of a logo
that already has lettering on it (how logo_plate.png was made from the
logo of the earlier name). Needs Pillow; --erase also needs opencv-python.
"""
import os
import sys

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.normpath(os.path.join(os.path.dirname(__file__), '..'))
PLATE = os.path.join(ROOT, 'tool', 'branding', 'logo_plate.png')
MASTER = os.path.join(ROOT, 'assets', 'branding', 'logo_master.png')
FONT = os.path.join(ROOT, 'store', 'fonts', 'IBMPlexSerif-SemiBold.ttf')

LINES = ('Edner', 'records')

# The lettering area of the plate, left of the numeral (master pixels).
AREA = (205, 728, 812, 1030)
# Where --erase looks for old lettering (inside the plate's border).
ERASE = (166, 728, 812, 1022)

GOLD_LIGHT = (246, 228, 204)
GOLD_MID = (214, 186, 152)
GOLD_DARK = (150, 118, 86)
RULE = (226, 120, 44)


def erase(source, out):
    """Paints the plate under the old lettering with the plate around it."""
    import cv2
    import numpy as np

    im = np.array(Image.open(source).convert('RGBA'))
    rgb = im[:, :, :3].astype(np.float32)
    value = rgb.max(axis=2)
    x0, y0, x1, y1 = ERASE
    inside = np.zeros(value.shape, bool)
    inside[y0:y1, x0:x1] = True
    yy, xx = np.mgrid[0:value.shape[0], 0:value.shape[1]]
    # Not the plate's rounded border at the lower left.
    inside &= ~((yy > 992) & (xx < 322))

    # Bright shapes: the old letters, and the numeral, which is the one that
    # reaches far to the right; it stays, with its glow.
    bright = ((value > 48) & inside | (value > 48) & (xx >= x1) & (yy >= y0) & (yy < y1)).astype(np.uint8)
    count, labels, stats, _ = cv2.connectedComponentsWithStats(bright, connectivity=8)
    numeral = np.zeros(value.shape, np.uint8)
    letters = np.zeros(value.shape, np.uint8)
    for i in range(1, count):
        x, y, w, h, _ = stats[i]
        if x + w > 900:
            numeral[labels == i] = 1
        elif x > x0 and y + h < y1 and not (x < 322 and y + h >= 992):
            # (What touches the edge of the area is the plate's border.)
            letters[labels == i] = 1
    near_letters = cv2.dilate(letters, np.ones((15, 15), np.uint8)) > 0
    keep = (cv2.dilate(numeral, np.ones((5, 5), np.uint8)) > 0) | (
        (cv2.dilate(numeral, np.ones((41, 41), np.uint8)) > 0) & ~near_letters)

    # The plate under the letters: a smooth field from the plate-coloured
    # pixels around them (normalised convolution).
    weight = ((value <= 40) & (im[:, :, 3] > 200) & ~near_letters).astype(np.float32)
    blur = lambda a: cv2.GaussianBlur(a, (0, 0), 18)
    plate = np.dstack([blur(rgb[:, :, c] * weight) for c in range(3)]) / np.maximum(blur(weight), 1e-3)[:, :, None]

    # Letters, rules and shadows: clearly lighter or darker than the plate.
    dev = value - plate.max(axis=2)
    off = (((dev > 8) | (dev < -4)) & inside & near_letters & ~keep).astype(np.uint8)
    off = cv2.dilate(off, np.ones((7, 7), np.uint8))
    soft = cv2.GaussianBlur(off.astype(np.float32), (7, 7), 0)[:, :, None]
    fill = plate + np.random.default_rng(6).normal(0, 1.0, plate.shape).astype(np.float32)
    rgb = rgb * (1 - soft) + fill * soft
    im[:, :, :3] = np.clip(rgb, 0, 255).astype(np.uint8)
    os.makedirs(os.path.dirname(out), exist_ok=True)
    Image.fromarray(im).save(out, optimize=True)


def gradient(size, top, mid, bottom):
    w, h = size
    g = Image.new('RGB', (1, h))
    for y in range(h):
        t = y / max(1, h - 1)
        a, b, u = (top, mid, t / 0.5) if t < 0.5 else (mid, bottom, (t - 0.5) / 0.5)
        g.putpixel((0, y), tuple(round(a[i] + (b[i] - a[i]) * u) for i in range(3)))
    return g.resize((w, h))


def letter(plate_path=PLATE, out=MASTER):
    im = Image.open(plate_path).convert('RGBA')
    x0, y0, x1, y1 = AREA
    w, h = x1 - x0, y1 - y0
    # The largest size at which the longer line fits the area.
    size = 200
    while size > 20:
        font = ImageFont.truetype(FONT, size)
        widest = max(font.getbbox(s)[2] - font.getbbox(s)[0] for s in LINES)
        ascent, descent = font.getmetrics()
        if widest <= w - 24 and 2 * ascent + descent <= h - 30:
            break
        size -= 2
    font = ImageFont.truetype(FONT, size)
    ascent, descent = font.getmetrics()
    line_gap = round(ascent * 1.0)
    block = ascent + line_gap + descent
    top = y0 + (h - block) // 2

    text = Image.new('L', im.size, 0)
    d = ImageDraw.Draw(text)
    for i, s in enumerate(LINES):
        bbox = font.getbbox(s)
        lw = bbox[2] - bbox[0]
        # Each line centred over the area, left of the numeral.
        x = x0 + (w - lw) // 2 - bbox[0]
        d.text((x, top + i * line_gap), s, font=font, fill=255)

    # A soft shadow, then the metal: a vertical gold gradient with a lighter
    # upper edge.
    shadow = Image.new('RGBA', im.size, (0, 0, 0, 0))
    shadow.putalpha(text.filter(ImageFilter.GaussianBlur(6)).point(lambda v: v * 0.8))
    im.alpha_composite(Image.composite(Image.new('RGBA', im.size, (0, 0, 0, 255)), Image.new('RGBA', im.size, (0, 0, 0, 0)), shadow.getchannel('A')).transform(im.size, Image.AFFINE, (1, 0, -3, 0, 1, -4)))

    metal = Image.new('RGB', im.size, GOLD_MID)
    for i in range(len(LINES)):
        ly = top + i * line_gap
        band = gradient((w, ascent + descent), GOLD_LIGHT, GOLD_MID, GOLD_DARK)
        metal.paste(band, (x0, ly))
    edge = ImageChops.subtract(text, text.transform(im.size, Image.AFFINE, (1, 0, 0, 0, 1, -2)))
    metal = Image.composite(Image.new('RGB', im.size, (255, 244, 228)), metal, edge.point(lambda v: v * 0.6))
    im.alpha_composite(Image.merge('RGBA', (*metal.split(), text)))

    # A thin copper rule under the name, fading out at both ends.
    y = top + line_gap + ascent + descent // 2 + 6
    half = w * 0.32
    rule = Image.new('RGBA', im.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(rule)
    cx = x0 + w / 2
    for i in range(int(-half), int(half)):
        a = round(190 * (1 - abs(i) / half) ** 0.6)
        d.line([(cx + i, y), (cx + i, y + 1)], fill=RULE + (a,))
    im.alpha_composite(rule)
    im.save(out, optimize=True)


if __name__ == '__main__':
    if len(sys.argv) == 3 and sys.argv[1] == '--erase':
        erase(sys.argv[2], PLATE)
    else:
        letter()
