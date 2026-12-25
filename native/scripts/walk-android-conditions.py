#!/usr/bin/env python3
# @ai-generated
"""Uses the app under hard conditions: no network or no room on the disk at the first start, killed in the middle
of its work, another day or time zone, a very full collection, a window that changes its size, refused usage
data, a changed list of reciters and a restarted phone.

Prerequisites: as for walk-android.py, with an emulator whose image allows `adb root` (google_apis). The app's
data is deleted. Two flows need an app built for them (native/ci/android-app does it for this walk): with
BAYAAN_API_URL=http://127.0.0.1:8099 for `reciters_changed`, and any PostHog key for `usage_data_refused`,
which also needs `sudo iptables` on the computer.

Usage:
  ./scripts/walk-android-conditions.py <output-dir> [flow ...]

Output: a line per flow, and screenshots with their element trees. Exits with 1 when a flow failed.
"""

import copy
import json
import re
import subprocess
import sys
import threading
import time
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from walk_android_phone import (  # noqa: E402
    FILES, PACKAGE, PAUSED, PLAYING, ROOT, Failed, adb, back, become_root, clock, elements,
    expect, fill_disk, find, free_disk, go_home, headset, hold, ink, is_checked, listening, network,
    network_speed, open_link, open_tab, open_verse_sheet, paper, place_widget, play, playback, put_database,
    save, scroll_to, set_clock, shell, shows, skip_welcome, sql, start_app, stop_app, tap, tap_at, texts,
    type_text, wait_for, walk, zone,
)

RECITER_LINK = "bayaan://reciter/mishary-alafasi"
MISHARY = "b3bca7d8-b004-4511-b46e-f3527f6b1f67"
MISHARY_HAFS = "5af2e1f8-8da2-47b1-adb4-ac0f2e33c246"
NASSER = "Nasser Alqatami"
ANALYTICS = "Share anonymous usage data"


# ── The server of the reciters ───────────────────────────────────────────────────────────────────


class Server(BaseHTTPRequestHandler):
    """Answers as the app's own server does. `mode` is one of same, changed, broken and off."""

    mode = "same"
    asked = 0
    port = 8099

    def do_GET(self):
        Server.asked += 1
        if self.path.startswith("/killswitch"):
            return self.answer(200, {"useBackendApi": Server.mode != "off"})
        if Server.mode == "broken":
            return self.answer(500, {"error": "broken"})
        if not self.path.startswith("/v1/reciters"):
            return self.answer(404, {})
        rows = json.loads((ROOT / "data/reciters-fallback.json").read_text(encoding="utf-8"))
        if Server.mode == "changed":
            rows = changed_reciters(rows)
        self.answer(200, {"data": rows, "meta": {"total_pages": 1}})

    def answer(self, status, body):
        body = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *_):
        pass


def changed_reciters(rows):
    """One reciter is new, with the recordings of another, and one is gone."""
    new = copy.deepcopy(next(r for r in rows if r["id"] == MISHARY))
    new.update(id="0f0f0f0f-0000-4000-8000-000000000001", name="Aaban Newcomer")
    for number, rewayah in enumerate(new["rewayat"]):
        rewayah.update(id=f"0f0f0f0f-0000-4000-8000-1{number:011d}", reciter_id=new["id"])
    return [r for r in rows if r["name"] != NASSER] + [new]


def serve():
    server = ThreadingHTTPServer(("127.0.0.1", Server.port), Server)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    connect_server()


def connect_server():
    adb("reverse", f"tcp:{Server.port}", f"tcp:{Server.port}")


# ── What a working app shows ─────────────────────────────────────────────────────────────────────


def reads_page(page):
    open_link(f"bayaan://mushaf?page={page}")
    find(re.compile(rf"^Page {page}\b"), 30)
    time.sleep(2)
    drawn = ink((60, 400, 1020, 2050))
    save(f"page-{page}")
    expect(drawn > 0.03, f"page {page} is empty: {drawn:.3f} of it is drawn")


