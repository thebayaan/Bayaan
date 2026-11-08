# Samsung Galaxy A10s — the low-end test phone plan (2026-10-26)

**Status.** The A10s is attached by USB and an agent controls it over adb. On 2026-10-26 the telemetry-off release build of `qariah-main` installed, launched and passed the Stage 1 smoke suite (4 of 4). The first cold-start numbers already show the field defect class: the splash holds for 14 s. **Phase 1 ran the same day:** the Mushaf data load holds the splash for about 6 s (H1, confirmed), the input ANR and the foreground-service ANR did not reproduce, and the upgrade from production kept the user data (section 3).

This plan says how we use the phone in three tracks:

1. **Field issues** — reproduce or rule out the defects that real low-end users report.
2. **Edge cases and performance limits** — find the floor of the app on 2 GB, 32-bit, Android 10 hardware.
3. **The test plan** — run the case catalog on the phone to find defects that nobody reported yet.

The case ids are from [`docs/operations/regression-test-plan.md`](../docs/operations/regression-test-plan.md) ("Case catalog").

---

## 1. The device

| Property | Value | Why it matters |
|---|---|---|
| Model | Samsung Galaxy A10s, `SM-A107F`, adb serial **`R9AR20A7FPJ`** | The exact model of 5 open Play ANRs on production vc2027 (#587, #590, #604, #606, #614) |
| OS | Android 10 (API 29), One UI Core 2.1 (SEP 110100), security patch 2020-12-01 | The oldest OS in the lab. No `POST_NOTIFICATIONS` permission, no RESTRICTED standby bucket, `ApplicationExitInfo` absent (API 30+) |
| SoC | MediaTek Helio P22 (MT6762), 8 × Cortex-A53, PowerVR GE8320 GPU | MediaTek has the higher Play ANR rate (1.34% against 1.01% for Qualcomm). The GPU driver family is new to the lab |
| ABI | **32-bit only** (`armeabi-v7a,armeabi`) | An arm64-only APK does not install. No lab device ran the 32-bit build before |
| RAM | 1.8 GB (about 0.54–0.6 GB available at idle), Dalvik heap growth limit 256 MB | Below the 3 GB line of the `ram_tier` tag. The Pixel 3 has 4 GB |
| Screen | 720 × 1520 at 280 dpi; font scale **1.1** (not the default) | The smallest screen in the lab. Set the font scale to 1.0 for a baseline |
| Storage | eMMC, 23 GB free of 24 GB | Slow I/O widens the SQLite and AsyncStorage race windows |
| Browser | Chrome and WebView 81 (2020) | QF sign-in opens in a Custom Tab on this old Chrome |
| Accounts and network | No Google account, no SIM. **The radio is 2.4 GHz only** (802.11 b/g/n; the CIS firmware also turns 5 GHz off). The Mac uses the 6 GHz band of a Wi-Fi 6E router. On 2.4 GHz the home network does not answer the phone's join (supplicant `ASSOC-REJECT status_code=16`, an authentication timeout). **Internet comes over the USB cable** (gnirehtet, section 4 rule 11) | No Play Store installs. No adb over Wi-Fi. No internet when the cable is out |

**System app baseline:** Settings opens cold in 1.3 s. Any app is slow on this phone; compare the A10s only with the A10s.

## 2. Why this phone matters (fleet data, 2026-10-26)

| Source | Finding |
|---|---|
| PostHog, 30 days, lab devices excluded | 3,757 Android users. Samsung has 1,671 (44%). The top models are low-end Samsung A-series (A16 `SM-A165F`, A15 `SM-A155F`, A06 `SM-A065F`). 211 users (5.6%) are on Android 10 or older: 136 on 10, 40 on 9, 32 on 8.x, 3 on 7.x. 3 users are on `SM-A107F` |
| Sentry, 30 days, Android production | 95 users have `ram_tier: low` (< 3 GB), 613 have `normal`, 479 have no tag. **`splash-hide-timeout` (QARIAHV2-S) reached 51% of low-RAM users (48 of 95) and 8% of normal-RAM users (49 of 613).** `diagnostic-js-stall` (QARIAHV2-1T): 35% against 22% |
| Play vitals, 2026-09-21 to 2026-10-19 | ANR rate 2.57% in the 4 GB RAM bucket and 0.60% in the 8 GB bucket (Google's bar is 0.47%). The privacy floor hides the 2 GB bucket |

**Correction.** The Sprint 34 analysis (`planning/v1-v2-fleet-compatibility-analysis-2026-06-12.md`) said "no measurable ≤2 GB cohort". The Play privacy floor caused that result. Sentry's `ram_tier` tag now measures the cohort directly: about 13% of tagged Android users have less than 3 GB.

## 3. First results (2026-10-26)

Build: `~/qariah-releases/qariah-3.2.2-3632-78b70538-lab.apk` (`qariah-main` `78b70538`, `--lab`, QF prelive, `armeabi-v7a` only). The first 7 launches went to the onboarding screen (not onboarded). The Maestro smoke flows then completed onboarding, so the `perf-measure-android.sh` runs below start on the Listen tab.

| Check | Result |
|---|---|
| `android-device-smoke.sh` (30 s) | PASS: the process is alive, no crash marker |
| Maestro smoke (`.maestro/flows/smoke/`) | PASS 4 of 4 in 4 min 16 s |
| Cold start (`Displayed`) | 11.9 s (first launch after the install), 18.5 s, 14.7 s, 14.7 s. After `cmd package compile -m speed-profile -f`: 14.7 s, 14.8 s, 15.0 s |
| Splash hold (`QariahBootSplash` mode → dismissed) | 14.1–14.4 s. The Pixel 3 holds it about 4.2 s |
| Boot timeline (one compiled launch) | Activity create → JS init: 5.6 s. All `AppInitializer` services: 133 ms. Splash hide: 8.9 s after JS init, and 0.3 s after the log line `DigitalKhattDataService Loaded hafs` |
| Memory (PSS) | 275 MB on onboarding; 364 MB after the smoke flows opened the Mushaf. 541 MB available. The system killed empty background processes during the run |
| `perf-measure-android.sh --runs 3` (onboarded, Listen) | Cold start median **14.4 s** (14.3–14.4 s, from the `Displayed` line: `am start -W` gives up at 10 s on this phone). Listen PSS 293 MB. Listen scroll: 21% and 40% janky frames in two runs, p99 48 ms and 53 ms (Pixel 3 floor: about 6% and 40 ms). Listen shows at the 16 s screenshot |
| Crash and ANR | 0 in the crash buffer and in the event log |

**Hypothesis H1 — confirmed on 2026-10-26 (Phase 1).** `qariahAfterAudioReady()` (`services/qariahBoot.ts`) starts the "deferred" Mushaf preload when the player is ready. Nothing awaits it, but it runs on the JS thread, and it holds the splash-hide effect in `app/_layout.tsx`. A test build that starts the preload only after the splash hides (`utils/bootSplash.ts` resolves a promise in `hideAsync()`; not committed) was ready in **10.5–10.9 s against 16.7 s** (5 launches each, the same data, the control arm). But the first tap after the hide then waited **about 9 s**, until `DigitalKhattDataService Loaded hafs` (83,668 words, 604 pages of layout). So the start order alone moves the wait from the splash to a frozen screen. **The fix must take the Mushaf data load off the boot path:** load it when the Mushaf opens, or in small parts at idle time, or off the JS thread.

**Fix: [PR #703](https://github.com/omar-zarka/qariah-v2/pull/703) (2026-10-26).** A second timing build found the real block. Every splash gate except the Mushaf-restore gate was open 8.7 s after the process started. The single read of the 83,668-row words table held the shared Expo native queue for about 7 s: a trivial `FileSystem.getInfoAsync` issued during it waited 3.8 s. The restore gate's native calls waited behind that read, so the splash watchdog forced the reveal at 12 s. The fix starts the preload after the splash hides, and reads the words table in rowid pages of 8,000 rows with a yield between pages. Same data, 5 cold starts each: ready 16.7 s → 10.5–10.6 s (control arm), 17.0 s → 11.0–11.3 s (treatment arm). A Settings-tab tap 0.5 s after the hide: 6.0–8.3 s with one read, 3.6–3.8 s with paged reads, 3.4–3.5 s on an idle app (each includes a 2.3 s UI dump). Maestro smoke and the Mushaf flows pass on the A10s. iOS is not run yet.

### Performance review (2026-10-27)

`planning/a10s-performance-review-2026-10-27.md`: 9 stock apps for calibration, about 20 Qariah journeys, 28 system traces, 11 ranked recommendations and a verdict on PR #703 ("change it, then merge"). The largest single item, the tajweed preload at boot, is proven: without it the splash hides at 7.1–7.4 s instead of 10.6–10.8 s.

### Phase 1 results (2026-10-26)

| Check | Result |
|---|---|
| Production vc2027 install | From the AAB with bundletool (the `armeabi-v7a` split), upload key. Production-telemetry window: 2026-10-27T02:19:56Z to 02:44:47Z |
| Smoke on vc2027 | 3 of 4. `02-browse-to-play` is KNOWN: vc2027 shows the old "N recitations" line and the flow expects the `qariah-main` line (TECH_DEBT #306). The surah rows rendered |
| Splash mode on vc2027 | PostHog put this phone in the **treatment** arm (non-blocking splash): first frame 0.59 s, ready 15.6 s (5 of 5) |
| Upgrade vc2027 → lab 3632 | PASS. Last seen version 3.2.1; Continue Listening and the mini player kept; the treatment flag file kept |
| Ready time, lab 3633 after the upgrade | Control 16.7 s; treatment 17.0 s (first frame 0.76 s). Slower than the fresh install (14.4 s): the boot now restores the player and its data |
| F1 input ANR | A key press, a tap or BACK 2 s into the 16.7 s splash: **0 ANRs in 13 launches** (control 8, treatment 5). On this Android 10 phone a long splash alone does not cause the "No focused window" ANR |
| F2 foreground-service ANR (vc2027, 6 busy loops) | 60 play/pause toggles, and 8 cycles of play then swipe-away 1 s later (the service starts and then stops): **0 ANRs, 0 crashes. Not reproduced.** Pause does not stop the foreground service; only a swipe-away does |

## 4. Rules for this phone

1. **Name the device in every command.** Three devices are attached (Pixel 3, A10s, emulator). Use `export ANDROID_SERIAL=R9AR20A7FPJ`, `--serial=R9AR20A7FPJ`, and `maestro --device R9AR20A7FPJ`. Maestro does not read `ANDROID_SERIAL`.
2. **Lock the device:** `scripts/with-device-lock.sh --serial=R9AR20A7FPJ --label=<what> -- <command>`. Without a serial, the lock now stops and lists the devices.
3. **Use the lab build by default:** `SIDELOAD_ARCHS=armeabi-v7a bash scripts/android-archive.sh --lab`. It has no Sentry and no PostHog. The lab-device filter (`scripts/lib/lab-exclusion.mjs`) cannot exclude this phone, because 3 real users own the same model (TECH_DEBT #222).
4. **Use a production-telemetry build only when the test needs the shipped binary** (vc2027, a store candidate) or a Sentry or PostHog event. Write the start and end time of the run in the run log, so that triage can discount it.
5. **Use release builds only** (hard rule #15). A debug build over Metro on a 2 GB phone gives no usable signal.
6. **Compare the A10s with the A10s.** Measure production and the candidate on the same day, at the same font scale (1.0), with the same app state. Never compare with the Pixel 3 floors.
7. **Background-kill and Doze tests.** USB power stops Doze, and the phone has no Wi-Fi. First use `adb shell dumpsys battery unplug` (Android acts as on battery while the cable stays in), then `dumpsys deviceidle force-idle`; end with `dumpsys battery reset`. For a real battery run, download the audio first (no internet without the cable), set `adb logcat -G 16M`, unplug, and read `dumpsys dropbox` and the event log after you connect again.
8. **A freeze needs a physical finger** (standing rule, Redmi). Injected taps hid the play-path freeze before.
9. **Reset after each run:** `pm clear com.qariah.app`; `settings put system font_scale 1.0`; `svc wifi enable`; `cmd appops reset com.qariah.app`; `am set-standby-bucket com.qariah.app active`; `dumpsys deviceidle unforce`; delete any fill file in `/sdcard/Download/`.
10. **Record each run** in `planning/regression-test-results.md` with the build, the device, the case ids and the result.
11. **Internet over USB:** `PATH="$HOME/Library/Android/sdk/platform-tools:$PATH" GNIREHTET_APK=/opt/homebrew/opt/gnirehtet/libexec/gnirehtet.apk gnirehtet run R9AR20A7FPJ` (Homebrew `gnirehtet`, a VPN on the phone; TCP and UDP only, so `ping` fails; test with `(printf "HEAD / HTTP/1.0\r\nHost: example.com\r\n\r\n"; sleep 4) | nc -w 6 example.com 80` in `adb shell`). Stop it with Ctrl-C or `gnirehtet stop R9AR20A7FPJ`.
12. **Android 10 has no `cmd media_session dispatch`** ("No shell command implementation"). Use `adb shell input keyevent KEYCODE_MEDIA_PLAY`, `…_PAUSE` or `…_PLAY_PAUSE`. `am start -W` gives up at 10 s, before the first frame: read the `Displayed` line or `QariahBootSplash: boot splash dismissed` in logcat.
13. **Production install:** `bundletool build-apks --bundle=<vc2027.aab> --connected-device --device-id=R9AR20A7FPJ --ks=<upload keystore> …`, then `bundletool install-apks`. The lab build is signed with the same key, so it installs over production with the user data (the upgrade path).

## 5. Track 1 — field issues

Ranked by user impact and by how well the A10s fits.

| # | Field issue | Impact | Experiment on the A10s | Proves or kills |
|---|---|---|---|---|
| F1 | **Splash hold and splash ANR** — QARIAHV2-S `splash-hide-timeout`, QARIAHV2-G `slow-cold-start`, TECH_DEBT #223, Play "No focused window" ANRs under #187 | 51% of low-RAM users hit the splash timeout | (a) Test H1: make a lab build that starts the Mushaf preload after the splash hides, and compare the splash hold over 10 cold starts each. (b) The non-blocking splash A/B: build with `ORG_GRADLE_PROJECT_qariahLab=true`, launch with `--ez qariah_lab_nonblocking_splash false` (control) and `true` (treatment), press BACK 1 s after the launch, 20 launches per arm, count `am_anr`. (c) Repeat on the onboarded path | **Phase 1:** H1 confirmed (section 3). No input ANR in 13 launches. **Fix in PR #703:** ready 16.7 s → 10.5 s; a tap during the background load waits about as long as on an idle app. Next: iOS check, then the field rate of `splash-hide-timeout` on the first build that has it |
| F2 | **Foreground-service start ANR** (`startForegroundService() did not then call startForeground()`) — #587, #590, #604, #606, #614, all Galaxy A10s on vc2027 | 1.82% ANR rate on vc2027 | Install vc2027 from its AAB with bundletool (`~/qariah-releases/3.2.1-2027-anr-hotfix-v2/*.aab`; the sideload APK there is arm64 only). Play, press HOME, pause and resume from the notification, swipe the app away while it plays, toggle play fast; repeat with CPU load. Watch `logcat -b events` for `am_anr`, and `dumpsys dropbox --print data_app_anr`. Repeat on the lab build (expo-audio 57.0.5) | **Phase 1:** not reproduced on vc2027 (section 3). Next: start playback from the background (the notification, a headset key) with the app process cold |
| F3 | **JS and main-thread stalls** — QARIAHV2-1T `diagnostic-js-stall`, QARIAHV2-1C `main-thread-stall`, 32-bit boot ANRs in `ReadableNativeMap.importKeys` (#602, #571) | 585 and 332 users (Sentry, all time) | 10 cold starts with Chrome, YouTube and the camera open in the background. Capture a 20 s Perfetto trace of a boot (`setprop persist.traced.enable 1` first). Grep logcat for `Waiting for a blocking GC` | Whether GC pressure in a 32-bit process causes the stalls |
| F4 | **Background playback killed** — QARIAHV2-X `playback-killed-in-background`, QARIAHV2-1N, #54 (QARIAHV2-C), TECH_DEBT #126 | 1,327 and 578 users (Sentry, all time) | On battery: play, press HOME, screen off for 30 min, then open three heavy apps. Repeat with Samsung "Sleeping apps", `cmd appops set com.qariah.app RUN_ANY_IN_BACKGROUND ignore`, `am set-standby-bucket com.qariah.app rare`, `dumpsys deviceidle force-idle`. Read the process `adj` in `dumpsys activity processes`, and `am_kill` | Whether a 2 GB phone kills an unrestricted audio service; where the battery prompt lands on One UI 2.1 |
| F5 | **Memory pressure** — QARIAHV2-17, #279, #632, TECH_DEBT #149, #199 | 29 users (Sentry, all time) | Build with `EXPO_PUBLIC_DIAGNOSTIC_MODE=true` and `--lab`. Listen → photo collage → Mushaf Al-Baqarah, 30 page turns while playing. Sample `dumpsys meminfo` every 10 s. Send `am send-trim-memory com.qariah.app RUNNING_CRITICAL` | The Mushaf peak (about 620 MB on the Pixel 3) against about 540 MB available; whether the low-memory killer stops playback |
| F6 | **Storage full** — QARIAHV2-20 (the Android `SQLITE_FULL` half), #329, #398, #457, TECH_DEBT #215 (d), (e) | 64 users on both platforms (Sentry, all time) | Fill the disk with `dd` to 50 MB free, then to 0. Change a setting and a favourite; cold start. For #457, change a setting within 1 s of the splash hide, force-stop, relaunch | The device check that #398 still owes; the silent `Database Error` path |
| F7 | **Play-path freeze** (Redmi Note 9 class: MediaTek, Android 10) — TECH_DEBT #157, #184 | Fixed in 1361; not checked since React Native 0.86 | **Owner, physical finger:** play a surah, tap pause or back within 2 s, 10 times, on vc2027 and on the lab build. The agent reads `Slow Looper` and `Choreographer` in logcat | Whether the backdrop fix still holds on `qariah-main` |
| F8 | **Reciter profile stays on the skeleton** — #677 (QARIAHV2-6J), #678 | New in Sprint 51 | Double and triple tap a reciter card during and after a cold start. Watch for `reciter_profile_surahs_stalled` (needs a telemetry build) or the skeleton on screen | The `freezeOnBlur` hypothesis |
| F9 | **Draw ANRs** in SVG and Skia — #665, #674, #657, #517, #562, #566, #612, #556 | Spread over low-end GPUs | `dumpsys gfxinfo com.qariah.app framestats` on the Browse-by-Rewaya rows and the Mushaf | First data on a PowerVR GPU |
| F10 | **Slow Surahs list** (new, found 2026-10-26) | Every A10s user who opens Browse → Surahs | Opening the Surahs list from Listen takes about 4.5 s on the A10s, also on an idle app (6.6–6.9 s tap to screen, less a 2.3 s UI dump). Profile the screen's first render (React DevTools profile on a release build, or `systrace`) | Whether the list renders all 114 rows at once, or waits on a native call |

**Output of each experiment:** a comment on the issue with a valid `### Evidence` block (`scripts/lib/evidence-block.mjs`), so that the fix loop can act on it. An experiment that kills a hypothesis is a result too.

## 6. Track 2 — edge cases and performance limits

### 6.1 Baseline (do this first)

Measure production (vc2027 from the AAB) and the `qariah-main` lab build on the same day, at font scale 1.0, onboarded:

| Case | Command | Record |
|---|---|---|
| PERF-01, PERF-02 | `TTI_SHOTS="4 8 12 16 20" scripts/with-device-lock.sh --serial=R9AR20A7FPJ -- scripts/perf-measure-android.sh --serial R9AR20A7FPJ --label a10s-<build> --runs 10` | Cold and warm start, median and worst |
| PERF-04, PERF-05 | the same script, section 4 (the swipe points now come from the screen size), and 20 reader swipes with `dumpsys gfxinfo` | Jank %, p90, p99 |
| PERF-07, STB-05 | `dumpsys meminfo com.qariah.app` on Listen, and at Mushaf pages 20, 50, 100 | PSS |
| STB-02 | 2 h playback soak, `meminfo` at the start and the end | PSS growth |
| STB-03 | the F5 memory walk | Kills, restarts |
| STB-07 | 10 cold starts, grep `ANR in com.qariah.app` | ANR count |

Write the result as the **A10s floor** in the regression test plan (section B1), next to the Pixel 3 floor. From then on, a candidate build that is more than 10% slower than production on the A10s fails PERF-01.

### 6.2 Edge cases that this phone covers best

- **32-bit build:** every native module loads (MMKV, SQLite, Skia, Reanimated, Hermes, the boot splash, the ANR watchdog). Today's run passed the smoke flows; the full regression suite is next. Add a catalog case for it (proposed `DEV-04`).
- **Android 10 behavior:** notifications without a runtime permission (NTF-01, NTF-08, NTF-11); `expo-background-task` and WorkManager on API 29 (NTF-02, NTF-03); a clock change by hand in Settings for NTF-04 and NTF-05 (no `adb root`).
- **Old Chrome:** QF sign-in in a Custom Tab on Chrome 81 (AUTH-01). Use a QF prelive test account, not a real one.
- **Small screen and large text:** font scale 1.3 (`settings put system font_scale 1.3`) and the largest display size; Arabic UI and RTL (I18N cases, #351). Look for clipped text and overlaps on 720 × 1520.
- **One UI 2.1:** home-screen widgets on hardware (WID-02 to WID-05); the media notification and the lock screen (QP-06, BGA-01); Samsung "Sleeping apps" (EDG-13); the Arabic boot path (EDG-17).
- **Process death:** play, press HOME, `am kill com.qariah.app`, reopen; and the developer option "Don't keep activities" (`settings put global always_finish_activities 1`) for QARIAHV2-C.
- **Network:** first launch with Wi-Fi off (`svc wifi disable`); Wi-Fi off during a download (DLD cases); Wi-Fi off during sign-in.
- **Thermal:** 1 h of playback with the screen on; read `dumpsys thermalservice` and the battery temperature.

## 7. Track 3 — run the test plan to find unknown defects

| Step | What | Command or method |
|---|---|---|
| 1 | Stage 1 smoke on every build that the A10s tests | `scripts/with-device-lock.sh --serial=R9AR20A7FPJ -- maestro --device R9AR20A7FPJ test .maestro/flows/smoke/` |
| 2 | Stage 2 regression flows (13) | `… maestro --device R9AR20A7FPJ test --include-tags=regression .maestro/` |
| 3 | The catalog cases of the "low-end Android test phone" and "Samsung One UI" rows of the inventory | PERF, STB, WID-02 to WID-05, EDG-13, BGA-01, EDG-17, and the Android owner cases |
| 4 | The upgrade path over production | Install vc2027 from its AAB (bundletool, signed with the upload key), make data set D, then install the lab build over it (the same key). Run UPG-01 to UPG-04 by their steps. Do not run Maestro on data set D (`clearState`) |
| 5 | Random input (monkey), fixed seeds | `adb shell monkey -p com.qariah.app -s <seed> --throttle 300 --pct-syskeys 0 -v 5000`. On a crash or an ANR, run the same seed again to reproduce it |
| 6 | Charter sessions, 30 min each | "Low memory while playing", "Rotate, RTL and large text", "First launch offline", "Interrupt everything" (a call, an alarm, other audio, a headset) |

A new defect gets an issue with an Evidence block and a catalog case, so that the next run checks it.

## 8. Phases

| Phase | When | Work | Who |
|---|---|---|---|
| 0 | 2026-10-26 (done) | adb access; the multi-device script fixes; the `--lab` build; smoke 4 of 4; first cold-start numbers | Agent |
| 1 | 2026-10-26 (done) | bundletool and the production install; the upgrade path; ready-time baseline; F1 (H1 confirmed, no input ANR); F2 (not reproduced). Not done: the perf script on vc2027 in one splash mode, the regression flows | Agent |
| 2 | The next sprint | The F1 fix; the regression flows; F3 to F6, F8, F9; section 6.2; the upgrade path; the first monkey and charter runs; new catalog cases | Agent; owner for F7 |
| 3 | Every sprint after that | The A10s joins Tier 2 for any change to the boot, the player, memory, native code or the Mushaf (smoke, then the PERF-01 check against the A10s floor). A 2 h soak before each release candidate | Agent |

## 9. Owner items

- **Wi-Fi (optional).** The phone does not need Wi-Fi now: it gets internet over USB. To give it Wi-Fi, give it a 2.4 GHz network with WPA2 that accepts old devices. On your router: allow 802.11 b/g/n (legacy) devices on 2.4 GHz, use WPA2/WPA3 mixed mode (not WPA3 only), and check device blocking or MAC filtering. Many Wi-Fi 6E mesh systems have an "IoT" or "legacy devices" network for this. Not checked: the router model.
- **F7 needs your finger** for about 15 minutes, when the agent prepares the two builds.
- **Production-telemetry runs:** allowed by the owner on 2026-10-26. Each run logs its window in `planning/regression-test-results.md`.

## 10. Tooling changed with this plan

- `scripts/with-device-lock.sh` — takes `ANDROID_SERIAL` when no `--serial` is given; with several devices and no serial it stops and lists them; it never exports `ANDROID_SERIAL=default`.
- `scripts/android-device-smoke.sh` — gives `--serial` to the lock; refuses to guess with several devices; one install log for each device; names the package in the deep-link intent.
- `scripts/perf-measure-android.sh` — takes `ANDROID_SERIAL`; refuses to guess; computes the swipe points from `wm size` (the old fixed points were off-screen on 720 × 1520); reads the cold start from the logcat `Displayed` line when `am start -W` gives up (it does at 10 s on the A10s); waits for the first frame before it reads memory; reads the Android 10 `TOTAL:` line; `TTI_SHOTS` sets the screenshot times; one APK folder for each device.
- `scripts/android-archive.sh --lab` — empty `EXPO_PUBLIC_SENTRY_DSN` and `EXPO_PUBLIC_POSTHOG_API_KEY` after `.env.local` loads, no source-map upload, a `-lab` suffix on the archive name, and `BuildConfig.QARIAH_LAB` (the launch extra `qariah_lab_nonblocking_splash` picks the splash arm). It refuses `--bundle` and `--upload`. Checked: the lab bundle holds neither the Sentry host nor the PostHog key; the normal build holds one of each.

- `.maestro/README.md` and the Agent tools section of the regression test plan — `maestro --device <serial>` in each locked command.

**Still to fix (skill text, not scripts):** `qariah-boot-gate-verify`, `qariah-post-sprint` and `qariah-sprint-execute` show `with-device-lock.sh … -- maestro test` without `--device`, which does not target the locked device. `qariah-triage-remediate` passes `--apk`, which `android-archive.sh` does not accept, and an arm64-only APK.
