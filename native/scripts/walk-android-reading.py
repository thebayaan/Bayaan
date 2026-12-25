#!/usr/bin/env python3
# @ai-generated
"""Reads the way a person does: the eight rewayat, the verse sheet, study pages, search and the reader's setup.

The Quran text, the verse numbers and the translation on the screen are compared with the bundled databases.

Prerequisites: as for walk-android.py; the app may be new. Needs the repository's `data` folder.

Usage:
  ./scripts/walk-android-reading.py <output-dir> [flow ...]

Output: a line per flow, and screenshots with their element trees. Exits with 1 when a flow failed.
"""

import importlib.util
import json
import re
import sqlite3
import struct
import subprocess
import sys
import time
import unicodedata
from functools import lru_cache
from pathlib import Path

HERE = Path(__file__).resolve().parent
DATA = HERE.parents[1] / "data"


def load(name, file):
    spec = importlib.util.spec_from_file_location(name, HERE / file)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


walk = load("walk", "walk-android.py")
adb, shell, back, elements, expect, find, media, open_link, open_tab, save, shows, tap, type_text, wait_for_media = (
    getattr(walk, name)
    for name in (
        "adb", "shell", "back", "elements", "expect", "find", "media", "open_link", "open_tab", "save", "shows",
        "tap", "type_text", "wait_for_media",
    )
)
Failed, PLAYING, PAUSED, PACKAGE, RECITER = walk.Failed, walk.PLAYING, walk.PAUSED, walk.PACKAGE, walk.RECITER

# The name in links, the name in the settings and the words of each rewayah.
REWAYAT = {
    "hafs": ("Hafs 'an Asim", "digital-khatt-v2.db"),
    "shubah": ("Shu'bah 'an Asim", "dk_words_shouba.db"),
    "al-bazzi": ("Al-Bazzi 'an Ibn Kathir", "dk_words_bazzi.db"),
    "qunbul": ("Qunbul 'an Ibn Kathir", "dk_words_qumbul.db"),
    "warsh": ("Warsh 'an Nafi'", "dk_words_warsh.db"),
    "qalun": ("Qalun 'an Nafi'", "dk_words_qaloon.db"),
    "al-duri-abi-amr": ("Al-Duri 'an Abu Amr", "dk_words_doori.db"),
    "al-susi": ("Al-Susi 'an Abu Amr", "dk_words_soosi.db"),
}


# ── What must be on the screen ───────────────────────────────────────────────────────────────────


def letters(text):
    """Arabic text without spaces and verse ends, to compare what is shown with what is bundled."""
    text = re.sub(r"\u06dd?[\u0660-\u0669]+|\u06dd", "", text)
    return "".join(c for c in unicodedata.normalize("NFC", text) if "\u0600" <= c <= "\u08ff")


@lru_cache(maxsize=None)
def verses(rewayah, surah):
    """The verses of a surah by their number in this rewayah: the words up to each verse end."""
    words = sqlite3.connect(DATA / "mushaf/digitalkhatt" / REWAYAT[rewayah][1]).execute(
        "select ayah, text from words where surah = ? order by id", (surah,)
    )
    found, text = {}, ""
    for hafs_ayah, word in words:
        end = re.search(r"\u06dd([\u0660-\u0669]+)", word)
        text += " " + word
        if end:
            found[int(end.group(1))] = letters(text)
            text = ""
        elif surah == 1 and hafs_ayah == 1 and not word:
            # Al-Fatihah's basmala, where it has no number.
            text = ""
    return found


def saheeh(verse):
    entry = json.loads((DATA / "SaheehInternational.translation-with-footnote-tags.json").read_text("utf-8"))[verse]
    text = entry["t"] if isinstance(entry, dict) else entry
    return re.sub(r"<sup.*?</sup>|<[^>]*>", "", text)


def plain(text):
    """Latin text without footnote numbers and spacing."""
    return re.sub(r"\[\d+\]|[\s\d]+", "", text)


def texts():
    return [e.text for e in elements() if e.text]


def expect_verse(rewayah, surah, ayah, seconds=20):
    """The whole verse stands on the screen as this rewayah has it, with its own number."""
    wanted = verses(rewayah, surah)[ayah]
    end = time.monotonic() + seconds
    while True:
        shown = texts()
        if any(letters(text) == wanted for text in shown):
            return
        if time.monotonic() > end:
            near = [letters(text) for text in shown if letters(text)[:4] == wanted[:4]]
            raise Failed(f"{rewayah} {surah}:{ayah} is not on the screen as bundled; close to it: {near[:2]}")
        time.sleep(1)


def expect_text(wanted, seconds=20):
    """Latin text is on the screen, also as a part of a longer one."""
    end = time.monotonic() + seconds
    while not any(plain(wanted) in plain(text) for text in texts()):
        expect(time.monotonic() < end, f"nothing on the screen has '{wanted[:60]}'")
        time.sleep(1)


