#!/usr/bin/env python3
# @ai-generated
"""Walks through what plays from a list, what a link plays, and what clearing and downloading leave behind.

Each flow looks at the title, the reciter and the order of the queue, not only at whether something plays.

Prerequisites: as for walk-android.py.

Usage:
  ./scripts/walk-android-browse2.py <output-dir> [flow ...]

Output: a screenshot and the element tree of every checked screen. Exits with 1 when a flow failed.
"""

import functools
import importlib.util
import re
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent


def load(name, file):
    spec = importlib.util.spec_from_file_location(name, HERE / file)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


listening = load("listening", "walk-android-listening.py")
browse = load("browse", "walk-android-browse.py")
walk = listening.walk
# One helper for both, so that pictures are numbered through and a failure is one kind of thing.
for shared in browse.from_walk:
    setattr(browse, shared, getattr(walk, shared))
browse.walk = walk

Failed, elements, expect, find, open_link, open_tab, save, shell, shows, tap, type_text, wait_for_media = (
    getattr(walk, name) for name in (
        "Failed", "elements", "expect", "find", "open_link", "open_tab", "save", "shell", "shows", "tap",
        "type_text", "wait_for_media",
    )
)
(
    headset, hold, network, open_queue, playback, reciter_page, restart, surah_menu, surah_row, upcoming_further,
    wait_for,
) = (
    getattr(listening, name) for name in (
        "headset", "hold", "network", "open_queue", "playback", "reciter_page", "restart", "surah_menu", "surah_row",
        "upcoming_further", "wait_for",
    )
)
clear_field, is_on, open_section, open_verse_sheet, scroll_to, tap_at, wait_gone = (
    getattr(browse, name) for name in (
        "clear_field", "is_on", "open_section", "open_verse_sheet", "scroll_to", "tap_at", "wait_gone",
    )
)
PLAYING, PAUSED, RECITER = walk.PLAYING, walk.PAUSED, walk.RECITER
OTHER_SLUG, OTHER = listening.OTHER_RECITER


def guarded(flow):
    """A slip in one flow counts as its failure and does not end the round."""

    @functools.wraps(flow)
    def run():
        try:
            flow()
        except (AttributeError, IndexError, KeyError, TypeError, ValueError) as error:
            raise Failed(f"{type(error).__name__}: {error}") from error

    return run


def wait_for_track(title, *parts, seconds=40):
    """Waits until the title plays. The other parts are its rewayah or its reciter.

    The media session knows the title and the rewayah; the reciter stands in the app's player.
    """
    wait_for(lambda: title in playback()[3], seconds, f"it plays '{playback()[3]}', not {title}")
    wait_for_media(PLAYING)
    for part in parts:
        if part in playback()[3]:
            continue
        full = shows("Close player")
        wanted = re.compile(re.escape(part)) if full else re.compile(f"^{re.escape(title)}, .*{re.escape(part)}")
        wait_for(lambda wanted=wanted: shows(wanted), 15, f"{title} is not by {part}")


def numbers():
    """The surah numbers under "Up Next", with those that a swipe brings up.

    Paused: a short surah would end before the queue is read.
    """
    headset("pause")
    wait_for_media(PAUSED)
    open_queue()
    found = [int(row.split(".")[0]) for row in upcoming_further()]
    print(f"        up next: {found}", flush=True)
    return found


def close_player():
    if shows("Close player"):
        tap("Close player")


def tap_play_all(label="Play"):
    """The big button of a list. The small player's button of the same name is further down."""
    tap_at(find(label))
    time.sleep(2)


def add_to_playlist(playlist, surah, **page):
    reciter_page(**page)
    surah_menu(surah)
    tap("Add to Collection")
    tap(re.compile(f"^{playlist}"))


def new_playlist(name):
    open_tab("Collection")
    tap("Add to Collection")
    tap("Create New Playlist")
    tap("Playlist Name")
    type_text(name)
    tap("Save")


def open_playlist(name):
    open_section("Playlists")
    tap(name)
    find(re.compile(r"^\d+ surahs?$"))


def delete_playlist(name):
    open_playlist(name)
    tap(f"More options for {name}")
    tap("Delete Playlist")
    tap("Delete")


