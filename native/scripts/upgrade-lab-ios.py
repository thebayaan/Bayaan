#!/usr/bin/env python3
# @ai-generated
"""The update of upgrade-lab.py on an iPhone simulator: uses the React Native app, installs the
native app over it, and compares every saved item in the same way.

Maestro drives the old app by the words on its screen. What it cannot reach is written into the
app's files as the old app stores it, and the report says so.

Prerequisites (macOS with Xcode): Maestro, and both apps built for the simulator with an ad hoc
signature, because without one they have no app group.

Usage:
  ./scripts/upgrade-lab-ios.py <rn.app> <native.app> <output-dir> [<output-dir of an earlier run> [pictures]]

With an earlier run, the data that the old app saved there is used again: using it takes an hour.
"pictures" then only takes the pictures of both apps.

The exit status is that of upgrade-lab.py: 1 when something is lost or changed after the update.
"""

import hashlib
import importlib.util
import json
import re
import shutil
import sqlite3
import subprocess
import sys
import time
import wave
from pathlib import Path

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("lab", HERE / "upgrade-lab.py")
lab = importlib.util.module_from_spec(spec)
spec.loader.exec_module(lab)

BUNDLE = "com.bayaan.app"
GROUP = f"group.{BUNDLE}"
COMMON = HERE.parents[1] / ".maestro/common"
NASSER = lab.NASSER

out = Path(".")
device = ""


def run(*args, timeout=300):
    result = subprocess.run(args, capture_output=True, text=True, timeout=timeout, check=False)
    return result.stdout + result.stderr


def simctl(*args, timeout=300):
    return run("xcrun", "simctl", *args, timeout=timeout)


def picture(name):
    simctl("io", device, "screenshot", str(out / f"{name}.png"))


def maestro(name, commands, timeout=420):
    """One step in the app. The words on a button come after the name of its icon: "<icon>, Name"."""
    flow = out / "flows" / f"{name}.yaml"
    flow.parent.mkdir(exist_ok=True)
    flow.write_text(f"appId: {BUNDLE}\n---\n{commands}", encoding="utf-8")
    try:
        result = subprocess.run(
            ["maestro", "--device", device, "test", str(flow)], capture_output=True, text=True, timeout=timeout,
            check=False, cwd=out,
        )
    except subprocess.TimeoutExpired:
        lab.results.append((name, "FAILED: took too long"))
        print(f"::warning::{name} took too long", flush=True)
        return
    picture(name)
    ok = result.returncode == 0
    lab.results.append((name, "ok" if ok else "FAILED"))
    print(f"{'ok     ' if ok else '::warning::'} {name}", flush=True)
    if not ok:
        print("\n".join(result.stdout.splitlines()[-12:]), flush=True)
        try:
            hierarchy = run("maestro", "--device", device, "hierarchy", timeout=120)
        except subprocess.TimeoutExpired:
            print(f"::warning::{name}: the screen could not be read", flush=True)
            return
        (out / f"{name}.json").write_text(hierarchy, encoding="utf-8")


# The old app starts in the reader again when it was left there.
LEAVE = "- tapOn:\n    id: 'BackButton'\n    optional: true\n- waitForAnimationToEnd:\n    timeout: 4000\n"


def launch():
    return f"- runFlow: {COMMON}/launch.yaml\n"


def link(address, expected):
    return f"- runFlow:\n    file: {COMMON}/open-link.yaml\n    env:\n      LINK: '{address}'\n      EXPECT: '{expected}'\n"


def tap(words):
    return f"- tapOn: '(.*, )?{words}'\n- waitForAnimationToEnd:\n    timeout: 4000\n"


def options(surah):
    """The options button on the row of a surah."""
    return (
        launch() + link(f"bayaan://reciter/{NASSER}", "Surah Al-Fatihah.*")
        + f"- tapOn:\n    text: 'More options'\n    rightOf: 'Surah {surah}.*'\n- waitForAnimationToEnd:\n    timeout: 4000\n"
    )


def verse_sheet(page):
    return (
        launch() + link(f"bayaan://mushaf?page={page}", "Page.*")
        + "- waitForAnimationToEnd:\n    timeout: 15000\n- longPressOn:\n    point: '50%,45%'\n"
        + "- extendedWaitUntil:\n    visible: '(.*, )?Bookmark'\n    timeout: 30000\n"
    )


