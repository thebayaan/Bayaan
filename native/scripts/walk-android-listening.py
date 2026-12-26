#!/usr/bin/env python3
# @ai-generated
"""Uses what the app offers around listening: downloads, uploads, the queue, repeat, speed, the text that
follows the recitation, ambient sounds, adhkar and Continue Listening.

Prerequisites: as for walk-android.py (the app may be new), with an emulator whose image allows `adb root` (google_apis).

Usage:
  ./scripts/walk-android-listening.py <output-dir> [flow ...]

Output: a line per flow, and screenshots with their element trees. Exits with 1 when a flow failed.
"""

import importlib.util
import re
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("walk", HERE / "walk-android.py")
walk = importlib.util.module_from_spec(spec)
spec.loader.exec_module(walk)

from_walk = ("adb", "shell", "elements", "expect", "find", "media", "open_link", "open_tab", "save", "shows", "tap", "type_text", "wait_for_media")
adb, shell, elements, expect, find, media, open_link, open_tab, save, shows, tap, type_text, wait_for_media = (
    getattr(walk, name) for name in from_walk
)
Failed, PLAYING, PAUSED, PACKAGE = walk.Failed, walk.PLAYING, walk.PAUSED, walk.PACKAGE

OTHER_RECITER = ("nasser-alqatami", "Nasser Alqatami")


# ── The phone ────────────────────────────────────────────────────────────────────────────────────


def headset(name):
    shell(f"cmd media_session dispatch {name} || media dispatch {name}")


def network(on):
    word = "enable" if on else "disable"
    shell(f"svc wifi {word}; svc data {word}")
    time.sleep(8 if on else 3)


def network_speed(name):
    adb("emu", "network", "speed", name)


def playback():
    """State, position now, speed and title of the media session."""
    dump = shell("dumpsys media_session; echo uptime=$(cat /proc/uptime)")
    session = dump[dump.find(f"package={PACKAGE}"):]
    state = re.search(r"state=(?:\w+\()?(\d+)\)?, position=(\d+).*?speed=([\d.]+), updated=(\d+)", session)
    now = re.search(r"uptime=([\d.]+)", dump)
    title = re.search(r"description=(.*)", session)
    if not state or not now:
        return 0, 0, 0.0, ""
    number, at, speed = int(state.group(1)), int(state.group(2)), float(state.group(3))
    if number == PLAYING:
        at += int((float(now.group(1)) * 1000 - int(state.group(4))) * speed)
    return number, at, speed, title.group(1).strip() if title else ""


def wait_for(condition, seconds, message):
    end = time.monotonic() + seconds
    while not condition():
        if time.monotonic() > end:
            raise Failed(message)
        time.sleep(1)


def wait_for_title(wanted, seconds=30):
    wait_for(lambda: wanted in playback()[3], seconds, f"it never came to '{wanted}'")
    wait_for_media(PLAYING)


def restart():
    # A moment to write down what has just happened.
    time.sleep(4)
    shell(f"am force-stop {PACKAGE}")
    shell(f"am start -W -n {walk.ACTIVITY}")
    find("Home", seconds=40)
    time.sleep(3)


def hold(element):
    x, y = element.center
    shell(f"input swipe {x} {y} {x} {y} 900")
    time.sleep(1.5)


# ── The app ──────────────────────────────────────────────────────────────────────────────────────


def scroll_to(wanted, swipes=30):
    for _ in range(swipes):
        for element in elements():
            # Neither under the title and the tabs nor under the small player.
            if element.says(wanted) and element.center[1] > 520 and element.box[3] < 2020:
                return element
        shell("input swipe 540 1800 540 700 500")
        time.sleep(1)
    raise Failed(f"nothing in the list says '{getattr(wanted, 'pattern', wanted)}'")


