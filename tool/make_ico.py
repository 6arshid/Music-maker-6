"""Packs assets/branding/icon_*.png (rendered from the Logo6 painter by
test/golden/design_golden_test.dart) into windows/runner/resources/app_icon.ico.
PNG-compressed ICO entries; no third-party modules needed.
Run: python tool/make_ico.py
"""
import os
import struct

ROOT = os.path.join(os.path.dirname(__file__), '..')
SIZES = [16, 24, 32, 48, 64, 128, 256]

def main():
    images = []
    for s in SIZES:
        with open(os.path.join(ROOT, 'assets', 'branding', f'icon_{s}.png'), 'rb') as f:
            images.append((s, f.read()))
    header = struct.pack('<HHH', 0, 1, len(images))
    offset = 6 + 16 * len(images)
    entries, blobs = b'', b''
    for s, data in images:
        dim = 0 if s >= 256 else s
        entries += struct.pack('<BBBBHHII', dim, dim, 0, 0, 1, 32, len(data), offset)
        blobs += data
        offset += len(data)
    out = os.path.join(ROOT, 'windows', 'runner', 'resources', 'app_icon.ico')
    with open(out, 'wb') as f:
        f.write(header + entries + blobs)
    print('wrote', out, len(images), 'sizes')

if __name__ == '__main__':
    main()
