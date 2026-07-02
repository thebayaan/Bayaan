---
name: qariah-sprint-run
description: One-command autonomous sprint runner for Qariah v2. Chains qariah-sprint-kickoff → qariah-sprint-execute → qariah-post-sprint as a single pipeline with only TWO human gates — you approve the sprint scope at the start, and you review the final outcome at the end. Everything in between runs unattended, INCLUDING publishing to internal TestFlight + Play internal/beta (never public-beta, never prod). Use when the user says "run sprint N", "autonomous sprint", "run the whole sprint end to end", "/qariah-sprint-run", or asks to run a sprint without intervening except to approve scope and review the result.
---

# Qariah v2 Autonomous Sprint Runner

A thin wrapper that drives the three sprint skills as one pipeline so you intervene at **exactly two points**. It does NOT reimplement them — it invokes each in order and enforces the autonomy guardrails in between.

```
  ⛔ GATE 1 (you approve scope)
   │  qariah-sprint-kickoff Steps 0–4  — context load · parallel-sprint collision detect ·
   │                                     upstream review · divergence ledger · TECH_DEBT bucket ·
   │                                     filed-issue backlog + loop-drafted-PR adoption (triage digest) · SCOPE
   │  → present scope (AskUserQuestion) → you approve or adjust
   ▼  ════════════ autonomous from here ════════════
   ├─ arm marker  .claude/.autonomous-run   (turns on the publish-guard hook ceiling)
   ├─ qariah-sprint-kickoff Steps 5–8       — worktree · ACTIVE_SPRINTS register · baseline boot-gate · memory
   ├─ qariah-sprint-execute                 — task plan → per-task isolated subagent + two-stage review +
   │                                           Tier-0 + functional-acceptance, looped to completion
   ├─ qariah-post-sprint Steps 0.6–13       — adopt loop-drafted fixes (0.6) · land PR · /code-review
   │                                           (+ /security-review if flagged) · fixes · Tier-2 release boot-gate
   │                                           BOTH platforms (Maestro smoke = Stage 1) · regression-suite update (6.5) ·
   │                                           retro · CLAUDE.md · memory · divergence ledger · TECH_DEBT · branding ·
   │                                           URL-leak · handoff
   ├─ qariah-post-sprint Step 14 PUBLISH    — ⚠️ INTERNAL/BETA ONLY (sprint branch → TestFlight beta;
   │                                           Play internal track). Never --public-beta, never prod.
   ├─ qariah-post-sprint Step 15            — close the ACTIVE_SPRINTS row
   └─ disarm marker  (remove .claude/.autonomous-run)
   ▼
  ⛔ GATE 2 (you review outcome)            — what shipped, build #s + delivery UUIDs, deferred items.
                                              Promotion to public-beta / prod is your separate call.
```

## The two gates — the only PLANNED stops

