#!/usr/bin/env python3
# @ai-generated
"""Reads, counts, saves, copies, shares and plays the adhkar, and uses the widgets on the home screen.

What the screen shows is compared with the data the app is built from: data/adhkar.json, the lists of the
React Native app, and the Hafs words of the Mushaf.

Prerequisites: as for walk-android.py (the app may be new), with an emulator whose image allows `adb root` (google_apis).

Usage:
  ./scripts/walk-android-devotion.py <output-dir> [flow ...]

Output: a line per flow, and screenshots with their element trees. Exits with 1 when a flow failed.
"""

import json
import re
import sqlite3
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from walk_android_phone import (  # noqa: E402
    PAUSED, PLAYING, ROOT, Failed, back, become_root, cards, clock, close_app, count, counted, elements,
    expect, find, go_home, headset, hold, keep_crash, listening, network_speed, open_counter, open_dhikr,
    open_link, open_verse_sheet, place_widget, play, playback, restart, save, scroll_to, set_clock, shell,
    shows, skip_welcome, start_app, stop_app, tap, tap_at, tap_first_card, texts, wait_for, walk,
)


# ── What the screens must say ────────────────────────────────────────────────────────────────────

ADHKAR = json.loads((ROOT / "data/adhkar.json").read_text(encoding="utf-8"))
BY_ID = {dhikr["id"]: dhikr for dhikr in ADHKAR["adhkar"]}


def lists():
    """The lists of the React Native app: id, title, and the dhikr of each in its order."""
    source = (ROOT / "services/database/AdhkarDatabaseService.ts").read_text(encoding="utf-8")
    found = []
    for name, title, categories in re.findall(
        r"id: '([\w-]+)',\s*title: ['\"](.*?)['\"],\s*arabic_title:.*?category_ids: \[(.*?)\]", source, re.S,
    ):
        ids = ADHKAR["super_category_dhikr_ids"].get(name)
        if ids is None:
            ids = [
                dhikr["id"]
                for category in re.findall(r"'([\w-]+)'", categories)
                for dhikr in sorted(
                    (d for d in ADHKAR["adhkar"] if d["category_id"] == category), key=lambda d: d["order_index"],
                )
            ]
        found.append((name, title, ids))
    expect(len(found) == 29, f"the source has {len(found)} lists")
    return found


def passages():
    """The Hafs words of the Quran passages in each dhikr, from the React Native app's table."""
    source = (ROOT / "utils/adhkarQuran.ts").read_text(encoding="utf-8")
    words = {}
    path = ROOT / "data/mushaf/digitalkhatt/digital-khatt-v2.db"
    with sqlite3.connect(f"file:{path}?mode=ro", uri=True) as db:
        for surah, ayah, word, text in db.execute("SELECT surah, ayah, word, text FROM words ORDER BY surah, ayah, word"):
            words.setdefault((surah, ayah), []).append((word, text))

    def span(text):
        numbers = re.match(r"partial\((.*?)\)", text.strip(), re.S)
        if numbers:
            surah, ayah, first, *last = (int(n) for n in re.findall(r"\d+", numbers[1]))
            return (surah, ayah, ayah, first, last[0] if last else None)
        field = {name: int(value) for name, value in re.findall(r"(\w+): (\d+)", text)}
        return (field["surah"], field["ayahFrom"], field["ayahTo"], field.get("wordFrom"), field.get("wordTo"))

    named = {name: span(body) for name, body in re.findall(r"const (\w+): AdhkarQuranSpan = (\{.*?\});", source, re.S)}
    table = source[source.index("export const ADHKAR_QURAN_SPANS"):]
    found = {}
    for dhikr, body in re.findall(r"'([\w-]+)': \[(.*?)\],\n", table, re.S):
        spans = [
            named[part] if part in named else span(part)
            for part in re.findall(r"\{.*?\}|partial\(.*?\)|[A-Z][A-Z_\d]+", body, re.S)
        ]
        found[dhikr] = [
            " ".join(
                text
                for ayah in range(start, end + 1)
                for word, text in words[(surah, ayah)]
                if not (first and ayah == start and word < first) and not (last and ayah == end and word > last)
            )
            for surah, start, end, first, last in spans
        ]
    expect(len(found) == 55, f"the source has {len(found)} dhikr with a passage")
    return found


def letters(text):
    """The Arabic letters with their vowel marks: without spaces, brackets, numbers and punctuation."""
    return re.sub(r"[^\u0610-\u061a\u0621-\u063a\u0641-\u065f\u0670-\u06d3\u06d6-\u06dc\u06df-\u06ed\u08d3-\u08ff]", "", text)


PASSAGES = {}


