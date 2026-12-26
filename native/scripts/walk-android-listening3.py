#!/usr/bin/env python3
# @ai-generated
"""Listening in everyday trouble: no network, a killed process, quick taps, another language, two things
that want to play at once, and what the player offers beside playing.

Prerequisites and usage: as for walk-android-listening.py.
"""

import importlib.util
import re
import sys
import time
from pathlib import Path

spec = importlib.util.spec_from_file_location("listening2", Path(__file__).with_name("walk-android-listening2.py"))
second = importlib.util.module_from_spec(spec)
spec.loader.exec_module(second)
listening = second.listening

names = (
    "elements expect find headset network network_speed open_link open_player open_queue open_tab play_rewayah "
    "play_surah playback reciter_page restart save scroll_to shell shows surah_menu surah_row tap upcoming wait_for "
    "wait_for_media wait_for_title walk PLAYING PAUSED PACKAGE"
)
globals().update({name: getattr(listening, name) for name in names.split()})
tap_at, below = second.tap_at, second.below


def players():
    """How many players of the app make a sound."""
    uid = shell(f"dumpsys package {PACKAGE} | grep -m1 -oE 'userId=[0-9]+|appId=[0-9]+'").strip().split("=")[-1]
    return len(re.findall(rf"u/pid:{uid}/\d+.*state:started", shell("dumpsys audio")))


def reads(number, seconds):
    """The position moves on by itself."""
    start = playback()
    time.sleep(seconds)
    after = playback()
    expect(
        after[0] == PLAYING and after[1] > start[1] + number,
        f"playback stands: state {after[0]}, {start[1]} to {after[1]} ms",
    )


def downloaded(name, seconds=90):
    """Waits until the menu of a surah offers to remove its download."""

    def is_there():
        surah_menu(name)
        found = shows("Remove Download")
        walk.back()
        return found

    wait_for(is_there, seconds, f"the download of {name} did not finish")


# ── Flows ────────────────────────────────────────────────────────────────────────────────────────


def two_rewayat_offline():
    """The same surah downloaded in two rewayat plays as the one that was chosen, without a network."""
    for rewayah in ("Warsh", "Qalun"):
        reciter_page(slug="mahmoud-khalil-al-hussary", name="Mahmoud Khalil Al-Hussary")
        listening.tap_rewayah(rewayah)
        time.sleep(2)
        surah_menu("Al-Falaq")
        tap("Download")
        downloaded("Al-Falaq")
    network(False)
    restart()
    for rewayah in ("Warsh", "Qalun", "Warsh"):
        play_rewayah("Al-Falaq", rewayah)
        reads(2000, 4)
        save(f"offline-{rewayah.lower()}")


def audio_of_the_dhikr():
    """Play audio in the reader of the adhkar plays the dhikr on the screen."""
    open_link("bayaan://adhkar/morning-adhkar")
    listed = [e for e in elements() if len(e.text) > 25 and e.box[1] > 500]
    expect(listed, "the category shows no dhikr")
    tap_at(listed[0])
    for _ in range(3):
        shell("input swipe 900 700 150 700 200")
        time.sleep(2)
        shown = find(re.compile(r"^\d+ of \d+$")).text
        # Under a long dhikr the buttons are further down.
        tap_at(scroll_to("Play audio", swipes=5))
        wait_for_media(PLAYING)
        time.sleep(1)
        title = playback()[3]
        print(f"        on the screen {shown}, heard '{title}'", flush=True)
        expect(shown in title, f"the screen shows {shown}, it plays '{title}'")
        headset("pause")
        wait_for_media(PAUSED)
    save("dhikr-audio")


def queue_after_a_kill():
    """The queue is back in its order and at its place after the process ended."""
    play_surah("An-Nas")
    headset("pause")
    surah_menu("Al-Kawthar")
    tap("Play Next")
    open_queue()
    before, place, title = upcoming(), playback()[1], playback()[3]
    restart()
    open_queue()
    after = upcoming()
    save("queue-after-restart")
    print(f"        before {before}, after {after}", flush=True)
    expect(before and after[:3] == before[:3], f"the queue was {before}, it is {after}")
    tap("Play")
    wait_for_media(PLAYING)
    expect(playback()[3] == title, f"it plays '{playback()[3]}', not '{title}'")
    expect(abs(playback()[1] - place) < 8000, f"it plays at {playback()[1]} ms, not at {place} ms")
    headset("next")
    wait_for_title(before[0].split(". ", 1)[1])


