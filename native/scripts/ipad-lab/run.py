"""Starts the real app on an iPad with one suspect switched off at a time."""
import json, os, re, subprocess, sys, threading, time

APP, OUT = sys.argv[1], sys.argv[2]
os.makedirs(OUT, exist_ok=True)
START = ["-BayaanStartTab", "adhkar", "-BayaanLanguage", "en", "-BayaanSkipWhatsNew", "-lab-probe"]
RUNS = [
    ("first", START), ("base", START), ("emptyhome", START + ["-lab-emptyhome"]), ("noshelves", START + ["-lab-noshelves"]),
    ("stillhero", START + ["-lab-stillhero"]), ("nozoom", START + ["-lab-nozoom"]), ("nohydration", START + ["-lab-nohydration"]),
    ("nomenu", START + ["-lab-nomenu"]), ("oldstack", START + ["-lab-oldstack"]), ("onewindow", START), ("collection", ["-BayaanStartTab", "collection", "-lab-probe"]),
]
devices = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"]))["devices"]
key = lambda r: [int(p) for p in re.findall(r"\d+", r.split("SimRuntime.")[-1])]
udid = next(d["udid"] for r in sorted((r for r in devices if "iOS" in r), key=key, reverse=True) for d in devices[r] if d["name"].startswith("iPad Pro 13"))
bundle = subprocess.check_output(["/usr/libexec/PlistBuddy", "-c", "Print CFBundleIdentifier", APP + "/Info.plist"], text=True).strip()
sim = lambda *a, **k: subprocess.run(["xcrun", "simctl", *a], **k)
sim("boot", udid)
sim("bootstatus", udid, "-b", stdout=subprocess.DEVNULL)
sim("install", udid, APP, check=True)
for name, arguments in RUNS:
    if name == "onewindow":
        subprocess.run(["/usr/libexec/PlistBuddy", "-c", "Set :UIApplicationSceneManifest:UIApplicationSupportsMultipleScenes false", APP + "/Info.plist"], check=True)
        sim("uninstall", udid, bundle)
        sim("install", udid, APP, check=True)
    print("=====", name, flush=True)
    process = subprocess.Popen(["xcrun", "simctl", "launch", "--console-pty", "--terminate-running-process", udid, bundle, *arguments],
                               stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")
    timer = threading.Timer(40, lambda: sim("terminate", udid, bundle)); timer.start()
    for line in process.stdout:
        if "LAB END" in line:
            sim("io", udid, "screenshot", f"{OUT}/{name}.png", capture_output=True)
            sim("terminate", udid, bundle)
        elif re.search(r"LAB |cycle|Fatal|constraint|warning", line):
            print(line.rstrip()[:260], flush=True)
    timer.cancel()
    time.sleep(1)
