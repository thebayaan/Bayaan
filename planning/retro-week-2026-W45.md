# Pipeline retro — week 2026-W45 (2026-10-30 to 2026-11-05)

Written by hand on 2026-11-06 (the first page; the routine `qariah-weekly-retro` writes the
next ones) from the Daily card (#510), the run-health alerts (#521), the scheduled-task run
lists, the cloud routine's run log, `scripts/escaped-defects.mjs --since=2026-10-30
--until=2026-11-05` and `planning/auto-sprints/`.

## The numbers

| Metric | This week | Last week |
|---|---|---|
| Escaped defects (on a READY build / on production) | 1 (0 / 1): #730 on 3763 | — |
| Scheduled runs: DONE / SKIPPED / STOPPED-LIMIT / FAILED / missing | 13 / 6 / 0 / 1 / 4 | — |
| Audit verdicts: READY / NOT READY | 0 / 2 (3817, 3898) | — |
| Public betas published / production releases | 1 / 1, both by hand (3763 on 10-30; 3.2.3 on 11-01), none by the Promoter | — |
| Owner-queue items sent / acted / open | not built yet (PR #757 is a draft) | — |
| Hotfix: stop → `go prod` → DONE | no hotfix this week | — |
| Auto-sprint plans / builds | 1 (2026-11-03) / 1 (3813, both stores) | — |

The run lines, by task, dates 2026-10-30 to 2026-11-05 (a line is one `run-health` comment
on #510):

| Task | DONE | SKIPPED | FAILED | Missing | Minutes (min–max) |
|---|---|---|---|---|---|
| triage (cloud, daily) | 6 | 0 | 0 | 1 (11-05) | 3–6 |
| drafts (Mac 1pm; enabled again 11-01) | 4 | 0 | 0 | 1 (11-05) | 1–84 |
| autoSprint (Mac 3pm; enabled again 11-01) | 1 (11-03, build 3813) | 2 (11-01, 11-04) | 1 (11-02) | 1 (11-05) | 1–90 |
| auditor (Mac 9:30pm) | 2 (11-03, 11-04) | 3 (11-01; 11-02 twice) | 0 | 1 (11-05) | 0–47 |
| promoter (Mac, every 2 h) | 0 | 0 | 0 | 0 lines in 7 days | — |

## Failed and missing runs

- task=autoSprint date=2026-11-02: FAILED — the Mac had 15 GB free and the build floor is
  28 GB (`diskFloorGB.build`); the run stopped before any build (task run summary).
- task=triage date=2026-11-05: missing — the cloud session was refused at its first call:
  `rate_limit: rejected (seven_day)`, "You've hit your weekly limit · resets 12pm (UTC)"
  (routine run log, session `cse_01Fmi1Xp9TPgegTg8Y7WfKy9`, 20:09 UTC).
- task=drafts date=2026-11-05: missing — the Mac task failed at 21:02 UTC with the same
  weekly limit (task run `local_91e69e98…`).
- task=autoSprint date=2026-11-05: missing — the same weekly limit at 23:20 UTC (task run
  `local_aa5cab6f…`).
- task=auditor date=2026-11-05: missing — the same weekly limit at 05:31 UTC on 11-06 (task
  run `local_0f8c79aa…`).
- The run-health alert of 2026-11-05 on #521 names the three missing lines (card, triage,
  drafts) but not the cause: it cannot read the limit, so a person had to open four run
  logs to find one cause.
- promoter: no line in the week. The task fires nine times a day and ends with no
  `run-health` line when no owner reply exists. By design or not: not checked.

## NOT READY verdicts

- 3817 (`b00020fb`, 2026-11-03 21:30–22:25 PT, 47 minutes): Gate 9 failed. Apple approved
  3.2.3 and closed its TestFlight train, so the candidate is 3.2.4, and `data/changelog.json`
  had no 3.2.4 entry. Every device gate passed on all three devices.
- 3898 (`4672fd92`, 2026-11-04 21:30–21:50 PT, 4 minutes): the disk floor failed. The Mac had
  21 GB free and a build needs 28 GB, so no audit tree, no build and no device gate ran.

## Escaped defects

- #730 on build 3763 (production since 2026-11-01; `docs/operations/active-rollout.json`),
  reported 2026-11-02, fixed-in:3813 (stamped 2026-11-04T00:39Z), test: yes
  (`components/share/__tests__/rewayahVerseSelection.test.ts` in PR #737) — Copy and Share
  as Text put raw HTML in a verse with a footnote.
- 21 issues of the window name no trusted build (most name an internal beta or no build
  at all), so they do not count. #763 ([Anomaly] Freezes (ANR) WORSE on iOS, build 3772) was
  filed on 2026-11-06, after the window; it is the first escaped defect of week 46.

## Last week's proposals

- None: this is the first page.

## The three worst things

1. One weekly usage limit took out all four runs of 2026-11-05 (triage, drafts, auto-sprint,
   auditor) at their first call, and the pipeline reported it as three unexplained missing
   lines (#521, 2026-11-06T03:31Z). The limit is one cause with four symptoms, and nothing
   in the pipeline names it.
2. Two audits in a row said NOT READY for reasons outside the app: no 3.2.4 release notes
   (3817, 11-03) and 21 GB of disk against a 28 GB floor (3898, 11-04). The disk floor also
   failed the 11-02 auto-sprint (15 GB). So the Promoter published nothing this week, and
   the two public-beta days of the cycle passed with no candidate.
3. The Release Auditor session of 2026-11-03 merged the fix for its own NOT READY (PR #753,
   the 3.2.4 changelog, merged 2026-11-05T05:10Z by the owner's login from that session). The
   skill says "Do not fix anything in this run: a fix is a new commit and a new audit"; the
   merge came in the owner-reply part of the session, where the daily-triage pattern allows
   a merge on "merge <n>". The auditor and the fixer were the same session for one night.

## The three best things

1. The first real audit (3817, 11-03) installed the candidate fresh on the Pixel 3, the
   Galaxy A10s and the test iPhone, passed every device gate, and still said NOT READY on
   the release-notes gate, inside its limits (47 minutes, 100 calls of 500). The gate
   stopped a public beta with no "What's new" text.
2. The auto-sprint of 11-03 adopted three loop drafts (#735, #737, #738), each with a Jest
   test (`check-fix-has-test.mjs` PASS on all three), shipped internal beta 3813 on both
   stores and stamped `fixed-in:3813` on #730, #731 and #732, in 90 minutes and 168 calls
   of 350.
3. The cloud triage ran six days of seven in 3 to 6 minutes and 19 to 38 calls, and the
   run-health watchdog reported every missing or failed line within a day (#521 comments
   of 11-04 and 11-06).

## Proposed changes (at most three, in the draft PR)

These three are proposals. They are not in the PR that adds this page (that PR builds the
routine and the scripts); the first routine run, or the owner, takes them up.

| # | Kind | Change | Evidence line |
|---|---|---|---|
| 1 | check | `scripts/run-health.mjs`: when every task of one date is missing, the alert says "all runs of <date> are missing: check the weekly usage limit first (routine log `rate_limit: rejected`)", and `run-start.sh` posts a `STOPPED-LIMIT` line when the session's first call is refused, so a limit is one line, not four missing ones | four missing lines on 2026-11-05, all `You've hit your weekly limit` |
| 2 | check | the daily card prints the Mac's free disk against `diskFloorGB.build`, and the owner queue (PR #757) escalates "free N GB" the morning after a floor stop, before the 3pm run | autoSprint 11-02 FAILED at 15 GB; audit 3898 NOT READY at 21 GB; floor 28 GB |
| 3 | skill | `qariah-release-auditor`: a rule for an owner reply in the auditor session (the skill has none today): open the fix PR, never merge it; the next audit audits the new commit | PR #753 merged 2026-11-05T05:10Z from the auditor session of 11-03 |
