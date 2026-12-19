"""Makes every application icon from the one master picture,
assets/branding/logo_master.png (transparent background).

Writes:
  assets/branding/logo.png                 the in-app mark (Logo6 widget)
  assets/branding/icon_<size>.png          16..256, used by the installer
  windows/runner/resources/app_icon.ico    Windows exe / taskbar / shortcut
  android/.../mipmap-xxxhdpi/ic_launcher_foreground.png   adaptive icon
  ios/.../AppIcon.appiconset/*.png         opaque (App Store needs no alpha)
  macos/.../AppIcon.appiconset/*.png
  web/favicon.png, web/icons/*.png         the browser version

Needs Pillow (pip install pillow). Run: python tool/make_icons.py
"""
import io
import os
import struct

from PIL import Image

ROOT = os.path.normpath(os.path.join(os.path.dirname(__file__), '..'))
BRANDING = os.path.join(ROOT, 'assets', 'branding')
PLATE = (0x13, 0x12, 0x11, 255)  # Mm6Colors.dark.bg, same as android icon_background
ICO_SIZES = [16, 24, 32, 48, 64, 128, 256]


def path(*parts):
    return os.path.join(ROOT, *parts)


def square_master():
    im = Image.open(os.path.join(BRANDING, 'logo_master.png')).convert('RGBA')
    im = im.crop(im.getchannel('A').getbbox())
    side = max(im.size)
    sq = Image.new('RGBA', (side, side), (0, 0, 0, 0))
    sq.paste(im, ((side - im.width) // 2, (side - im.height) // 2))
    return sq


def fit(master, size, mark=1.0, background=None):
    """The mark scaled to `mark` of a `size` square, centred."""
    canvas = Image.new('RGBA', (size, size), background or (0, 0, 0, 0))
    m = max(1, round(size * mark))
    logo = master.resize((m, m), Image.LANCZOS)
    off = (size - m) // 2
    canvas.alpha_composite(logo, (off, off))
    return canvas


def save(img, *parts):
    out = path(*parts)
    img.save(out, optimize=True)
    print('wrote', os.path.relpath(out, ROOT))


def png_bytes(img):
    buf = io.BytesIO()
    img.save(buf, format='PNG', optimize=True)
    return buf.getvalue()


def write_ico(images):
    header = struct.pack('<HHH', 0, 1, len(images))
    offset = 6 + 16 * len(images)
    entries, blobs = b'', b''
    for s, data in images:
        dim = 0 if s >= 256 else s
        entries += struct.pack('<BBBBHHII', dim, dim, 0, 0, 1, 32, len(data), offset)
        blobs += data
        offset += len(data)
    out = path('windows', 'runner', 'resources', 'app_icon.ico')
    with open(out, 'wb') as f:
        f.write(header + entries + blobs)
    print('wrote', os.path.relpath(out, ROOT))


def main():
    master = square_master()

    save(fit(master, 512), 'assets', 'branding', 'logo.png')

    icons = []
    for s in ICO_SIZES:
        img = fit(master, s)
        save(img, 'assets', 'branding', f'icon_{s}.png')
        icons.append((s, png_bytes(img)))
    write_ico(icons)

    # Android adaptive icon: 108 units, the middle 66 always show.
    save(fit(master, 432, mark=66 / 108),
         'android', 'app', 'src', 'main', 'res', 'mipmap-xxxhdpi', 'ic_launcher_foreground.png')

    ios = path('ios', 'Runner', 'Assets.xcassets', 'AppIcon.appiconset')
    for name in sorted(os.listdir(ios)):
        if name.endswith('.png'):
            px = Image.open(os.path.join(ios, name)).size[0]
            save(fit(master, px, mark=0.88, background=PLATE).convert('RGB'), os.path.relpath(os.path.join(ios, name), ROOT))

    mac = path('macos', 'Runner', 'Assets.xcassets', 'AppIcon.appiconset')
    for name in sorted(os.listdir(mac)):
        if name.endswith('.png'):
            px = Image.open(os.path.join(mac, name)).size[0]
            save(fit(master, px, mark=0.9), os.path.relpath(os.path.join(mac, name), ROOT))

    # Browser: tab icon, and the icons of the installed web app. "Maskable"
    # ones are cut to a circle or a rounded square by the system, so the mark
    # stays inside the middle 80 %.
    save(fit(master, 32), 'web', 'favicon.png')
    for s in (192, 512):
        save(fit(master, s, mark=0.88, background=PLATE), 'web', 'icons', f'Icon-{s}.png')
        save(fit(master, s, mark=0.66, background=PLATE), 'web', 'icons', f'Icon-maskable-{s}.png')


if __name__ == '__main__':
    main()
