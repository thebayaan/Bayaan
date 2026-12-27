#!/usr/bin/env python3
# @ai-generated
"""Uses the installed app the way a person does, and checks what the screen shows afterwards.

Every flow starts from a link, so a failing flow does not stop the next one. The last flow restarts
the app and looks for what the earlier ones saved.

Prerequisites: `adb` on the PATH, one emulator or device with a network connection, and the app
installed with English as its language and no data in it (scripts/smoke-android.sh leaves it so).

Usage:
  ./scripts/walk-android.py <output-dir> [flow ...]

Output: a screenshot and the element tree of every checked screen. Exits with 1 when a flow failed.
"""

import os
import re
import subprocess
import sys
import time
import xml.etree.ElementTree as ElementTree
from pathlib import Path

PACKAGE = "com.bayaan.app"
ACTIVITY = f"{PACKAGE}/com.bayaan.nativeapp.MainActivity"
RECITER = "Mishary Alafasi"
PLAYING = 3
PAUSED = 2

out = Path(".")
files = "walk"
steps = 0
never_rests = False


class Failed(Exception):
    """The screen does not show what a step expects."""


def adb(*args, timeout=60):
    result = subprocess.run(["adb", *args], capture_output=True, timeout=timeout, check=False)
    return result.stdout.decode("utf-8", "replace")


def shell(command, timeout=60):
    return adb("shell", command, timeout=timeout)


