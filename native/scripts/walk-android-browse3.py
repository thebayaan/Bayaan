#!/usr/bin/env python3
# @ai-generated
"""Walks through finding: roots, reciters by rewayah, the surah lists, the cards on Home.

Also the reading themes, the pages about the app and the tablet's layout.

Prerequisites: as for walk-android.py. The flow before the last deletes the app's data.

Usage:
  ./scripts/walk-android-browse3.py <output-dir> [flow ...]

Output: a screenshot and the element tree of every checked screen. Exits with 1 when a flow failed.
"""

import importlib.util
import re
import sys
import time
from pathlib import Path

spec = importlib.util.spec_from_file_location("lists", Path(__file__).with_name("walk-android-browse2.py"))
lists = importlib.util.module_from_spec(spec)
spec.loader.exec_module(lists)
listening, browse, walk = lists.listening, lists.browse, lists.walk

Failed, back, elements, expect, find, open_link, open_tab, save, shell, shows, tap, type_text, wait_for_media = (
    getattr(walk, name) for name in (
        "Failed", "back", "elements", "expect", "find", "open_link", "open_tab", "save", "shell", "shows", "tap",
        "type_text", "wait_for_media",
    )
)
headset, hold, playback, reciter_page, restart, surah_menu, wait_for = (
    getattr(listening, name) for name in (
        "headset", "hold", "playback", "reciter_page", "restart", "surah_menu", "wait_for",
    )
)
clear_field, is_on, open_section, scroll_to, tap_at, wait_gone = (
    getattr(browse, name) for name in (
        "clear_field", "is_on", "open_section", "scroll_to", "tap_at", "wait_gone",
    )
)
wait_for_track, close_player = lists.wait_for_track, lists.close_player
PLAYING, PAUSED, PACKAGE, RECITER = walk.PLAYING, walk.PAUSED, walk.PACKAGE, walk.RECITER
OTHER = lists.OTHER
RESULT = re.compile(r"^(?!.*Search).*\b\d+:\d+\b")


def labels():
    return [e.description or e.text for e in elements() if e.description or e.text]


def surah_rows():
    """The surahs of a list, from top to bottom and from left to right."""
    rows = [e for e in elements() if re.match(r"^Surah .+ verses", e.description)]
    return [re.match(r"^Surah ([^,]+)", e.description).group(1) for e in sorted(rows, key=lambda e: e.center[::-1])]


def open_search(typed):
    open_tab("Search")
    if shows("Cancel"):
        tap("Cancel")
    tap(re.compile(""), kind="EditText")
    clear_field(12)
    if typed:
        type_text(typed)
        time.sleep(3)


# ── Flows ────────────────────────────────────────────────────────────────────────────────────────


def search_roots():
    """A word offers its root, the root lists its verses, and an opened verse is in the recent searches.

    `adb` types only Latin letters: "wfv" are the keys of the Arabic word for patience.
    """
    open_search("wfv")
    root = find(re.compile("ص ب ر"))
    save("search-root")
    tap_at(root)
    find(RESULT, seconds=30)
    time.sleep(2)
    save("search-root-opened")
    shown = labels()
    print(f"        for the root: {[text[:40] for text in shown[:14]]}", flush=True)
    expect(any("ص ب ر" in text for text in shown), "the search is not for the root")

    hit = next(e for e in elements() if RESULT.search(e.description))
    verse = re.search(r"\d+:\d+", hit.description).group()
    tap_at(hit)
    find(re.compile(r"^Page \d+\b"))
    save("verse-opened")
    for again in (False, True):
        if again:
            browse.restart()
        open_search("")
        recent = [e for e in elements() if re.search(rf"\b{verse}\b", e.description or e.text)]
        save("recent-verse")
        expect(recent, f"{verse} is not in the recent searches" + (" after a restart" if again else ""))
    tap_at(recent[0])
    find(re.compile(r"^Page \d+\b"))


def reciters_by_rewayah():
    """The reciters can be searched and narrowed to a rewayah, and the filter can be cleared."""

    def count():
        text = next((e.text for e in elements() if re.match(r"^\d+ reciters?", e.text)), "")
        return int(text.split()[0]) if text else 0

    open_tab("Home")
    tap(re.compile(r"^[A-Z ]+, (Browse the Full|Explore Every|Every Voice|A World|All Reciters|Every Reciter)"))
    find("Browse All")
    save("browse-all")
    tap("Nafi'")
    tap("Warsh")
    time.sleep(2)
    warsh = count()
    save("browse-warsh")
    expect(5 < warsh < 60, f"{warsh} reciters have Warsh")
    expect(not shows("Hafs"), "a reciter without Warsh is in the list")
    tap("Clear All")
    wait_gone("Clear All")
    find("Hafs")

    tap("Filter Reciters")
    find("Rewayat Types")
    save("filter-sheet")
    tap("Close")
    tap(re.compile("^Search reciters"), kind="EditText")
    type_text("hussary")
    find(re.compile("^Mahmoud Khalil Al-Hussary"))
    save("browse-search")
    tap(re.compile("^Mahmoud Khalil Al-Hussary"))
    find("Play all")


