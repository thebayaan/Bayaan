#!/usr/bin/env python3
# @ai-generated
"""Goes through the reader's setup: fonts, search, the list, two pages, turning, colours and where it opens again.

Prerequisites and usage: as for walk-android-reading.py.
"""

import importlib.util
import json
import re
import sys
import time
from pathlib import Path

spec = importlib.util.spec_from_file_location("reading", Path(__file__).with_name("walk-android-reading.py"))
reading = importlib.util.module_from_spec(spec)
spec.loader.exec_module(reading)

names = (
    "back choose coloured elements expect expect_text expect_verse expect_verses find hafs_sheet in_hafs ink list_view media "
    "open_link open_tab page_colors page_title page_view pixels restart save screen_size scroll_to shell shows "
    "stop_playing swipe tap tap_at texts type_text verse_link walk wait_for_media DATA PLAYING REWAYAT"
)
globals().update({name: getattr(reading, name) for name in names.split()})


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
    try:
        for _ in range(6):
            swipe()
            if shows(page_title(51)):
                break
        find(page_title(51), seconds=3)
    finally:
        choose("Horizontal")


FIELD = re.compile("^Search surahs, ayahs, pages")


def search_in_reader(typed, wanted):
    """Opens the first result of the reader's search that says `wanted`."""
    tap("Search")
    tap(FIELD)
    type_text(typed)
    end = time.monotonic() + 30
    while True:
        rows = [e for e in elements() if e.says(wanted) and "EditText" not in e.kind and "Search surahs" not in e.description]
        # The field says what was typed, too: results stand under it.
        rows = [e for e in rows if e.box[1] > screen_size()[1] * 0.125 and e.text != typed]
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
    # The bookmarks stand over the list of surahs, which the title opens.
    tap(page_title(100))
    find(re.compile("(?i)^bookmarks$"))
    save("search-start")
    tap(re.compile(r"\b36:1\b"))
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


def transliteration():
    """Turns the transliteration of the verses on or off; another switch of that name, above it, is for single words."""
    tap("Mushaf settings")
    find("Mushaf Settings")
    is_past_words = False
    for _ in range(8):
        shown = elements()
        size = next((e for e in shown if e.says(re.compile("^Arabic Font Size"))), None)
        rows = [e for e in shown if e.text == "Transliteration"]
        if size:
            rows = [e for e in rows if e.center[1] > size.center[1]]
            is_past_words = True
        if rows and is_past_words:
            tap_at(rows[0])
            back()
            find("Mushaf settings")
            return
        swipe()
    raise walk.Failed("the verses' transliteration is not in the settings")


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
    transliteration()
    verse_link(112, 1)
    markup = json.loads((DATA / "transliteration.json").read_text("utf-8"))["112:1"]["t"]
    expect_text(re.sub("<[^>]*>", "", markup))
    save("list-transliteration")
    transliteration()
    choose("Word by Word")
    verse_link(112, 1)
    expect_text("Say")
    expect_text("(is) Allah")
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
    wait_for_media(PLAYING)
    open_link("bayaan://player")
    find("Close player")
    # The text follows the recitation, so it stands still only when that does.
    tap("Pause")
    for _ in range(4):
        # Its text stands under the number, which can show alone at the lower edge.
        if shows("67:3") and find("67:3").center[1] < screen_size()[1] * 0.45:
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
    heading = scroll_to(re.compile("(?i)^reading theme$"))
    rows = [e for e in elements() if e.text and e.box[1] > heading.box[3]]
    tap_at(min(rows, key=lambda e: e.box[1]))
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


if __name__ == "__main__":
    sys.exit(reading.main(FLOWS, prefix="reading2"))