class Element:
    def __init__(self, node):
        self.text = node.get("text", "")
        self.description = node.get("content-desc", "")
        self.kind = node.get("class", "")
        left, top, right, bottom = map(int, re.findall(r"-?\d+", node.get("bounds", "[0,0][0,0]")))
        self.box = (left, top, right, bottom)
        self.center = ((left + right) // 2, (top + bottom) // 2)
        self.visible = right > left and bottom > top

    def says(self, wanted):
        labels = [label.strip() for label in (self.text, self.description) if label.strip()]
        if isinstance(wanted, re.Pattern):
            return any(wanted.search(label) for label in labels or [""])
        return wanted in labels


def read_tree(options=""):
    """The element tree as XML, or nothing while the screen keeps changing."""
    global never_rests
    target = "/data/local/tmp/walk.xml"
    dump = f"uiautomator dump {options} {target}"
    if not never_rests:
        shell(f"rm -f {target}; {dump}")
        tree = shell(f"cat {target} 2>/dev/null")
        if tree or shell("getprop ro.build.version.sdk").strip() != "28":
            return tree
        never_rests = True
        print("        the screen never rests; the app is held still for each look at it", flush=True)
    # On Android 9 every blink of a cursor and every moving bar is an event, and the dump waits for a second without
    # one. The app is stopped for that second and goes on in time to answer.
    try:
        shell(
            f"rm -f {target}; app=$(pidof {PACKAGE}); trap 'su 0 kill -CONT $app' EXIT; {dump} & "
            "sleep 1; su 0 kill -STOP $app; sleep 3; su 0 kill -CONT $app; wait"
        )
    finally:
        shell(f"su 0 kill -CONT $(pidof {PACKAGE})")
    return shell(f"cat {target} 2>/dev/null")


def elements(options=""):
    try:
        return [e for e in map(Element, ElementTree.fromstring(read_tree(options)).iter("node")) if e.visible]
    except ElementTree.ParseError:
        return []


def save(name):
    global steps
    steps += 1
    path = out / f"{files}-{steps:02d}-{name}"
    picture = subprocess.run(["adb", "exec-out", "screencap", "-p"], capture_output=True, check=False)
    path.with_suffix(".png").write_bytes(picture.stdout)
    path.with_suffix(".xml").write_text(read_tree(), encoding="utf-8")


def answer_other_warnings(on_screen):
    """Closes Android's message that another app hangs or crashed, which covers the screen until then."""
    said = next((e.text for e in on_screen if re.search(r"(isn't responding|keeps stopping|has stopped)$", e.text)), "")
    if said and not said.startswith("Bayaan"):
        for answer in (e for e in on_screen if e.text in ("Close app", "OK")):
            print(f"        closed the message '{said}'", flush=True)
            shell("input tap {} {}".format(*answer.center))
            return


def find(wanted, seconds=20, kind=None):
    """Waits for the first element that says `wanted`, a whole label or a pattern."""
    end = time.monotonic() + seconds
    while True:
        on_screen = elements()
        for element in on_screen:
            if element.says(wanted) and (kind is None or kind in element.kind):
                return element
        answer_other_warnings(on_screen)
        if time.monotonic() > end:
            label = wanted.pattern if isinstance(wanted, re.Pattern) else wanted
            raise Failed(f"nothing on the screen says '{label}'")
        time.sleep(1)


def shows(wanted):
    return any(element.says(wanted) for element in elements())


def tap(wanted, seconds=20, kind=None):
    x, y = find(wanted, seconds, kind).center
    shell(f"input tap {x} {y}")
    time.sleep(1.5)


def type_text(text):
    shell(f"input text '{text.replace(' ', '%s')}'")
    time.sleep(1)


def back():
    shell("input keyevent KEYCODE_BACK")
    time.sleep(1.5)


def open_link(link):
    shell(f"am start -W -a android.intent.action.VIEW -d '{link}' {PACKAGE}")
    time.sleep(3)


def open_tab(name):
    """The first page of a tab: a second tap on the open tab leaves its sub-pages."""
    open_link(f"bayaan://{name.lower()}")
    tap(name)


def media():
    """State, position and description of the app's media session."""
    dump = shell("dumpsys media_session")
    session = dump[dump.find(f"package={PACKAGE}"):] if f"package={PACKAGE}" in dump else ""
    state = re.search(r"state=(?:\w+\()?(\d+)\)?, position=(\d+)", session)
    description = re.search(r"description=(.*)", session)
    return (
        int(state.group(1)) if state else 0,
        int(state.group(2)) if state else 0,
        description.group(1).strip() if description else "",
    )


def wait_for_media(state, seconds=40):
    end = time.monotonic() + seconds
    while True:
        now = media()
        if now[0] == state:
            return now
        if time.monotonic() > end:
            raise Failed(f"the media session is in state {now[0]}, not {state} ({now[2]})")
        time.sleep(1)


def expect(condition, message):
    if not condition:
        raise Failed(message)


def open_verse_sheet():
    open_link("bayaan://mushaf?page=3")
    find(re.compile(r"^Page 3\b"))
    shell("input swipe 540 1000 540 1000 900")
    find("Play from Here")


# ── Flows ────────────────────────────────────────────────────────────────────────────────────────


def listen():
    """A surah plays from the page of a reciter, and the small player stays on every tab."""
    open_link("bayaan://reciter/mishary-alafasi")
    find(RECITER)
    # A surah that is longer than this flow.
    tap(re.compile("^Surah Al-Baqarah,"))
    started = wait_for_media(PLAYING)
    save("reciter-playing")
    expect("Al-Baqarah" in started[2], f"it plays '{started[2]}'")

    small_player = re.compile(r"^Al-Baqarah(, .*)?$")
    if shows("Close player"):
        tap("Close player")
    for tab in ("Surahs", "Search", "Collection", "Settings", "Home"):
        tap(tab)
        find(small_player)
    save("small-player")
    tap("Pause")
    # The session tells its position only when something changes.
    paused = wait_for_media(PAUSED)
    expect(paused[1] > started[1] + 5000, f"it stopped at {paused[1]} ms, after {started[1]} ms")


def bookmark():
    """A bookmark of a verse is in the collection and leads back to its page."""
    open_verse_sheet()
    save("verse-sheet")
    tap("Bookmark")
    open_tab("Collection")
    tap("Bookmarks")
    save("bookmarks")
    tap(re.compile(r"\b2:\d+\b"))
    find(re.compile(r"^Page 3\b"))


def note():
    """A note keeps its text."""
    open_verse_sheet()
    tap("Add Note")
    if shows("Write your note here..."):
        tap("Write your note here...")
    type_text("walk note")
    save("note")
    tap("Save Note")
    open_tab("Collection")
    tap("Notes")
    find(re.compile("walk note"))
    save("notes")


def highlight():
    """A highlight can be set and is offered for removal afterwards."""
    open_verse_sheet()
    tap("Highlight")
    save("highlight-colors")
    colors = [e for e in elements() if re.search(r"(?i)yellow|green|blue|pink|purple|orange", e.description)]
    expect(colors, "no color has a name")
    shell("input tap {} {}".format(*colors[0].center))
    time.sleep(1.5)
    open_verse_sheet()
    find("Remove Highlight")
    save("highlighted")


def search():
    """An Arabic word finds verses, and a result opens the reader at the matched word.

    `adb` types only Latin letters. The app reads letters that find no surah and no reciter as the
    Arabic ones on the same keys: these spell the word for "patience", first in verse 2:45.
    """
    open_tab("Search")
    tap(re.compile("^Search surahs, reciters or ayahs"), kind="EditText")
    type_text("hgwfv")
    find(re.compile(r"\b2:45\b"), seconds=40)
    save("search")
    shell("input keyevent KEYCODE_BACK")
    tap(re.compile(r"\b2:45\b"))
    find(re.compile(r"^Page 7\b"))
    save("search-opened")


def playlist():
    """A new playlist takes a surah and plays it."""
    open_tab("Collection")
    tap("Add to Collection")
    tap("Create New Playlist")
    tap("Playlist Name")
    type_text("Walk")
    save("playlist-new")
    tap("Save")
    open_link("bayaan://reciter/mishary-alafasi")
    find(re.compile("^Surah Al-Fatihah,"))
    tap("More options")
    save("surah-options")
    tap("Add to Collection")
    tap("Walk")
    open_tab("Collection")
    tap("Playlists")
    tap("Walk")
    find(re.compile("Al-Fatihah"))
    save("playlist")


def surah():
    """A surah opens under its own name, also when another one begins above it on the page."""
    open_tab("Surahs")
    save("surah-cards")
    tap("Desc")
    tap(re.compile("Al-Ikhlas"))
    find(re.compile(r"^Page 604\b"))
    save("surah-opened")
    find("Al-Ikhlas", seconds=5)


def read_and_listen():
    """The reader plays the page with a chosen reciter, and shows another rewayah on request."""
    open_link("bayaan://mushaf?page=1")
    tap("Play")
    if shows("Playback Settings"):
        tap("Select Reciter")
        save("choose-reciter")
        tap(re.compile(rf"^{RECITER}"))
        tap("Play")
    state = wait_for_media(PLAYING)
    save("reader-playing")
    expect("Al-Fatihah" in state[2], f"it plays '{state[2]}'")
    tap("Pause")
    wait_for_media(PAUSED)
    open_link("bayaan://mushaf?surah=2&ayah=255&rewayah=warsh")
    find(re.compile("Warsh"))


def appearance():
    """Dark mode and Arabic apply without a restart."""
    open_tab("Settings")
    tap("Dark")
    save("dark")
    tap("Light")
    tap("Language")
    tap("العربية")
    find("الإعدادات", seconds=30)
    save("arabic")
    tap("English")
    find("Settings", seconds=30)


def renderer(name):
    """At a tablet's or a small phone's size the emulator of Android 13 and newer can hang with its usual renderer,
    "skiagl" (smoke-android.sh). "skiavk" does not, and is taken by the app's next start."""
    sdk = shell("getprop ro.build.version.sdk").strip()
    if sdk.isdigit() and int(sdk) >= 33:
        shell(f"setprop debug.hwui.renderer {name}")


def restart():
    """What the other flows saved is still there after a restart."""
    shell(f"am force-stop {PACKAGE}")
    shell(f"am start -W -n {ACTIVITY}")
    find("Home", seconds=40)
    missing = []
    for section, wanted in (
        ("Bookmarks", re.compile(r"\b2:\d+\b")),
        ("Notes", re.compile("walk note")),
        ("Playlists", "Walk"),
    ):
        open_tab("Collection")
        tap(section)
        try:
            find(wanted, seconds=10)
        except Failed:
            missing.append(section)
        save(f"restart-{section.lower()}")
    expect(not missing, f"gone after a restart: {', '.join(missing)}")


def screen_shapes(command, seconds=12):
    """Runs a command on the phone and then watches how the screen is held: "wide" or "high", every change once."""
    shell(command, timeout=90)
    seen = shell(
        f"end=$(($(date +%s) + {seconds})); while [ $(date +%s) -lt $end ]; do "
        "dumpsys window displays | grep -m1 -oE 'cur=[0-9]+x[0-9]+'; sleep 0.2; done",
        timeout=90,
    )
    shapes = ["wide" if int(w) > int(h) else "high" for w, h in re.findall(r"cur=(\d+)x(\d+)", seen)]
    expect(len(shapes) > 10, f"Android does not tell the size of the screen: '{seen[:200]}'")
    return [shape for n, shape in enumerate(shapes) if n == 0 or shape != shapes[n - 1]]


def held(sideways):
    adb("emu", "sensor", "set", "acceleration", "9.81:0:0" if sideways else "0:9.81:0")


def small_tablet():
    """A tablet of just 600 dp turns once when it is held sideways and stays so. A phone does not turn.

    Before Android 15 an app is told a height without the system's bars, by which this tablet is a phone sideways.
    """
    start = f"am force-stop {PACKAGE}; am start -n {ACTIVITY}"
    auto = shell("settings get system accelerometer_rotation").strip()
    wrong = []

    def watch(name, command, allowed):
        shapes = screen_shapes(command)
        print(f"        {name}: {' > '.join(shapes)}", flush=True)
        if shapes not in allowed:
            wrong.append(f"{name}: {' > '.join(shapes)}")

    try:
        shell("wm size 1200x1920; wm density 320; settings put system accelerometer_rotation 1")
        held(sideways=True)
        time.sleep(5)
        # The home screen may be sideways already, and an app opens upright until it runs.
        watch("tablet sideways, Home", start, (["wide"], ["high", "wide"], ["wide", "high", "wide"]))
        find("Home", 40)
        save("small-tablet-home")
        # A look can come back empty (Android 9), so this asks again, as find() does.
        end = time.monotonic() + 30
        sidebar = []
        while not sidebar and time.monotonic() < end:
            sidebar = [e for e in elements() if e.says("Settings") and e.box[2] < 600]
            time.sleep(1)
        expect(sidebar or wrong, "sideways it has no sidebar")
        link = f"am start -a android.intent.action.VIEW -d 'bayaan://settings' {PACKAGE}"
        watch("tablet sideways, Settings", link, (["wide"],))
        save("small-tablet-settings")
        held(sideways=False)
        watch("tablet upright again", "true", (["high"], ["wide", "high"]))
        save("small-tablet-upright")

        shell(f"am force-stop {PACKAGE}; wm size reset; wm density reset")
        held(sideways=True)
        time.sleep(5)
        watch("phone sideways", start, (["high"],))
        save("phone-held-sideways")
    finally:
        held(sideways=False)
        shell(f"wm size reset; wm density reset; settings put system accelerometer_rotation {auto if auto in ('0', '1') else 1}")
    expect(not wrong, "; ".join(wrong))


FLOWS = [
    listen,
    bookmark,
    note,
    highlight,
    search,
    playlist,
    surah,
    read_and_listen,
    appearance,
    restart,
]


def with_real_names(trace):
    """A stack trace of the shrunk app with the names of the sources, if this machine built the app."""
    mapping = Path(__file__).resolve().parent.parent / "android/app/build/outputs/mapping/benchmark/mapping.txt"
    tool = Path(os.environ.get("ANDROID_HOME", "")) / "cmdline-tools/latest/bin/retrace"
    if not (mapping.is_file() and tool.is_file()):
        return trace
    result = subprocess.run([tool, mapping], input=trace, capture_output=True, text=True, timeout=300, check=False)
    return result.stdout or trace


def answers():
    try:
        return "yes" in shell("echo yes", timeout=30)
    except subprocess.TimeoutExpired:
        return False


def start_emulator_again():
    """After a change of the screen size the emulator's own graphics can hang ("Failed to find ColorBuffer" in
    its log). Starts it anew, with everything that was installed and saved. The CI action starts it like this."""
    temp = os.environ.get("RUNNER_TEMP", "")
    if not Path(temp, "avd").is_dir():
        return False
    print("        the emulator hangs; starting it again", flush=True)
    subprocess.run(["pkill", "-9", "-f", "qemu-system"], check=False)
    time.sleep(5)
    with Path(temp, "emulator.log").open("ab") as log:
        subprocess.Popen(
            [
                f"{os.environ['ANDROID_HOME']}/emulator/emulator", "-avd", "smoke", "-no-window", "-no-audio",
                "-no-boot-anim", "-no-snapshot", "-gpu", "swiftshader_indirect", "-memory", "4096",
                "-partition-size", "6144",
            ],
            env={**os.environ, "ANDROID_AVD_HOME": f"{temp}/avd"},
            stdout=log, stderr=log, start_new_session=True,
        )
    adb("wait-for-device", timeout=300)
    end = time.monotonic() + 300
    while time.monotonic() < end:
        if answers() and shell("getprop sys.boot_completed").strip() == "1":
            time.sleep(20)
            shell("input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard; wm size reset; wm density reset")
            return True
        time.sleep(5)
    return False


def run(flows, after_each=lambda: None, prefix="walk", prepare=lambda: None):
    """Runs the flows named on the command line, or all, and tells how many failed as an exit code. When the
    emulator hangs, it is started again, made ready by `prepare`, and the flow runs once more."""
    global out, files, never_rests
    out, files = Path(sys.argv[1]), prefix
    out.mkdir(parents=True, exist_ok=True)
    chosen = [flow for flow in flows if not sys.argv[2:] or flow.__name__ in sys.argv[2:]]
    # The flows read English on a phone. The screens before them switch to Arabic and to other window sizes, and
    # an emulator that hangs or restarts in between is left that way. Before Android 13 there is no language command.
    shell(f"cmd locale set-app-locales {PACKAGE} --locales en >/dev/null 2>&1; wm size reset; wm density reset")

    failed = 0
    hung = set()
    remaining = list(chosen)
    while remaining:
        flow = remaining.pop(0)
        started = time.monotonic()
        problem = ""
        never_rests = False
        try:
            adb("logcat", "-b", "crash", "-c")
            flow()
        except (Failed, subprocess.TimeoutExpired) as found:
            problem = str(found)
        if problem and not answers():
            if flow in hung or not start_emulator_again():
                print(f"::error::{flow.__name__}: the emulator no longer answers", flush=True)
                return 1
            hung.add(flow)
            prepare()
            after_each()
            remaining.insert(0, flow)
            continue
        crash = adb("logcat", "-d", "-b", "crash", "-v", "raw")
        if f"Process: {PACKAGE}" in crash:
            print("\n".join(f"        {line}" for line in with_real_names(crash).splitlines()[:60]), flush=True)
            problem = f"the app crashed; {problem}" if problem else "the app crashed"
        if not problem:
            print(f"ok      {flow.__name__} ({time.monotonic() - started:.0f} s)", flush=True)
        else:
            failed += 1
            print(f"::error::{flow.__name__}: {problem}", flush=True)
            save(f"FAILED-{flow.__name__}")
        after_each()
    print(f"{len(chosen) - failed} of {len(chosen)} flows passed")
    return 1 if failed else 0


def main():
    if len(sys.argv) < 2:
        print(__doc__, file=sys.stderr)
        return 1
    # From Android 15 on the height an app is told holds the system's bars.
    older = int(shell("getprop ro.build.version.sdk").strip() or 0) < 35
    return run([*FLOWS, small_tablet] if older else FLOWS)


if __name__ == "__main__":
    sys.exit(main())