def surah_lists():
    """The order and the look of the surah list stay after a restart, and a tap opens the surah."""
    open_tab("Surahs")
    was_cards = shows("Switch to list view")
    expect(surah_rows()[:2] == ["Al-Fatihah", "Al-Baqarah"], f"the list starts with {surah_rows()[:3]}")
    tap("Switch to list view" if was_cards else "Switch to card grid")
    tap("Rev")
    time.sleep(2)
    save("surahs-revelation")
    expect(surah_rows()[0] == "Al-Alaq" or "Alaq" in surah_rows()[0], f"revelation starts with {surah_rows()[:3]}")
    restart()
    open_tab("Surahs")
    save("surahs-after-restart")
    expect("Alaq" in surah_rows()[0], f"after a restart the list starts with {surah_rows()[:3]}")
    expect(shows("Switch to list view") != was_cards, "the look of the list is lost after a restart")
    tap(re.compile("^Surah Al-['ʿ‘]?Alaq,"))
    find(re.compile(r"^Page 597\b"))
    open_tab("Surahs")
    tap("Asc")
    tap("Switch to card grid" if was_cards else "Switch to list view")

    open_tab("Search")
    surahs = [e for e in elements() if e.says("Surahs")]
    tap_at(min(surahs, key=lambda e: e.center[1]))
    find("All Surahs")
    save("all-surahs")
    tap(re.compile("^Search surahs"), kind="EditText")
    type_text("mulk")
    time.sleep(2)
    save("all-surahs-search")
    expect(surah_rows() == ["Al-Mulk"], f"'mulk' finds {surah_rows()}")


def heroes():
    """The big cards on Home and Surahs do what they say."""
    open_tab("Home")
    tap(re.compile("^[A-Z &]+, (Shuffle & Listen|Let the Quran|Hear something|Discover a new|Surprise me|Explore the|"
                   "A recitation|Random)"))
    wait_for_media(PLAYING)
    save("random-recitation")
    title = playback()[3]
    print(f"        random: {title}", flush=True)
    expect(title and title != "null", "the random recitation has no title")
    close_player()
    headset("pause")

    open_link("bayaan://mushaf?page=77")
    find(re.compile(r"^Page 77\b"))
    time.sleep(3)
    back()
    open_tab("Surahs")
    save("continue-reading")
    tap("CONTINUE READING")
    find(re.compile(r"^Page 77\b"))


def cards_on_home():
    """The menu of a "Continue Listening" card, and clearing the shelf."""
    # The shelf keeps one card for each reciter.
    listening.play_surah("An-Nas")
    time.sleep(6)
    reciter_page(slug=lists.OTHER_SLUG, name=OTHER)
    tap_at(listening.surah_row("Al-Falaq"))
    wait_for_track("Al-Falaq", OTHER)
    time.sleep(6)
    headset("pause")
    open_tab("Home")
    find("Continue Listening")
    card = [e for e in elements() if e.says(re.compile("An-Nas")) and e.center[1] < 1900]
    expect(card, "An-Nas has no card")
    hold(card[0])
    save("card-menu")
    for entry in ("Continue playing", "Add to queue", "Go to reciter", "Add to loved", "Remove from recents"):
        expect(shows(re.compile(f"^{entry}")), f"the menu has no '{entry}'")
    tap("Remove from recents")
    time.sleep(2)
    save("card-removed")

    def cards(name):
        return [e for e in elements() if e.says(re.compile(name)) and e.center[1] < 1900]

    expect(not cards("An-Nas"), "the removed card is still there")
    # By now the next surah of this reciter may play.
    expect(cards(f"^{OTHER}$"), "the other card went as well")
    hold(cards(f"^{OTHER}$")[0])
    tap("Go to reciter")
    find("Play all")
    open_tab("Home")
    tap("Clear")
    wait_gone("Continue Listening")
    restart()
    find("Featured Reciters")
    save("recents-cleared")
    expect(not shows("Continue Listening"), "the shelf came back after a restart")