def works_without_network():
    """What the app brings along: reciters, the Mushaf, the search and the adhkar."""
    open_link("bayaan://home")
    find("Featured Reciters", 30)
    save("home")
    expect(any(e.says(re.compile("Hafs$")) for e in elements()), "Home shows no reciter")
    reads_page(1)
    reads_page(604)
    open_tab("Search")
    tap(re.compile("^Search surahs, reciters or ayahs"), kind="EditText")
    type_text("hgwfv")
    find(re.compile(r"\b2:45\b"), 40)
    back()
    if shows("Cancel"):
        tap("Cancel")
    open_link("bayaan://adhkar/morning-adhkar")
    expect(any(len(t) > 60 for t in texts()), "the morning adhkar are empty")


def new_installation():
    stop_app()
    shell(f"pm clear {PACKAGE}; pm grant {PACKAGE} android.permission.POST_NOTIFICATIONS")


def surah_is_downloaded(name):
    listening.reciter_page()
    listening.surah_menu(name)
    found = shows("Remove Download")
    back()
    return found


def size_on_server(surah):
    request = urllib.request.Request(f"https://server8.mp3quran.net/afs/{surah:03d}.mp3", method="HEAD")
    with urllib.request.urlopen(request, timeout=30) as answer:
        return int(answer.headers["Content-Length"])


def sizes_on_phone(surah):
    """The sizes of the finished files of a surah. A part of one has another ending."""
    listed = shell(f"find {FILES} -name '{surah:03d}_{MISHARY}*' -exec stat -c '%s %n' {{}} +")
    print("        " + (listed.strip().replace("\n", " | ") or "no file"), flush=True)
    return [int(line.split()[0]) for line in listed.splitlines() if line.strip().endswith(".mp3")]


# ── Flows ────────────────────────────────────────────────────────────────────────────────────────


def first_start_without_network():
    """A new installation works without a network, says so when it cannot play, and plays once there is one."""
    network(False)
    new_installation()
    shell(f"am start -W -n {walk.ACTIVITY}")
    skip_welcome()
    works_without_network()
    open_link(RECITER_LINK)
    find(walk.RECITER)
    tap(re.compile("^Surah Al-Baqarah,"))
    said = re.compile("(?i)couldn.t play|internet|offline")
    end = time.monotonic() + 40
    while not shows(said):
        expect(time.monotonic() < end, "it does not say why nothing plays")
        time.sleep(1)
    save("play-without-network")
    network(True)
    time.sleep(5)
    if shows("Close player"):
        tap("Close player")
    play("An-Nas")
    save("play-with-network")


def first_start_killed():
    """Killed at any moment of its first start, the app starts again as if nothing had happened."""
    for seconds in (0.7, 2, 4):
        new_installation()
        shell(f"am start -n {walk.ACTIVITY} >/dev/null; sleep {seconds}; kill -9 $(pidof {PACKAGE})")
        print(f"        killed after {seconds} s with {shell(f'du -sk {FILES}').split()[:1]} KB", flush=True)
        shell(f"am start -W -n {walk.ACTIVITY}")
        skip_welcome()
    works_without_network()


def first_start_with_full_disk():
    """Without room for its databases the app says so or waits, and works after there is room."""
    new_installation()
    fill_disk(leave_kb=20_000)
    shell(f"am start -W -n {walk.ACTIVITY}")
    time.sleep(25)
    save("first-start-full-disk")
    print(f"        without room it shows {texts()[:12]}", flush=True)
    for page in (1, 604):
        open_link(f"bayaan://mushaf?page={page}")
        time.sleep(4)
        save(f"full-disk-page-{page}")
        print(f"        page {page}: {texts()[:8]}", flush=True)
    free_disk()
    stop_app()
    shell(f"am start -W -n {walk.ACTIVITY}")
    skip_welcome()
    works_without_network()


