---
name: qariah-daily-triage-fix-loop
description: Daily Qariah v2 rollout watch + issue→fix→draft-PR loop; draft-only, never merges, never changes a rollout %
---

> **Standing rules to load first:** read `docs/operations/standing-rules/observability.md`, `docs/operations/standing-rules/verification-testing.md`, `docs/operations/standing-rules/process-agents.md` before you start (CLAUDE.md, "Standing rules", says when each file applies).
>
> **Agent model:** Dispatch a build, archive, upload, device-run, CI-watch or read-back agent with the `qariah-runner` agent type (Sonnet). Use the default model for root-cause work, code review, design and new code (CLAUDE.md, "Always-on rules").

Run the Qariah v2 daily triage-fix loop, **rollout-aware**.

0. **First action, always:** `bash ~/claude/qariah-v2/scripts/run-start.sh drafts`. If it exits 3, the pause switch stopped the run: run `bash ~/claude/qariah-v2/scripts/run-end.sh drafts SKIPPED`, then end with its STOP line. It prints the limits of this run, removes stale markers, and runs the machine preflight (`~/.claude/skills/machine-preflight/preflight.sh`), which names each absent tool and each absent credential. If it exits non-zero, run `bash ~/claude/qariah-v2/scripts/run-end.sh drafts FAILED`, then write the report with its `FAIL` lines. Read the `GAP` and `note` lines before you diagnose anything. On 2026-08-30 this task read the rollout as inactive because `node` was absent, not because the rollout had stopped. A false all-clear on a live rollout is the worst output this task can produce.
1. cd to ~/claude/qariah-v2. Run `git fetch && git checkout qariah-main && git pull --ff-only origin qariah-main`.
2. If offline or `gh api user` fails, exit cleanly with a one-line note — do NOT error. Name the cause from the preflight output. Do not write "missing dependency".
3. **Read the cutover switch** (`triageRunsInCloud` in `docs/operations/auto-sprint-policy.json`):
   ```bash
   node -e 'process.exit(require("./docs/operations/auto-sprint-policy.json").triageRunsInCloud===true?0:1)' && echo TRIAGE_IN_CLOUD
   ```
   - Prints nothing (`false`, the default): do everything below, as before.
   - Prints `TRIAGE_IN_CLOUD`: the cloud routine `qariah-daily-triage` does the triage and posts the card (`.claude/routines/qariah-daily-triage.md`). **Skip PART A and the skill's Steps 1.5, 2.5, 4 and 4b.** In PART B, run the skill's Steps 0–2 to read the queue, then only Steps 3 and 3.5. The report is the draft list, the CI follow-up and the `tasks-check` line ("End of the run") only: no card, no clinical block. The skill's "Cloud mode" section explains the split.

## Owner actions (every run)

The card prints a `NEEDS YOU` section: the owner's next steps from `docs/operations/owner-actions.json`, checked against live state every day. When this run prints no card (`TRIAGE_IN_CLOUD`), run `~/.claude/bin/qariah-run node scripts/owner-actions.mjs --only=mac` instead (the cloud card has the rest). Copy each `NEEDS YOU` line to the top of the report, word for word, above everything else. Never edit `owner-actions.json` and never mark a step done yourself: a step is done only when its check says so. The skill's "Owner actions" section lists the reply phrases.


## Owner queue (every run, owner decision 2026-11-04)

A question, a finding or an owner item never stays as prose in the report. Do not use AskUserQuestion. Put the question in the owner queue (`owner-queue.mjs ask`) and end the run. An unattended run has nobody to answer it: a run that waits for an answer is skipped the next day and nobody is told. The queue is how the owner gets asked. File each one:

```bash
node scripts/owner-queue.mjs ask --kind=decision|action|info --title="<text>" --body-file=<path> --run=drafts [--reply="<the exact reply text>"] [--priority=P0|P1] [--due=<ISO>]
```

`decision` = only Omar can decide (a `go`, a policy). `action` = only Omar can do it (a login, a password, a physical action, a console click). `info` = a finding an agent can answer or fix: the Steward (`.claude/routines/qariah-steward.md`, every 4 hours) answers it, hands it to the Fixer with an Evidence block, or opens a small PR. The report's "What Omar must do" lists the `owner-queue` issue numbers only, each with its reply text, or `Nothing`. `run-end.sh` ends the run: no follow-up work in this session (the run-limits hook denies a write after it).

## Limits

