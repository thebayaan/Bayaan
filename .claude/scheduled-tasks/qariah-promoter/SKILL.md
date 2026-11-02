---
name: qariah-promoter
description: Qariah v2 Promoter — every two hours, publishes a public beta when Omar's owner-reply comment approves a READY build; does nothing otherwise
---

Run the Qariah v2 **Promoter**.

1. cd to ~/claude/qariah-v2. Run `git fetch && git checkout qariah-main && git pull --ff-only origin qariah-main`.
2. Invoke the **`qariah-promoter`** skill, and follow it exactly. It stops with one line when no build is approved, which is the normal result. It calls `run-start.sh promoter` itself when there is work.
3. Limits: `runLimits.promoter` in `docs/operations/auto-sprint-policy.json`. A `RUN LIMIT` denial means: run `node scripts/owner-reply.mjs promotion end --state=FAILED --note="run limit"`, then `bash scripts/run-end.sh promoter STOPPED-LIMIT`, then report.

The run ends after the report. If Omar replies in this session, answer only short questions. For real work, say: "Start a new session for this, so the next run is not skipped."
