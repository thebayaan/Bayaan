#!/usr/bin/env python3
# @ai-generated
"""Listens closely: which verses are repeated and how often, which rewayah and reciter are heard and shown,
whether playback goes on in a pocket, and whether the user's own recordings stay what they were named.

Prerequisites and usage: as for walk-android-listening.py.
"""

import importlib.util
import re
import sys
import time
from pathlib import Path

spec = importlib.util.spec_from_file_location("listening", Path(__file__).with_name("walk-android-listening.py"))
listening = importlib.util.module_from_spec(spec)
spec.loader.exec_module(listening)

names = (
    "adb elements expect find headset hold import_recording media open_link open_player open_queue open_tab "
    "play_rewayah play_surah playback push_recording reciter_page restart save scroll_to shell shows surah_menu tap "
    "type_text upcoming wait_for wait_for_media wait_for_title walk PLAYING PAUSED PACKAGE"
)
globals().update({name: getattr(listening, name) for name in names.split()})


def tap_at(element):
    shell("input tap {} {}".format(*element.center))
    time.sleep(1.5)


def beside(row, wanted):
    """The element that says `wanted` in the line of `row`."""
    line = find(row)
    found = [e for e in elements() if e.says(wanted) and abs(e.center[1] - line.center[1]) < 60]
    expect(found, f"there is no '{wanted}' beside '{row}'")
    return found[0]


def below(heading, wanted):
    """The first element that says `wanted` under a heading."""
    top = find(heading).box[1]
    found = sorted((e for e in elements() if e.says(wanted) and e.box[1] > top), key=lambda e: e.box[1])
    expect(found, f"there is no '{wanted}' under '{heading}'")
    return found[0]


def add_to_new_playlist(name):
    """From the open menu of a recitation."""
    tap("Add to Collection")
    tap("e.g., Morning Recitations")
    type_text(name)
    save("new-playlist")
    tap("Create")
    wait_for(lambda: not shows("Create"), 15, "the playlist was not created")


def recited(seconds, until_stopped=True):
    """The verses one after another as the media session names them, a verse once for each time it is recited."""
    heard, last_verse, last_at = [], None, 0
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        state, at, _, title = playback()
        verse = re.search(r"· (\d+:\d+(?:-\d+)?)", title)
        verse = verse.group(1) if verse else None
        if state == PLAYING:
            if verse != last_verse or at < last_at - 400:
                heard.append(verse)
            last_verse, last_at = verse, at
        elif until_stopped and heard and state != 6:
            break
    return heard


def arabic_text():
    """The Arabic lines on the screen, from top to bottom."""
    lines = [e for e in elements() if re.search(r"[\u0621-\u064A]{2}", e.text) and " " in e.text]
    return [e.text for e in sorted(lines, key=lambda e: e.box[1])]


def reader_settings(page, rewayah="hafs", reciter=walk.RECITER):
    """The reader's playback settings with one of the two reciters chosen whose verse timings this build knows."""
    open_link(f"bayaan://mushaf?page={page}&rewayah={rewayah}")
    find(re.compile(rf"^Page {page}\b"))
    tap("Play")
    if not shows("Playback Settings"):
        wait_for_media(PLAYING)
        tap("Playback options")
    find("Playback Settings")
    if not shows(re.compile(rf"^{reciter}")):
        # The reciter is the last row: it names the one of last time.
        tap_at(below("Reciter", re.compile("[a-z]{3}")))
        tap(re.compile(rf"^{reciter}"))


# ── Flows ────────────────────────────────────────────────────────────────────────────────────────


def reader_range():
    """The reader recites the chosen verses, each as often as chosen, then the range again, and stops."""
    reader_settings(1)
    # The end first: a start after the end would move it.
    for row, verse in (("Ending Verse", "3"), ("Starting Verse", "2")):
        tap(row)
        time.sleep(1)
        tap_at(below(row, verse))
        time.sleep(1)
    tap("1.5x")
    each = [e for e in elements() if e.says("2 times")]
    expect(len(each) == 2, f"'2 times' stands there {len(each)} times")
    for chip in each:
        tap_at(chip)
    save("reader-range")
    expect(shows(re.compile("1:2$")) and shows(re.compile("1:3$")), "the range is not 1:2 to 1:3")
    tap(re.compile("^Play$"))
    wait_for_media(PLAYING)
    heard = recited(90)
    print(f"        recited: {heard}", flush=True)
    save("reader-range-over")
    expect(heard == ["1:2", "1:2", "1:3", "1:3"] * 2, f"it recited {heard}")
    expect(playback()[0] != PLAYING, "it goes on after the range")


