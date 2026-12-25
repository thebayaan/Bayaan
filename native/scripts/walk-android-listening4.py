#!/usr/bin/env python3
# @ai-generated
"""Listening by choice: the reciter of the settings, Loved as a whole, the adhkar while they play, the menu of
the full player, and the player of a tablet.

Prerequisites and usage: as for walk-android-listening.py.
"""

import importlib.util
import re
import sys
import time
from pathlib import Path

spec = importlib.util.spec_from_file_location("listening3", Path(__file__).with_name("walk-android-listening3.py"))
third = importlib.util.module_from_spec(spec)
spec.loader.exec_module(third)
listening = third.listening

names = (
    "expect find headset hold open_link open_tab playback reciter_page restart save scroll_to shell shows "
    "surah_menu tap type_text wait_for wait_for_media walk PLAYING PAUSED"
)
globals().update({name: getattr(listening, name) for name in names.split()})
HUSSARY = "Mahmoud Khalil Al-Hussary"
# Written in capitals on the page.
METHODS = re.compile("(?i)^Default Selection Method$")


def small_player():
    """What the small player says: "Surah, Reciter"."""
    bar = [e for e in listening.elements() if ", " in e.description and e.box[1] > 1900 and e.box[3] < 2250]
    return bar[-1].description if bar else ""


def play_from_the_list(name):
    """Holding a surah in the Surahs tab plays it with the reciter of the settings."""
    open_tab("Surahs")
    tap("Desc")
    hold(scroll_to(re.compile(name)))


def reciter_choice(method):
    open_tab("Settings")
    tap(re.compile("^Reciter Choice"))
    find("Ask Every Time")
    time.sleep(1.5)
    if not shows(METHODS):
        tap(re.compile("^Ask Every Time"))
    tap(method)
    save(f"choice-{method.split()[0].lower()}")


# ── Flows ────────────────────────────────────────────────────────────────────────────────────────


def default_reciter():
    """A surah without a reciter plays with the default one, also after a restart."""
    open_tab("Settings")
    tap(re.compile("^Default Reciter"))
    tap("Search reciters...")
    type_text("Hussary")
    save("default-reciter")
    tap(re.compile(f"^{HUSSARY}"))
    reciter_choice("Use Default Reciter")
    restart()
    play_from_the_list("Al-Ikhlas")
    wait_for(lambda: "Al-Ikhlas" in playback()[3], 30, f"it plays '{playback()[3]}'")
    wait_for(lambda: HUSSARY in small_player(), 10, f"the small player says '{small_player()}'")
    save("default-reciter-plays")


def random_reciter():
    """A random reciter is not always the same."""
    reciter_choice("Random Reciter")
    heard = []
    for _ in range(4):
        play_from_the_list("Al-Ikhlas")
        time.sleep(6)
        heard.append(small_player())
        headset("pause")
    print(f"        random: {heard}", flush=True)
    save("random-reciter")
    expect(all(said.startswith("Al-Ikhlas, ") for said in heard), f"it played {heard}")
    expect(len(set(heard)) > 1, "four times the same reciter")


def ask_every_time():
    """With Ask Every Time nothing plays before the choice, and the choice is played."""
    open_tab("Settings")
    tap(re.compile("^Reciter Choice"))
    find("Ask Every Time")
    time.sleep(1.5)
    if shows(METHODS):
        tap(re.compile("^Ask Every Time"))
        time.sleep(1)
    expect(not shows(METHODS), "Ask Every Time did not go on")
    before = playback()[3]
    play_from_the_list("Al-Falaq")
    find("Select Reciter")
    save("ask-reciter")
    expect(playback()[3] == before, f"it already plays '{playback()[3]}'")
    tap("Use Default Reciter")
    wait_for(lambda: "Al-Falaq" in playback()[3], 30, f"it plays '{playback()[3]}'")
    wait_for(lambda: HUSSARY in small_player(), 10, f"the small player says '{small_player()}'")


