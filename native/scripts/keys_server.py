#!/usr/bin/env python3
"""A stand-in for the services that only a build with keys talks to: the catalogue of reciters, the kill
switch, the catalogue's version, PostHog and Sentry. The walks with keys on iOS and Android use it, so
that nothing reaches a real service.

Usage: keys_server.py [--port 8099] [--catalogue FILE] [--out DIR]

The app gets:
  API address        http://localhost:8099          (/v1/reciters?page=1&limit=200)
  API key            any text
  kill switch        http://localhost:8099/killswitch.json
  catalogue version  http://localhost:8099/version.json
  PostHog address    http://localhost:8099          (/batch/)
  Sentry DSN         http://walk@localhost:8099/1   (/api/1/envelope/)

A test steers it:
  GET    /_control   the state, and the reciters that the changed catalogue is about
  POST   /_control   changes the state, for example {"mode": "slow", "catalogue": "changed"}
  GET    /_log       {"catalogue": n, "killswitch": n, "version": n, "events": [...], "errors": [...],
                     "requests": [...]} since the last DELETE
  DELETE /_log       forgets them

The state:
  mode        "ok", "slow" (answers after 20 s), "error" (500), "garbage" (200, but no JSON) or
              "down" (closes the connection without an answer)
  telemetry   the same for PostHog and Sentry
  catalogue   "bundled" or "changed"
  backend     false throws the kill switch
  version     the version of the catalogue
"""

import argparse
import copy
import gzip
import json
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

MODES = ("ok", "slow", "error", "garbage", "down")
SLOW_SECONDS = 20
DEFAULT_STATE = {"mode": "ok", "telemetry": "ok", "catalogue": "bundled", "backend": True, "version": "1"}

NEW_ID = "00000000-0000-4000-8000-0000000000a1"
NEW_NAME = "Walk Newcomer"
RENAMED, RENAMED_TO = "Abdullah Basfer", "Basfer Renamed"
REMOVED = "Majed Al-Zamil"
TIMED = "Saud Al-Shuraim"


def named(reciters, name):
    return next(reciter for reciter in reciters if reciter["name"] == name)


def changed(bundled):
    """One reciter more, one renamed, one gone, and one whose recitation now has verse timings."""
    reciters = copy.deepcopy(bundled)
    newcomer = copy.deepcopy(named(reciters, RENAMED))
    newcomer.update(id=NEW_ID, name=NEW_NAME)
    for number, recitation in enumerate(newcomer["rewayat"]):
        recitation.update(id=f"00000000-0000-4000-8000-0000000000b{number}", reciter_id=NEW_ID)
    named(reciters, RENAMED)["name"] = RENAMED_TO
    for recitation in named(reciters, TIMED)["rewayat"]:
        recitation["has_timestamps"] = True
    return [reciter for reciter in reciters if reciter["name"] != REMOVED] + [newcomer]


class Server(ThreadingHTTPServer):
    daemon_threads = True

    def __init__(self, port, bundled, out):
        super().__init__(("127.0.0.1", port), Handler)
        self.catalogues = {"bundled": bundled, "changed": changed(bundled)}
        self.reciters = {
            "new": {"id": NEW_ID, "name": NEW_NAME},
            "renamed": {"id": named(bundled, RENAMED)["id"], "name": RENAMED_TO, "before": RENAMED},
            "removed": {"id": named(bundled, REMOVED)["id"], "name": REMOVED},
            "timed": {"id": named(bundled, TIMED)["id"], "name": TIMED},
        }
        self.state = dict(DEFAULT_STATE)
        self.lock = threading.Lock()
        self.out = out
        self.forget()

    def forget(self):
        self.log = {"catalogue": 0, "killswitch": 0, "version": 0, "events": [], "errors": [], "requests": []}

    def handle_error(self, request, client_address):
        # The app went away before the answer, as a slow server or a closed app makes it.
        if not isinstance(sys.exc_info()[1], ConnectionError):
            super().handle_error(request, client_address)