def reading_themes():
    """Every reading theme changes the page, and the chosen one is there after a restart."""
    papers = {}

    def paper():
        lists_page = load_reading().page_colors(step=9)
        return max(lists_page, key=lists_page.get)

    def open_themes():
        open_tab("Settings")
        tap("Mushaf Settings")
        section = scroll_to("READING THEME")
        # The row with the name of the theme is the next thing under the heading.
        rows = [e for e in elements() if e.text and e.center[1] > section.center[1]]
        tap_at(min(rows, key=lambda e: e.center[1]))
        find("Changing appearance mode applies to the entire app")

    for mode, themes in (
        ("Light", ("Cream", "Parchment", "White", "Sage", "Rose", "Cool Gray", "Sand")),
        ("Dark", ("Dark Navy", "Dark Sepia", "True Black", "Dark Sage", "Charcoal", "Indigo", "Dark Amber")),
    ):
        open_themes()
        tap(mode)
        for theme in themes:
            tap(theme)
            time.sleep(1)
            if theme != themes[-1]:
                papers[theme] = paper()
        open_link("bayaan://mushaf?page=3")
        find(re.compile(r"^Page 3\b"))
        time.sleep(3)
        page = paper()
        save(f"theme-page-{mode.lower()}")
        # The app comes back to the page, not to Home.
        browse.restart()
        open_link("bayaan://mushaf?page=3")
        find(re.compile(r"^Page 3\b"))
        time.sleep(3)
        expect(paper() == page, f"{themes[-1]} is {page}, after a restart {paper()}")
    print(f"        {papers}", flush=True)
    save("theme-after-restart")
    expect(len(set(papers.values())) == len(papers), f"two themes look the same: {papers}")
    open_themes()
    tap("Light")
    tap("Cream")


def load_reading():
    """The reading walk, for its look at the colours of the screen."""
    if not hasattr(load_reading, "module"):
        load_reading.module = lists.load("reading", "walk-android-reading.py")
    return load_reading.module


def reciter_page_details():
    """Search, order and loved filter on a reciter's page; favourites from the list; a playlist's colour."""
    reciter_page(order="Rev")
    time.sleep(1)
    save("reciter-revelation")
    expect("Alaq" in surah_rows()[0], f"revelation starts with {surah_rows()[:3]}")
    tap("Asc")
    surah_menu("Al-Fatihah")
    tap("Add to Loved")
    time.sleep(1)
    tap("Loved")
    time.sleep(2)
    save("reciter-loved")
    expect(surah_rows() == ["Al-Fatihah"], f"the loved filter shows {surah_rows()}")
    tap("Loved")
    surah_menu("Al-Fatihah")
    tap("Remove from Loved")
    field = [e for e in elements() if e.says("Search")]
    tap_at(min(field, key=lambda e: e.center[1]))
    tap("Search surahs")
    type_text("mulk")
    time.sleep(2)
    save("reciter-search")
    tap(re.compile("^Surah Al-Mulk,"))
    wait_for_track("Al-Mulk", RECITER)
    headset("pause")

    open_section("Reciters")
    tap("Add Reciters")
    for typed, name in (("alafasi", RECITER), ("alqatami", OTHER)):
        tap(re.compile(""), kind="EditText")
        clear_field(12)
        type_text(typed)
        time.sleep(1)
        rows = [e for e in elements() if e.says(re.compile(f"^{name}")) and "EditText" not in e.kind]
        expect(rows, f"the list has no {name}")
        tap_at(rows[0])
    save("favourites-picker")
    tap("Done")
    restart()
    open_section("Reciters")
    find("2 reciters")
    find(re.compile(f"^{OTHER}"))
    save("favourites-after-restart")
    for name in (RECITER, OTHER):
        tap(f"More options for {name}")
        tap("Remove from Favorites")
        time.sleep(1)
    find("No favorite reciters yet")


def about_the_app():
    """The pages about the app say something, and the links leave for the right address."""

    def open_row(name):
        open_tab("Settings")
        tap_at(scroll_to(name))

    open_row("About Bayaan")
    find("Our Mission")
    save("about")
    open_row("Credits")
    find("QURAN DATA")
    save("credits")
    wrong = []
    for name, address in (
        ("Feature Requests", "http"), ("Contribute on GitHub", "github.com"), ("Terms of Service", "http"),
        ("Privacy Policy", "http"), ("Help & Support", "mailto|http"), ("Write a Review", "market|play.google"),
    ):
        shell("logcat -c")
        open_row(name)
        time.sleep(4)
        log = shell("logcat -d -s ActivityTaskManager")
        starts = re.findall(r"START u0 \{(act=android.intent.action\.(?:VIEW|SENDTO)[^}]*)", log)
        print(f"        {name}: {starts[:1]}", flush=True)
        if not any(re.search(address, start) for start in starts):
            wrong.append(name)
            save("FAILED-external")
        shell(f"am start -W -n {walk.ACTIVITY}")
        time.sleep(2)
    expect(not wrong, f"these open nothing: {', '.join(wrong)}")