# ── The files ────────────────────────────────────────────────────────────────────────────────────


def container(kind):
    found = simctl("get_app_container", device, BUNDLE, kind)
    if kind == "groups":
        found = next((line.split("\t", 1)[-1] for line in found.splitlines() if line.startswith(GROUP)), "")
    path = Path(found.strip())
    if not found.strip() or not path.is_dir():
        raise SystemExit(f"no container '{kind}': {found}")
    return path


def stop():
    simctl("terminate", device, BUNDLE)
    time.sleep(2)


def keep(name):
    """A copy of everything the app has saved."""
    stop()
    target = out / "data" / name
    shutil.rmtree(target, ignore_errors=True)
    for kind in ("data", "groups"):
        shutil.copytree(
            container(kind), target / kind, symlinks=True, ignore=shutil.ignore_patterns("Caches", "tmp", ".com.apple*")
        )


def put_back(name):
    stop()
    for kind in ("data", "groups"):
        here = container(kind)
        for entry in here.iterdir():
            if entry.name.startswith(".com.apple"):
                continue
            shutil.rmtree(entry) if entry.is_dir() and not entry.is_symlink() else entry.unlink()
        shutil.copytree(out / "data" / name / kind, here, symlinks=True, dirs_exist_ok=True)
        (here / "tmp").mkdir(exist_ok=True)


def as_on_android(name):
    """The same files in the places where the comparison looks for them."""
    source, target = out / "data" / name / "data", out / "compared" / name
    shutil.rmtree(target, ignore_errors=True)
    (target / "databases").mkdir(parents=True)
    (target / "files").mkdir()
    documents, support = source / "Documents", source / "Library/Application Support"
    if (documents / "SQLite").exists():
        shutil.copytree(documents / "SQLite", target / "files/SQLite")
    for file in documents.glob("*.mp3"):
        shutil.copy(file, target / "files")
    if (documents / "user-recitations").exists():
        shutil.copytree(documents / "user-recitations", target / "files/user-recitations")
    for file in (support / "Bayaan").glob("*.db*") if (support / "Bayaan").exists() else ():
        shutil.copy(file, target / "files" / re.sub(r"^user\.db", "bayaan_user.db", file.name))
    stores = support / BUNDLE / "RCTAsyncLocalStorage_V1"
    with sqlite3.connect(target / "databases/RKStorage") as db:
        db.execute("CREATE TABLE catalystLocalStorage (key TEXT PRIMARY KEY, value TEXT)")
        manifest = stores / "manifest.json"
        for key, value in (json.loads(manifest.read_text(encoding="utf-8")) if manifest.exists() else {}).items():
            if value is None:
                # Longer values have a file of their own, named by the hash of the key.
                value = (stores / hashlib.md5(key.encode()).hexdigest()).read_text(encoding="utf-8")
            db.execute("INSERT INTO catalystLocalStorage VALUES (?, ?)", (key, value))
            if key == "player-store":
                tracks = json.loads(value)["state"].get("queue", {}).get("tracks", [])
                (target / "queue.json").write_text(json.dumps(tracks[0]["rewayatId"] if tracks else None))
    return target


def new_facts(root, facts=lab.new_facts):
    """Until something plays, the iPhone app reads the queue from the imported store of the old app."""
    found = facts(root)
    if not found["queue length"]:
        saved = dict(lab.rows(root / "files/bayaan_user.db", "SELECT key, value_json FROM user_preferences WHERE key = 'player-store'"))
        state = json.loads(saved.get("player-store", "{}")).get("state", {})
        found["queue length"] = len(state.get("queue", {}).get("tracks", []))
        found["queue place"] = state.get("queue", {}).get("currentIndex")
        found["position"] = round(state.get("playback", {}).get("position", 0) * 1000)
    return found


