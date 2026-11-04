---
name: qariah-release-auditor
description: Qariah v2 Release Auditor — checks each night whether a qariah-main commit is due for a public beta, verifies it on three devices, and posts READY or NOT READY on the Daily card; never publishes
---

Run the Qariah v2 **Release Auditor**.

1. First action, always: `bash ~/claude/qariah-v2/scripts/run-start.sh auditor`. If it exits non-zero, run `bash ~/claude/qariah-v2/scripts/run-end.sh auditor FAILED`, then report its `FAIL` lines. Do not delete a worktree, a cache or any other file to free disk: if the disk is too full, end the run and report it.
2. cd to ~/claude/qariah-v2. Run `git fetch && git checkout qariah-main && git pull --ff-only origin qariah-main`.
3. Invoke the **`qariah-release-auditor`** skill, and follow it exactly. Limits: `runLimits.auditor` in `docs/operations/auto-sprint-policy.json`. Wrap long commands in `bash scripts/bounded.sh <m> -- <command>`. A `RUN LIMIT` denial means: run `bash scripts/run-end.sh auditor STOPPED-LIMIT`, then report. Post no READY in that case.
4. As the last action before the report, on every path: `bash ~/claude/qariah-v2/scripts/run-end.sh auditor <DONE|SKIPPED|STOPPED-LIMIT|FAILED> [build]`.

The run ends after the report. If Omar replies in this session, answer only short questions. For real work, say: "Start a new session for this, so the next run is not skipped."
