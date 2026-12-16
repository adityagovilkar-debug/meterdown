"""Serve export/web on this PC the way GitHub Pages does: every file gzipped (Content-Encoding: gzip) when the
browser asks for it. Plain `python -m http.server` sends files as they are, which hides problems with that.

    python _dev/serve_web.py [port]        then open http://localhost:8250
"""
import gzip
import http.server
import os
import sys

ROOT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "export", "web")
_packed = {}


class Handler(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *a, **k):
        super().__init__(*a, directory=ROOT, **k)

    def do_GET(self):
        path = self.translate_path(self.path)
        if os.path.isdir(path):
            path = os.path.join(path, "index.html")
        if "gzip" not in self.headers.get("Accept-Encoding", "") or not os.path.isfile(path):
            return super().do_GET()
        key = (path, os.path.getmtime(path))
        if key not in _packed:
            with open(path, "rb") as f:
                _packed[key] = gzip.compress(f.read(), 6)
        body = _packed[key]
        self.send_response(200)
        self.send_header("Content-Type", self.guess_type(path))
        self.send_header("Content-Encoding", "gzip")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-cache")
        self.end_headers()
        self.wfile.write(body)


Handler.extensions_map.update({".wasm": "application/wasm", ".js": "application/javascript", ".pck": "application/octet-stream"})

if __name__ == "__main__":
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8250
    http.server.ThreadingHTTPServer(("127.0.0.1", port), Handler).serve_forever()
