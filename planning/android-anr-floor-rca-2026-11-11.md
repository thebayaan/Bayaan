# Android ANR rate above Google's limit — root causes and fixes (2026-11-11)

**Status: PARTIAL.** The root causes are known, and the fixes are on `qariah-main` or in PR #867, with lab proof on three phones. Production users do not have them yet: Google Play serves build 3763 (3.2.3) since 2026-11-12, and it has none of them. The Play rate can fall only after a fixed build reaches the users.

**What Omar must do:** two decisions, in section 7: when the fixed build goes to production, and "Managed publishing" in the Play Console.

**Where each thing is:**

- This report: `planning/android-anr-floor-rca-2026-11-11.md`.
- The lab scripts: `scripts/lab/anr-probe.sh` (catalog case STB-09) and `scripts/lab/return-stall.sh` (PERF-09).
- The pull request: #867, https://github.com/omar-zarka/qariah-v2/pull/867.
- The lab runs: `planning/regression-test-results.md`, the entry of 2026-11-11 and 2026-11-12.
- The queries: section 10.

---

## 1. The number

Google Play, user-perceived ANR rate, all Android versions of the app (Play Developer Reporting API, data to 2026-11-10):

| Window | Rate | Google's limit |
|---|---|---|
| 28 days (user-weighted) | **1.48%** | 0.47% |
| 7 days (user-weighted) | 1.35% | 0.47% |
| By RAM, 28 days | 4 GB bucket 1.97%; 8 GB bucket 0.56% | |

The rate must fall to less than one third of its value.

Google counts a user on a day when the user had one or more "Input dispatching timed out" ANRs. An ANR of a service or of a background process is not in this rate.

## 2. Finding 1 — production users are still on build 2027

**Impact: no fix that merged after 2026-09-28 reached a production user on Android.**

- Play production: release `3763` has the state `APPROVED_NOT_PUBLISHED`. Release `3.2.1 (2027)` is `PUBLISHED`.
- Play beta: release `4419` is `APPROVED_NOT_PUBLISHED`. Release `3.2.0 (1705)` is `PUBLISHED`.
- Play vitals has no row for 3763. Build 2027 has about 200 users a day through 2026-11-10.
- PostHog, cold starts from 2026-11-04 (lab devices excluded): 2027 has 1,359 users; 3763 has 2.

`docs/operations/active-rollout.json` says that 3763 is `completed` at 100%. That is the state of the track edit. It is not the state of the release. Google approved the release, and nobody published it. This state occurs when "Managed publishing" is on in the Play Console: an approved change waits for the button "Publish changes".

Not checked in the console: the Google account in Chrome on this Mac has no Play developer account.

Build 3763 does not contain the fixes of section 5 (it is from 2026-10-30). Build 4419 (3.2.5) contains fixes A2 and B1.

**Update 2026-11-12:** the owner published both releases in the Play Console. Read-back: production `3763` is `PUBLISHED` (2027 is off the track); beta `4419` is `PUBLISHED` and `4487` is `IN_REVIEW`. PostHog shows the first organic cold start on 3763 at 06:42 UTC, and 24 users in the first 7 hours. So production users now move to 3.2.3. That build has the same splash rule as 2027 and no fix A2, A3 or B1: do not expect its ANR rate to be lower.

## 3. Finding 2 — two causes make about 85% of the ANRs

Source: PostHog `cold_start_began` with `prev_exit_reason = anr` (Android 11 and later), build 2027, 2026-11-04 to 2026-11-12, lab devices excluded. 3,157 cold starts of 1,359 users gave 23 ANR exits of 18 users. Two pairs are one incident each, so there are 21 incidents.

| Class | Incidents | What the session did |
|---|---|---|
| **A. Cold start** | 7 (33%) | The process died 14 to 66 s after its start. All 7 were in the blocking splash (`control`). 5 of 7 were on itel, Infinix or vivo phones with 2 to 4 GB RAM. |
| **B. Return from the background** | 11 (52%) | The app was in the background for 20 min to 2 days, mostly with audio. The ANR came when the user opened the app again. 2 of 11 had the Mushaf reader open and no audio. |
| C. Other | 3 (14%) | 1: the system audio service did not answer a call from the media session (Galaxy A06, Android 16). 2: unknown. |

Play's own clusters agree (28 days, the top 50 clusters): 62 users had "No focused window" (the app window was not drawn), 20 users had a window with focus and a busy main thread, and 12 users had a service ANR that Google does not count.