1. **GATE 1 — scope approval (hard stop).** Run kickoff Steps 0–4, then present the scope with **`AskUserQuestion`** (goal, story list, divergences, upstream-PR targets, TECH_DEBT rows, **filed-issue pickups (feature requests / incident root-causes — with `#ref`s)**, **loop-drafted PR adoptions (the daily fix-loop's draft PRs — `#ref`s + PR links — to land at close)**, branching strategy). **Wait for the user.** This is the one gate the user must answer before the pipeline proceeds. If they adjust scope, re-present.
2. **GATE 2 — outcome review (stop + report).** After the beta publish + manifest close, stop and report: PR link, what landed vs deferred, both build numbers + iOS delivery UUID + Play track, boot-gate + Tier-2 evidence, and any "Send for review" action the user still owes in Play Console. Do **not** promote to public-beta or prod — that's the user's separate decision.

## Autonomous-mode marker + the publish ceiling (hard-enforced)

The moment GATE 1 is approved, **create the marker** `.claude/.autonomous-run` (e.g. `touch "$CLAUDE_PROJECT_DIR/.claude/.autonomous-run"`). It arms the `qariah-publish-guard` PreToolUse hook, which **blocks** `--public-beta`, `--prod`, `promote-beta-to-prod`, `--track production`, and any archive/publish run while on `qariah-main` (where the scripts auto-resolve to prod). **Remove the marker** at GATE 2 and on **any** abort or hard-stop — a lingering marker would block a later human-driven prod publish.

Belt **and** suspenders: the skill must *also* self-enforce the ceiling (publish only from the sprint branch via `ios-archive.sh --upload` → auto-`.beta`, and `android-archive.sh --bundle` → prelive AAB → Play **internal** track). The hook is the backstop, not the only line of defense. Never try to work around a hook denial — it firing means something tried to escalate past beta.

## Hard-stop conditions — UNPLANNED surfaces (always pause and ask)

Even mid-autonomy, **stop and surface to the user** on any of:
- `qariah-boot-gate-verify` returns `Overall: FAIL` (baseline, Tier-2, or any invocation).
- **External-state collision** — the post-sprint Step 14 / hard-rule #14 HEAD-check finds a parallel sprint wrote the overlapping R2 / TestFlight / Play / upstream surface since this branch cut. R2/TestFlight/Play are last-writer-wins; do not clobber.
- A task is `BLOCKED` on a genuine product / design / UX decision (use `AskUserQuestion`; don't guess — the Sprint 27 lesson).
- An **unanticipated divergence** is required that kickoff didn't scope (run `upstream-first-refactor-check`, then surface).
- A **High** finding from `/security-review` or `/code-review` that isn't a trivial self-fix.
- **Tier-2 regression red** (full-Jest, branding, URL-leak, or the ADB device checks).
- The publish-guard **hook denies** a command.
- You're near a stated token budget for the run.

A hard-stop is not a failure of autonomy — it's the design. Surface it cleanly with the context to decide, and **remove the marker** if you're going to wait on the user for a while.

## Resuming an interrupted run

The pipeline is resumable from durable state — `planning/sprint-{N}-tasks.md` checkboxes (execute progress), `planning/ACTIVE_SPRINTS.md` (phase), and the sprint plan. On resume: read those, check whether `.claude/.autonomous-run` is still present (re-arm if continuing autonomously, clear if handing back to manual), and continue from the first unchecked task or the next post-sprint step. Don't restart from scratch.

## One-time setup (per environment)

`.claude/settings.json` is **gitignored**, so the hook *wiring* is per-checkout while the hook *script* (`.claude/hooks/qariah-publish-guard.sh`) travels with the repo. Before the first autonomous run in a given checkout, confirm `.claude/settings.json` registers the guard as a `PreToolUse` → `Bash` hook:

```json
{ "hooks": { "PreToolUse": [ { "matcher": "Bash",
  "hooks": [ { "type": "command", "command": "$CLAUDE_PROJECT_DIR/.claude/hooks/qariah-publish-guard.sh" } ] } ] } }
```

If absent, create it (and `chmod +x` the script). You can also place the same block in `~/.claude/settings.json` to make the hard-rule-#6/#7/#8 guards always-on across checkouts.

## Optional: schedule the unattended portion

For a hands-off overnight run, the user can approve scope now and have the autonomous portion run later: after GATE 1, the post-approval pipeline can be launched via `/schedule` (a cloud cron agent) or kicked off in a background session. The scope gate stays human; only the unattended middle is scheduled. Don't schedule across the scope gate — approval must precede the marker.

---

## When to use this skill

- The user wants a full sprint run with minimal intervention: "run sprint N", "autonomous sprint", "/qariah-sprint-run".
- They've accepted that internal/beta publishing happens without them, and they'll review the outcome + decide on wider promotion.

## When NOT to use this skill

- The user wants to drive the sprint hands-on — invoke `qariah-sprint-kickoff` / `qariah-sprint-execute` / `qariah-post-sprint` directly instead.
- A hotfix or one-off outside the sprint cadence (`qariah-triage-remediate`).
- Any run where the user wants to publish public-beta or prod as part of the flow — that needs direct supervision by design; the wrapper deliberately can't.

---

## Maintenance note

This wrapper is intentionally thin — all real work lives in the three sub-skills + `qariah-boot-gate-verify` + `docs/operations/verification-tiers.md` + `docs/operations/regression-test-plan.md` (the 3-stage device-validation plan the boot-gate + Tier-2 run) + the publish-guard hook. If you find yourself adding sprint logic here, it probably belongs in one of those instead. Keep this file about **orchestration + gates + guardrails** only.

**Sibling skill:** `qariah-contribute` is the contributor-facing counterpart — same engine (`qariah-sprint-execute`) + same `docs/operations/verification-tiers.md`, but its own scope-intake (a contributor's idea, not our sprint sources) and no publish/close. Keep shared rules in the canonical sources so the two can't drift; `qariah-hygiene-sweep` checks for duplication.
