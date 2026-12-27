#!/usr/bin/env python3
# @ai-generated
"""Taps, swipes and presses keys at random in the installed app, and fails when it crashes or hangs.

Every round is one run of Android's own `monkey` and starts on another page, some in another language,
look, size or orientation. The rounds use other random numbers in each CI run; the log names them, and
the same number repeats the same presses.

One surah is downloaded first, and a bookmark, a note, a highlight and a playlist are made. Then the
network goes off, so that random taps on "Download" fetch nothing.

Prerequisites: those of walk-android.py, and an emulator that allows `adb root`.

Usage:
  ./scripts/walk-android-monkey.py <output-dir> [round ...]
  MONKEY_SEED=7 MONKEY_EVENTS=5000 ./scripts/walk-android-monkey.py <output-dir> reader

Output: what monkey said for every round, and a screenshot at its end. Exits with 1 when a round failed.
"""

import os
import re
import sys
import time
from pathlib import Path

import walk_android_phone as phone

walk = phone.walk
Failed, PACKAGE, shell = walk.Failed, walk.PACKAGE, walk.shell

SEED = int(os.environ.get("MONKEY_SEED") or os.environ.get("GITHUB_RUN_NUMBER") or 1)
EVENTS = int(os.environ.get("MONKEY_EVENTS") or 2500)
# No new round after this many seconds, so that a slow emulator still reports what it found.
LONGEST = 40 * 60
HOME = re.compile("^(Home|الرئيسية)$")

KINDS = (
    "--pct-touch 50 --pct-motion 15 --pct-pinchzoom 4 --pct-trackball 0 --pct-nav 6 --pct-majornav 12"
    " --pct-syskeys 3 --pct-appswitch 4 --pct-rotation 4 --pct-flip 0 --pct-anyevent 2"
)
started = time.monotonic()


class AndroidsFault(Exception):
    """The round ended through a fault of Android itself."""


def wait_for_android(seconds=240):
    """After a crash of Android's own system server: until it has started again."""
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        if "1" in shell("getprop sys.boot_completed; service check activity | grep -c ': found'").split():
            time.sleep(20)
            shell("input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard")
            return
        time.sleep(5)
    raise Failed("Android did not start again")


def home_gesture_was_running():
    """Whether a swipe up to the launcher was not over yet when Android missed the app's window. When the app
    is started in that moment, Android 15 can finish "go home" over it, and then no window has the focus."""
    tags = ("ShellRecents:V", "InputDispatcher:V", "*:S")
    log = walk.adb("logcat", "-d", "-v", "epoch", *tags).splitlines()
    at = [float(line.split()[0]) for line in log if "no window has focus" in line]
    swipes = [float(line.split()[0]) for line in log if "RecentsController.start" in line]
    # The last line can be from after the hang, when Android waits again.
    return any(0 <= missed - swipe <= 5 for missed in at[-2:] for swipe in swipes)


def monkey(name, seed):
    """One round. Raises when the app crashed or stopped answering, with the first lines of the reason."""
    limit = 60 + EVENTS * 0.12
    said = walk.adb(
        "shell",
        f"timeout {limit:.0f} monkey -p {PACKAGE} -s {seed} --throttle 40 {KINDS}"
        f" --ignore-security-exceptions --monitor-native-crashes -v {EVENTS} 2>&1",
        timeout=limit + 60,
    )
    (walk.out / f"monkey-{name}.txt").write_text(said, encoding="utf-8")
    injected = re.search(r"Events injected: (\d+)", said)
    print(f"        {name}: seed {seed}, {injected[1] if injected else 'an unknown number of'} events", flush=True)
    crashes = walk.adb("logcat", "-d", "-b", "crash", "-v", "raw")
    if ">>> system_server <<<" in crashes:
        cause = re.search(r"Abort message: .{0,120}", crashes)
        raise AndroidsFault(f"its system server crashed. {cause[0] if cause else ''}")
    trouble = re.search(rf"// (CRASH|NOT RESPONDING): {re.escape(PACKAGE)}|native crash detected", said)
    if trouble:
        reason = [line.removeprefix("// ") for line in said[trouble.start():].splitlines()[:40]]
        print("\n".join(f"        {line}" for line in walk.with_real_names("\n".join(reason)).splitlines()), flush=True)
        short = next((line for line in reason if "Msg:" in line or "Reason:" in line), reason[0])
        idle = re.search(r'^"main" prio.*\n(?:  .*\n)*?  at android\.os\.MessageQueue\.nativePollOnce', said, re.M)
        if "does not have a focused window" in short and idle and home_gesture_was_running():
            raise AndroidsFault("the app was started during the swipe to the launcher, and no window got the focus")
        if re.search(r"null object reference\s+at android\.view\.ScrollCaptureConnection\.lambda\$startCapture", crashes):
            raise AndroidsFault("it closed a long screenshot in the moment it began, which crashes any app that is open")
        raise Failed(f"{short.strip('/ ')} (seed {seed})")


