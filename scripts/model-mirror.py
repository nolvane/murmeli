#!/usr/bin/env python3
"""A local stand-in for Hugging Face, for the first-start check of the release stage (#93, D-43).

Usage: model-mirror.py <source folder> <port file> <request log>

Serves the model folders in <source folder> the way FluidAudio downloads them, on 127.0.0.1 only:
  /api/models/<repo>/tree/<revision>[/<path>]   one directory level as JSON (path, type, exact size)
  /<repo>/resolve/<revision>/<file>             the file
The revision is ignored. Writes the port it listens on to <port file>, and every request to <request log> as
"<status> <path>" (a 404 names what was missing). Standard library only.
"""
import http.server
import json
import os
import shutil
import sys
import urllib.parse

# FluidAudio's repository → the model's folder in Murmeli's Models folder.
REPOS = {
    "FluidInference/parakeet-ultra-coreml": "parakeet-ultra",
    "FluidInference/parakeet-ctc-110m-coreml": "parakeet-ctc-110m-coreml",
}

source, port_file, log_file = sys.argv[1:4]


def log(status, path):
    with open(log_file, "a") as out:
        out.write(f"{status} {path}\n")


def inside(root, relative):
    """The path of `relative` under `root`, or None when it would leave it."""
    path = os.path.realpath(os.path.join(root, relative))
    return path if path == root or path.startswith(root + os.sep) else None


class Mirror(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def answer(self, status, body=b"", kind="application/json"):
        self.send_response(status)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if self.command == "GET":
            self.wfile.write(body)
        log(status, self.path)

    def route(self):
        path = urllib.parse.unquote(urllib.parse.urlparse(self.path).path)
        for repo, folder in REPOS.items():
            root = os.path.realpath(os.path.join(source, folder))
            tree = f"/api/models/{repo}/tree/"
            resolve = f"/{repo}/resolve/"
            if path.startswith(tree):
                rest = path[len(tree):].split("/", 1)
                return "tree", root, rest[1] if len(rest) > 1 else ""
            if path.startswith(resolve):
                rest = path[len(resolve):].split("/", 1)
                return "file", root, rest[1] if len(rest) > 1 else ""
        return None, None, None

    def do_GET(self):
        kind, root, relative = self.route()
        directory = inside(root, relative) if root else None
        if kind == "tree" and directory and os.path.isdir(directory):
            items = []
            # Hidden files (Finder's .DS_Store, FluidAudio's own marker) are local, never part of a model.
            for name in sorted(n for n in os.listdir(directory) if not n.startswith(".")):
                full = os.path.join(directory, name)
                item = os.path.join(relative, name) if relative else name
                if os.path.isdir(full):
                    items.append({"type": "directory", "path": item, "size": 0})
                else:
                    items.append({"type": "file", "path": item, "size": os.path.getsize(full)})
            return self.answer(200, json.dumps(items).encode())
        if kind == "file" and directory and os.path.isfile(directory):
            self.send_response(200)
            self.send_header("Content-Type", "application/octet-stream")
            self.send_header("Content-Length", str(os.path.getsize(directory)))
            self.end_headers()
            if self.command == "GET":
                with open(directory, "rb") as file:
                    shutil.copyfileobj(file, self.wfile, 1 << 20)
            return log(200, self.path)
        self.answer(404, b"[]")

    do_HEAD = do_GET


server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Mirror)
with open(port_file + ".tmp", "w") as out:
    out.write(str(server.server_address[1]))
os.replace(port_file + ".tmp", port_file)
server.serve_forever()