def saves_with_full_disk():
    """What the app shows as saved on a full disk is still there afterwards, and so is what was there before."""
    open_verse_sheet(3)
    tap("Bookmark")
    open_verse_sheet(3)
    tap("Add Note")
    tap("Write your note here...")
    type_text("before the disk was full")
    tap("Save Note")
    fill_disk()

    claimed = {}
    open_verse_sheet(42)
    tap("Bookmark")
    save("full-disk-bookmark")
    open_tab("Collection")
    tap("Bookmarks")
    time.sleep(2)
    claimed["bookmark"] = not shows("1 bookmark")
    save("full-disk-bookmarks")

    open_verse_sheet(42)
    tap("Add Note")
    tap("Write your note here...")
    type_text("on a full disk")
    tap("Save Note")
    save("full-disk-note")
    if shows(re.compile("on a full disk")):
        print("        the note stays open with its text", flush=True)
    open_tab("Collection")
    tap("Notes")
    time.sleep(2)
    claimed["note"] = shows(re.compile("on a full disk"))
    save("full-disk-notes")

    open_tab("Collection")
    tap("Add to Collection")
    tap("Create New Playlist")
    tap("Playlist Name")
    type_text("Full disk")
    tap("Create")
    save("full-disk-playlist")
    open_tab("Collection")
    tap("Playlists")
    time.sleep(2)
    claimed["playlist"] = shows("Full disk")

    listening.reciter_page()
    listening.surah_menu("Al-Mulk")
    tap("Download")
    time.sleep(15)
    save("full-disk-download")
    print(f"        after the download it says {texts()[:14]}", flush=True)
    claimed["download"] = surah_is_downloaded("Al-Mulk")
    print(f"        shown as saved: {claimed}", flush=True)

    free_disk()
    stop_app()
    expect(sql("PRAGMA integrity_check") == "ok", "the database is damaged")
    start_app()
    open_tab("Collection")
    save("after-full-disk")
    tap("Notes")
    find(re.compile("before the disk was full"))
    there = {"note": shows(re.compile("on a full disk"))}
    open_tab("Collection")
    tap("Bookmarks")
    find(re.compile(r"^\d+ bookmarks?$"))
    there["bookmark"] = not shows("1 bookmark")
    open_tab("Collection")
    tap("Playlists")
    time.sleep(2)
    there["playlist"] = shows("Full disk")
    there["download"] = surah_is_downloaded("Al-Mulk")
    lost = [name for name in claimed if claimed[name] and not there[name]]
    expect(not lost, f"shown as saved, and gone afterwards: {', '.join(lost)}")
    if there["download"]:
        expect(sizes_on_phone(67) == [size_on_server(67)], "the downloaded surah is not complete")


def download_killed():
    """A download goes on after the app was killed, and only a complete file counts as downloaded."""
    network_speed("umts")
    listening.reciter_page()
    listening.surah_menu("Ya-Sin")
    tap("Download")
    time.sleep(8)
    shell(f"kill -9 $(pidof {PACKAGE})")
    sizes_on_phone(36)
    start_app()
    expect(not surah_is_downloaded("Ya-Sin"), "a part of the surah counts as downloaded")
    open_tab("Collection")
    tap("Downloads")
    time.sleep(2)
    save("download-after-kill")
    network_speed("full")
    if not shows(re.compile(r"Ya-?Sin")):
        listening.reciter_page()
        listening.surah_menu("Ya-Sin")
        tap("Download")
        print("        the download had to be asked for again", flush=True)
    wait_for(lambda: surah_is_downloaded("Ya-Sin"), 120, "the download did not finish")
    expect(sizes_on_phone(36) == [size_on_server(36)], "the downloaded surah is not complete")
    network(False)
    play("Ya-Sin")
    listening.open_player()
    listening.seek_to(0.95)
    at = playback()[1]
    time.sleep(5)
    state, now, _, _ = playback()
    save("killed-download-plays")
    expect(state == PLAYING and now > at + 3000, f"the end does not play: state {state}, {at} to {now} ms")


def open_editions(kind):
    open_tab("Settings")
    tap("Translations & Tafaseer")
    tap(kind)
    time.sleep(3)


def first_offered():
    """The first edition in the list that can be downloaded: its name and its button."""
    for _ in range(6):
        buttons = [e for e in elements() if e.says("Download") and e.box[3] < 1950]
        for button in buttons:
            names = [e for e in elements() if e.text and e.box[1] < button.center[1] + 30 and
                     abs(e.center[1] - button.center[1]) < 60 and e.box[0] < 400]
            if names:
                return min(names, key=lambda e: e.box[1]).text, button
        shell("input swipe 540 1500 540 900 400")
        time.sleep(1)
    raise Failed("no edition can be downloaded")


def edition_state(name):
    """installed, underway or offered."""
    row = scroll_to(name)
    near = [e for e in elements() if abs(e.center[1] - row.center[1]) < 70]
    if any(e.says("Delete") for e in near):
        return "installed"
    return "offered" if any(e.says("Download") for e in near) else "underway"