def tablet():
    """On a tablet every entry of the sidebar opens its page, and settings stand beside their list."""
    walk.renderer("skiavk")
    shell("wm size 2560x1600; wm density 240; settings put system accelerometer_rotation 0")
    try:
        restart()
        for tab, there in (
            ("Home", "Featured Reciters"), ("Surahs", re.compile("^Surah Al-Fatihah,")),
            ("Search", "Juz Amma"), ("Adhkar", re.compile("^Morning")), ("Settings", "Reciter Choice"),
        ):
            side = [e for e in elements() if e.says(tab) and e.center[0] < 460]
            expect(side, f"the sidebar has no {tab}")
            tap_at(side[0])
            find(there)
            save(f"tablet-{tab.lower()}")
        tap("Reciter Choice")
        find("Ask Every Time")
        expect(shows("Default Reciter"), "the list of settings went away")
        save("tablet-split")
        open_link("bayaan://search")
        tap(re.compile(""), kind="EditText")
        type_text("kahf")
        tap(re.compile("^18 . Al-Kahf$"))
        find(re.compile(r"^Page 293\b"))
        save("tablet-opened")
    finally:
        shell("wm size reset; wm density reset")
        walk.renderer("skiagl")


def filter_sheet():
    """The filters of the reciter list count after "Apply", and "Reset" takes them back."""
    open_tab("Search")
    tap_at(min((e for e in elements() if e.says("Reciters")), key=lambda e: e.center[1]))
    find("Browse All")
    tap("Filter Reciters")
    find("Rewayat Types")
    tap_at(scroll_to(re.compile("^Warsh")))
    save("filter-chosen")
    tap("Apply")
    find(re.compile(r"^\d+ reciters? found"))
    time.sleep(1)
    save("filter-applied")
    expect(not shows("Hafs"), "a reciter without Warsh is in the list")
    tap("Filter Reciters")
    tap("Reset")
    if shows("Apply"):
        tap("Apply")
    find("Hafs")
    expect(not shows("Clear All"), "a filter is left after the reset")


def shared_recitation():
    """A shared surah carries the link to this recitation, and the link plays it."""
    reciter_page()
    surah_menu("Al-Kawthar")
    tap("Share")
    time.sleep(4)
    save("share-surah")
    link = next((m.group(0) for text in labels() if (m := re.search(r"https://\S+", text))), "")
    print(f"        shared: {link}", flush=True)
    expect("/reciter/mishary-alafasi/108" in link, f"the shared link is '{link}'")
    back()
    lists.follow(link)
    wait_for_track("Al-Kawthar", RECITER)
    headset("pause")


def own_shelves():
    """Favourites and playlists have shelves on Home, and a playlist keeps its colour."""
    open_link("bayaan://reciter/" + lists.OTHER_SLUG)
    tap("Favorite")
    find("Favorited")
    open_tab("Collection")
    tap("Add to Collection")
    tap("Create New Playlist")
    tap("Playlist Name")
    type_text("Green walk")
    tap("Green")
    tap("Save")
    restart()
    open_section("Playlists")
    tap("Green walk")
    tap("More options for Green walk")
    tap("Edit Playlist")
    save("playlist-colour")
    expect(is_on("Green"), "the playlist lost its colour")
    tap("Cancel")

    open_tab("Home")
    scroll_to("Your Favorites")
    save("shelf-favourites")
    tap_at(scroll_to(re.compile(f"^{OTHER}")))
    find("Favorited")
    tap("Favorited")
    open_tab("Home")
    scroll_to("Your Playlists")
    save("shelf-playlists")
    tap_at(scroll_to(re.compile("^Green walk")))
    find("More options for Green walk")
    tap("More options for Green walk")
    tap("Delete Playlist")
    tap("Delete")
    open_tab("Home")
    time.sleep(2)
    for _ in range(3):
        expect(not shows("Your Playlists"), "the shelf stays without a playlist")
        browse.scroll()


def welcome_to_the_end():
    """All welcome cards up to "Get Started", which ends them for good."""
    shell(f"pm clear {PACKAGE}")
    shell(f"am start -W -n {walk.ACTIVITY}")
    find("Welcome to Bayaan", seconds=90)
    for _ in range(20):
        if shows("Get Started"):
            break
        tap("Next")
    save("welcome-last")
    tap("Get Started")
    find("Home")
    expect(not shows("Get Started"), "the last card stays")
    restart()
    time.sleep(3)
    expect(not shows("Skip") and not shows("Get Started"), "the welcome cards came back")


FLOWS = [
    search_roots,
    reciters_by_rewayah,
    surah_lists,
    heroes,
    cards_on_home,
    reading_themes,
    reciter_page_details,
    about_the_app,
    filter_sheet,
    shared_recitation,
    own_shelves,
    welcome_to_the_end,
    # Last: the emulator does not always survive the large screen.
    tablet,
]


if __name__ == "__main__":
    sys.exit(listening.start([lists.guarded(flow) for flow in FLOWS], "browse3", __doc__))