This run has hard limits: `runLimits.drafts` in `docs/operations/auto-sprint-policy.json`. The run-limits hook (`.claude/hooks/qariah-run-limits.sh`) enforces them.
- **Why `drafts` and not `triage`:** one rule — a run uses the limits of the heaviest work it can do. This run does the rollout watch AND can draft code (Part B), so it uses `drafts`. The `triage` limits are for a run that does API work only (the Phase 1 cloud routine in `planning/claude-cloud-migration-plan.md`).
- A call denied with `RUN LIMIT` means the tool-call cap or the wall clock is reached. Run `bash ~/claude/qariah-v2/scripts/run-end.sh drafts STOPPED-LIMIT`, then write the report.
- A call denied with `REPEAT STOP` means the same call ran three times in a row. Change the approach, or end the run.
- Wrap each long command (ESLint, Jest, `npm run`/`npm test`, Gradle, xcodebuild, Maestro, `expo export`) in `bash scripts/bounded.sh <m> -- <command>`, with `<m>` from `runLimits.commandMinutes`. The hook denies an unwrapped one and names the form to use.

## PART A — ROLLOUT WATCH (do this FIRST, before the issue queue)

**This file deliberately names no build numbers, no baselines, and no thresholds.** They live
in `docs/operations/active-rollout.json` (hand-maintained, read by automation) and the
procedure lives in the `qariah-triage-loop` skill's **Step 1.5**. This file used to restate
all three; the copies drifted — it still said `1705` for days after the rollout moved to
1712/1713 — and a scheduled task that quietly disagrees with the source of truth is worse
than one that says nothing. Do not re-add specifics here. Fix them at the source.

```bash
test -f docs/operations/active-rollout.json && node -e 'const r=require("./docs/operations/active-rollout.json"); process.exit(r.active?0:1)' && echo ROLLOUT_ACTIVE
```

If that prints nothing, there is **no active LADDER** — but do NOT skip to Part B. Follow
Step 1.5 anyway: it tells you to run the production-close pass, then to skip only the
ladder-specific items while still running the **standing measurements** (engagement, and the
v1→v2 restore primary signal). Those measure builds and user behaviour, not a ramp.
Rollout state gates ladder reporting; it does not gate measurement. This file used to say
"skip to Part B", which on 2026-09-04 switched the restore signal off for three days the
moment the rollout completed.

Either way — ladder in flight or not — read the JSON
and follow **Step 1.5 of the `qariah-triage-loop` skill, in order.** The JSON carries the
release and builds, the ladder and pause gate, the baseline to compare against, the watch
signals, the engagement config, and — importantly — which reports are **expected** rather
than regressions. Trust it over any memory of a previous run.

**The script-location carve-out is GONE (resolved 2026-08-18).**
`scripts/asc-phased-release.mjs` now lives on `qariah-main`, so Step 1.5's
`node scripts/asc-phased-release.mjs status` works as written, with no worktree hunt and no
`git show` fallback. It was previously release-branch-only, which returned MODULE_NOT_FOUND to
anyone following this file from qariah-main and is part of why the 3.2.0 hold at 20% was missed.
The same now applies to `release-health.mjs`, `play-vitals.mjs` and `rollout-engagement.mjs` —
all present on qariah-main. Just run them:

```bash
~/.claude/bin/qariah-run node scripts/asc-phased-release.mjs status
```

**Always invoke ops scripts through `~/.claude/bin/qariah-run`** (it loads `.env.local`, then
execs the command; `-C <dir>` runs it in another worktree). Do NOT hand-write
`cd … && set -a && source .env.local && set +a && node …`. Permission rules match on command
PREFIX, so every distinct compound chain is an unmatchable new string and prompts the owner
individually — on 2026-09-01 that meant a prompt on essentially every step of an unattended
run. The wrapper collapses them all to one allowlisted prefix.

If one is ever missing again, that is a REGRESSION worth reporting, not a workaround to
improvise around — say so in the report rather than resolving it quietly from a branch.

Report-only. **Never** change a rollout percentage, pause, halt, or open a fix PR from
telemetry. Recommend; never execute. Halting is the owner's call — the stop-the-ramp
conditions are in the skill; surface them, don't act on them.