def reader_steps_and_verse_repeat():
    """Next and previous go one verse, and Repeat on a verse stays on that verse."""
    reader_settings(1)
    for chip in [e for e in elements() if e.says("1 time")]:
        tap_at(chip)
    tap(re.compile("^Play$"))
    wait_for(lambda: "1:2" in playback()[3], 40, "it never came to verse 2")
    tap("Pause")
    before = playback()[3]
    tap("Next ayah")
    wait_for(lambda: "1:3" in playback()[3], 10, f"next went from '{before}' to '{playback()[3]}'")
    tap("Previous ayah")
    wait_for(lambda: "1:2" in playback()[3], 10, f"previous went to '{playback()[3]}'")
    tap("Stop")

    listening.walk.open_verse_sheet()
    verse = next(e.text for e in elements() if re.match(r"^2:\d+$", e.text))
    tap("Repeat")
    time.sleep(2)
    save("verse-repeat")
    if shows("Playback Settings"):
        tap(re.compile("^Play$"))
    wait_for_media(PLAYING)
    heard = recited(60)
    print(f"        repeat of {verse}: {heard}", flush=True)
    expect(heard and set(heard) == {verse}, f"repeat of {verse} recited {heard}")
    expect(len(heard) >= 2, f"{verse} was not repeated")


def reader_in_another_rewayah():
    """In the Mushaf of Warsh the verses have the numbers of Warsh, whoever recites."""
    wrong = []
    for reciter in ("Mahmoud Khalil Al-Hussary", walk.RECITER):
        reader_settings(1, rewayah="warsh", reciter=reciter)
        for chip in [e for e in elements() if e.says("1 time")]:
            tap_at(chip)
        save("warsh-settings")
        tap(re.compile("^Play$"))
        wait_for_media(PLAYING)
        heard = recited(90)
        save("warsh-recited")
        print(f"        {reciter}: {heard}", flush=True)
        # The basmala is no verse there, and the last verse of Hafs is two.
        numbers = [verse for verse in heard if verse]
        counted = [int(n) for verse in numbers for n in re.findall(r"\d+", verse.split(":")[1])]
        if numbers[:1] != ["1:1"] or counted != list(range(1, 8)):
            wrong.append(f"{reciter}: {numbers}")
    expect(not wrong, "; ".join(wrong))


def player_range():
    """Repeat Settings of the full player repeat the chosen verses as often as chosen."""
    play_surah("Al-Ikhlas")
    headset("pause")
    open_player()
    hold(find("Repeat"))
    find("Repeat Settings")
    for _ in range(4):
        if beside("From", re.compile(r"^\d+$")).text == "1":
            break
        tap_at(beside("From", "Previous"))
    while beside("To", re.compile(r"^\d+$")).text != "3":
        tap_at(beside("To", "Next"))
    tap_at(beside("From", "Next"))
    for chip in [e for e in elements() if e.says("2 times")]:
        tap_at(chip)
    save("player-range")
    tap("Start")
    wait_for_media(PLAYING)
    places, end = [], time.monotonic() + 100
    while time.monotonic() < end:
        state, at, _, _ = playback()
        if state == PLAYING:
            places.append(at)
        # A jump loads for a moment.
        elif places and state != 6:
            break
    # The place is reckoned from the last report. When the sound starts late, the next report takes back
    # up to a second of it. Both verses are about three seconds long.
    jumps = [(before, after) for before, after in zip(places, places[1:]) if after < before - 1500]
    returns = len(jumps)
    print(f"        went back {returns} times, between {min(places)} and {max(places)} ms: {jumps}", flush=True)
    save("player-range-over")
    # Verse 2 twice, verse 3 twice, and all of it again.
    expect(returns == 5, f"it went back {returns} times, not 5")


