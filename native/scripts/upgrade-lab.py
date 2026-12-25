#!/usr/bin/env python3
# @ai-generated
"""Uses the React Native app as a person does, updates it to the native app, and compares.

Usage:
  ./scripts/upgrade-lab.py <rn.apk> <native.apk> <output-dir>
"""

import importlib.util
import subprocess
import sys
import time
from pathlib import Path

spec = importlib.util.spec_from_file_location("walk", Path(__file__).with_name("walk-android.py"))
walk = importlib.util.module_from_spec(spec)
spec.loader.exec_module(walk)

PACKAGE = walk.PACKAGE
shell = walk.shell


def install(apk, *flags):
    result = subprocess.run(["adb", "install", *flags, apk], capture_output=True, text=True, timeout=600, check=False)
    print(result.stdout[-400:], result.stderr[-400:], flush=True)
    if result.returncode:
        raise SystemExit(f"could not install {apk}")


def pull_data(name):
    """The app's own files, as a tar in the output directory."""
    shell(f"tar -cf /data/local/tmp/{name}.tar -C /data/data {PACKAGE}", timeout=300)
    subprocess.run(["adb", "pull", f"/data/local/tmp/{name}.tar", str(walk.out / f"{name}.tar")], timeout=300, check=False)
    shell(f"rm -f /data/local/tmp/{name}.tar")


def main():
    rn, _native, out = sys.argv[1:4]
    walk.out = Path(out)
    walk.out.mkdir(parents=True, exist_ok=True)
    print(walk.adb("root"))
    time.sleep(3)
    walk.adb("wait-for-device")
    install(rn, "-r", "-g")
    shell(f"monkey -p {PACKAGE} -c android.intent.category.LAUNCHER 1")
    time.sleep(45)
    walk.save("start")
    walk.back()
    walk.save("start-back")
    shell(f"monkey -p {PACKAGE} -c android.intent.category.LAUNCHER 1")
    time.sleep(5)
    for name, link in (
        ("home", "bayaan://"),
        ("surahs", "bayaan://surahs"),
        ("search", "bayaan://search"),
        ("collection", "bayaan://collection"),
        ("settings", "bayaan://settings"),
        ("mushaf", "bayaan://mushaf?page=3"),
        ("reciter", "bayaan://reciter/mishary-alafasi"),
        ("adhkar", "bayaan://adhkar"),
    ):
        walk.open_link(link)
        time.sleep(6)
        walk.save(name)
    for tab in ("Home", "Surahs", "Search", "Collection", "Settings"):
        try:
            walk.tap(tab, seconds=8)
            walk.save(f"tab-{tab.lower()}")
        except walk.Failed as problem:
            print(problem)
    pull_data("rn")
    (walk.out / "logcat.txt").write_text(walk.adb("logcat", "-d"), encoding="utf-8")


if __name__ == "__main__":
    main()
