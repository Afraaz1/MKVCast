"""Serves the smoke test page and video, with byte ranges, and logs what the app sent."""
import http.server, os, re

HERE = os.path.dirname(os.path.abspath(__file__))

class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def do_HEAD(self): self.serve(False)
    def do_GET(self): self.serve(True)

    def serve(self, body):
        name = self.path.split("?")[0].lstrip("/") or "index.html"
        if name not in ("index.html", "movie.mkv"):
            return self.reply(404, {}, b"", body)
        data = open(os.path.join(HERE, name), "rb").read()
        kind = "text/html" if name.endswith("html") else "video/x-matroska"
        headers = {"Content-Type": kind, "Accept-Ranges": "bytes", "Set-Cookie": "smoke=1; Path=/"}
        match = re.match(r"bytes=(\d+)-(\d*)", self.headers.get("Range", ""))
        if match:
            start, end = int(match[1]), min(int(match[2] or len(data) - 1), len(data) - 1)
            headers["Content-Range"] = f"bytes {start}-{end}/{len(data)}"
            return self.reply(206, headers, data[start:end + 1], body)
        self.reply(200, headers, data, body)

    def reply(self, status, headers, data, body):
        self.send_response(status)
        for key, value in headers.items(): self.send_header(key, value)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        if body:
            try: self.wfile.write(data)
            except OSError: pass

    def log_message(self, form, *args):
        print(form % args, "| referer:", self.headers.get("Referer"), "| cookie:", self.headers.get("Cookie"), flush=True)

http.server.ThreadingHTTPServer(("0.0.0.0", 8123), Handler).serve_forever()