def screen_size():
    size = re.findall(r"(\d+)x(\d+)", shell("wm size"))[-1]
    return int(size[0]), int(size[1])


def pixels():
    """Width, height and the RGBA bytes of the screen."""
    raw = subprocess.run(["adb", "exec-out", "screencap"], capture_output=True, check=False, timeout=60).stdout
    width, height = struct.unpack("<II", raw[:8])
    return width, height, raw[len(raw) - width * height * 4:]


def page_colors(step=3):
    """The colours in the middle of the page and how often each stands there."""
    width, height, raw = pixels()
    counts = {}
    for y in range(int(height * 0.18), int(height * 0.82), step):
        for x in range(int(width * 0.06), int(width * 0.94), step):
            at = (y * width + x) * 4
            color = (raw[at], raw[at + 1], raw[at + 2])
            counts[color] = counts.get(color, 0) + 1
    return counts


def ink(counts=None):
    """The share of the page that is dark."""
    counts = counts or page_colors()
    return sum(n for c, n in counts.items() if sum(c) < 250) / sum(counts.values())


def coloured(counts=None):
    """The share of the page in a strong colour."""
    counts = counts or page_colors()
    return sum(n for c, n in counts.items() if max(c) - min(c) > 70) / sum(counts.values())


# ── The reader ───────────────────────────────────────────────────────────────────────────────────


def tap_at(element):
    shell("input tap {} {}".format(*element.center))
    time.sleep(1.5)


def swipe(down=True):
    width, height = screen_size()
    low, high = int(height * 0.7), int(height * 0.4)
    start, end = (low, high) if down else (high, low)
    shell(f"input swipe {width // 2} {start} {width // 2} {end} 400")
    time.sleep(1)


def scroll_to(wanted, tries=9):
    limit = screen_size()[1] * 0.93
    for _ in range(tries):
        for element in elements():
            if element.says(wanted) and element.center[1] < limit:
                return element
        swipe()
    raise Failed(f"nothing in the list says '{getattr(wanted, 'pattern', wanted)}'")


def page_title(page):
    return re.compile(rf"^Page {page}\b")


def choose(*labels):
    """Taps these in the reader's settings, one after the other from top to bottom, and closes them."""
    tap("Mushaf settings")
    find("Mushaf Settings")
    for label in labels:
        tap_at(scroll_to(label))
    if shows("Mushaf Settings") or shows("Rewayah"):
        back()
    time.sleep(1.5)
    if not shows("Mushaf settings"):
        back()
    find("Mushaf settings")


def list_view():
    open_link("bayaan://mushaf?page=42")
    find("Mushaf settings")
    if not any(re.match(r"^2:\d+$", text) for text in texts()):
        choose("List")
    find(re.compile(r"^2:25\d$"))


def page_view():
    open_link("bayaan://mushaf?page=42")
    find("Mushaf settings")
    if any(re.match(r"^2:\d+$", text) for text in texts()):
        choose("Mushaf")
    find(re.compile("^Mushaf, Page 42"))


def verse_link(surah, ayah, rewayah="hafs"):
    """`ayah` is the number in Hafs."""
    extra = "" if rewayah == "hafs" else f"\\&rewayah={rewayah}"
    open_link(f"bayaan://mushaf?surah={surah}\\&ayah={ayah}{extra}".replace("\\&", "&"))
    find("Mushaf settings")


def row_of(reference):
    """The line above a verse in the list, with its number, its marks and its menu."""
    label = scroll_to(reference, tries=6)
    return [e for e in elements() if abs(e.center[1] - label.center[1]) < 45]


def verse_sheet(reference):
    """Opens the actions of a verse of the list."""
    dots = [e for e in row_of(reference) if e.says("More options")]
    expect(dots, f"{reference} has no menu")
    tap_at(dots[0])
    find("Word Study")
    expect(any(text.startswith(reference) for text in texts()), f"the sheet does not name {reference}")


def hafs_sheet(surah, ayah):
    list_view()
    verse_link(surah, ayah)
    verse_sheet(f"{surah}:{ayah}")


def pasted():
    """What the app copied, read by pasting it into a new note that is not saved."""
    tap("Add Note")
    tap("Write your note here...")
    shell("input keyevent KEYCODE_PASTE")
    time.sleep(1.5)
    fields = [e.text for e in elements() if "EditText" in e.kind and e.text]
    expect(fields, "nothing was pasted")
    shell("input keyevent KEYCODE_BACK")
    return max(fields, key=len)


def start_playing():
    """Chooses a reciter where the reader asks for one."""
    time.sleep(2)
    if shows("Select Reciter"):
        tap("Select Reciter")
        tap(re.compile(rf"^{RECITER}"))
        tap("Play")
    return wait_for_media(PLAYING)