def tap_rewayah(name):
    """Chooses a rewayah on the page of a reciter, whose row of tabs is wider than the screen."""
    is_tab = re.compile(r"^[^\W\d][^·\d]* · \w+$")
    find(is_tab, seconds=30)
    for start, end in [(900, 250)] * 4 + [(250, 900)] * 6:
        screen = elements()
        width = max(e.box[2] for e in screen)
        tabs = [e for e in screen if is_tab.match(e.text)]
        whole = [e for e in tabs if e.text.startswith(name) and e.box[0] >= 20 and e.box[2] <= width - 20]
        if whole:
            shell("input tap {} {}".format(*whole[0].center))
            time.sleep(1.5)
            return
        expect(tabs, "the page shows no rewayah")
        shell(f"input swipe {start} {tabs[0].center[1]} {end} {tabs[0].center[1]} 500")
        time.sleep(1)
    raise Failed(f"no tab says '{name}'")


def reciter_page(slug="mishary-alafasi", name=walk.RECITER, order="Desc"):
    """The page of a reciter. From the last surah on, the short ones are on the screen."""
    open_link(f"bayaan://reciter/{slug}")
    find(name)
    if slug == "mishary-alafasi":
        # The page opens on the rewayah of last time.
        tap_rewayah("Hafs")
    tap(order)


def surah_row(name):
    return scroll_to(re.compile(rf"^Surah {name},"))


def play_surah(surah, **page):
    reciter_page(**page)
    x, y = surah_row(surah).center
    shell(f"input tap {x} {y}")
    wait_for_title(surah)


def play_rewayah(name, rewayah, order="Desc"):
    """Plays a surah of a reciter who has it in several rewayat."""
    reciter_page(slug="mahmoud-khalil-al-hussary", name="Mahmoud Khalil Al-Hussary", order=order)
    tap_rewayah(rewayah)
    time.sleep(2)
    x, y = surah_row(name).center
    shell(f"input tap {x} {y}")
    wait_for(
        lambda: name in playback()[3] and rewayah in playback()[3], 30, f"it plays '{playback()[3]}', not {rewayah}"
    )
    wait_for_media(PLAYING)


def surah_menu(name):
    row = surah_row(name)
    dots = [e for e in elements() if e.says("More options")]
    expect(dots, "no row has a menu")
    x, y = min(dots, key=lambda e: abs(e.center[1] - row.center[1])).center
    shell(f"input tap {x} {y}")
    time.sleep(1.5)
    find("Play Next")


def open_player():
    if not shows("Close player"):
        find(re.compile("^(Play|Pause)$"))
        bar = [e for e in elements() if ", " in e.description and e.box[1] > 1700]
        expect(bar, "there is no small player")
        shell("input tap {} {}".format(*bar[-1].center))
        time.sleep(2)
    find("Close player")


def seek_to(share):
    """Taps the full player's bar at a share of the recitation."""
    left, top, right, bottom = find("Playback").box
    shell(f"input tap {int(left + (right - left) * share)} {(top + bottom) // 2}")
    time.sleep(3)


def tap_menu(wanted):
    """Taps an entry of an open drop-down menu. It is a window of its own, which only `--windows` shows."""
    end = time.monotonic() + 20
    while time.monotonic() < end:
        for element in elements("--windows"):
            if element.says(wanted):
                shell("input tap {} {}".format(*element.center))
                time.sleep(1.5)
                return
        time.sleep(1)
    raise Failed(f"no menu says '{wanted}'")


def pick_file(name):
    """Chooses a file of the phone's downloads in the system's file picker."""
    if not shows(re.compile(f"^{name}")):
        tap("Show roots")
        tap("Downloads")
    save("file-picker")
    tap(re.compile(f"^{name}"), seconds=30)
    time.sleep(3)


def upcoming():
    """The titles under "Up Next", from top to bottom."""
    found = sorted((e for e in elements() if e.text), key=lambda e: e.box[1])
    names = [e.text.upper() for e in found]
    if "UP NEXT" not in names:
        return []
    rows = found[names.index("UP NEXT"):]
    return [e.text for e in rows if re.match(r"^\d+\. ", e.text)]


def upcoming_further():
    """The same with the rows that a swipe brings up: only two stand above the controls."""
    titles = upcoming()
    shell("input swipe 400 1350 400 900 600")
    time.sleep(1)
    rows = [e.text for e in sorted(elements(), key=lambda e: e.box[1]) if e.text and re.match(r"^\d+\. ", e.text)]
    if titles and titles[-1] in rows:
        titles += rows[rows.index(titles[-1]) + 1:]
    return titles


