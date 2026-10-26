# Android ANR rise and "never got in" on 2027 — root cause (2026-10-24)

**Status: DONE.** Neither signal shows a new defect in Android 3.2.1 (vc2027). The card makes both of them look worse than they are.

**What Omar must do:** Nothing.

**Where each thing is:**
- This report: `planning/android-anr-boot-stall-rca-2026-10-24.md`.
- The queries and the raw Sentry events: `~/claude/.scratch/android-anr-boot-rca/` (run `node q.mjs <file>.sql` for PostHog, `node weeks.mjs` for the Sentry weeks, with `.env.local` loaded).
- The card: the 2026-10-23 comment on issue #510 ("Daily card").
- The card code: `scripts/lib/anr-card.mjs` (`fetchSentryWeek`) and `scripts/daily-card.mjs` (the `stuck` query in `collect()`).

The two card lines (2026-10-23):

> Android 10 of 994 users froze (1.0%) · week before: fewer than 5 · WORSE · Google's score 0.36% · limit 0.47% · UNDER
>
> 10 Android · never got in (b2027)

---

## 1. "Android freezes went up" — a build change, not more freezes

**Impact:** the Android freeze rate went down this week. The card counted only build 2027, and in the week before most Android users, and most of their freezes, were still on build 1717.

### How the card counts

- Source: Sentry, `error.type:ApplicationNotResponding`, environment `production`.
- Releases: only the current production build of each platform (`cardBuilds`). For Android that is `com.qariah.app@3.2.1+2027`.
- Windows: the last 7 complete UTC days (10-16 to 10-22 for the 10-23 card) and the 7 days before (10-09 to 10-15).
- Denominator: the Sentry session users of the same releases.
- Verdict: WORSE when this week's share is 120% or more of the week before.

### The numbers

Distinct users with an ANR / session users (Sentry, production):

