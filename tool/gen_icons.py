"""Generates the Edner records 6 icon set.

Rules: 20x20 grid, 1.5 px stroke, butt caps, miter joins, content inside
3..17. Filled glyphs (transport) use fill instead of stroke. Colour is
applied at runtime, so everything is drawn in black here.

Writes the SVG files (assets/icons/, the drawings to look at and reuse)
and lib/design/icons.g.dart, the same shapes as plain numbers: that is what
the app draws. Going through an SVG library cost ten times as much for
every icon in view, in every frame.
Run: python tool/gen_icons.py
"""
import math
import os
import re
import xml.etree.ElementTree as ET

HEAD = ('<svg xmlns="http://www.w3.org/2000/svg" width="20" height="20" viewBox="0 0 20 20" '
        'fill="none" stroke="#000" stroke-width="1.5" stroke-linecap="butt" stroke-linejoin="miter">')
F = 'fill="#000" stroke="none"'

ICONS = {
    # transport
    'play': f'<path {F} d="M6 4.25v11.5L15.5 10z"/>',
    'pause': f'<path {F} d="M5.5 4.5h3v11h-3zM11.5 4.5h3v11h-3z"/>',
    'stop': f'<path {F} d="M5 5h10v10H5z"/>',
    'record': f'<circle {F} cx="10" cy="10" r="5.25"/>',
    'loop': '<path d="M4.25 9.5V6.25h10.5"/><path d="M12.25 3.75l2.5 2.5-2.5 2.5"/>'
            '<path d="M15.75 10.5v3.25H5.25"/><path d="M7.75 16.25l-2.5-2.5 2.5-2.5"/>',
    'metronome': '<path d="M7.75 3.25h4.5l3.25 13.5h-11z"/><path d="M10 13.25l4-7.5"/><path d="M5.5 12.75h9"/>',
    'tap': '<circle cx="10" cy="12" r="1.75"/><path d="M5.75 12a4.25 4.25 0 0 1 8.5 0"/>'
           '<path d="M3 12a7 7 0 0 1 14 0"/>',
    'count_in': f'<path {F} d="M3.5 13h2v3.5h-2zM7.25 10.5h2v6h-2zM11 8h2v8.5h-2zM14.75 5h2v11.5h-2z"/>',
    'pattern': '<path d="M3.75 3.75h5v5h-5z"/><path ' + F + ' d="M11.25 3h5.75v5.75h-5.75z"/>'
               '<path ' + F + ' d="M3 11.25h5.75v5.75H3z"/><path d="M11.25 11.25h5v5h-5z"/>',
    'song': '<path d="M3.75 4.25h7v3h-7zM9.25 8.5h7v3h-7zM3.75 12.75h4.5v3h-4.5zM11.75 12.75h4.5v3h-4.5z"/>',
    # panels
    'channel_rack': '<path d="M3 5h3M3 10h3M3 15h3"/>'
                    f'<path {F} d="M8 3.75h2.5v2.5H8zM14.5 3.75H17v2.5h-2.5zM11.25 8.75h2.5v2.5h-2.5zM8 13.75h2.5v2.5H8zM14.5 13.75H17v2.5h-2.5z"/>',
    'piano_roll': '<path d="M3.25 3.25h4v13.5h-4z"/><path d="M3.25 7.75h2.25M3.25 12.25h2.25"/>'
                  f'<path {F} d="M9 4.5h4.5v2H9zM12 9h5v2h-5zM9.5 13.5h3.5v2H9.5z"/>',
    'playlist': '<path d="M3 3.25h14M3 16.75h14"/><path d="M3 7.25h6.5v2.5H3zM8 11h9v2.5H8z"/>'
                '<path d="M12.5 7.25H17v2.5h-4.5z"/>',
    'mixer': '<path d="M5 3v14M10 3v14M15 3v14"/>'
             f'<path {F} d="M3 10.5h4v2.5H3zM8 5.5h4V8H8zM13 12.5h4V15h-4z"/>',
    'browser': '<path d="M3.25 3.25h13.5v13.5H3.25z"/><path d="M8 3.25v13.5"/><path d="M10.5 6.5h4M10.5 9.5h4M10.5 12.5h2.5"/>',
    'folder': '<path d="M2.75 5.25h5l1.5 1.75h8v8.75H2.75z"/>',
    'folder_open': '<path d="M2.75 15.75V5.25h5l1.5 1.75h6.5v2.25"/><path d="M2.75 15.75l2.5-6.5h12.5l-2.5 6.5z"/>',
    'file_audio': '<path d="M4.75 2.75h7l3.5 3.5v11h-10.5z"/><path d="M11.75 2.75v3.5h3.5"/>'
                  '<path d="M7 12.5v1.5M9 10v6.5M11 11.5v3.5M13 12v2.5"/>',
    'automation': '<path d="M2.75 14.5l4-6.5 3.5 4 4-7.5 3 4"/>'
                  f'<path {F} d="M5.75 7h2v2h-2zM13.25 4h2v2h-2z"/><path d="M2.75 17.25h14.5"/>',
    'plugin': '<path d="M5.25 8.25h9.5v3.5a4.75 4.75 0 0 1-9.5 0z"/><path d="M7.75 3v5.25M12.25 3v5.25"/><path d="M10 16.5v1.25"/>',
    'mic': '<path d="M7.75 3.25h4.5v7.5h-4.5z"/><path d="M5 9.5a5 5 0 0 0 10 0"/><path d="M10 14.5v2.75M7 17.25h6"/>',
    'narrator': '<path d="M3.25 16.75v-2.5a3.75 3.75 0 0 1 3.75-3.75h1.5a3.75 3.75 0 0 1 3.75 3.75v2.5"/>'
                '<circle cx="7.75" cy="6" r="2.75"/><path d="M14 4.5c1 1 1 3 0 4M16.25 2.75c2 2 2 5.5 0 7.5"/>',
    'assistant': '<path d="M3.25 3.25h13.5v10.5h-6.25l-3.75 3v-3h-3.5z"/><path d="M9.25 10.25V6l3.5-.75v4"/>'
                 '<circle cx="8" cy="10.25" r="1.25"/><circle cx="11.5" cy="9.25" r="1.25"/>',
    'sync': '<path d="M3.5 8.25h11"/><path d="M11.75 5.25l3 3"/><path d="M16.5 11.75h-11"/><path d="M8.25 14.75l-3-3"/>',
    'phone': '<path d="M5.75 2.75h8.5v14.5h-8.5z"/><path d="M8.75 14.5h2.5"/>',
    'computer': '<path d="M2.75 3.75h14.5v9.5H2.75z"/><path d="M10 13.25v3M6.25 16.25h7.5"/>',
    'qr': '<path d="M3.75 3.75h4.5v4.5h-4.5zM11.75 3.75h4.5v4.5h-4.5zM3.75 11.75h4.5v4.5h-4.5z"/>'
          f'<path {F} d="M11 11h2.25v2.25H11zM14.75 11H17v2.25h-2.25zM12.75 14.75H15V17h-2.25z"/>',
    'waveform': '<path d="M2.5 10h1.75M5.5 7v6M8 4v12M10.5 6.5v7M13 8.25v3.5M15.5 5.5v9M17.5 10h.5"/>',
    'knob': '<circle cx="10" cy="10" r="6.25"/><path d="M10 10l3.5-3.5"/><path d="M4 16l1-1M16 16l-1-1"/>',
    # file / edit
    'new_file': '<path d="M4.75 2.75h7l3.5 3.5v11h-10.5z"/><path d="M11.75 2.75v3.5h3.5"/><path d="M10 9v6M7 12h6"/>',
    'document': '<path d="M4.75 2.75h7l3.5 3.5v11h-10.5z"/><path d="M11.75 2.75v3.5h3.5"/><path d="M7.5 10.25h5M7.5 13.25h5"/>',
    'open': '<path d="M2.75 15.75V5.25h5l1.5 1.75h6.5v2.25"/><path d="M2.75 15.75l2.5-6.5h12.5l-2.5 6.5z"/>',
    'save': '<path d="M3.25 3.25h11l2.5 2.5v11H3.25z"/><path d="M6.25 3.25v4h6.5v-4"/><path d="M6.25 16.75v-5h7.5v5"/>',
    'export': '<path d="M8.5 4.25H3.25v12.5h13.5V11.5"/><path d="M9.5 10.5L16.75 3.25"/><path d="M11.75 3.25h5v5"/>',
    'import': '<path d="M8.5 4.25H3.25v12.5h13.5V11.5"/><path d="M16.75 3.25L9.5 10.5"/><path d="M9.5 5.5v5h5"/>',
    'undo': '<path d="M6.75 4L3.5 7.25l3.25 3.25"/><path d="M3.5 7.25h8.25a4.75 4.75 0 0 1 0 9.5H7"/>',
    'redo': '<path d="M13.25 4l3.25 3.25-3.25 3.25"/><path d="M16.5 7.25H8.25a4.75 4.75 0 0 0 0 9.5H13"/>',
    'regenerate': '<path d="M15.75 10A5.75 5.75 0 1 1 14.07 5.93"/><path d="M14.07 2.43v3.5h-3.5"/>',
    'settings': '<path d="M3 5.5h14M3 10h14M3 14.5h14"/>'
                f'<path {F} d="M5.5 3.75h2.5v3.5H5.5zM11.5 8.25H14v3.5h-2.5zM8 12.75h2.5v3.5H8z"/>',
    'info': '<circle cx="10" cy="10" r="7"/><path d="M10 9v5"/><path ' + F + ' d="M9.1 5.6h1.8v1.8H9.1z"/>',
    'search': '<circle cx="8.5" cy="8.5" r="4.75"/><path d="M12 12l4.75 4.75"/>',
    'star': '<path d="M10 3l2.1 4.6 5 .55-3.75 3.4 1.05 4.95L10 14l-4.4 2.5 1.05-4.95L2.9 8.15l5-.55z"/>',
    'star_filled': f'<path {F} d="M10 2.2l2.6 5.5 6 .7-4.45 4.1 1.25 5.9L10 15.4l-5.4 3 1.25-5.9L1.4 8.4l6-.7z"/>',
    # window / panel
    'close': '<path d="M5 5l10 10M15 5L5 15"/>',
    'maximize': '<path d="M3.75 3.75h12.5v12.5H3.75z"/><path d="M3.75 6.75h12.5"/>',
    'restore': '<path d="M3.75 7.25h9v9h-9z"/><path d="M7.25 7.25v-3.5h9v9h-3.5"/>',
    'float': '<path d="M3.25 6.25h10.5v10.5H3.25z"/><path d="M6.25 3.25h10.5v10.5"/>',
    'dock': '<path d="M3.25 3.25h13.5v13.5H3.25z"/><path d="M3.25 12.25h13.5"/><path d="M10 5.25v4.5M7.75 7.5L10 9.75l2.25-2.25"/>',
    'chevron_down': '<path d="M5 7.75l5 5 5-5"/>',
    'chevron_up': '<path d="M5 12.25l5-5 5 5"/>',
    'chevron_right': '<path d="M7.75 5l5 5-5 5"/>',
    'chevron_left': '<path d="M12.25 5l-5 5 5 5"/>',
    'plus': '<path d="M10 4v12M4 10h12"/>',
    'minus': '<path d="M4 10h12"/>',
    'grip': f'<path {F} d="M7 4h2v2H7zM11 4h2v2h-2zM7 9h2v2H7zM11 9h2v2h-2zM7 14h2v2H7zM11 14h2v2h-2z"/>',
    'check': '<path d="M4 10.5l4 4 8-9"/>',
    'more': '<path d="M4.25 10h1.5M9.25 10h1.5M14.25 10h1.5"/>',
    # mixer / editing tools
    'mute': '<path d="M3 7.5h3l4-3.5v12l-4-3.5H3z"/><path d="M12.5 7.5l5 5M17.5 7.5l-5 5"/>',
    'speaker': '<path d="M3 7.5h3l4-3.5v12l-4-3.5H3z"/><path d="M13 7.5c1.25 1.25 1.25 3.75 0 5M15.25 5.25c2.5 2.5 2.5 7 0 9.5"/>',
    'solo': '<circle cx="10" cy="10" r="6.75"/><circle ' + F + ' cx="10" cy="10" r="2.5"/>',
    'headphones': '<path d="M3.75 13v-2.25a6.25 6.25 0 0 1 12.5 0V13"/><path d="M3.75 11.5h3v5h-3zM13.25 11.5h3v5h-3z"/>',
    'snap': '<path d="M4.25 3.25v7.25a5.75 5.75 0 0 0 11.5 0V3.25h-3.5v7.25a2.25 2.25 0 0 1-4.5 0V3.25z"/><path d="M4.25 6.5h3.5M12.25 6.5h3.5"/>',
    'pencil': '<path d="M12.75 3.5l3.75 3.75-9 9H3.75v-3.75z"/><path d="M10.5 5.75l3.75 3.75"/>',
    'eraser': '<path d="M11.5 3.5l5 5-7.5 7.5h-3.5l-2.5-2.5z"/><path d="M7.5 7.5l5 5"/><path d="M9 16h8"/>',
    'select': '<path d="M3.75 3.75h3M9 3.75h2M13.25 3.75h3v3M16.25 9v2M3.75 6.75v3M3.75 12v4.25h3M9 16.25h1.5"/>'
              f'<path {F} d="M11 11l6 2.25-2.5 1.25L13.25 17z"/>',
    'scissors': '<circle cx="5.5" cy="14" r="2.25"/><circle cx="14.5" cy="14" r="2.25"/><path d="M7.25 12.5L14 3M12.75 12.5L6 3"/>',
    'zoom_in': '<circle cx="8.5" cy="8.5" r="4.75"/><path d="M12 12l4.75 4.75M8.5 6.5v4M6.5 8.5h4"/>',
    'zoom_out': '<circle cx="8.5" cy="8.5" r="4.75"/><path d="M12 12l4.75 4.75M6.5 8.5h4"/>',
    'fit': '<path d="M3.25 4v12M16.75 4v12"/><path d="M5.5 10h9"/><path d="M8 7.25L5.25 10 8 12.75M12 7.25L14.75 10 12 12.75"/>',
    # mixer routing / effects
    'power': '<path d="M10 3v6.75"/><path d="M6.25 5.75a6 6 0 1 0 7.5 0"/>',
    'polarity': '<circle cx="10" cy="10" r="5.25"/><path d="M15.75 4.25L4.25 15.75"/>',
    'route': '<path d="M3 10h9.5"/><path d="M9.5 6.75L12.75 10 9.5 13.25"/><path d="M16.25 4v12"/>',
    'sidechain': '<circle cx="6.5" cy="10" r="3.25"/><path d="M9.75 10h7.25M14.25 10v3M17 10v2.25"/>',
    # appearance / system
    'sun': '<circle cx="10" cy="10" r="3.25"/><path d="M10 2.5v2M10 15.5v2M2.5 10h2M15.5 10h2M4.7 4.7l1.4 1.4M13.9 13.9l1.4 1.4M4.7 15.3l1.4-1.4M13.9 6.1l1.4-1.4"/>',
    'moon': '<path d="M15.75 12.5A6.5 6.5 0 0 1 7.5 4.25a6.5 6.5 0 1 0 8.25 8.25z"/>',
    'language': '<circle cx="10" cy="10" r="7"/><path d="M3 10h14"/><path d="M10 3c-2.25 2-2.25 12 0 14M10 3c2.25 2 2.25 12 0 14"/>',
    'cpu': '<path d="M5.25 5.25h9.5v9.5h-9.5z"/><path d="M8 8h4v4H8z"/><path d="M8 2.5v2.75M12 2.5v2.75M8 14.75v2.75M12 14.75v2.75M2.5 8h2.75M2.5 12h2.75M14.75 8h2.75M14.75 12h2.75"/>',
    'memory': '<path d="M2.75 6.25h14.5v7.5H2.75z"/><path d="M5.5 13.75v2.5M8.5 13.75v2.5M11.5 13.75v2.5M14.5 13.75v2.5"/><path d="M5.25 8.75h2.25v2.5H5.25zM9 8.75h2.25v2.5H9zM12.75 8.75H15v2.5h-2.25z"/>',
    'keyboard': '<path d="M2.75 5.25h14.5v9.5H2.75z"/><path d="M6.75 12.25h6.5"/>'
                f'<path {F} d="M5 7.25h1.5v1.5H5zM7.85 7.25h1.5v1.5h-1.5zM10.7 7.25h1.5v1.5h-1.5zM13.5 7.25H15v1.5h-1.5z"/>',
}