def transport():
    """The buttons of the full player go where they say."""
    play_surah("Al-Mulk")
    open_player()
    listening.seek_to(0.3)
    headset("pause")
    wait_for_media(PAUSED)
    for button, way in (("Forward 15 seconds", 15000), ("Back 15 seconds", -15000)):
        start = playback()[1]
        tap(button)
        moved = playback()[1] - start
        expect(abs(moved - way) < 1500, f"'{button}' moved by {moved} ms")
    headset("play")
    tap("Previous")
    time.sleep(3)
    state, at, _, title = playback()
    expect("Al-Mulk" in title and at < 15000, f"previous went to '{title}' at {at} ms")
    tap("Next")
    wait_for(lambda: "Al-Mulk" not in playback()[3], 15, "next stayed at Al-Mulk")
    following = playback()[3]
    # After its first three seconds previous starts the surah again, so the second tap has to be quick.
    x, y = find("Previous").center
    shell(f"input tap {x} {y}; sleep 1; input tap {x} {y}")
    wait_for_title("Al-Mulk")
    save("transport")
    print(f"        next was '{following}'", flush=True)


def one_at_a_time():
    """A surah, the reader and the adhkar take over from each other: only one is heard."""

    def only_one(who):
        """One player sounds and stays the only one. The title is there a moment before the sound."""
        wait_for_media(PLAYING)
        counts = []
        end = time.monotonic() + 15
        while counts[-3:] != [1, 1, 1]:
            counts.append(players())
            expect(counts[-1] < 2 and time.monotonic() < end, f"players with {who}, one count after the other: {counts}")
            time.sleep(0.5)

    play_surah("Al-Mulk")
    only_one("a surah")
    second.reader_settings(1)
    tap(re.compile("^Play$"))
    wait_for(lambda: "Al-Fatihah" in playback()[3], 30, f"the reader plays '{playback()[3]}'")
    only_one("the reader")
    open_link("bayaan://adhkar/morning-adhkar")
    tap(re.compile("(?i)^(play|resume) all$"))
    wait_for(lambda: " of " in playback()[3], 30, f"the adhkar play '{playback()[3]}'")
    only_one("the adhkar")
    play_surah("An-Naba")
    only_one("a surah again")
    save("one-at-a-time")


def adhkar_link():
    """The link of the adhkar notification opens the dhikr that plays, and the list when none does."""
    open_link("bayaan://adhkar/morning-adhkar")
    tap(re.compile("(?i)^(play|resume) all$"))
    wait_for_media(PLAYING)
    headset("next")
    time.sleep(2)
    headset("pause")
    shell("input keyevent KEYCODE_HOME")
    open_link("bayaan://adhkar-playing")
    now = re.search(r"\d+ of \d+", playback()[3]).group(0)
    save("adhkar-link")
    find(now)
    open_tab("Home")
    # Holding its card under Continue Listening offers it.
    x, y = find(re.compile(r"^Dhikr \d+ of \d+$")).center
    shell(f"input swipe {x} {y} {x} {y} 900")
    tap("Stop adhkar")
    open_link("bayaan://adhkar-playing")
    save("adhkar-link-without-session")
    find("Adhkar")
    find("Morning")


def other_language_while_playing():
    """A change of language neither stops nor moves the recitation, and renames it."""
    play_surah("Al-Mulk")
    open_tab("Settings")
    tap("Language")
    start = playback()[1]
    tap("العربية")
    find("الإعدادات", seconds=30)
    save("arabic-while-playing")
    state, at, _, title = playback()
    expect(state == PLAYING and at > start, f"state {state} at {at} ms, before at {start} ms")
    expect("الملك" in title, f"the title is '{title}'")
    tap("English")
    find("Settings", seconds=30)
    expect("Al-Mulk" in playback()[3] and playback()[0] == PLAYING, f"back in English: {playback()}")
    reads(2000, 4)


def quick_changes():
    """On a slow network the last surah that was tapped plays, not one that was slower to load."""
    reciter_page()
    rows = [surah_row(name).center for name in ("An-Nas", "Al-Falaq", "Al-Masad")]
    network_speed("edge")
    for x, y in rows:
        shell(f"input tap {x} {y}")
        time.sleep(0.6)
    time.sleep(5)
    save("quick-changes")
    network_speed("full")
    wait_for_title("Al-Masad", seconds=60)
    time.sleep(8)
    expect("Al-Masad" in playback()[3], f"it went on to '{playback()[3]}'")


def told_about_the_network():
    """Without a network the app says so and shows no player that pretends to play; later play works."""
    reciter_page()
    x, y = surah_row("At-Tin").center
    network(False)
    shell(f"input tap {x} {y}")
    said, end = False, time.monotonic() + 40
    while time.monotonic() < end and not said:
        said = shows(re.compile("Couldn't play this recitation|Check your internet connection"))
    save("offline-play")
    expect(playback()[0] != PLAYING, "it says that it plays without a network")
    expect(not shows("Pause"), "the small player still shows Pause")
    network(True)
    expect(said, "nothing told that it cannot play")
    tap("Play")
    wait_for_title("At-Tin", seconds=40)


def heart_and_loved():
    """The heart of the full player puts the surah with its rewayah into Loved, also after a restart."""
    play_rewayah("Al-Falaq", "Warsh")
    headset("pause")
    open_player()
    tap("Love")
    time.sleep(2)
    save("heart")
    restart()
    open_tab("Collection")
    tap("Loved")
    save("loved")
    tap(re.compile("Al-Falaq"))
    wait_for(lambda: "Al-Falaq" in playback()[3] and "Warsh" in playback()[3], 30, f"Loved plays '{playback()[3]}'")


