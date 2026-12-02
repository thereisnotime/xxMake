"""Tiny HTTP state backend for the xxMake unlock test (stdlib only).

Speaks the protocol of Terraform/OpenTofu's `http` backend, GitLab style:
GET/POST/DELETE on /state, LOCK/UNLOCK on /lock. State and lock live in
memory, so a holder that gets killed leaves a stale lock behind, which is
exactly what `make unlock` has to clear.

    python3 -I state_server.py PORT
"""

import json
import sys
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

STATE = {"body": None, "lock": None}
GUARD = threading.Lock()


class Handler(BaseHTTPRequestHandler):
    def _body(self):
        length = int(self.headers.get("Content-Length") or 0)
        return self.rfile.read(length) if length else b""

    def _reply(self, code, body=b"", ctype="application/json"):
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if body:
            self.wfile.write(body)

    def do_GET(self):
        if self.path.startswith("/state"):
            with GUARD:
                body = STATE["body"]
            return self._reply(200, body) if body else self._reply(204)
        if self.path.startswith("/lock"):
            with GUARD:
                lock = STATE["lock"]
            return self._reply(200, lock) if lock else self._reply(204)
        return self._reply(404)

    def do_POST(self):
        if not self.path.startswith("/state"):
            return self._reply(404)
        body = self._body()
        with GUARD:
            STATE["body"] = body
        return self._reply(200)

    def do_DELETE(self):
        if not self.path.startswith("/state"):
            return self._reply(404)
        with GUARD:
            STATE["body"] = None
        return self._reply(200)

    def do_LOCK(self):
        body = self._body()
        with GUARD:
            if STATE["lock"]:
                return self._reply(423, STATE["lock"])
            STATE["lock"] = body
        return self._reply(200)

    def do_UNLOCK(self):
        # A normal unlock sends the lock info; force-unlock from a new process
        # sends nothing (or only the ID), so accept both.
        body = self._body()
        with GUARD:
            held = STATE["lock"]
            if held and body:
                try:
                    want = json.loads(body).get("ID")
                    have = json.loads(held).get("ID")
                except ValueError:
                    want = have = None
                if want and have and want != have:
                    return self._reply(409, held)
            STATE["lock"] = None
        return self._reply(200)

    def log_message(self, fmt, *args):
        sys.stderr.write("state-server: " + fmt % args + "\n")


def main():
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8765
    server = ThreadingHTTPServer(("127.0.0.1", port), Handler)
    server.serve_forever()


if __name__ == "__main__":
    main()
