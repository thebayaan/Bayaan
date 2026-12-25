#!/usr/bin/env python3
# @ai-generated
"""The three servers a store build talks to, on this computer: the list of reciters, the crash reports (Sentry)
and the usage data (PostHog). native/ci/android-app builds an app that asks for them.

The address of the usage data is fixed in the app. The phone is told that this computer has it, and trusts a
certificate made here; the firewall refuses whatever would still leave for the real one. Needs `adb root`,
`openssl` and `sudo iptables`.

Not a script of its own.
"""

import copy
import json
import re
import ssl
import subprocess
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

from walk_android_phone import ROOT, adb, expect, shell

PORT = 8099
USAGE_HOST = "us.i.posthog.com"
USAGE_PORT = 8443
MISHARY = "b3bca7d8-b004-4511-b46e-f3527f6b1f67"
YASSER = "b5312425-cc6b-4e53-b862-5b389c5dea94"
YASER_BEFORE_THE_MERGE = "37761060-bd83-4b46-8fec-e71627eb0531"

# How the server of the reciters answers: same, changed, broken, garbage, slow, silent or off.
mode = "same"
reciters_asked = 0
events = []
reports = []


def reciters():
    rows = json.loads((ROOT / "data/reciters-fallback.json").read_text(encoding="utf-8"))
    for row in rows:
        for rewayah in row["rewayat"]:
            # native/ci/android-app marks one of them in the list the app brings along.
            rewayah.pop("has_timestamps", None)
    if mode != "changed":
        return rows

    def named(name):
        return next(r for r in rows if r["name"] == name)

    new = copy.deepcopy(named("Mishary Alafasi"))
    new.update(id="0f0f0f0f-0000-4000-8000-000000000001", name="Aaban Newcomer")
    for number, rewayah in enumerate(new["rewayat"]):
        rewayah.update(id=f"0f0f0f0f-0000-4000-8000-1{number:011d}", reciter_id=new["id"])
    named("Maher Al Meaqli")["name"] = "Maher Renamed"
    next(r for r in named("Mishary Alafasi")["rewayat"] if r["name"].startswith("Hafs"))["has_timestamps"] = True
    # As before the merge: two reciters who are one.
    twin = copy.deepcopy(named("Yasser Salamah"))
    twin.update(id=YASER_BEFORE_THE_MERGE, name="Yaser Salamah")
    for rewayah in twin["rewayat"]:
        rewayah["reciter_id"] = twin["id"]
    return [r for r in rows if r["name"] != "Nasser Alqatami"] + [new, twin]


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        global reciters_asked
        if self.path.startswith("/killswitch"):
            return self.answer(200, json.dumps({"useBackendApi": mode != "off"}))
        if not self.path.startswith("/v1/reciters"):
            return self.answer(404, "{}")
        reciters_asked += 1
        if self.headers.get("Authorization") != "Bearer walk":
            return self.answer(401, "{}")
        if mode == "silent":
            time.sleep(150)
            return None
        if mode == "slow":
            time.sleep(12)
        if mode == "broken":
            return self.answer(500, '{"error": "broken"}')
        if mode == "garbage":
            return self.answer(200, '<html>{"data": [{"id": 7, "rewayat": "none"')
        rows = reciters()
        page = int(re.search(r"page=(\d+)", self.path)[1])
        # Two pages, as the real server sends them.
        half = rows[:120] if page == 1 else rows[120:]
        return self.answer(200, json.dumps({"data": half, "meta": {"total_pages": 2, "page": page}}))

    def do_POST(self):
        body = self.rfile.read(int(self.headers.get("Content-Length") or 0)).decode("utf-8", "replace")
        if "/envelope" in self.path:
            reports.append({"auth": self.headers.get("X-Sentry-Auth", ""), "lines": [json.loads(l) for l in body.splitlines() if l]})
        elif self.path.startswith("/batch"):
            sent = json.loads(body)
            events.extend({**event, "api_key": sent.get("api_key")} for event in sent["batch"])
        self.answer(200, '{"status": 1}')

    def answer(self, status, body):
        body = body.encode()
        try:
            self.send_response(status)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        except OSError:
            pass

    def log_message(self, *_):
        pass


def run(*command):
    done = subprocess.run(command, capture_output=True, check=False)
    expect(done.returncode == 0, f"{command[0]}: {done.stderr.decode()[-300:]}")
    return done.stdout.decode()