def remove_downloads():
    open_tab("Settings")
    tap_at(scroll_to("Storage"))
    find("Remove all downloads")
    tap("Remove")
    find(re.compile("^Are you sure"))
    tap("Remove")
    find("All downloads have been removed.")


def set_choice(method, ask=False):
    open_tab("Settings")
    tap_at(scroll_to("Reciter Choice"))
    find("Ask Every Time")
    if is_on("Ask Every Time") != ask:
        tap("Ask Every Time")
    if method:
        tap(method)
        browse.expect_on(method)


# ── Flows ────────────────────────────────────────────────────────────────────────────────────────


def reciter_play_all():
    """Play all follows the order and the rewayah of the page; Shuffle mixes the same surahs."""
    reciter_page(order="Asc")
    tap("Play all")
    wait_for_track("Al-Fatihah", RECITER)
    save("play-all")
    following = numbers()
    expect(following[:3] == [2, 3, 4], f"after Al-Fatihah come {following}")
    close_player()

    reciter_page(order="Desc")
    tap("Play all")
    wait_for_track("An-Nas", RECITER)
    following = numbers()
    expect(following[:3] == [113, 112, 111], f"after An-Nas come {following}")
    close_player()

    reciter_page(order="Asc")
    tap(re.compile("^Al-Duri"))
    tap("Play all")
    # He recorded six surahs in it.
    wait_for_track("Yusuf", "Al-Duri")
    save("play-all-rewayah")
    following = numbers()
    expect(following[:3] == [14, 25, 87], f"after Yusuf come {following}")
    close_player()

    reciter_page(order="Asc")
    tap(re.compile("^Hafs"))
    tap("Shuffle")
    time.sleep(3)
    wait_for_media(PLAYING)
    mixed = numbers()
    save("shuffled")
    expect(len(mixed) > 2 and mixed != list(range(mixed[0], mixed[0] + len(mixed))), f"Shuffle plays {mixed}")
    expect("Al-Duri" not in playback()[3], f"Shuffle plays another rewayah: {playback()[3]}")
    close_player()


def system_playlist_order():
    """A playlist of the app plays in its order, from the tapped row on, or mixed."""

    def open_juz_amma():
        open_tab("Search")
        tap("Juz Amma")
        find("78. An-Naba")

    open_juz_amma()
    tap_play_all()
    wait_for_track("An-Naba")
    following = numbers()
    expect(following[:3] == [79, 80, 81], f"after An-Naba come {following}")
    close_player()

    open_juz_amma()
    tap("81. At-Takwir")
    wait_for_track("At-Takwir")
    save("system-playlist-row")
    following = numbers()
    expect(following[:3] == [82, 83, 84], f"after At-Takwir come {following}")
    close_player()

    open_juz_amma()
    tap("Shuffle")
    time.sleep(4)
    wait_for_media(PLAYING)
    mixed = numbers()
    save("system-playlist-shuffled")
    expect(all(78 <= n <= 114 for n in mixed), f"Shuffle plays surahs of other playlists: {mixed}")
    expect(len(mixed) > 2 and mixed != list(range(mixed[0], mixed[0] + len(mixed))), f"Shuffle plays {mixed}")
    close_player()


def own_playlist_order():
    """A playlist with two reciters plays in the order it was moved to."""
    new_playlist("Order walk")
    add_to_playlist("Order walk", "An-Nas")
    add_to_playlist("Order walk", "Al-Falaq", slug=OTHER_SLUG, name=OTHER)
    add_to_playlist("Order walk", "Al-Ikhlas")
    open_playlist("Order walk")
    # The newest is first: 112, 113, 114. The first one goes down by one.
    tap("More options for Al-Ikhlas")
    tap_at(scroll_to("Move down"))
    time.sleep(2)
    save("playlist-moved-down")
    order = browse.order_of(["Al-Ikhlas", "Al-Falaq", "An-Nas"])
    expect(order == ["Al-Falaq", "Al-Ikhlas", "An-Nas"], f"after moving down: {order}")

    tap_play_all()
    wait_for_track("Al-Falaq", OTHER)
    headset("next")
    wait_for_track("Al-Ikhlas", RECITER)
    headset("next")
    wait_for_track("An-Nas", RECITER)
    save("playlist-last")

    open_playlist("Order walk")
    tap("Shuffle")
    wait_for_media(PLAYING)
    time.sleep(2)
    first = next((n for n in ("Al-Falaq", "Al-Ikhlas", "An-Nas") if n in playback()[3]), None)
    expect(first, f"Shuffle plays '{playback()[3]}'")
    rest = numbers()
    save("playlist-shuffled")
    expect(len(rest) == 2 and set(rest) <= {112, 113, 114}, f"Shuffle leaves {rest} after {first}")
    close_player()
    delete_playlist("Order walk")


