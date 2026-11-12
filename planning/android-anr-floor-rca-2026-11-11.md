# Android ANR rate above Google's limit — root causes and fixes (2026-11-11)

**Status: PARTIAL.** The root causes are known. The fixes are on `qariah-main` or in the pull request of this work. Production users do not have them yet: Google Play still serves build 2027.

**What Omar must do:** see section 7. Each item is an owner decision or a console button with no API.

**Where each thing is:**

- This report: `planning/android-anr-floor-rca-2026-11-11.md`.
- The lab script: `scripts/lab/anr-probe.sh` (catalog case STB-09).
- The lab runs: `planning/regression-test-results.md`, the entries of 2026-11-11.
- The queries: section 9.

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
| **A3** | **The non-blocking splash is the default.** No flag response is necessary. The flag stays as the remote off switch (`control` or `false`). A failed flag request changes nothing | A | **This work** | No |
| B1 | The player UI holds the position and the queue in the background | B | PR #748, on `qariah-main` | No (3.2.5) |
| B2 | A hold for the screens that PR #748 does not cover (Mushaf, reciter profile). Not started: it waits for the return runs of section 6 | B | Open | No |

## 6. Lab results (2026-11-11)

Build: `~/qariah-releases/qariah-3.2.5-4508-54195faa7-lab.apk` (this branch, telemetry off). Script: `scripts/lab/anr-probe.sh` (a key press each second).

| Phone | Arm | Window drawn | Longest frame | ANR |
|---|---|---|---|---|
| Pixel 3 (Android 12), 32 busy loops, BACK at 2 s | blocking splash | 7.98 s | — | **Yes: "Application does not have a focused window"** |
| Pixel 3, the same load | default (non-blocking) | 0.66 s | 65 ms | No |
| Galaxy A10s (Android 10) | blocking splash | 7.9 s; 10.9 s with 6 busy loops | 1.3 s to 1.9 s | No (Android 10 has no such ANR) |
| Galaxy A10s | default, 6 runs | 0.8 s to 1.5 s | 1.6 s to 2.2 s | No |
| Galaxy A10s, first launch after a data clear | default | 1.5 s | 0.5 s | No |

Not complete: the 25-minute return runs (`scripts/lab/return-stall.sh`, modes `profile` on the A10s and `mushaf` on the Pixel 3) were in progress when this session stopped. Fix B2 depends on them. Not run: a cold start in full mode (Lite mode off) on the A10s.

## 7. What Omar must do

1. Open the Play Console, "Publishing overview". If "Managed publishing" is on, releases 3763 (production) and 4419 (beta) wait there. Not checked: no console access from this Mac. Decide: publish them, or turn managed publishing off.
2. After the pull request of this work merges: release a `qariah-main` build with fixes A2, A3 and B1 to Android production. Build 3763 does not have them.

## 8. What "below the limit" needs

- Google's 28-day rate moves slowly. After a fixed build reaches most users, the 7-day rate shows the effect in about a week, and the 28-day rate in about four weeks.
- The daily card prints "Google's score" for the production builds. The number to watch is the 7-day rate of the new production build in `node scripts/play-vitals.mjs rates --dims=versionCode --metric=anr`.

## 9. Method

- Play: `scripts/play-vitals.mjs`, and the Play Developer Reporting API (`anrRateMetricSet` with `userPerceivedAnrRate28dUserWeighted`, `errorIssues:search`, `errorReports:search`).
- Play release state: `GET androidpublisher/v3/applications/com.qariah.app/tracks/<track>/releases` (the publisher scope).
- PostHog: HogQL through `scripts/lib/posthog-client.mjs` with `labExclusionSQL()`. Events `cold_start_began` (`boot_splash_mode`, `prev_exit_reason`, `prev_process_boot_splash_mode`, `prev_reached_reveal`) and `boot_splash_flag_resolved`.
- Sentry: `error.type:ApplicationNotResponding release:com.qariah.app@3.2.1+2027`, each event with its breadcrumbs; `message:main-thread-stall` for the stall stacks.