def in_the_pocket():
    """With the screen off and the phone asleep one surah follows the other."""
    play_surah("An-Nas")
    key = lambda name: shell(f"input keyevent {name}")
    key("KEYCODE_HOME")
    key("KEYCODE_SLEEP")
    shell("dumpsys battery unplug; dumpsys deviceidle force-idle")
    heard, silent = ["An-Nas"], 0
    end = time.monotonic() + 210
    while time.monotonic() < end and len(heard) < 4:
        state, _, _, title = playback()
        name = title.split(",")[0]
        if name and name != heard[-1]:
            heard.append(name)
        silent = 0 if state == PLAYING else silent + 1
        expect(silent < 15, f"it is silent in state {state} after {heard}")
        time.sleep(2)
    shell("dumpsys deviceidle unforce; dumpsys battery reset")
    key("KEYCODE_WAKEUP")
    shell("wm dismiss-keyguard")
    print(f"        heard: {heard}", flush=True)
    expect(heard[:4] == ["An-Nas", "Al-Falaq", "Al-Ikhlas", "Al-Masad"], f"heard {heard}")


def own_recordings():
    """Two recordings keep their surah and reciter, also a reciter of the user's own, and are used like others."""
    for name, reciter in (("walk-one", walk.RECITER), ("walk-two", "Walk Imam")):
        import_recording(name)
        tap("Surah")
        tap("Search surahs...")
        type_text("ikhlas")
        tap(re.compile("^112. Al-Ikhlas"))
        tap("Search reciters...")
        type_text(reciter.split()[-1] if reciter == walk.RECITER else reciter)
        tap(reciter if reciter == walk.RECITER else f'Create "{reciter}"')
        save(f"{name}-details")
        tap("Save")
        listening.wait_for(lambda: not shows("Edit Details"), 15, f"the details of {name} are not saved")
    restart()
    open_tab("Collection")
    tap("Uploads")
    save("own-recordings")
    for reciter in (walk.RECITER, "Walk Imam"):
        find(re.compile(reciter))
        tap(re.compile(reciter))
        # The small player names the reciter; the media session tells only the title here.
        find(f"Al-Ikhlas, {reciter}")
        wait_for(lambda: "Al-Ikhlas" in playback()[3], 20, f"it plays '{playback()[3]}'")
    headset("pause")

    reciter_page()
    tap("My Uploads")
    save("uploads-of-a-reciter")
    row = find("112. Al-Ikhlas")
    rows = [e for e in listening.elements() if e.says("112. Al-Ikhlas")]
    expect(len(rows) == 1, f"{len(rows)} recordings stand here")
    hold(row)
    save("menu-of-a-recording")
    tap("Add to Loved")
    time.sleep(1)
    hold(find("112. Al-Ikhlas"))
    add_to_new_playlist("Own list")
    open_tab("Collection")
    tap("Loved")
    save("loved-recording")
    tap(re.compile("Al-Ikhlas"))
    wait_for(lambda: "Al-Ikhlas" in playback()[3], 20, f"Loved plays '{playback()[3]}'")
    find(f"Al-Ikhlas, {walk.RECITER}")
    headset("pause")

    listening.play_surah("Al-Falaq")
    open_tab("Collection")
    tap("Playlists")
    tap("Own list")
    save("playlist-with-a-recording")
    tap(re.compile("Al-Ikhlas"))
    wait_for(lambda: "Al-Ikhlas" in playback()[3], 20, f"the playlist plays '{playback()[3]}'")
    # The recording lasts a minute, the surah of the catalogue twenty seconds.
    listening.open_player()
    save("recording-of-the-playlist")
    # Played and left, as in "0:21" and "- 0:40".
    times = [re.fullmatch(r"(?:- )?(\d+):(\d\d)", e.text) for e in listening.elements()]
    length = sum(int(time_.group(1)) * 60 + int(time_.group(2)) for time_ in times if time_)
    expect(55 <= length <= 65, f"it plays another recording, of {length} s")
    headset("pause")
    tap("Close player")

    open_tab("Collection")
    tap("Uploads")
    tap("More options for Uploads")
    tap("Remove All Uploads")
    save("remove-all-uploads")
    tap(re.compile("^(Remove|Delete|Remove All)$"))
    find("No uploads yet")