def editions_interrupted():
    """A translation and a tafseer that lost the network or their app are never half there."""
    for kind in ("Translations", "Tafaseer"):
        open_editions(kind)
        save(f"editions-{kind}")
        name, button = first_offered()
        print(f"        {kind}: {name}", flush=True)
        network(False)
        tap_at(button)
        find("Download Failed", 60)
        save(f"edition-{kind}-without-network")
        back()
        network_speed("gsm")
        network(True)
        open_editions(kind)
        row = scroll_to(name)
        tap_at(row)
        time.sleep(3)
        save(f"edition-{kind}-underway")
        shell(f"kill -9 $(pidof {PACKAGE})")
        start_app()
        open_editions(kind)
        state = edition_state(name)
        save(f"edition-{kind}-after-kill")
        print(f"        after the kill it is {state}", flush=True)
        expect(state != "installed", f"half of '{name}' counts as downloaded")
        network_speed("full")
        if state == "offered":
            tap_at(scroll_to(name))
        wait_for(lambda name=name: edition_state(name) == "installed", 180, f"'{name}' did not finish")
        tap_at(scroll_to(name))
        save(f"edition-{kind}-installed")

        network(False)
        for page in (3, 604):
            open_verse_sheet(page)
            tap("Translation" if kind == "Translations" else "Tafseer")
            time.sleep(3)
            save(f"edition-{kind}-page-{page}")
            expect(not shows(re.compile("(?i)not available|couldn.t|No Tafaseer")), f"'{name}' has no text on page {page}")
            expect(any(len(t) > 30 for t in texts()), f"'{name}' is empty on page {page}")
            back()
        network(True)


def printed_pages_interrupted():
    """The printed Mushaf downloads a font for each page. Without one the page says so or keeps readable text."""
    open_tab("Settings")
    tap("Mushaf Settings")
    tap_at(scroll_to("Mushaf 1440"))
    time.sleep(2)
    save("printed-chosen")
    network(False)
    try:
        for page in (300, 301):
            open_link(f"bayaan://mushaf?page={page}")
            find(re.compile(rf"^Page {page}\b"))
            time.sleep(6)
            save(f"printed-{page}-without-network")
            print(f"        without a network page {page} says {texts()[:8]}", flush=True)
        network(True)
        if shows("Retry") or shows("Try again"):
            tap(re.compile("^(Retry|Try again)$"))
        wait_for(lambda: ink((60, 400, 1020, 2050)) > 0.03, 60, "the page stays empty with a network")
        save("printed-301-with-network")

        network_speed("gsm")
        open_link("bayaan://mushaf?page=400")
        time.sleep(1.5)
        shell(f"kill -9 $(pidof {PACKAGE})")
        print("        " + shell(f"ls -l {FILES}/qcf-fonts | tail -8").replace("\n", " | "), flush=True)
        network_speed("full")
        reads_page(400)
        time.sleep(8)
        save("printed-400-after-kill")
        print("        " + shell(f"ls -l {FILES}/qcf-fonts | tail -8").replace("\n", " | "), flush=True)
    finally:
        network_speed("full")
        network(True)
        open_tab("Settings")
        tap("Mushaf Settings")
        tap_at(scroll_to("Madani 1421"))


def open_counter(dhikr="80", category="morning-adhkar"):
    open_link(f"bayaan://adhkar/{category}?dhikr={dhikr}")
    time.sleep(2)
    if not shows(re.compile("^Tasbeeh counter")):
        cards = [e for e in elements() if len(e.description) > 40 and e.box[3] - e.box[1] > 150]
        expect(cards, "the list shows no dhikr")
        shell(f"input tap 540 {max(cards[0].box[1], 330) + 60}")
        time.sleep(2)
    return counted()


def counted():
    counter = find(re.compile(r"^Tasbeeh counter, \d+ of \d+"))
    return int(re.search(r"(\d+) of", counter.description)[1])


def count():
    tap(re.compile(r"^Tasbeeh counter, \d+ of \d+"))


