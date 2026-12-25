"""Starts the real app on an iPad with one part taken away at a time."""
import json, os, re, subprocess, sys, threading, time

APP, OUT = sys.argv[1], sys.argv[2]
os.makedirs(OUT, exist_ok=True)
VARIANTS = ("base plain preview labargs bare nohydrate nomodals nolifecycle nosettingssync nosheets nomushafcover "
            "nomorph nosizereader homeonly texthome textpage tabview").split()
RUNS = [("warm-up", ["-lab-open"]), ("start", ["-BayaanStartTab", "adhkar"]), ("tabview-start", ["-BayaanStartTab", "adhkar", "-lab-tabview"])]
RUNS += [(v, ["-lab-open", f"-lab-{v}"]) for v in VARIANTS] + [("loud", ["-lab-open"])]
devices = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"]))["devices"]
key = lambda r: [int(p) for p in re.findall(r"\d+", r.split("SimRuntime.")[-1])]
udid = next(d["udid"] for r in sorted((r for r in devices if "iOS" in r), key=key, reverse=True) for d in devices[r] if d["name"].startswith("iPad Pro 13"))
bundle = subprocess.check_output(["/usr/libexec/PlistBuddy", "-c", "Print CFBundleIdentifier", APP + "/Info.plist"], text=True).strip()
sim = lambda *a, **k: subprocess.run(["xcrun", "simctl", *a], **k)
sim("boot", udid)
sim("bootstatus", udid, "-b", stdout=subprocess.DEVNULL)
sim("install", udid, APP, check=True)
for name, arguments in RUNS:
    loud = name == "loud"
    env = dict(os.environ, SIMCTL_CHILD_OS_ACTIVITY_DT_MODE="YES")
    if loud:
        env["SIMCTL_CHILD_AG_PRINT_CYCLES"] = "1"
    print("=====", name, flush=True)
    process = subprocess.Popen(["xcrun", "simctl", "launch", "--console-pty", "--terminate-running-process", udid, bundle,
                                "-BayaanLanguage", "en", "-BayaanSkipWhatsNew", "-lab-probe", *arguments],
                               stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace", env=env)
    timer = threading.Timer(45, lambda: sim("terminate", udid, bundle)); timer.start()
    seen, printed = set(), 0
    with open(f"{OUT}/{name}.log", "w") as log:
        for line in process.stdout:
            log.write(line)
            if "LAB END" in line:
                sim("io", udid, "screenshot", f"{OUT}/{name}.png", capture_output=True)
                sim("terminate", udid, bundle)
                continue
            text = re.sub(r"^.*?\] ", "", line.rstrip())[:300]
            wanted = "LAB " in line or re.search(r"(?i)navigat|multiple times|cycle|SwiftUI|fault|fatal", line)
            if wanted and text not in seen and printed < (60 if loud else 14):
                seen.add(text); printed += 1
                print(text, flush=True)
    timer.cancel()
log = sim("spawn", udid, "log", "show", "--last", "4m", "--style", "compact", "--predicate",
          f'process == "Bayaan" AND (subsystem == "com.apple.runtime-issues" OR subsystem BEGINSWITH "com.apple.SwiftUI")', capture_output=True, text=True)
lines = {}
for line in log.stdout.splitlines():
    text = re.sub(r"^\S+ \S+ +", "", line)[:300]
    lines[text] = lines.get(text, 0) + 1
print("===== SwiftUI's own log")
for text, n in sorted(lines.items(), key=lambda p: -p[1])[:60]:
    print(n, text)