def loved_list():
    """Loved surahs play in order, download together, and can all be taken out."""
    reciter_page()
    surah_menu("An-Nas")
    tap("Add to Loved")
    reciter_page(slug=OTHER_SLUG, name=OTHER)
    surah_menu("Al-Falaq")
    tap("Add to Loved")
    open_section("Loved")
    find("2 surahs")
    first, second = browse.order_of(["An-Nas", "Al-Falaq"])
    by = {"An-Nas": RECITER, "Al-Falaq": OTHER}
    tap_play_all()
    wait_for_track(first, by[first])
    headset("next")
    wait_for_track(second, by[second])
    headset("pause")

    open_section("Loved")
    tap("More options for Loved")
    tap("Download All")
    open_section("Downloads")
    find("2 surahs downloaded", seconds=90)
    save("loved-downloaded")

    open_section("Loved")
    tap("More options for Loved")
    tap("Unlove All Surahs")
    tap("Cancel")
    find("2 surahs")
    tap("More options for Loved")
    tap("Unlove All Surahs")
    save("unlove-all")
    tap("Remove")
    find("No loved surahs yet")
    restart()
    open_section("Loved")
    find("No loved surahs yet")
    remove_downloads()


def reciter_choice():
    """A long press on a surah in the Surahs tab plays it as "Reciter Choice" says."""

    def play(name):
        open_tab("Surahs")
        hold(surah_row(name))

    set_choice("Use Default Reciter")
    open_tab("Settings")
    tap_at(scroll_to("Default Reciter"))
    tap(re.compile("^Search reciters"), kind="EditText")
    type_text("alqatami")
    tap(OTHER)
    play("Al-Fatihah")
    wait_for_track("Al-Fatihah", OTHER)
    save("choice-default")

    set_choice("Random Reciter")
    play("Al-Baqarah")
    wait_for_track("Al-Baqarah")
    save("choice-random")

    set_choice("Browse All Reciters")
    play("Al-Fatihah")
    find(re.compile("(Choose a reciter|Browse Reciters).*Al-Fatihah"))
    save("choice-browse")
    tap(re.compile("^Abdul|^Ahmad|^Bandar|^Abdel"))
    time.sleep(3)
    # The page of the reciter may come first.
    save("choice-browse-picked")
    wait_for_track("Al-Fatihah")

    set_choice(None, ask=True)
    play("Al-Baqarah")
    find("Select Reciter")
    save("choice-ask")
    tap("Use Default Reciter")
    wait_for_track("Al-Baqarah", OTHER)
    headset("pause")

    open_tab("Settings")
    tap_at(scroll_to("Default Reciter"))
    tap(re.compile("^Search reciters"), kind="EditText")
    type_text("alafasi")
    tap(RECITER)
    set_choice("Browse All Reciters")


def follow(link):
    """Opens a link. A web link goes to the app by name: a test build does not claim the web address."""
    if link.startswith("https:"):
        shell(f"am start -W -n {walk.ACTIVITY} -a android.intent.action.VIEW -d '{link}'")
        time.sleep(3)
    else:
        open_link(link)


def links_play():
    """A link to a recitation plays that surah and rewayah; a link to a verse opens its page."""
    cases = (
        ("bayaan://reciter/mishary-alafasi/36", ("Ya-Sin", RECITER)),
        ("https://app.thebayaan.com/reciter/mishary-alafasi/67", ("Al-Mulk", RECITER)),
    )
    wrong = []
    for link, parts in cases:
        for state in ("closed", "open"):
            shell(f"am force-stop {walk.PACKAGE}")
            if state == "open":
                shell(f"am start -W -n {walk.ACTIVITY}")
                find("Home", seconds=40)
            follow(link)
            try:
                wait_for_track(*parts, seconds=30)
            except Failed as failed:
                wrong.append(f"{link} ({state}): {failed}")
                save("FAILED-link")
            headset("pause")
            time.sleep(1)
    save("link-plays")
    for link in ("bayaan://quran/18/10", "https://app.thebayaan.com/quran/18/10"):
        shell(f"am force-stop {walk.PACKAGE}")
        follow(link)
        try:
            find(re.compile(r"^Page 294\b"), seconds=30)
        except Failed as failed:
            wrong.append(f"{link}: {failed}")
            save("FAILED-link")
    save("link-verse")
    expect(not wrong, "; ".join(wrong))