# How far the handles of a curve reach that stands for a quarter circle.
KAPPA = 4 / 3 * math.tan(math.pi / 8)

# What the numbers in icons.g.dart begin with, each followed by its points.
MOVE, LINE, CURVE, CLOSE = 0, 1, 2, 3


def arc(x0, y0, rx, ry, turn, large, sweep, x1, y1):
    """An SVG arc as curves of at most a quarter turn (SVG 1.1, F.6.5)."""
    if (x0, y0) == (x1, y1):
        return []
    phi = math.radians(turn)
    c, s = math.cos(phi), math.sin(phi)
    dx, dy = (x0 - x1) / 2, (y0 - y1) / 2
    px, py = c * dx + s * dy, -s * dx + c * dy
    grow = (px / rx) ** 2 + (py / ry) ** 2
    if grow > 1:
        rx, ry = rx * math.sqrt(grow), ry * math.sqrt(grow)
    top = (rx * ry) ** 2 - (rx * py) ** 2 - (ry * px) ** 2
    k = math.sqrt(max(0, top / ((rx * py) ** 2 + (ry * px) ** 2))) * (-1 if large == sweep else 1)
    qx, qy = k * rx * py / ry, -k * ry * px / rx
    cx, cy = c * qx - s * qy + (x0 + x1) / 2, s * qx + c * qy + (y0 + y1) / 2
    start = math.atan2((py - qy) / ry, (px - qx) / rx)
    span = math.atan2((-py - qy) / ry, (-px - qx) / rx) - start
    if sweep and span < 0:
        span += 2 * math.pi
    if not sweep and span > 0:
        span -= 2 * math.pi
    n = max(1, math.ceil(abs(span) / (math.pi / 2) - 1e-9))
    step = span / n
    h = 4 / 3 * math.tan(step / 4)

    def at(x, y):
        return c * rx * x - s * ry * y + cx, s * rx * x + c * ry * y + cy

    out = []
    for i in range(n):
        u, v = start + i * step, start + (i + 1) * step
        out.append((CURVE, *at(math.cos(u) - h * math.sin(u), math.sin(u) + h * math.cos(u)),
                    *at(math.cos(v) + h * math.sin(v), math.sin(v) - h * math.cos(v)), *at(math.cos(v), math.sin(v))))
    return out