def open_queue():
    open_player()
    if not shows("Now Playing"):
        tap("Queue")
    find("Now Playing")


def first_verse():
    verses = [e for e in elements() if re.match(r"^\d+:\d+$", e.text)]
    return min(verses, key=lambda e: e.box[1]).text if verses else ""


# ── Flows ────────────────────────────────────────────────────────────────────────────────────────


def download_and_play_offline():
    """A downloaded surah plays without a network, also after a restart."""
    reciter_page()
    surah_menu("Al-Ikhlas")
    tap("Download")

    def is_there():
        surah_menu("Al-Ikhlas")
        found = shows("Remove Download")
        walk.back()
        return found

    wait_for(is_there, 60, "the download did not finish")
    save("downloaded")
    network(False)
    restart()
    play_surah("Al-Ikhlas")
    start = playback()[1]
    time.sleep(5)
    state, at, _, _ = playback()
    expect(state == PLAYING and at > start + 3000, f"it does not play without a network: state {state} at {at} ms")
    save("played-offline")
    open_tab("Collection")
    tap("Downloads")
    find(walk.RECITER)


def download_interrupted():
    """A download can be cancelled, and one that lost its network goes on by itself."""
    network_speed("edge")
    reciter_page(order="Asc")
    surah_menu("Al-Baqarah")
    tap("Download")
    # Without a network it cannot be complete before it is cancelled.
    network(False)
    open_tab("Collection")
    tap("Downloads")
    find(re.compile("Al-Baqarah"), seconds=15)
    save("downloading")
    tap("Cancel")
    wait_for(lambda: not shows(re.compile("Al-Baqarah")), 15, "the cancelled download is still listed")
    network(True)
    time.sleep(15)
    save("download-cancelled")
    find("1 surah downloaded")

    reciter_page()
    surah_menu("Al-Mulk")
    tap("Download")
    time.sleep(6)
    network(False)
    open_tab("Collection")
    tap("Downloads")
    time.sleep(15)
    save("download-without-network")
    network_speed("full")
    network(True)

    def is_there():
        reciter_page()
        surah_menu("Al-Mulk")
        found = shows("Remove Download")
        walk.back()
        return found

    wait_for(is_there, 180, "the download did not go on once the network was back")
    save("download-finished")


def push_recording(name):
    """Puts a recording into the phone's downloads, where the file picker finds it."""
    source = HERE.parent.parent / "assets/audio/adhkar/adhkar_100.mp3"
    shell("mkdir -p /sdcard/Download")
    adb("push", str(source), f"/sdcard/Download/{name}.mp3")
    shell("content call --uri content://media --method scan_volume --arg external_primary")
    time.sleep(3)


def import_recording(name):
    """Imports a recording through the system's file picker and opens its details."""
    push_recording(name)
    open_tab("Collection")
    tap("Uploads")
    tap("Add Recitation")
    time.sleep(3)
    pick_file(name)
    if not shows("Save"):
        if not shows("Edit Details"):
            tap("More options")
        tap("Edit Details")
    find("Save")


def upload():
    """A recording from the phone gets a name, plays and can be deleted."""
    import_recording("walk-recording")
    tap("Other")
    tap("e.g., Morning Adhkar")
    type_text("Walk recording")
    save("upload-details")
    tap("Save")
    find(re.compile("Walk recording"))
    restart()
    open_tab("Collection")
    tap("Uploads")
    tap(re.compile("^Walk recording"))
    wait_for(lambda: "Walk recording" in playback()[3], 20, f"it plays '{playback()[3]}'")
    save("upload-playing")
    headset("pause")
    tap("More options")
    tap("Delete")
    save("upload-delete")
    find("Delete Recitation")
    tap("Delete")
    wait_for(lambda: not shows(re.compile("Walk recording")), 15, "the recording is still there")


