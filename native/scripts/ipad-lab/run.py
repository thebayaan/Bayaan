"""Opens pages in the real app and in small copies of parts of it, on an iPad and on an iPhone."""
import json, os, re, subprocess, sys, threading

APP, OUT = sys.argv[1].rstrip("/"), sys.argv[2]
os.makedirs(OUT, exist_ok=True)
READER = "reader-open,reader-close"
SHEET = "reader-open,sheet-open,sheet-close,reader-close"
WALK = ["-BayaanStartMushafPage", "3"]
small = [(f"try {name}", ["-lab-try", name, "-lab-steps", "open"])
         for name in "stack zstack insetsstate insetsbody scenephase colorscheme motion namespaces ownstate keys objects".split()]
bare = [("root view with only the small stack", ["-lab-bare", "-lab-steps", "open"]),
        ("the same without the window's insets", ["-lab-bare", "-lab-no-insets", "-lab-steps", "open"])]
real = [
    ("start on Adhkar", ["-BayaanStartTab", "adhkar", "-lab-steps", "none"]),
    ("Home page", ["-lab-steps", "home"]),
    ("Collection page", ["-lab-steps", "collection,push"]),
    ("reader, then Collection", ["-lab-steps", READER + ",collection,push"]),
    ("reader and sheet, then Collection", ["-lab-steps", SHEET + ",collection,push"]),
    ("reader and sheet, then Home", ["-lab-steps", SHEET + ",home"]),
    ("as the walk: start in the reader, then Collection", [*WALK, "-lab-steps", "reader-close,collection,push"]),
    ("as the walk: start in the reader, sheet, then Collection", [*WALK, "-lab-steps", "sheet-open,sheet-close,reader-close,collection,push"]),
]
walk = [*WALK, "-lab-steps", "sheet-open,sheet-close,reader-close,collection,push"]
cures = [
    ("as the walk, without the root's insets", [*walk, "-lab-no-insets"]),
    ("as the walk, without the sheet's insets", [*walk, "-lab-no-sheetinsets"]),
    ("as the walk, without both", [*walk, "-lab-no-insets", "-lab-no-sheetinsets"]),
    ("as the walk, without the sheet's colour scheme", [*walk, "-lab-no-scheme"]),
]
devices = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"]))["devices"]
key = lambda r: [int(p) for p in re.findall(r"\d+", r.split("SimRuntime.")[-1])]
newest = sorted((r for r in devices if "iOS" in r), key=key, reverse=True)
bundle = subprocess.check_output(["/usr/libexec/PlistBuddy", "-c", "Print CFBundleIdentifier", APP + "/Info.plist"], text=True).strip()
sim = lambda *a, **k: subprocess.run(["xcrun", "simctl", *a], **k)

for kind, name, runs in (("iPad", "iPad Pro 13", bare + small + real), ("iPhone", "iPhone 17 Pro", real + cures + small[:3] + bare)):
    udid = next(d["udid"] for r in newest for d in devices[r] if d["name"].startswith(name))
    sim("boot", udid)
    sim("bootstatus", udid, "-b", stdout=subprocess.DEVNULL)
    sim("install", udid, APP, check=True)
    for number, (title, arguments) in enumerate([("warm-up", ["-lab-steps", "none"])] + runs):
        print(f"===== {kind}: {title}", flush=True)
        process = subprocess.Popen(["xcrun", "simctl", "launch", "--console-pty", "--terminate-running-process", udid, bundle,
                                    "-BayaanLanguage", "en", *arguments], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")
        timer = threading.Timer(45, process.kill); timer.start()
        for line in process.stdout:
            if "LAB END" in line:
                break
            if "LAB " in line or re.search("cycle detected|multiple times|Fatal|crash", line):
                print("  ", line.strip()[:200], flush=True)
        timer.cancel()
        sim("io", udid, "screenshot", f"{OUT}/{kind}-{number:02}.png", capture_output=True)
        process.kill()
    sim("shutdown", udid)