def another_day():
    """A day's count is that day's, also across a change of the clock or the time zone."""
    try:
        clock(0, 9)
        expect(open_counter() == 0, "the count does not begin at 0")
        count()
        count()
        expect(counted() == 2, "two taps are not 2")
        zone("Asia/Tokyo")
        clock(0, 9)
        time.sleep(3)
        expect(counted() == 2, f"another time zone on the same day shows {counted()}, not 2")

        # The next day, with the reader open all the time.
        go_home()
        clock(1, 9)
        shell(f"am start -W -n {walk.ACTIVITY}")
        time.sleep(3)
        save("next-day-open")
        expect(counted() == 0, f"the next day still shows {counted()}")
        count()
        expect(counted() == 1, "the new day does not count")
        stop_app()
        expect(open_counter() == 1, "the new day's count is gone after a restart")
        clock(2, 9)
        stop_app()
        expect(open_counter() == 0, "the day after it starts with a count")

        # Midnight passes while the reader is open.
        count()
        clock(2, 23, 59)
        open_counter()
        time.sleep(75)
        save("after-midnight")
        expect(counted() == 0, f"after midnight it shows {counted()}")

        for hour in (6, 19):
            clock(3, hour)
            stop_app()
            start_app()
            cards = [e.description for e in elements() if e.description in ("Morning", "Evening")]
            save(f"home-at-{hour}")
            print(f"        at {hour}:00 Home begins with {cards}", flush=True)
    finally:
        zone("GMT")
        set_clock(None)


def very_full_collection():
    """A thousand bookmarks, many notes and a long playlist open fast, scroll to the end and can be changed."""
    verses = []
    for surah in json.loads((ROOT / "data/surahData.json").read_text(encoding="utf-8")):
        verses += [(surah["id"], ayah) for ayah in range(1, surah["verses_count"] + 1)]
    now = int(time.time() * 1000)
    long_name = "Every surah that I want to know by heart this year"

    def fill(db):
        db.execute("DELETE FROM bookmarks")
        db.execute("DELETE FROM verse_notes")
        for i, (surah, ayah) in enumerate(verses[7:1007]):
            db.execute(
                "INSERT INTO bookmarks (id, verse_key, surah_number, ayah_number, page_number, created_at_ms, updated_at_ms)"
                " VALUES (?, ?, ?, ?, 10, ?, ?)",
                (f"walk_{i}", f"{surah}:{ayah}", surah, ayah, now - i * 1000, now - i * 1000),
            )
        for i, (surah, ayah) in enumerate(verses[7:507]):
            db.execute(
                "INSERT INTO verse_notes (id, verse_key, surah_number, ayah_number, body, created_at_ms, updated_at_ms)"
                " VALUES (?, ?, ?, ?, ?, ?, ?)",
                (f"walk_{i}", f"{surah}:{ayah}", surah, ayah, f"note number {i} " * 6, now - i * 1000, now - i * 1000),
            )
        db.execute(
            "INSERT INTO playlists (id, name, color, created_at_ms, updated_at_ms) VALUES ('walk_long', ?, '#10B981', ?, ?)",
            (long_name, now, now),
        )
        for i in range(500):
            db.execute(
                "INSERT INTO playlist_items (id, playlist_id, surah_number, reciter_id, rewayat_id, order_index, added_at_ms)"
                " VALUES (?, 'walk_long', ?, ?, ?, ?, ?)",
                (f"walk_item_{i}", 114 - i % 37, MISHARY, MISHARY_HAFS, i, now),
            )

    put_database(fill)
    start_app()

    def opened(section, wanted):
        open_tab("Collection")
        row = scroll_to(section)
        begun = time.monotonic()
        shell("input tap {} {}".format(*row.center))
        find(wanted, 30)
        print(f"        {section}: shown after {time.monotonic() - begun:.0f} s", flush=True)

    def to_the_end(last):
        for _ in range(40):
            shell("; ".join(["input swipe 540 1800 540 400 60"] * 8))
            if shows(last):
                return
        raise Failed(f"forty times eight swipes do not reach '{last.pattern}'")

    opened("Bookmarks", "1,000 bookmarks")
    save("bookmarks-1000")
    surah, ayah = verses[1006]
    to_the_end(re.compile(rf"\b{surah}:{ayah}\b"))
    save("bookmarks-1000-end")
    row = find(re.compile(rf"\b{surah}:{ayah}\b"))
    menus = [e for e in elements() if e.says(re.compile("(?i)^More options"))]
    if menus:
        tap_at(min(menus, key=lambda e: abs(e.center[1] - row.center[1])))
    else:
        hold(*row.center)
    save("bookmark-menu")
    tap("Remove Bookmark")
    time.sleep(2)
    if shows("Remove"):
        tap("Remove")

    opened("Notes", re.compile("^500 notes$"))
    to_the_end(re.compile("note number 499 "))
    save("notes-500-end")

    opened("Playlists", re.compile("Every surah that I want"))
    save("playlist-long-name")
    tap(re.compile("^Every surah that I want"))
    find(re.compile("^500 surahs$"), 30)
    save("playlist-500")
    menu = find(re.compile("^More options for Every surah"))
    expect(menu.box[2] <= 1080 and menu.box[2] - menu.box[0] > 40, "the long name hides the menu")
    to_the_end(re.compile(r"^500\. "))
    save("playlist-500-end")
    tap(re.compile(r"^500\. "))
    listening.wait_for_media(PLAYING)
    headset("previous")
    time.sleep(4)
    print(f"        before the last one: {playback()[3]}", flush=True)

    listening.restart()
    opened("Bookmarks", "999 bookmarks")
    expect(sql("SELECT COUNT(*) FROM bookmarks") == "999", "the database has another number of bookmarks")