def shapes(d):
    """The path [d] as moves, lines, curves and closings in absolute numbers."""
    parts = re.findall(r'[A-Za-z]|[-+]?(?:\d+\.?\d*|\.\d+)', d)
    out = []
    x = y = sx = sy = 0.0
    last = None  # the second handle of the curve before, for S and s
    cmd = None
    i = 0

    def take(n):
        nonlocal i
        got = [float(v) for v in parts[i:i + n]]
        assert len(got) == n, d
        i += n
        return got

    while i < len(parts):
        if parts[i].isalpha():
            cmd = parts[i]
            i += 1
        rel = cmd.islower()
        ox, oy = (x, y) if rel else (0.0, 0.0)
        kind = cmd.upper()
        handle = None
        if kind == 'M':
            x, y = (a + b for a, b in zip(take(2), (ox, oy)))
            sx, sy = x, y
            out.append((MOVE, x, y))
            cmd = 'l' if rel else 'L'
        elif kind == 'L':
            x, y = (a + b for a, b in zip(take(2), (ox, oy)))
            out.append((LINE, x, y))
        elif kind == 'H':
            x = take(1)[0] + ox
            out.append((LINE, x, y))
        elif kind == 'V':
            y = take(1)[0] + oy
            out.append((LINE, x, y))
        elif kind in 'CS':
            if kind == 'C':
                ax, ay = (a + b for a, b in zip(take(2), (ox, oy)))
            else:
                ax, ay = (2 * x - last[0], 2 * y - last[1]) if last else (x, y)
            bx, by, ex, ey = (a + b for a, b in zip(take(4), (ox, oy, ox, oy)))
            out.append((CURVE, ax, ay, bx, by, ex, ey))
            x, y, handle = ex, ey, (bx, by)
        elif kind == 'A':
            rx, ry, turn, large, sweep, ex, ey = take(7)
            ex, ey = ex + ox, ey + oy
            out += arc(x, y, rx, ry, turn, large != 0, sweep != 0, ex, ey)
            x, y = ex, ey
        elif kind == 'Z':
            out.append((CLOSE,))
            x, y = sx, sy
        else:
            raise ValueError(f'{cmd} in {d}')
        last = handle
    return out


