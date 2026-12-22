"""Store icons and graphics for the Microsoft Store and Google Play, from the
master logo (assets/branding/logo_master.png) and the bundled fonts.

Writes into store/icons:
  microsoft_store/store_logo_300x300.png, _150x150, _71x71   (square logos)
  microsoft_store/box_art_1080x1080.png                      (1:1 box art)
  microsoft_store/poster_art_720x1080_{en,fa}.png            (2:3 poster art)
  google_play/app_icon_512x512.png                           (hi-res icon)
  google_play/feature_graphic_1024x500_{en,fa}.png           (feature graphic)

Needs Pillow with raqm (for Persian). Run: python tool/store/make_store_art.py
"""
import os

from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.normpath(os.path.join(os.path.dirname(__file__), '..', '..'))
OUT = os.path.join(ROOT, 'store', 'icons')
FONTS = os.path.join(ROOT, 'assets', 'fonts')

# Mm6Colors.dark
BG = (0x13, 0x12, 0x11)
SURFACE = (0x1B, 0x1A, 0x18)
HAIRLINE = (0x3A, 0x36, 0x32)
TEXT1 = (0xEC, 0xE6, 0xDC)
TEXT2 = (0xA3, 0x9B, 0x90)
ACCENT = (0xFF, 0x6A, 0x2B)
LED_OFF = (0x2D, 0x2A, 0x27)

TEXT = {
    'en': {
        'name': 'Edner records 6',
        'line': 'Beats, songs, mixing and export',
        'tags': 'WINDOWS  ·  ANDROID  ·  ENGLISH / PERSIAN',
    },
    'fa': {
        'name': 'Edner records 6',
        'line': 'بیت بسازید، آهنگ بنویسید، میکس کنید',
        'tags': 'ویندوز  ·  اندروید  ·  فارسی / English',
    },
}


def font(lang, weight, size):
    if lang == 'fa':
        name = {'regular': 'Estedad-Regular', 'medium': 'Estedad-Medium', 'bold': 'Estedad-Bold'}[weight]
        return ImageFont.truetype(os.path.join(FONTS, 'estedad', name + '.ttf'), size, layout_engine=ImageFont.Layout.RAQM)
    name = {'regular': 'IBMPlexSansCondensed-Regular', 'medium': 'IBMPlexSansCondensed-Medium',
            'bold': 'IBMPlexSansCondensed-SemiBold'}[weight]
    return ImageFont.truetype(os.path.join(FONTS, 'plex_condensed', name + '.ttf'), size, layout_engine=ImageFont.Layout.RAQM)


def master():
    im = Image.open(os.path.join(ROOT, 'assets', 'branding', 'logo_master.png')).convert('RGBA')
    im = im.crop(im.getchannel('A').getbbox())
    side = max(im.size)
    sq = Image.new('RGBA', (side, side), (0, 0, 0, 0))
    sq.paste(im, ((side - im.width) // 2, (side - im.height) // 2))
    return sq


def mark(logo, size):
    return logo.resize((size, size), Image.LANCZOS)


def square(logo, size, fill):
    canvas = Image.new('RGBA', (size, size), BG + (255,))
    m = round(size * fill)
    canvas.alpha_composite(mark(logo, m), ((size - m) // 2, (size - m) // 2))
    return canvas.convert('RGB')


def leds(draw, x, y, count, lit, w, h, gap):
    for i in range(count):
        draw.rectangle([x + i * (w + gap), y, x + i * (w + gap) + w - 1, y + h - 1], fill=ACCENT if i < lit else LED_OFF)


def save(img, *parts):
    path = os.path.join(OUT, *parts)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    img.save(path, optimize=True)
    print('wrote', os.path.relpath(path, ROOT), img.size)


def text_width(draw, text, f, direction):
    return draw.textlength(text, font=f, direction=direction)


def feature_graphic(logo, lang):
    w, h = 1024, 500
    img = Image.new('RGB', (w, h), BG)
    d = ImageDraw.Draw(img)
    rtl = lang == 'fa'
    direction = 'rtl' if rtl else 'ltr'
    t = TEXT[lang]
    # A panel with a hairline, like the app's own.
    d.rectangle([24, 24, w - 25, h - 25], fill=SURFACE, outline=HAIRLINE)
    m = 300
    lx = w - 64 - m if rtl else 64
    img.paste(mark(logo, m), (lx, (h - m) // 2), mark(logo, m))
    name_f = font('en', 'bold', 68)
    line_f = font(lang, 'medium', 30 if rtl else 32)
    tag_f = font(lang, 'regular', 18 if rtl else 19)
    if rtl:
        right = lx - 48
        d.text((right, 150), t['name'], font=name_f, fill=TEXT1, anchor='ra')
        d.rectangle([right - 64, 246, right, 249], fill=ACCENT)
        d.text((right, 272), t['line'], font=line_f, fill=TEXT1, anchor='ra', direction=direction)
        d.text((right, 330), t['tags'], font=tag_f, fill=TEXT2, anchor='ra', direction=direction)
        leds(d, right - 22 * 12 + 4, 380, 12, 8, 18, 8, 4)
    else:
        left = lx + m + 48
        d.text((left, 150), t['name'], font=name_f, fill=TEXT1)
        d.rectangle([left, 246, left + 64, 249], fill=ACCENT)
        d.text((left, 272), t['line'], font=line_f, fill=TEXT1)
        d.text((left, 330), t['tags'], font=tag_f, fill=TEXT2)
        leds(d, left, 380, 12, 8, 18, 8, 4)
    return img


def poster(logo, lang):
    w, h = 720, 1080
    img = Image.new('RGB', (w, h), BG)
    d = ImageDraw.Draw(img)
    rtl = lang == 'fa'
    t = TEXT[lang]
    d.rectangle([24, 24, w - 25, h - 25], fill=SURFACE, outline=HAIRLINE)
    m = 440
    img.paste(mark(logo, m), ((w - m) // 2, 170), mark(logo, m))
    d.text((w // 2, 690), t['name'], font=font('en', 'bold', 72), fill=TEXT1, anchor='ma')
    d.rectangle([w // 2 - 32, 790, w // 2 + 32, 793], fill=ACCENT)
    d.text((w // 2, 820), t['line'], font=font(lang, 'medium', 30), fill=TEXT1, anchor='ma',
           direction='rtl' if rtl else 'ltr')
    d.text((w // 2, 880), t['tags'], font=font(lang, 'regular', 19), fill=TEXT2, anchor='ma',
           direction='rtl' if rtl else 'ltr')
    leds(d, (w - (12 * 22 - 4)) // 2, 950, 12, 8, 18, 8, 4)
    return img


def main():
    logo = master()
    for size in (300, 150, 71):
        save(square(logo, size, 0.88), 'microsoft_store', f'store_logo_{size}x{size}.png')
    save(square(logo, 1080, 0.78), 'microsoft_store', 'box_art_1080x1080.png')
    # Google Play masks the corners itself; keep the mark inside the safe circle.
    save(square(logo, 512, 0.80), 'google_play', 'app_icon_512x512.png')
    for lang in ('en', 'fa'):
        save(feature_graphic(logo, lang), 'google_play', f'feature_graphic_1024x500_{lang}.png')
        save(poster(logo, lang), 'microsoft_store', f'poster_art_720x1080_{lang}.png')


if __name__ == '__main__':
    main()