def shared_recording():
    """A recording shared from another app is in the uploads, also when the app was closed."""
    for name, closed in (("walk-shared-closed", True), ("walk-shared-open", False)):
        push_recording(name)
        rows = shell("content query --uri content://media/external/audio/media --projection _id:_display_name")
        row = re.search(rf"_id=(\d+), _display_name={name}", rows)
        expect(row, f"the phone does not list {name}")
        if closed:
            shell(f"am force-stop {PACKAGE}")
        # `am` grants access only to the address that is the data too, and root may not grant any.
        uri = f"content://media/external/audio/media/{row.group(1)}"
        shell(
            f"su shell am start -a android.intent.action.SEND -d {uri} -t audio/mpeg --grant-read-uri-permission "
            f"--eu android.intent.extra.STREAM {uri} -n {walk.ACTIVITY}"
        )
        time.sleep(8)
        save(name)
    restart()
    open_tab("Collection")
    tap("Uploads")
    save("shared-recordings")
    for name in ("walk-shared-closed", "walk-shared-open"):
        find(re.compile(name))
    tap(re.compile("walk-shared-closed"))
    wait_for(lambda: "walk-shared-closed" in playback()[3], 20, f"it plays '{playback()[3]}'")


def text_of_the_rewayah():
    """The player shows the words of the rewayah that is recited, and the next surah's when that begins."""
    shown = {}
    for rewayah in ("Warsh", "Hafs"):
        play_rewayah("Al-Fatihah", rewayah, order="Asc")
        headset("pause")
        open_player()
        time.sleep(4)
        lines = []
        for _ in range(6):
            # Only the letters: the two rewayat are written with different marks.
            lines = [line for line in arabic_text() if re.match("ما?لك يوم الدين", re.sub("[^\u0621-\u064A ]", "", line.replace("\u0671", "\u0627")))]
            if lines:
                break
            shell("input swipe 540 1300 540 900 600")
            time.sleep(2)
        save(f"text-{rewayah.lower()}")
        print(f"        {rewayah}: {lines[:1]}", flush=True)
        expect(lines, f"verse 'Master of the Day of Judgement' is not on the screen for {rewayah}")
        # Hafs reads maaliki with a long a, Warsh maliki.
        first = lines[0].split()[0]
        shown[rewayah] = "\u0670" in first or "\u0627" in first
        tap("Close player")
    expect(shown == {"Warsh": False, "Hafs": True}, f"long a: {shown}")

    # The surah is short, so it waits while the player opens.
    play_surah("An-Nas")
    headset("pause")
    open_player()
    find("114:1")
    listening.seek_to(0.9)
    headset("play")
    wait_for_title("Al-Falaq", seconds=40)
    time.sleep(4)
    save("text-of-the-next-surah")
    find("113:1", seconds=10)
    expect(not shows(re.compile(r"^114:\d+$")), "the text still shows the surah before")


def adhkar_play_all():
    """Play All goes from dhikr to dhikr by itself, and the page follows."""
    open_link("bayaan://adhkar/morning-adhkar")
    tap(re.compile("(?i)^(play|resume) all$"))
    wait_for_media(PLAYING)
    heard, end = [], time.monotonic() + 150
    while time.monotonic() < end and len(heard) < 3:
        title = playback()[3].split(",")[0]
        if title and (not heard or title != heard[-1]):
            heard.append(title)
        time.sleep(1)
    print(f"        heard: {heard}", flush=True)
    save("adhkar-play-all")
    places = [re.search(r"(\d+) of (\d+)", title) for title in heard]
    expect(len(heard) == 3 and all(places), f"heard {heard}")
    numbers = [int(place.group(1)) for place in places]
    expect(numbers == [numbers[0] + i for i in range(3)], f"the order was {numbers}")
    open_link("bayaan://adhkar-playing")
    save("adhkar-playing")
    headset("pause")
    now = re.search(r"(\d+ of \d+)", playback()[3]).group(1)
    find(re.compile(rf"\b{now}\b"))


FLOWS = [
    reader_range,
    reader_steps_and_verse_repeat,
    player_range,
    in_the_pocket,
    own_recordings,
    text_of_the_rewayah,
    reader_in_another_rewayah,
    adhkar_play_all,
    shared_recording,
]


if __name__ == "__main__":
    sys.exit(listening.start(FLOWS, "listening2", __doc__))
