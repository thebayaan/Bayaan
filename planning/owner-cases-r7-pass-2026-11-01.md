# R7 pass of the owner cases, 2026-11-01

## Answers first

1. **Status: PARTIAL.** The pass decided all 91 cases. A person now runs 5 of them, and 3 CAR cases wait for owner decisions. 37 cases did not run, and 36 agent cases have no full result yet.
2. **What Omar must do:**
   - Create the QF test accounts, and put a store account on each test phone (you already plan this; not checked today). 25 cases wait for them.
   - Decide EDG-20: an agent proves a driver for iPad Simulator window drags, or a physical iPad comes. Today no person can run it, because no physical iPad exists.
   - Decide AUTH-05 and AUTH-10: a second QF test account (AUTH-05), and a v1 file for the test email in R2 (AUTH-10). With both, the list loses 2 cases.
   - Run AUTH-05, AUTH-10, BGA-04 and PLY-12 from "The residual list" for a production candidate, about 21 min. BGA-04 and PLY-12 are the only two that a person always keeps.
   - **Answered 2026-11-01, the same day:** the test accounts come on the weekend of 2026-11-07. EDG-20 runs on an iPad Simulator, so an agent proves the driver. AUTH-10 is not needed: no v1 file, and the case does not run. Device settings change only before the weekly production release (catalog rule R8). The person list is now AUTH-05 (until a second QF test account exists), BGA-04 and PLY-12, about 16 min.
3. **Where each thing is:**
   - The catalog: `docs/operations/regression-test-plan.md` (the Who column, the Legend, rule R7, the QP intro).
   - This file: `planning/owner-cases-r7-pass-2026-11-01.md`.
   - The evidence: `~/claude/.scratch/r7-pass/` (`ios/`, `android/`, `a10s/soak.log`). `~/claude/.scratch/r7-pass/decide.py` holds the decisions as data.

## Counts

| Item | Count |
|---|---|
| Cases in the pass: 45 `owner`, 37 `both`, 9 split | 91 |
| New: `agent`, with no account needed | 47 |
| New: `agent (needs the QF test account)` or `agent (needs the store account)` | 25 |
| New: `agent (not yet run: …)` | 11 |
| New: a person keeps the case or a part of it | 5 |
| New: a CAR case that waits for an owner decision | 3 |
| PASS today (every check that ran passed; STB-01 ran on the Mac) | 18 |
| PART today (a part ran, or a step did not pass) | 25 |
| PASS earlier (an agent passed it on an earlier date) | 11 |
| Not run | 37 |

## Conditions of the run

- Builds: Pixel 3: 3.2.3 vc3763 (QF production). Galaxy A10s: 3.2.2 vc3786. Test iPhone: the local Release build of `prod-323` (Info.plist says 3.2.2 (3367), no telemetry).
- No native build, no sign-in, no password, no store or R2 or GitHub write.
- Other agents shared the Pixel 3 and the A10s. The Pixel 3 was free only from 19:12. I stopped the A10s soak at 35 min, because another agent waited for the phone.
- I changed these on the test phones. I set the Pixel 3 values back: airplane mode, night mode, font scale, Battery Saver, simulated battery, the analytics switch. The A10s: simulated battery and forced Doze, set back.
- These stay on the test iPhone: notifications allowed, one favorite, 13 downloads, the Qariah control in Control Center, Safari tabs, and maybe a Default Qariah. The Pixel 3 has one extra Chrome tab. I discarded the Gmail draft. I sent nothing.

## Findings that look like app defects

Impact first. None of them was a crash. I did not fix any of them, and I did not file them.