def write_upload():
    """An upload as the old app stores it: the file picker is not the app's own."""
    documents = container("data") / "Documents"
    (documents / "user-recitations").mkdir(exist_ok=True)
    with wave.open(str(documents / "user-recitations/lab-upload.wav"), "wb") as sound:
        sound.setnchannels(1)
        sound.setsampwidth(2)
        sound.setframerate(8000)
        sound.writeframes(b"\0\0" * 8000 * 60)
    with sqlite3.connect(documents / "SQLite/uploads.db") as db:
        db.execute(
            "INSERT INTO uploaded_recitations (id, file_path, original_filename, duration, date_added, is_personal) "
            "VALUES ('lab-upload', 'user-recitations/lab-upload.wav', 'lab-upload.wav', 60, ?, 1)",
            (int(time.time() * 1000),),
        )
    lab.results.append(("upload", "written, not used"))


def write_the_rest(name):
    """What Maestro did not reach in the old app, in the tables that the old app has created."""
    databases = out / "data" / name / "data/Documents/SQLite"
    now = int(time.time() * 1000)

    def fill(database, table, rows):
        with sqlite3.connect(databases / database) as db:
            if db.execute(f"SELECT COUNT(*) FROM {table}").fetchone()[0]:
                return
            for row in rows:
                marks = ", ".join("?" * len(row))
                db.execute(f"INSERT INTO {table} ({', '.join(row)}) VALUES ({marks})", list(row.values()))
        lab.results.append((f"{name}: {table}", "written, not used"))

    def verse(number, surah, ayah, **more):
        return {
            "id": f"lab-{number}", "verse_key": f"{surah}:{ayah}", "surah_number": surah, "ayah_number": ayah,
            "created_at": now - number, "rewayah_id": "hafs", **more,
        }

    fill("verse-annotations.db", "bookmarks", [verse(1, 2, 6), verse(2, 18, 10)])
    fill("verse-annotations.db", "highlights", [verse(3, 3, 1, color="yellow"), verse(4, 3, 2, color="green")])
    fill("verse-annotations.db", "notes", [verse(5, 4, 135, content="lab note", updated_at=now)])
    fill(
        "playlists.db", "user_playlists",
        [{"id": "lab-list", "name": "Lab list", "color": "#6366F1", "created_at": now, "updated_at": now}],
    )
    with sqlite3.connect(out / "data" / name / "data/Documents/SQLite/adhkar.db") as db:
        dhikr = db.execute("SELECT id FROM adhkar ORDER BY id LIMIT 1").fetchone()[0]
    fill("adhkar.db", "dhikr_favorites", [{"dhikr_id": dhikr, "created_at": now}])
    fill("adhkar.db", "dhikr_counts", [{"dhikr_id": dhikr, "count": 7, "last_updated": now}])
    # Absent when the step that plays in the old app failed before anything was saved.
    queue = lab.unpack(name) / "queue.json"
    rewayah = json.loads(queue.read_text(encoding="utf-8")) if queue.exists() else None
    fill(
        "playlists.db", "playlist_items",
        [
            {
                "id": f"lab-item-{surah}", "playlist_id": "lab-list", "surah_id": str(surah), "reciter_id": NASSER,
                "rewayat_id": rewayah, "order_index": surah - 1, "added_at": now,
            }
            for surah in (1, 2)
        ],
    )


def accepted_by_the_old_app(name, rn):
    """The old app starts once with that data, and what it has saved then is what gets updated."""
    simctl("uninstall", device, BUNDLE)
    simctl("install", device, rn)
    put_back(name)
    simctl("launch", device, BUNDLE)
    time.sleep(40)
    picture(f"{name}-in-the-old-app")
    keep(name)


# ── The old app ──────────────────────────────────────────────────────────────────────────────────


