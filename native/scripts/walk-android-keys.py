#!/usr/bin/env python3
# @ai-generated
"""Uses an app that has the keys of the three servers, as every store build does and no other test build: the
reciters come from a server, crashes are reported, and usage data is sent if the user agrees.

Prerequisites: an emulator whose image allows `adb root` (google_apis), the app that native/ci/android-app builds
for this walk, and `sudo iptables`. walk_android_server.py is all three servers; nothing reaches the real ones.
The app's data is deleted.

Usage:
  ./scripts/walk-android-keys.py <output-dir> [flow ...]

Output: a line per flow, screenshots with their element trees, and what the servers were sent. Exits with 1 when
a flow failed.
"""

import calendar
import json
import re
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import keys_server  # noqa: E402
import walk_android_server as server  # noqa: E402
from walk_android_phone import (  # noqa: E402
    PACKAGE, PLAYING, adb, back, back_to_home_tab, become_root, count, counted, elements, expect, find,
    go_home, headset, is_checked, keep_crash, listening, network, network_speed, open_counter, open_link, open_tab,
    open_verse_sheet, play, playback, put_database, restart, save, scroll_to, shell, shows, skip_welcome, start_app,
    stop_app, tap, tap_at, type_text, wait_for, walk,
)

ANALYTICS = "Share anonymous usage data"
GONE = server.REMOVED
GONE_SLUG = GONE.lower().replace(" ", "-")
UUID = "0f0f0f0f-0000-4000-8000-000000000099"


def new_installation():
    stop_app()
    shell(f"pm clear {PACKAGE}; pm grant {PACKAGE} android.permission.POST_NOTIFICATIONS")


def finds(name):
    """Whether the search finds a reciter."""
    open_tab("Search")
    if shows("Cancel"):
        tap("Cancel")
    tap(re.compile("^Search surahs, reciters or ayahs"), kind="EditText")
    type_text(name)
    time.sleep(4)
    # Above the results the field repeats what was typed, and below them stands the small player.
    found = any(re.search(name, e.text) and 300 < e.box[1] < 2000 for e in elements())
    back()
    return found


def start_with(seconds=5, **how):
    """Starts the app anew while the servers answer in this way."""
    server.answer(**how)
    asked = server.log("catalogue")
    # A moment to write down what has just happened.
    time.sleep(3)
    stop_app()
    start_app()
    if how.get("backend", True):
        wait_for(lambda: server.log("catalogue") > asked, 20, "a new start does not ask for the reciters")
    time.sleep(seconds)


def sent(what, since=0):
    """The names of the events that came after the first `since`."""
    names = [event["event"] for event in server.log("events")[since:]]
    print(f"        {what}: {len(names)} events {sorted(set(names))}", flush=True)
    return names


def leave_app():
    """The app sends what it has when it is left."""
    go_home()
    time.sleep(8)


def set_usage_data(on):
    open_tab("Settings")
    scroll_to(ANALYTICS)
    if is_checked(ANALYTICS) != on:
        tap(ANALYTICS)
    expect(is_checked(ANALYTICS) == on, "the switch does not move")


# ── Flows ────────────────────────────────────────────────────────────────────────────────────────


def every_answer():
    """The first and the second start work, however the server of the reciters answers."""
    slow = []
    for mode in ("down", "slow", "error", "garbage", "ok"):
        server.answer(mode)
        new_installation()
        begun = time.monotonic()
        shell(f"am start -W -n {walk.ACTIVITY}")
        skip_welcome()
        first = time.monotonic() - begun
        # The reciters come out of the package once everything is unpacked.
        back_to_home_tab(120)
        unpacked = time.monotonic() - begun
        expect(any(e.says(re.compile("Hafs$")) for e in elements()), f"{mode}: Home shows no reciter")
        save(f"{mode}-home")
        play("An-Nas")
        headset("pause")
        stop_app()
        begun = time.monotonic()
        start_app()
        second = time.monotonic() - begun
        back_to_home_tab()
        expect(any(e.says(re.compile("Hafs$")) for e in elements()), f"{mode}: Home shows no reciter after the second start")
        open_link("bayaan://mushaf?page=3")
        find(re.compile(r"^Page 3\b"))
        print(f"        {mode}: open after {first:.0f} s, reciters after {unpacked:.0f} s, second start {second:.0f} s", flush=True)
        if second > 25:
            slow.append(f"{mode} {second:.0f} s")
    expect(not slow, f"the second start is slow: {', '.join(slow)}")


