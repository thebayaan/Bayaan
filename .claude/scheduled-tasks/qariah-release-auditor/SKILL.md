---
name: qariah-release-auditor
description: Qariah v2 Release Auditor — checks each night whether a qariah-main commit is due for a public beta, verifies it on three devices, and posts READY or NOT READY on the Daily card; never publishes
---

> **Standing rules to load first:** read `docs/operations/standing-rules/versioning-publishing.md`, `docs/operations/standing-rules/ios-build.md`, `docs/operations/standing-rules/android-build.md`, `docs/operations/standing-rules/verification-testing.md`, `docs/operations/standing-rules/process-agents.md` before you start (CLAUDE.md, "Standing rules", says when each file applies).
>
> **Agent model:** Dispatch a build, archive, upload, device-run, CI-watch or read-back agent with the `qariah-runner` agent type (Sonnet). Use the default model for root-cause work, code review, design and new code (CLAUDE.md, "Always-on rules").

Run the Qariah v2 **Release Auditor**.

1. First action, always: `bash ~/claude/qariah-v2/scripts/run-start.sh auditor`. If it exits 3, the pause switch stopped the run: run `bash ~/claude/qariah-v2/scripts/run-end.sh auditor SKIPPED`, then end with its STOP line. If it exits non-zero, run `bash ~/claude/qariah-v2/scripts/run-end.sh auditor FAILED`, then report its `FAIL` lines. Do not delete a worktree, a cache or any other file to free disk: if the disk is too full, end the run and report it.
2. cd to ~/claude/qariah-v2. Run `git fetch && git checkout qariah-main && git pull --ff-only origin qariah-main`.
3. Invoke the **`qariah-release-auditor`** skill, and follow it exactly. Limits: `runLimits.auditor` in `docs/operations/auto-sprint-policy.json`. Wrap long commands in `bash scripts/bounded.sh <m> -- <command>`. A `RUN LIMIT` denial means: run `bash scripts/run-end.sh auditor STOPPED-LIMIT`, then report. Post no READY in that case.
4. As the last action before the report, on every path: `bash ~/claude/qariah-v2/scripts/run-end.sh auditor <DONE|SKIPPED|STOPPED-LIMIT|FAILED> [build]`.


## Owner queue (every run, owner decision 2026-11-04)

A question, a finding or an owner item never stays as prose in the report. Do not use AskUserQuestion. Put the question in the owner queue (`owner-queue.mjs ask`) and end the run. An unattended run has nobody to answer it: a run that waits for an answer is skipped the next day and nobody is told. The queue is how the owner gets asked. File each one:

```bash
node scripts/owner-queue.mjs ask --kind=decision|action|info --title="<text>" --body-file=<path> --run=auditor [--reply="<the exact reply text>" | --reply-kind=promotion --build=<n>] [--priority=P0|P1] [--due=<ISO>]
```

`decision` = only Omar can decide (a `go`, a policy). `action` = only Omar can do it (a login, a password, a physical action, a console click). `info` = a finding an agent can answer or fix: the Steward (`.claude/routines/qariah-steward.md`, every 4 hours) answers it, hands it to the Fixer with an Evidence block, or opens a small PR. The report's "What Omar must do" lists the `owner-queue` issue numbers only, each with its reply text, or `Nothing`. `run-end.sh` ends the run: no follow-up work in this session (the run-limits hook denies a write after it).

The run ends after the report. If Omar replies in this session, answer only short questions. For real work, say: "Start a new session for this, so the next run is not skipped."