def use_old_app(rn):
    simctl("install", device, rn)
    maestro("welcome", launch())
    maestro("favourite", launch() + link(f"bayaan://reciter/{NASSER}", "Surah Al-Fatihah.*") + tap("Favorite"))
    maestro("love", options("Al-Fatihah") + tap("Add to Loved"))
    maestro("download", options("Al-Fatihah") + tap("Download") + "- extendedWaitUntil:\n    notVisible: '.*Downloading.*'\n    timeout: 60000\n")
    maestro(
        "playlist",
        options("Al-Fatihah") + tap("Add to Collection") + tap("Create New Playlist")
        + "- tapOn: '.*Morning Recitations.*'\n- inputText: 'Lab list'\n" + tap("Save"),
    )
    maestro("playlist-second", options("Al-Baqarah") + tap("Add to Collection") + tap("Lab list.*"))
    maestro("bookmark", verse_sheet(3) + tap("Bookmark") + LEAVE)
    maestro("highlight", verse_sheet(50) + tap("Highlight") + "- takeScreenshot: colours\n- tapOn:\n    below: 'CHOOSE COLOR'\n    index: 1\n" + LEAVE)
    maestro(
        "note",
        verse_sheet(100) + tap("Add Note") + "- tapOn: 'Write your note here.*'\n- inputText: 'lab note'\n" + tap("Save Note") + LEAVE,
    )
    maestro("dhikr", launch() + link("bayaan://adhkar", "Morning.*") + tap("Morning.*") + "- tapOn:\n    point: '50%,45%'\n" + tap("Add bookmark"))
    maestro("dark", launch() + tap("Settings") + tap("Dark"))
    maestro(
        "script",
        launch() + tap("Settings") + tap("Mushaf Settings.*")
        + "- scrollUntilVisible:\n    element: '(.*, )?IndoPak.*'\n    centerElement: true\n" + tap("IndoPak.*"),
    )
    maestro(
        "default-reciter",
        launch() + tap("Settings") + "- scrollUntilVisible:\n    element: '(.*, )?Default Reciter.*'\n" + tap("Default Reciter.*")
        + "- tapOn: '.*Search reciters.*'\n- inputText: 'Hussary'\n" + tap("Mahmoud Khalil Al-Hussary.*"),
    )
    maestro(
        "translation",
        launch() + tap("Settings") + tap("Translations.*") + tap("Abdullah Yusuf Ali.*")
        + "- waitForAnimationToEnd:\n    timeout: 25000\n" + tap("Abdullah Yusuf Ali.*"),
    )
    maestro(
        "listen",
        launch() + link(f"bayaan://reciter/{NASSER}", "Surah Al-Fatihah.*") + "- tapOn: 'Surah Al-Baqarah.*'\n"
        "- extendedWaitUntil:\n    visible: '(.*, )?Pause'\n    timeout: 60000\n- waitForAnimationToEnd:\n    timeout: 20000\n"
        + tap("Pause"),
    )
    maestro("last-page", launch() + link("bayaan://mushaf?page=293", "Page.*") + "- waitForAnimationToEnd:\n    timeout: 8000\n" + LEAVE)
    stop()
    write_upload()
    keep("rn")
    # Left in the reader, a case of its own. Not with a link: the old app then notes that it was closed.
    maestro("left-in-reader", launch() + tap("Surahs") + tap(".*Al-Baqarah.*") + "- extendedWaitUntil:\n    visible: 'Page 2.*'\n    timeout: 60000\n")
    keep("rn-reader")


# ── The update ───────────────────────────────────────────────────────────────────────────────────


def update(name, old, native, killed_after=None):
    simctl("install", device, native)
    simctl("launch", device, BUNDLE)
    if killed_after is not None:
        time.sleep(killed_after)
        run("pkill", "-9", "-f", "Bayaan.app/Bayaan")
        time.sleep(2)
        simctl("launch", device, BUNDLE)
    time.sleep(2)
    picture(f"{name}-first")
    # The queue comes back once the databases are unpacked.
    time.sleep(40)
    picture(name)
    keep(name)
    lab.compare(old, name)


def case(name, old, rn, native, killed_after=None):
    simctl("uninstall", device, BUNDLE)
    simctl("install", device, rn)
    put_back(old)
    update(name, old, native, killed_after)


def goes_on():
    """The app takes the old queue over when it plays; only then is it saved as its own."""
    maestro(
        "new-goes-on",
        "- launchApp:\n    stopApp: false\n" + link("bayaan://home", "Continue Listening.*")
        + "- tapOn:\n    text: '(.*, )?Play'\n    index: -1\n- extendedWaitUntil:\n    visible: '(.*, )?Pause'\n    timeout: 40000\n"
        + "- waitForAnimationToEnd:\n    timeout: 8000\n" + tap("Pause"),
    )
    time.sleep(5)
    keep("new-played")
    # The position has moved on since.
    lab.compare("rn", "new-played", ignored=("position",))