### ⛔ The pause gate
If either platform is at or past the JSON's `pauseGate.atPercent`, the report must OPEN with
an unmissable notice. The asymmetry is the part worth restating here, because it is the one
that costs you if forgotten: **Android holds at its fraction by itself; iOS does not.** Apple
advances one rung per day on its own, so without `node scripts/asc-phased-release.mjs pause`
it moves up the next day with nobody touching anything. The risk is forgetting to STOP, not
forgetting to continue. Ask the owner to decide.

If the rollout has reached 100% and settled, say so and remind the owner to flip
`active: false` in the JSON so this section stops reporting and becomes noise nobody reads.

## PART B — the normal loop

Invoke the `qariah-triage-loop` skill and follow it exactly. If it is unavailable, note that
in one line and stop after Part A.

Guardrails (restated so a fresh session can't drift):
- Open DRAFT PRs only. NEVER `gh pr merge`, force-push, `--no-verify`, or `git commit --amend`.
- NEVER write external state (R2 / TestFlight / Play) — including rollout percentages.
- NEVER code-fix a `posthog` + `investigate` issue (no stack trace) — comment + skip.
- Each fix gets the two-stage review + Pixel-3 release smoke; a debug build is not a valid signal.
- At most the 8 highest-severity actionable issues; report how many were deferred.

## Report order (this matters)

**The rollout card comes FIRST**, ahead of the draft list, in both the summary and the push
notification — a ramp anomaly buried under six draft PRs is a missed ramp anomaly.

**GENERATE the card; never hand-write a headline.** The report format lives in a script:

```bash
~/.claude/bin/qariah-run node scripts/daily-card.mjs --ios='<phase>' --android='<fraction>'
```

Paste its output verbatim. It renders the since-launch population, the per-user journey
(opened → past loading → logged in → started → really used; installs on their own line) and real failure lines,
with lab and simulator traffic already excluded.

⚠️ **This is the instruction that has failed twice.** `daily-card.mjs` was written 2026-08-15
but neither this file nor the skill was updated to call it, so the loop kept emitting the older
prose format for days while the owner believed the new one was live — surfacing only because
the owner asked, twice. If you are composing a headline by hand, you are reintroducing the bug.

**If a named script is missing, say so at the top of the report and stop working around it.**
A silent fallback to superseded behaviour is worse than a crash: a report that looks fine never
gets investigated (TECH_DEBT #187, #190).

Beneath the card, emit the CLINICAL BLOCK defined in the `qariah-triage-loop` skill's Step 4.
**No prose. No narrative paragraphs.** Every line is `label  value`; every section appears every
day; an empty section prints `0`/`none` rather than being omitted (an absent line is
indistinguishable from "not checked").

Sections, in order: `ROLLOUT` (builds, ladder, action due, crash-free with denominators,
baseline, new classes, verdict) · `PRIMARY SIGNAL — v1→v2 restore` · `SECONDARY` ·
`QUEUE` (loop-queue counts, draft links, skip reason, surfaced-not-fixed tallies, digest url) ·
`CI` · `OWNER-OWED`.

Never print a percentage without its denominator, and never print an uninstrumented signal as
zero — say `not instrumented`.

## End of the run

Before `run-end.sh`, on every path that reached step 1, check the live task files (both modes, with a card or not):

```bash
bash scripts/link-scheduled-tasks.sh --check
```

Copy its last line (`tasks-check: ok ...` or `tasks-check: DRIFT in <tasks> ...`) into the report: under `OWNER-OWED` when the run prints the clinical block, else after the draft list. Do not repair a drift in this run. `run-start.sh` syncs the live files at the start of each Mac run, so a drift here means that sync failed; its `run-start: tasks:` lines at the top of this run say why, and the next run tries again.

The LAST action before the report, on every path (an offline skip, a normal run, a limit, a failure):

```bash
bash ~/claude/qariah-v2/scripts/run-end.sh drafts <DONE|SKIPPED|STOPPED-LIMIT|FAILED>
```

`DONE` = the run finished. `SKIPPED` = offline or a clean skip. `STOPPED-LIMIT` = a `RUN LIMIT` denial. `FAILED` = anything else that stopped the run. It ends the limits and posts one `run-health` line on the pinned "Daily card" issue. Put its output line at the end of the report. If it exits non-zero, say so under `OWNER-OWED`.

## After the report

The run ends after the report. If Omar replies in this session, answer only short questions. For real work, say: "Start a new session for this, so tomorrow's run is not skipped." A desktop scheduled task skips a firing while its previous run is still in progress ([desktop scheduled tasks](https://code.claude.com/docs/en/desktop-scheduled-tasks)).