def circle(cx, cy, r):
    k = r * KAPPA
    return [(MOVE, cx + r, cy),
            (CURVE, cx + r, cy + k, cx + k, cy + r, cx, cy + r),
            (CURVE, cx - k, cy + r, cx - r, cy + k, cx - r, cy),
            (CURVE, cx - r, cy - k, cx - k, cy - r, cx, cy - r),
            (CURVE, cx + k, cy - r, cx + r, cy - k, cx + r, cy),
            (CLOSE,)]


def drawn(svg):
    """What an icon is made of: (filled shapes, stroked shapes)."""
    fill, stroke = [], []
    for e in ET.fromstring(svg):
        tag = e.tag.split('}')[1]
        if tag == 'path':
            s = shapes(e.get('d'))
        elif tag == 'circle':
            s = circle(*(float(e.get(k)) for k in ('cx', 'cy', 'r')))
        else:
            raise ValueError(tag)
        (fill if e.get('fill') else stroke).extend(s)
    return fill, stroke


def numbers(parts):
    # "+ 0.0" makes 0 of -0.
    return '[' + ', '.join(f'{round(v, 3) + 0.0:g}' for p in parts for v in p) + ']'


def main():
    root = os.path.join(os.path.dirname(__file__), '..')
    out = os.path.join(root, 'assets', 'icons')
    os.makedirs(out, exist_ok=True)
    for name in os.listdir(out):
        if name.endswith('.svg'):
            os.remove(os.path.join(out, name))
    for name, body in ICONS.items():
        with open(os.path.join(out, name + '.svg'), 'w', encoding='utf-8', newline='\n') as f:
            f.write(HEAD + body + '</svg>\n')

    def camel(n):
        p = n.split('_')
        return p[0] + ''.join(x.capitalize() for x in p[1:])

    with open(os.path.join(root, 'lib', 'design', 'icons.g.dart'), 'w', encoding='utf-8', newline='\n') as f:
        f.write('// GENERATED by tool/gen_icons.py. Do not edit.\n// dart format off\n\n')
        f.write('/// The Edner records 6 icon set on its 20 px grid (drawings: assets/icons/*.svg).\n')
        f.write('///\n')
        f.write('/// [fill] and [stroke] are shapes in plain numbers: $MOVE and a point,\n'
                '/// $LINE and a point, $CURVE and three points, or $CLOSE to close the outline.\n'
                .replace('$MOVE', str(MOVE)).replace('$LINE', str(LINE))
                .replace('$CURVE', str(CURVE)).replace('$CLOSE', str(CLOSE)))
        f.write('enum Mm6Icons {\n')
        for n, body in ICONS.items():
            fill, stroke = drawn(HEAD + body + '</svg>')
            parts = ([f'fill: {numbers(fill)}'] if fill else []) + ([f'stroke: {numbers(stroke)}'] if stroke else [])
            f.write(f"  {camel(n)}('{n}', {', '.join(parts)}),\n")
        f.write(';\n\n')
        f.write('  const Mm6Icons(this.file, {this.fill = const [], this.stroke = const []});\n\n')
        f.write('  /// The name of the drawing.\n  final String file;\n')
        f.write('  final List<double> fill;\n  final List<double> stroke;\n}\n')
    print(len(ICONS), 'icons')


if __name__ == '__main__':
    main()