def window_changes():
    """Reading and listening go on when the window becomes a tablet, a half screen, and a phone again."""
    play("Al-Mulk")
    open_verse_sheet(3)
    before = shell("wm size")
    try:
        for name, size, density in (("tablet", "2208x1840", 420), ("half", "1080x1200", 420), ("phone", None, None)):
            shell(f"wm size {size or 'reset'}; wm density {density or 'reset'}")
            time.sleep(4)
            save(f"window-{name}")
            state, _, _, title = playback()
            expect(state == PLAYING and "Al-Mulk" in title, f"{name}: the recitation is in state {state}, '{title}'")
            if name != "half":
                expect(shows("Play from Here"), f"{name}: the open sheet is gone")
        back()
        time.sleep(1)
        find(re.compile(r"^(Page 3\b|Mushaf, Page 3\b)"))
        # And once more without a sheet, looking at the page.
        for name, size in (("tablet", "2208x1840"), ("half", "1080x1200"), ("phone", None)):
            shell(f"wm size {size or 'reset'}")
            time.sleep(4)
            save(f"window-page-{name}")
            expect(shows(re.compile(r"Page 3\b|Pages? [23]\D+[34]\b")), f"{name}: it left page 3: {texts()[:6]}")
    finally:
        shell("wm size reset; wm density reset")
        print(f"        {before.strip()} is {shell('wm size').strip()} again", flush=True)
    headset("pause")


def dark_and_light():
    """With the theme "Auto" the open screen follows the phone, and stays where it was."""
    open_tab("Settings")
    tap("Auto")
    play("Al-Mulk")

    def reader():
        open_link("bayaan://mushaf?page=5")
        find(re.compile(r"^Page 5\b"))

    def sheet():
        open_verse_sheet(5)

    wrong = []
    try:
        for screen, wanted in ((reader, re.compile(r"Page 5\b")), (sheet, "Play from Here"), (listening.open_player, "Close player")):
            shell("cmd uimode night no")
            screen()
            time.sleep(1)
            light = paper()
            shell("cmd uimode night yes")
            time.sleep(3)
            dark = paper()
            save(f"dark-{screen.__name__}")
            stays = shows(wanted)
            shell("cmd uimode night no")
            time.sleep(3)
            again = paper()
            print(f"        {screen.__name__}: {light}, {dark}, {again}", flush=True)
            if not (dark < 90 < light and again == light and stays):
                wrong.append(f"{screen.__name__}: {light}, dark {dark}, light again {again}, stays {stays}")
                save(f"FAILED-{screen.__name__}")
            if screen is sheet:
                back()
    finally:
        shell("cmd uimode night no")
        headset("pause")
    expect(not wrong, "; ".join(wrong))


