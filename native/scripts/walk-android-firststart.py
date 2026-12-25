#!/usr/bin/env python3
# @ai-generated
"""Measures the first start after an installation: when the first Mushaf page is drawn, and when all files are unpacked.

Prerequisites: as for walk-android.py, with an emulator whose image allows `adb root` (google_apis).

Usage:
  ./scripts/walk-android-firststart.py <output-dir>

Output: a line per start, small pictures named after their second, and files.txt with the unpacked files over time.
"""

import importlib.util
import re
import struct
import subprocess
import sys
import threading
import time
import zlib
from pathlib import Path

spec = importlib.util.spec_from_file_location("walk", Path(__file__).with_name("walk-android.py"))
walk = importlib.util.module_from_spec(spec)
spec.loader.exec_module(walk)
adb, shell, PACKAGE = walk.adb, walk.shell, walk.PACKAGE

DATA = f"/data/data/{PACKAGE}/files/bayaan_data"
LIMIT = 240
SCALE = 4


def screen():
    raw = subprocess.run(["adb", "exec-out", "screencap"], capture_output=True, check=False, timeout=60).stdout
    if len(raw) < 16:
        return 0, 0, b""
    width, height = struct.unpack("<II", raw[:8])
    return width, height, raw[len(raw) - width * height * 4:]


def small(width, height, raw):
    """Every fourth pixel of every fourth line, as rows of RGB."""
    rows = []
    for y in range(0, height - height % SCALE, SCALE):
        line = raw[y * width * 4:(y + 1) * width * 4]
        row = bytearray((width // SCALE) * 3)
        for channel in range(3):
            row[channel::3] = line[channel::4 * SCALE][:width // SCALE]
        rows.append(bytes(row))
    return rows


def png(rows, path):
    width, height = len(rows[0]) // 3, len(rows)

    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))

    head = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    body = zlib.compress(b"".join(b"\0" + row for row in rows), 6)
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", head) + chunk(b"IDAT", body) + chunk(b"IEND", b""))


def lines_of_text(rows):
    """How many separate dark bands the page has: a page of text has many, a spinner one."""
    top, bottom = int(len(rows) * 0.2), int(len(rows) * 0.86)
    dark = [sum(1 for x in range(0, len(row), 3) if row[x] < 110) > 12 for row in rows[top:bottom]]
    return sum(1 for one, other in zip(dark, dark[1:]) if other and not one)


def count_files(result, start, stop):
    """Notes how many files are unpacked, about twice a second, on the phone itself to keep it cheap."""
    while not stop.is_set():
        count = shell(f"find {DATA} -type f 2>/dev/null | wc -l").strip()
        result.append((time.monotonic() - start, int(count) if count.isdigit() else 0))
        time.sleep(0.5)


def first_start(out, name, link):
    """Starts the wiped app and returns the seconds until the first page and until the last file."""
    shell(f"am force-stop {PACKAGE}; pm clear {PACKAGE}; sync; echo 3 > /proc/sys/vm/drop_caches")
    time.sleep(3)
    adb("logcat", "-c")
    files, stop = [], threading.Event()
    start = time.monotonic()
    shell(f"am start -a android.intent.action.VIEW -d '{link}' {PACKAGE}")
    counter = threading.Thread(target=count_files, args=(files, start, stop))
    counter.start()
    page = done = None
    last_picture = None
    is_card_open = True
    while time.monotonic() - start < LIMIT:
        if is_card_open and time.monotonic() - start > 5:
            # The welcome cards lie over the page.
            skip = [e for e in walk.elements() if e.says("Skip")]
            if skip:
                shell("input tap {} {}".format(*skip[0].center))
                is_card_open = False
        at = time.monotonic() - start
        rows = small(*screen())
        if rows and rows != last_picture:
            png(rows, out / f"{name}-{at:06.1f}.png")
            last_picture = rows
        if rows and page is None and not is_card_open and lines_of_text(rows) >= 7:
            page = at
        counts = [n for _, n in files]
        if counts and counts[-1] > 300 and len(files) > 20 and len(set(counts[-20:])) == 1:
            done = next(t for t, n in files if n == counts[-1])
            if page is not None or at > done + 60:
                break
        time.sleep(0.2)
    stop.set()
    counter.join()
    with (out / "files.txt").open("a") as log:
        log.write(f"{name}: " + " ".join(f"{t:.1f}:{n}" for t, n in files) + "\n")
    log = adb("logcat", "-d")
    (out / f"{name}-logcat.txt").write_text(log, encoding="utf-8")
    steps = re.findall(r"Bundled data: (.*) after (\d+) ms", log)
    core = next((t for t, n in files if n >= 71), None)
    print(f"{name}: page {page and round(page, 1)} s, 71 files {core and round(core, 1)} s, "
          f"all {files[-1][1]} files {done and round(done, 1)} s", flush=True)
    print("   in the app: " + ", ".join(f"{step} {int(ms) / 1000:.1f} s" for step, ms in steps), flush=True)


def first_seconds(out, name, link):
    """Pictures of one screen while its data is on the way."""
    shell(f"am force-stop {PACKAGE}; pm clear {PACKAGE}")
    time.sleep(3)
    start = time.monotonic()
    shell(f"am start -a android.intent.action.VIEW -d '{link}' {PACKAGE}")
    is_card_open = True
    last_picture = None
    while time.monotonic() - start < 60:
        if is_card_open:
            skip = [e for e in walk.elements() if e.says("Skip")]
            if skip:
                shell("input tap {} {}".format(*skip[0].center))
                is_card_open = False
        at = time.monotonic() - start
        rows = small(*screen())
        if rows and rows != last_picture:
            png(rows, out / f"screen-{name}-{at:05.1f}.png")
            last_picture = rows
        time.sleep(1)


def main():
    if len(sys.argv) < 2:
        print(__doc__, file=sys.stderr)
        return 1
    out = Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    adb("root")
    time.sleep(5)
    cores = int(re.search(r"\d+", shell("nproc") or "4").group(0))
    print(f"{cores} cores, {shell('getprop ro.build.version.sdk').strip()}", flush=True)
    link = "bayaan://mushaf?page=3"
    first_start(out, "normal", link)
    first_start(out, "normal-again", link)
    # Every core has three others to serve beside the app, which comes near a slow phone.
    others = [subprocess.Popen(["adb", "shell", "while :; do :; done"]) for _ in range(cores * 3)]
    try:
        first_start(out, "busy", link)
        for name in ("home", "surahs", "reciters", "adhkar", "search", "collection"):
            first_seconds(out, name, f"bayaan://{name}")
    finally:
        for other in others:
            other.kill()
    return 0


if __name__ == "__main__":
    sys.exit(main())
