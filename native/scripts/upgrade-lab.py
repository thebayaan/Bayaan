#!/usr/bin/env python3
# @ai-generated
"""Uses the React Native app as a person does, updates it to the native app, and compares.

The data of the old app is copied after the first part, so the harder cases (killed during the
import, no network, ...) start from the same data without using the old app again.

Prerequisites: `adb` on the PATH and one emulator that allows `adb root`.

Usage:
  ./scripts/upgrade-lab.py <rn.apk> <native.apk> <output-dir> [rn.tar]

With the rn.tar of an earlier run the old app is not used again, and only the cases with a full disk run.

Output: screenshots, element trees, logs, and the data directories before and after the update.

The exit status is 1 when something that the old app saved is lost or changed after the update. A step
that could not use an app only warns.
"""

import contextlib
import hashlib
import importlib.util
import json
import re
import shutil
import sqlite3
import subprocess
import sys
import time
import xml.etree.ElementTree as ElementTree
from pathlib import Path

spec = importlib.util.spec_from_file_location("walk", Path(__file__).with_name("walk-android.py"))
walk = importlib.util.module_from_spec(spec)
spec.loader.exec_module(walk)

PACKAGE = walk.PACKAGE
DATA = f"/data/data/{PACKAGE}"
NATIVE_ACTIVITY = walk.ACTIVITY
Failed, shell, adb, find, tap, save = walk.Failed, walk.shell, walk.adb, walk.find, walk.tap, walk.save

NASSER = "bcaade68-f0c8-4d6b-b3b6-725515bbd952"
# The animated Home screen of the old app has no readable tree: its tabs are tapped by place.
TABS = {"Home": 150, "Surahs": 345, "Search": 540, "Collection": 735, "Settings": 930}

results = []
# The lines of the comparisons that make the run fail.
failures = []


def exit_status():
    """1 if a comparison found something lost or changed. Those lines are said again, at the end."""
    for line in failures:
        print(f"::error::{line}", flush=True)
    return 1 if failures else 0


def step(name, action):
    try:
        action()
        results.append((name, "ok"))
        print(f"ok      {name}", flush=True)
    except (Failed, subprocess.TimeoutExpired, IndexError) as problem:
        results.append((name, f"FAILED: {problem}"))
        print(f"::warning::{name}: {problem}", flush=True)
        save("FAILED-" + re.sub(r"\W+", "-", name))


# ── The device ───────────────────────────────────────────────────────────────────────────────────


def install(apk, *flags):
    result = subprocess.run(["adb", "install", *flags, apk], capture_output=True, text=True, timeout=600, check=False)
    if result.returncode:
        raise SystemExit(f"could not install {apk}: {result.stdout[-400:]} {result.stderr[-400:]}")


def start_old():
    shell(f"am start -W -n {PACKAGE}/.MainActivity")


def stop():
    shell(f"am force-stop {PACKAGE}")


def pull_data(name):
    """Copies the app's own files to the output directory. The copy stays on the device too."""
    shell(f"tar -cf /data/local/tmp/{name}.tar -C /data/data --exclude='{PACKAGE}/cache' {PACKAGE}", timeout=300)
    subprocess.run(
        ["adb", "pull", f"/data/local/tmp/{name}.tar", str(walk.out / f"{name}.tar")],
        capture_output=True, timeout=300, check=False,
    )


def restore_data(name):
    """Puts a copy of the data back as the files of the app that is installed now."""
    stop()
    owner = shell(f"stat -c %u:%g {DATA}").strip()
    shell(f"rm -rf {DATA}/* && tar -xf /data/local/tmp/{name}.tar -C /data/data", timeout=300)
    shell(f"chown -R {owner} {DATA} && restorecon -RF {DATA}", timeout=120)


def nodes():
    try:
        return list(ElementTree.fromstring(walk.read_tree()).iter("node"))
    except ElementTree.ParseError:
        return []


def bounds(node):
    return tuple(map(int, re.findall(r"-?\d+", node.get("bounds", "[0,0][0,0]"))))


def tap_at(x, y, pause=1.5):
    shell(f"input tap {x} {y}")
    time.sleep(pause)


def tab(name):
    tap_at(TABS[name], 2240, 3)


