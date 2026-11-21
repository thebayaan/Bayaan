# Pipeline retro — week 2026-W46 (2026-11-07 to 2026-11-14)

Written by the routine `qariah-weekly-retro` on 2026-11-14 from the Daily card (#510), the
run-health alerts (#521), the owner-queue issues, `scripts/escaped-defects.mjs`,
`scripts/failure-budget.mjs`, `scripts/hygiene-sweep-audit.mjs` and `planning/auto-sprints/`.

## The numbers

| Metric | This week | Last week |
|---|---|---|
| Escaped defects (on a READY build / on production) | 4 (1 / 3), 2 of them pipeline: #835, #907. App defects: 2 (0 / 2) | 1 (0 / 1) |
| Scheduled runs: DONE / SKIPPED / STOPPED-LIMIT / FAILED / missing | 72 / 6 / 0 / 7 / 0 (without the 49 Steward lines: 23 / 6 / 0 / 7 / 0) | 13 / 6 / 0 / 1 / 4 |
| Audit verdicts: READY / NOT READY | 2 (4487, 4554) / 4 (3936, 3953, 4476, 4533) | 0 / 2 |
| Public betas published / production releases | 1 full (4554, by the Promoter) + 4487 on Play only / 0 by the pipeline (iOS hotfix 3.2.4 (3774) submitted for review by hand, 11-07) | 1 / 1, both by hand |
| Owner-queue items sent / acted / open | 30 / 24 / 6 | not built yet |
| Hotfix: stop → `go prod` → DONE | stop 11-07T03:41Z (`owner-reply: pause ios`, #763); no `go prod` in the window | no hotfix |
| Auto-sprint plans / builds | 1 (2026-11-09) / 1 (4483) | 1 / 1 (3813) |

Sources. Runs: the `run-health` lines on #510 since 2026-11-07T00:00Z (111 comments). Three
triage lines were posted twice within one minute (11-07, 11-08, 11-13); each pair counts as
one run. The Steward lines that repeat are separate runs at different times.

| Task | DONE | SKIPPED | FAILED | Missing |
|---|---|---|---|---|
| triage (cloud, daily) | 7 | 0 | 0 | 0 |
| drafts (daily) | 7 | 0 | 0 | 0 |
| autoSprint (daily) | 1 (11-09, build 4483) | 3 (11-07, 11-08, 11-12) | 4 (11-10, 11-11 twice, 11-13) | 0 |
| auditor (daily) | 6 | 3 (11-10, 11-11, 11-12 second) | 0 | 0 (11-13 is not due yet) |
| promoter | 1 (11-12, 4554) | 0 | 3 (11-10, 11-11 twice) | — |
| steward (every 4 h) | 49 | 0 | 0 | — |
| upstreamSteward (weekly) | 1 | 0 | 0 | — |
| retro | no line for the W45 page (written by hand on 11-06) | | | |

## Failed and missing runs

- task=autoSprint date=2026-11-10: FAILED (42 calls, 35 min) — the 28 GB build floor (#844 names 11-10).
- task=autoSprint date=2026-11-11 (23:12Z, 17 calls, 1 min): FAILED — the 28 GB build floor (#844 names 11-11).
- task=autoSprint date=2026-11-11 (05:02Z on 11-12, 74 calls, 57 min): FAILED — reason not recorded (#521 alert names no cause).
- task=autoSprint date=2026-11-13: FAILED — the build floor: 14 GB free, 23 GB after the purge; DerivedData kept because an `xcodebuild` ran (#844).
- task=promoter date=2026-11-10 (23:10 PT): FAILED — the build floor, 1 GB short (#849).
- task=promoter date=2026-11-11 (08:10 PT): FAILED — the build floor, 13 GB free, 15 GB short (#849).
- task=promoter date=2026-11-11 (21:54 PT): FAILED — `testflight-public-beta.mjs` gets no App Store Connect key names in a scheduled shell; 4487 reached Play beta but not the TestFlight Public Beta group (#865, #866).
- No missing run of a daily task.

## NOT READY verdicts

- 3936 (`50da4e0c`, 11-07): the iPhone gates did not run: the test iPhone was stuck in Setup Assistant at "Create an iPhone Passcode" (#780).
- 3953 (`093646df`, 11-08): the disk floor failed before the build step: 17 GB free, a build needs 28 GB.
- 4476 (`4a9362c1`, 11-09): Gate 8 failed: the privacy site PR Qariah/qariah-landingpage#10 was not merged (#821).
- 4533 (`e6dacb7b`, 11-12): Gate 8 failed (#878, the privacy policy did not name the follow-along notification); the run also stopped at the account usage limit before Gates 3 and 4 ended.

## Escaped defects

- #835 on build 4487 ([READY](https://github.com/omar-zarka/qariah-v2/issues/510#issuecomment-6760476822)), open, test: not checked — pipeline: "Audit 4487 F3: the auditor skill's --reply step is blocked by the publish guard".
- #907 on build 3763 (production), open, test: not checked — pipeline: "Triage scripts: skip v1 Sentry issues; count every signed-in event".
- #926 on build 3763 (production), open, test: not checked — [Sentry QARIAHV2-83] SyntaxError: JSON Parse error: Unexpected end of input.
- #927 on build 3763 (production), open, test: not checked — [Play ANR] `NativeProxy.synchronouslyUpdateUIProps` input dispatching timed out.
- No issue has a `fixed-in:` label or a `fixed-in-stamp` comment, so no fix PR was checked.
- Not counted: #763 (the iOS 3772 playback hang, P0, `fixed-in:3774`) was filed on 2026-11-06. The W45 window ended 11-05 and this window starts 11-07, so no retro counts it.

## Failure budget

Windows: 2026-10-30 to 2026-11-05, then 2026-11-06 to 2026-11-12 (`node scripts/failure-budget.mjs`).

| Task | Bad / lines (older) | Bad / lines (newer) | Days with no line | Verdict |
|---|---|---|---|---|
| auditor | 0 / 5 | 0 / 9 | 3, 0 | OK |
| autoSprint | 1 / 4 | 3 / 8 | 3, 0 | OK |
| drafts | 0 / 4 | 0 / 7 | 3, 0 | OK |
| promoter | 0 / 0 | 3 / 4 | - | over budget this week |
| steward | 0 / 0 | 0 / 46 | 7, 0 | no line in a window |
| triage | 0 / 6 | 0 / 10 | 1, 0 | OK |
| upstreamSteward | 0 / 0 | 0 / 1 | - | OK |

No task is over its budget two weeks in a row, so no task is turned off. The promoter is
over budget this week only: two failures are the disk floor, one is the ASC key names (#865,
closed 11-12). The triage line count (10 for 7 runs) includes the duplicate lines.

## Hygiene (even weeks)

- LOW branches: 151 of 153 findings are "Unfetched branch": the cloud clone has one remote
  branch, so the stale-branch checks did not run — fix: change 3 (fetch every branch before the audit).
- LOW upstream: the audit could not read the open PRs of thebayaan/Bayaan (this session's
  GitHub scope is `omar-zarka/qariah-v2` only) — no fix; the Upstream Steward reads them.
- Forward-port debt (`bash scripts/forward-port-debt.sh`): PASS on `release/3.2.0-pre-sdk56`,
  `hotfix/3.2.0-anr-splash` and `hotfix/3.2.3-ios-hang`.
- CLAUDE.md: 32 KB, 1 full dated entry, collapsed and consolidated. No mechanical fix needed.

## Last week's proposals

The W45 page put its three proposals in no PR ("These three are proposals. They are not in the PR that adds this page").

- 1 (the usage-limit alert in `scripts/run-health.mjs`, a `STOPPED-LIMIT` line from `run-start.sh`): not done — no match for `usage limit` or `rate_limit` in either script.
- 2 (the Mac's free disk against `diskFloorGB.build` on the card, an escalation the morning after a floor stop): partly — `scripts/lib/owner-actions.mjs` has the `disk-for-shipping` check, and the owner queue escalated the floor four times (#799, #844, #849, #864). The floor still stopped five runs and one audit.
- 3 (a rule for an owner reply in the auditor session): not in the skill. The `RUN OVER` write block of the run-limits hook (Always-on rules, 2026-11-04) covers the case.

## The three worst things

1. The Mac disk floor stopped five of the seven failed runs (autoSprint 11-10, 11-11, 11-13; promoter 11-10, 11-11 08:10 PT), made audit 3953 NOT READY ("17 GB free, a build needs 28 GB"), and needed four owner-queue items (#799, #844, #849, #864); #844 is still open. Last week's proposal 2 named the same cause.
2. The approved public beta 4487 (`owner-reply: go public-beta 4487`, 11-10T17:52Z) never reached the TestFlight Public Beta group: three Promoter runs failed in two days ("NOT in the Public Beta group: testflight-public-beta.mjs gets no App Store Connect key names in a scheduled shell"). The first full publish came with 4554 at 11-13T02:44Z.
3. No proposal of last week went into a PR, and proposal 1 has no code at all. The retro's changes only count when they land in a pull request.

## The three best things

1. The Release Auditor stopped two candidates on Gate 8 before READY (4476: the privacy site PR was not merged, #821; 4533: the privacy policy did not name the follow-along notification, #878). Both blockers were fixed, and 4487 and 4554 passed every gate on all three devices.
2. The Promoter published 4554 on both stores in 36 minutes from its start ("promotion: STARTED" 02:08Z, "promotion: DONE public-beta 4554 ... TestFlight Public Beta, review APPROVED; Play beta IN_REVIEW" 02:44Z), 39 minutes after the owner's reply.
3. No daily run was missing this week (W45: 4 missing). Triage and drafts were DONE on 7 of 7 days, and the Steward finished 49 runs with no failure.

## Proposed changes (at most three, in the draft PR)

| # | Kind | Change | Evidence line |
|---|---|---|---|
| 1 | routine | `.claude/routines/qariah-weekly-retro.md` step 3: read the card comments page by page (`&page=N`) and never with `--paginate` | this run: `gh: Numeric-ID repository paths (repositories/{id}/...) are not supported through this proxy ... (HTTP 403)` on the second page |
| 2 | routine | `.claude/routines/qariah-weekly-retro.md` input 3: mark a script, skill or routine issue as `pipeline` and keep it out of the escaped-defect number | `#835 build 4487 ... Audit 4487 F3: the auditor skill's --reply step is blocked by the publish guard`; `#907 build 3763 ... Triage scripts: skip v1 Sentry issues` |
| 3 | routine | `.claude/routines/qariah-weekly-retro.md` input 9: fetch every origin branch before `hygiene-sweep-audit.mjs` | 151 of 153 hygiene findings: `Unfetched branch: ... exists on origin but has no local remote-tracking ref — not audited` |