class UsageData:
    """Stops what the computer sends to the statistics service, and counts the attempts."""

    rule = (
        "OUTPUT -p tcp --dport 443 -m string --algo bm --string us.i.posthog.com "
        "-j REJECT --reject-with tcp-reset"
    ).split()

    @classmethod
    def block(cls):
        done = subprocess.run(["sudo", "-n", "iptables", "-I", *cls.rule], capture_output=True, check=False)
        cls.is_blocked = done.returncode == 0
        print(f"        usage data is {'blocked' if cls.is_blocked else 'not blocked'}", flush=True)

    @classmethod
    def attempts(cls):
        listed = subprocess.run(
            ["sudo", "-n", "iptables", "-L", "OUTPUT", "-v", "-x", "-n"], capture_output=True, check=False,
        ).stdout.decode()
        return sum(int(line.split()[0]) for line in listed.splitlines() if "posthog" in line)


def set_usage_data(on):
    open_tab("Settings")
    scroll_to(ANALYTICS)
    if is_checked(ANALYTICS) != on:
        tap(ANALYTICS)
    expect(is_checked(ANALYTICS) == on, "the switch does not move")


def use_the_app():
    for link in ("mushaf?page=8", "adhkar/morning-adhkar", "collection", "reciter/mishary-alafasi", "surahs"):
        open_link(f"bayaan://{link}")
    play("An-Nas")
    time.sleep(8)
    headset("pause")
    go_home()
    shell(f"am start -W -n {walk.ACTIVITY}")


def usage_data_refused():
    """After "no" nothing is sent, not even after a restart, and nothing of that time is sent after a later "yes"."""
    expect(UsageData.is_blocked, "the computer does not let this walk count what is sent")
    set_usage_data(True)
    use_the_app()
    before = UsageData.attempts()
    time.sleep(35)
    allowed = UsageData.attempts()
    print(f"        allowed: {before}, then {allowed} attempts", flush=True)
    expect(allowed > 0, "even with consent nothing is sent: this build has no key, so the walk proves nothing")

    set_usage_data(False)
    time.sleep(3)
    refused_at = time.time()
    before = UsageData.attempts()
    use_the_app()
    stop_app()
    start_app()
    use_the_app()
    time.sleep(40)
    after = UsageData.attempts()
    save("usage-refused")
    print(f"        refused: {before}, then {after} attempts", flush=True)
    expect(after == before, f"{after - before} attempts to send after the refusal")
    kept = shell(f"find {FILES} -name 'posthog*' -exec cat {{}} +")
    expect('"event"' not in kept, "events are kept after the refusal")

    set_usage_data(True)
    allowed_at = time.time()
    open_link("bayaan://surahs")
    time.sleep(4)
    kept = shell(f"find {FILES} -name 'posthog*' -exec cat {{}} +")
    stamps = re.findall(r'"timestamp":"(\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d)', kept)
    import calendar

    old = [s for s in stamps if refused_at < calendar.timegm(time.strptime(s, "%Y-%m-%dT%H:%M:%S")) < allowed_at - 15]
    print(f"        kept after the new yes: {len(stamps)} events", flush=True)
    expect(not old, f"events of the time of the refusal are kept: {old}")