def scroll_to(wanted, times=8):
    for _ in range(times):
        if walk.shows(wanted):
            return
        shell("input swipe 540 1700 540 900 400")
        time.sleep(1.5)
    raise Failed(f"nothing on the page says '{getattr(wanted, 'pattern', wanted)}'")


# ── The old app ──────────────────────────────────────────────────────────────────────────────────


def surah_options(surah):
    """Opens the options of a row on the page of a reciter."""
    row = find(re.compile(rf"^Surah {surah},"))
    buttons = [e for e in walk.elements() if e.says("More options")]
    x, y = min((b.center for b in buttons), key=lambda c: abs(c[1] - row.center[1]))
    tap_at(x, y, 2.5)


def open_nasser():
    walk.open_link(f"bayaan://reciter/{NASSER}")
    find(re.compile("^Surah Al-Fatihah,"), 30)


def favourite():
    open_nasser()
    save("rn-reciter")
    tap("Favorite")


def love():
    open_nasser()
    surah_options("Al-Fatihah")
    save("rn-surah-options")
    tap("Add to Loved")


def download():
    open_nasser()
    surah_options("Al-Fatihah")
    tap("Download")
    time.sleep(15)
    save("rn-download")


def playlist():
    open_nasser()
    surah_options("Al-Fatihah")
    tap("Add to Collection")
    save("rn-select-playlist")
    tap("Create New Playlist")
    tap(re.compile("Morning Recitations"))
    walk.type_text("Lab list")
    save("rn-playlist-name")
    tap("Save")


def playlist_second():
    open_nasser()
    surah_options("Al-Baqarah")
    tap("Add to Collection")
    tap(re.compile("^Lab list"))
    time.sleep(2)
    save("rn-playlist-second")


def verse_sheet(page):
    walk.open_link(f"bayaan://mushaf?page={page}")
    find(re.compile(rf"^Page {page}\b"), 30)
    time.sleep(3)
    shell("input swipe 540 1000 540 1000 900")
    find("Play from Here")


def leave_reader():
    """The old app starts in the reader again when it was left there."""
    time.sleep(2)
    walk.back()
    time.sleep(2)


def bookmark():
    verse_sheet(3)
    save("rn-verse-sheet")
    tap("Bookmark")
    leave_reader()


