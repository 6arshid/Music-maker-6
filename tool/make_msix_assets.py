"""The pictures of the MSIX package (Start menu, taskbar, tiles, file icon),
from the master logo. Writes windows/msix/Assets/*.png with the scale and
target-size qualifiers that makepri resolves.

Needs Pillow. Run: python tool/make_msix_assets.py
"""
import os

from PIL import Image

ROOT = os.path.normpath(os.path.join(os.path.dirname(__file__), '..'))
OUT = os.path.join(ROOT, 'windows', 'msix', 'Assets')


def master():
    im = Image.open(os.path.join(ROOT, 'assets', 'branding', 'logo_master.png')).convert('RGBA')
    im = im.crop(im.getchannel('A').getbbox())
    side = max(im.size)
    sq = Image.new('RGBA', (side, side), (0, 0, 0, 0))
    sq.paste(im, ((side - im.width) // 2, (side - im.height) // 2))
    return sq


def place(logo, w, h, mark):
    """The mark, `mark` of the shorter side, centred on a transparent w × h."""
    canvas = Image.new('RGBA', (w, h), (0, 0, 0, 0))
    m = max(1, round(min(w, h) * mark))
    canvas.alpha_composite(logo.resize((m, m), Image.LANCZOS), ((w - m) // 2, (h - m) // 2))
    return canvas


def save(img, name):
    img.save(os.path.join(OUT, name), optimize=True)


def main():
    os.makedirs(OUT, exist_ok=True)
    for f in os.listdir(OUT):
        if f.endswith('.png'):
            os.remove(os.path.join(OUT, f))
    logo = master()
    scales = (100, 200, 400)
    for s in scales:
        k = s / 100
        save(place(logo, round(50 * k), round(50 * k), 1.0), f'StoreLogo.scale-{s}.png')
        save(place(logo, round(44 * k), round(44 * k), 0.92), f'Square44x44Logo.scale-{s}.png')
        save(place(logo, round(150 * k), round(150 * k), 0.72), f'Square150x150Logo.scale-{s}.png')
        save(place(logo, round(71 * k), round(71 * k), 0.78), f'SmallTile.scale-{s}.png')
        save(place(logo, round(310 * k), round(310 * k), 0.70), f'LargeTile.scale-{s}.png')
        save(place(logo, round(310 * k), round(150 * k), 0.80), f'Wide310x150Logo.scale-{s}.png')
    for t in (16, 20, 24, 30, 32, 36, 40, 48, 60, 64, 72, 80, 96, 256):
        img = place(logo, t, t, 1.0)
        save(img, f'Square44x44Logo.targetsize-{t}.png')
        save(img, f'Square44x44Logo.targetsize-{t}_altform-unplated.png')
        save(img, f'Square44x44Logo.targetsize-{t}_altform-lightunplated.png')
        save(img, f'FileLogo.targetsize-{t}.png')
    print('wrote', len(os.listdir(OUT)), 'pictures to', os.path.relpath(OUT, ROOT))


if __name__ == '__main__':
    main()