def make_certificate(folder):
    """A certificate for the usage data's address, and the authority the phone is to trust."""
    run("openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "30", "-subj", "/CN=Walk", "-addext",
        "basicConstraints=critical,CA:TRUE", "-keyout", f"{folder}/ca.key", "-out", f"{folder}/ca.pem")
    run("openssl", "req", "-newkey", "rsa:2048", "-nodes", "-subj", f"/CN={USAGE_HOST}",
        "-keyout", f"{folder}/host.key", "-out", f"{folder}/host.csr")
    (folder / "names").write_text(f"subjectAltName=DNS:{USAGE_HOST}\n", encoding="utf-8")
    run("openssl", "x509", "-req", "-days", "30", "-in", f"{folder}/host.csr", "-CA", f"{folder}/ca.pem",
        "-CAkey", f"{folder}/ca.key", "-CAcreateserial", "-extfile", f"{folder}/names", "-out", f"{folder}/host.pem")
    return run("openssl", "x509", "-subject_hash_old", "-noout", "-in", f"{folder}/ca.pem").strip()


folder = Path(tempfile.mkdtemp(prefix="walk-server-"))
authority = ""


def start():
    """Starts the servers and leads the phone to them. Before the app is opened for the first time."""
    global authority
    run("sudo", "-n", "iptables", "-I", "OUTPUT", "-p", "tcp", "--dport", "443", "-m", "string", "--algo", "bm",
        "--string", USAGE_HOST, "-j", "REJECT", "--reject-with", "tcp-reset")
    authority = make_certificate(folder)
    plain = ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
    secret = ThreadingHTTPServer(("127.0.0.1", USAGE_PORT), Handler)
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(folder / "host.pem", folder / "host.key")
    secret.socket = context.wrap_socket(secret.socket, server_side=True)
    for server in (plain, secret):
        threading.Thread(target=server.serve_forever, daemon=True).start()
    connect()


def connect():
    """What the phone forgets when it is restarted."""
    adb("reverse", f"tcp:{PORT}", f"tcp:{PORT}")
    adb("reverse", "tcp:443", f"tcp:{USAGE_PORT}")
    trusted = "/data/misc/user/0/cacerts-added"
    adb("push", str(folder / "ca.pem"), "/data/local/tmp/ca.pem")
    shell(
        f"mkdir -p {trusted}; cp /data/local/tmp/ca.pem {trusted}/{authority}.0; chown -R system:system {trusted}; "
        f"chmod 755 {trusted}; chmod 644 {trusted}/*; restorecon -R {trusted}"
    )
    shell(
        f"cp /system/etc/hosts /data/local/tmp/hosts; grep -q {USAGE_HOST} /data/local/tmp/hosts || "
        f"echo '127.0.0.1 {USAGE_HOST}' >> /data/local/tmp/hosts; chmod 644 /data/local/tmp/hosts; "
        "chcon u:object_r:system_file:s0 /data/local/tmp/hosts; "
        "nsenter -t 1 -m -- mount --bind /data/local/tmp/hosts /system/etc/hosts || "
        "mount --bind /data/local/tmp/hosts /system/etc/hosts"
    )
    leads = shell(f"ping -c 1 -W 1 {USAGE_HOST} | head -1")
    expect("127.0.0.1" in leads, f"the phone still looks for the usage data elsewhere: {leads.strip()}")


def tried_to_leave():
    """How often something was on its way to the real service."""
    listed = run("sudo", "-n", "iptables", "-L", "OUTPUT", "-v", "-x", "-n")
    return sum(int(line.split()[0]) for line in listed.splitlines() if "posthog" in line)


def event_shapes():
    """The events of the React Native app and the properties of each."""
    source = (ROOT / "services/analytics/events.ts").read_text(encoding="utf-8")
    names = dict(re.findall(r"^\s+([A-Z_]+): '(\w+)'", source, re.M))
    shapes = {}
    for key, name in names.items():
        interface = "".join(part.capitalize() for part in key.split("_")) + "Props"
        body = re.search(rf"interface {interface} \{{(.*?)\n\}}", source, re.S)
        shapes[name] = {
            field: bool(optional) for field, optional in re.findall(r"^\s+(\w+)(\??):", body[1], re.M)
        } if body else {}
    return shapes


ADDED_BY_THE_SDK = {"platform", "os", "app_version", "build_number", "os_name", "os_version"}


def wrong_events(found):
    """What the events have other than the React Native app's."""
    shapes, wrong = event_shapes(), set()
    for event in found:
        name = event["event"]
        if name not in shapes:
            wrong.add(f"{name} is no event of the React Native app")
            continue
        own = {key for key in event["properties"] if not key.startswith("$")} - ADDED_BY_THE_SDK
        needed = {key for key, optional in shapes[name].items() if not optional}
        if needed - own:
            wrong.add(f"{name} lacks {', '.join(sorted(needed - own))}")
        if own - set(shapes[name]):
            wrong.add(f"{name} also has {', '.join(sorted(own - set(shapes[name])))}")
    return sorted(wrong)