def loved_as_a_whole():
    """Play and Shuffle in Loved play all of it, each surah once."""
    loved = {"Al-Falaq", "Al-Ikhlas", "Al-Masad"}
    reciter_page()
    for name in sorted(loved):
        surah_menu(name)
        tap(re.compile("^(Love|Add to Loved)$"))
        time.sleep(1)
    for button in ("Play", "Shuffle"):
        open_tab("Collection")
        tap("Loved")
        save(f"loved-{button.lower()}")
        tap(button)
        heard = []
        for _ in loved:
            wait_for(lambda: playback()[3].split(",")[0] not in ["", *heard], 30, f"after {heard} nothing new plays")
            wait_for_media(PLAYING)
            heard.append(playback()[3].split(",")[0])
            headset("next")
            time.sleep(2)
        headset("pause")
        print(f"        {button}: {heard}", flush=True)
        expect({name for name in loved if any(name in said for said in heard)} == loved, f"{button} played {heard}")
        walk.back()


def adhkar_swiped():
    """Swiping while the adhkar play takes the audio along, and a pause stays a pause."""
    open_link("bayaan://adhkar/morning-adhkar")
    tap(re.compile("(?i)^(play|resume) all$"))
    wait_for_media(PLAYING)
    open_link("bayaan://adhkar-playing")

    def swipe():
        shell("input swipe 900 700 150 700 200")
        time.sleep(4)
        shown = find(re.compile(r"^\d+ of \d+$")).text
        state, _, _, title = playback()
        print(f"        on the screen {shown}, state {state}, '{title}'", flush=True)
        expect(shown in title, f"the screen shows {shown}, the player has '{title}'")
        return state

    expect(swipe() == PLAYING, "the swipe stopped the adhkar")
    save("adhkar-swiped")
    third.tap_at(scroll_to("Pause audio", swipes=5))
    wait_for_media(PAUSED)
    expect(swipe() != PLAYING, "the swipe started the paused adhkar")
    third.tap_at(scroll_to("Play audio", swipes=5))
    wait_for_media(PLAYING)
    headset("pause")


def adhkar_repeated():
    """A dhikr on repeat begins again and does not go on to the next one."""
    open_tab("Home")
    hold(find(re.compile(r"^Dhikr \d+ of \d+$")))
    tap("Stop adhkar")
    open_link("bayaan://adhkar/morning-adhkar")
    listed = [e for e in listening.elements() if len(e.text) > 25 and e.box[1] > 500]
    expect(listed, "the category shows no dhikr")
    third.tap_at(listed[0])
    for _ in range(3):
        shell("input swipe 900 700 150 700 200")
        time.sleep(2)
    tap("Enable repeat")
    third.tap_at(scroll_to("Play audio", swipes=5))
    wait_for_media(PLAYING)
    title, last, again = playback()[3], 0, 0
    end = time.monotonic() + 240
    while time.monotonic() < end and again < 2:
        _, at, _, now = playback()
        expect(now == title, f"it went on from '{title}' to '{now}'")
        again += at < last - 1000
        last = at
        time.sleep(1)
    save("adhkar-repeated")
    expect(again == 2, f"'{title}' began again {again} times in 240 s, last at {last} ms")
    # Its bar is above the buttons.
    third.tap_at(scroll_to("Pause audio", swipes=5))
    wait_for_media(PAUSED)
    button = find("Play audio")
    places = []
    for x in (300, 750):
        # As far above the buttons as they are high.
        shell(f"input tap {x} {button.center[1] - (button.box[3] - button.box[1])}")
        time.sleep(2)
        places.append(playback()[1])
    print(f"        the bar went to {places} ms", flush=True)
    save("adhkar-seeked")
    expect(playback()[3] == title and places[1] > places[0] + 1000, f"taps on the bar went to {places} ms")