def play_all():
    """Play all begins with the first surah of the list as it is sorted."""
    for order, first, following in (("Asc", "Al-Fatihah", "Al-Baqarah"), ("Desc", "An-Nas", "Al-Falaq")):
        reciter_page(order=order)
        for _ in range(3):
            shell("input swipe 540 900 540 1900 200")
        tap("Play all")
        wait_for_title(first)
        headset("next")
        wait_for_title(following)
        headset("pause")


def cache_and_downloads():
    """Clearing the cache keeps a download."""
    reciter_page()
    surah_menu("Al-Fil")
    tap("Download")
    downloaded("Al-Fil")
    open_tab("Settings")
    tap_at(scroll_to(re.compile("^Storage")))
    tap_at(scroll_to("Clear cache"))
    save("clear-cache")
    tap(re.compile("^(Clear|Clear cache|OK|Confirm|Continue)$"))
    time.sleep(3)
    network(False)
    restart()
    play_surah("Al-Fil")
    reads(2000, 4)


def download_all():
    """All surahs of a rewayah: stopped, taken up again, killed in the middle, and complete in the end."""
    percent = re.compile(r"^\d+%$")

    def rewayah_page(name):
        reciter_page()
        listening.tap_rewayah(name)
        time.sleep(2)
        for _ in range(2):
            shell("input swipe 540 900 540 1900 200")
        time.sleep(1)

    def start():
        tap("Download")
        find(percent, seconds=30)

    def stop():
        tap(percent)
        find("Download Stopped", seconds=20)
        tap("OK")

    def arrived():
        """How many surahs the list of downloads holds."""
        counts = [re.match(r"^(\d+) surahs? downloaded$", e.text) for e in elements()]
        return max((int(count.group(1)) for count in counts if count), default=0)

    # 114 surahs: far too many to arrive while the walk stops and kills.
    rewayah_page("Hafs")
    start()
    save("download-all")
    stop()
    start()
    time.sleep(8)
    shell(f"kill -9 $(pidof {PACKAGE})")
    time.sleep(3)
    restart()
    open_tab("Collection")
    tap_at(scroll_to("Downloads"))
    wait_for(arrived, 60, "the list of downloads is empty after the restart")
    before = arrived()
    wait_for(lambda: arrived() > before, 120, f"the download does not go on after the restart: {before} surahs")
    print(f"        {before} surahs after the restart, then {arrived()}", flush=True)
    save("download-all-goes-on")
    rewayah_page("Hafs")
    start()
    stop()
    open_tab("Settings")
    tap_at(scroll_to(re.compile("^Storage")))
    find("Remove all downloads")
    tap("Remove")
    find(re.compile("^Are you sure"))
    tap("Remove")
    find("All downloads have been removed.")

    # Six surahs, which all arrive.
    rewayah_page("Al-Duri")
    tap("Download")
    wait_for(lambda: shows(re.compile("^(Downloaded|Download Complete)$")), 300, "the surahs did not all arrive")
    save("download-all-complete")
    network(False)
    restart()
    rewayah_page("Al-Duri")
    x, y = surah_row("Al-Qadr").center
    shell(f"input tap {x} {y}")
    wait_for_title("Al-Qadr")
    reads(2000, 4)


def shade():
    """The card in the shade names the surah and the reciter, and its buttons skip."""
    play_surah("Al-Falaq")
    headset("pause")
    wait_for_media(PAUSED)
    shell("input keyevent KEYCODE_HOME")
    shell("cmd statusbar expand-notifications")
    time.sleep(2)
    save("shade")
    find("Al-Falaq")
    find(walk.RECITER)
    tap(re.compile("^Next"))
    wait_for(lambda: "Al-Ikhlas" in playback()[3], 15, f"next went to '{playback()[3]}'")
    shell("cmd statusbar collapse")


def timer_turned_off():
    """A sleep timer that was turned off does not stop the recitation."""
    play_surah("Al-Mulk")
    open_player()
    tap("Sleep Timer")
    listening.tap_menu("5 min")
    tap("Sleep Timer")
    save("timer-set")
    listening.tap_menu("Turn Off Timer")
    end = time.monotonic() + 330
    while time.monotonic() < end:
        expect(playback()[0] in (PLAYING, 6), f"it stopped after {330 - (end - time.monotonic()):.0f} s")
        time.sleep(10)


FLOWS = [
    two_rewayat_offline,
    audio_of_the_dhikr,
    queue_after_a_kill,
    quick_changes,
    told_about_the_network,
    one_at_a_time,
    transport,
    heart_and_loved,
    cache_and_downloads,
    download_all,
    shade,
    play_all,
    adhkar_link,
    other_language_while_playing,
    timer_turned_off,
]


if __name__ == "__main__":
    sys.exit(listening.start(FLOWS, "listening3", __doc__))
