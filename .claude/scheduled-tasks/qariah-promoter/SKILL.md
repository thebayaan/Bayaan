---
name: qariah-promoter
description: Qariah v2 Promoter — twice a day (08:00 and 23:00 PT), publishes a public beta when Omar's owner-reply comment approves a READY build, and each week starts the production ramp of the last clean public beta unless Omar replied hold prod (Graph v2 D5 A); does nothing otherwise
---

> **Standing rules to load first:** read `docs/operations/standing-rules/versioning-publishing.md`, `docs/operations/standing-rules/ios-build.md`, `docs/operations/standing-rules/android-build.md`, `docs/operations/standing-rules/process-agents.md` before you start (CLAUDE.md, "Standing rules", says when each file applies).

Run the Qariah v2 **Promoter**.

1. Look first, from the detached tasks worktree, so that an empty firing does not move the owner's checkout:

   ```bash
   git -C ~/claude/.qariah-tasks fetch -q origin qariah-main
   git -C ~/claude/.qariah-tasks checkout -q --detach origin/qariah-main
   node ~/claude/.qariah-tasks/scripts/owner-reply.mjs promotion next --action=public-beta --json
   ```

   Exit 3 means no approved public beta. Then look at weekly production (Graph v2, D5 A):

   ```bash
   node ~/claude/.qariah-tasks/scripts/weekly-prod.mjs status
   ```

   Exit 0 means weekly-production work (a notice to post, or a start): go to step 2, and follow the skill's "Weekly production" section. Exit 3 or 4 means none: write its one line, then archive the session as below.
   No work on both paths is the normal result: write one line, then archive this session (owner decision 2026-11-04: a no-op firing leaves no open session). Load the tool with `ToolSearch` (`select:mcp__ccd_session_mgmt__archive_session`) and call it with `session_id: "self"` and the reason `promoter: no approved build`. The call ends the session. When the tool is absent (the run is not in the desktop app), end with the one line: the archive is then not possible. Exit 1 means GitHub did not answer: stop with one line, and the next firing tries again.
2. Exit 0 or 4: cd to ~/claude/qariah-v2, and run `git checkout qariah-main && git pull --ff-only origin qariah-main`. If that fails, the checkout is in use: stop with one line, and the next firing tries again.
3. Invoke the **`qariah-promoter`** skill, and follow it exactly. Limits: `runLimits.promoter` in `docs/operations/auto-sprint-policy.json`. A `RUN LIMIT` denial means: run `node scripts/owner-reply.mjs promotion end --state=FAILED --note="run limit"` when the publish has started, then `bash scripts/run-end.sh promoter STOPPED-LIMIT`, then report.


## Owner queue (every run, owner decision 2026-11-04)

A question, a finding or an owner item never stays as prose in the report. Do not use AskUserQuestion. Put the question in the owner queue (`owner-queue.mjs ask`) and end the run. An unattended run has nobody to answer it: a run that waits for an answer is skipped the next day and nobody is told. The queue is how the owner gets asked. File each one:

```bash
node scripts/owner-queue.mjs ask --kind=decision|action|info --title="<text>" --body-file=<path> --run=promoter [--reply="<the exact reply text>" | --reply-kind=promotion --build=<n>] [--priority=P0|P1] [--due=<ISO>]
```

`decision` = only Omar can decide (a `go`, a policy). `action` = only Omar can do it (a login, a password, a physical action, a console click). `info` = a finding an agent can answer or fix: the Steward (`.claude/routines/qariah-steward.md`, every 4 hours) answers it, hands it to the Fixer with an Evidence block, or opens a small PR. The report's "What Omar must do" lists the `owner-queue` issue numbers only, each with its reply text, or `Nothing`. `run-end.sh` ends the run: no follow-up work in this session (the run-limits hook denies a write after it).

The run ends after the report. If Omar replies in this session, answer only short questions. For real work, say: "Start a new session for this, so the next run is not skipped."
