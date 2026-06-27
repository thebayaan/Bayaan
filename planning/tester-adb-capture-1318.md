# Qariah 1318 — freeze-capture over ADB (tester guide)

**Goal:** when the app freezes (e.g. you start a recitation, leave it, and later can't
pause/tap anything), capture logs over ADB so we can see what the app was doing at the
moment it locked up. Build under test: **Qariah `3.1.8 (1318)`** from Play **internal
testing**, package `com.qariah.app`.

**What this build can and can't give us (so you're not surprised):** 1318 is a *release*
build, so the on-demand thread-dump command (`kill -3`) probably won't work on it — that's
expected, just skip it if it errors. The two things that DO work and matter: a **streamed
logcat** (the lead-up to the freeze) and a **bugreport** (which includes the OS's own crash/ANR
thread traces *if* the freeze trips one). Capturing nothing conclusive is itself useful — it
tells us it's the "silent" freeze class and we move to a special diagnostic build next.

---

## Prerequisites (one-time)

1. **Install ADB** (Android platform-tools) on your computer:
   - macOS: `brew install android-platform-tools`
   - Windows/Linux: download "SDK Platform-Tools" from developer.android.com, unzip, add to PATH.
2. **Enable Developer Options** on the phone: Settings → About phone → tap **Build number** 7×.
3. **Enable debugging:** Settings → Developer options → turn on **USB debugging** (and, nice for
   this test, **Wireless debugging** so you don't have to stay tethered while you wait for the freeze).
4. **Connect + authorize:**
   - USB: plug in, then `adb devices` — accept the "Allow USB debugging?" prompt on the phone.
   - Wireless (Android 11+): Developer options → Wireless debugging → **Pair device with pairing
     code**, then on the computer: `adb pair <ip>:<port>` (enter the code), then `adb connect <ip>:<port>`.
5. **Confirm the phone is connected:**
   ```bash
   adb devices                                                   # your phone should read "device"
   ```

> Windows note: the commands below are written for macOS/Linux. On Windows PowerShell, drop the
> `| grep ...` filters and the `$(...)` parts — just run the plain commands and send the raw files.

---

## Install Qariah 1318 (sideload)

You're installing the APK directly instead of through the Play Store. App id `com.qariah.app`,
build **3.1.8 (1318)**.

> ⚠️ **If you already have Qariah installed (from the Play Store or an earlier link), uninstall it
> first.** This APK is signed with a different key than the Play Store copy, so Android won't let one
> update over the other (you'd get `INSTALL_FAILED_UPDATE_INCOMPATIBLE`). A clean install also gives a
> cleaner repro. You'll lose that device's local favorites/notes — fine for a test device.

**Option A — over ADB (recommended; you're setting ADB up anyway):**
```bash
adb uninstall com.qariah.app                      # harmless if it says "not installed"
adb install ~/Downloads/qariah-3.1.8-1318.apk     # use wherever you saved the APK
```
(If you only ever sideloaded before — never installed from Play — and want to keep your data,
use `adb install -r <apk>` instead.)

**Option B — on the phone, no computer:**
1. Download the APK to the phone.
2. Tap it in **Files**. The first time, Android asks to **allow installs from this source** — enable it, then **Install**.
3. If an existing Qariah blocks it, uninstall the old icon first (long-press → Uninstall), then retry.

**Confirm you're on 1318:**
```bash
adb shell dumpsys package com.qariah.app | grep versionCode   # must say versionCode=1318
```
…or in the app: **Settings → About → should read "Version 3.1.8 (1318)"**.

---

## Capture steps

### 1. Start logging BEFORE you reproduce — leave this terminal running the whole time
```bash
adb logcat -c                                  # clear the old log buffer
adb logcat -v time > qariah-1318-freeze.log    # leave this running; you'll Ctrl-C it in step 3
```
Now reproduce it the way it froze before: **play a recitation, then leave the app alone**
(background it / screen off — don't touch it) and wait for it to lock up.

- Jot down the **wall-clock time** it freezes and **which reciter/surah** + whether the screen
  was on/off and the app foreground/background. That lets us find the moment in the log.
- **Do NOT force-quit the app once it's frozen** — that destroys the evidence. Capture first (step 2).

### 2. The moment it's frozen — open a SECOND terminal and run these (app still frozen):
```bash
adb shell pidof com.qariah.app                          # note the number (empty = it crashed, which is also useful info)
adb shell "dumpsys media_session | grep -A6 qariah"     # is audio still PLAYING(3)?
adb shell "kill -3 $(adb shell pidof com.qariah.app)"   # OPTIONAL: try a thread dump — likely "Operation not permitted" on this build; just skip if so
adb bugreport qariah-1318-freeze-bugreport.zip          # ~1–2 min — THE key file (contains thread traces if an ANR fired)
adb shell dumpsys meminfo com.qariah.app > qariah-1318-meminfo.txt   # rules out an out-of-memory cause
```

### 3. Finish + send
- Go back to the first terminal and press **Ctrl-C** to stop the logcat.
- Send back all of these:
  - `qariah-1318-freeze.log`
  - `qariah-1318-freeze-bugreport.zip`
  - `qariah-1318-meminfo.txt`
  - the `pidof` number + the `media_session` output from step 2
  - your note (time, reciter, screen on/off, foreground/background)

---

## On-device fallback (no computer needed)

If tethering during the freeze is awkward, you can grab a bugreport straight from the phone:
Settings → Developer options → **Take bug report** (or add the **Bug report** quick-settings tile),
trigger it at the moment of the freeze, and share the resulting zip. It's the same artifact as the
`adb bugreport` above.

---

## If it DOESN'T freeze on 1318

That's a good outcome — 1318 contains the candidate fix. Just let us know it played + paused fine
across a few sessions (including leaving audio running backgrounded for a while), and roughly how
long you used it. No logs needed in that case.