def saved_things():
    """What the user has of a reciter who will be gone, of one who stays and of one who is merged."""
    for slug, name in (("mishary-alafasi", walk.RECITER), (GONE_SLUG, GONE)):
        listening.reciter_page(slug, name)
        listening.surah_menu("Al-Ikhlas")
        tap("Add to Loved")
    open_link("bayaan://reciter/" + GONE_SLUG)
    tap("Favorite")
    find("Favorited")
    for slug, name, surah in ((GONE_SLUG, GONE, "Al-Falaq"), ("mishary-alafasi", walk.RECITER, "An-Nas")):
        listening.reciter_page(slug, name)
        listening.surah_menu(surah)
        tap("Download")
        time.sleep(10)

    rows = {r["name"]: r for r in server.bundled}
    now = int(time.time() * 1000)

    def fill(db):
        db.execute(
            "INSERT INTO playlists (id, name, color, created_at_ms, updated_at_ms) VALUES ('walk', 'Walk', '#10B981', ?, ?)",
            (now, now),
        )
        for i, (name, surah) in enumerate(((walk.RECITER, 112), (GONE, 113), ("Yasser Salamah", 114))):
            row = rows[name]
            hafs = next(r for r in row["rewayat"] if r["name"].startswith("Hafs"))
            db.execute(
                "INSERT INTO playlist_items (id, playlist_id, surah_number, reciter_id, rewayat_id, order_index, added_at_ms)"
                " VALUES (?, 'walk', ?, ?, ?, ?, ?)",
                (f"walk_{i}", surah, row["id"], hafs["id"], i, now),
            )

    put_database(fill)
    start_app()
    # The queue holds a surah of the reciter who will be gone.
    play("Al-Kawthar", GONE_SLUG, GONE)
    time.sleep(4)
    headset("pause")


def small_player():
    """The surah and the reciter in the bar above the tabs."""
    bar = [e.text for e in elements() if e.text and 2000 < e.box[1] < 2200 and e.box[0] < 400]
    expect(len(bar) >= 2, f"there is no small player: {bar}")
    return bar[:2]


def above_the_small_player():
    return [e.text for e in elements() if e.text and e.box[1] < 2000]


def collection(section):
    if section in ("Playlists", "Downloads"):
        open_link(f"bayaan://collection/{section.lower()}")
    else:
        open_tab("Collection")
        tap_at(scroll_to(section))
    time.sleep(3)
    return above_the_small_player()


def look_at_saved_things(when):
    """Opens everything that names a reciter. Returns what a person reads there."""
    seen = {}
    for section in ("Loved", "Reciters", "Downloads"):
        seen[section] = [t for t in collection(section) if re.search(f"Alafasi|{GONE}|Ikhlas|Falaq|Nas", t)]
        save(f"{when}-{section}")
    collection("Playlists")
    tap("Walk")
    time.sleep(2)
    seen["Walk"] = [t for t in above_the_small_player() if re.search(rf"^\d+\. |Alafasi|{GONE}|Salamah", t)]
    save(f"{when}-playlist")
    back_to_home_tab()
    save(f"{when}-home")
    print(f"        {when}: {json.dumps(seen, ensure_ascii=False)}", flush=True)
    return seen


