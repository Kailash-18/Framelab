"""Serve the host's rotating, S3-only STS session inside the storage namespace."""
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path


class Session(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path != "/credentials":
            self.send_error(404)
            return
        try:
            payload = Path("/session/current").read_bytes()
        except OSError:
            self.send_error(503)
            return
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)


if __name__ == "__main__":
    HTTPServer(("127.0.0.1", 9911), Session).serve_forever()
