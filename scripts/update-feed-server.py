"""The update check's feed (#97, D-43): serves one folder on 127.0.0.1 at a free port, never cached, and logs
"<status> <path>" per request. Usage: update-feed-server.py <folder> <port file> <log file>"""
import functools
import http.server
import sys

folder, port_file, log_file = sys.argv[1:4]


class Handler(http.server.SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header("Cache-Control", "no-store")
        super().end_headers()

    def log_request(self, code="-", size="-"):
        with open(log_file, "a") as log:
            log.write(f"{code} {self.path}\n")

    def log_message(self, *args):
        pass


server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(Handler, directory=folder))
with open(port_file, "w") as out:
    out.write(str(server.server_address[1]))
server.serve_forever()
