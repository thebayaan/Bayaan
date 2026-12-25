import json, os, re, subprocess, sys, threading
APP, OUT = sys.argv[1], sys.argv[2]
os.makedirs(OUT, exist_ok=True)
FULL = "zstack+id+opacity+hits+a11y"
RUNS = {
    "iPad Pro 13": [
        "real", "real+cold", "plain", "plain+bar", "zstack", "zstack+id", "zstack+opacity", "zstack+a11y",
        FULL, FULL + "+bar", FULL + "+ready", FULL + "+geo", FULL + "+geocontent", FULL + "+nested",
        FULL + "+geo+geocontent+nested+bar+ready", "plain+geo+geocontent+nested+bar+ready",
        FULL + "+geo+geocontent+nested+bar+path", FULL + "+geo+geocontent+nested+bar+path+cold",
        FULL + "+geo+geocontent+nested+bar+ready+cold", "plain+geo+geocontent+nested+bar+cold",
    ],
    "iPhone": ["real", "real+cold", FULL + "+geo+geocontent+nested+bar+ready"],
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
            ["xcrun", "simctl", "launch", "--console-pty", "--terminate-running-process", udid, "com.bayaan.lab", "-lab", name],
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")
        timer = threading.Timer(45, process.kill); timer.start()
        seen = 0
        for line in process.stdout:
            if "LAB PICTURE" in line:
                subprocess.run(["xcrun", "simctl", "io", udid, "screenshot", f"{OUT}/{device.split()[0]}-{name}.png"], capture_output=True)
            elif "LAB" in line or "Fatal" in line or "rror" in line and seen < 5:
                seen += 1
                print(line.rstrip()[:300], flush=True)
        timer.cancel()
        if not seen: print("LAB", device, name, "said nothing", flush=True)
    subprocess.run(["xcrun", "simctl", "shutdown", udid])