def reciters_changed():
    """The server adds a reciter and removes one; then it fails; then the app is told to use its own list."""
    expect(Server.asked > 0, "the app never asked for the reciters: this build has no server")

    def search_for(name):
        open_tab("Search")
        if shows("Cancel"):
            tap("Cancel")
        tap(re.compile("^Search surahs, reciters or ayahs"), kind="EditText")
        type_text(name)
        time.sleep(4)
        found = any(e.says(re.compile(name)) and "EditText" not in e.kind for e in elements())
        back()
        return found

    def again(mode):
        Server.mode = mode
        asked = Server.asked
        stop_app()
        start_app()
        wait_for(lambda: Server.asked > asked, 20, "a new start does not ask the server")
        time.sleep(5)

    again("same")
    # Saved with a reciter that stays and one that will go.
    for slug, name in (("mishary-alafasi", walk.RECITER), ("nasser-alqatami", NASSER)):
        listening.reciter_page(slug, name)
        listening.surah_menu("Al-Ikhlas")
        tap("Add to Loved")
    listening.reciter_page()
    listening.surah_menu("Al-Falaq")
    if shows("Download"):
        tap("Download")
        time.sleep(8)
    else:
        back()

    def loved():
        open_tab("Collection")
        tap("Loved")
        time.sleep(3)
        return [t for t in texts() if "Alafasi" in t or "Alqatami" in t]

    print(f"        loved before: {loved()}", flush=True)
    again("changed")
    expect(search_for("Newcomer"), "the new reciter is not found")
    save("new-reciter")
    listening.play_surah("An-Nas", slug="aaban-newcomer", name="Aaban Newcomer")
    expect(not search_for("Alqatami"), "the removed reciter is still found")
    kept = loved()
    save("loved-after-change")
    print(f"        loved after: {kept}", flush=True)
    expect(any("Alafasi" in t for t in kept), "the loved surah of a reciter who stayed is gone")
    rows = [e for e in elements() if e.says(re.compile("Al-Ikhlas"))]
    for row in rows[:2]:
        tap_at(row)
        time.sleep(6)
        print(f"        a tap at {row.center[1]} plays '{playback()[3]}' in state {playback()[0]}", flush=True)
        save("loved-tapped")
        if shows("Close player"):
            tap("Close player")
    network(False)
    play("Al-Falaq")
    expect("Alafasi" in playback()[3], f"the download plays '{playback()[3]}'")
    network(True)

    again("broken")
    expect(search_for("Newcomer"), "an error of the server brought the old list back")
    expect(shell(f"pidof {PACKAGE}").strip(), "the app is gone")
    again("off")
    stop_app()
    start_app()
    expect(not search_for("Newcomer"), "the app does not go back to its own list")
    expect(search_for("Alqatami"), "the app's own list is not complete")
    print(f"        loved at the end: {loved()}", flush=True)
    save("loved-own-list")


def phone_restarted():
    """After the phone was restarted the widget still shows the surah and plays on, and a download finishes."""
    play("Al-Mulk")
    listening.open_player()
    listening.seek_to(0.4)
    time.sleep(3)
    headset("pause")
    listening.wait_for_media(PAUSED)
    place = playback()[1]
    place_widget("Continue Listening", "ContinueListening")
    go_home()
    save("widget-before-restart")
    network_speed("umts")
    listening.reciter_page()
    listening.surah_menu("Al-Kahf")
    tap("Download")
    time.sleep(5)
    adb("reboot")
    time.sleep(15)
    adb("wait-for-device", timeout=300)
    wait_for(lambda: "1" in shell("getprop sys.boot_completed"), 300, "the phone does not start again")
    time.sleep(20)
    become_root()
    connect_server()
    network_speed("full")
    shell("input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard")
    go_home()
    time.sleep(10)
    save("widget-after-restart")
    find(re.compile("Al-Mulk"), 30)
    tap("Play")
    listening.wait_for_media(PLAYING, 60)
    state, at, _, title = playback()
    save("widget-played")
    print(f"        paused at {place} ms, the widget goes on at {at} ms with '{title}'", flush=True)
    expect("Al-Mulk" in title, f"the widget plays '{title}'")
    expect(place - 5000 <= at <= place + 20000, f"the widget goes on at {at} ms, not at {place} ms")
    headset("pause")
    start_app()
    wait_for(lambda: surah_is_downloaded("Al-Kahf"), 180, "the download did not finish after the restart")
    expect(sizes_on_phone(18) == [size_on_server(18)], "the downloaded surah is not complete")


FLOWS = [
    first_start_without_network,
    first_start_with_full_disk,
    first_start_killed,
    saves_with_full_disk,
    download_killed,
    editions_interrupted,
    printed_pages_interrupted,
    another_day,
    reciters_changed,
    usage_data_refused,
    dark_and_light,
    window_changes,
    very_full_collection,
    phone_restarted,
]


def restore():
    """Leaves the phone as the next flow expects it, also after a failed one."""
    free_disk()
    network_speed("full")
    shell("svc wifi enable; svc data enable; wm size reset; wm density reset; cmd uimode night no")
    headset("pause")
    time.sleep(2)
    stop_app()
    shell(f"am start -W -n {walk.ACTIVITY}")
    time.sleep(4)


def main():
    if len(sys.argv) < 2:
        print(__doc__, file=sys.stderr)
        return 1
    become_root()
    shell("logcat -G 16M")
    serve()
    UsageData.block()
    restore()
    skip_welcome()
    return walk.run(FLOWS, after_each=restore, prefix="conditions")


if __name__ == "__main__":
    sys.exit(main())