def stop_playing():
    for name in ("Pause", "Stop"):
        if shows(name):
            tap(name)


def restart():
    time.sleep(4)
    shell(f"am force-stop {PACKAGE}")
    shell(f"am start -W -n {walk.ACTIVITY}")
    find("Home", seconds=40)
    time.sleep(2)


def network(on):
    word = "enable" if on else "disable"
    shell(f"svc wifi {word}; svc data {word}")
    time.sleep(8 if on else 3)


# ── Flows ────────────────────────────────────────────────────────────────────────────────────────


def rewayah_sheet():
    """A verse of Warsh with a number of its own keeps text, number, translation and marks together."""
    list_view()
    verse_link(2, 255, "warsh")
    hafs = verses("hafs", 2)[255]
    own = next(n for n, text in verses("warsh", 2).items() if letters(text)[:9] and similar(text, hafs))
    expect_verse("warsh", 2, own)
    save("warsh-list")
    verse_sheet(f"2:{own}")
    expect(any(re.search(r"Warsh", text) for text in texts()), "the sheet does not say Warsh")
    save("warsh-sheet")
    tap("Copy")
    verse_sheet(f"2:{own}")
    copied = pasted()
    expect(letters(copied) == verses("warsh", 2)[own], f"copied: {copied[:80]}")
    expect(f"Quran 2:{own} · Warsh" in copied, f"the copy ends with '{copied[-40:]}'")
    back()
    tap("Translation")
    expect_text("the Ever-Living, the Self-Sustaining")
    save("warsh-translation")
    back()
    tap("Bookmark")
    verse_sheet(f"2:{own}")
    find("Remove Bookmark")
    tap("Add Note")
    tap("Write your note here...")
    type_text("warsh note")
    tap("Save Note")
    time.sleep(2)
    marks = [e.description for e in row_of(f"2:{own}")]
    expect("Bookmark" in marks and "Notes" in marks, f"the row in Warsh has {marks}")

    choose(re.compile("^Rewayah: "), REWAYAT["hafs"][0])
    verse_link(2, 255)
    expect_verse("hafs", 2, 255)
    marks = [e.description for e in row_of("2:255")]
    save("warsh-marks-in-hafs")
    expect("Bookmark" in marks and "Notes" in marks, f"the same verse in Hafs has {marks}")
    verse_sheet("2:255")
    tap("Remove Bookmark")


def similar(one, other):
    """Whether two rewayat write the same verse: most of their bare letters agree at the start."""
    bare = [re.sub(r"[^\u0621-\u064a]", "", re.sub(r"[\u064b-\u065f]", "", text)).replace("ا", "") for text in (one, other)]
    return bare[0][:12] == bare[1][:12]


def every_rewayah():
    """Each of the eight rewayat shows its own words and numbers, with its differences marked on the page."""
    problems = []
    for rewayah, (name, _) in REWAYAT.items():
        list_view()
        verse_link(1, 2, rewayah)
        numbers = sorted(verses(rewayah, 1))
        for surah, ayah, first in ((1, 2, numbers[0]), (2, 2, 1), (3, 1, 1)):
            verse_link(surah, ayah, rewayah)
            try:
                expect_verse(rewayah, surah, first)
                expect_verse(rewayah, surah, first + 1, seconds=5)
            except Failed as problem:
                problems.append(str(problem))
                save(f"{rewayah}-{surah}")
    expect(not problems, "; ".join(problems))


def differences():
    """The differences from Hafs are tinted on the page and in the legend, only when they are on."""
    page_view()
    choose(re.compile("^Rewayah: "), REWAYAT["warsh"][0])
    open_link("bayaan://mushaf?page=3")
    find(page_title(3))
    time.sleep(4)
    save("differences-one")
    one = coloured()
    tap("Mushaf settings")
    scroll_to("Show Differences")
    save("differences-legend")
    find("Word variant")
    find("Silah")
    tap("Show Differences")
    back()
    time.sleep(3)
    save("differences-other")
    other = coloured()
    expect(abs(one - other) > 0.0005, f"the page has as much colour with them as without: {one:.4f} {other:.4f}")
    restart()
    open_link("bayaan://mushaf?page=3")
    find(re.compile("Warsh"))
    time.sleep(4)
    expect(abs(coloured() - other) < abs(coloured() - one), "the choice is gone after a restart")
    choose("Show Differences", re.compile("^Rewayah: "), REWAYAT["hafs"][0])


