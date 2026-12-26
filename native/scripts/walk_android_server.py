#!/usr/bin/env python3
# @ai-generated
"""Leads an Android app that has keys to keys_server.py on this computer. native/ci/android-app builds one.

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
from pathlib import Path

import keys_server
from walk_android_phone import ROOT, adb, expect, shell

PORT = 8099
USAGE_HOST = "us.i.posthog.com"
USAGE_PORT = 8443
YASER_BEFORE_THE_MERGE = "37761060-bd83-4b46-8fec-e71627eb0531"

folder = Path(tempfile.mkdtemp(prefix="walk-server-"))
authority = ""
bundled = json.loads((ROOT / "data/reciters-fallback.json").read_text(encoding="utf-8"))
for reciter in bundled:
    for recitation in reciter["rewayat"]:
        # native/ci/android-app marks one of them in the list the app brings along.
        recitation.pop("has_timestamps", None)
plain = keys_server.Server(PORT, bundled, None)
NEW, RENAMED, OLD_NAME, REMOVED = (
    keys_server.NEW_NAME, keys_server.RENAMED_TO, keys_server.RENAMED, keys_server.REMOVED,
)

# As before the merge: two reciters who are one.
twin = copy.deepcopy(keys_server.named(bundled, "Yasser Salamah"))
twin.update(id=YASER_BEFORE_THE_MERGE, name="Yaser Salamah")
for recitation in twin["rewayat"]:
    recitation["reciter_id"] = twin["id"]
plain.catalogues["changed"].append(twin)


def answer(mode="ok", catalogue="bundled", backend=True):
    """How the servers answer from now on. The words are those of keys_server.py."""
    plain.state.update(mode=mode, catalogue=catalogue, backend=backend)


def log(kind):
    """What arrived so far: a number for "catalogue", a list for "events" and "errors"."""
    with plain.lock:
        return copy.copy(plain.log[kind])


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


def start():
    """Starts the servers and leads the phone to them. Before the app is opened for the first time."""
    global authority
    run("sudo", "-n", "iptables", "-I", "OUTPUT", "-p", "tcp", "--dport", "443", "-m", "string", "--algo", "bm",
        "--string", USAGE_HOST, "-j", "REJECT", "--reject-with", "tcp-reset")
    authority = make_certificate(folder)
    secret = keys_server.Server(USAGE_PORT, bundled, None)
    # Both write to one log and answer in the same way.
    secret.state, secret.log, secret.lock = plain.state, plain.log, plain.lock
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