| Window | 1717 | 2027 | 1717 + 2027 |
|---|---|---|---|
| 10-09 to 10-15 (the card's "week before") | 20 / 1,157 = 1.73% | 1 / 391 = 0.26% | 21 / 1,504 = **1.40%** |
| 10-16 to 10-22 (the card's week) | 5 / 605 = 0.83% | 10 / 995 = 1.01% | 14 / 1,491 = **0.94%** |
| 10-17 to 10-23 (today's week) | 5 / 483 = 1.04% | 14 / 1,087 = 1.29% | 18 / 1,482 = 1.21% |

- Across both production builds, the share went down from 1.40% to 0.94%.
- In the same week, 2027 (1.01%) and 1717 (0.83%) are not different. The difference is about two users (Fisher exact test p = 0.80).
- The card's own comparison (10 of 995 against 1 of 391) is not significant either (p = 0.20). In the week before, 2027 had only its first 391 users, at the 80% rollout.
- Google Play, user-perceived ANR rate per version, 10-10 to 10-16 (Play data stops at 10-17): 2027 0.39%, 1717 1.91%. The 2027 sample is small (about 280 user-days).

### Who the 10 users on 2027 are

- All 10 are real low-cost phones: Itel (2), Infinix (2), Samsung (3: A04s, A12, Note9), TCL, vivo, realme. None is a lab device.
- 6 of the 10 are "Background ANR": the app was not on the screen, so the user did not see a freeze. Google leaves these out of its score. The 4 user-perceived ANRs are 0.40% of 994, which agrees with Google's 0.36%.
- At least 2 of the 10 had ANRs on 1717 before they updated (an Infinix phone on Android 13 with 4 ANRs on 1717, and a TCL phone on Android 14). They moved from the 1717 count to the 2027 count.
- There is no new common stack. The 10 events are in 10 different Sentry issues. Three of them are old issues that 1717 also has: QARIAHV2-19 and QARIAHV2-2S (the main thread waits in a native `syscall`) and QARIAHV2-53 (`ReadableNativeMap.importValues`).

### Lab noise in production Sentry (not in the card count)

QARIAHV2-43 ("Background ANR" in `MainApplication.onCreate`) shows 8 "users" at 2026-10-21 00:40:16 UTC. All 8 events come from `sdk_gphone64_arm64`, the Android emulator image for Apple silicon. They have no release, they have the same ANR time to the second, and Sentry received them over 50 minutes. That is one emulator ANR that Sentry reported again after each clear of the app data (a Maestro `clearState` makes a new Sentry user). The card does not count these events, because they have no release. But the Sentry queries of the card have no lab exclusion: only the PostHog queries use `scripts/lib/lab-exclusion.mjs`.

**Verdict: (b), a change in the population.** Confidence: high.

---

## 2. "10 Android users on 2027 never got past the start" — a new view, not a new failure

**Impact:** build 2027 can see people who leave during the splash screen, and build 1717 could not. The count also adds up from 2026-09-28; it is not a weekly count.

### How the card counts

- Source: PostHog, since the launch of the release (2026-09-28). The line is a running total.
- A person counts as "never got in" when all of these are true:
  - the person sent `Application Installed` or `Application Updated` on the build,
  - the events of the person cover at least 2 s,
  - the person sent no `screen_content_rendered`,
  - the person sent no `cold_start_began`.

### Why the count is 0 on 1717 and 8 on 2027

- On 2027, `cold_start_began` fires in `AnalyticsConnector` (`app/_layout.tsx`). `AnalyticsConnector` mounts only after the ready gate: fonts, player and `appIsReady`, or the force reveal at 12 s.
- On 2027, the PostHog client is made at module load (ANR hotfix v2, `planning/anr-hotfix-v2-plan.md` section 2.2, on `hotfix/3.2.0-anr-splash`). So the PostHog lifecycle events (`Application Installed`, `Application Updated`, `Application Opened`) fire before the ready gate.
- On 1717 (`beb35bb3`), `PostHogProvider` made the client after the ready gate. A person who left during the splash sent no event at all, and the card could not see that person.
- The same query gives 0 of 4,725 install-or-update users on 1717 and 8 of 1,483 (0.54%) on 2027.

### The count goes down when a person comes back

- The card showed 10 on 10-23. The same query, with the events up to the card time, gives 9 today. Today it gives 8.
- One of the 9 (Xiaomi, Android 10) updated on 10-23, left 4 s after the open, and came back on 10-24. The app was ready in 1 s. That person is now out of the list.
- A PostHog event from 10-23 13:08 arrived on 10-24 06:21, when the app opened again. The events of a person who leaves early can arrive late, or never.

### Per week, the count does not grow with the users

| Week of the first event | Install-or-update users on 2027 | "Never got in" |
|---|---|---|
| 2026-10-04 | 224 | 2 |
| 2026-10-11 | 427 | 3 |
| 2026-10-18 | 832 | 3 |

### The 8 people

| Group | People | What the events show |
|---|---|---|
| Left during the splash | 5 (4 updaters, 1 new install) | The person opened the app and left 2 to 5 s later. (One person came back to the app 41 s later, and then sent no more events.) That is before the 12 s stall timer can fire. The 4 updaters used 1717 normally before. |
| Slow first start | 3 new installs | OnePlus, Android 15: `splash_stalled` at 12.0 s, the app force-revealed, the person left 6 s later. HONOR, Android 14: the 12 s timer fired after 575 s, together with the app-state events, so the JS did not run for about 10 minutes. vivo, Android 9: the person left at 13 s; the timer fired 6 h later, when the app came back. |

- The slow first starts are the known splash-stall class. The share of users with at least one `splash_stalled` is 6.3% on 2027 (94 of 1,483) and 7.8% on 1717 (370 of 4,725). 2027 did not make it worse.
- All 3 slow first starts were in the `control` arm of the boot-splash experiment (the blocking splash).

**Verdict: (c), a change in the measurement, plus a running total.** Confidence: high for the mechanism. Medium for the 5 short sessions: no data comes after the person leaves, so the data cannot show if the app would have loaded.

---

## 3. App code

I found no defect in 2027 that causes either signal, so this report has no fix for the app. The real product problem behind both lines is known: a slow first start on low-cost Android phones (the splash-stall class, the ANR hotfix v2 work).

## 4. Card changes that would stop the false alarms (not done)

1. FREEZES (ANR): in the week before, also count the previous production build, or every Android release with sessions in the window. Then a build change cannot make WORSE. (`scripts/lib/anr-card.mjs`, `fetchSentryWeek`.)
2. FREEZES (ANR): show the user-perceived ANRs apart from "Background ANR". Google's 0.47% limit counts only the user-perceived ones.
3. FREEZES (ANR) and FAILURES: leave the emulators (`sdk_gphone*`) out of the Sentry queries.
4. "never got in" (`scripts/daily-card.mjs`, the `stuck` query): count the last 7 days, not the time since the launch. Count a person as stuck only when the session lasted at least 12 s (the stall timer) or the person sent `splash_stalled`. Call the others "left during the splash".

## 5. Method

- PostHog HogQL through `scripts/lib/posthog-client.mjs`, with `labExclusionSQL()`, on the builds 1717 and 2027.
- Sentry Discover (`events/`) and `sessions/` through the read token, with the same queries as `fetchSentryWeek`.
- Google Play Developer Reporting through `scripts/play-vitals.mjs rates --dims=versionCode --metric=anr`.
- The production code was read from `origin/hotfix/3.2.0-anr-splash` (2027) and `beb35bb3` (1717).