def saved_items():
    """Bookmarks, highlights and notes can be changed and removed one by one, and stay so after a restart."""
    list_view()
    for ayah in (253, 254):
        verse_link(2, ayah)
        verse_sheet(f"2:{ayah}")
        tap("Bookmark")
        verse_sheet(f"2:{ayah}")
        tap("Highlight")
        colors = [e for e in elements() if re.search(r"(?i)yellow|green|blue|pink|purple|orange", e.description)]
        expect(len(colors) > 2, "there are no named colours")
        tap_at(colors[0])
        verse_sheet(f"2:{ayah}")
        tap("Add Note")
        tap("Write your note here...")
        type_text(f"note on {ayah}")
        tap("Save Note")
    save("two-of-each")

    verse_sheet("2:253")
    tap("Remove Bookmark")
    verse_sheet("2:253")
    tap("Remove Highlight")
    verse_sheet("2:254")
    tap("Highlight Color")
    save("change-colour")
    colors = [e for e in elements() if re.search(r"(?i)yellow|green|blue|pink|purple|orange", e.description)]
    changed = colors[2].description
    tap_at(colors[2])

    open_tab("Collection")
    tap("Notes")
    save("notes")
    tap(re.compile("note on 254"))
    field = find(re.compile("note on 254"), kind="EditText")
    tap_at(field)
    shell("input keyevent KEYCODE_MOVE_END")
    type_text(" changed")
    tap("Update Note")
    find(re.compile("note on 254 changed"))
    note = find(re.compile(r"note on 253$"))
    dots = [e for e in elements() if e.description.startswith("More options")]
    tap_at(min((e for e in dots if e.center[1] < note.center[1]), key=lambda e: note.center[1] - e.center[1]))
    tap("Delete Note")
    tap("Delete")
    time.sleep(2)
    expect(not shows(re.compile(r"note on 253$")), "the deleted note is still there")

    restart()
    open_tab("Collection")
    tap("Notes")
    find(re.compile("note on 254 changed"))
    expect(not shows(re.compile(r"note on 253$")), "the deleted note came back")
    open_tab("Collection")
    tap("Bookmarks")
    find("2:254")
    save("bookmarks-after-restart")
    expect(not shows("2:253"), "the removed bookmark came back")
    dots = [e for e in elements() if e.description.startswith("More options")]
    tap_at(dots[0])
    tap("Remove Bookmark")
    time.sleep(2)
    expect(not shows("2:254"), "the bookmark removed in the collection is still there")
    verse_link(2, 254)
    verse_sheet("2:254")
    find("Bookmark")
    tap("Highlight Color")
    save("colour-after-restart")
    chosen = ElementsSelected().names()
    expect(not chosen or changed in chosen, f"the colour is {chosen}, not {changed}")
    back()


class ElementsSelected:
    """The names of what is selected or checked on the screen."""

    def names(self):
        try:
            nodes = walk.ElementTree.fromstring(walk.read_tree()).iter("node")
        except walk.ElementTree.ParseError:
            return []
        return [
            n.get("content-desc") or n.get("text")
            for n in nodes
            if (n.get("selected") == "true" or n.get("checked") == "true") and (n.get("content-desc") or n.get("text"))
        ]


def play_from_here():
    """Playing starts at the pressed verse, marks it, and turns the page when the recitation does."""
    page_view()
    open_link("bayaan://mushaf?page=2")
    find(page_title(2))
    time.sleep(3)
    # The last lines of page 2 are verse 2:5, its last one.
    found = None
    for share in (0.70, 0.66, 0.62, 0.58, 0.74):
        x, y = screen_size()[0] // 2, int(screen_size()[1] * share)
        shell(f"input swipe {x} {y} {x} {y} 900")
        time.sleep(2)
        if shows("Play from Here"):
            found = next((t for t in texts() if re.match(r"^2:\d+$", t)), None)
            if found == "2:5":
                break
            back()
    expect(found == "2:5", f"a press on the last lines of page 2 opens {found}")
    tap("Play from Here")
    started = start_playing()
    save("play-from-here")
    expect("Al-Baqarah" in started[2], f"it plays '{started[2]}'")
    expect(started[1] > 8000, f"it starts at {started[1]} ms, which is the beginning of the surah")
    find(page_title(3), seconds=60)
    save("page-turned")
    stop_playing()

    list_view()
    verse_link(112, 1)
    verse_sheet("112:3")
    tap("Repeat")
    time.sleep(2)
    save("repeat-sheet")
    back()