def queue():
    """The queue takes surahs next and at the end, moves, removes, jumps and empties."""
    play_surah("An-Nas")
    # The short surahs would be over before the flow is.
    headset("pause")
    surah_menu("Al-Kawthar")
    tap("Add to Queue")
    reciter_page()
    surah_menu("Al-'Asr")
    tap("Play Next")
    open_queue()
    names = upcoming()
    save("queue")
    print(f"        up next: {names}", flush=True)
    expect(names and "Al-'Asr" in names[0], f"Al-'Asr is not next: {names}")
    expect(len(names) >= 2, "the queue is too short for the rest")

    tap(re.compile(f"^Remove {re.escape(names[1].split('. ', 1)[1])} from queue"))
    without = upcoming()
    expect(without[0] == names[0] and without[1] != names[1], f"after removing: {without}")

    # The handle has no name: it stands right of the button that removes the row.
    button = find(re.compile(f"^Remove {re.escape(without[1].split('. ', 1)[1])} from queue"))
    above = find(re.compile(f"^Remove {re.escape(without[0].split('. ', 1)[1])} from queue"))
    x, y = button.box[2] + 90, button.center[1]
    shell(f"input draganddrop {x} {y} {x} {above.center[1] - 40} 2000")
    time.sleep(3)
    moved = upcoming()
    save("queue-moved")
    expect(moved[:2] == [without[1], without[0]], f"after moving: {moved}")

    tap(moved[1])
    wait_for_title(moved[1].split(". ", 1)[1])
    tap("Clear")
    wait_for(lambda: not upcoming(), 10, f"after clearing: {upcoming()}")
    save("queue-empty")
    expect(media()[0] == PLAYING, "emptying what follows stopped the surah that plays")


def shuffle_and_repeat():
    """Shuffle mixes the surahs of a reciter; repeat starts the only surah again, and without it playback ends."""
    reciter_page()
    tap("Shuffle")
    wait_for_media(PLAYING)
    headset("pause")
    open_queue()
    save("shuffled")
    order = [int(title.split(".")[0]) for title in upcoming_further()]
    print(f"        shuffled: {order}", flush=True)
    steps = {after - before for before, after in zip(order, order[1:])}
    expect(len(order) >= 3 and steps not in ({1}, {-1}), f"the order is {order}")
    tap("Close player")

    play_surah("An-Nas")
    headset("pause")
    open_queue()
    tap("Clear")
    headset("play")
    # Off, all, one.
    tap("Repeat")
    seek_to(0.97)
    wait_for(lambda: playback()[1] < 15000, 40, "repeat all did not start the only surah again")
    wait_for_title("An-Nas")
    tap("Repeat")
    save("repeat-one")
    seek_to(0.97)
    wait_for(lambda: playback()[1] < 15000, 40, "repeat one did not start the surah again")
    wait_for_title("An-Nas")
    tap("Repeat")
    seek_to(0.97)
    wait_for(lambda: playback()[0] != PLAYING, 40, "without repeat it did not stop after the last surah")


def repeat_verses():
    """The repeat settings play a verse of a short surah again and again, and nothing after it."""
    play_surah("Al-Ikhlas")
    headset("pause")
    open_player()
    hold(find("Repeat"))
    find("Repeat Settings")
    # The verse that plays is chosen already. The last "Loop" belongs to the whole range.
    loops = [e for e in elements() if e.says("Loop")]
    expect(loops, "the range cannot loop")
    shell("input tap {} {}".format(*loops[-1].center))
    time.sleep(1)
    save("repeat-settings")
    tap("Start")
    wait_for_media(PLAYING)
    places = []
    for _ in range(20):
        time.sleep(1.5)
        state, at, _, title = playback()
        # A jump back loads for a moment.
        expect(state in (PLAYING, 6) and "Al-Ikhlas" in title, f"it went to state {state}, '{title}'")
        places.append(at)
    save("repeat-range")
    print(f"        positions: {places}", flush=True)
    returns = sum(1 for before, after in zip(places, places[1:]) if after < before - 500)
    expect(returns >= 2, f"the verse began again {returns} times in half a minute")


