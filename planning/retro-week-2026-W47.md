# Pipeline retro — week 2026-W47 (2026-11-14 to 2026-11-21)

Written by the routine `qariah-weekly-retro` on 2026-11-21 from the Daily card (#510), the
run-health alerts (#521), the owner-queue issues, `scripts/escaped-defects.mjs`,
`scripts/failure-budget.mjs` and `planning/auto-sprints/` (and the plans on the held
`auto/*` branches).

## The numbers

| Metric | This week | Last week |
|---|---|---|
| Escaped defects (on a READY build / on production) | 20 (0 / 20), all Play ANR or crash reports on Android production 3763 | 4 (1 / 3) |
| Scheduled runs: DONE / SKIPPED / STOPPED-LIMIT / FAILED / missing | 59 / 5 / 0 / 4 / 3 (without the 38 Steward lines: 21 / 5 / 0 / 4 / 3) | 72 / 6 / 0 / 7 / 0 |
| Audit verdicts: READY / NOT READY | 1 (4644) / 1 (4593) | 2 / 4 |
| Public betas published / production releases | 1 (4644, by the Promoter) / 0 | 1 full + 1 Play only / 0 by the pipeline |
| Owner-queue items sent / acted / open | 28 / 25 / 3 (#1002, #1008, #1016) | 30 / 24 / 6 |
| Hotfix: stop → `go prod` → DONE | no hotfix this week | stop 11-07, no `go prod` |
| Auto-sprint plans / builds | 5 (11-14, 11-15, 11-16, 11-17, 11-18) / 2 internal betas (4642, 4910) | 1 / 1 |

Sources. Runs: the `run-health` lines on #510 since 2026-11-14T00:00Z (82 comments, one
page). Two triage lines were posted twice within one minute (11-15, 11-19); each pair
counts as one run. The 11-20 Auditor line is not due until 11-21T05:30Z.

| Task | DONE | SKIPPED | FAILED | Missing |
|---|---|---|---|---|
| triage (cloud, daily) | 7 | 0 | 0 | 0 |
| drafts (daily) | 7 | 0 | 0 | 0 |
| autoSprint (daily) | 2 (11-15 build 4642, 11-19 build 4910) | 1 (11-20) | 3 (11-14, 11-16, 11-17) | 1 (11-18) |
| auditor (daily) | 2 (11-15: 4593, 4644) | 4 (11-13, 11-16, 11-17, 11-18) | 0 | 2 (11-14, 11-19) |
| promoter | 1 (11-17, 4644) | 0 | 0 | — |
| steward (every 4 h) | 38 | 0 | 0 | — |
| upstreamSteward (weekly) | 1 | 0 | 1 (11-16) | — |
| retro | 1 (11-13, the W46 page) | 0 | 0 | — |

Owner queue: 28 items created since 11-14; 25 are closed, 3 are open. 10 of the 28 are
the automatic `a run failed` / `a run ended with no run-end: autoSprint` items (#991, #992,
#994–#996, #998, #999, #1003–#1005). The older #922 (P1, escalated) is open too.

## Failed and missing runs

- task=autoSprint date=2026-11-14: FAILED (84 calls, 101 min) — the disk floor before the iOS build: "21 GB free before the iOS build (floor 28 GB), after the purge" (`planning/auto-sprints/2026-11-14-plan.md`).
- task=autoSprint date=2026-11-16: FAILED (71 calls, 91 min) — the disk floor before the iOS half: 22 GB, then 26 GB free, floor 28 GB (#976, PR #975).
- task=autoSprint date=2026-11-17: FAILED (49 calls, 54 min) — the disk floor before the iOS build: "13 GB free, floor 28 GB" (PR #983).
- task=autoSprint date=2026-11-18: missing — the session stopped at `authentication_failed` at 11-19T02:49Z (#991, #992, #993), and two resume sessions stopped at `rate_limit` (#994–#996, #997).
- task=upstreamSteward date=2026-11-16 (18:11Z, 5 calls): FAILED — "the sync workflow had not run yet, and the queue step has no Bayaan API access" (#962). The rerun at 20:43Z was DONE.
- task=auditor date=2026-11-14 and date=2026-11-19: missing — reason not recorded. `scripts/run-health.mjs` checks only triage, drafts and autoSprint, so #521 has no alert for these days.

## NOT READY verdicts

- 4593 (`f56daed6`, 11-15): "No Android device was attached to the Mac (`adb devices` lists none), so Gates 3 and 4 did not run on the Pixel 3 and the Galaxy A10s (F1, #950)."

## Escaped defects

All 20 are on build 3763 (production 2026-11-01). None has a `fixed-in:` label or a
`fixed-in-stamp` comment, so no fix PR was checked (test: not checked). None is a
pipeline issue.

- #932 on build 3763 (production), open, test: not checked — [Play ANR] `AudioControlsService.postOrStartForegroundNotificationNow`, input dispatching timed out.
- #933 on build 3763 (production), open, test: not checked — [Play ANR] `MessageQueue.nativePollOnce`, broadcast of `TIME_…` intent.
- #934 on build 3763 (production), open, test: not checked — [Play ANR] `MainApplication.onCreate`, executing service `BayaanLibraryService`.
- #936 on build 3763 (production), open, test: not checked — [Play ANR] `androidx.work.Logger$LogcatLogger.debug`, slow operations in main thread.
- #946 on build 3763 (production), open, test: not checked — [Play Crash] `librnskia.so` `RNJsi::JsiHostObject::get`.
- #948 on build 3763 (production), open, test: not checked — [Play ANR] `libusc.so` `PVRUniFlexCompileToHw`, no focused window.
- #949 on build 3763 (production), open, test: not checked — [Play ANR] `LifecycleRegistry.<init>`, slow operations in main thread.
- #963 on build 3763 (production), open, test: not checked — [Play ANR] `RetryableMountingLayerException.<init>`.
- #964 on build 3763 (production), open, test: not checked — [Play ANR] `com.horcrux.svg.RenderableView.draw`.
- #965 on build 3763 (production), open, test: not checked — [Play ANR] `JavaOnlyMap.<init>`.
- #968 on build 3763 (production), open, test: not checked — [Play Crash] `libreactnative.so` `findShadowNodeByTagRecursively`.
- #979 on build 3763 (production), open, test: not checked — [Play ANR] `EmojiCompat.<init>`, executing service `BayaanLibraryService`.
- #980 on build 3763 (production), open, test: not checked — [Play ANR] `CollectionsKt.listOf`, slow operations in main thread.
- #988 on build 3763 (production), open, test: not checked — [Play ANR] `BinderProxy.transactNative`.
- #1000 on build 3763 (production), open, test: not checked — [Play ANR] `MessageQueue.nativePollOnce`, executing service `BayaanLibraryService`.
- #1010 on build 3763 (production), open, test: not checked — [Play ANR] `RenderableView.draw`, no focused window.
- #1011 on build 3763 (production), open, test: not checked — [Play ANR] `art::DumpNativeStack`, executing service `BayaanLibraryService`.
- #1012 on build 3763 (production), open, test: not checked — [Play ANR] `BayaanLibraryService.<init>`.
- #1013 on build 3763 (production), open, test: not checked — [Play ANR] `MainApplication.onCreate`, main thread waiting for too long.
- #1018 on build 3763 (production), open, test: not checked — [Anomaly] Freezes (ANR) WORSE on Android.

## Failure budget

Windows: 2026-11-06 to 2026-11-12, then 2026-11-13 to 2026-11-19 (`node scripts/failure-budget.mjs`).

| Task | Bad / lines (older) | Bad / lines (newer) | Days with no line | Verdict |
|---|---|---|---|---|
| auditor | 0 / 9 | 0 / 6 | 0, 2 | OK |
| autoSprint | 3 / 8 | 4 / 6 | 0, 1 | over budget this week |
| drafts | 0 / 7 | 0 / 7 | 0, 0 | OK |
| promoter | 3 / 4 | 0 / 1 | - | OK |
| retro | 0 / 0 | 0 / 1 | - | OK |
| steward | 0 / 46 | 0 / 38 | 0, 0 | OK |
| triage | 0 / 10 | 0 / 10 | 0, 0 | OK |
| upstreamSteward | 0 / 1 | 1 / 2 | - | over budget this week |

No task is over its budget two weeks in a row, so no task is turned off. The autoSprint
is at 3 of 8 (38%) in the older week: under half.

## Hygiene (even weeks)

- hygiene: next week (W47 is odd).

## Last week's proposals

- PR #929 (the W46 page and three changes to this routine: page-by-page card reads, a `pipeline` mark for escaped defects, fetch every branch before the hygiene audit): open (draft since 2026-11-14, not merged). No owner-queue item names it.

## The three worst things

1. 20 defects escaped on Android production 3763 this week (last week: 3 on production), most of them ANRs in app start and `BayaanLibraryService`, and Play vitals now reports "[Anomaly] Freezes (ANR) WORSE on Android" (#1018). None has a fix.
2. The Mac disk floor stopped the iOS half of three auto-sprints (11-14: 21 GB; 11-16: 26 GB; 11-17: 13 GB; floor 28 GB), the second week in a row that it is the main failure cause (W46 worst thing 1). PR #954 (a smaller floor for the iOS half) merged on 11-18; the 11-19 run then finished both halves.
3. Three PRs wait only for an owner merge and block the pipeline: #990 ("Held for the owner ... reply `Merge 990`"; #1008: "your 'Merge 990' reply has no run that acts on it"), which deadlocks every auto-sprint on the upstream sync #972 (#1016; 11-20 SKIPPED); #977, so "prod-close cannot close the 18 fixed issues" (#1002); and last week's retro PR #929, so none of its three changes landed.

## The three best things

1. The Release Auditor did not pass an untested build: 4593 was NOT READY because "No Android device was attached to the Mac". After the devices came back (#950), 4644 was READY: "Every gate passed on the candidate commit, on the Pixel 3, the Galaxy A10s and the test iPhone."
2. The Promoter published 4644 in 47 minutes ("promotion: STARTED" 11-17T16:11Z, "promotion: DONE public-beta 4644 ... TestFlight Public Beta APPROVED, Play beta IN_REVIEW" 16:58Z), with no failed run (W46: 3 failed Promoter runs).
3. Triage and drafts were DONE on 7 of 7 days, and the Steward finished 38 runs with no failure. Auto-sprint 4910 ran "31 Stage 2 agent cases, 0 FAIL" and reached internal testing on both stores (PR #990).

## Proposed changes (at most three, in the draft PR)

| # | Kind | Change | Evidence line |
|---|---|---|---|
| 1 | routine | `.claude/routines/qariah-weekly-retro.md` new step 5c: file one owner-queue action item (P2, key `retro-pr-<week>`) for the retro PR, so the Steward can escalate it; the hard rule names this write | "PR #929 ... open (draft since 2026-11-14, not merged). No owner-queue item names it." |

Not in this PR (no allowed kind): `scripts/run-health.mjs` does not check the Auditor, so
the missing Auditor days 11-14 and 11-19 got no alert. The Steward or a sprint can add it.