def translations():
    """Editions are downloaded, ordered and deleted, and an interrupted download says so."""
    open_link("bayaan://settings")
    tap_at(scroll_to(re.compile("^Translations")))
    find("Translations & Tafaseer")
    save("editions")
    network(False)
    try:
        row = scroll_to(re.compile("(?i)pickthall"))
        tap_at(nearest(row, "Download"))
        find("Download Failed")
        save("download-offline")
        tap("OK")
    finally:
        network(True)
    row = scroll_to(re.compile("(?i)pickthall"))
    tap_at(nearest(row, "Download"))
    end = time.monotonic() + 90
    while shows(re.compile("(?i)^Downloading")) or not has_delete("pickthall"):
        expect(time.monotonic() < end, "the download does not end")
        time.sleep(2)
    save("downloaded")

    hafs_sheet(112, 1)
    tap("Translation")
    expect_text(saheeh("112:1"))
    tap(re.compile(r"^Switch \("))
    tap_at(scroll_to(re.compile("(?i)pickthall")))
    save("two-editions")
    ups = [e for e in elements() if e.says("Move up")]
    expect(len(ups) == 2, f"{len(ups)} editions can be moved")
    tap_at(ups[1])
    names = order(("Pickthall", "Saheeh"))
    expect(names == ["Pickthall", "Saheeh"], f"the order is {names}")
    tap("Done")
    expect_text("Say: He is Allah, the One!")
    save("pickthall-first")
    restart()
    hafs_sheet(112, 1)
    tap("Translation")
    expect_text("Say: He is Allah, the One!")
    names = order(("PICKTHALL", "SAHEEH"))
    expect(names == ["PICKTHALL", "SAHEEH"], f"after the restart the order is {names}")
    open_link("bayaan://settings")
    tap_at(scroll_to(re.compile("^Translations")))
    row = scroll_to(re.compile("(?i)pickthall"))
    tap_at(nearest(row, re.compile("^Delete")))
    tap("Delete")
    time.sleep(2)
    hafs_sheet(112, 1)
    tap("Translation")
    expect_text(saheeh("112:1"))
    expect(not shows(re.compile("(?i)pickthall")), "the deleted edition is still shown")


def nearest(row, wanted):
    """The button of a row, by its height on the screen."""
    buttons = [e for e in elements() if e.says(wanted)]
    expect(buttons, f"no '{getattr(wanted, 'pattern', wanted)}' beside '{row.text}'")
    return min(buttons, key=lambda e: abs(e.center[1] - row.center[1]))


def has_delete(name):
    rows = [e for e in elements() if e.says(re.compile(f"(?i){name}"))]
    buttons = [e for e in elements() if e.says(re.compile("^Delete"))]
    return any(abs(r.center[1] - b.center[1]) < 90 for r in rows for b in buttons)


def order(names):
    places = {}
    for element in elements():
        for name in names:
            if name in element.text and name not in places:
                places[name] = element.center[1]
    return sorted(places, key=places.get)


def tafseer():
    """A tafseer is downloaded, read, stepped through and read again without a network."""
    hafs_sheet(2, 255)
    tap("Tafseer")
    if shows("No Tafaseer Downloaded"):
        tap(re.compile("^Tap here to download"))
        find("Translations & Tafaseer")
        if not shows("ACTIVE TAFSEER"):
            tap("Tafaseer")
        row = scroll_to(re.compile("(?i)ibn kathir"))
        tap_at(nearest(row, "Download"))
        end = time.monotonic() + 120
        while not has_delete("ibn kathir"):
            expect(time.monotonic() < end, "the download does not end")
            time.sleep(3)
        save("tafseer-downloaded")
        hafs_sheet(2, 255)
        tap("Tafseer")
    expect_text("Kursi", seconds=30)
    save("tafseer")
    tap("Next")
    find("2:256")
    expect_text("compulsion", seconds=30)
    tap("Prev")
    expect_text("Kursi")
    network(False)
    try:
        restart()
        hafs_sheet(2, 255)
        tap("Tafseer")
        expect_text("Kursi", seconds=30)
        save("tafseer-offline")
    finally:
        network(True)


def study_pages():
    """Each study page of a verse has what belongs to that verse."""
    problems = []

    def page(name, *wanted):
        hafs_sheet(2, 255)
        tap_at(scroll_to(name))
        time.sleep(2)
        save(f"study-{name.lower().replace(' ', '-')}")
        for text in wanted:
            try:
                expect_text(text, seconds=15)
            except Failed as problem:
                problems.append(f"{name}: {problem}")

    page("Theme", "Verses")
    page("Word by Word", "Allah", "Living")
    page("Word Study", "Word 1 of")
    if shows("Next word"):
        tap("Next word")
        expect_text("Word 2 of")
    tap("I'rab books")
    time.sleep(3)
    save("study-irab-books")
    expect(max((len(letters(t)) for t in texts()), default=0) > 100, "the i'rab books have no text")
    page("Similar Verses", "3:2")
    expect_verse("hafs", 3, 2)
    page("Shared Phrases", "Go to verse")
    expect(not problems, "; ".join(problems))


def copy_and_paste():
    """The copied verse is the bundled one, with its translation and its reference."""
    for surah, ayah in ((2, 255), (112, 1)):
        hafs_sheet(surah, ayah)
        tap_at(scroll_to("Copy"))
        verse_sheet(f"{surah}:{ayah}")
        copied = pasted()
        save(f"copied-{surah}-{ayah}")
        expect(letters(copied) == verses("hafs", surah)[ayah], f"copied: {copied[:80]}")
        expect(plain(saheeh(f"{surah}:{ayah}"))[:80] in plain(copied), f"the translation is not in '{copied[-200:]}'")
        expect(copied.endswith(f"Quran {surah}:{ayah}"), f"the copy ends with '{copied[-30:]}'")
        back()
        back()


