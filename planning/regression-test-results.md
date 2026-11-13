# Qariah v2 — Regression Test Results Log

**Running record of every regression run** against [`regression-test-plan.md`](./regression-test-plan.md). Newest entry on top. One entry per build tested.

**How to add an entry:**
1. Install the **release** build under test on the Pixel 3 (`8BNX1CU9Z`); confirm it is *not* debuggable (rule #15).
2. Run `./scripts/perf-measure-android.sh --label <build> --mushaf` for Part B numbers.
3. Walk Part A (functional). Mark each surface **P / F / N-A / NV** (NV = not verified — say why).
4. Copy the **canonical template** below, fill it, and paste it at the top of the **Results log** section.
5. Link any bugs filed and the run's perf report path (`/tmp/qariah-perf/...`).

> **Honesty rule:** never mark a case **P** you didn't actually observe. If a step couldn't be exercised (UI not reachable blind, account not available, etc.) mark it **NV** with the reason. A fabricated pass is worse than an honest gap.

---

## Canonical template

```
### <build> — YYYY-MM-DD — <verdict: SHIP / HOLD>
- Build: 3.1.8 (NNNN)  variant: release  pkg: com.qariah.app(.beta)  SHA: <git rev>
- Device: Pixel 3 8BNX1CU9Z (Android 12)   Tester: <name/agent>   Env: <prod/prelive catalog>
- Perf report: /tmp/qariah-perf/<label>-<stamp>.txt

PART A — Functional
  A1 onboarding / offline ....... P / F / NV   notes:
  A2 listen rows ................ P / F / NV   notes:
  A3 reciter profile (#114) ..... P / F / NV   notes:
  A4 audio ...................... P / F / NV   notes:
  A5 mushaf ..................... P / F / NV   notes:
  A6 downloads .................. P / F / NV   notes:
  A7 notes / reflections ........ P / F / NV   notes:
  A8 settings / data ............ P / F / NV   notes:
  A9 reliability ................ P / F / NV   notes:

PART B — Performance (vs §B1 floor)
  cold start median ......... ____ ms   (floor 5.1–5.5 s; target ≤ 3.5 s)
  TTI first-content frame ... ____ s
  Listen PSS ................ ____ MB   (floor ≤ ~400 MB)
  Mushaf PSS ................ ____ MB   (floor ≤ ~580 MB)
  Listen jank ............... __% janky, p99 __ ms   (≤ ~6% / ≤ ~40 ms)
  Mushaf jank ............... __% janky, p99 __ ms
  APK size .................. ____ MB   ABIs: ____
  Crashes / ANR / OOM ....... ____

GATES: tsc __ eslint __ prettier __ branding __ url-leak __ bootgate(iOS/Android) __

BUGS FILED: <links / TECH_DEBT rows>
VERDICT: SHIP / HOLD — reason:
```

---

## Results log (most recent first)

### 2026-11-11 and 2026-11-12 — ANR floor work: STB-09 (the ANR probe), lab builds of PR #867

- **Builds:** `~/qariah-releases/qariah-3.2.5-4508-54195faa7-lab.apk` (`qariah-main` `54195faa7` + the default-on splash, telemetry off, QF prelive). Both phones.
- **Script:** `scripts/lab/anr-probe.sh` inside `scripts/with-device-lock.sh`: one cold start, a key press each second.
- **Report:** `planning/android-anr-floor-rca-2026-11-11.md`, section 6.

| Case | Device | Run | Window drawn | Longest frame | ANR | Result |
|---|---|---|---|---|---|---|
| STB-09 (c) | Pixel 3 (Android 12) | `--arm=control --load=32 --back-at=2` | 7.98 s | — | 1: "Application does not have a focused window" | PASS (the positive control gives the field ANR) |
| STB-09 (b) | Pixel 3 | `--arm=treatment --load=32 --back-at=2` | 0.66 s | 65 ms | 0 | PASS |
| STB-09 | Pixel 3 | `--arm=control --load=8` and `--load=12` | 3.2 s, 3.4 s | 264 ms, 315 ms | 0 | Below 5 s: this phone needs 32 busy loops for the control ANR |
| STB-09 (a) | Pixel 3 | `--arm=default` | 0.37 s (`mode=treatment`) | 212 ms | 0 | PASS |
| STB-09 (a) | Galaxy A10s (Android 10) | `--arm=default`, 5 runs | 0.81 s to 0.87 s (`mode=treatment`) | 1,570 ms to 1,950 ms | 0 | PASS |
| STB-09 (a) | Galaxy A10s | `--arm=default --clear` (first launch) | 1.49 s (`mode=treatment`) | 531 ms | 0 | PASS |
| STB-09 | Galaxy A10s | `--arm=treatment --load=6` | 1.30 s | 2,218 ms | 0 | PASS |
| STB-09 | Galaxy A10s | `--arm=control`; `--arm=control --load=6` | 7.94 s; 10.89 s | 1,304 ms; 1,918 ms | 0 | The window has no frame for 8 s to 11 s. Android 10 does not report this as an ANR; Android 11 and later do |

**Return from the background (PERF-09, `scripts/lab/return-stall.sh <serial> 1500 <mode>`, audio playing) and the mount pump.** Builds: `qariah-3.2.5-4508-54195faa7-lab.apk` (no pump) and `qariah-3.2.5-4508-b5b486153-lab.apk` (the pump and the return-frame report; PR #867 head for app code), both in `~/qariah-releases/`.

| Case | Device | Build | Run | Result |
|---|---|---|---|---|
| PERF-09, mode `mushaf` (TECH_DEBT #398) | Galaxy A10s | no pump | 25 min, the reader open, Al-Mulk playing | Longest return frame 457 ms. PASS (the limit is 1,500 ms). The script was stopped during the wait; the return was traced by hand at 1,500 s |
| PERF-09, mode `profile` | Galaxy A10s | no pump | 25 min, a reciter profile, a track change about each minute | 1,330 ms. Below the limit, and it grows with the track changes |
| PERF-09, mode `profile` | Galaxy A10s | pump | The same | **669 ms** |
| PERF-09, mode `profile`, 3,600 s | Galaxy A10s | no pump (`54195faa7`) | 60 min, the same flow | 1,771 ms (`animation` 1,158 ms, `traversal` 612 ms) |
| PERF-09, mode `profile`, 3,600 s | Galaxy A10s | pump (`39445da59`) | 60 min, the same flow | 1,815 ms (`animation` 826 ms, `traversal` 987 ms). No gain: the pump is OFF by default from this result |
| Pump proof (`atrace -a com.qariah.app`, 150 s in the background, the profile flow) | Pixel 3 | pump / no pump | Count of `MountItemDispatcher::mountViews` sections on the main thread while paused | 2 / 0 |
| Smoke (Stage 1) | Pixel 3 | pump (`b5b486153`) | `.maestro/flows/smoke/` | 4 of 4 PASS |
| Regression (Stage 2) | Pixel 3 | pump (`5ccd9705c` lab: the pump, no return-frame report) | `maestro test --include-tags=regression --exclude-tags=ios-only,wip .maestro/` | 16 of 16 PASS |
| Smoke (Stage 1) | test iPhone (iOS 27.2) | Release build of `b5b486153`, telemetry off | `scripts/iphone-device-test.sh`, 4 flows | 4 of 4 PASS; logs in `~/claude/.scratch/anr-ios-gate/` |
| Smoke (Stage 1) | Galaxy A10s | pump (`b5b486153`) | `.maestro/flows/smoke/` | 4 of 4 PASS |
| STB-09 (a) | Galaxy A10s | pump (`b5b486153`) | `--arm=default`; `--arm=default --clear` | `mode=treatment`; window at 1.50 s and 1.17 s; longest frame 783 ms and 626 ms; 0 ANR. PASS |
| PERF-10 (a surah playing) | Galaxy A10s | pump (`b5b486153`) | 60 s in the background | 0 frames in 4 s; 33 main-thread ticks in 60 s (31 on 2026-11-07, 21 on 2026-11-08); the audio played on. PASS |
| Smoke (Stage 1) and STB-09 (a), the merged head | Pixel 3 and Galaxy A10s | `qariah-3.2.5-4508-39445da59-lab.apk` (`origin/qariah-main` merged into the PR branch) | `.maestro/flows/smoke/`; `anr-probe.sh --arm=default` | 4 of 4 PASS on each phone; `mode=treatment`; window at 0.29 s (Pixel 3) and 1.66 s (A10s); 0 ANR; crash buffer empty |
| Smoke (Stage 1) and STB-09 (a), the final head for app code | Pixel 3 | `qariah-3.2.5-4533-61d7e5fce-lab.apk` (the review fixes; the pump off by default) | `.maestro/flows/smoke/`; `anr-probe.sh --arm=default` | 4 of 4 PASS; `mode=treatment`; window at 0.29 s; 0 ANR; crash buffer empty. An earlier run of this gate did not count: another session had installed build 4533, so the 4508 APK did not install and the suite ran on that build |

Invalid runs, not counted: the first A10s run (atrace refused a 16,000 kB buffer, so the run lasted 7 s); a set of runs where zsh did not split the options (all ran as `--arm=default`: they are 4 of the 5 default runs above); the first two return runs of 2026-11-11 (the set-up flows failed: the first Qariah of the grid has no surah 93, and a tap on "Al-Mulk" hit the mini player). On 2026-11-12: one Pixel 3 `profile` run (an edit of `return-stall.sh` during the run broke it), and three set-up failures of the profile flow (the sort chip).

### a10s-phase1 — 2026-10-26 — NO VERDICT (device baseline and field-issue experiments, not a release gate)
- Builds: production 3.2.1 (vc2027, `b5b032f9`, from the AAB with bundletool, signed with the upload key); lab 3.2.2 (3632 `78b70538`, 3633 `edacdc50`; `--lab`: telemetry off, QF prelive, `armeabi-v7a`).
- Device: Samsung Galaxy A10s `R9AR20A7FPJ` (Android 10, One UI Core 2.1, 32-bit only, 1.8 GB RAM). Tester: agent. Network: USB tether (gnirehtet); the phone cannot join the home Wi-Fi.
- **Production-telemetry window (rule 4 of the A10s plan):** 2026-10-27T02:19:56Z to 02:44:47Z, `SM-A107F`, vc2027. Discount Sentry and PostHog events from this model in this window.
- Smoke: lab 3632 4/4 PASS. vc2027 3/4: `02-browse-to-play` KNOWN (vc2027 shows "N recitations", the flow expects the `qariah-main` "N surahs · N rewaya" line, TECH_DEBT #306); the surah rows rendered.
- UPG (3.2.1 vc2027 → 3.2.2 lab 3632, same key): P. Last seen version 3.2.1, Continue Listening and the mini player kept.
- PERF-01 (ready = process start → `boot splash dismissed`, 5 runs each): vc2027 treatment 15.6 s (first frame 0.59 s); lab 3633 after the upgrade: control 16.7 s, treatment 17.0 s (first frame 0.76 s). Lab 3632 on a fresh install, onboarded: 14.4 s.
- PERF-04 (Listen, perf script): jank 21–47%, p99 48–57 ms (Pixel 3 floor about 6% and 40 ms).
- F1 splash ANR: a key press, a tap or BACK 2 s into a 16.7 s splash gave 0 ANRs in 13 launches (control 8, treatment 5).
- F1 H1 (start the Mushaf preload after the splash hides; test build, not committed): ready 10.5–10.9 s against 16.7 s. The first tap after the hide then waits about 9 s, until `DigitalKhattDataService Loaded hafs`.
- F2 FGS ANR (vc2027, CPU load): 60 play/pause toggles and 8 play-then-swipe-away cycles: 0 ANRs, 0 crashes. Not reproduced.
- Detail and the follow-up: `planning/samsung-a10s-device-plan.md`, section 3.


### release-1318 — 2026-06-13 — SHIP (expo-audio runBlocking deadlock fix)
- Build: 3.1.8 (1318)  variant: release  pkg: com.qariah.app  SHA: 70d381c
- Devices: **Samsung Galaxy A35 (SM-A356U1) — One UI 7 / Android 15** (full A1–A9) + **Pixel 3 8BNX1CU9Z — Android 12** (boot-gate + audio-fix cross-OS). Both adb-over-WiFi. Tester: Claude (adb-driven). Env: prod QF + prod catalog.
- **App-runtime delta from the regression-passed 1313 (SHA 891bc0e): native expo-audio runBlocking patch (38716f4) + buildFromSource switch (70d381c) + Settings→About build-number label (f4f250d). JS surface otherwise identical to 1313.**
- **Fix verified IN BINARY**: DEX `runOnMain` now branches on `Looper.myLooper()==getMainLooper()` (insns 44 w/ Looper guard) instead of plain `runBlocking` (insns 25). buildFromSource opt-out was required — expo-audio ships as a prebuilt AAR (SDK 53+), so patch-package on source was INERT until the gradle source-build switch; caught by decompiling the APK, not trusting the green build.

PART A — Functional (A35, anonymous pass)
  A1 onboarding ................. P    notes: pm-clear → cold launch 5.34s (incl dex2oat) → Welcome ("Hear the Qur'an in her voice") → POST_NOTIFICATIONS Allow → carousel → Skip → sign-in gate → "Skip for now" → Listen. No crash.
  A1 offline (F-ONB-03) ......... NV   notes: airplane-mode first-launch not exercised; bundleFirstCatalog unchanged since 1267 validation.
  A2 listen rows ................ P    notes: 7-row structure renders w/ photos — Browse by (Reciters/Surahs/Shuffle), Rewaya (Warsh ورش/Qalun قالون/Al-Susi السوسي Arabic glyphs), Country (Algeria/Australia/Cameroon silhouettes), Full Quran (Hajjah Maria Ulfah/Zaynab Talha/Maryam-Spanish), tab bar. No hidden rows wrongly present.
  A2.5 search ................... P    notes: "Maryam" → surah 19 Maryam (Arabic) + reciters (Maryam Amir/Maryam Elgo-Spanish/Mariama Bah/Saima Yaqoob/Hajjah Maria Ulfah/Somaya/Sadie). No crash.
  A3 reciter profile (#114) ..... P    notes: Maryam Amir (single Hafs·Murattal) loaded FULLY — photo, "15 recitations", USA chip, "Hafitha", surah list w/ JUZ groups (Al-Kahf/Maryam/Ya-Sin, Arabic calligraphy). NO infinite skeleton. S24-class single-tab hang ABSENT.
  A4 audio (FIX PATH) ........... P    notes: tap Al-Kahf → media3 PLAYING(3) → tap mini-player PAUSE → PAUSED(2) (it paused) → Listen tab navigates (frames advancing, content renders — UI responsive) → resume → PLAYING(3). **HAPPY PATH ONLY** — no freeze observed across the cycles run, which proves the fix didn't BREAK normal playback; it does NOT prove the intermittent freeze (issue #17) is gone (no deterministic repro existed — see EVIDENCE NOTE).
  A5 mushaf ..................... P    notes: index renders (Surah of the Day Adh-Dhariyat + grid). Al-Baqarah reading page (Page 2·Juz 1·Hafs): ornate سورة البقرة frame + Bismillah + opening ayahs, correct diacritics/۝/RTL, no tofu. Page-turn swipe → Page 3.
  A6 downloads .................. NV   notes: auth-gated; no JS delta in TranslationsContent since 1267/1313 signed-in passes.
  A7 notes / reflections ........ NV   notes: auth-gated; no JS delta since 1267/1313.
  A8 settings / data ............ P (nav) / NV (auth)   notes: Settings renders (Account/Appearance/Quran/Audio&Playback incl. S33 Background Playback row; About/Credits/GitHub/ToS/Privacy/analytics toggle). **About shows "Version 3.1.8 (1318)"** — the new build-number label (f4f250d) renders on-device. Sign-in/restore/export NV (no delta since 1267).
  A9 reliability ................ P    notes: crash-buffer + main-buffer FATAL|ANR|SIGABRT|SIGSEGV scan over whole A35 session → NOTHING. Process stable (no crash-restart).

PART A — Pixel 3 (Android 12 stock — boot-gate + audio-fix cross-OS confirm; NOT full A1–A9, per "test pixel separately")
  boot-gate .................... P    notes: cold launch 6.55s (4 GB device) → Listen renders. Not debuggable (rule #15 satisfied).
  audio (FIX PATH) ............. P    notes: Shuffle → PLAYING(3); full-player pause → PAUSED(2) → resume → PLAYING(3) clean transition; UI responsive during playback (Mushaf nav worked). HAPPY PATH ONLY — no freeze observed, but not a before/after repro (see EVIDENCE NOTE).
  S33.2 battery prompt ......... P    notes: "Keep audio playing in the background / set Battery usage to Unrestricted" (NOT NOW/OPEN SETTINGS) rendered correctly when background/stop cycling tripped the sentinel.
  reliability .................. P    notes: crash buffer clean over session; no crash-restart.

PART B — Performance
  Not separately measured — JS surface identical to the 1313 A35 perf pass + 1267 Pixel-3 floor (cold 4.5s / Listen 384 MB / Mushaf 569 MB, all under floor). The 1318 delta is a native main-thread-reentrancy GUARD (adds a `Looper` check before `runBlocking`) — strictly removes a deadlock, no added hot-path work → no perf regression expected. No OOM/crash on either device.

GATES: tsc P (NODE_OPTIONS=8GB, 0 errors on this tree) · branding/url-leak/eslint/prettier P (1318 adds only patches/*.patch + package.json `expo.autolinking` + about.tsx prop + AudioModule.kt — no new brand/URL strings) · bootgate(Android) P: A35 (One UI 7) full A1–A9 + Pixel 3 (A12) boot+audio · bootgate(iOS) N/A (Android-only expo-audio AAR patch; iOS unaffected)
TEARDOWN: both devices force-stopped (pidof empty), screens off.
BUGS FILED: none.

EVIDENCE NOTE (honesty — what's proven vs not):
- PROVEN: (1) the runBlocking-from-main deadlock path (expo/expo#37712) is structurally removed — all 30+ `runOnMain` sites now guard on `Looper.myLooper()==getMainLooper()`, verified present in the 1318 DEX (insns 44 w/ Looper branch); (2) normal play/pause/resume still works on both devices (fix did not regress the happy path); (3) the bug it removes was real + present in our prior shipped builds.
- NOT PROVEN: that the tester's freeze is gone. We had NO deterministic repro — her freeze was intermittent and never reproduced in-house. A handful of happy-path play/pause cycles cannot demonstrate the absence of an intermittent race. Also unconfirmed that the runBlocking deadlock is *definitively* her freeze (strong symptom match, but field ANRs were on other OEMs and the field signature — main idle / no ANR — doesn't cleanly match a main-thread block). This is fix-by-root-cause-analysis, not fix-confirmed-by-before/after-repro.
- REAL CONFIRMATION GATE: the tester verifying on her own device (task #36). A forced before/after repro (audio-focus churn on 1313 vs 1318) is the only in-house way to upgrade the evidence — and may not fire (it's a race).

VERDICT: SHIP TO INTERNAL (not a clean bill on the freeze) — the known deadlock is structurally removed + binary-verified, the full A1–A9 happy path passes on the A35 (A6/A7/A8-auth NV — no JS delta since the 2026-06-05 1267 pass), Pixel-3 boot+playback pass, and the new Settings→About build-number renders. Shipping to Play internal lets the tester's OnePlus/Redmi auto-update and provide the actual confirmation. Do NOT upstream or promote-to-prod until she confirms (user instruction).

### release-1313 — 2026-06-13 — SHIP
- Build: 3.1.8 (1313)  variant: release  pkg: com.qariah.app  SHA: 891bc0e
- Device: **Samsung Galaxy A35 (SM-A356U1) RFCX503P3JP — One UI 7 / Android 15** (NOT the Pixel-3 floor — see perf caveat)   Tester: Claude (adb-driven)   Env: **prod QF + prod catalog**
- App-runtime delta from the soaking public beta 1309 (bd9aa1b): essentially just the report-only `app_memory` instrumentation (891bc0e) + manifest/docs/script commits — functionally near-identical to 1309.

PART A — Functional (anonymous pass)
  A1 onboarding ................. P    notes: fresh-install (uninstall→install) cold launch → Welcome screen + POST_NOTIFICATIONS prompt (Allow) → onboarding carousel (Qariah logo glyph intact) → "Sign in to sync" (Skip for now) → Listen. am start -W first launch 5.4s (incl. dex2oat). No crash.
  A1 offline (F-ONB-03) ......... NV   notes: airplane-mode first-launch not exercised this pass (validated 2026-06-05 on 1267; bundleFirstCatalog unchanged).
  A2 listen rows ................ P    notes: All 7-row structure renders w/ photos — Browse by (Reciters/Surahs/Shuffle) grid, Browse by Rewaya (Warsh/Qalun/Al-Susi, Arabic glyphs), Browse by Country (Algeria/Australia/Cameroon silhouettes), Full Quran (Zaynab Talha/Hajjah Maria Ulfah/Maryam-translation), Newly Added (Elizaveta/Hayrunnisa), Honored (Ruwaida/Sondos/Iman Saeed), Paradise (Layla/Zahiyya/Sakina). Trending This Week scrolled-past / likely empty on fresh install (no play data). No hidden rows wrongly present.
  A2.5 search ................... P    notes: "Maryam" → surah 19 Maryam (Arabic glyph) + reciters (Maryam Amir/Maryam Elgo-Spanish/Mariama Bah/Saima Yaqoob) w/ photos. No crash.
  A3 reciter profile (#114) ..... P    notes: Iman Saeed (single-rewayah Hafs) loaded FULLY at ~3s — photo, "5 recitations", Canada chip, bio "Quran Student, Down syndrome", Hafs·Murattal single tab, surah list (Al-Fatihah/Al-Baqarah·ayah 255/Al-Ikhlas w/ Arabic calligraphy). NO infinite skeleton. The S24-class single-tab hang is ABSENT on One UI 7.
  A4 audio ...................... P    notes: Tap Al-Fatihah → mini-player (Iman Saeed) → media_session PLAYING(3) pos advancing, audio focus held (CONTENT_TYPE_MUSIC). **F-AUD-04/06 background playback PASS**: HOME→30s backgrounded → still PLAYING, **pid unchanged** (process survived), media notification present (expo_audio_channel, NO_CLEAR|FOREGROUND_SERVICE), AudioControlsService isForeground=true type MEDIA_PLAYBACK. Auto-advance Al-Fatihah→…→An-Nas worked. (OEM battery-restriction kill = manually-induced variant, covered by S33.2 fix + prompt; happy-path confirmed.)
  A5 mushaf ..................... P    notes: Surah index grid renders (Surah of the Day Adh-Dhariyat + Al-Fatihah…Al-An'am w/ Arabic calligraphy). Al-Baqarah reading page (Page 2·Juz 1·Hafs): ornate سورة البقرة frame + Bismillah + full opening ayahs, correct diacritics + ۝ ayah ornaments + RTL, no tofu/blank. Page-turn swipe → Al-Fatihah (Page 1) renders fully. Incidental: in-Mushaf Playback-range settings sheet (verse range + reciter + speed + repeat) renders.
  A6 downloads .................. NV   notes: auth/interaction-gated; validated 2026-06-05 on 1267 signed-in pass; no code delta in TranslationsContent download paths in the 1309→1313 range.
  A7 notes / reflections ........ NV   notes: auth-gated; validated 2026-06-05 on 1267 signed-in pass; no code delta in notes/reflections paths in range.
  A8 settings / data ............ P (nav) / NV (auth)   notes: Settings tab renders (ACCOUNT "Sign in to Qariah" / "Restore your favorites" / "Write a Review" rows). Sign-in/V1-restore/export/import NV this pass (flaky-but-driveable QF OAuth, validated 2026-06-05 on 1267).
  A9 reliability ................ P    notes: crash-buffer + main-buffer FATAL|ANR|SIGABRT|SIGSEGV scan for com.qariah.app over the WHOLE session → NOTHING. Process survived (pid stable, no crash-restart).

PART B — Performance (A35 — NOT the Pixel-3 floor; informational only, crash/OOM check)
  cold start ................ ~3.5 s median (am start -W: 3527/3534/3406 ms, post-install warm) — faster than Pixel-3 floor, expected on A15-class
  PSS ...................... TOTAL PSS 466 MB / RSS 584 MB (Native 131 / Graphics 69 MB) — no OOM; under Pixel-3 reading-page floor; NOT comparable to Pixel-3 Listen baseline (different device)
  Crashes / ANR / OOM ...... ZERO
  NOTE: gated Pixel-3 perf comparison NOT run (Pixel 3 not on adb this session). A35 perf is a no-OOM/no-crash check, not a floor verdict.

GATES: tsc P (NODE_OPTIONS=8GB, 0 errors) · branding/url-leak/eslint/prettier — (run at S34 close on same tree) · bootgate(Android) P: A35 release 1313 — Listen+reciter-profile#114+Mushaf-page+page-turn all verified · bootgate(iOS) — TestFlight 1313 (this publish)
TEARDOWN: audio force-stopped (pidof empty) · screen off
BUGS FILED: none.
VERDICT: SHIP — every functional surface driven (A1/A2/A2.5/A3/A4 incl. background-audio/A5/A9) PASSES on the A35 (One UI 7), the #114 reciter-profile regression is absent, background playback survives, zero crashes. App-runtime delta from the soaking 1309 beta is just the report-only app_memory instrumentation. Auth-gated A6/A7/A8-sign-in + offline are NV (no code delta since the 2026-06-05 1267 signed-in pass). Perf is a no-OOM check only (A35 ≠ Pixel-3 floor).

### qa-3.1.8 — 2026-06-05 — SHIP (with one perf note)
- Build: 3.1.8 (1267)  variant: release  pkg: com.qariah.app  SHA: 8ca07a4
- Device: Pixel 3 8BNX1CU9Z (Android 12)   Tester: QA agent (automated)   Env: live/prelive catalog (online), bundled fallback verified offline
- Perf report: /tmp/qariah-perf/qa-3.1.8-20260605-063307.txt
- Debuggable check: `run-as` → "package not debuggable" ✓ (rule #15 satisfied — perf numbers valid)
- NOTE: installed build is **1267**, higher than the CLAUDE.md public-beta 1259 — a newer release APK is on the device.

PART A — Functional
  A1 onboarding / offline ....... P    notes: pm-clear→cold launch: sage splash @2s → "Welcome to Qariah" onboarding @~6s, past splash, no crash. Offline (wifi+data off, "Active default network: none"): pm-clear→launch→onboarding shows "No internet connection" toast but stays usable; Listen tab renders BUNDLED catalog (Rewaya/Country counts identical to online — Warsh 21, Qalun 5, Al-Susi 2). Connectivity re-enabled after; live catalog renders, no UI flap.
  A2 listen rows ................ P    notes: All 7 Qariah rows render with cards/photos — Browse by Rewaya (Arabic glyphs), Country (silhouettes), Full Quran (Arabic + Spanish-translation reciters split), Trending This Week, Newly Added, Honored (Iman Saeed/Bara'a Mahfouz/Ruwaida Shabaan), Paradise (Anwar Mansour/Wadouda AlMania/Munira Abduh). No intentionally-hidden rows wrongly present.
  A3 reciter profile (#114) ..... P    notes: Iman Saeed profile (Honored) loaded FULLY at ~1s AND stable at ~3s — name, "5 recitations", country chip (Canada), bio ("Quran Student, Down syndrome"), Hafs·Murattal tab, surah list (Al-Fatihah/Al-Baqarah w/ ayah 255). NO infinite skeleton / hang. The S24-class regression is NOT present.
  A4 audio ...................... P    notes: Tapped Al-Fatihah → mini-player appeared with reciter name "Iman Saeed". media_session state=3 (PLAYING). HOME→20s background: media_session still active=true (same pid), state=3 PLAYING speed=1.0, MediaStyle notification present (channel=expo_audio_channel, category=transport), AudioControlsService isForeground=true. Background playback SURVIVED on Pixel 3 (S24.1 POST_NOTIFICATIONS fix validated). Auto-advanced Al-Fatihah→Al-Baqarah while backgrounded.
  A5 mushaf ..................... P    notes: Al-Fatihah reading page rendered full Arabic text + ornate surah header, no missing glyphs ("Page 1·Juz 1·Hafs"). Swipe advanced to "Al-Baqarah Page 2" with correct opening ayahs — page turn works, no blank page.
  A6 downloads .................. P (F-DL-03 NV)   notes: Signed-in pass 2026-06-05 (omar@qariah.org). F-DL-01 PASS — started A.J.Arberry + Daryabadi translation DLs (0%→complete), each moved to AVAILABLE w/ remove(⊖); also large Al-Tabari tafseer DL ran 0%→21%. F-DL-02 PASS — concurrent guard fires: tapping a 2nd download while one is in progress shows the Android AlertDialog "Download in progress / Please wait until the current download completes before starting another." and starts NO duplicate (caught it cleanly with the slow Al-Tabari DL providing a wide window; SCREENSHOTTED). F-DL-04 PASS — remove(⊖) → "Delete Translation / Remove 'A.J.Arberry'?" confirm → DELETE → item leaves AVAILABLE, returns to downloadable list. F-DL-03 NV (needs clean re-test — run's cross-axis claim contradicts the code): `TranslationsContent.tsx:203` guards translations on `downloadingId` only and `:259` guards tafseer on `tafseerDownloadingId` only (separate stores + separate DBs), so cross-axis is NOT blocked by code. This run had multiple *translations* in flight (Arberry+Daryabadi) when it tested, so the observed "Download in progress" alert was almost certainly a SAME-axis block, mislabeled cross-axis. Re-test cleanly: download ONLY a tafseer, then start a translation → expected ALLOWED (and vice-versa). [Corrected post-run against source — plan F-DL-03 expectation stands.]
  A7 notes / reflections ........ P    notes: Signed in (omar@qariah.org) — full path exercised. F-NOTE-01 PASS — long-press Al-Baqarah 2:5 → "Add Personal Note" → typed "QAregressionnote2026" → Save → re-long-press shows Edit/Remove (note created) AND it appears in Collection→Personal Notes (header "20 notes"; SCREENSHOTTED). F-NOTE-03 PASS — edited the pre-existing 1:2 note "Alhamdulilah"→"AlhamdulilahQAedit" via Edit Personal Note→Update Note; Personal Notes count stayed at 20 (NO new note = no duplicate) and edited body persists in Collection. F-NOTE-04 PASS — Remove Personal Note on 2:5 → re-long-press shows "Add Personal Note" (note gone). F-NOTE-05 PASS — verse-actions → "Community Reflections" opens popup showing "10 REFLECTIONS" with real QuranReflect community cards for 1:2 (could not scroll to the footer "View all" link — the first long Arabic card absorbs the scroll gesture; list itself confirmed). F-NOTE-02 PARTIAL/PASS-path — "Publish Reflection" composer opens for 1:2 (verse text + "Write your note here…" + "Publishing to QuranReflect — visible on QF community surfaces under your name" hint + Publish button enables on text entry); deliberately did NOT fire the actual publish to avoid writing test content to the live public QuranReflect feed → composer/path verified, live-publish not exercised by choice. NOTE: this QA account already carried 20 synced personal notes incl. two on 1:2 (pre-existing duplicate-ayah data, not caused by my edit).
  A8 settings / data ............ P (F-SET-05 NV)   notes: Signed-in pass 2026-06-05. F-SET-02 PASS — QF OAuth IS driveable: Sign in→Chrome Custom Tab→prelive-oauth2.quran.foundation consent (account already web-authed as "Salam Omar / omar@qariah.org", full scopes) → tap ALLOW → redirect com.qariah.app:/quranoauth2redirect?code=…&scope=<full>&state=<valid> → Settings ACCOUNT shows "Signed in / omar@qariah.org". ⚠ UX nit: the in-app "Sign in to Qariah" sub-screen does NOT auto-pop after token exchange — it looks like sign-in failed until you back out, but the session IS live (took 3 ALLOW attempts to realize this; redirect+token-exchange actually succeeded the 2nd time). F-SET-03 PASS — "Re-check Qariah v1 account" surfaced the V1RestoreModal ("Found your Qariah history — 2 reciter favorites + 2 recitation favorites… Restore them now?", Restore/Skip) with NO GestureHandlerRootView crash (Sprint-17 class absent); tapped Restore → Collection Reciters 0→2 items, Loved 0→2 items (merge confirmed). F-SET-04 PASS — Your Data→Export my data → Android share sheet w/ "qariah-export-2026-06-05.json" (Quick Share/Drive/Gmail). F-SET-06 PASS — Sign out → confirm modal "Sign out of Qariah?" with Sign out + Cancel visible/unobstructed → Sign out → ACCOUNT reverts to "Sign in to Qariah" AND local data intact (Reciters 2 / Loved 2 / Personal Notes 20 all survive). F-SET-05 NV — Import opens the system DocumentsUI (SAF) picker correctly, but I could not complete a real import round-trip: the export is shared from app-private cache (not saved to a browsable path) and no valid Qariah export JSON was reachable in the picker; pushing a hand-crafted JSON would risk schema-validation failure (testing the error path, not the merge path). Import entry-point verified; merge not exercised.
  A9 reliability ................ P    notes: After full session (incl offline tests + background playback), `logcat`/`logcat -b crash` grep for FATAL|ANR|AndroidRuntime on com.qariah.app → NOTHING. App process survived entire session without crash-restart. No new ANR traces (only 2 stale ones from 2026-05-20).

PART B — Performance (vs §B1 floor)
  cold start median ......... 4509 ms   (am start -W -S TotalTime; runs 4496/4498/4508/4515/4859; WaitTime ~4515ms) — UNDER baseline 5.08–5.47 s floor; target ≤3.5 s NOT met but NO regression
  TTI first-content frame ... ~4 s   (2s frame = sage splash; 4s frame = Listen content mid-fade-in; 6s = fully settled)
  Listen PSS ................ 384 MB   (TOTAL PSS 393603 KB; Native 71.2 / Graphics 72.3 MB) — at baseline ~378 MB, UNDER ≤400 MB floor ✓
  Mushaf PSS ................ 569 MB   (TOTAL PSS 582772 KB; Native 152.0 / Graphics 153.5 MB, Al-Fatihah resting) — at baseline ~550 MB, UNDER ≤580 MB floor ✓
  Listen jank ............... 3.87% janky, p99 61 ms   (155 frames, 6 janky; 50th 18ms/90th 27ms/95th 32ms) — janky% within ≤6% floor; p99 61ms exceeds ~40ms floor (1 frame @61ms + 1 @77ms outliers) — SOFT MISS
  Mushaf jank ............... not measured   (harness --mushaf skipped — non-interactive shell; page-turn smoothness eyeballed OK but no gfxinfo capture)
  APK size .................. 224 MB   ABIs: arm64-v8a, armeabi-v7a   (R8 OFF, dex 40.9MB; mp3 57.1 / native 59.5 / jsbundle 46.4 / fonts 23.7 MB) — UNDER 294 MB baseline ✓
  Crashes / ANR / OOM ....... ZERO

GATES: tsc — (not run this session)  eslint —  prettier —  branding —  url-leak —  bootgate(iOS —/Android P: Listen+Mushaf page+reciter profile all verified on Pixel 3 release)

BUGS FILED: none. (One soft perf observation: Listen-scroll p99 = 61 ms vs the ~40 ms floor — single-frame outliers on a 4 GB device, janky% still healthy at 3.87%. Not a functional bug; flag for the next perf diff.)
VERDICT: SHIP — every functional row I could verify blind passed (A1–A5, A9), the #114 reciter-profile regression is absent, background audio survives on the Pixel 3, and all measured perf numbers are at/under the §B1 floors except a marginal Listen-scroll p99 outlier (janky% within budget). A6/A7/A8 are NV (need an authenticated QF account / interactive download UI), so a signed-in pass is still owed before a prod gate that depends on sync/notes/downloads.

Signed-in pass (2026-06-05): omar@qariah.org on this same 1267 release build — A6 P (F-DL-01/02/04 pass incl. concurrent-guard "Download in progress" alert; F-DL-03 NV — code is per-axis independent, run's cross-axis claim was a same-axis artifact; needs clean re-test), A7 P (F-NOTE-01/03/04/05 pass, no edit-duplicate; F-NOTE-02 composer/path verified but live publish intentionally skipped), A8 P (F-SET-02 sign-in/F-SET-03 V1-restore-merge 2+2/F-SET-04 export-share-sheet/F-SET-06 sign-out-confirm+data-intact all pass; F-SET-05 import NV — SAF picker opens but no reachable export JSON to select). QF OAuth web flow IS driveable via ALLOW; the in-app sign-in sub-screen just doesn't auto-pop post-redirect (session lands anyway). No crash all session. Auth-gated surface now verified enough to gate prod. Device left signed out.
