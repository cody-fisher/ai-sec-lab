#!/usr/bin/env python3
"""Lab 4 web server (Python stdlib only).

Any path: 200 with the instance name, Region and what arrived (Host, path, the
proxy headers). Never echoes the CloudFront secret header, so a viewer can't
read it through CloudFront.

/slow: streams one "." every 5 s for 60 s, then a "done" line. Used for the
ALB draining test (curl -N). Each request is logged to the journal:
    journalctl -u lab4-web -f
"""

import os
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

NAME = os.environ.get("LAB_NAME", "unknown")
REGION = os.environ.get("LAB_REGION", "unknown")
PORT = int(os.environ.get("LAB_PORT", "80"))

SLOW_SECONDS = 60
SLOW_STEP = 5


class Handler(BaseHTTPRequestHandler):
    server_version = "lab4-web"
    sys_version = ""

    def do_GET(self):  # noqa: N802 (http.server naming)
        if self.path.split("?", 1)[0] == "/slow":
            self._slow()
        else:
            self._echo()

    def do_HEAD(self):  # noqa: N802
        self._echo(head=True)

    def _echo(self, head=False):
        h = self.headers
        body = (
            f"instance={NAME} region={REGION}\n"
            f"host={h.get('Host', '-')}\n"
            f"path={self.path}\n"
            f"x-forwarded-for={h.get('X-Forwarded-For', '-')}\n"
            f"x-forwarded-proto={h.get('X-Forwarded-Proto', '-')}\n"
            f"via={h.get('Via', '-')}\n"
            f"x-amz-cf-id={'present' if h.get('X-Amz-Cf-Id') else '-'}\n"
        ).encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/plain; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Lab-Instance", NAME)
        self.end_headers()
        if not head:
            self.wfile.write(body)

    def _slow(self):
        # HTTP/1.0 style: no Content-Length, the body ends when the connection
        # closes. Each dot is flushed so curl -N shows progress.
        peer = self.headers.get("X-Forwarded-For", self.client_address[0])
        self.log_message("slow start from %s", peer)
        self.send_response(200)
        self.send_header("Content-Type", "text/plain; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Lab-Instance", NAME)
        self.end_headers()
        start = time.monotonic()
        try:
            self.wfile.write(f"slow from {NAME}: ".encode())
            self.wfile.flush()
            for _ in range(SLOW_SECONDS // SLOW_STEP):
                time.sleep(SLOW_STEP)
                self.wfile.write(b".")
                self.wfile.flush()
            self.wfile.write(f"\ndone after {SLOW_SECONDS}s from {NAME}\n".encode())
            self.wfile.flush()
            self.log_message("slow done after %.0fs", time.monotonic() - start)
        except (BrokenPipeError, ConnectionResetError):
            self.log_message("slow cut off after %.0fs (connection closed)", time.monotonic() - start)
        self.close_connection = True


def main():
    ThreadingHTTPServer.daemon_threads = True
    server = ThreadingHTTPServer(("", PORT), Handler)
    print(f"lab4-web {NAME} ({REGION}) listening on :{PORT}", flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()