def tour(app):
    """The same screens in both apps, to lay next to each other as <app>-<screen>.png.

    Short flows, each from a new start, so that one that goes astray costs only its own pictures and
    can be repeated. Where only the old app has a link, the tour taps, on a word or on the place that
    both tab bars share; it scrolls last, as that makes the tab bar small."""
    still = "- waitForAnimationToEnd:\n    timeout: 5000\n"

    def shot(name):
        return f"{still}- takeScreenshot: {app}-{name}\n"

    def wait(seconds, words="nothing says this"):
        return f"- extendedWaitUntil:\n    visible: '{words}'\n    timeout: {seconds * 1000}\n    optional: true\n"

    def open_(address, name):
        # iOS asks before it hands a link to the app.
        return f"- openLink: 'bayaan://{address}'\n- tapOn:\n    text: 'Open'\n    optional: true\n{still}" + shot(name)

    def at(x, y=94, times=1):
        return f"- tapOn:\n    point: '{x}%,{y}%'\n" * times + still

    def on(words):
        return f"- tapOn:\n    text: '(.*, )?{words}'\n    optional: true\n{still}"

    home, surahs, collection, settings = (lambda x=x: at(x, times=2) for x in (15, 31, 49, 67))
    # The old app opens the reader a while after its start, on top of a link that came earlier.
    fresh = (
        "- launchApp\n" + wait(8, "Skip") + "- tapOn:\n    text: 'Skip'\n    optional: true\n"
        + wait(15, "(.*, )?Share page")
        + "- runFlow:\n    when:\n      visible: '(.*, )?Share page'\n    commands:\n    - tapOn:\n        point: '9%,10%'\n" + still
    )
    with sqlite3.connect(out / "data/rn/data/Documents/SQLite/adhkar.db") as db:
        dhikr = db.execute("SELECT id FROM adhkar WHERE category_id = '27' LIMIT 1").fetchone()[0]
    parts = {
        "collection": open_("collection/playlists", "playlists") + collection() + shot("collection")
        + on("Bookmarks.*") + shot("bookmarks") + collection() + on("Notes.*") + shot("notes"),
        "tabs": home() + shot("home") + surahs() + shot("surahs") + settings() + shot("settings")
        + on("Mushaf Settings.*") + shot("mushaf-settings"),
        "further": home() + "- swipe:\n    start: '50%,80%'\n    end: '50%,25%'\n    duration: 800\n" + shot("home-further"),
        "reciter": open_(f"reciter/{NASSER}", "reciter"),
        "adhkar": open_("adhkar", "adhkar") + open_("adhkar/morning-adhkar", "adhkar-list")
        + open_(f"adhkar/morning-adhkar/{dhikr}", "dhikr"),
        "pages": open_("mushaf/293", "page-293") + open_("mushaf/1", "page-1"),
        # The queue comes back half a minute after the start.
        # A tap on the word "Queue" opens it in neither app; the button is in the same place in both.
        "player": wait(30) + open_("player", "player") + at(86, 94) + shot("player-queue")
        + "- extendedWaitUntil:\n    visible: '.*Up Next.*'\n    timeout: 10000\n",
        # A second tap on Search would hit the keyboard.
        "search": home() + at(87) + "- tapOn:\n    text: 'Continue'\n    optional: true\n" + shot("search-empty")
        + "- tapOn:\n    text: '(.*, )?Search surahs, reciters or ayahs'\n    optional: true\n- inputText: 'Nasser'\n"
        + "- tapOn:\n    text: 'Continue'\n    optional: true\n" + shot("search"),
        # From here on it changes what is saved; every case puts the data back first.
        "light": home() + settings() + on("Light") + shot("light-settings") + home() + shot("light-home")
        + collection() + shot("light-collection") + open_("mushaf/293", "light-page"),
        "list": home() + settings() + on("Mushaf Settings.*") + on("List.*") + shot("light-mushaf-settings")
        + open_("mushaf/293", "light-verse-list"),
    }
    for part, commands in parts.items():
        names = [f"{line.split(': ')[1]}.png" for line in commands.splitlines() if "takeScreenshot" in line]
        for _ in range(2):
            maestro(f"{app}-tour-{part}", fresh + commands, timeout=600)
            # Newer versions of Maestro keep the pictures of a flow in their own folder.
            for name in names:
                for found in (Path.home() / ".maestro/tests").rglob(name):
                    shutil.copy(found, out / name)
            if all((out / name).exists() for name in names):
                break
    print(f"{len(list(out.glob(f'{app}-*.png')))} pictures of the {app} app", flush=True)


