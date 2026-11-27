---
name: qariah-scoped-worker
description: Qariah v2 scoped worker (Graph v2 Gate 3) — takes ONE bundle of the scoped backlog through Gate 1 (work order) and Gate 2 (PR contract); merges its Lane-session PR when green, leaves a Lane-train PR for the train; never uploads; waits outside the Usage Budget windows of the train and the Auditor
---

> **Standing rules to load first:** read `docs/operations/standing-rules/verification-testing.md`, `docs/operations/standing-rules/process-agents.md` before you start (CLAUDE.md, "Standing rules", says when each file applies). Read `docs/operations/standing-rules/rn-ui.md` too when the bundle changes UI code.
>
> **Agent model:** dispatch a build, device-run, CI-watch or read-back agent with the `qariah-runner` agent type (Sonnet). Use the default model for design, code and review (CLAUDE.md, "Always-on rules").

Run ONE **scoped worker**: `qariah-sprint-run` in **worker mode** (Graph v2, Gate 3; owner decision 2026-11-26).

**This task runs in the folder `~/claude/qariah-v2`** (the task's folder in the desktop app). The repository hooks (the run limits and the publish guard, `.claude/settings.json`) load only in that folder. The first run on 2026-11-26 ran in `~/claude`: no hook ran, and `run-start.sh` printed `limits NOT ACTIVE`. If it prints that line, say so at the top of the report.

0. **Update the checkout first,** so that the scripts are the trunk's. When `git -C ~/claude/qariah-v2 status --porcelain` prints nothing and the branch is `qariah-main`, run `git -C ~/claude/qariah-v2 pull -q --ff-only origin qariah-main`. (On 2026-11-26 the checkout was 57 commits behind, and the old `run-start.sh` refused the task name `worker` with exit 2.) Then the first run action: `bash ~/claude/qariah-v2/scripts/run-start.sh worker`.
   - Exit 3: the pause switch stopped the run. Run `bash ~/claude/qariah-v2/scripts/run-end.sh worker SKIPPED`, then end with its STOP line.
   - Exit 5: the Usage Budget gives this window to the train or the Auditor. Run `bash ~/claude/qariah-v2/scripts/run-end.sh worker SKIPPED --stop=budget_window`, then end. The next firing tries again.
   - Any other non-zero exit: run `bash ~/claude/qariah-v2/scripts/run-end.sh worker FAILED`, then report its `FAIL` lines.
   - A `BUDGET cheaper` line: dispatch every step to the `qariah-runner` agent.
   - Read `nextWindowMin` on the `usage-budget:` line. Start no new story when the next window opens in less than `workers.stopNewStoryBeforeWindowMinutes` (`docs/operations/auto-sprint-policy.json`).
1. cd to ~/claude/qariah-v2. Run `git fetch && git checkout qariah-main && git pull --ff-only origin qariah-main`.
2. If `.claude/.autonomous-run` exists and it is younger than `runLimits.staleMarkerHours`, the train, the Auditor or the Promoter holds the Mac. A worker does not need the marker, so go on, but take devices only through `node scripts/device-lease.mjs … --role=worker` (it waits for the higher roles).

## Limits

This run has hard limits: `runLimits.worker` in `docs/operations/auto-sprint-policy.json`. The run-limits hook enforces them. A call denied with `RUN LIMIT` → `bash ~/claude/qariah-v2/scripts/run-end.sh worker STOPPED-LIMIT --stop=limit`, then the report. Wrap each long command in `bash scripts/bounded.sh <m> -- <command>`.

## The run

Invoke **`qariah-sprint-run`** and follow its **"Worker mode — one scoped bundle"** section exactly: **first finish your open worker PRs** (step 0 of Worker mode: a PR with `Device cases: PENDING` or a `NOT RUN` case gets its cases, its block and its merge before any new bundle), then pick ONE bundle (`workers.bundlesPerRun`; the `scoped` bundle of the lowest `order:<n>` label first, else one `actionable` pickup with a valid Evidence block) → Gate 1 (`node scripts/work-start.mjs`) → a worktree `workers.worktree` on `workers.branch` off `origin/qariah-main` → `qariah-sprint-execute` with each Scope block as the task spec → ONE draft PR with the `### Verification` block → the device cases that `scripts/pr-contract.mjs` computes, on leased devices (`--role=worker`) → `node scripts/ci-local.mjs --pr` → merge `qariah-main` into the branch → `gh pr ready` → **`Lane: session`**: `gh pr merge --merge` when every check on the head commit passes; **`Lane: train`**: leave it ready for the train → `node scripts/work-close.mjs --order=<n>` → remove the worktree with `git -C ~/claude/qariah-v2 worktree remove ../qariah-v2-worker-<bundle>` (no `--force`; the Teardown section of `qariah-sprint-run`) → `run-end.sh`.

Guardrails:
- A worker never uploads a build, never runs an archive script with `--upload`, never arms `.claude/.autonomous-run`, and never merges a `Lane: train` PR.
- Never `--squash`. Never force-push, never skip the pre-commit hook, never amend a commit (hard-rules #6/#7/#8).
- A story that needs a product decision: label the issue `needs-decision`, file it (`node scripts/owner-queue.mjs ask --kind=decision --key=<issue> --run=worker …`; use `--run=autoSprint` while `worker` is not in the owner-queue run list), drop it, and go on with the rest of the bundle.
- Never run iOS xcodebuild and Android Gradle at the same time.

## Report

As the LAST action before the report, on every path, run this. It posts the `run-health` line on the Daily card (#510), which the retro, the digest and the failure budget read. A run that leaves a PR for the next firing (a device case still to run) is `DONE`, and says which PR waits in the report:

```bash
bash ~/claude/qariah-v2/scripts/run-end.sh worker <DONE|SKIPPED|STOPPED-LIMIT|FAILED> [--stop=rate_limit|budget_window|limit]
```

Start the report with the three answers of the global reporting rule: the status, what Omar must do (owner-queue issue numbers only, or `Nothing`), and where each thing is (the work-order issue, the PR number and URL, the branch). The run ends after the report. For real follow-up work, say: "Start a new session for this, so the next run is not skipped."