def speed_is_kept():
    """The chosen speed holds for the next surah and after a restart."""
    play_surah("Al-Mulk")
    open_player()
    tap(re.compile("^Playback Speed"))
    save("speeds")
    tap_menu("1.5x")
    wait_for(lambda: playback()[2] == 1.5, 10, f"it plays at {playback()[2]}")
    restart()
    play_surah("Al-Kahf", order="Asc")
    expect(playback()[2] == 1.5, f"after a restart it plays at {playback()[2]}")
    open_player()
    tap(re.compile("^Playback Speed"))
    tap_menu("1x")
    wait_for(lambda: playback()[2] == 1.0, 10, f"it plays at {playback()[2]}")


def text_follows():
    """The full player's text moves with the recitation; a tap hides the controls, and a verse can be played from."""
    play_surah("Al-Mulk")
    open_player()
    at, before = playback()[1], first_verse()
    seek_to(0.6)

    def far_down():
        verse = first_verse()
        return verse.startswith("67:") and int(verse[3:]) > 10

    wait_for(far_down, 20, f"the text went from {before} to {first_verse()}")
    save("text-followed")
    expect(playback()[1] > at + 60000, "the bar did not move the recitation")

    # A tap on the text hides the controls, the next one shows them again.
    shell("input tap 540 800")
    time.sleep(2)
    save("controls-hidden")
    expect(not shows("Sleep Timer"), "the controls stay after a tap on the text")
    shell("input tap 540 800")
    find("Sleep Timer")

    # "Play from Here" on a verse further up goes back to it.
    for _ in range(3):
        shell("input swipe 540 600 540 1300 300")
    time.sleep(2)
    screen = elements()
    verses = sorted((e for e in screen if re.match(r"^67:\d+$", e.text) and 350 < e.box[1] < 1300), key=lambda e: e.box[1])
    expect(verses, "no verse stands on the screen")
    target = verses[0]
    dots = [e for e in screen if e.says("More options")]
    menu = min(dots, key=lambda e: abs(e.center[1] - target.center[1]))
    before = playback()[1]
    shell("input tap {} {}".format(*menu.center))
    time.sleep(2)
    save("verse-menu")
    tap("Play from Here")
    time.sleep(2)
    after = playback()[1]
    save("played-from-a-verse")
    print(f"        {target.text}: from {before} to {after} ms", flush=True)
    expect(after < before - 10000, f"Play from Here on {target.text} went from {before} to {after} ms")


def ambient():
    """An ambient sound plays under the recitation and stops with it."""
    play_surah("Al-Mulk")
    open_player()

    def players():
        dump = shell("dumpsys audio")
        uid = shell(f"dumpsys package {PACKAGE} | grep -m1 -oE 'userId=[0-9]+|appId=[0-9]+'").strip().split("=")[-1]
        return len(re.findall(rf"u/pid:{uid}/\d+.*state:started", dump))

    alone = players()
    tap("Ambient Sounds")
    tap("Rain")
    time.sleep(3)
    save("ambient")
    both = players()
    print(f"        players: {alone}, with rain {both}", flush=True)
    expect(both > alone, "no second sound plays")
    expect(media()[0] == PLAYING, "the recitation stopped")
    headset("pause")
    wait_for(lambda: players() == 0, 15, f"{players()} sounds go on after pause")
    headset("play")
    wait_for(lambda: players() == both, 15, "the rain did not come back with the recitation")
    tap("None")
    wait_for(lambda: players() == alone, 15, "the rain goes on")