def share():
    """Text, link and image leave the app with the right verse, and the switches change the card."""
    hafs_sheet(112, 1)
    tap_at(scroll_to("Share"))
    find("Share as Text")
    time.sleep(3)
    save("share-card")
    before = page_colors()
    tap_at(scroll_to("Show Watermark"))
    time.sleep(2)
    expect(page_colors() != before, "the card looks the same without its watermark")
    tap_at(scroll_to("Share as Text"))
    time.sleep(4)
    save("share-text")
    shown = " ".join(t for t in texts())
    expect(verses("hafs", 112)[1] in letters(shown), f"the shared text is '{shown[:120]}'")
    back()

    hafs_sheet(112, 1)
    tap_at(scroll_to("Share"))
    tap_at(scroll_to("Share Link"))
    time.sleep(4)
    save("share-link")
    link = next((m.group(0) for t in texts() if (m := re.search(r"https://\S+", t))), "")
    expect("/quran/112/1" in link, f"the shared link is '{link}'")
    back()
    open_link("bayaan://" + link.split("/", 3)[3].split("?")[0])
    find(page_title(604))

    hafs_sheet(2, 255)
    tap_at(scroll_to("Share"))
    tap_at(scroll_to("Share as Image"))
    time.sleep(6)
    save("share-image")
    top = shell("dumpsys activity activities | grep -m1 -i resumed")
    expect(re.search(r"(?i)chooser|resolver|intentresolver", top), f"no share sheet but {top.strip()[:120]}")
    back()


def readings_and_roots():
    """A word shows who reads it otherwise, its root finds its verses, and a found verse opens."""
    hafs_sheet(1, 4)
    tap_at(scroll_to("Word Study"))
    find(re.compile("^Word 1 of"))
    scroll_to("Read differently across the rewayat")
    save("readings")
    described = " ".join(e.description for e in elements())
    expect("read by" in described and "Warsh" in described, "the readings do not name their narrators")
    shapes = {letters(verses(r, 1)[n]) for r in ("hafs", "warsh") for n in verses(r, 1)}
    expect(len(shapes) > 7, "the bundled rewayat do not differ")
    tap_at(scroll_to(re.compile("^Search the root")))
    find(re.compile("^Root "))
    time.sleep(2)
    save("root")
    first = next((t for t in texts() if re.search(r"\b\d+:\d+\b", t)), "")
    expect(first, "the root has no verses")

    hafs_sheet(2, 255)
    tap_at(scroll_to("Similar Verses"))
    find(re.compile(r"\b3:2\b"))
    tap(re.compile(r"\b3:2\b"))
    find(page_title(50))
    expect_verse("hafs", 3, 2)


def word_audio():
    """A word is pronounced with its own clip, and says so when it cannot be loaded."""
    hafs_sheet(2, 255)
    tap_at(scroll_to("Word Study"))
    find(re.compile("^Word 1 of"))
    adb("logcat", "-c")
    tap("Play the word")
    heard = False
    end = time.monotonic() + 20
    while time.monotonic() < end and not heard:
        heard = shows("Pause") or shows("Loading…")
    save("word-playing")
    expect(heard, "the button never says that the word plays")
    end = time.monotonic() + 30
    while not shows("Play the word"):
        expect(time.monotonic() < end, "the word never ends")
        expect(not shows("Couldn't play"), "the word could not be played")
        time.sleep(1)
    network(False)
    try:
        for _ in range(5):
            tap("Next word")
        tap("Play the word")
        find("Couldn't play", seconds=30)
        save("word-offline")
    finally:
        network(True)


def page_designs():
    """Every font draws its own page, bold is thicker, and the choices last."""
    page_view()
    open_link("bayaan://mushaf?page=50")
    find(page_title(50))
    drawn = {}
    for font in ("Madani 1405", "Madani 1421", "IndoPak", "Mushaf 1440"):
        choose(font)
        end = time.monotonic() + (90 if font == "Mushaf 1440" else 15)
        time.sleep(3)
        while ink() < 0.02:
            expect(time.monotonic() < end, f"{font} draws nothing")
            time.sleep(2)
        save(f"font-{font.lower().replace(' ', '-')}")
        drawn[font] = page_colors()
    expect(len({tuple(sorted(c.items())) for c in drawn.values()}) == 4, "two fonts draw the same page")
    choose("IndoPak")
    restart()
    open_link("bayaan://mushaf?page=50")
    find(page_title(50))
    time.sleep(4)
    kept = page_colors()
    expect(abs(ink(kept) - ink(drawn["IndoPak"])) < 0.004, "IndoPak is not kept")

    choose("Madani 1421")
    time.sleep(2)
    normal = ink()
    choose("Bold")
    time.sleep(2)
    save("bold")
    expect(ink() > normal * 1.05, f"bold has {ink():.4f} ink, normal {normal:.4f}")
    choose("Normal")
    choose("Tajweed Coloring")
    time.sleep(3)
    save("tajweed")
    expect(coloured() > 0.004, "tajweed has no colours")
    choose("Tajweed Coloring")
    choose("Vertical")
    find(page_title(50))
    save("vertical")
    for _ in range(4):
        swipe()
    find(page_title(51))
    choose("Horizontal")


