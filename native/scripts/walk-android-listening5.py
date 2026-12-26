#!/usr/bin/env python3
# @ai-generated
"""What was left of listening: seeking from the shade, a playlist as a whole, own recordings in the queue and
several at once, the rest of the player's menu, and a first start that ends in the middle.

Prerequisites and usage: as for walk-android-listening.py.
"""

import importlib.util
import re
import sys
import time
from pathlib import Path

spec = importlib.util.spec_from_file_location("listening4", Path(__file__).with_name("walk-android-listening4.py"))
fourth = importlib.util.module_from_spec(spec)
spec.loader.exec_module(fourth)
listening, second = fourth.listening, fourth.third.second

names = (
    "elements expect find headset hold network open_link open_player open_tab play_rewayah play_surah playback "
    "push_recording reciter_page restart save shell shows surah_menu tap wait_for wait_for_media walk "
    "PLAYING PAUSED PACKAGE"
)
globals().update({name: getattr(listening, name) for name in names.split()})
tap_at = second.tap_at


def shown_length():
    """The length in seconds that the full player shows as played and left."""
    times = [re.fullmatch(r"(?:- )?(\d+):(\d\d)", e.text) for e in elements()]
    return sum(int(found.group(1)) * 60 + int(found.group(2)) for found in times if found)


# ── Flows ────────────────────────────────────────────────────────────────────────────────────────


def seek_from_the_shade():
    """The bar of the card in the shade moves the recitation."""
    play_surah("Al-Mulk")
    # On a new phone Android sends the keys of a headset to an app only some two seconds after it first played.
    time.sleep(4)
    headset("pause")
    wait_for_media(PAUSED)
    before = playback()[1]
    shell("input keyevent KEYCODE_HOME; cmd statusbar expand-notifications")
    time.sleep(3)
    left, top, right, bottom = find(re.compile(""), kind="SeekBar").box
    shell(f"input tap {int(left + (right - left) * 0.6)} {(top + bottom) // 2}")
    time.sleep(2)
    save("shade-seeked")
    state, at, _, title = playback()
    print(f"        from {before} to {at} ms", flush=True)
    expect("Al-Mulk" in title and at > before + 60_000, f"'{title}' went from {before} to {at} ms")
    shell("cmd statusbar collapse")
    headset("play")
    wait_for_media(PLAYING)
    expect(at - 2000 <= playback()[1] <= at + 15_000, f"it went on at {playback()[1]} ms, not at {at} ms")


def playlist_as_a_whole():
    """Play and Shuffle of a playlist play all of it, each surah once."""
    names = ["Al-Falaq", "Al-Ikhlas", "Al-Masad"]
    reciter_page()
    for place, name in enumerate(names):
        surah_menu(name)
        if place == 0:
            second.add_to_new_playlist("Three")
        else:
            tap("Add to Collection")
            tap("Three")
        time.sleep(2)
    for button in ("Play", "Shuffle"):
        open_tab("Collection")
        tap("Playlists")
        tap("Three")
        save(f"playlist-{button.lower()}")
        tap(button)
        heard = []
        for _ in names:
            wait_for(lambda: playback()[3].split(",")[0] not in ["", *heard], 30, f"after {heard} nothing new plays")
            wait_for_media(PLAYING)
            heard.append(playback()[3].split(",")[0])
            headset("next")
            time.sleep(2)
        headset("pause")
        print(f"        {button}: {heard}", flush=True)
        # The surah added last stands first.
        expect(heard == names[::-1] if button == "Play" else sorted(heard) == names, f"{button} played {heard}")
        walk.back()
        walk.back()


def downloads_of_a_reciter():
    """Play on the downloads of one reciter plays all of them, without a network."""
    names = ["Al-Falaq", "Al-Ikhlas"]
    reciter_page()
    for name in names:
        surah_menu(name)
        tap("Download")
    for name in names:
        fourth.third.downloaded(name)
    network(False)
    open_tab("Collection")
    tap("Downloads")
    save("downloads")
    tap(re.compile(f"^{walk.RECITER}$"))
    time.sleep(2)
    save("downloads-of-a-reciter")
    tap("Play")
    heard = []
    for _ in names:
        wait_for(lambda: playback()[3].split(",")[0] not in ["", *heard], 30, f"after {heard} nothing new plays")
        wait_for_media(PLAYING)
        heard.append(playback()[3].split(",")[0])
        headset("next")
        time.sleep(2)
    print(f"        Play: {heard}", flush=True)
    expect(sorted(heard) == names, f"it played {heard}")


def shuffle_of_a_reciter():
    """Shuffle on the page of a reciter plays that reciter in another order than the list."""
    reciter_page()
    walk.shell("input swipe 540 700 540 1900 300")
    time.sleep(1)
    tap("Shuffle")
    wait_for_media(PLAYING)
    listening.open_queue()
    save("reciter-shuffled")
    order = [int(title.split(".")[0]) for title in listening.upcoming_further()]
    print(f"        up next: {order}", flush=True)
    steps = {after - before for before, after in zip(order, order[1:])}
    expect(len(order) >= 3 and steps not in ({1}, {-1}), f"up next are {order}")


