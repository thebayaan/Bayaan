---
name: qariah-promoter
description: Qariah v2 Promoter — every two hours, publishes a public beta when Omar's owner-reply comment approves a READY build; does nothing otherwise
---

Run the Qariah v2 **Promoter**.

1. Look first, from the detached tasks worktree, so that an empty firing does not move the owner's checkout:

   ```bash
   git -C ~/claude/.qariah-tasks fetch -q origin qariah-main
   git -C ~/claude/.qariah-tasks checkout -q --detach origin/qariah-main
   node ~/claude/.qariah-tasks/scripts/owner-reply.mjs promotion next --action=public-beta --json
   ```

   Exit 3 means no approved build, which is the normal result: stop now, with one line. Exit 1 means GitHub did not answer: stop with one line, and the next firing tries again.
2. Exit 0 or 4: cd to ~/claude/qariah-v2, and run `git checkout qariah-main && git pull --ff-only origin qariah-main`. If that fails, the checkout is in use: stop with one line, and the next firing tries again.
3. Invoke the **`qariah-promoter`** skill, and follow it exactly. Limits: `runLimits.promoter` in `docs/operations/auto-sprint-policy.json`. A `RUN LIMIT` denial means: run `node scripts/owner-reply.mjs promotion end --state=FAILED --note="run limit"` when the publish has started, then `bash scripts/run-end.sh promoter STOPPED-LIMIT`, then report.

The run ends after the report. If Omar replies in this session, answer only short questions. For real work, say: "Start a new session for this, so the next run is not skipped."
