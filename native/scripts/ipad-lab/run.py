import json, os, re, shutil, subprocess, sys, threading, time
APP, OUT = sys.argv[1], sys.argv[2]
os.makedirs(OUT, exist_ok=True)
FULL = "zstack+id+opacity+hits+a11y"
RUNS = {
<<<<<<< Updated upstream
    "iPad Pro 13": ["real", "real+cold", FULL + "+nested+deep", FULL + "+nested+deep+path"],
    "iPhone": ["real"],
=======
    "iPad Pro 13": [
        "real", "real+cold", "real+old", "real+old+cold",
        "plain+nested+push", FULL + "+path+nested+push", FULL + "+anypath+nested+push",
    ],
>>>>>>> Stashed changes
}
devices = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"]))["devices"]
key = lambda r: [int(p) for p in re.findall(r"\d+", r.split("SimRuntime.")[-1])]
def find(name):
    for runtime in sorted((r for r in devices if "iOS" in r), key=key, reverse=True):
        for device in devices[runtime]:
            if device["name"].startswith(name):
                print("DEVICE", device["name"], runtime.split(".")[-1], flush=True)
                return device["udid"]
    sys.exit("no " + name)
for device, names in RUNS.items():
    udid = find(device)
    subprocess.run(["xcrun", "simctl", "boot", udid])
    subprocess.run(["xcrun", "simctl", "bootstatus", udid, "-b"], stdout=subprocess.DEVNULL)
    subprocess.run(["xcrun", "simctl", "install", udid, APP], check=True)
    for name in names:
        process = subprocess.Popen(
            ["xcrun", "simctl", "launch", "--console-pty", "--terminate-running-process", udid, "com.bayaan.lab", "-lab", name] + (["oldstack"] if "old" in name else []),
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")
        timer = threading.Timer(45, process.kill); timer.start()
        lines = []
        def picture(suffix):
            subprocess.run(["xcrun", "simctl", "io", udid, "screenshot", f"{OUT}/{device.split()[0]}-{name}{suffix}.png"], capture_output=True)
        late = threading.Timer(20, picture, ["-20s"]); late.start()
        for line in process.stdout:
            if "LAB PICTURE" in line:
                picture("")
            elif len(lines) < 80:
                lines.append(line.rstrip()[:400])
                print(lines[-1], flush=True)
        timer.cancel(); late.cancel()
        if not any("LAB" in line for line in lines):
            print("LAB", device, name, "said nothing", flush=True)
            log = subprocess.run(["xcrun", "simctl", "spawn", udid, "log", "show", "--last", "1m", "--style", "compact",
                "--predicate", 'process == "Lab" AND (messageType == error OR messageType == fault)'], capture_output=True, text=True, errors="replace")
            print("\n".join(log.stdout.splitlines()[-12:])[:2500], flush=True)
            folder = os.path.expanduser("~/Library/Logs/DiagnosticReports")
            time.sleep(8)
            for report in sorted(f for f in (os.listdir(folder) if os.path.isdir(folder) else []) if f.startswith("Lab")):
                shutil.copy(os.path.join(folder, report), OUT)
                text = open(os.path.join(folder, report), errors="replace").read()
                body = json.loads(text.split("\n", 1)[1])
                thread = body["threads"][body.get("faultingThread", 0)]
                print("CRASH", report, body.get("exception"), body.get("termination"), body.get("asi"), flush=True)
                for frame in thread["frames"][:25]: print("   ", frame.get("symbol"), frame.get("sourceFile"), frame.get("sourceLine"), flush=True)
                os.remove(os.path.join(folder, report))
    subprocess.run(["xcrun", "simctl", "shutdown", udid])
