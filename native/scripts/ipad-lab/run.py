"""Finds, by itself, the smallest part of the app that keeps the iPad from opening a page above Home."""
import json, os, plistlib, re, shutil, subprocess, sys, threading, time

APP, OUT = sys.argv[1].rstrip("/"), sys.argv[2]
END = time.time() + 25 * 60
os.makedirs(OUT, exist_ok=True)
PARTS = ("adaptor plist window engine lifecycle settingssync sheets mushafcover theme network morph whatsnew frame sizereader "
         "retryid hits notices safetop shellchange container sidebar home page rootstack").split()
devices = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"]))["devices"]
key = lambda r: [int(p) for p in re.findall(r"\d+", r.split("SimRuntime.")[-1])]
udid = next(d["udid"] for r in sorted((r for r in devices if "iOS" in r), key=key, reverse=True) for d in devices[r] if d["name"].startswith("iPad Pro 13"))
sim = lambda *a, **k: subprocess.run(["xcrun", "simctl", *a], **k)
quiet = dict(stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

# The same app under another name, with only what an app needs in its Info.plist.
PLAIN = os.path.join(os.path.dirname(APP), "Plain.app")
shutil.rmtree(PLAIN, ignore_errors=True)
shutil.copytree(APP, PLAIN, symlinks=True)
shutil.rmtree(PLAIN + "/PlugIns", ignore_errors=True)
with open(PLAIN + "/Info.plist", "rb") as file:
    info = plistlib.load(file)
FULL_ID, PLAIN_ID = info["CFBundleIdentifier"], "com.bayaan.lab"
for name in ("UIApplicationSceneManifest INIntentsSupported INSupportedMediaCategories NSSupportsLiveActivities CFBundleURLTypes "
             "CADisableMinimumFrameDurationOnPhone UIPrefersShowingLanguageSettings UIRequiresFullScreen UIUserInterfaceStyle CFBundleLocalizations").split():
    info.pop(name, None)
info["CFBundleIdentifier"] = PLAIN_ID
with open(PLAIN + "/Info.plist", "wb") as file:
    plistlib.dump(info, file)

sim("boot", udid)
sim("bootstatus", udid, "-b", stdout=subprocess.DEVNULL)
sim("install", udid, APP, check=True)
sim("install", udid, PLAIN, check=True)
known, runs, last = {}, 0, None


def look(kept, picture=None):
    """Starts the app with only these parts. Returns the pages of the first stack and whether SwiftUI met a cycle."""
    global runs, last
    off = [part for part in PARTS if part not in kept]
    if frozenset(off) in known and not picture:
        return known[frozenset(off)]
    bundle = PLAIN_ID if "plist" in off else FULL_ID
    if last not in (None, bundle):
        sim("terminate", udid, last, **quiet)
    last = bundle
    runs += 1
    process = subprocess.Popen(["xcrun", "simctl", "launch", "--console-pty", "--terminate-running-process", udid, bundle,
                                "-BayaanLanguage", "en", "-lab-probe", *("-lab-no-" + part for part in off)],
                               stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")
    timer = threading.Timer(30, process.kill); timer.start()
    text = ""
    for line in process.stdout:
        text += line
        if "LAB END" in line:
            break
    timer.cancel()
    if picture:
        sim("io", udid, "screenshot", f"{OUT}/{picture}.png", capture_output=True)
    process.kill()
    found = re.search(r"LAB pages (\S+?),? ", text)
    pages = found.group(1) if found else "no answer"
    result = (pages, "cycle detected" in text)
    known[frozenset(off)] = result
    print(f"{pages:>9} page(s)  cycle {'yes' if result[1] else 'no ':3}  off: {' '.join(off) or '-'}", flush=True)
    if not found:
        print("   last words:", " / ".join(text.strip().splitlines()[-3:])[:400], flush=True)
    return result


def smallest(bad, parts):
    """The fewest parts that still show the trouble (delta debugging)."""
    parts, n = list(parts), 2
    while len(parts) >= 2 and time.time() < END:
        size = max(1, -(-len(parts) // n))
        chunks = [parts[i:i + size] for i in range(0, len(parts), size)]
        for chunk in chunks:
            if bad(chunk):
                parts, n = chunk, 2
                break
        else:
            for chunk in chunks:
                rest = [part for part in parts if part not in chunk]
                if rest and bad(rest):
                    parts, n = rest, max(n - 1, 2)
                    break
            else:
                if n >= len(parts):
                    break
                n = min(len(parts), 2 * n)
    return parts


sim("launch", "--terminate-running-process", udid, FULL_ID, **quiet)
time.sleep(12)
stuck = lambda kept: look(kept)[0] == "1"
cycle = lambda kept: look(kept)[1]
print("== everything, then nothing"); look(PARTS, "everything"); look([], "nothing")
for title, bad in (("NO PAGE OPENS", stuck), ("CYCLE", cycle)):
    print(f"== {title}")
    if bad([]):
        print(f"{title}: even with every part off, so it is in the root view itself or in the app's build")
        continue
    left = list(PARTS)
    while bad(left) and time.time() < END:
        found = smallest(bad, left)
        print(f"SMALLEST for {title}: {' + '.join(found)}", flush=True)
        left = [part for part in left if part != found[0]]
    print(f"{title} is gone with these off: {' '.join(part for part in PARTS if part not in left)}", flush=True)
print(runs, "starts")