| Case | Device | Impact | What I saw |
|---|---|---|---|
| VRS-04 | iPhone (the local `prod-323` build) and Pixel 3 (3763) | A user who copies or shares a verse with a footnote gets raw HTML in the text. | Copy gives `… Allāh<sup foot_note="226407">1</sup> -  Quran 2:2`. Share as Text gives the same text. On the Pixel 3, verse 2:1 gives `<sup foot_note="226406">1</sup>`. |
| VRS-04 | iPhone | The share sheet shows the old brand name to a user who shares an image. | The title of the Share as Image sheet is "bayaan-share" ("PNG Image · 99 KB"). `components/share/captureShareCard.ts:15` sets the file name. |
| WID-09 | iPhone | "Play Surah" in the Shortcuts app does nothing. It can be a driver fault: I did not prove the tap ran the shortcut. | 4 tries (by text, by point, by icon id), and the track did not change. "Pause" and "Resume" work in the same list. `services/widgets/contentCommands.ts:80` returns with no message when no default reciter exists. The last try followed a tap on Default Qariah, but the row did not show the name, so I do not know that the default was set. |
| LNK-02 area | iPhone | A reciter link to a surah that her first rewayah lacks gives a dead player with no message. | `qariah://reciter/saima-yaqoob/1` (Al-Fatihah is only in her Bazzi rewayah): the player shows "0:00 of 2:22:04" (the old track length), and Play does nothing. A tap on a surah row plays. |
| WID-06 | iPhone | I did not see the Qariah Live Activity that the case expects. It can be this local build. | The Dynamic Island and the lock screen show the system Now Playing views. A tap on the lock-screen card only shrinks it, and does not open the app. |
| BGA-05 | iPhone | The result differs from the pass text. | After a timer ring, the audio continued by itself when the timer stopped; the pass text expects a tap on play. The 1.5× speed stayed. |

