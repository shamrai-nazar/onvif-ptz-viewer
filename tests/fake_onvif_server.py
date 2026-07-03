#!/usr/bin/env python3
"""Мінімальний HTTP-сервер для тестів ptz_move.py: приймає POST і зберігає тіло."""
import http.server
import sys

capture_file = sys.argv[1]
port = int(sys.argv[2])


class Handler(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        length = int(self.headers.get("Content-Length", 0))
        body = self.rfile.read(length).decode("utf-8")
        with open(capture_file, "a") as f:
            f.write(body + "\n---\n")
        self.send_response(200)
        self.end_headers()
        self.wfile.write(b"<ok/>")

    def log_message(self, format, *args):
        pass


http.server.HTTPServer(("127.0.0.1", port), Handler).serve_forever()