def look_around():
    # The native app has no link to its bookmarks, and the Collection page already says "Bookmarks".
    bookmarks = tap("Bookmarks.*") + "- extendedWaitUntil:\n    visible: '.*[0-9]+ bookmarks?'\n    timeout: 30000\n"
    for name, address, expected, then in (
        ("home", "bayaan://home", "Continue Listening.*", ""),
        ("collection", "bayaan://collection", "Playlists.*", ""),
        ("bookmarks", "bayaan://collection", "Playlists.*", bookmarks),
        ("surahs", "bayaan://surahs", "Al-Fatihah.*", ""),
        ("saved-adhkar", "bayaan://adhkar/saved", "Saved.*", ""),
        ("page-50", "bayaan://mushaf?page=50", ".*[Pp]age.*", ""),
    ):
        maestro(f"look-{name}", "- launchApp:\n    stopApp: false\n" + link(address, expected) + then)
    for section, words in (("Downloads", ".*Al-Fatihah.*"), ("Uploads", ".*lab-upload.*")):
        maestro(
            f"look-plays-{section.lower()}",
            "- launchApp\n" + link("bayaan://collection", "Playlists.*") + tap(f"{section}.*") + f"- tapOn: '{words}'\n"
            "- extendedWaitUntil:\n    visible: '(.*, )?Pause'\n    timeout: 40000\n",
        )


def main():
    global out, device
    if len(sys.argv) not in (4, 5, 6):
        print(__doc__, file=sys.stderr)
        return 1
    rn, native = sys.argv[1:3]
    out = Path(sys.argv[3]).resolve()
    out.mkdir(parents=True, exist_ok=True)
    lab.walk.out = out
    lab.unpack, lab.new_facts = as_on_android, new_facts
    runtimes = json.loads(run("xcrun", "simctl", "list", "devices", "available", "-j"))["devices"]
    version = lambda name: [int(part) for part in re.findall(r"\d+", name.split("SimRuntime.")[-1])]
    newest = max((r for r in runtimes if "iOS" in r and any("iPhone" in d["name"] for d in runtimes[r])), key=version)
    chosen = min((d for d in runtimes[newest] if "iPhone" in d["name"]), key=lambda d: d["name"] != "iPhone 17 Pro")
    device = chosen["udid"]
    print(chosen["name"], newest, flush=True)
    simctl("boot", device)
    simctl("bootstatus", device, "-b", timeout=600)
    try:
        if len(sys.argv) > 4:
            for name in ("rn", "rn-reader"):
                shutil.copytree(Path(sys.argv[4]) / "data" / name, out / "data" / name, symlinks=True)
        else:
            use_old_app(rn)
        for name in ("rn", "rn-reader"):
            write_the_rest(name)
            accepted_by_the_old_app(name, rn)
            if name == "rn":
                tour("old")
                if sys.argv[5:] == ["pictures"]:
                    break
        if sys.argv[5:] == ["pictures"]:
            case("last", "rn", rn, native)
            tour("new")
            return lab.exit_status()
        case("new", "rn", rn, native)
        simctl("launch", device, BUNDLE)
        time.sleep(15)
        keep("new-second")
        lab.compare("rn", "new-second")
        goes_on()
        case("reader", "rn-reader", rn, native)
        for seconds in (0.5, 1.0, 1.5, 2.5, 4.0):
            case(f"killed-{seconds}", "rn", rn, native, seconds)
        case("last", "rn", rn, native)
        tour("new")
        case("last", "rn", rn, native)
        look_around()
    finally:
        shutil.rmtree(out / "compared", ignore_errors=True)
        (out / "steps.txt").write_text("\n".join(f"{n}: {r}" for n, r in lab.results) + "\n", encoding="utf-8")
        simctl("shutdown", device)
    return lab.exit_status()


if __name__ == "__main__":
    sys.exit(main())