Two pass texts look old. They are not defects. LNK-01: `https://qariah.org/reciter/zaynab-talha` opened the app on the iPhone, not the browser, so the `.well-known` files look live (#516). QP-06, the device inventory and "Agent tools" still say that iOS blanks every lock-screen screenshot; rule R7 now corrects this. I did not edit those parts, by your instruction.

The "Owner time estimate" paragraph and step 5 of "Choose the cases for a change" also still use the old words. They are outside the parts that this pass may edit.

## Every case

| ID | Pri | Old Who | New Who | Result | Evidence |
|---|---|---|---|---|---|
| QP-00 | P0 | owner | agent | PASS earlier | Pixel 3, 2026-10-26: an agent made data set D on vc2027 and read the counts (`sprint-51/ed-guide/android/a1-*`). Not run again today. |
| QP-01 | P0 | both | agent | PASS earlier | Pixel 3, 2026-10-26: install over vc2027 (UPG-01). Test iPhone, 2026-11-01: smoke 4/4 on the 3772 candidate (CLAUDE.md). Not run again today. |
| QP-02 | P0 | owner | agent | PASS earlier | Pixel 3, 2026-10-26: the Collection counts after the upgrade (`a1-44`). Not run again today. |
| QP-03 | P0 | both | agent | PASS earlier | Test iPhone, 2026-11-01: smoke 4/4 on the 3772 candidate (CLAUDE.md). Today only the rows and tabs that other steps crossed. |
| QP-04 | P0 | both | agent | PART today | iPhone and Pixel 3 today: the Zaynab Talha profile shows "114 surahs · 1 rewayah", JUZ dividers and rows. Saima Yaqoob also opens. Smoke flow `02-browse-to-play` passed on 2026-11-01. |
| QP-05 | P0 | both | agent | PART today | iPhone today: tap, Pause and Play; the mini player names the surah and the reciter; no ✕. Pixel 3 today: state 3 in `dumpsys media_session`. Case PASS on the test iPhone on 2026-10-22. |
| QP-09 | P0 | both | agent | PART today | iPhone today: the page shows Arabic text; "Bookmark" gives the teal tint; Collection → Bookmarks lists the verse. The 5-page swipe did not run on the iPhone; 10 swipes ran on the Pixel 3. |
| QP-11 | P0 | owner | agent (needs the QF test account) | not run | Not run: no test account yet, and this pass signs in with no account. Pixel 3 today: the sign-in button opens the QF page in a Custom Tab, so the driver reaches the page. |
| UPG-01 | P0 | both | agent (Android), agent (iOS: needs the store account) | PASS earlier | Android: PASS on the Pixel 3 on 2026-10-26, from vc2027, with local APKs of one signer (rule R5). iOS: not run: the RC upgrade starts from the App Store build. |
| UPG-02 | P0 | both | agent (Android), agent (iOS: needs the store account) | not run | Not run today. Android: the same data set as UPG-01, and the bookmark tint reads from a screenshot. iOS: starts from the App Store build. |
| UPG-03 | P1 | both | agent (Android), agent (iOS: needs the store account) | not run | Not run. It applies only to an upgrade from a build before `mushaf-settings` v18. iOS starts from the App Store build. |
| UPG-04 | P0 | both | agent (Android), agent (iOS: needs the store account) | PASS earlier | Android: the restore probe on the Pixel 3 on 2026-10-26 (`a1-58`). Pixel 3 today: a cold start restored the reader at its page and kept the track, and Back showed the mini player. iOS with data set D: not run: it starts from the App Store build. |
| UPG-05 | P0 | owner | agent (needs the QF test account) | not run | Not run: no test account yet. The second check (a reinstall, or a second device) needs no person: two test devices are attached. |
| UPG-06 | P0 | both | agent | PART today | Pixel 3 today: the intro card, "Get started", "Skip for now", then Listen. The notification dialog did not show, because this phone already had the permission. Smoke runs cover the iPhone. |
| PLY-01 | P0 | both | agent | PART today | iPhone today (iOS 27 `MiniPlayer`): Pause and Play follow the taps, no ✕, no "Still loading…". Simulators cover `FloatingPlayer` on iOS 18. Not 3 timed cycles. |
| PLY-04 | P0 | agent (iOS), owner (Android) | agent | PASS today | Pixel 3, 3763, today: pause, force-stop, tap Play as soon as the button shows: state 3, `TotalTime` 6056 ms. iOS: QP-07 script, PASS on 2026-10-22. |
| PLY-08 | P1 | owner | agent | PASS today | iPhone and Pixel 3 today: with Zaynab Talha the box moves (2:10 → 2:12, 2:7 → 2:8) in screenshots while the time moves. Saima Yaqoob: no box, "Follow Along" is dim, audio plays. |
| PLY-12 | P2 | agent (Android), owner (Android and iOS) | agent (Android), owner (a human ear) | not run | Not run. A stutter at the start and a gap at a track change are sounds. `dumpsys` reads the state, not the sound. The agent part (audio onset) is the boot-gate step. |
| BGA-02 | P0 | agent, owner (the iOS lock-screen artwork) | agent | PASS today | iPhone today: the lock-screen card shows the artwork, the surah and the reciter. Coordinate taps pause and play it, and +10 moves the time. `/wda/locked` is true in each screenshot. Pixel 3: `dumpsys`, PASS on 2026-10-26. |
| BGA-04 | P1 | owner | owner (a physical accessory) | not run | Not run: no headset is attached. A pull of a plug has no driver. Only the headset button has a key event (`KEYCODE_HEADSETHOOK`). |
| BGA-05 | P1 | owner | agent | PART today | iPhone today: a timer set through Siri text paused the audio at 1:13, and the button showed Play. After the stop, the audio continued by itself at 1.5×. A Siri text request did not pause it (no speech). A phone call did not run: this phone has no SIM. Android: my timer intent did not pause; the emulator `adb emu gsm call` did not run. |
| BGA-06 | P1 | owner | agent | PASS today | iPhone today: Safari audio stops Qariah (button Play), and Qariah Play stops Safari (Safari button Play). Pixel 3 today: the same with Chrome, read from the `dumpsys audio` focus stack and `dumpsys media_session`. |
| MSH-01 | P0 | both | agent | PART today | Flows `03-mushaf-open` and `mushaf-open-reader` pass on the test iPhone (2026-10-22). Pixel 3 today: 10 swipes from page 2 to page 12 with labels. Not 10 forward and 10 back. |
| MSH-02 | P0 | both | agent | PART today | iPhone today: Mushaf + Horizontal and Mushaf + Vertical. Pixel 3 today: List + Horizontal. The other modes did not run. |
| MSH-04 | P0 | both | agent | PART today | iPhone today: Warsh with tinted words, "Show Differences" on, the "Color legend" row, the IndoPak help text, and Hafs back. Page 50 did not run. |
| MSH-05 | P1 | owner | agent | PASS today | iPhone today: the sheet names 1:7, Collection shows "1:7, Warsh", the link in dark mode is exactly `https://qariah.org/quran/1/7?rewayah=warsh&word=5`, and Play from Here starts with the highlight. The light-mode link did not run. |
| MSH-08 | P1 | owner | agent | PASS today | iPhone today: the highlight moves 1:4 → 1:5 → 1:6. With Repeat, the highlight stays on 1:2 for 18 s (the audio was not heard). "Select Qariah" lists Zaynab Talha only. |
| ROT-01 | P0 | both | agent | PASS earlier | iPhone: QP-10 method, PASS on 2026-10-21 (`scripts/iphone.sh record`). The stream gives about 25 fps, not 60. Not run again today. |
| ROT-03 | P1 | both | agent | PASS today | iPhone today: 20 turns in 6 s with taps between them; the page is 50 after the turns; the process is alive; no crash log. Step 1 is the same loop. |
| ROT-04 | P0 | both | agent (iPad simulator) | PASS earlier | iPad Pro 11-inch simulator, Sprint 46. No physical iPad exists (device inventory), so no person can run it on hardware either. |
| ROT-05 | P1 | both | agent | PASS earlier | Pixel 3, PASS on 2026-10-26 (`a4-*`). Not run again today. |
| AUTH-01 | P0 | owner | agent (needs the QF test account) | not run | Not run: no test account yet. |
| AUTH-02 | P0 | owner | agent (needs the QF test account) | not run | Not run: no test account yet. |
| AUTH-03 | P0 | owner | agent (needs the QF test account) | not run | Not run: no test account yet. |
| AUTH-04 | P0 | owner | agent (needs the QF test account) | not run | Not run: no test account yet. On the RC, the agent makes the 51 notes on the test account. |
| AUTH-05 | P0 | owner | owner (a second real account) | not run | Not run. It needs accounts A and B, and the owner gives one test account for each environment. It becomes an agent case if a second test account comes. |
| AUTH-06 | P1 | owner | agent (needs the QF test account) | not run | Not run: no test account yet. One account on two devices: the Pixel 3 and the test iPhone are both attached. |
| AUTH-07 | P1 | owner | agent (needs the QF test account) | not run | Not run. It posts to the public QuranReflect on the RC, so the test account must be one that may post. |
| AUTH-08 | P1 | owner | agent (needs the QF test account) | not run | Not run: no test account yet. The "wait 1 h" form needs no clock change. |
| AUTH-09 | P1 | owner | agent (needs the QF test account) | not run | Not run: no test account yet. |
| AUTH-10 | P1 | owner | owner (a second real account) | not run | Not run. The restore keys on the hash of an email that has v1 data, and a new test account has none. It becomes an agent case if the owner adds a v1 file for the test email (a write to R2). |
| AUTH-11 | P2 | owner | agent (needs the QF test account) | not run | Not run: "Your data" shows only when signed in. |
| AUTH-12 | P1 | owner | agent (needs the QF test account) | PASS earlier | Step 1: PASS on the Pixel 3 on 2026-10-26; today the cancel returned to the sign-in screen again. Step 2 needs the account. |
| VRS-01 | P0 | both | agent (needs the QF test account) | PART today | iPhone today, signed out: all the rows, "Similar Verses" on 2:2, no "Highlight" and no "Word by Word". Pixel 3 today: the same plus "Shared Phrases". The signed-in state needs the account. |
| VRS-02 | P0 | both | agent | PASS today | iPhone today: the tint, the list item, the tap opens the reader at the verse, "Remove Bookmark" removes both. |
| VRS-03 | P1 | owner | agent | PASS today | iPhone today: add, then Collection shows the text, edit ("r7 test note edited"), remove. |
| VRS-04 | P1 | owner | agent | PART today | iPhone today: Copy, Share as Text and Share as Link, read by a paste into the reader search field; Share as Image opens the sheet. Pixel 3 today: Copy. The driver can do it all. The text has a defect (see the findings). |
| VRS-05 | P2 | both | agent (not yet run: the time limit of the pass) | not run | Not run. The rows show in the sheet. The drag-select needs a long-press swipe, and I did not try it. |
| RFL-02 | P1 | owner | agent | PASS today | Pixel 3, 3763 (QF production), today: cards under the Arabic line, "View 9 more on QuranReflect" opens Chrome, OFF hides every card. |
| RFL-03 | P1 | owner | agent | PART today | Pixel 3, 3763, today: the popup lists reflections (2:5, 35:45, 36:1), and offline it does not crash. No verse with no reflections came up in 3 tries, so "No reflections yet" did not show. |
| LST-02 | P1 | both | agent | PASS today | Pixel 3 today: Qariahs, Surahs, and Shuffle plays in 5 s (state 3). The toast was not read. iPhone: Qariahs only. |
| RCP-03 | P1 | both | agent | PASS today | iPhone today: the Favorite value goes to 1, the star is gold, and Collection shows "Qariahs, 1 item" after a force-quit. |
| DLD-01 | P0 | agent (Android), owner (iOS) | agent | PASS today | iPhone today: "Downloaded" in the surah options, Collection → Downloads lists An-Nas; in airplane mode (Control Center) it plays and skips +15 s. |
| LNK-01 | P1 | owner | agent | PART today | iPhone today: the reciter and verse links start with `https://qariah.org/`. The surah link did not run. The reciter link opened the app, not the browser, so the pass text looks old (see the findings). |
| LNK-07 | P1 | agent (step 1), owner (step 2) | agent (step 1), agent (step 2: needs the store account and the QF test account) | PASS earlier | Step 1: checked on the 3718 archive. Step 2: not run: it needs the beta and the App Store app on one phone. |
| SET-03 | P1 | both | agent | PASS today | Pixel 3 today: OFF stays OFF after a force-stop (`checked="false"`), and I set it ON again. |
| SET-04 | P2 | owner | agent | PART today | Pixel 3 today: Help & Support opens a Gmail draft to the support address with the Debug ID in the body; I discarded it. The toast "Debug ID copied" was not read (0.6 s after the tap). iPhone: no mail account, so no draft. |
| SET-05 | P2 | both | agent (not yet run: the time limit of the pass) | not run | Not run: the rows show. Each page reads from the screen tree. |
| FLG-02 | P0 | agent (Android), owner (iOS: the production build is only in the App Store) | agent (Android), agent (iOS: needs the store account) | not run | Not run today. iOS needs the App Store build on the test phone. |
| WID-04 | P1 | both | agent (not yet run: the time limit of the pass; the iPhone add-widget method is proved) | not run | Not run. The iPhone gallery opened today, but I did not add the widget. The add and the widget tap: PASS on 2026-10-26 (`ed-guide/ios/I2-*`, `I3-*`). Android: WID-10 is the same on the emulator. |
| WID-05 | P1 | both | agent (not yet run: the time limit of the pass; the iPhone add-widget method is proved) | not run | Not run, as WID-04. |
| WID-06 | P1 | both | agent | PART today | iPhone today: a screenshot shows the compact view in the Dynamic Island, a long-press gives the expanded view, and the lock screen shows a card. These are the system Now Playing views; I did not see a Qariah Live Activity (see the findings). Step 5 did not run. |
| WID-07 | P2 | owner | agent | PASS today | iPhone today: "Add Controls" → "Add a Control" → search Qariah. The control reads "Playing", and a tap gives "Paused". After a force-quit, a tap starts the app and reads "Playing", with no crash log. |
| WID-08 | P2 | owner | agent (needs the store account) | not run | Not run: it needs the TestFlight beta and the App Store app on one phone. |
| WID-09 | P2 | owner | agent | PART today | iPhone today: the driver opens Shortcuts → Qariah with no "Bayaan" text; "Pause" and "Resume" act on the audio. "Play Surah" did not change the track in 4 tries (see the findings). |
| CAR-01 | P1 | owner | owner (waits for the owner decision O1) | not run | Not run: no build has the CarPlay audio entitlement. |
| CAR-02 | P2 | owner | owner (waits for the owner decision O4) | not run | Not run: no Android Auto opt-in and no DHU. |
| CAR-03 | P2 | owner | owner (waits for the owner decisions O1 and O4) | not run | Not run: no car surface. |
| I18N-07 | P2 | owner | agent (not yet run: the device language change needs a reboot or a Settings drag) | not run | Not run. The Pixel 3 has a production-identity build, and the screen tree reads the icon name. I did not reboot, because another agent shared the Pixel. |
| NTF-02 | P0 | agent (Android, debug build), owner (iOS) | agent (Android, debug build), agent (not yet run on iOS: needs a debug build) | not run | Not run on iOS: no debug build on disk, and the disk is too small for one. A new recitation in the live catalog also starts the foreground check with a release build. |
| NTF-04 | P1 | agent (Android), owner (iOS) | agent (Android), agent (not yet run on iOS: the clock change) | not run | Not run on iOS: I did not change the clock of the phone. The driver operates the Settings app and the notice shows in the screen tree. |
| NTF-06 | P0 | agent (Android), owner (iOS) | agent (Android), agent (iOS: needs the store account) | not run | Not run on iOS: step (a) uses TestFlight betas. Notifications are allowed on the test iPhone since today. |
| NTF-10 | P1 | both | agent (needs the store account) | not run | Not run: it needs a TestFlight build and two nights. An agent reads the PostHog event (the STB-08 query method). The phone stays on USB power. |
| EDG-03 | P1 | both | agent | PASS today | iPhone today: airplane mode, cold start, Listen shows the cached catalog; the stream does not play, with no crash (the process is alive); the downloaded surah plays. |
| EDG-06 | P1 | owner | agent (needs the QF test account) | PART today | Pixel 3 today: the QF page open, airplane mode on, Back: the app stays signed out, with no spinner, and a new tap opens the page again. The second sign-in needs the account. |
| EDG-07 | P2 | both | agent (not yet run: the time limit of the pass) | not run | Not run. Android: `adb emu network` on the emulator. iOS: the Network Link Conditioner in Settings is not proved. |
| EDG-09 | P1 | both | agent | PART today | iPhone today: killed the app 7 s into "Download all surahs" (Nawal Rifai); it relaunched with no crash, and Downloads shows 12 items. The offline play and the second batch did not run. |
| EDG-10 | P1 | owner | agent (needs the QF test account) | not run | Not run: no test account yet. |
| EDG-13 | P1 | owner | agent | PASS today | Galaxy A10s, vc3786, today: screen off, `dumpsys battery unplug`, Doze forced deep at 30 min. At 35 min the audio plays (state 3), with the same process. This is simulated battery power. Pixel 3 today: the prompt "Keep audio playing in the background" shows after a force-stop. Xiaomi: no device. |
| EDG-14 | P2 | owner | agent | PART today | Pixel 3 today: `low_power 1` on simulated battery power, audio state 3, 10 page swipes with no freeze. Not 10 min and not 20 pages. iOS did not run. |
| EDG-15 | P1 | both | agent | PART today | Pixel 3 today: `cmd uimode night yes` with theme Auto: Settings and the Mushaf tab are dark in screenshots. No video for a white flash. iOS did not run. |
| EDG-16 | P1 | both | agent | PART today | Pixel 3 today: `font_scale 1.3`: Listen, the full player and Settings show no cut key text. The sheets and iOS did not run. |
| EDG-17 | P2 | both | agent (not yet run: the device language change needs a reboot or a Settings drag) | not run | Not run, as I18N-07. |
| EDG-18 | P1 | owner | agent | PART today | iPhone today: `scripts/iphone.sh a11y` shows each mini-player and full-player control as its own element with a label. Sprint 50 rule: XCUITest sees what VoiceOver sees. Pixel 3: the controls are nodes in the tree; I did not turn on TalkBack. |
| EDG-20 | P1 | owner | owner (undecided: no physical iPad, and no driver method is proved) | not run | Not run. No physical iPad exists, so a person cannot run it either. An iPad simulator has Split View, but I did not prove a driver for a window drag. Decision needed. |
| STB-01 | P0 | owner | agent | PASS today | Mac today: `release-health.mjs --release=3.2.3+3763 --dry-run` gives session rate 100%, n=17; `play-vitals.mjs rates` gives 14 rows. It needs only the tokens in `.env.local`. |
| STB-02 | P0 | owner | agent | PART today | Galaxy A10s today, screen off: 35 min of 120, the track moved on (Al-Fatihah → Al-Baqarah), PSS 347 → 326 MB. I stopped early to give the phone back to another agent. On USB power, the battery level does not fall, so the battery drop is not read. |
| STB-08 | P1 | owner | agent | PART today | Pixel 3, 3763, today: a read-only HogQL query finds `cold_start_began` 6 and `splash_hidden` 6 for the debug ID of this phone, and `onboarding_step_viewed`. Sentry breadcrumbs and the analytics-OFF check did not run. |
| PERF-03 | P1 | owner | agent (needs the store account) | PART today | iPhone today: `scripts/iphone.sh record` with a tap on the icon: about 34 frames from the tap to Listen content at 25 fps, about 1.4 s (1 run, not 5). The production run needs the App Store build. |
| PERF-05 | P1 | both | agent (not yet run: the time limit of the pass) | not run | Not run. Android: `gfxinfo`. iOS: the `record` frames (QP-10 method). |
| PERF-08 | P2 | both | agent (not yet run: the time limit of the pass) | not run | Not run. The PERF-03 frame count applies. |

## The residual list

| ID | Pri | Reason | Minutes for a person | What moves it to an agent |
|---|---|---|---|---|
| AUTH-05 | P0 | A second real account | 10 | A second QF test account. |
| AUTH-10 | P1 | A second real account (one with v1 data) | 5 | A v1 file for the test email in R2. |
| BGA-04 | P1 | A physical accessory | 3 | Nothing. |
| PLY-12 (the owner part) | P2 | A human ear | 3 | Nothing. |
| EDG-20 | P1 | Undecided: no physical iPad, and no driver method is proved. This is not one of the listed reasons. | 15 on a simulator | A proved driver for iPad Simulator window drags. |

Total: 5 cases, about 36 min. No case kept "a human eye" or "a store-signed install": a screenshot or a frame count answered each visual check that I tried, and a store account answers each store-signed install.

CAR-01, CAR-02 and CAR-03 wait for the owner decisions O1 and O4. They do not run today, so they take no minutes.

Gaps inside `agent` cases that a reader must know:

- BGA-05: no phone call on iOS (no SIM on the test iPhone). The timer uses the same audio interruption. The Android call on the emulator did not run.
- EDG-13 and STB-02: simulated battery power. STB-02 ran 35 of 120 min. The 2 h run is still owed, and it can run on a free phone with no person.
- EDG-18: the screen tree stands in for the spoken output of VoiceOver and TalkBack.
- MSH-08: Repeat is judged from the highlight, with no sound heard.