def presses(name, link, seed):
    """The round, and with other presses when Android itself cut it short."""
    for attempt in range(3):
        try:
            return monkey(name, seed + attempt * 50)
        except AndroidsFault as fault:
            print(f"        {name}: cut short by Android: {fault}", flush=True)
            wait_for_android()
            phone.become_root()
            phone.network(False)
            shell("logcat -b crash -c; cmd statusbar send-disable-flag statusbar-expansion")
            walk.open_link(link)
    raise Failed("Android cut the round short three times")


def round_on(name, link, *phone_settings, play=False):
    def flow():
        if time.monotonic() - started > LONGEST:
            print(f"        {name}: no time left", flush=True)
            return
        for command in phone_settings:
            shell(command)
        if play:
            # By a link: the presses of an earlier round may have changed how the page of the reciter looks.
            walk.open_link("bayaan://reciter/mishary-alafasi/112")
            time.sleep(8)
        walk.open_link(link)
        presses(name, link, SEED * 100 + ORDER.index(name))
        # Android's own volume panel, which the presses can open, would cover the app.
        shell("am broadcast -a android.intent.action.CLOSE_SYSTEM_DIALOGS")
        # The last presses can still be opening another app from the launcher. It would cover the app, and the
        # start of the link would then wait for a window that nobody sees.
        time.sleep(5)
        shell("input keyevent KEYCODE_HOME")
        time.sleep(2)
        # Whatever the presses left open, a link still has to bring Home up.
        walk.open_link("bayaan://home")
        walk.find(HOME, 60)
        walk.save(name)

    flow.__name__ = name
    return flow


ARABIC = f"cmd locale set-app-locales {PACKAGE} --locales ar"
DARK = "cmd uimode night yes"
# 1280x800 dp with fewer pixels than a real tablet: the emulator draws them without a graphics chip. At these sizes
# it can hang with its usual renderer (smoke-android.sh).
TABLET = "setprop debug.hwui.renderer skiavk; wm size 1920x1200; wm density 240"
SMALL = "setprop debug.hwui.renderer skiavk; wm size 720x1280; wm density 320; settings put system font_scale 1.3"

ROUNDS = [
    round_on("home", "bayaan://home"),
    round_on("reader", "bayaan://mushaf?page=3"),
    round_on("player", "bayaan://player", play=True),
    round_on("collection", "bayaan://collection"),
    round_on("adhkar", "bayaan://adhkar/morning-adhkar"),
    round_on("settings", "bayaan://settings"),
    round_on("surahs", "bayaan://surahs"),
    round_on("search", "bayaan://search"),
    round_on("reciter", "bayaan://reciter/mishary-alafasi"),
    round_on("reader_arabic_dark", "bayaan://mushaf?page=42", ARABIC, DARK),
    round_on("home_arabic_small", "bayaan://home", ARABIC, SMALL),
    round_on("tablet", "bayaan://home", TABLET),
    round_on("tablet_reader", "bayaan://mushaf?page=50", TABLET, play=True),
]
ORDER = [flow.__name__ for flow in ROUNDS]


def restore():
    """The phone as it was, and the app closed."""
    shell("wm size reset; wm density reset; settings put system font_scale 1.0; cmd uimode night no")
    shell("setprop debug.hwui.renderer skiagl")
    shell("cmd window user-rotation lock 0; settings put system accelerometer_rotation 0")
    shell(f"cmd locale set-app-locales {PACKAGE} --locales ''")
    phone.network(False)
    phone.stop_app()


def prepare():
    """What a start of the emulator forgets, or what keeps other apps out of the way."""
    phone.become_root()
    shell("logcat -G 16M")
    # The end-call key would switch the screen off, and a pulled-down shade could switch the network on.
    shell("settings put system end_button_behavior 0; svc power stayon true")
    shell("cmd statusbar send-disable-flag statusbar-expansion")
    # A swipe from a corner opens Google's assistant, which would then lie over the app.
    shell("settings put secure assistant ''; settings put secure voice_interaction_service ''")
    shell("pm disable-user --user 0 com.google.android.googlequicksearchbox")


def main():
    if len(sys.argv) < 2:
        print(__doc__, file=sys.stderr)
        return 1
    walk.out = Path(sys.argv[1])
    walk.out.mkdir(parents=True, exist_ok=True)
    prepare()
    shell(f"am start -W -n {walk.ACTIVITY}")
    phone.skip_welcome()
    for flow in (phone.listening.download_and_play_offline, walk.bookmark, walk.note, walk.highlight, walk.playlist):
        phone.network(True)
        try:
            flow()
        except Failed as problem:
            print(f"        before the rounds, {flow.__name__}: {problem}", flush=True)
    restore()
    return walk.run(ROUNDS, after_each=restore, prefix="monkey", prepare=prepare)


if __name__ == "__main__":
    sys.exit(main())