def bulk_download():
    """A playlist downloads as a whole and plays offline; "download all" of a reciter can be stopped."""
    new_playlist("Bulk walk")
    for name in ("An-Nas", "Al-Falaq", "Al-Ikhlas"):
        add_to_playlist("Bulk walk", name)
    open_playlist("Bulk walk")
    tap("More options for Bulk walk")
    tap("Download Playlist")
    open_section("Downloads")
    find("3 surahs downloaded", seconds=120)
    save("bulk-downloaded")
    network(False)
    restart()
    open_playlist("Bulk walk")
    tap_play_all()
    wait_for_track("Al-Ikhlas")
    headset("next")
    wait_for_track("Al-Falaq")
    headset("next")
    wait_for_track("An-Nas")
    start = playback()[1]
    time.sleep(4)
    expect(playback()[1] > start + 2000, "the last surah does not go on without a network")
    save("bulk-offline")
    headset("pause")
    network(True)
    delete_playlist("Bulk walk")

    listening.network_speed("umts")
    reciter_page()
    tap("Download")
    find("Cancel Download")
    time.sleep(6)
    save("download-all")
    tap("Cancel Download")
    wait_gone("Cancel Download", seconds=30)
    save("download-all-stopped")
    listening.network_speed("full")
    open_section("Downloads")
    counts = [e.text for e in elements() if re.match(r"^\d+ surahs? downloaded$", e.text)]
    time.sleep(12)
    later = [e.text for e in elements() if re.match(r"^\d+ surahs? downloaded$", e.text)]
    print(f"        stopped at {counts}, later {later}", flush=True)
    expect(counts == later, f"the download goes on after it was stopped: {counts}, then {later}")
    remove_downloads()


def clearing_keeps_the_rest():
    """Clearing the cache keeps the downloads; removing the downloads keeps everything else."""
    listening.import_recording("walk-recording")
    tap("Save")
    open_verse_sheet()
    tap("Bookmark")
    open_verse_sheet()
    tap("Add Note")
    if shows("Write your note here..."):
        tap("Write your note here...")
    type_text("kept note")
    tap("Save Note")
    new_playlist("Kept walk")
    add_to_playlist("Kept walk", "An-Nas")
    reciter_page()
    surah_menu("An-Nas")
    tap("Download")
    open_section("Downloads")
    find("1 surah downloaded", seconds=60)

    def own_things():
        open_section("Uploads")
        find(re.compile("walk-recording"))
        open_section("Bookmarks")
        find(re.compile("1 bookmark"))
        open_section("Notes")
        find(re.compile("kept note"))
        open_playlist("Kept walk")
        find("More options for An-Nas")

    open_tab("Settings")
    tap_at(scroll_to("Storage"))
    tap_at(scroll_to("Clear"))
    find(re.compile("^This clears temporary files"))
    tap("Clear")
    find("Cache has been cleared.")
    network(False)
    restart()
    own_things()
    open_section("Downloads")
    find("1 surah downloaded")
    tap_play_all()
    wait_for_track("An-Nas")
    start = playback()[1]
    time.sleep(4)
    expect(playback()[1] > start + 2000, "the download does not play after the cache was cleared")
    save("after-clearing-the-cache")
    headset("pause")
    network(True)

    remove_downloads()
    restart()
    open_section("Downloads")
    find("No downloads yet")
    own_things()
    save("after-removing-downloads")
    delete_playlist("Kept walk")


FLOWS = [
    reciter_play_all,
    system_playlist_order,
    own_playlist_order,
    loved_list,
    reciter_choice,
    links_play,
    bulk_download,
    clearing_keeps_the_rest,
]


if __name__ == "__main__":
    sys.exit(listening.start([guarded(flow) for flow in FLOWS], "browse2", __doc__))