def several_recordings():
    """Two files chosen at once are both imported, and one of them waits in the queue as itself."""
    for name in ("walk-many-1", "walk-many-2"):
        push_recording(name)
    open_tab("Collection")
    tap("Uploads")
    tap("Add Recitation")
    time.sleep(3)
    if not shows(re.compile("^walk-many-1")):
        tap("Show roots")
        tap("Downloads")
    hold(find(re.compile("^walk-many-1"), seconds=30))
    tap(re.compile("^walk-many-2"))
    save("two-files")
    tap(re.compile("(?i)^(select|open)$"))
    time.sleep(5)
    save("two-imported")
    restart()
    open_tab("Collection")
    tap("Uploads")
    for name in ("walk-many-1", "walk-many-2"):
        find(re.compile(name))
    save("two-uploads")

    play_surah("Al-Falaq")
    listening.open_queue()
    tap("Clear")
    time.sleep(2)
    if shows("Cancel"):
        tap(re.compile("^Clear"))
        time.sleep(2)
    tap("Close player")
    open_tab("Collection")
    tap("Uploads")
    hold(find(re.compile("walk-many-2")))
    tap("Add to Queue")
    time.sleep(2)
    listening.open_queue()
    save("queue-with-a-recording")
    find("walk-many-2")
    headset("next")
    wait_for(lambda: "walk-many-2" in playback()[3], 20, f"after Al-Falaq plays '{playback()[3]}'")
    tap("Close player")
    open_player()
    save("recording-from-the-queue")
    expect(55 <= shown_length() <= 65, f"the recording is {shown_length()} s long")


def rest_of_the_menu():
    """Download, Share and Learn About Surah of the full player are about the surah and rewayah that play."""
    play_rewayah("Al-Kawthar", "Warsh")
    headset("pause")

    def open_menu():
        open_player()
        bar = find("Close player")
        dots = [e for e in elements() if e.says("More options") and abs(e.center[1] - bar.center[1]) < 60]
        expect(dots, "the player has no menu")
        tap_at(dots[0])

    open_menu()
    tap("Download")
    time.sleep(2)
    if not shows(re.compile("^Download")):
        open_menu()
    find("Downloaded", seconds=60)
    save("menu-downloaded")
    walk.back()

    open_menu()
    tap("Share")
    time.sleep(3)
    save("menu-share")
    shared = " ".join(f"{e.text} {e.description}" for e in elements())
    print(f"        shared: {re.findall(r'https?://[^ ]+', shared)}", flush=True)
    expect(
        "Listen to Surah 108" in shared and "/mahmoud-khalil-al-hussary/108?rewayah=" in shared,
        "the share sheet has another surah or reciter",
    )
    walk.back()

    open_menu()
    tap("Learn About Surah")
    find(re.compile("Al-Kawthar"))
    save("menu-about")

    network(False)
    restart()
    play_rewayah("Al-Kawthar", "Warsh")
    first = playback()[1]
    time.sleep(3)
    expect(playback()[1] > first + 1500, "the downloaded surah does not play without a network")


def first_start_killed():
    """The process ends while the first start unpacks its data; the next start finishes and plays."""
    # The log starts anew below; that of the flows before is kept.
    (walk.out / "logcat-before.txt").write_text(walk.adb("logcat", "-d"))
    # Unpacking can be over in three seconds, so the phone itself waits for its beginning and ends it.
    shell(
        f"pm clear {PACKAGE}; logcat -c; am start -n {walk.ACTIVITY}; "
        "for i in $(seq 100); do logcat -d -s UniFfiBayaanEngine | grep -q Opened && break; sleep 0.1; done; "
        f"sleep 0.7; kill -9 $(pidof {PACKAGE})"
    )
    expect("Hot-reloaded" not in shell("logcat -d -s UniFfiBayaanEngine"), "it was already unpacked")
    unpacked = shell(f"du -sk /data/data/{PACKAGE}/files").split()[0]
    print(f"        ended with {unpacked} KB unpacked", flush=True)
    time.sleep(2)
    shell(f"am start -W -n {walk.ACTIVITY}")
    find(re.compile("^(Skip|Home)$"), seconds=90)
    if shows("Skip"):
        tap("Skip")
    wait_for(
        lambda: "Hot-reloaded" in shell("logcat -d -s UniFfiBayaanEngine"), 300, "the second start unpacked nothing"
    )
    save("unpacked")
    play_surah("Al-Ikhlas")
    wait_for_media(PLAYING)
    open_link("bayaan://mushaf?page=604")
    find(re.compile(r"^Page 604\b"))
    find(re.compile("Al-Ikhlas"))
    save("first-start-after-all")


FLOWS = [
    seek_from_the_shade,
    playlist_as_a_whole,
    downloads_of_a_reciter,
    shuffle_of_a_reciter,
    several_recordings,
    rest_of_the_menu,
    first_start_killed,
]


if __name__ == "__main__":
    sys.exit(listening.start(FLOWS, "listening5", __doc__))