FIELD = re.compile("^Search surahs, ayahs, pages")


def search_in_reader(typed, wanted):
    """Opens the first result of the reader's search that says `wanted`."""
    tap("Search")
    tap(FIELD)
    type_text(typed)
    end = time.monotonic() + 30
    while True:
        rows = [e for e in elements() if e.says(wanted) and "EditText" not in e.kind]
        if rows:
            tap_at(rows[0])
            return
        expect(time.monotonic() < end, f"'{typed}' does not find {wanted.pattern}")
        time.sleep(1)


def search_and_jump():
    """The reader's search goes to a verse, a surah, a juz, a page and a word."""
    page_view()
    for typed, wanted, page in (
        ("2:255", re.compile(r"\b2:255\b"), 42),
        ("18", re.compile("Al-Kahf"), 293),
        ("juz 3", re.compile("^Juz 3$"), 42),
        ("page 604", re.compile("^Page 604"), 604),
        ("maryam", re.compile("Maryam"), 305),
    ):
        search_in_reader(typed, wanted)
        find(page_title(page))
    save("jumped")


def search_recents():
    """The reader's search offers bookmarks and what was opened before, until it is cleared."""
    hafs_sheet(36, 1)
    if shows("Bookmark"):
        tap("Bookmark")
    page_view()
    search_in_reader("2:255", re.compile(r"\b2:255\b"))
    find(page_title(42))
    search_in_reader("page 100", re.compile("^Page 100"))
    find(page_title(100))
    tap("Search")
    save("search-start")
    chip = scroll_to(re.compile(r"\b36:1\b"), tries=2)
    tap_at(chip)
    find(page_title(440))
    restart()
    open_link("bayaan://mushaf?page=1")
    tap("Search")
    tap(FIELD)
    find(re.compile("(?i)^Recent searches$"))
    save("search-recents")
    tap(re.compile("^Page 100"))
    find(page_title(100))
    tap("Search")
    tap(FIELD)
    tap("Clear")
    find("Search the Mushaf")
    for _ in range(3):
        if not shows("Mushaf settings"):
            back()
    hafs_sheet(36, 1)
    tap("Remove Bookmark")


def list_extras():
    """The list shows translation, transliteration, footnotes and the words one by one."""
    list_view()
    verse_link(2, 255)
    expect_verse("hafs", 2, 255)
    if not any("Ever-Living" in text for text in texts()):
        choose("Translations")
        verse_link(2, 255)
    scroll_to(re.compile("Ever-Living"), tries=4)
    save("list-translation")
    choose("Transliteration")
    verse_link(112, 1)
    markup = json.loads((DATA / "transliteration.json").read_text("utf-8"))["112:1"]["t"]
    expect_text(re.sub("<[^>]*>", "", markup))
    save("list-transliteration")
    choose("Transliteration")
    choose("Word by Word")
    verse_link(112, 1)
    find("Say")
    expect_text("(the) One")
    save("list-words")
    choose("Word by Word")
    verse_link(112, 1)
    expect_verse("hafs", 112, 1)


def list_pages_and_tablet():
    """The list goes on from one surah to the next, and a tablet shows two facing pages."""
    list_view()
    verse_link(2, 286)
    expect_verse("hafs", 2, 286)
    for _ in range(4):
        width, height = screen_size()
        shell(f"input swipe {width // 5} {height // 2} {width * 4 // 5} {height // 2} 250")
        time.sleep(2)
        if shows("3:1"):
            break
    save("list-next-page")
    expect_verse("hafs", 3, 1)
    choose("Mushaf")
    try:
        shell("wm size 2560x1600; wm density 240")
        time.sleep(4)
        open_link("bayaan://mushaf?page=42")
        find(re.compile("^Mushaf, Page 42"))
        find(re.compile("^Mushaf, Page 41"))
        save("tablet-spread")
        shell("input swipe 500 800 2100 800 250")
        time.sleep(2)
        find(re.compile("^Mushaf, Page 43"))
        find(re.compile("^Mushaf, Page 44"))
        save("tablet-turned")
    finally:
        shell("wm size reset; wm density reset")
        time.sleep(4)


