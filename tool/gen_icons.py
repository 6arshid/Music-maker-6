"""Generates the Music Maker 6 icon set into assets/icons/.

Rules: 20x20 grid, 1.5 px stroke, butt caps, miter joins, content inside
3..17. Filled glyphs (transport) use fill instead of stroke. Colour is
applied at runtime with a srcIn filter, so everything is drawn in black.
Run: python tool/gen_icons.py
"""
import os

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
    'waveform': '<path d="M2.5 10h1.75M5.5 7v6M8 4v12M10.5 6.5v7M13 8.25v3.5M15.5 5.5v9M17.5 10h.5"/>',
    'knob': '<circle cx="10" cy="10" r="6.25"/><path d="M10 10l3.5-3.5"/><path d="M4 16l1-1M16 16l-1-1"/>',
    # file / edit
    'new_file': '<path d="M4.75 2.75h7l3.5 3.5v11h-10.5z"/><path d="M11.75 2.75v3.5h3.5"/><path d="M10 9v6M7 12h6"/>',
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
}

def main():
    out = os.path.join(os.path.dirname(__file__), '..', 'assets', 'icons')
    os.makedirs(out, exist_ok=True)
    for name in os.listdir(out):
        if name.endswith('.svg'):
            os.remove(os.path.join(out, name))
    for name, body in ICONS.items():
        with open(os.path.join(out, name + '.svg'), 'w', encoding='utf-8', newline='\n') as f:
            f.write(HEAD + body + '</svg>\n')
    # Dart enum kept in sync with the files.
    dart = os.path.join(os.path.dirname(__file__), '..', 'lib', 'design', 'icons.g.dart')
    os.makedirs(os.path.dirname(dart), exist_ok=True)
    def camel(n):
        p = n.split('_'); return p[0] + ''.join(x.capitalize() for x in p[1:])
    with open(dart, 'w', encoding='utf-8', newline='\n') as f:
        f.write('// GENERATED by tool/gen_icons.py. Do not edit.\n\n')
        f.write('/// The Music Maker 6 icon set (assets/icons/*.svg).\n')
        f.write('enum Mm6Icons {\n')
        for n in ICONS:
            f.write(f"  {camel(n)}('{n}'),\n")
        f.write(';\n\n  const Mm6Icons(this.file);\n  final String file;\n')
        f.write("  String get asset => 'assets/icons/$file.svg';\n}\n")
    print(len(ICONS), 'icons')

if __name__ == '__main__':
    main()