class Handler(BaseHTTPRequestHandler):
    server: Server

    def log_message(self, *_):
        pass

    def answer(self, status, content):
        body = content if isinstance(content, bytes) else json.dumps(content).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(body)

    def answer_in(self, mode, content):
        if mode == "down":
            self.close_connection = True
            return
        if mode == "slow":
            time.sleep(SLOW_SECONDS)
        if mode == "error":
            self.answer(500, {"error": "the walk asked for an error"})
        elif mode == "garbage":
            self.answer(200, b"<html>this is not the answer")
        else:
            self.answer(200, content)

    def read(self):
        length = int(self.headers.get("Content-Length") or 0)
        if self.headers.get("Transfer-Encoding", "").lower() == "chunked":
            body = b""
            while size := int(self.rfile.readline().split(b";")[0], 16):
                body += self.rfile.read(size)
                self.rfile.readline()
            self.rfile.readline()
        else:
            body = self.rfile.read(length)
        return gzip.decompress(body) if self.headers.get("Content-Encoding") == "gzip" else body

    def note(self, kind, items=None):
        """Counts a request, or keeps what it carried."""
        with self.server.lock:
            if items is None:
                self.server.log[kind] += 1
            else:
                self.server.log[kind] += items
            entry = {"at": round(time.time(), 1), "method": self.command, "path": self.path, "kind": kind}
            self.server.log["requests"].append(entry)
            if self.server.out:
                with open(self.server.out / "requests.jsonl", "a", encoding="utf-8") as file:
                    file.write(json.dumps(entry | ({} if items is None else {"items": items})) + "\n")

    def do_GET(self):
        url, server = urlparse(self.path), self.server
        with server.lock:
            state = dict(server.state)
        if url.path == "/_control":
            self.answer(200, state | {"reciters": server.reciters})
        elif url.path == "/_log":
            with server.lock:
                log = json.dumps(server.log).encode()
            self.answer(200, log)
        elif url.path == "/v1/reciters":
            self.note("catalogue")
            query = parse_qs(url.query)
            page, limit = (int(query.get(name, [default])[0]) for name, default in (("page", 1), ("limit", 200)))
            reciters = server.catalogues[state["catalogue"]]
            self.answer_in(state["mode"], {
                "data": reciters[(page - 1) * limit : page * limit],
                "meta": {"page": page, "limit": limit, "total": len(reciters), "total_pages": -(-len(reciters) // limit)},
            })
        elif url.path == "/killswitch.json":
            self.note("killswitch")
            self.answer_in(state["mode"], {"useBackendApi": state["backend"]})
        elif url.path == "/version.json":
            self.note("version")
            self.answer_in(state["mode"], {"version": state["version"]})
        else:
            self.answer(404, {"error": "unknown"})

    def do_POST(self):
        path, server, body = urlparse(self.path).path, self.server, self.read()
        if path == "/_control":
            wanted = json.loads(body)
            unknown = set(wanted) - set(DEFAULT_STATE)
            modes = {wanted.get("mode", "ok"), wanted.get("telemetry", "ok")}
            if unknown or modes - set(MODES) or wanted.get("catalogue", "bundled") not in server.catalogues:
                self.answer(400, {"error": f"not understood: {wanted}"})
                return
            with server.lock:
                server.state.update(wanted)
                state = dict(server.state)
            self.answer(200, state | {"reciters": server.reciters})
        elif path.rstrip("/") in ("/batch", "/capture", "/e", "/i/v0/e"):
            sent = json.loads(body)
            self.note("events", sent.get("batch") or [sent])
            self.answer_in(server.state["telemetry"], {"status": 1})
        elif path.startswith("/api/") and path.rstrip("/").endswith("/envelope"):
            # The head of the envelope, then a head and a body for each item, a line each.
            lines = [json.loads(line) for line in body.splitlines() if line.strip()]
            items = [{"type": head.get("type"), "body": item} for head, item in zip(lines[1::2], lines[2::2])]
            self.note("errors", items)
            self.answer_in(server.state["telemetry"], {"id": lines[0].get("event_id", "")})
        else:
            # Such as PostHog's question for feature flags.
            self.answer(200, {})

    def do_DELETE(self):
        if urlparse(self.path).path != "/_log":
            self.answer(404, {"error": "unknown"})
            return
        with self.server.lock:
            self.server.forget()
        self.answer(200, {})


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--port", type=int, default=8099)
    parser.add_argument(
        "--catalogue", type=Path, default=Path(__file__).resolve().parents[2] / "data" / "reciters-fallback.json"
    )
    parser.add_argument("--out", type=Path, help="keeps every request in requests.jsonl here")
    options = parser.parse_args()
    if options.out:
        options.out.mkdir(parents=True, exist_ok=True)
    server = Server(options.port, json.loads(options.catalogue.read_text(encoding="utf-8")), options.out)
    print(f"the services of the walk answer on http://localhost:{options.port}", flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()