def highlight():
    verse_sheet(50)
    tap("Highlight")
    find("CHOOSE COLOR")
    save("rn-highlight")
    top = next(bounds(n)[3] for n in nodes() if n.get("text") == "CHOOSE COLOR")
    colours = [bounds(n) for n in nodes() if n.get("clickable") == "true" and bounds(n)[1] >= top]
    left, upper, right, lower = colours[1]
    tap_at((left + right) // 2, (upper + lower) // 2, 2)
    leave_reader()


def note():
    verse_sheet(100)
    tap("Add Note")
    tap("Write your note here...")
    walk.type_text("lab note")
    save("rn-note")
    tap("Save Note")
    leave_reader()


def dhikr():
    walk.open_link("bayaan://adhkar")
    tap("Morning")
    time.sleep(3)
    save("rn-morning")
    cards = [n for n in nodes() if n.get("clickable") == "true" and bounds(n)[3] - bounds(n)[1] > 250]
    left, upper, right, lower = bounds(cards[0])
    tap_at((left + right) // 2, (upper + min(lower, 1900)) // 2, 4)
    save("rn-dhikr")
    tap(re.compile("(?i)add.*(bookmark|saved)|^save"))
    save("rn-dhikr-saved")


def upload():
    # A real recording: the one that the old app has downloaded.
    shell(f"cp {DATA}/files/001_*.mp3 /sdcard/Download/lab-upload.mp3")
    shell("content call --uri content://media --method scan_file --arg /sdcard/Download/lab-upload.mp3")
    time.sleep(3)
    tab("Collection")
    tap("Add to Collection")
    tap("Upload Recitation")
    time.sleep(4)
    tap("Show roots")
    tap("Downloads")
    time.sleep(2)
    save("rn-picker")
    # Not the label of the preview button, which holds the name too.
    tap(re.compile(r"^lab-upload\.mp3$"), 30)
    time.sleep(8)
    save("rn-upload")
    if "lab-upload" not in saved_uploads():
        raise Failed("the old app has no upload")


def share(name, activity):
    """Shares a file with the app. The uri is the data too: `am` grants access only to that, and only
    for a user that may read the file, which root is not."""
    shell(f"cp /sdcard/Download/lab-upload.mp3 /sdcard/Download/{name}.mp3")
    shell(f"content call --uri content://media --method scan_file --arg /sdcard/Download/{name}.mp3")
    time.sleep(3)
    listed = shell("content query --uri content://media/external/audio/media --projection _id:_display_name")
    found = re.search(rf"_id=(\d+), _display_name={name}", listed)
    if not found:
        raise Failed(f"the media store does not list {name}")
    uri = f"content://media/external/audio/media/{found.group(1)}"
    shell(
        f"su 2000 am start -W -a android.intent.action.SEND -d {uri} -t audio/mpeg --eu android.intent.extra.STREAM {uri} "
        f"--grant-read-uri-permission -n {activity}"
    )
    time.sleep(10)
    save(f"shared-{name}")
    if name not in saved_uploads():
        raise Failed("nothing was imported")


def saved_uploads():
    """The names of the uploads in either app, read from copies of the databases."""
    return shell(
        "rm -rf /data/local/tmp/u; mkdir /data/local/tmp/u; "
        f"cp {DATA}/files/SQLite/uploads.db* {DATA}/files/bayaan_user.db* /data/local/tmp/u/ 2>/dev/null; "
        "sqlite3 /data/local/tmp/u/uploads.db 'SELECT original_filename FROM uploaded_recitations' 2>/dev/null; "
        "[ -s /data/local/tmp/u/bayaan_user.db ] && "
        "sqlite3 /data/local/tmp/u/bayaan_user.db 'SELECT original_filename FROM user_uploads' 2>/dev/null"
    )


def share_old():
    share("shared-old", f"{PACKAGE}/.MainActivity")


def listen():
    """Plays on from the second surah, so that a queue, a place in it and a position are saved."""
    open_nasser()
    tap(re.compile("^Surah Al-Baqarah,"))
    time.sleep(30)
    save("rn-playing")
    (walk.out / "rn-media-session.txt").write_text(shell("dumpsys media_session"), encoding="utf-8")
    shell("cmd media_session dispatch pause")
    time.sleep(4)
    save("rn-paused")
    print("        ", walk.media(), flush=True)


def old_settings():
    tab("Settings")
    save("rn-settings")
    tap("Dark")
    tap("Mushaf Settings")
    save("rn-mushaf-settings")
    scroll_to("IndoPak")
    tap("IndoPak")
    save("rn-font")
    walk.back()
    scroll_to("Default Reciter")
    tap("Default Reciter")
    tap("Search reciters...")
    walk.type_text("Husary")
    save("rn-default-reciter")
    tap(re.compile("^Mahmoud Khalil Al-Hussary"))
    save("rn-default-reciter-chosen")


def translation():
    tab("Settings")
    tap("Translations & Tafaseer")
    tap("Abdullah Yusuf Ali")
    time.sleep(25)
    save("rn-translation-downloaded")
    tap("Abdullah Yusuf Ali")
    time.sleep(2)
    save("rn-translation-chosen")


def last_page():
    walk.open_link("bayaan://mushaf?page=293")
    find(re.compile(r"^Page 293\b"), 30)
    time.sleep(4)
    leave_reader()


def collection():
    tab("Collection")
    save("rn-collection")


def restarted(action):
    """A sheet that stayed open must not spoil the next step."""

    def run():
        time.sleep(2)
        stop()
        start_old()
        time.sleep(9)
        action()

    return run


def use_old_app(rn):
    install(rn, "-r", "-g")
    start_old()
    time.sleep(30)
    step("welcome", lambda: tap("Skip", 60))
    for action in (
        favourite, love, playlist, playlist_second, download, bookmark, highlight, note, dhikr, old_settings, translation,
        listen, last_page, upload, share_old, collection,
    ):
        step(action.__name__, restarted(action))
    step("widget", place_widget)
    time.sleep(3)
    stop()
    pull_data("rn")
    step("old app left in the reader", left_in_reader)
    restore_data("rn")
    step("old app in Arabic", in_arabic)
    restore_data("rn")


def place_widget():
    """Puts one of the old app's widgets on the home screen."""
    shell("input keyevent KEYCODE_HOME")
    time.sleep(2)
    shell("input swipe 540 1100 540 1100 1200")
    tap("Widgets")
    time.sleep(3)
    save("widget-picker")
    tap(re.compile("^Search"))
    walk.type_text("Bayaan")
    time.sleep(2)
    if walk.shows(re.compile("^Bayaan")):
        tap(re.compile("^Bayaan"), kind="TextView")
    time.sleep(2)
    save("widget-list")
    tap(re.compile("Continue Listening"))
    if walk.shows(re.compile("^Add")):
        tap(re.compile("^Add"))
    time.sleep(4)
    save("widget-placed")
    if PACKAGE not in shell("dumpsys appwidget | grep -A200 '^Widgets:'"):
        raise Failed("no widget was placed")


def left_in_reader():
    start_old()
    time.sleep(9)
    # Not with a link: the old app then notes that the reader was closed.
    tab("Surahs")
    tap(re.compile("Al-Baqarah"), 40)
    find(re.compile(r"^Page 2\b"), 30)
    time.sleep(4)
    stop()
    pull_data("rn-reader")


def in_arabic():
    start_old()
    time.sleep(9)
    tab("Settings")
    scroll_to("Language")
    tap("Language")
    tap("العربية")
    save("rn-arabic-asked")
    if walk.shows(re.compile("(?i)^restart$")):
        tap(re.compile("(?i)^restart$"))
    time.sleep(12)
    save("rn-arabic")
    stop()
    pull_data("rn-arabic")


# ── What is saved ────────────────────────────────────────────────────────────────────────────────


def unpack(name):
    """The files of a copy, without the ones the app brings along."""
    target = walk.out / "files" / name
    shutil.rmtree(target, ignore_errors=True)
    target.mkdir(parents=True)
    subprocess.run(
        ["tar", "-xf", str(walk.out / f"{name}.tar"), "-C", str(target), "--exclude=*/bayaan_data", "--exclude=*/app_webview"],
        check=False, capture_output=True,
    )
    return target / PACKAGE


def rows(database, query):
    if not database.exists():
        return []
    with contextlib.closing(sqlite3.connect(database)) as db:
        return db.execute(query).fetchall()


def store(root, name):
    found = rows(root / "databases/RKStorage", f"SELECT value FROM catalystLocalStorage WHERE key = '{name}'")
    return json.loads(found[0][0]).get("state", {}) if found else {}


def old_facts(root):
    annotations, playlists = root / "files/SQLite/verse-annotations.db", root / "files/SQLite/playlists.db"
    player, mushaf = store(root, "player-store"), store(root, "mushaf-settings")
    queue = player.get("queue", {})
    renderers = {"dk_v1": "Madani1405", "dk_v2": "Madani1421", "dk_indopak": "IndoPak", "qcf_v2": "QcfV2"}
    return {
        "bookmarks": rows(annotations, "SELECT verse_key, created_at FROM bookmarks ORDER BY 1"),
        "highlights": rows(annotations, "SELECT id, verse_key, created_at FROM highlights ORDER BY 1"),
        "notes": rows(annotations, "SELECT verse_key, content FROM notes ORDER BY 1"),
        "playlists": rows(playlists, "SELECT id, name, color FROM user_playlists ORDER BY 1"),
        "playlist surahs": rows(
            playlists,
            "SELECT playlist_id, order_index, CAST(surah_id AS INTEGER), reciter_id, rewayat_id FROM playlist_items ORDER BY 1, 2",
        ),
        "uploads": rows(root / "files/SQLite/uploads.db", "SELECT original_filename FROM uploaded_recitations ORDER BY 1"),
        "saved adhkar": rows(root / "files/SQLite/adhkar.db", "SELECT dhikr_id FROM dhikr_favorites ORDER BY 1"),
        "dhikr counts": rows(root / "files/SQLite/adhkar.db", "SELECT dhikr_id, count FROM dhikr_counts WHERE count > 0 ORDER BY 1"),
        "loved": sorted((t["reciterId"], int(t["surahId"])) for t in store(root, "loved-tracks-store").get("tracks", [])),
        "favourite reciters": sorted(store(root, "player-favorite-reciters-storage").get("favoriteReciterIds", [])),
        "downloads": sorted((d["reciterId"], int(d["surahId"])) for d in store(root, "downloads-store").get("downloads", [])),
        "translations": rows(root / "files/SQLite/translations.db", "SELECT identifier, COUNT(*) FROM translations GROUP BY 1 ORDER BY 1"),
        "recently played": sorted(
            (t["reciter"]["id"], t["surah"]["id"]) for t in store(root, "player-recently-played-storage").get("recentTracks", [])
        ),
        "queue length": len(queue.get("tracks", [])),
        "queue place": queue.get("currentIndex"),
        "position": round(player.get("playback", {}).get("position", 0) * 1000),
        "last page": (mushaf.get("recentPages") or [{}])[0].get("page"),
        "recent pages": [r["page"] for r in mushaf.get("recentPages", [])],
        "appearance": store(root, "theme-storage").get("themeMode"),
        "script": renderers.get(mushaf.get("mushafRenderer")),
        "translation": mushaf.get("selectedTranslationId"),
        "default reciter": store(root, "reciter-storage").get("defaultReciterId"),
    }


def new_facts(root):
    user = root / "files/bayaan_user.db"
    saved = dict(rows(user, "SELECT key, value_json FROM user_preferences"))
    settings = json.loads(saved.get("app:settings:v1", "{}"))
    session = json.loads(saved.get("mushaf:session:v1", "{}"))
    queue = json.loads(saved.get("bayaan.mainPlayerSession.v1", "[]"))
    place = json.loads(saved.get("bayaan.mainPlayerSession.place.v1", "{}"))
    # Before the player has opened, the queue is still in one piece.
    if isinstance(queue, dict):
        place = {"index": queue.get("currentIndex"), "positionMs": queue.get("positionMs")}
        queue = queue.get("tracks", [])
    return {
        "bookmarks": rows(user, "SELECT verse_key, created_at_ms FROM bookmarks ORDER BY 1"),
        "highlights": rows(user, "SELECT id, verse_key, created_at_ms FROM verse_highlights ORDER BY 1"),
        "notes": rows(user, "SELECT verse_key, body FROM verse_notes ORDER BY 1"),
        "playlists": rows(user, "SELECT id, name, color FROM playlists ORDER BY 1"),
        "playlist surahs": rows(
            user, "SELECT playlist_id, order_index, surah_number, reciter_id, rewayat_id FROM playlist_items ORDER BY 1, 2"
        ),
        "uploads": rows(user, "SELECT original_filename FROM user_uploads ORDER BY 1"),
        "saved adhkar": rows(user, "SELECT dhikr_id FROM favorite_adhkar ORDER BY 1"),
        "dhikr counts": rows(user, "SELECT dhikr_key, count FROM tasbih_daily_counts WHERE count > 0 ORDER BY 1"),
        "loved": sorted(rows(user, "SELECT reciter_id, surah_number FROM favorite_surahs")),
        "favourite reciters": sorted(r[0] for r in rows(user, "SELECT reciter_id FROM favorite_reciters")),
        "downloads": sorted(rows(user, "SELECT reciter_id, surah_number FROM downloaded_surahs")),
        "translations": rows(
            root / "files/translations.db",
            # The other two come with the app.
            "SELECT identifier, COUNT(*) FROM translations WHERE identifier NOT IN ('saheeh', 'clear-quran') GROUP BY 1 ORDER BY 1",
        ),
        "recently played": sorted(rows(user, "SELECT reciter_id, surah_number FROM listening_history")),
        "queue length": len(queue),
        "queue place": place.get("index"),
        "position": place.get("positionMs"),
        "last page": session.get("page"),
        "recent pages": [r["page"] for r in json.loads(saved.get("mushaf.recentPages", "[]"))],
        "appearance": settings.get("appearance_mode"),
        "script": settings.get("mushaf_script"),
        "translation": (settings.get("active_translation_ids") or [None])[0],
        "default reciter": settings.get("default_reciter_id"),
    }


def files_are_there(root):
    """Every saved recording has its file, in the place where the new app looks for it."""
    user, missing = root / "files/bayaan_user.db", []
    for (path,) in rows(user, "SELECT local_path FROM downloaded_surahs"):
        if not (root / "files" / Path(path).name).exists():
            missing.append(path)
    for (path,) in rows(user, "SELECT local_path FROM user_uploads"):
        if not (root / "files/user-recitations" / Path(path).name).exists():
            missing.append(path)
    return missing


def old_files(root):
    """The hashes of everything the old app has saved."""
    kept = [root / "databases/RKStorage"]
    for folder in ("SQLite", "mmkv", "user-recitations"):
        kept += [f for f in (root / "files" / folder).glob("*") if f.is_file() and not f.name.endswith("-shm")]
    kept += (root / "files").glob("*.mp3")
    return {str(f.relative_to(root)): hashlib.sha256(f.read_bytes()).hexdigest() for f in kept if f.exists()}


def compare(old, new, ignored=()):
    updated, original = unpack(new), unpack(old)
    kept, now = old_files(original), old_files(updated)
    changed = [name for name, content in kept.items() if now.get(name) != content]
    results.append((f"{new}: files of the old app", "unchanged" if not changed else f"CHANGED {changed}"))
    files = [f"{'CHANGED' if name in now else 'LOST'} the file {name}" for name in changed]
    lines = [] if kept else ["LOST the copy of the old app's data: it holds none of its files"]
    try:
        before, after = old_facts(original), new_facts(updated)
        for name, wanted in before.items():
            # What the old app never saved cannot be lost: a step that did not get there leaves nothing.
            nothing = wanted in (None, []) or (name.startswith(("queue", "position")) and not before["queue length"])
            same = wanted == after[name] or name in ignored
            mark = "ok  " if same else "--  " if nothing else "LOST"
            lines.append(f"{mark} {name}: {wanted}" + ("" if same else f"  ->  {after[name]}"))
        lines += [f"LOST the file {path}" for path in files_are_there(updated)]
    except sqlite3.Error as problem:
        lines.append(f"LOST the database cannot be read ({problem})")
    lost = [line for line in lines if line.startswith("LOST")]
    results.append((f"{old} -> {new}", "ok" if not lost else f"{len(lost)} LOST"))
    failures.extend(f"{old} -> {new}: {line}" for line in files + lost)
    lines = [f"== {old} -> {new}", *files, *lines]
    with open(walk.out / "comparison.txt", "a", encoding="utf-8") as report:
        report.write("\n".join(lines) + "\n")
    print("\n".join(line[:300] for line in lines), flush=True)


# ── The update ───────────────────────────────────────────────────────────────────────────────────


def start_new():
    shell(f"am start -W -n {NATIVE_ACTIVITY}")


def update(native):
    install(native, "-r", "-d", "-g")
    start_new()
    for second in (1, 3, 8):
        time.sleep(second)
        save(f"new-after-{second}")
    step("the new app opens", lambda: find("Settings", 120))
    time.sleep(10)
    save("new-open")


def plays(name):
    """The media session plays `name` and moves on."""
    first = walk.wait_for_media(walk.PLAYING, 30)
    time.sleep(6)
    second = walk.media()
    print(f"         {first} -> {second}", flush=True)
    if name not in first[2]:
        raise Failed(f"it plays {first[2]}")
    if second[1] <= first[1] and second[0] != walk.PLAYING:
        raise Failed(f"it stands still at {second[1]}")


def play_from(section, row, title):
    def run():
        walk.open_tab("Collection")
        tap(re.compile(rf"^{section}"))
        tap(re.compile(row))
        save(f"plays-{section.lower()}")
        plays(title)
        shell("cmd media_session dispatch pause")

    return run


def goes_on():
    """The mini player goes on where the old app stopped."""
    walk.open_link("bayaan://settings")
    tap("Play")
    state = walk.wait_for_media(walk.PLAYING, 60)
    save("goes-on")
    print("        ", state, flush=True)
    wanted = old_facts(unpack("rn"))["position"]
    if not wanted - 2000 <= state[1] <= wanted + 60000:
        raise Failed(f"it plays from {state[1]} ms, not from {wanted}")
    shell("cmd media_session dispatch pause")


def widget_is_there():
    shell("input keyevent KEYCODE_HOME")
    time.sleep(4)
    save("widget-after")
    (walk.out / "widgets.txt").write_text(shell("dumpsys appwidget"), encoding="utf-8")
    if not walk.shows(re.compile("(?i)Al-Baqarah|Nasser")):
        raise Failed("the widget shows no recitation")


def saved_dhikr():
    walk.open_link("bayaan://adhkar/saved")
    time.sleep(3)
    save("new-saved-adhkar")
    if not walk.shows(re.compile("^1 adhkar")):
        raise Failed("no saved dhikr is shown")


def look_around():
    for name in ("home", "collection", "settings", "surahs"):
        walk.open_link(f"bayaan://{name}")
        time.sleep(4)
        save(f"new-{name}")
    for section in ("Playlists", "Reciters", "Loved", "Downloads", "Bookmarks", "Notes", "Uploads"):

        def look(section=section):
            walk.open_tab("Collection")
            scroll_to(re.compile(rf"^{section}"))
            tap(re.compile(rf"^{section}"))
            time.sleep(2)
            save(f"new-{section.lower().replace(' ', '-')}")

        step(f"new: {section}", look)


def case(name, old, native, rn, start=start_new):
    """The update once more, from a copy of the old app's data."""
    if not (walk.out / f"{old}.tar").exists():
        # The step in the old app that makes this copy failed.
        results.append((name, f"SKIPPED: there is no copy '{old}'"))
        print(f"::warning::{name} skipped: there is no copy '{old}' of the old app's data", flush=True)
        return
    adb("uninstall", PACKAGE)
    install(rn, "-r", "-g")
    restore_data(old)
    install(native, "-r", "-d", "-g")
    start()
    step(f"{name} opens", lambda: find(re.compile("^(Settings|الإعدادات|Mushaf settings|إعدادات المصحف)$"), 90))
    # The queue comes back once the app has unpacked its databases, which takes long here.
    try:
        find(re.compile("^(Play|تشغيل)$"), 180)
    except Failed:
        print("         the player did not come back within three minutes", flush=True)
    time.sleep(8)
    save(name)
    stop()
    pull_data(name)
    compare(old, name)
    # The whole copy is large, and the comparison has read it.
    database = walk.out / "files" / name / PACKAGE / "files/bayaan_user.db"
    if database.exists():
        shutil.copy(database, walk.out / f"{name}.db")
    (walk.out / f"{name}.tar").unlink()
    shutil.rmtree(walk.out / "files" / name)
    shell(f"rm -f /data/local/tmp/{name}.tar")


def killed_after(seconds):
    def start():
        shell(f"am start -n {NATIVE_ACTIVITY} >/dev/null; sleep {seconds}; kill -9 $(pidof {PACKAGE})")
        # From a copy: a root shell that opens the database itself would leave files that are not the app's.
        journal = shell(
            f"rm -rf /data/local/tmp/j; mkdir /data/local/tmp/j; cp {DATA}/files/bayaan_user.db* /data/local/tmp/j/ 2>&1; "
            "[ -s /data/local/tmp/j/bayaan_user.db ] && sqlite3 /data/local/tmp/j/bayaan_user.db "
            "\"SELECT COUNT(*) FROM migration_journal; SELECT value FROM user_meta WHERE key = 'migration_v2_live_hydration'\" 2>&1"
        )
        print(f"         killed after {seconds} s; stages and state: {journal.split()[:12]}", flush=True)
        start_new()

    return start


def leave_free(megabytes):
    """Fills the disk but for so much."""
    free = int(shell("df -k /data | tail -1 | awk '{print $4}'").strip() or 0)
    shell(f"fallocate -l {max(free - megabytes * 1000, 0)}K /data/local/tmp/filler", timeout=300)
    left = shell("df -k /data | tail -1 | awk '{print $4}'").strip()
    print(f"         {int(left or 0) // 1000} MB free", flush=True)


def make_room():
    shell("rm -f /data/local/tmp/filler*")


def words():
    return [e.text for e in walk.elements() if e.text]


BUTTON = re.compile("^(Retry|Try again)$")


def with_full_disk(name, megabytes, seconds=None, way="button"):
    """The first start with `megabytes` free, or with the disk filled after `seconds`. Then there is
    room again, and the person presses the button, starts the app anew or restarts the phone."""

    def start():
        if seconds is None:
            leave_free(megabytes)
            start_new()
        else:
            shell(f"am start -n {NATIVE_ACTIVITY} >/dev/null; sleep {seconds}")
            leave_free(megabytes)
        time.sleep(25)
        save(f"{name}-while-full")
        print(f"         while full: {words()[:6]}", flush=True)
        if not shell(f"pidof {PACKAGE}").strip():
            results.append((name, "CRASHED while the disk was full"))
        make_room()
        time.sleep(3)
        if way == "restart":
            adb("reboot")
            time.sleep(20)
            subprocess.run(
                ["adb", "wait-for-device", "shell", 'while [ "$(getprop sys.boot_completed)" != 1 ]; do sleep 2; done'],
                timeout=420, check=False,
            )
            adb("root")
            time.sleep(5)
            adb("wait-for-device")
            shell("input keyevent 82")
            time.sleep(15)
        if way != "button":
            stop()
            start_new()
            return
        for attempt in range(1, 4):
            if not walk.shows(BUTTON):
                break
            tap(BUTTON)
            time.sleep(12)
            print(f"         after pressing the button {attempt} times: {words()[:6]}", flush=True)
        if not shell(f"pidof {PACKAGE}").strip():
            start_new()

    return start


def fill_the_disk(rn, native):
    """Every way to meet a full disk on the day of the update, from saved data of the old app."""
    adb("push", str(walk.out / "rn.tar"), "/data/local/tmp/rn.tar", timeout=300)
    for name, megabytes, seconds, way in (
        ("full-0-button", 0, None, "button"),
        ("full-0-new-start", 0, None, "new start"),
        ("full-0-restart", 0, None, "restart"),
        ("full-5-button", 5, None, "button"),
        ("full-20-button", 20, None, "button"),
        ("full-35-button", 35, None, "button"),
        ("full-60-button", 60, None, "button"),
        ("full-120-button", 120, None, "button"),
        ("full-120-new-start", 120, None, "new start"),
        ("full-200-button", 200, None, "button"),
        ("full-300-button", 300, None, "button"),
        ("import-filled-button", 0, 1.5, "button"),
        ("import-filled-new-start", 0, 2.0, "new start"),
        ("unpacking-filled-button", 0, 6, "button"),
        ("unpacking-filled-new-start", 0, 6, "new start"),
    ):
        print(f"── {name}", flush=True)
        case(name, "rn", native, rn, with_full_disk(name, megabytes, seconds, way))


def without_network():
    shell("svc wifi disable; svc data disable")
    time.sleep(4)
    start_new()


def main():
    if len(sys.argv) not in (4, 5):
        print(__doc__, file=sys.stderr)
        return 1
    rn, native = sys.argv[1:3]
    walk.out = Path(sys.argv[3])
    walk.out.mkdir(parents=True, exist_ok=True)
    adb("root")
    time.sleep(3)
    adb("wait-for-device")
    shell("logcat -G 16M")

    try:
        if len(sys.argv) == 5:
            shutil.copy(sys.argv[4], walk.out / "rn.tar")
            fill_the_disk(rn, native)
        else:
            run(rn, native)
    finally:
        (walk.out / "logcat.txt").write_text(adb("logcat", "-d", timeout=120), encoding="utf-8")
        shutil.rmtree(walk.out / "files", ignore_errors=True)
        (walk.out / "steps.txt").write_text("\n".join(f"{n}: {r}" for n, r in results) + "\n", encoding="utf-8")
    return exit_status()


def run(rn, native):
    use_old_app(rn)
    update(native)
    step("widget after the update", widget_is_there)
    look_around()
    step("saved adhkar", saved_dhikr)
    stop()
    pull_data("new")
    start_new()
    step("the second start", lambda: find("Settings", 60))
    save("new-second-start")
    stop()
    pull_data("new-second")
    compare("rn", "new")
    compare("rn", "new-second")
    start_new()
    time.sleep(8)
    step("listening goes on", goes_on)
    shell("svc wifi disable; svc data disable")
    time.sleep(3)
    step("the old download plays offline", play_from("Downloads", r"Al-Fatihah", "Al-Fatihah"))
    step("the old upload plays offline", play_from("Uploads", r"lab-upload", "lab-upload"))
    shell("svc wifi enable; svc data enable")
    time.sleep(10)
    step("share with the new app", lambda: share("shared-new", NATIVE_ACTIVITY))
    case("reader", "rn-reader", native, rn)
    case("arabic", "rn-arabic", native, rn)
    for seconds in (1.0, 2.0):
        case(f"killed-{seconds}", "rn", native, rn, killed_after(seconds))
    # Whether something fails before the app's own message is a matter of luck.
    for attempt in (1, 2, 3):
        case(f"disk-full-{attempt}", "rn", native, rn, with_full_disk(f"disk-full-{attempt}", 20))
    case("offline", "rn", native, rn, without_network)


if __name__ == "__main__":
    sys.exit(main())