def reciters_changed():
    """New, renamed, merged and removed reciters show at once, stay without a network, and never play another."""
    start_with()
    saved_things()
    before = look_at_saved_things("before")
    start_with(8, catalogue="changed")

    def is_changed(when):
        expect(finds(server.NEW), f"{when}: the new reciter is not found")
        expect(finds(server.RENAMED), f"{when}: the renamed reciter is not found")
        expect(not finds(server.OLD_NAME), f"{when}: the old name is still found")
        expect(not finds(GONE), f"{when}: the removed reciter is still found")
        expect(finds("Salamah") and not shows("Yaser Salamah"), f"{when}: the merged reciter is there twice or not at all")

    is_changed("after the change")
    play("An-Nas", server.NEW.lower().replace(" ", "-"), server.NEW)
    save("new-reciter-plays")
    headset("pause")
    after = look_at_saved_things("after")
    expect(any("Alafasi" in t for t in after["Loved"]), "the loved surah of a reciter who stayed is gone")
    expect(len(after["Downloads"]) >= 1, "the downloads are gone")
    expect(GONE in after["Reciters"], "a favorite reciter who left the catalogue has lost the name")
    expect(GONE in after["Walk"], "the reciter of a playlist item who left the catalogue has lost the name")

    # Every item of the playlist plays its own reciter, or nothing.
    collection("Playlists")
    tap("Walk")
    for surah, own in (("Al-Ikhlas", "Alafasi"), ("Al-Falaq", GONE), ("An-Nas", "Salamah")):
        rows = [e for e in elements() if e.says(re.compile(rf"^\d+\. {surah}$"))]
        if not rows:
            print(f"        the playlist no longer shows {surah}", flush=True)
            continue
        headset("pause")
        tap_at(rows[0])
        time.sleep(8)
        state = playback()[0]
        bar = small_player()
        print(f"        {surah} of {own}: state {state}, {bar}", flush=True)
        save(f"playlist-{surah}")
        if state == PLAYING:
            expect(bar[0] == surah, f"{surah} of {own} plays {bar}")
            # The reciter who is gone has no name any more.
            expect(own in bar[1] or (own == GONE and "Reciter" in bar[1]), f"{surah} of {own} plays {bar}")
        if shows("Close player"):
            tap("Close player")
    headset("pause")

    # This recitation has the times of its verses now.
    timed = keys_server.TIMED
    play("Al-Mulk", timed.lower().replace(" ", "-"), timed)
    listening.open_player()
    listening.seek_to(0.6)

    def far_down():
        verse = listening.first_verse()
        return verse.startswith("67:") and int(verse[3:]) > 5

    wait_for(far_down, 25, f"the text does not follow the recitation: it stands at {listening.first_verse()}")
    save("timings")
    headset("pause")

    network(False)
    restart()
    is_changed("without a network")
    after = look_at_saved_things("offline")
    play("An-Nas")
    expect("Alafasi" in small_player()[1], f"the download plays {small_player()}")
    headset("pause")
    network(True)

    start_with(mode="error", catalogue="changed")
    expect(finds(server.NEW), "an error of the server brought the old list back")
    start_with(mode="garbage", catalogue="changed")
    expect(finds(server.NEW), "an answer that is no list brought the old list back")
    start_with(8, catalogue="changed", backend=False)
    expect(not finds(server.NEW), "the app does not go back to its own list")
    expect(finds(GONE), "the app's own list is not complete")
    restart()
    expect(not finds(server.NEW), "the server's list is back after another start")
    end = look_at_saved_things("own-list")
    expect(end["Loved"] == before["Loved"], f"loved before {before['Loved']}, at the end {end['Loved']}")
    start_with()


def usage_data():
    """With consent the React Native app's events arrive; after "no" nothing does, nor later from that time."""
    start_with()
    set_usage_data(True)
    begun = len(server.log("events"))
    play("An-Nas")
    time.sleep(6)
    headset("pause")
    time.sleep(2)
    headset("play")
    time.sleep(2)
    listening.surah_menu("Al-Ikhlas")
    tap("Add to Queue")
    listening.surah_menu("Al-Falaq")
    tap("Add to Loved")
    listening.open_player()
    listening.seek_to(0.5)
    tap(re.compile("^Playback Speed"))
    listening.tap_menu("1.5x")
    headset("next")
    time.sleep(5)
    headset("pause")
    tap("Close player")
    open_verse_sheet(8)
    tap("Translation")
    time.sleep(2)
    back()
    back()
    time.sleep(12)
    open_link("bayaan://mushaf?page=9")
    time.sleep(2)
    open_link("bayaan://surahs")
    open_counter("80")
    for _ in range(4):
        count()
    expect(counted() == 4, "the count is not complete")
    finds("Alafasi")
    leave_app()
    names = sent("with consent", begun)
    save("usage-allowed")
    (walk.out / "events.json").write_text(json.dumps(server.log("events"), indent=1, ensure_ascii=False), encoding="utf-8")
    expect(names, "nothing arrives")
    wanted = {
        "playback_started", "playback_paused", "playback_resumed", "playback_skipped", "playback_seeked",
        "rate_changed", "favorite_toggled", "translation_viewed", "mushaf_page_opened",
        "mushaf_session_ended", "adhkar_session_started", "tasbeeh_completed", "search_performed", "app_backgrounded",
    }
    wrong = server.wrong_events(server.log("events")[begun:])
    if wanted - set(names):
        wrong.append(f"never sent: {', '.join(sorted(wanted - set(names)))}")
    ids = {e["distinct_id"] for e in server.log("events")[begun:]}
    expect(len(ids) == 1, f"one installation has {len(ids)} names")

    shell(f"am start -W -n {walk.ACTIVITY}")
    set_usage_data(False)
    time.sleep(5)
    refused_at = time.time()
    refused = len(server.log("events"))

    def use():
        play("An-Nas")
        time.sleep(5)
        headset("pause")
        for link in ("mushaf?page=20", "adhkar/morning-adhkar", "surahs"):
            open_link(f"bayaan://{link}")
        leave_app()

    use()
    stop_app()
    start_app()
    use()
    time.sleep(35)
    after = sent("after the refusal", refused)
    save("usage-refused")
    expect(not after, f"{len(after)} events arrive after the refusal: {after}")

    shell(f"am start -W -n {walk.ACTIVITY}")
    set_usage_data(True)
    allowed_at = time.time()
    open_link("bayaan://mushaf?page=30")
    time.sleep(3)
    leave_app()
    late = [
        e["event"] for e in server.log("events")[refused:]
        if refused_at < calendar.timegm(time.strptime(e["timestamp"][:19], "%Y-%m-%dT%H:%M:%S")) < allowed_at - 20
    ]
    sent("after the new yes", refused)
    expect(server.log("events")[refused:], "nothing arrives after the new yes")
    expect(not late, f"events from the time of the refusal arrive later: {late}")
    expect(server.tried_to_leave() == 0, "something was on its way to the real service")
    expect(not wrong, "; ".join(wrong))


