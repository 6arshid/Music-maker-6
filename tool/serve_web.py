"""Serves the web build on this computer, the way a real server should.

The engine shares memory between threads, which browsers only allow on a
"cross-origin isolated" page, so every response carries:

    Cross-Origin-Opener-Policy: same-origin
    Cross-Origin-Embedder-Policy: require-corp

Run after tool/build_web.ps1:

    python tool/serve_web.py            # http://localhost:8606
    python tool/serve_web.py 9000 build/web

localhost counts as secure, so no certificate is needed here. Any other
address needs HTTPS.
"""
import http.server
import os
import sys

ROOT = os.path.normpath(os.path.join(os.path.dirname(__file__), '..'))


class Handler(http.server.SimpleHTTPRequestHandler):
    extensions_map = {
        **http.server.SimpleHTTPRequestHandler.extensions_map,
        '.wasm': 'application/wasm',
        '.js': 'text/javascript',
        '.mjs': 'text/javascript',
        '.json': 'application/json',
    }

    def end_headers(self):
        self.send_header('Cross-Origin-Opener-Policy', 'same-origin')
        self.send_header('Cross-Origin-Embedder-Policy', 'require-corp')
        self.send_header('Cross-Origin-Resource-Policy', 'same-origin')
        self.send_header('Cache-Control', 'no-cache')
        super().end_headers()

    def log_message(self, format, *args):
        pass


def main():
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8606
    folder = sys.argv[2] if len(sys.argv) > 2 else os.path.join(ROOT, 'build', 'web')
    os.chdir(folder)
    server = http.server.ThreadingHTTPServer(('127.0.0.1', port), Handler)
    print(f'Edner records 6 (web): http://localhost:{port}  ({folder})')
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == '__main__':
    main()