Sentry agrees too (41 ANR events of build 2027 in 14 days): 13 foreground events came 2 to 59 s after a return from the background, and 12 came 5 to 20 s after the boot.

### Class A — the blocking splash holds the window

1. `expo-splash-screen` holds the first frame of the window until JS calls `hideAsync()`.
2. A window with no first frame has no input focus. A BACK key, a VOLUME key or a touch then waits. After 5 s Android reports "Input dispatching timed out (No focused window)".
3. On build 2027 the call of `hideAsync()` waits behind the Mushaf data load on the shared Expo native queue. On a Galaxy A10s that load held the queue for about 7 s (PR #703). The Sentry events show it: `splash-hide-timeout`, then `[MushafPreload] Initialization ready`, then the ANR.

### Class B — Android applies every background UI change in one frame

1. Android pauses the activity. React Native then queues each UI change that JS sends.
2. On return, React Native applies the whole queue in the first frame.
3. The window cannot draw, and it has no focus, until that frame ends. On a Galaxy A10s the frame took 5,965 ms after a 60-minute listen with the full player open (`planning/android-anr-background-return-rca-2026-11-03.md`).

The main-thread watchdog of build 2027 confirms the mechanism: 27 of the 60 users with a stall of 4 s or more were in `ViewManager.updateProperties` (the property loop of a mount).

## 4. Finding 3 — the non-blocking splash reaches half of the cold starts

**Impact: the splash fix of 2026-11-03 protects a user only from the second cold start, and most users make one cold start a week.**

- The PostHog flag `nonblocking_splash_v2` gives `treatment` to every Android device since 2026-11-04.
- The app used the flag value only at the NEXT cold start, and only after a good flag response.
- Build 2027, 2026-11-05 to 2026-11-12: 700 of 1,233 users (57%) made one cold start. 657 of those starts were in the blocking splash.
- On 2026-11-11, 135 users started in `control` and 164 in `treatment`.
- A failed flag request turned the fix off for one launch. The field shows the sequences `control, treatment, control`.
- Build 3763, the first 7 hours after its publish (2026-11-12): all 22 users whose first launch after the update has no record of a previous process started in `control`. So each update put the user back in the blocking splash for one launch.

## 5. The fixes

| # | Fix | Class | Where | In production |
|---|---|---|---|---|
| A1 | The non-blocking splash for every Android device (PostHog flag) | A | Owner, 2026-11-03 | Half of the cold starts (section 4) |
| A2 | The Mushaf data load leaves the splash path; the words load on demand | A | PR #703, PR #704, on `qariah-main` | No (3.2.5) |
| **A3** | **The non-blocking splash is the default.** No flag response is necessary: a fresh install and an update use it at the first launch. The flag `nonblocking_splash_v2` stays as the remote off switch (`control` or `false`). A failed flag request changes nothing | A | **PR #867** | No |
| B1 | The player UI holds the position and the queue in the background | B | PR #748, on `qariah-main` | No (3.2.5) |
| **B2** | **The mount pump, as an experiment.** While the activity is paused, the app applies the queued UI changes about once a second (`modules/qariah-mount-pump`). OFF by default: the lab result is mixed (section 6). The PostHog flag `background_mount_pump` turns it on or off at once | B | **PR #867** | No |
| **B3** | **The return-frame report.** A first frame of 1,500 ms or more after a return sends the PostHog event `app_return_slow` (`frame_ms`, `background_s`, `mount_pump`); from 700 ms it leaves a Sentry breadcrumb | B (signal) | **PR #867** | No |
| **R1** | **The Play release state.** `node scripts/play-track.mjs <track>` prints a `lifecycle` line for each release and exits 3 with `OWNER ACTION` when a release waits for a person. The daily triage routine runs it | Finding 1 | **PR #867** | Tooling |

Why B2 is in the build at all: B1 holds two values for the player screens. 45 files read the player state live, and each new screen needs its own hold. B2 removes the queue itself, on every screen, if the field shows that it works. It calls the function that React Native calls when a commit comes from the UI thread (`MountItemDispatcher.tryDispatchMountItems()`), which is not a public API: TECH_DEBT #412 has the upgrade check. React Native has its own fix behind a flag that no release level of 0.88.1 turns on (`enableMountingCoordinatorPullModelAndroid`).

## 6. Lab results (2026-11-11 and 2026-11-12)

All runs: release builds with telemetry off, inside `scripts/with-device-lock.sh`. The full table is in `planning/regression-test-results.md`.

### Cold start (`scripts/lab/anr-probe.sh`, a key press each second)

| Phone | Arm | Window drawn | Longest frame | ANR |
|---|---|---|---|---|
| Pixel 3 (Android 12), 32 busy loops, BACK at 2 s | blocking splash | 7.98 s | — | **Yes: "Application does not have a focused window"** |
| Pixel 3, the same load | default (non-blocking) | 0.66 s | 65 ms | No |
| Galaxy A10s (Android 10) | blocking splash | 7.9 s; 10.9 s with 6 busy loops | 1.3 s to 1.9 s | No (Android 10 has no such ANR) |
| Galaxy A10s | default, 6 runs | 0.8 s to 1.5 s | 1.6 s to 2.2 s | No |
| Galaxy A10s, first launch after a data clear | default | 1.5 s | 0.5 s | No |

The blocking arm is the same build with the lab extra. So the cause is still in `qariah-main` for each launch that uses the blocking splash, and A3 removes those launches.

### Return from the background (`scripts/lab/return-stall.sh`, 25 minutes, audio playing)

| Phone | Screen in the background | Build | Longest frame on return |
|---|---|---|---|
| Galaxy A10s | Mushaf reader, Al-Mulk playing | no pump (`54195faa7` lab) | 457 ms |
| Galaxy A10s | Reciter profile with the mini player, from Ad-Duhaa: a track change about each minute | no pump (`54195faa7` lab) | **1,330 ms** |
| Galaxy A10s | The same | pump (`b5b486153` lab) | **669 ms** |
| Galaxy A10s | The same, **60 minutes** | no pump (`54195faa7` lab) | **1,771 ms** |
| Galaxy A10s | The same, **60 minutes** | pump (`39445da59` lab) | **1,815 ms** |

- The Mushaf reader is not at risk on the current code (TECH_DEBT #398 asked for this run).
- The return frame has two parts (the trace names them): `animation`, where React Native applies the queue, and `traversal`, where Android measures and draws the screen again.

  | Run | `animation` | `traversal` | Frame |
  |---|---|---|---|
  | 25 min, no pump | 733 ms | 597 ms | 1,330 ms |
  | 25 min, pump | below 150 ms (207 ms in a later frame) | 603 ms | 669 ms |
  | 60 min, no pump | 1,158 ms | 612 ms | 1,771 ms |
  | 60 min, pump | 826 ms | 987 ms | 1,815 ms |

- **The pump is not proven.** At 25 minutes it removed the queue from the return frame. At 60 minutes the frame was the same with and without it, and the `animation` phase was still 826 ms with the pump. The cause is not known: these traces have no app sections. One more 60-minute run with app sections (`atrace -a com.qariah.app`) was in progress when this text was written. So the pump ships OFF, as a field experiment.
- With no pump the frame grew from 1,330 ms to 1,771 ms between 25 and 60 minutes: about 12 ms of queue for each minute on this phone. That is far from the 5 s limit at 60 minutes. A listen of several hours on this screen is not measured.
- The redraw (`traversal`, about 600 ms) does not depend on the queue or on the time in the background.
- Each value is one run. The two earlier A10s runs of one scenario differed by 13% (767 ms and 881 ms).

Proof that the pump runs (Pixel 3, 150 s in the background, the same profile flow, `atrace -a com.qariah.app`): the pump build has 2 `MountItemDispatcher::mountViews` sections on the main thread while the activity is paused (one for each track change); the build with no pump has 0.

### Gates on the pump builds

| Check | Device | Result |
|---|---|---|
| Smoke suite | Pixel 3 (Android 12), build `b5b486153` lab | 4 of 4 PASS |
| Regression suite (16 Android flows) | Pixel 3, build `5ccd9705c` lab (the pump ON; no return-frame report yet) | 16 of 16 PASS |
| Smoke suite | test iPhone (iOS 27.2), Release build of `b5b486153`, telemetry off | 4 of 4 PASS (the pump module is Android only) |
| Smoke suite, the merged head | test iPhone (iOS 27.2), Release build of `39445da59`, telemetry off | 4 of 4 PASS; logs in `~/claude/.scratch/anr-ios-gate-2/` |
| Local CI (`node scripts/ci-local.mjs --pr`) | Mac | 7 of 7 PASS, also on the merged heads `39445da59` and `96ba092d6` |
| Android boot gate on the merged head (`qariah-main` merged in, build `39445da59` lab): smoke suite and STB-09 default | Pixel 3 and Galaxy A10s | 4 of 4 PASS on each phone; `mode=treatment`, no ANR, no crash, no pump warning |

Code review (one `feature-dev:code-reviewer` agent over the two native modules, the JS wiring and the Play script, 2026-11-12): no High finding. One Medium, an operations rule and not a code defect: PostHog answers `false` for a flag when no condition matches, and `false` is the off switch of the splash, so the flag `nonblocking_splash_v2` must keep no condition except the platform. Four Low findings are fixed in `6d8616812` (the pump state on one thread; no retry after a failed dispatch call; the return-frame report counts deep sleep and drops a frame above 30 s; a 30 s limit on a Play request). One Low is recorded in TECH_DEBT #412 (the pump starts on a commit, not on a view command).

Final head for app code (`61d7e5fce`: the review fixes and the pump off by default; build `qariah-3.2.5-4533-61d7e5fce-lab.apk`): Pixel 3 smoke 4 of 4 PASS, STB-09 default `mode=treatment`, no ANR, no crash. The Galaxy A10s and the test iPhone did not run this build: the A10s ran a 60-minute trace, and the change since their gate is Android error paths, telemetry and one default.

The earlier device gates ran on `39445da59`. After them, `qariah-main` gained PR #877 (one JS fix for the verse sheet on iPhone, with its own gate), and the branch merged it as `96ba092d6`; CI ran on that head, the phones did not.
| Smoke suite | Galaxy A10s (Android 10), build `b5b486153` lab | 4 of 4 PASS |
| STB-09, default and first launch | Galaxy A10s, build `b5b486153` lab | `mode=treatment`, no ANR; longest frame 783 ms and 626 ms |
| PERF-10, a surah playing | Galaxy A10s, build `b5b486153` lab | 0 frames in the background; 33 main-thread ticks in 60 s (31 before the pump); the audio played on |

## 7. What Omar must do

The page for these decisions: https://claude.ai/artifact/XdTLa8boH2ny6QdzguuZX1 ("Android ANR Floor").

1. **Decide when the fixed build goes to production.** Build 3763 (3.2.3), which Play serves since 2026-11-12, has none of the fixes. The next audited build of `qariah-main` after PR #867 has all of them. Reply `ship the next audited build to production` (with the 7-day ramp) or `keep the weekly cadence`.
2. **Decide on "Managed publishing"** (Play Console, "Publishing overview"). While it is on, each approved release waits for the button "Publish changes", and no API presses it. Reply `I turned managed publishing off` or `keep it on`. With `keep it on`, the daily triage now files an owner item each time a release waits.
3. **Decide on the pump experiment.** The pump is OFF by default in PR #867, because the 60-minute lab run showed no gain. Reply `run the pump as a 50% experiment` and an agent makes the PostHog flag `background_mount_pump` (boolean, 50%); the event `app_return_slow` and the ANR exits then compare the two halves on the next production build. Reply `leave the pump off` to wait for more lab data.

Owner replies of 2026-11-12: `keep the weekly cadence` for item 1; "Managed publishing off" for item 2 (the API cannot read this setting: `node scripts/play-track.mjs production` shows at the next release that no release waits). Item 3, later on 2026-11-12: "Run the mount pump as a 50% experiment", only on builds that contain PR #867, with the flag as the kill switch. Done 2026-11-13: section 8, "The pump".

## 8. What "below the limit" needs

- Production users must get a build with A2, A3 and B1 (B2 is an experiment). Build 3763 (3.2.3), which Play serves since 2026-11-12, has none of them.
- Expect no fall this week. Each user's first launch of 3763 after the update is in the blocking splash, so the update wave can raise the rate.
- Google's 28-day rate moves slowly. After a fixed build reaches most users, the 7-day rate shows the effect in about a week, and the 28-day rate in about four weeks.
- Expected level: causes A and B make about 85% of the ANR exits of build 2027. If the fixes remove most of them, the rate is about 0.2% to 0.4%. This is an estimate from 21 incidents, not a measurement.
- Numbers to watch, from the first day of the release:
  - Play: `node scripts/play-vitals.mjs rates --dims=versionCode --metric=anr` (the new versionCode against 2027 and 3763).
  - PostHog: `cold_start_began` with `prev_exit_reason = anr`, by `$app_build`; and `app_return_slow` by `mount_pump`.
  - Play release state: `node scripts/play-track.mjs production` (only `lifecycle: PUBLISHED` is live).
- Remote switches, with no new build:
  - The splash: set the variant `control` of the PostHog flag `nonblocking_splash_v2` to 100% (it applies at the next cold start). Keep this flag with no condition except the platform: PostHog answers `false` when no condition matches, and `false` turns the splash default off.
  - The pump: it is off unless the PostHog flag `background_mount_pump` gives `true` or `treatment`; the flag value applies at once, in both directions.
    - **The experiment (since 2026-11-13, owner).** Flag id 1073123, multivariate: `control` (pump off) 50%, `treatment` (pump on) 50%, for the person properties `$os_name = Android` and `$app_build >= 4552`. Build 4552 is the merge of PR #867 (`2f0ea3f88`), so no older build and no iOS build is in an arm; they get `false`. Read back through `/flags?v=2` on 2026-11-13: Android 4552 and 4554 get a variant; Android 4551, 3763 and 2027 and iOS 4554 get `false`; 200 test ids on Android 4554 gave 91 `control` and 109 `treatment`.
    - **Kill switch:** turn the flag off in PostHog, or set `control` to 100%. The pump stops at once on every phone that has the flag.
    - **The comparison:** `node scripts/pump-experiment.mjs` (read only; `--since=YYYY-MM-DD`, `--json`). It splits by the arm (`$feature/background_mount_pump`) and by what the pump did (`mount_pump`), and prints the ANR exits per cold start (`cold_start_began`, `prev_exit_reason = anr`) and the slow returns per person-day (`app_return_slow`), with 95% intervals. It says "not enough data" until each arm has 500 cold starts and both arms have 20 ANR exits.
    - **Who is in it:** no user before public beta 4554 is live on Play, and few until a production build with PR #867 ships (the weekly cadence). On 2026-11-13 the Play beta track serves 4419, and production serves 3763.
    - **Who watches it:** the daily triage cloud routine runs `node scripts/pump-experiment.mjs --check` (since 2026-11-13, owner). It files one owner-queue decision, and nothing else: P1 `harm` when the pump arm is worse at a 99% interval after 500 cold starts in each arm; P2 `result` at 6,700 cold starts in each arm; P2 `cap` 56 days after the first day of an arm. The rules are `decideCheck()` in `scripts/lib/pump-experiment.mjs`, fixed before the data came.
    - **How long:** Android sends about 2,000 to 3,000 cold starts and 12 to 23 ANR exits a week (2026-10-18 to 2026-11-13, lab devices excluded). 6,700 cold starts in each arm show a halving of the ANR exits (0.7% to 0.35%) with 80% power, so the result needs about 5 to 6 weeks after most Android users have a build >= 4552. One production release is not enough. The slow-return measure is new, so its rate is not known yet.
    - **The decision rule** (TECH_DEBT #412): if the pump arm is lower on both measures, make the pump the default; if it is not clearly lower, turn the flag off and remove the module.

## 9. Still open

- TECH_DEBT #412: the mount pump calls React Native internals. Check it at each React Native upgrade.
- TECH_DEBT #413: the first screen takes one frame of 1.6 s to 2.2 s on the Galaxy A10s. Full mode is not measured.
- Class C (14% of the incidents): one system audio fault, two unknown. No fix.
- The foreground-service start ANR (7 users in 28 days, Android 9 to 11). Google does not count it in the user-perceived rate. Not reproduced on the A10s (2026-10-26).
- Field proof. Every number in section 6 is a lab number.

## 10. Method

- Play: `scripts/play-vitals.mjs`, and the Play Developer Reporting API (`anrRateMetricSet` with `userPerceivedAnrRate28dUserWeighted`, `errorIssues:search`, `errorReports:search`).
- Play release state: `GET androidpublisher/v3/applications/com.qariah.app/tracks/<track>/releases` (the publisher scope); now `scripts/play-track.mjs`.
- PostHog: HogQL through `scripts/lib/posthog-client.mjs` with `labExclusionSQL()`. Events `cold_start_began` (`boot_splash_mode`, `prev_exit_reason`, `prev_process_boot_splash_mode`, `prev_reached_reveal`) and `boot_splash_flag_resolved`.
- Sentry: `error.type:ApplicationNotResponding release:com.qariah.app@3.2.1+2027`, each event with its breadcrumbs; `message:main-thread-stall` for the stall stacks.
- What went wrong in the work: an edit of `scripts/lab/return-stall.sh` during two runs broke both (bash reads a script as it runs); a zsh loop passed the probe options as one word, so eight runs used the defaults; the first set-up flows of the return runs were not tested before the 25-minute runs. Each cost one run of 25 minutes or more.
