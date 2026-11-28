<!-- retro v1 week=2026-W48 status=done -->
# Pipeline retro — week 2026-W48 (2026-11-21 to 2026-11-28)

Written by the routine `qariah-weekly-retro` on 2026-11-28 from the Daily card (#510), the
run-health alerts (#521, #1198, #1233), `scripts/escaped-defects.mjs`, `scripts/failure-budget.mjs`,
`scripts/digest-week.mjs`, `scripts/lessons.mjs`, `planning/auto-sprints/` and `planning/digests/`.

Script faults of this run: `scripts/check-fix-has-test.mjs` uses GraphQL and the cloud proxy
refuses it (`HTTP 403: GitHub GraphQL is not available`); this run read the PR files with REST
instead (proposal 2). `hygiene-sweep-audit.mjs` could not read the Bayaan PRs (no access in the
cloud session).

## The numbers

| Metric | This week | Last week |
|---|---|---|
| Escaped defects (on a READY build / on production) | 10 (1 / 9), 0 pipeline | 20 (0 / 20) |
| Scheduled runs: DONE / SKIPPED / STOPPED-LIMIT / FAILED / missing | 68 / 1 / 0 / 5 / 1 (without the 39 Steward lines: 29 / 1 / 0 / 5 / 1) | 59 / 5 / 0 / 4 / 3 |
| Audit verdicts: READY / NOT READY | 0 / 7 (4924, 4956, 4962, 4983, 5020, 5049, 5159) | 1 / 1 |
| Public betas published / production releases | 0 / 1 (Android 3.2.5 vc4924, calendar ramp from 11-21) | 1 / 0 |
| Owner-queue items sent / acted / open | 38 / 37 / 1 (#1196) | 28 / 25 / 3 |
| Hotfix: stop → `go prod` → DONE | no hotfix this week | none |
| Auto-sprint plans / builds | 2 plans (11-21, 11-24) / 2 internal betas (5004 on 11-24, iOS 5140 on 11-27) | 5 / 2 |
| PRs by lane: session / train / records | 57 / 0 / 11 | — |
| PRs by gate: with a Verification block / without | 26 / 42 | — |
| Owner messages per day (the dream record) | not read (`digest-week.mjs`: not read) | — |
| Owner queue: items asked / median hours to answer | 36 / 3.7 | — |
| Disk low-water events (a run under its disk floor) | 7 | — |
| Device-presence misses | 1 | — |
| `rate_limit` stops | 1 | — |
| Daily digests written / days | 4 / 7 (11-24, 11-25, 11-26, 11-27; the lane started 11-24) | — |
| Lessons: sentence / guarded / proven / retired | 19 / 3 / 0 / 0 (after this PR; 1 escalated: L-002) | — |

Run counts by task (date field 2026-11-21 to 2026-11-27, 7 duplicate lines removed):
triage 7 DONE; drafts 7 DONE; autoSprint 2 DONE, 1 SKIPPED (11-22), 4 FAILED, 1 missing (11-21);
auditor 6 DONE, 1 FAILED; steward 39 DONE; upstreamSteward 2 DONE; worker 3 DONE; digest 2 DONE;
promoter 0 lines (no READY verdict, so nothing to promote).

## Failed and missing runs

- task=autoSprint date=2026-11-21: missing — reason not recorded (`planning/auto-sprints/2026-11-21-plan.md` "Outcome: Open. Filled in at the close."; alert on #521 of 11-23).
- task=autoSprint date=2026-11-23: FAILED (25 calls, 3 min) — iOS `pod install` failed on the `onnxruntime-c` pod before a build (#521, comment of 11-25).
- task=autoSprint date=2026-11-25: FAILED (15 calls, 2 min) — the disk floor: 14 GB free, a build needs 28 GB (#1198).
- task=autoSprint date=2026-11-26: FAILED (build 5140, 60 min) — "Train 2026-11-26: iOS not uploaded, disk 11 GB below the 15 GB build-ios floor" (#1197).
- task=autoSprint date=2026-11-27 (second train): FAILED (build 5168, 115 min) — "Train 2026-11-27-2: iOS not shipped, build-ios disk floor (7 GB of 15 GB)" (#1230).
- task=auditor date=2026-11-26: FAILED (50 calls, 44 min, `stop=rate_limit`) — "Auditor 2026-11-26: no verdict, the run stopped on rate_limit" (#1201).

## NOT READY verdicts

- 4924 (`442bcbc05`, 11-21): disk floor (18 GB of 28 GB, #1026), and Gate 6 field health FAIL "4910 user 96.00%, 4920 user 98.15%, below the gate".
- 4956 (`8307e4629`, 11-22): "The disk floor check failed before the build step" (21 GB of 28 GB, #1042).
- 4962 (`8e001bbb9`, 11-23): "The iOS `pod install` fails (F1, #1065), and the publish guard refuses the Auditor's Android build (F2, #1066)."
- 4983 (`81a52bca4`, 11-24): "The Pixel 3 and the Galaxy A10s were not attached, so the Android gates did not run, and two internal betas are below the crash-free gate" (#1099, #1100).
- 5020 (`7df04bf53`, 11-25): "The Mac has 11 GB free. A build needs 28 GB" (#1135).
- 5049 (`3f36f48d0`, 11-26): "The run stopped at the disk floor, before Gate 1" (9 GB free, #1153).
- 5159 (`7bb8408ba`, 11-28): "Gate 1 (a guard-hook test isolation fault), Gate 5 (one evidence claim has no install record), and Gates 9 and 10 did not fully run" (#1236, #1238, #1239, #1240).

## Escaped defects

- #1055 on build 3772 (production), fixed-in:4924, test: yes (PR #798 has `patches/__tests__/skia-memory-pressure.test.ts`) — [Sentry QARIAHV2-7C] EXC_BAD_ACCESS OOM.
- #1060 on build 3772 (production), open, test: not checked — [Sentry QARIAHV2-6Q] playback-killed-in-background.
- #1061 on build 3772 (production), open, test: not checked — [Sentry QARIAHV2-7R] splash-hide-timeout.
- #1071 on build 3772 (production), open, test: not checked — [Sentry QARIAHV2-7K] boot-not-completed.
- #1072 on build 3772 (production), open, test: not checked — [Sentry QARIAHV2-3F] playback-no-audio.
- #1073 on build 3772 (production), closed not_planned (designed out-of-space signal), test: not checked — [Sentry QARIAHV2-7J] persist-write-failed.
- #1080 on build 3772 (production), closed not_planned, test: not checked — [Sentry QARIAHV2-8R] SSL error on fetch.
- #1139 on build 4644 (READY 2026-11-16), open, test: not checked — [Sentry QARIAHV2-90] App Hang 3.0–4.2 s.
- #1219 on build 4924 (production), open, test: not checked — [Sentry QARIAHV2-96] RuntimeException: disposed object.
- #1235 on build 4924 (production), open, test: not checked — [Release health] 3.2.5+4924 below gate, 96.00% sessions / 95.65% users.

## Failure budget

Windows: 2026-11-14 to 2026-11-20, then 2026-11-21 to 2026-11-27.

| Task | Bad / lines (older) | Bad / lines (newer) | Days with no line | Verdict |
|---|---|---|---|---|
| auditor | 0 / 6 | 1 / 7 | 2, 0 | OK |
| autoSprint | 3 / 6 | 4 / 7 | 1, 1 | TURN OFF (over budget twice) |
| digest | 0 / 0 | 0 / 1 | - | OK |
| drafts | 0 / 7 | 0 / 8 | 0, 0 | OK |
| promoter | 0 / 1 | 0 / 0 | - | OK |
| retro | 0 / 1 | 0 / 0 | - | OK |
| steward | 0 / 38 | 0 / 41 | 0, 0 | OK |
| triage | 0 / 9 | 0 / 9 | 0, 0 | OK |
| upstreamSteward | 1 / 2 | 0 / 2 | - | OK |
| worker | 0 / 0 | 0 / 3 | - | OK |

- autoSprint TURN OFF — cause: the Mac disk floor stopped the iOS half in 3 of the 4 FAILED runs of this week (11-25 14 GB, #1198; 11-26 11 GB, #1197; 11-27-2 7 GB, #1230) and in 3 of the 3 FAILED runs of last week; the fourth (11-23) was a `pod install` fault on `onnxruntime-c`. Step 5b applied `off:autoSprint`.

## Hygiene (even weeks)

- MEDIUM branches: 93 stale branches (older than 30 days, for example `qariah/boot-freeze-instrumentation-beta` 164 d) — no fix in this PR: a branch delete is not one of the allowed changes; the owner or a hygiene session decides.
- LOW GitHub: the audit could not read the open PRs of thebayaan/Bayaan from the cloud session — no fix (session scope).
- Forward-port: `scripts/forward-port-debt.sh` PASS: "no fix/feat/perf commit sits on origin/hotfix/3.2.3-ios-hang only since 14 days ago."
- Digest: the digest of 2026-11-26 (PR #1209) names `L-023` "already in the ledger", but `docs/operations/lessons.ndjson` on `qariah-main` ends at L-022 — no fix in this PR (the digest writer, not the retro, must add the lesson).
- No mechanical hygiene commit this week.

## Last week's proposals

- PR #1019 (the W47 page and step 5c: an owner-queue item for each retro PR): merged 2026-11-21.
- PR #929 (the W46 page and three routine changes): merged 2026-11-21.

## Lessons

- L-002 The disk floor stops a run: guarded (this PR records the Disk Janitor, `scripts/disk-janitor.mjs` + its test, merged 2026-11-26), 7 occurrences (+1 this week, from #1197 and #1230 after the guard, and the audits #1026, #1042, #1135, #1153). **ESCALATED 2026-11-27**: it recurred after its guard merged.
- L-001 Work bypasses the sprint rules: sentence, 2 occurrences (digests 11-24 "16 of 16 merged PRs had no Verification block", 11-25 "7 of 7").
- L-005 A run finds a missing device only when it needs it: sentence, 5 occurrences (+1: audit 4983, #1099; digest 11-27, #912).
- L-006 The usage limit stops a scheduled run: sentence, 5 occurrences (+1: auditor 11-26, #1201).
- L-011 A defect escapes on a READY or production build: sentence, 3 occurrences (+1: 9 production escapes, #1235).
- NEEDS-GUARD (no new occurrence found this week): L-013, L-014, L-015, L-016, L-017, L-018, L-021.
- Digest findings that name a new lesson (digest 11-27, close notes on #1227, #1226, #1217, #1214, #1213, #1202, #912): not added here; each is a one-off session lesson with no second occurrence.

## The three worst things

1. The disk floor (L-002, ESCALATED) stopped 4 of the 7 audits (4924, 4956, 5020, 5049) and 3 trains, and 2 of those trains ran after the Disk Janitor merged: "Train 2026-11-26: iOS not uploaded, disk 11 GB below the 15 GB build-ios floor" (#1197) and "Train 2026-11-27-2: iOS not shipped, build-ios disk floor (7 GB of 15 GB)" (#1230). It is the main failure cause for the fifth week in a row, and it turns autoSprint off this week.
2. No build was READY in the whole week: 7 NOT READY verdicts, 0 public betas. The last public beta is still 4644 (2026-11-17), and audit 5159 counts "476 app paths changed" since then.
3. Android production 3.2.5 vc4924 ramps since 11-21 although audit 4924 of 11-21 was NOT READY on Gate 6 field health; on 11-28 #1235 reports "3.2.5+4924 below gate — 96.00% sessions / 95.65% users" (L-011).

## The three best things

1. Both earlier retro PRs merged on 2026-11-21 (#929, #1019), so every proposal of W46 and W47 landed, and step 5c now files an owner-queue item for each retro PR.
2. Triage 7 of 7, drafts 7 of 7 and the Steward 39 of 39 runs were DONE; the owner queue got 38 items and closed 37 (median 3.7 h to answer).
3. The Auditor caught faults before a READY: on 5159 it ran the builds "well on all three devices" and still held the verdict on a guard-test isolation fault and an evidence claim with no install record (#1236, #1238). The 11-24 train shipped 5004 to both stores with SMOKE 4/4 on the Pixel 3, the Galaxy A10s and the test iPhone.

## Proposed changes (at most three, in the draft PR)

| # | Kind | Change | Evidence line |
|---|---|---|---|
| 1 | lessons ledger (guard record) | `docs/operations/lessons.ndjson`: `lessons.mjs guard L-002` names the Disk Janitor and its test, so the recurrence after it is visible as ESCALATED; occurrences added to L-002, L-005, L-006, L-011 | "Train 2026-11-26: iOS not uploaded, disk 11 GB below the 15 GB build-ios floor" (#1197), after `4e07d8428 feat(disk): the Disk Janitor of Graph v2 (W1)` |
| 2 | routine | `.claude/routines/qariah-weekly-retro.md` input 3: read the fix PR's files with REST, not `check-fix-has-test.mjs` (GraphQL) | "fix-has-test: no PR to check (HTTP 403: GitHub GraphQL is not available from Claude Code sessions ...)" |
