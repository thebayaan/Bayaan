# Retro — recurring jobs, 2026-09-13 → 2026-09-27

**Status:** DONE. This retro covers every recurring job for two weeks: 15 triage-loop runs, 16 auto-sprint sessions, the small local tasks, and GitHub Actions.

**What Omar must do:** Nothing for this retro. The migration plan that uses it is `planning/claude-cloud-migration-plan.md`.

**Where each thing is:**
- This file: `planning/retro-automation-jobs-2026-09-27.md`
- Run transcripts: `~/.claude/projects/-Users-agents-claude-qariah-v2/<session-id>.jsonl`
- Last auto-sprint record: `~/claude/qariah-v2/build/auto-sprint-last.json`
- Policy: `docs/operations/auto-sprint-policy.json`

Method: three read-only agents read each run's transcript, the `gh` issue/PR/run history, and the merge log. The scheduler marks every run "succeeded", including two runs that died. That status carries no information, so this retro uses the transcripts only.

---

## 1. Scorecard

| Job | Where | Runs | Result |
|---|---|---|---|
| `qariah-daily-triage-fix-loop` (1pm PT) | local task | 15 | 5 code-fix drafts (#410, #442, #459, #466, #484) = 0.33 per run. 4 ledger drafts. 9 of 15 runs opened no code draft. |
| `qariah-daily-auto-sprint` (3pm PT) | local task | 16 sessions | 5 internal betas shipped (1922, 1930, 1974, 2013, 2025). Only 2 shipped with no owner help (09-10, 09-24). 9 skips. 2 runs died or stalled with no report. |
| `daily-claude-backup` | local task | 15 | All clean. |
| `qariah-biweekly-hygiene-sweep` | local task | 1 | DONE. Found the Xcode licence fault that broke `/usr/bin/git`. |
| `bi-weekly-claude-self-improvement` | local task | 2 | Useful fixes (preflight, 429 audit). The cron is weekly, not bi-weekly. One patch is uncommitted on `ops/audit-partial-audio-429`. |
| `diagnostics-watch.yml` (collectors) | GitHub Actions | 16 | 9 failed on billing (09-15 → 09-23). Green again on the self-hosted runner from 09-24. |
| `publish-trending.yml` | GitHub Actions | 30 | 18 failed on billing. |
| `upstream-sync.yml` | GitHub Actions | 2 | 1 success (filed #440, still open), 1 billing failure. |

Merges into `qariah-main` since 09-10: 5 from the auto-sprint (#406, #411, #445, #468, #485), about 20 by hand.

## 2. What went well

- **Signing and upload never failed.** 0 failures across 5 builds on both stores. The version floor never failed either.
- **The two unattended ships were complete.** Adopt → Tier 1 → review → Tier 2 on both platforms → both internal tracks → merge commit → card.
- **The loop found real bugs** (#457 → #459, #458 → #466, #475 → #484). Its reviewer sent #442 and #466 back for rework before they went out.
- **The publish ceiling held.** No automated run went past internal tracks. The guard hook denied 4 commands (all false positives on the archive-script name). The runs split the command and continued.
- **Device teardown worked** in the 2 runs that booted a simulator.

## 3. What went wrong

### 3.1 The Mac is the single point of failure

Most failures came from the host, not from agent logic.

| Class | Count | Examples |
|---|---|---|
| Disk | every building run; ENOSPC 3 times | 09-10, 09-14 (3.4 GiB mid-Gradle), 09-24 (117 MB mid-iOS build; Bash could not write, recovery through `osascript`). A both-platform gate needs 25–28 GB. The floor is 12 GB. |
| Toolchain | 3 | JDK 17 broken (09-11), Xcode licence not accepted (09-15, also broke `/usr/bin/git`), Xcode 27 auto-install (09-16). **Preflight missed all three at the time.** The 09-17 self-improvement run added checks for all three to `~/.claude/skills/machine-preflight/preflight.sh`. The disk floor is the remaining gap. |
| Machine state | 2 | Mac went to sleep mid-run (09-13). No Pixel attached (09-11). |

### 3.2 Runs die silently

- 09-14: the auto-sprint died at 22:33. The last tool call has no result. PR #443 stayed open.
- 09-22: one Bash call (eslint baseline) hung for **7 hours**. The turn ended with no report and with `.claude/.autonomous-run` still armed. The owner found it the next morning ("so did you publish a new build? or where did the sprint land").
- The scheduler reported both as "succeeded".

### 3.3 The pipeline starves at intake, not at capacity

- From 09-19 to 09-26 every auto-sprint skipped. The 6 actionable issues all sit under `incident:cold-start-hang`, 5 are pinned, and none has an `### Evidence` block. HIGH issue #167 can never enter the queue.
- New work entered only by the owner's hand (#458) or by the Step 2.5 promotion (#475).
- The loop could not tell "quiet" from "starved". On 09-17 it read an empty queue as real while the collectors were dead.

### 3.4 CI dependency stopped both jobs

- GitHub Actions billing failed on 2026-09-14 22:10 UTC.
- The collectors filed **no issue from 09-15 to 09-23**. The loop counted 19–23 unfiled Sentry classes.
- Drafts #456 and #459 stayed red on checks they could not pass. 4 auto-sprints skipped on billing alone.
- The workaround came in two steps: the local-checks fallback (#464, #465) and the self-hosted `qariah-mac` runner (#467, 09-23). The self-hosted runner puts CI on the same Mac as everything else.
- After 09-22 the loop reported the billing state differently each day ("masked", "resolved", "still failing").

### 3.5 Owner sessions take over scheduled sessions

- Owner follow-up happened in 9 of 15 loop runs and 8 of 16 auto-sprint sessions. Four of the sprint follow-ups were fixes to unblock a ship.
- Several sessions ran for 2–3 days (09-11, 09-15, 09-19 → the 3.2.1 hotfix).
- No auto-sprint session exists for 09-13, 09-20 or 09-21. Each gap falls while the previous session was still in owner use. This link is an inference, not proven.
- Parallel owner work edited files inside an auto-sprint worktree (09-16), and one owner session ran `git checkout -- .` and lost 2 unstaged files (09-23).

### 3.6 No budget of any kind

- No turn cap, no token budget, no wall-clock limit on either task.
- No-output loop days still used 33–95 tool calls. Each run loads a 44 KB skill plus an 8 KB task prompt.
- On 09-22 the implementer subagent reported the same result three times before the orchestrator stopped it.
- The 7-hour hung Bash call (3.2) had nothing to stop it.

### 3.7 The loop's own ad-hoc queries were wrong

- The taxonomy ignored `fixed-in:`, so #409 came back 3 times (fixed in #413).
- An ad-hoc restore query inverted the lab filter on 09-23 and again on 09-25.
- Step 3.5 queried PRs by a label that only issues carried (fixed in phase C).
- `rollout-engagement.mjs` had no lab exclusion and raised a false ALERT daily (fixed in #460).
- Ledger draft PRs piled up and went into conflict (fixed in #487, #489).

Each of these was an LLM-written query or a missing rule. Each fix moved the logic into a tested script.

### 3.8 Reports confused the owner

- Jargon: "collector", "mainThreadWatchdog".
- Build confusion: 1974 against 1975.
- Stale owner actions: "clear GitHub billing" led 7 reports in a row; the AGPL flip stayed listed after the owner did it.
- Three claims were withdrawn only when the owner asked (09-22 restore loss, 09-23 flag retarget, 09-25 billing "resolved").

## 4. Where the work actually runs

| Work | Needs the Mac? |
|---|---|
| Loop: rollout watch, card, restore signal, release health, digest, labels, comments, reply drafts (~80% of each run) | No — API only. Needs the secrets in `.env.local`. |
| Loop: fix drafts and code review | No, except device checks. |
| Loop: device checks (09-14 simulator, 09-22 Pixel memory) | Yes. |
| Auto-sprint: scope computation, skip decision, merge, labels, card | No — every skip run was API only. |
| Auto-sprint: Tier 2 boot gate, iOS archive, signing, `altool`, Play upload, `build/*.ndjson` ledgers | Yes. |
| Collectors (`diagnostics-watch.yml`) | No by design. Yes today, because of the self-hosted runner. |

## 5. Lessons

1. **A scheduled run's status is not a health signal.** Measure health from outputs: a report written, `build/auto-sprint-last.json` updated, the marker removed.
2. **Host faults dominate.** Fix disk and preflight before any move. Preflight must check what actually failed: JDK, Xcode licence, Xcode version, free disk ≥ 28 GB.
3. **Every long step needs a wall clock.** A 7-hour hang is the cost of one missing `timeout`.
4. **Intake limits output.** More automation downstream does nothing while the evidence gate and the pinned umbrella hold the queue empty.
5. **Deterministic scripts beat LLM queries.** Every tooling bug in §3.7 was a free-form query. Every fix was a script with a test.
6. **Keep scheduled sessions separate from owner work.** Owner follow-up in a scheduled session can block the next firing.
7. **Most of the loop is API work.** It is the natural candidate to run off the Mac. The ship half of the auto-sprint is not.

## 6. What we do not have (carried to the migration plan)

- No turn limit or token budget on any task. The loop skill names "near a stated token budget" as a hard stop, but no budget is stated.
- No wall-clock limit on any task or any long command.
- No hook or check that catches repetition (the same command or the same result again and again).
- The publish-guard hook is wired only in `~/.claude/settings.json` on this Mac. A cloud session would not have it.
- No run-health watchdog: nothing notices a run that died, stalled, or left the marker armed.
- Preflight now catches the JDK, the Xcode licence and the Xcode version (since 09-17). It does not enforce the disk space a build needs.
- The 12 GB disk floor is below what a both-platform gate uses (25–28 GB).
