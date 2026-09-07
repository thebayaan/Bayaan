---
name: qariah-daily-auto-sprint
description: Daily Qariah v2 bug-fix auto-sprint — adopts the loop's green draft PRs, verifies on both platforms, publishes INTERNAL beta, merges when every gate is green; holds feature/design decisions for the owner
---

Run the Qariah v2 **daily auto-sprint**: `qariah-sprint-run` in **policy mode**.

0. Run `bash ~/.claude/skills/machine-preflight/preflight.sh` first. Read the `GAP` lines.
   A missing `node`, `gh`, Xcode platform, or attached device is a reason to stop and say so,
   not a reason to reinterpret the backlog as empty.
1. cd to ~/claude/qariah-v2. Run `git fetch && git checkout qariah-main && git pull --ff-only origin qariah-main`.
2. If offline or `gh api user` fails, exit cleanly with a one-line note naming the cause from
   the preflight output. Do not write "missing dependency".
3. **Device check before anything builds.** Both a booted iOS simulator (or bootable) and an
   Android device or emulator must be reachable (`~/Library/Android/sdk/platform-tools/adb devices`).
   If either is absent, stop with `auto-sprint skipped: <platform> device unavailable` — the
   Tier-2 boot gate needs both platforms and a half gate is not a gate (hard-rule #5).

## The run

Invoke the **`qariah-sprint-run`** skill and follow its **"Policy mode — the DAILY AUTO-SPRINT"**
section exactly. The scope comes from `docs/operations/auto-sprint-policy.json`; this file
deliberately names no buckets, caps, or thresholds. If the policy file is missing, stop and
report it — do not improvise a scope.

What that section makes the run do, in one paragraph so a fresh session cannot drift:
compute the scope (adopt green `remediation-drafted` drafts, pick up evidence-backed
loop-actionable issues, hold feature / decision / no-evidence items) → **stop with `nothing to
ship` when empty** → arm `.claude/.autonomous-run` → worktree `../qariah-v2-auto-<date>` on
branch `auto/<date>` → execute pickups → post-sprint (adopt 0.6 → Tier 1 → `/code-review`,
`/security-review` when flagged → Tier-2 **release boot-gate on BOTH platforms** → Step 6.5 →
Step 14 internal beta on both stores → **Step 14b** `fixed-in:<build>` ledger + `buildsToWatch`
→ Step 15 manifest → **Step 16 merge with `--merge`** only when every gate is green) → disarm
the marker → print the card.

Guardrails (restated):
- Internal TestFlight (`com.qariah.app.beta`) + Play **internal** track ONLY. Never
  `--public-beta`, never `--prod`, never a production track, never a rollout change.
- `gh pr merge --merge` ONLY from post-sprint Step 16 with all six conditions true. Never `--squash`.
  Never force-push, never skip the pre-commit hook, never amend a commit (hard-rules #6/#7/#8).
- A `BLOCKED` product / design / UX decision → label `needs-decision`, drop the task, continue.
- Every other hard-stop in `qariah-sprint-run` stops the run before publish and merge.
- Wrap every device command in `scripts/with-device-lock.sh` (one Pixel; the 1pm loop may still hold it).
- Do not touch the 1pm loop's open draft PRs except to adopt them.

## Report

**GENERATE the card; never hand-write it:**

```bash
~/.claude/bin/qariah-run node scripts/daily-card.mjs
```

Paste it verbatim. Its `SHIPPED` section reads `build/auto-sprint-last.json` (written by
Step 14b/16); `HELD` lists `needs-decision` issues with the owner's question; `REPLY DRAFTS`
lists store-review replies awaiting the owner's numbers; `CI FOLLOW-UP` lists the loop's drafts
with red checks. An empty section prints `none`; a skipped run prints the skip line under
`SHIPPED`. If `daily-card.mjs` is missing, say so at the top and stop — do not compose a
substitute (TECH_DEBT #187/#190 class).
