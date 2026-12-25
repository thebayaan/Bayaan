#!/usr/bin/env python3
# @ai-generated
"""Listening by choice: the reciter of the settings, Loved as a whole, and the adhkar while they play.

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
    if not shows("Default Selection Method"):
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
    if shows("Default Selection Method"):
        tap(re.compile("^Ask Every Time"))
        time.sleep(1)
    expect(not shows("Default Selection Method"), "Ask Every Time did not go on")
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
    tap("Pause audio")
    wait_for_media(PAUSED)
    expect(swipe() != PLAYING, "the swipe started the paused adhkar")
    tap("Play audio")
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
    tap("Play audio")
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


FLOWS = [
    default_reciter,
    random_reciter,
    ask_every_time,
    loved_as_a_whole,
    adhkar_swiped,
    adhkar_repeated,
]


if __name__ == "__main__":
    sys.exit(listening.start(FLOWS, "listening4", __doc__))