def paused_surah_returns():
    """After adhkar or verses the paused surah stands in the shade again and goes on from there at its place."""
    listening.play_surah("Al-Mulk")
    listening.open_player()
    listening.seek_to(0.4)
    headset("pause")
    wait_for_media(PAUSED)
    place = playback()[1]

    def is_back(after):
        wait_for(lambda: "Al-Mulk" in playback()[3], 20, f"after {after} the media session has '{playback()[3]}'")
        state, at, _, _ = playback()
        expect(state == PAUSED and abs(at - place) < 3000, f"after {after}: state {state} at {at}, paused at {place}")
        shell("input keyevent KEYCODE_HOME; cmd statusbar expand-notifications")
        time.sleep(2)
        save(f"paused-after-{after}")
        find("Al-Mulk")
        return find("Play")

    open_link("bayaan://adhkar/morning-adhkar")
    tap(re.compile("(?i)^(play|resume) all$"))
    wait_for(lambda: " of " in playback()[3], 30, f"the adhkar play '{playback()[3]}'")
    headset("pause")
    open_tab("Home")
    hold(find(re.compile(r"^Dhikr \d+ of \d+$")))
    tap("Stop adhkar")
    is_back("adhkar")
    shell("cmd statusbar collapse")

    third.second.reader_settings(1)
    tap("Ending Verse")
    time.sleep(1)
    third.tap_at(third.below("Ending Verse", "2"))
    time.sleep(1)
    tap(re.compile("^Play$"))
    wait_for(lambda: "Al-Fatihah" in playback()[3], 30, f"the reader plays '{playback()[3]}'")
    wait_for(lambda: playback()[0] != PLAYING, 60, "the range does not end")
    play = is_back("verses")
    third.tap_at(play)
    wait_for_media(PLAYING)
    at = playback()[1]
    print(f"        paused at {place} ms, from the shade it went on at {at} ms", flush=True)
    expect("Al-Mulk" in playback()[3] and place - 1000 <= at < place + 15000, f"it went on at {at}, not at {place}")
    shell("cmd statusbar collapse")


def options_of_the_player():
    """The menu of the full player acts on the surah and the rewayah that play."""
    listening.play_rewayah("Al-Kawthar", "Warsh")
    headset("pause")
    listening.open_player()

    # The menu of the track is in the bar with the surah's name; those further down belong to the verses.
    def open_menu():
        bar = find("Close player")
        dots = [e for e in listening.elements() if e.says("More options") and abs(e.center[1] - bar.center[1]) < 60]
        expect(dots, "the player has no menu")
        third.tap_at(dots[0])

    open_menu()
    save("options")
    third.second.add_to_new_playlist("Warsh list")
    restart()
    open_tab("Collection")
    tap("Playlists")
    tap("Warsh list")
    save("playlist-of-the-option")
    tap(re.compile("Al-Kawthar"))
    wait_for(
        lambda: "Al-Kawthar" in playback()[3] and "Warsh" in playback()[3], 30, f"the playlist plays '{playback()[3]}'"
    )
    headset("pause")
    listening.open_player()
    open_menu()
    tap("Go to Reciter")
    find(HUSSARY)
    find("Play all")
    save("options-reciter")


def tablet_player():
    """On a tablet the player names the surah, picks one beside it and goes on when the tablet turns."""
    try:
        shell("settings put system accelerometer_rotation 0; wm size 2560x1600; wm density 240")
        restart()
        open_link("bayaan://reciter/mishary-alafasi")
        listening.tap_rewayah("Hafs")
        tap("Asc")
        # Only what lies in the page, not in the player at the side.
        third.tap_at(find(re.compile("^Surah Al-Fatihah,")))
        wait_for(lambda: "Al-Fatihah" in playback()[3], 30, f"it plays '{playback()[3]}'")
        time.sleep(3)
        open_link("bayaan://player")
        find("Close player")
        save("tablet-player")
        expect(shows("Al-Fatihah") and shows(walk.RECITER), "the player does not name the surah and the reciter")
        tap("Next")
        wait_for(lambda: "Al-Baqarah" in playback()[3], 20, f"next went to '{playback()[3]}'")
        tap("Reciters")
        time.sleep(3)
        save("tablet-reciter-pane")
        third.tap_at(find(re.compile("^Surah Al-Ma'idah,")))
        wait_for(lambda: "Al-Ma'idah" in playback()[3], 30, f"the list beside the player plays '{playback()[3]}'")
        wait_for_media(PLAYING)
        before = playback()[1]
        shell("wm size 1600x2560")
        time.sleep(6)
        save("tablet-turned")
        state, at, _, title = playback()
        expect(state == PLAYING and "Al-Ma'idah" in title and at > before, f"turned: state {state}, '{title}' at {at}")
        find("Close player")
        find("Al-Ma'idah")
        tap("Pause")
        wait_for_media(PAUSED)
    finally:
        shell("wm size reset; wm density reset")


FLOWS = [
    default_reciter,
    random_reciter,
    ask_every_time,
    loved_as_a_whole,
    adhkar_swiped,
    adhkar_repeated,
    paused_surah_returns,
    options_of_the_player,
    tablet_player,
]


if __name__ == "__main__":
    sys.exit(listening.start(FLOWS, "listening4", __doc__))