def adhkar():
    """Adhkar are counted, saved and played, and the card on Home continues the session."""
    open_link("bayaan://adhkar/morning-adhkar")
    save("adhkar-category")
    listed = [e for e in elements() if len(e.text) > 25 and e.box[1] > 500]
    expect(listed, "the category shows no dhikr")
    shell("input tap {} {}".format(*listed[0].center))
    # The second dhikr is said three times; its badge opens the counter.
    find("1 of 23")
    shell("input swipe 900 700 150 700 200")
    find("2 of 23")
    tap("Recite 3 times")
    counter = scroll_to(re.compile(r"^Tasbeeh counter, 0 of 3$"), swipes=3)
    save("dhikr")
    shell("input tap {} {}".format(*counter.center))
    find(re.compile(r"^Tasbeeh counter, 1 of 3$"))
    # The buttons are under the text.
    scroll_to("Add bookmark", swipes=5)
    tap("Add bookmark")
    find("Remove bookmark")
    tap("Play audio")
    wait_for_media(PLAYING)
    headset("pause")

    open_link("bayaan://adhkar/saved")
    save("adhkar-saved")
    expect(any(len(e.text) > 25 for e in elements()), "the saved dhikr is not there")

    open_link("bayaan://adhkar/morning-adhkar")
    tap(re.compile("(?i)^(play|resume) all$"))
    wait_for_media(PLAYING)
    first = playback()[3]
    headset("next")
    wait_for(lambda: playback()[3] not in ("", first), 15, "next left it at the first dhikr")
    second = playback()[3]
    headset("pause")
    open_tab("Home")
    save("adhkar-card")
    find("Play adhkar")
    restart()
    tap("Play adhkar")
    wait_for_media(PLAYING)
    print(f"        paused at '{second}', went on with '{playback()[3]}'", flush=True)
    expect(playback()[3] == second, f"it went on with '{playback()[3]}', not '{second}'")
    hold(find(re.compile(r"^Dhikr \d+ of \d+$")))
    tap("Stop adhkar")
    wait_for(lambda: playback()[0] != PLAYING, 10, "stop did not stop it")


def continue_listening():
    """The card on Home goes on where the listener was, also after a restart."""
    play_surah("Al-Mulk")
    open_player()
    seek_to(0.4)
    time.sleep(5)
    headset("pause")
    wait_for_media(PAUSED)
    place = playback()[1]
    restart()
    open_tab("Home")
    save("continue-listening")
    find("Continue Listening")
    cards = [e for e in elements() if e.says(re.compile("Al-Mulk")) and e.box[3] < 1850]
    expect(cards, "Continue Listening does not show Al-Mulk")
    shell("input tap {} {}".format(*cards[0].center))
    wait_for_title("Al-Mulk")
    at = playback()[1]
    print(f"        paused at {place} ms, went on at {at} ms", flush=True)
    expect(place - 5000 <= at <= place + 12000, f"it went on at {at} ms, not at {place} ms")


def reciters_and_rewayat():
    """Another reciter takes over in the middle of a surah, and each rewayah of a reciter plays."""
    play_surah("Al-Mulk")
    time.sleep(4)
    slug, name = OTHER_RECITER
    play_surah("Al-Mulk", slug=slug, name=name)
    open_player()
    find(name)
    save("other-reciter")
    tap("Close player")
    for rewayah in ("Warsh", "Hafs"):
        play_rewayah("Al-Mulk", rewayah)
        open_player()
        find(re.compile(f"^{rewayah} • "))
        save(f"rewayah-{rewayah.lower()}")
        tap("Close player")


FLOWS = [
    download_and_play_offline,
    download_interrupted,
    upload,
    queue,
    shuffle_and_repeat,
    repeat_verses,
    speed_is_kept,
    text_follows,
    ambient,
    adhkar,
    continue_listening,
    reciters_and_rewayat,
]


def restore():
    """Leaves the phone as the next flow expects it, also after a failed one."""
    network_speed("full")
    shell("svc wifi enable; svc data enable")
    headset("pause")
    time.sleep(3)
    # Closes what a failed flow left open.
    shell(f"am force-stop {PACKAGE}")
    shell(f"am start -W -n {walk.ACTIVITY}")
    time.sleep(4)


def start(flows, prefix, about):
    if len(sys.argv) < 2:
        print(about, file=sys.stderr)
        return 1
    # Only root may switch the network off on every Android.
    adb("root")
    adb("wait-for-device")
    restore()
    # The first start of a new installation takes a while and shows the welcome cards.
    find(re.compile("^(Skip|Home)$"), seconds=90)
    if shows("Skip"):
        tap("Skip")
        # Until its data is unpacked the app has no reciters. Slow emulators need two minutes.
        wait_for(lambda: "Hot-reloaded" in adb("logcat", "-d", "-s", "UniFfiBayaanEngine"), 300, "nothing was unpacked")
    find("Home")
    return walk.run(flows, after_each=restore, prefix=prefix)


if __name__ == "__main__":
    sys.exit(start(FLOWS, "listening", __doc__))