def pieces(dhikr):
    """What must stand on the screen for a dhikr, in the parts between its Quran passages."""
    arabic = BY_ID[dhikr]["arabic"]
    quran = PASSAGES.get(dhikr, [])
    if not quran:
        return [letters(arabic)]
    if "﴿" not in arabic:
        return [letters(text) for text in quran]
    rest = re.split(r"﴿.*?(?:﴾|\)\)|$)", arabic, flags=re.S)
    return [letters(text) for text in quran] + [letters(text) for text in rest if len(letters(text)) > 3]


def missing(dhikr, seen):
    """The parts of a dhikr that no text on the screen has."""
    return [piece for piece in pieces(dhikr) if not any(piece in text for text in seen)]


def drag(up=1500):
    """Moves a list by exactly `up` pixels: the finger rests before it lets go, so nothing is thrown."""
    low, high = 2050, 2050 - up
    steps = [low - (low - high) * part // 5 for part in range(1, 6)]
    shell(
        f"input motionevent DOWN 540 {low}; "
        + "; ".join(f"input motionevent MOVE 540 {y}" for y in steps)
        + f"; sleep 0.2; input motionevent MOVE 540 {high}; input motionevent UP 540 {high}",
    )
    time.sleep(0.5)


# ── Flows: the adhkar ────────────────────────────────────────────────────────────────────────────


def every_list():
    """Every list shows each of its adhkar, with the Arabic letters and vowel marks of the data."""
    wrong = []
    dhikr_count = 0
    for name, title, ids in lists():
        open_link(f"bayaan://adhkar/{name}")
        try:
            find(title, 15)
            wait_for(cards, 15, f"{name} shows no dhikr")
        except Failed as problem:
            wrong.append(f"{name}: {problem}")
        seen, before, latin = set(), None, ""
        for _ in range(150):
            now = [e.text for e in elements()]
            arabic = {letters(t) for t in now if letters(t)}
            if now == before:
                break
            before = now
            seen |= arabic
            latin += " ".join(now)
            drag()
        absent = [(dhikr, len(gone)) for dhikr in ids if (gone := missing(dhikr, seen))]
        dhikr_count += len(ids)
        if absent:
            wrong.append(f"{name}: {len(absent)} of {len(ids)} adhkar differ or are missing: {absent[:8]}")
            save(f"list-{name}")
        if name in ("morning-adhkar", "names-of-allah", "social-interactions"):
            save(f"list-{name}-end")
    print(f"        {dhikr_count} adhkar in 29 lists", flush=True)
    expect(not wrong, "; ".join(wrong))


def reader_text():
    """The reader shows the whole dhikr at every size, its information, and Hafs words also while Warsh is read."""
    wrong = []

    def compare(dhikr, where):
        seen = {letters(t) for t in texts()}
        if missing(dhikr, seen):
            wrong.append(f"{dhikr} {where}")
            save(f"reader-{dhikr}-{where}")

    open_dhikr("75")
    for page, dhikr in enumerate(ADHKAR["super_category_dhikr_ids"]["morning-adhkar"]):
        find(re.compile(rf"^{page + 1} of 23$"))
        compare(dhikr, "normal")
        if page in (0, 1):
            save(f"reader-{dhikr}")
        shell("input swipe 950 700 130 700 250")
        time.sleep(1)

    open_dhikr("76")
    scroll_to("Show Info")
    tap("Show Info")
    find("Hide Info")
    save("reader-info")

    open_link("bayaan://mushaf?surah=2&ayah=255&rewayah=warsh")
    find(re.compile("Warsh"))
    for dhikr in ("75", "76"):
        open_dhikr(dhikr)
        compare(dhikr, "warsh")
        save(f"reader-{dhikr}-warsh")
    open_link("bayaan://mushaf?surah=2&ayah=255&rewayah=hafs")
    expect(not wrong, f"the reader shows other text: {', '.join(wrong)}")


def sizes():
    """The translation and transliteration can be hidden, the sizes go from the smallest to the largest, and stay."""
    translation = re.compile("(?i)^.{0,3}O Allah, verily I have reached the morning")
    spoken = re.compile("^.{0,3}Allahumma innee asbahtu")

    def height():
        arabic = [e for e in elements() if len(letters(e.text)) > 60]
        expect(arabic, "the reader shows no Arabic")
        return arabic[0].box[3] - arabic[0].box[1]

    def step(section, times, up):
        for _ in range(times):
            names = [e for e in elements() if re.match(rf"^{section}, Font Size, \d+$", e.description)]
            expect(len(names) == 2, f"{section} has {len(names)} buttons")
            names.sort(key=lambda e: e.box[0])
            tap_at(names[1 if up else 0])

    open_dhikr("80")
    normal = height()
    scroll_to(translation)
    tap("Layout settings")
    find("Adhkar Layout")
    save("layout")
    step("Arabic Text", 5, up=True)
    save("layout-largest")
    tap(scroll_label("Show Translation"))
    tap(scroll_label("Show Transliteration"))
    save("layout-hidden")
    back()
    open_dhikr("80")
    largest = height()
    save("reader-largest")
    print(f"        the Arabic is {normal} high, at the largest size {largest}", flush=True)
    expect(largest > normal * 1.8, "the largest size is not larger")
    for _ in range(4):
        shell("input swipe 540 1700 540 700 300")
    save("reader-largest-end")
    expect(not shows(translation) and not shows(spoken), "a hidden text is still there")

    restart()
    open_dhikr("80")
    expect(abs(height() - largest) < 40, "the size is another one after a restart")
    for _ in range(4):
        shell("input swipe 540 1700 540 700 300")
    expect(not shows(translation) and not shows(spoken), "a hidden text is back after a restart")
    # From the end of the page the button may be out of sight.
    open_dhikr("80")
    for _ in range(4):
        if shows("Layout settings"):
            break
        shell("input swipe 540 1500 540 900 400")
        time.sleep(1)
    tap("Layout settings")
    step("Arabic Text", 9, up=False)
    save("layout-smallest")
    step("Arabic Text", 4, up=True)
    tap(scroll_label("Show Translation"))
    tap(scroll_label("Show Transliteration"))
    back()
    open_dhikr("80")
    expect(abs(height() - normal) < 40, "the first size does not come back")


def scroll_label(label):
    """Brings a row of the open sheet into sight and returns its label."""
    for _ in range(5):
        if any(e.says(label) and e.box[3] < 2250 for e in elements()):
            return label
        shell("input swipe 540 2000 540 1500 400")
        time.sleep(1)
    raise Failed(f"the sheet has no '{label}'")


def links_and_hub():
    """The hub has a card for every list, and a link to one dhikr opens its list there, also from a closed app."""
    open_link("bayaan://adhkar")
    seen = set()
    for _ in range(12):
        seen |= {e.description for e in elements()}
        drag(1200)
    absent = [title for _, title, _ in lists() if title not in seen]
    save("hub-end")
    expect(not absent, f"the hub has no card for {', '.join(absent)}")
    last = lists()[-1]
    tap(last[1])
    time.sleep(1)
    expect(not missing(last[2][0], {letters(t) for t in texts()}), f"the card '{last[1]}' opens another list")

    for state in ("closed", "open"):
        for category, dhikr in (("morning-adhkar", "91"), ("evening-adhkar", "83"), ("quranic-duas", "quranic-20")):
            if state == "closed":
                stop_app()
            open_link(f"bayaan://adhkar/{category}?dhikr={dhikr}")
            time.sleep(2)
            save(f"link-{state}-{dhikr}")
            first = cards()
            expect(first, f"the link to {dhikr} opens no list ({state})")
            top = first[0].box
            under = {letters(e.text) for e in elements() if top[1] <= e.center[1] <= top[3]}
            expect(not missing(dhikr, under), f"the link to {dhikr} opens the list elsewhere ({state})")


def jump_to_playing():
    """While a list plays, a button leads back from anywhere in it to the dhikr that plays."""
    open_link("bayaan://adhkar/evening-adhkar")
    tap("Play all")
    listening.wait_for_media(PLAYING)
    headset("pause")
    if shows("Copy Arabic text"):
        back()
    expect(not shows("Now playing"), "the button is there while its dhikr is in sight")
    for _ in range(4):
        drag()
    find("Now playing", 5)
    save("jump")
    tap("Now playing")
    time.sleep(2)
    save("jumped")
    seen = {letters(t) for t in texts()}
    expect(not missing("75", seen), "the button does not lead to the dhikr that plays")


def saved():
    """Two saved adhkar are the ones in the list after a restart, play in order, and leave one by one."""
    first, second = "83", "88"

    def listed():
        open_link("bayaan://adhkar/saved")
        time.sleep(2)
        seen = {letters(t) for t in texts()}
        return [d for d in (first, second) if not missing(d, seen)]

    for dhikr in (first, second):
        open_dhikr(dhikr)
        tap("Add bookmark")
        find("Remove bookmark")
    restart()
    expect(listed() == [first, second], f"after a restart the list has {listed()}")
    save("saved-two")
    find("2 adhkar")
    tap("Play all")
    listening.wait_for_media(PLAYING)
    one = playback()[3]
    headset("next")
    wait_for(lambda: playback()[3] not in ("", one), 15, "there is no second dhikr to play")
    two = playback()[3]
    print(f"        it plays '{one}', then '{two}'", flush=True)
    expect("1" in one and "2" in two, "it plays other adhkar than the two saved ones")
    headset("pause")

    open_link("bayaan://adhkar/saved")
    # The newest is first.
    tap_first_card()
    seen = {letters(t) for t in texts()}
    removed = second if not missing(second, seen) else first
    tap("Remove bookmark")
    restart()
    left = listed()
    save("saved-one")
    expect(left == [d for d in (first, second) if d != removed], f"after removing {removed} the list has {left}")
    tap_first_card()
    tap("Remove bookmark")
    restart()
    open_link("bayaan://adhkar/saved")
    find("No saved adhkar yet")
    save("saved-none")


def counter():
    """A count is kept when the reader is left and after a restart, is complete at its number, and can be reset."""
    expect(open_counter() == 0, "the count does not begin at 0")
    count()
    count()
    shell("input swipe 950 1500 130 1500 250")
    time.sleep(2)
    shell("input swipe 130 1500 950 1500 250")
    time.sleep(2)
    expect(counted() == 2, f"after leafing on and back it is {counted()}")
    time.sleep(1)
    stop_app()
    expect(open_counter() == 2, f"after a restart it is {counted()}")
    count()
    count()
    find("Complete")
    save("counter-complete")
    expect(open_counter(category="morning-adhkar") == 4, "the complete count is not 4")
    tap("Reset")
    expect(counted() == 0, "Reset does not go back to 0")
    save("counter-reset")
    stop_app()
    expect(open_counter() == 0, "the count is back after a restart")


def pasted():
    """What the clipboard holds, pasted into a new note that is not saved."""
    open_verse_sheet(3)
    tap("Add Note")
    tap("Write your note here...")
    shell("input keyevent KEYCODE_PASTE")
    time.sleep(1.5)
    fields = [e.text for e in elements() if "EditText" in e.kind]
    save("pasted")
    expect(fields and fields[0], "the clipboard is empty")
    return fields[0]


def copies():
    """Copy takes the chosen parts of a dhikr, and only those."""
    latin = {"80": ("verily I have reached the morning", "innee asbahtu"), "75": ("the Ever-Living", None)}
    wrong = []
    for dhikr, chosen in (
        ("80", ("Arabic",)),
        ("80", ("Translation",)),
        ("80", ("Arabic", "Translation", "Transliteration")),
        ("75", ("Arabic",)),
    ):
        open_dhikr(dhikr)
        for _ in range(6):
            if any(e.says("Copy Arabic text") and e.box[3] < 2200 for e in elements()):
                break
            shell("input swipe 540 1600 540 1000 400")
            time.sleep(1)
        tap("Copy Arabic text")
        labels = {e.text for e in elements()}
        save(f"copy-{dhikr}-{len(chosen)}")
        # Only the Arabic is chosen when the sheet opens.
        for label in ("Arabic", "Translation", "Transliteration"):
            if (label in chosen) != (label == "Arabic"):
                expect(label in labels, f"the sheet has no '{label}'")
                tap(label)
        tap("Copy to Clipboard")
        text = pasted()
        arabic = letters(re.split(r"\)\)", BY_ID[dhikr]["arabic"])[0])
        translation, spoken = latin[dhikr]
        holds = {
            "Arabic": arabic in letters(text),
            "Translation": translation in text,
            "Transliteration": bool(spoken) and spoken in text,
        }
        if any(holds[label] != (label in chosen) for label in holds) or re.search(r"\(\(|\)\)|[\[\]]", text):
            wrong.append(f"{dhikr} with {'+'.join(chosen)}: {holds} '{text[:80]}'")
        back()
        back()
    expect(not wrong, "; ".join(wrong))


def shares():
    """Sharing a dhikr shows its text to the other app, and the link of a list or a dhikr opens it."""

    def preview():
        time.sleep(3)
        shown = [e.text for e in elements() if len(e.text) > 20]
        expect(shown, "Android's list of apps shows no text")
        return "\n".join(shown)

    open_dhikr("83")
    for _ in range(6):
        if any(e.says("Share dhikr") and e.box[3] < 2200 for e in elements()):
            break
        shell("input swipe 540 1600 540 1000 400")
        time.sleep(1)
    tap("Share dhikr")
    text = preview()
    save("share-dhikr")
    expect(letters(BY_ID["83"]["arabic"])[:40] in letters(text), f"it shares '{text[:120]}'")
    back()

    for link, wanted in (("bayaan://adhkar/before-sleep", "before-sleep"), ("bayaan://adhkar/morning-adhkar?dhikr=91", "91")):
        open_link(link)
        if "dhikr=" in link:
            tap_first_card()
        tap("Share")
        text = preview()
        save(f"share-{wanted}")
        address = re.search(r"https?://\S+", text)
        expect(address, f"what it shares has no link: '{text[:160]}'")
        print(f"        {address[0]}", flush=True)
        expect(wanted in address[0], f"the link leads elsewhere: {address[0]}")
        back()
        path = re.sub(r"^https?://[^/]+/", "", address[0])
        stop_app()
        open_link(f"bayaan://{path}")
        first = "91" if wanted == "91" else next(ids for name, _, ids in lists() if name == wanted)[0]
        time.sleep(1)
        expect(not missing(first, {letters(t) for t in texts()}), f"the shared link {address[0]} opens something else")


def session():
    """What plays shows a card on the hub and on Home, can be stopped from both, and is gone when its time is over."""

    def begin(name):
        open_link(f"bayaan://adhkar/{name}")
        tap(re.compile("^(Play|Resume) all$"))
        listening.wait_for_media(PLAYING)
        headset("pause")
        time.sleep(2)

    def on_home():
        open_link("bayaan://home")
        find("Featured Reciters", 30)
        time.sleep(1)
        return shows("Stop adhkar") or shows(re.compile(r"Dhikr \d+ of \d+"))

    try:
        clock(0, 9)
        begin("morning-adhkar")
        open_link("bayaan://adhkar")
        find(re.compile(r"^Morning, Dhikr 1 of 23$"))
        save("session-hub")
        expect(on_home(), "Home shows no card")
        save("session-home")
        open_link("bayaan://adhkar")
        tap("Stop adhkar")
        expect(not shows("Stop adhkar"), "the hub's card stays after Stop")
        expect(not on_home(), "the card on Home stays after Stop")

        begin("morning-adhkar")
        expect(on_home(), "Home shows no card for the second time")
        card = find(re.compile(r"Dhikr \d+ of \d+"))
        hold(*card.center)
        save("session-options")
        stops = [e for e in elements() if e.says("Stop adhkar")]
        tap_at(max(stops, key=lambda e: e.box[1]))
        time.sleep(1)
        expect(not on_home(), "the card on Home stays after Stop in its menu")

        for name, days, hour, stays in (
            ("morning-adhkar", 0, 11, True), ("morning-adhkar", 0, 20, False), ("salah", 1, 8, True), ("salah", 1, 10, False),
        ):
            clock(0, 9)
            begin(name)
            stop_app()
            clock(days, hour)
            start_app()
            there = on_home()
            save(f"session-{name}-{days}-{hour}")
            expect(there == stays, f"{name} from 9:00 {'is gone' if stays else 'is still there'} on day {days} at {hour}:00")
            if there:
                open_link("bayaan://adhkar")
                tap("Stop adhkar")
    finally:
        set_clock(None)


# ── Flows: the widgets ───────────────────────────────────────────────────────────────────────────


def widget_shows(wanted, seconds=30):
    go_home()
    return find(wanted, seconds)


def widget_count():
    found = widget_shows(re.compile(r"^Count, \d+ of \d+$"))
    return int(re.search(r"\d+", found.description)[0]), found


def tasbeeh_widget():
    """Counts on the widget and in the app are one count, also with the app closed and on the next day."""
    open_dhikr("91")
    tap("Add bookmark")
    place_widget("Tasbeeh", "Tasbeeh")

    def in_the_app():
        open_link("bayaan://adhkar/saved")
        time.sleep(2)
        tap_first_card()
        return counted()

    start, found = widget_count()
    expect(start == 0, f"the new widget begins at {start}")
    close_app()
    for _ in range(3):
        tap_at(found)
        time.sleep(1.5)
    save("tasbeeh-widget-counted")
    expect(widget_count()[0] == 3, f"after three taps the widget shows {widget_count()[0]}")
    expect(in_the_app() == 3, f"the app shows {counted()}, the widget 3")
    save("tasbeeh-widget-in-app")
    count()
    count()
    wait_for(lambda: widget_count()[0] == 5, 20, f"the app counted 5, the widget shows {widget_count()[0]}")
    tap_at(widget_count()[1])
    time.sleep(2)
    expect(in_the_app() == 6, f"with the app open the widget's tap makes {counted()}, not 6")

    # Fast taps, as a person counts.
    x, y = widget_count()[1].center
    close_app()
    shell("; ".join([f"input tap {x} {y}; sleep 0.25"] * 10))
    time.sleep(6)
    save("tasbeeh-widget-fast")
    print(f"        ten fast taps from 6: the widget shows {widget_count()[0]}", flush=True)
    expect(widget_count()[0] == 16, f"ten fast taps lead from 6 to {widget_count()[0]}")
    expect(in_the_app() == 16, f"after ten fast taps the app shows {counted()}")
    try:
        clock(1, 9)
        time.sleep(5)
        save("tasbeeh-widget-next-day")
        expect(widget_count()[0] == 0, f"on the next day the widget shows {widget_count()[0]}")
        expect(in_the_app() == 0, f"on the next day the app shows {counted()}")
    finally:
        set_clock(None)


def keeps_its_size(name, heights, grown):
    """Doubles the system's text size right after a tap on a widget, while it is still alive, and waits for its own size.

    heights() are those of its texts, or None. The launcher doubles them at once, until the widget is drawn again:
    then each has grown by no more than its part of `grown`.
    """
    before = heights()
    expect(before, f"{name}: no text to measure")
    seen = [before]

    def now():
        if (found := heights()) != seen[-1]:
            seen.append(found)
        return found

    def settled():
        found = now()
        return found and all(0.9 * old <= new <= most * old + 2 for old, new, most in zip(before, found, grown))

    try:
        shell("settings put system font_scale 2.0")
        # The usual heights prove nothing before the new size has reached the home screen.
        wait_for(lambda: now() not in (None, before), 40, f"{name}: the text size does not reach the home screen")
        try:
            wait_for(settled, 40, "it is not drawn anew")
        except Failed:
            raise Failed(f"{name}: with text of twice the size its texts are {seen[-1]} high, before {before}") from None
        finally:
            save(f"text-size-{name}")
            print(f"        {name}: at twice the size {seen}", flush=True)
    finally:
        shell("settings put system font_scale 1.0")
    wait_for(lambda: now() == before, 40, f"{name}: back at the usual size its texts do not return to {before}")


def text_size_widgets():
    """A widget that was just used is drawn anew when the system's text size changes, so its texts stay in their place."""

    def beads():
        on_screen = elements()
        ring = next((e for e in on_screen if re.match(r"Count, \d+ of", e.description)), None)
        inside = [e for e in on_screen if ring and ring.box[0] <= e.center[0] <= ring.box[2] and ring.box[1] <= e.center[1] <= ring.box[3]]
        texts_inside = [[e.box[3] - e.box[1] for e in inside if re.match(like, e.text)] for like in (r"\d+$", r"of \d+$")]
        return tuple(found[0] for found in texts_inside) if all(texts_inside) else None

    place_widget("Tasbeeh", "Tasbeeh")
    start, found = widget_count()
    tap_at(found)
    wait_for(lambda: widget_count()[0] == start + 1, 20, "the tap does not count")
    tap_at(found)
    time.sleep(2)
    # The number fills its ring at any size, the line below it may grow a little.
    keeps_its_size("Tasbeeh", beads, (1.05, 1.2))
    expect(widget_count()[0] == start + 2, f"after two taps it shows {widget_count()[0]}")

    def title():
        found = [e.box[3] - e.box[1] for e in elements() if e.text == "Al-Mulk"]
        return tuple(found[:1]) or None

    remove_widgets()
    play("Al-Mulk")
    place_widget("Continue Listening", "ContinueListening")
    widget_shows("Al-Mulk")
    tap("Pause")
    listening.wait_for_media(PAUSED)
    time.sleep(2)
    keeps_its_size("ContinueListening", title, (1.2,))


def adhkar_widget():
    """The adhkar widget shows a dhikr of the time of day, opens its list, and plays it with the app closed."""
    clock(0, 9)
    try:
        place_widget("Morning & Evening Adhkar", "Adhkar")
        found = widget_shows(re.compile("^Morning"))
        save("adhkar-widget-morning")
        close_app()
        listen = [e for e in elements() if e.says("Listen")]
        expect(listen, "the widget has no button to listen")
        tap_at(min(listen, key=lambda e: abs(e.center[0] - found.center[0]) + abs(e.center[1] - found.center[1])))
        listening.wait_for_media(PLAYING)
        print(f"        it plays '{playback()[3]}'", flush=True)
        go_home()
        find("Pause")
        save("adhkar-widget-playing")
        headset("pause")
        tap(re.compile("^Morning"))
        find("Morning")
        time.sleep(2)
        expect(shows(re.compile("^(Play|Resume|Pause) all$")) or shows("Copy Arabic text"), "the widget does not open its list")
        clock(0, 20)
        time.sleep(5)
        widget_shows(re.compile("^Evening"))
        save("adhkar-widget-evening")
    finally:
        set_clock(None)


def ayah_widget():
    """The verse of the day is the one of the date, opens there, can be heard, and is another one tomorrow."""
    verses = json.loads((ROOT / "data/widgets/ayah-of-the-day.json").read_text(encoding="utf-8"))
    place_widget("Ayah of the Day", "AyahOfTheDay")

    def shown():
        go_home()
        time.sleep(2)
        for e in elements():
            key = re.search(r"\b(\d+:\d+)\b", e.text)
            if key and re.search(r"(?i)ayah of the day|·", e.text):
                return key[1]
        raise Failed(f"the widget names no verse: {texts()}")

    def of_the_day(day):
        return verses[day % len(verses)]

    today = int(shell("date +%s").strip()) // 86400
    key = shown()
    save("ayah-widget")
    print(f"        today {key}", flush=True)
    expect(key == of_the_day(today), f"the widget shows {key}, today's verse is {of_the_day(today)}")
    close_app()
    tap(re.compile("(?i)ayah of the day"))
    find(re.compile(r"^Page \d+\b"), 40)
    surah, ayah = key.split(":")
    time.sleep(2)
    save("ayah-widget-opened")
    page = int(re.search(r"\d+", find(re.compile(r"^Page \d+\b")).text)[0])
    print(f"        it opens page {page}", flush=True)
    open_link(f"bayaan://mushaf?surah={surah}&ayah={ayah}")
    time.sleep(2)
    right = int(re.search(r"\d+", find(re.compile(r"^Page \d+\b")).text)[0])
    expect(page == right, f"the widget opens page {page}, {key} is on page {right}")

    close_app()
    go_home()
    tap("Listen")
    listening.wait_for_media(PLAYING, 60)
    print(f"        it plays '{playback()[3]}'", flush=True)
    save("ayah-widget-listening")
    headset("pause")
    try:
        clock(1, 9)
        time.sleep(6)
        key = shown()
        save("ayah-widget-tomorrow")
        expect(key == of_the_day(today + 1), f"tomorrow it shows {key}, not {of_the_day(today + 1)}")
    finally:
        set_clock(None)


def playing_widgets():
    """Continue Listening goes on where the listener was, with the app closed, open and in the background."""
    play("Al-Mulk")
    listening.open_player()
    listening.seek_to(0.3)
    time.sleep(3)
    headset("pause")
    listening.wait_for_media(PAUSED)
    place = playback()[1]
    place_widget("Continue Listening", "ContinueListening")
    for state in ("closed", "background"):
        if state == "closed":
            time.sleep(3)
            close_app()
        widget_shows(re.compile("Al-Mulk"))
        save(f"continue-widget-{state}")
        tap("Play")
        listening.wait_for_media(PLAYING, 60)
        at, title = playback()[1], playback()[3]
        print(f"        {state}: paused at {place} ms, goes on at {at} ms with '{title}'", flush=True)
        expect("Al-Mulk" in title, f"{state}: it plays '{title}'")
        expect(place - 5000 <= at <= place + 20000, f"{state}: it goes on at {at} ms, not at {place} ms")
        go_home()
        time.sleep(2)
        tap("Pause")
        listening.wait_for_media(PAUSED)
        place = playback()[1]


def clear_last_row():
    """Takes the launcher's own icons off the home screen, which stand where a high widget needs the room."""
    for icon in [e for e in elements() if e.text in ("Gmail", "Photos", "YouTube") and e.center[1] < 1800]:
        x, y = icon.center
        shell(f"input motionevent DOWN {x} {y}; sleep 1.2; input motionevent MOVE {x} {y - 80}; sleep 0.3; input motionevent MOVE 540 900")
        bin_ = next((e for e in elements() if e.says("Remove")), None)
        end = bin_.center if bin_ else (540, 900)
        shell(f"input motionevent MOVE {end[0]} {end[1] + 60}; sleep 0.3; input motionevent MOVE {end[0]} {end[1]}; sleep 0.8; input motionevent UP {end[0]} {end[1]}")
        time.sleep(2)
        print(f"        {icon.text}: {'removed' if bin_ else 'the launcher offers no place to remove it'}", flush=True)


def widget_box():
    found = [e.box for e in elements() if e.kind.endswith("AppWidgetHostView") and e.box[1] > 520]
    expect(found, "there is no widget on the home screen")
    return found[0]


def pull(edge, target):
    """Pulls the right (2) or the lower (3) edge of the only widget as far as the launcher lets it."""
    before = widest = widget_box()
    for _ in range(4):
        left, top, right, bottom = widget_box()
        x, y = (right + 4, (top + bottom) // 2) if edge == 2 else ((left + right) // 2, bottom + 4)
        shell(f"input swipe {x} {y} {target if edge == 2 else x} {y if edge == 2 else target} 2000")
        time.sleep(2)
        now = widget_box()
        if now[edge] > before[edge] + 100 and now[edge] <= widest[edge] + 100:
            return
        widest = now
        # The handles show again after a long press.
        hold((left + right) // 2, (top + bottom) // 2)
    expect(widest[edge] > before[edge] + 100, f"the widget cannot be made larger than {before}")


def large_widget():
    """The largest Continue Listening shows as many rows of the queue as it has room for, and plays the last of them."""
    play("Al-Mulk")
    listening.open_queue()
    queue = [title.split(". ", 1)[1] for title in listening.upcoming_further()]
    expect(len(queue) >= 2, f"the queue shows {queue}")
    go_home()
    clear_last_row()
    save("large-widget-room")
    place_widget("Continue Listening", "ContinueListening")
    pull(2, 1050)
    pull(3, 1900)
    go_home()
    time.sleep(5)
    save("large-widget")
    box = widget_box()
    density = int(re.findall(r"\d+", shell("wm density"))[-1]) / 160
    width, height = (box[2] - box[0]) / density, (box[3] - box[1]) / density
    texts_inside = sorted((e for e in elements() if e.text and box[0] <= e.center[0] <= box[2] and box[1] <= e.center[1] <= box[3]), key=lambda e: e.box[1])
    heading = next((i for i, e in enumerate(texts_inside) if e.says("UP NEXT")), None)
    expect(heading is not None, f"{width:.0f} x {height:.0f} dp, but no rows: {[e.text for e in texts_inside]}")
    below = texts_inside[heading + 1:]
    rows, reciters = below[::2], below[1::2]
    names = [e.text for e in rows]
    print(f"        {width:.0f} x {height:.0f} dp: {names}, the queue {queue}", flush=True)
    # One row from 250 dp on, and another one for each 50 dp more. The app hands the widget three of the queue.
    room = min(3, int((height - 250) // 50) + 1)
    expect(len(rows) == len(reciters) == room, f"{len(rows)} rows with {len(reciters)} reciters at {height:.0f} dp, not {room}")
    expect(all(shown == queued for shown, queued in zip(names, queue)), f"the rows are {names}, the queue is {queue}")
    heights = [e.box[3] - e.box[1] for e in reciters]
    expect(min(heights) == max(heights) and reciters[-1].box[3] <= box[3], f"the last row is cut: {heights}")
    expect("Al-Mulk" in playback()[3], f"before the tap it plays '{playback()[3]}'")
    tap_at(rows[-1])
    listening.wait_for_title(names[-1], 60)
    print(f"        row {len(rows)} plays '{playback()[3]}'", flush=True)
    go_home()
    time.sleep(3)
    save("large-widget-last-row")


def other_widgets():
    """Each other widget shows something of its own and plays what it shows with the app closed."""
    wrong = []
    play("Al-Mulk")
    headset("pause")
    listening.reciter_page()
    listening.surah_menu("An-Nas")
    tap("Download")
    time.sleep(10)
    for title, receiver, action, played in (
        ("Quick Surah", "QuickSurah", re.compile("^Play .+"), None),
        ("Pinned Reciter", "PinnedReciter", re.compile("^Play"), None),
        ("Reciter of the Day", "ReciterSpotlight", re.compile("^(Play|Listen)"), None),
        ("Bedtime", "Bedtime", "Start bedtime", None),
        ("Recently Played", "RecentlyPlayed", None, "Al-Mulk"),
        ("Library", "LibraryShelf", None, "An-Nas"),
        ("Bayaan Now", "BayaanNow", re.compile("^(Play|Listen|Start bedtime)$"), None),
    ):
        try:
            remove_widgets()
            place_widget(title, receiver)
            save(f"widget-{receiver}")
            print(f"        {title}: {[t for t in texts() if t][:10]}", flush=True)
            expect(not shows(re.compile("^Open Bayaan")), "it asks to open the app")
            if action is None and played is None:
                continue
            headset("pause")
            time.sleep(2)
            close_app()
            go_home()
            wanted = action or re.compile(played)
            named = find(wanted)
            tap_at(named)
            listening.wait_for_media(PLAYING, 60)
            print(f"        {named.text or named.description}: plays '{playback()[3]}'", flush=True)
            if receiver == "QuickSurah":
                played = named.description.removeprefix("Play ")
            expect(not played or played in playback()[3], f"it plays '{playback()[3]}', not {played}")
            save(f"widget-{receiver}-playing")
            if receiver in ("PinnedReciter", "ReciterSpotlight"):
                start_app()
                open_link("bayaan://home")
                name = named.description.removeprefix("Play ")
                bar = [e.text for e in elements() if e.box[1] > 1950]
                expect(name in bar, f"it plays another reciter than {name}: {bar[:3]}")
        except Failed as problem:
            wrong.append(f"{title}: {problem}")
            save(f"FAILED-widget-{receiver}")
    headset("pause")
    expect(not wrong, "; ".join(wrong))


def remove_widgets():
    """Starts the home screen anew: its widgets are part of the launcher's data."""
    launcher = re.search(r"([\w.]+)/", shell("cmd package resolve-activity --brief -c android.intent.category.HOME -a android.intent.action.MAIN"))
    shell(f"pm clear {launcher[1]}")
    time.sleep(4)
    go_home()
    # A busy machine draws the new home screen late, and a press on the black screen opens nothing.
    for _ in range(30):
        if any(e.text or e.description for e in elements()):
            break
        time.sleep(2)
    time.sleep(3)


FLOWS = [counter, saved, links_and_hub, jump_to_playing, sizes, copies, shares, session, reader_text, every_list]

# walk-android-widgets.py runs these.
WIDGET_FLOWS = [tasbeeh_widget, text_size_widgets, adhkar_widget, ayah_widget, playing_widgets, large_widget, other_widgets]


def restore():
    """Leaves the phone as the next flow expects it, also after a failed one."""
    keep_crash(f"{walk.steps}")
    network_speed("full")
    set_clock(None)
    headset("pause")
    remove_widgets()
    stop_app()
    shell(f"am start -W -n {walk.ACTIVITY}")
    time.sleep(3)


def main(flows=tuple(FLOWS)):
    if len(sys.argv) < 2:
        print(__doc__, file=sys.stderr)
        return 1
    PASSAGES.update(passages())
    become_root()
    restore()
    skip_welcome()
    return walk.run(flows, after_each=restore, prefix="devotion")


if __name__ == "__main__":
    sys.exit(main())