def refused_from_the_start():
    """Who refuses at once has nothing sent of what comes after, and the app opens with that choice."""
    new_installation()
    shell(f"am start -W -n {walk.ACTIVITY}")
    skip_welcome()
    set_usage_data(False)
    time.sleep(5)
    begun = len(server.log("events"))
    restart()
    play("An-Nas")
    headset("pause")
    leave_app()
    time.sleep(35)
    expect(not sent("refused", begun), "events arrive")
    shell(f"am start -W -n {walk.ACTIVITY}")
    open_tab("Settings")
    scroll_to(ANALYTICS)
    expect(not is_checked(ANALYTICS), "the switch is on again")


def crash_report():
    """A crash arrives as one report that says which build it was, and a later start sends nothing again."""
    restart()
    set_usage_data(True)
    restart()
    begun = len(server.log("errors"))
    shell(f"am crash {PACKAGE}")
    time.sleep(6)
    at_once = len(server.log("errors")) - begun
    adb("logcat", "-b", "crash", "-c")
    shell("input keyevent KEYCODE_BACK")
    start_app()
    time.sleep(15)
    found = server.log("errors")[begun:]
    (walk.out / "reports.json").write_text(json.dumps(server.log("errors"), indent=1, ensure_ascii=False), encoding="utf-8")
    crashes = [item["body"] for item in found if "exception" in item["body"]]
    print(f"        {at_once} reports at once, {len(found)} after the next start", flush=True)
    expect(len(crashes) == 1, f"{len(crashes)} reports of one crash arrive")
    report = crashes[0]
    images = report.get("debug_meta", {}).get("images", [])
    expect([i.get("uuid") for i in images] == [UUID], f"the report does not name its build: {images}")
    expect(report.get("level") == "fatal", f"the report is '{report.get('level')}'")
    values = report["exception"]["values"]
    expect(values and values[-1].get("stacktrace", {}).get("frames"), "the report has no stack")
    expect(values[-1].get("mechanism", {}).get("handled") is False, "the report looks like an error the app handled")
    ids = {item["body"].get("did") for item in found if item["type"] == "session"}
    expect({report.get("user", {}).get("id")} == ids, f"the report's user is {report.get('user')}, the sessions' {ids}")
    ended = [item["body"]["status"] for item in found if item["type"] == "session"]
    expect("crashed" in ended, f"no session ends as crashed: {ended}")
    print(f"        {values[-1].get('type')}: {values[-1].get('value')}, release {report.get('release')}", flush=True)
    restart()
    time.sleep(10)
    again = [item for item in server.log("errors")[begun:] if "exception" in item["body"]]
    expect(len(again) == 1, "another start sends the report again")


FLOWS = [every_answer, reciters_changed, usage_data, refused_from_the_start, crash_report]


def restore():
    """Leaves the phone as the next flow expects it, also after a failed one."""
    keep_crash(f"{walk.steps}")
    server.answer()
    network_speed("full")
    shell("svc wifi enable; svc data enable")
    headset("pause")
    time.sleep(3)
    stop_app()
    shell(f"am start -W -n {walk.ACTIVITY}")
    time.sleep(4)


def problems():
    """What the app itself reported as going wrong, other than the crash of the last flow."""
    for item in server.log("errors"):
        report = item["body"]
        if "message" in report or "exception" in report:
            values = report.get("exception", {}).get("values", [{}])
            print(f"        reported: {report.get('message') or values[-1].get('type')} {values[-1].get('value', '')}"[:300])


def main():
    if len(sys.argv) < 2:
        print(__doc__, file=sys.stderr)
        return 1
    become_root()
    shell("logcat -G 16M")
    server.start()
    restore()
    skip_welcome()
    failed = walk.run(FLOWS, after_each=restore, prefix="keys")
    problems()
    return failed


if __name__ == "__main__":
    sys.exit(main())