def last_read():
    """The reader opens again on the page, in the rewayah and in the view it was left with."""
    page_view()
    open_link("bayaan://mushaf?page=77")
    find(page_title(77))
    width, height = screen_size()
    shell(f"input swipe {width // 5} {height // 2} {width * 4 // 5} {height // 2} 250")
    find(page_title(78))
    choose(re.compile("^Rewayah: "), REWAYAT["warsh"][0])
    find(page_title(78))
    restart()
    open_tab("Home")
    save("home-continue")
    open_link("bayaan://mushaf")
    find(page_title(78))
    find(re.compile("Warsh"))
    choose("List")
    shell("input keyevent KEYCODE_HOME")
    time.sleep(3)
    shell(f"am start -n {walk.ACTIVITY}")
    find(page_title(78))
    restart()
    open_link("bayaan://mushaf")
    find(page_title(78))
    find(re.compile(r"^\d+:\d+$"))
    save("reader-restored")
    choose(re.compile("^Rewayah: "), REWAYAT["hafs"][0])


def sheet_in_player():
    """A verse of the full player's text has the same actions, and plays from there."""
    open_link("bayaan://reciter/mishary-alafasi/67")
    if not shows("Close player"):
        tap(re.compile("^Play$|^Surah Al-Mulk,"))
    wait_for_media(PLAYING)
    open_link("bayaan://player")
    find("Close player")
    for _ in range(4):
        if shows("67:3"):
            break
        width, height = screen_size()
        shell(f"input swipe {width // 2} {height // 2} {width // 2} {height * 3 // 10} 400")
        time.sleep(1)
    expect_verse("hafs", 67, 3)
    x, y = find("67:3").center
    shell(f"input swipe {screen_size()[0] // 2} {y + 120} {screen_size()[0] // 2} {y + 120} 900")
    find("Word Study")
    save("player-sheet")
    expect(any(t.startswith("67:3") for t in texts()), "the sheet does not name 67:3")
    tap("Play from Here")
    time.sleep(3)
    state = media()
    expect(state[1] > 10_000, f"it plays from {state[1]} ms")
    if shows("Close player"):
        tap("Close player")
    stop_playing()


def turning():
    """The reader turns with the phone and keeps its page; the other pages stay upright."""
    page_view()
    try:
        shell("settings put system accelerometer_rotation 0; settings put system user_rotation 1")
        time.sleep(4)
        find(page_title(42))
        width, height, _ = pixels()
        save("sideways")
        expect(width > height, "the reader stays upright")
        expect(ink() > 0.01, "the turned page is empty")
        shell("settings put system user_rotation 0")
        time.sleep(3)
        find(page_title(42))
        save("upright-again")
    finally:
        shell("settings put system user_rotation 0")


def colours_on_the_page():
    """The divine names, the passages and the reading theme change the page's colours, and stay."""
    page_view()
    open_link("bayaan://mushaf?page=2")
    find(page_title(2))
    time.sleep(3)
    before = page_colors()
    paper = max(before, key=before.get)
    choose(re.compile("^Highlight Allah"))
    time.sleep(2)
    save("divine-names")
    expect(coloured() > coloured(before) + 0.0005, "the divine names have no colour")
    choose(re.compile("^Highlight Allah"))
    choose("Thematic Highlighting")
    time.sleep(2)
    save("passages")
    expect(len(page_colors()) != len(before), "the passages are not marked")
    choose("Thematic Highlighting")
    tap("Mushaf settings")
    tap_at(scroll_to("Reading Theme"))
    save("themes")
    tap("Dark")
    back()
    back()
    time.sleep(2)
    save("dark-page")
    dark = page_colors()
    expect(sum(max(dark, key=dark.get)) < sum(paper), "the page is not darker")
    open_tab("Settings")
    tap("Light")


FLOWS = [
    rewayah_sheet,
    every_rewayah,
    differences,
    saved_items,
    play_from_here,
    translations,
    tafseer,
    study_pages,
    copy_and_paste,
    share,
    readings_and_roots,
    word_audio,
    page_designs,
    search_and_jump,
    search_recents,
    list_extras,
    list_pages_and_tablet,
    last_read,
    sheet_in_player,
    turning,
    colours_on_the_page,
]


def reset():
    """Leaves the phone upright, online and on the page view of Hafs, also after a failed flow."""
    shell("settings put system user_rotation 0; svc wifi enable; svc data enable; wm size reset; wm density reset")
    shell(f"am force-stop {PACKAGE}")
    shell(f"am start -W -n {walk.ACTIVITY}")
    time.sleep(3)


def main():
    if len(sys.argv) < 2:
        print(__doc__, file=sys.stderr)
        return 1
    shell(f"am start -W -n {walk.ACTIVITY}")
    find(re.compile("^(Skip|Home)$"), seconds=120)
    time.sleep(3)
    if shows("Skip"):
        tap("Skip")
    return walk.run(FLOWS, after_each=reset, prefix="reading")


if __name__ == "__main__":
    sys.exit(main())
