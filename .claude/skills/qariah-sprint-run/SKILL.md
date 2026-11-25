---
name: qariah-sprint-run
description: One-command autonomous sprint runner for Qariah v2. Chains qariah-sprint-kickoff → qariah-sprint-execute → qariah-post-sprint as a single pipeline with only TWO human gates — you approve the sprint scope at the start, and you review the final outcome at the end. Everything in between runs unattended, INCLUDING publishing to internal TestFlight + Play internal/beta (never public-beta, never prod). Use when the user says "run sprint N", "autonomous sprint", "run the whole sprint end to end", "/qariah-sprint-run", or asks to run a sprint without intervening except to approve scope and review the result.
---

# Qariah v2 Autonomous Sprint Runner

> **Standing rules to load first:** read `docs/operations/standing-rules/process-agents.md`, `docs/operations/standing-rules/verification-testing.md` before you start (CLAUDE.md, "Standing rules", says when each file applies).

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
   │                                           BOTH platforms (Maestro smoke = Stage 1) + the agent cases (Stage 1,
   │                                           the tasks' Test cases, Stage 2 on a risk trigger) · regression-suite
   │                                           update (6.5) · owner case list (6.6) ·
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
2. **GATE 2 — outcome review (stop + report).** After the beta publish + manifest close, stop and report: PR link, what landed vs deferred, both build numbers + iOS delivery UUID + Play track, boot-gate + Tier-2 evidence, and any "Send for review" action the user still owes in Play Console. Also report the fired risk triggers, the agent case results, and **the owner case lists from `qariah-post-sprint` Step 6.6** (case ids, the time estimate, and the "Run on the RC" list). Never list the whole catalog. Give the link of the tester-guide Artifact, with the release-notes screenshots for sign-off (`qariah-post-sprint` Step 6.7), and say whether users will see the notes by themselves after the update. Report the privacy-impact result (`qariah-post-sprint` Step 12c) and the open site PR, if any. Do **not** promote to public-beta or prod — that's the user's separate decision. When the user promotes a build, run `qariah-post-sprint` → "After GATE 2 — a public-beta or production release" (publish the source mirror, check the privacy policy).

## Policy mode — the DAILY AUTO-SPRINT (no GATE 1 prompt)

**Owner decision 2026-09-07:** bug fixes ship to internal beta every day without a scope
prompt. The scheduled task `qariah-daily-auto-sprint` (3pm PT) invokes this skill in
**policy mode**. Policy mode changes exactly three things; everything else above applies
unchanged, including the marker, the publish ceiling, and every hard-stop.

1. **GATE 1 is satisfied by `docs/operations/auto-sprint-policy.json`, not by a prompt.**
   Kickoff Step 3.5 computes the scope from `node scripts/triage-digest.mjs --json --dry-run`
   + the policy file: **adopt** every `remediation-drafted` draft PR whose checks are green
   (decide "green" with `node scripts/local-pr-checks.mjs --pr=<n>` — exit 0 = green; a failed
   check of a workflow in `adopt.advisoryWorkflows` does not block)
   and that merges cleanly against `qariah-main` (max `adopt.max`); **adopt the weekly upstream-sync PR** (label `upstream-sync`, branch
   `chore/upstream-sync-*`, `adopt.upstreamSync`) when it is green and not `needs-decision` — ALONE: a
   run that adopts a sync PR adopts no loop draft and picks up no issue, so a red gate names the
   absorption; the Upstream Steward (`.claude/routines/qariah-upstream-steward.md`) made it ready; **pick up** at most
   `pickup.max` loop-actionable issues that carry a valid `### Evidence` block
   (`node scripts/lib/evidence-block.mjs`) and are not pinned; **pick up** at most
   `scopedPickup.max` issues of the `scoped` bucket (TECH_DEBT rows and feature asks, label
   `scoped`) whose `### Scope` block passes `node scripts/lib/scope-block.mjs`: **every
   eligible bundle a run** (owner, 2026-11-24; one bundle a run before) — bundle by bundle,
   the bundle of the lowest `order:<n>` label first (else the oldest), each bundle (every
   eligible issue with its `bundle:<type>` label) in `order:<n>` order (an issue with no
   `bundle:` label is a bundle of one). Write down the run's start time, and start no new
   scoped story when the run is `scopedPickup.stopNewStoriesAfterMinutes` old, so that the
   close-out fits inside `runLimits.autoSprint.maxWallMinutes`. An issue whose
   block says "Start after PR #N merges" while #N is open is not eligible; it stays for a
   later run. Build each issue as a story with its Scope block as the task spec (its Files,
   its Acceptance, its Test). An item that the run does not start or finish stays open, and
   the next run takes it first; a block that fails, or a story that turns
   out to need a product decision, gets `needs-decision` and leaves this run; **hold** everything in
   `hold.buckets` / `hold.labels`. Log the computed scope into the plan file
   (`planning/auto-sprints/<date>-plan.md`); do not ask. **If the scope is empty, stop
   here with "nothing to ship" — no branch, no build, no beta** (`skipWhenEmpty`).
2. **A `BLOCKED` product / design / UX decision does not stop the run.** Label the issue
   `needs-decision`, drop that task, continue with the rest. The daily card lists it under
   `HELD` with a one-line question for the owner. Every other hard-stop in the list above
   still stops the run before publish and merge.
3. **GATE 2 is the daily card, and the sprint PR merges itself when every gate is green.**
   `qariah-post-sprint` Step 16 (policy mode only) runs `gh pr merge --merge` once Tier 1,
   `/code-review` (no High), the Tier-2 release boot-gate on BOTH platforms, and both
   internal uploads have succeeded. Never squash (the build number is the commit count).
   If any condition fails, the PR stays open and the card says why. The run ends by
   printing the card's `SHIPPED` / `HELD` / `REPLY DRAFTS` / `CI FOLLOW-UP` sections.
   **The run executes agent cases only** (`verify.cases` in the policy file): Stage 1 and the
   agent cases of the mapped areas. Owner cases never block the internal beta. The run does
   not convert owner cases to flows (post-sprint Step 6.5 is for interactive sprints only).
   **When a Stage 2 risk trigger fires, the run executes the agent cases of the areas that the
   trigger adds, on the attached devices** (`verify.stage2`). BrowserStack is out (owner,
   2026-11-01). The run holds the PR for the owner only when it cannot finish those cases
   inside its limits. An agent P0 case whose device is absent is `NOT RUN — no device`, and it
   also holds the PR. Post-sprint Step 16 sets `mergeBlockedBy`, so the card's `SHIPPED` line
   names the reason.
   Print the Step 6.6 lists under the card: `OWNER CASES <build>: <ids> — about <N> min ·
   RUN ON THE RC: <ids>`. (`scripts/daily-card.mjs` does
   not print `ownerCases` yet.) A production promotion still needs these cases.

4. **Teardown (policy mode only).** After the card, shut down every device the run
   started: `adb -s <serial> emu kill` for an emulator it booted, `xcrun simctl shutdown
   <udid>` for a simulator it booted. Record which ones it booted at step 3 of the task so
   it never shuts down a device the owner had running. Then remove the sprint worktree.

Sprint identity in policy mode: branch `auto/<YYYY-MM-DD>`, worktree
`../qariah-v2-auto-<YYYY-MM-DD>`, one `ACTIVE_SPRINTS.md` row (one line; pruned at 30 days
like any other), plan at `planning/auto-sprints/<date>-plan.md`. Remove the worktree after the
merge. The ceiling is unchanged: internal TestFlight + Play internal only. A public beta goes through
the Release Auditor and the Promoter, on Omar's reply (`qariah-release-auditor`,
`qariah-promoter`). Production and rollout percentages stay owner actions.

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
- **Tier-2 regression red** (full-Jest, branding, URL-leak, the ADB device checks, or an agent P0 case FAIL from `qariah-post-sprint` Step 5).
- The publish-guard **hook denies** a command.
- You're near a stated token budget for the run.

A hard-stop is not a failure of autonomy — it's the design. Surface it cleanly with the context to decide, and **remove the marker** if you're going to wait on the user for a while.

## Resuming an interrupted run

The pipeline is resumable from durable state — `planning/sprint-{N}-tasks.md` checkboxes (execute progress), `planning/ACTIVE_SPRINTS.md` (phase), and the sprint plan. On resume: read those, check whether `.claude/.autonomous-run` is still present (re-arm if continuing autonomously, clear if handing back to manual), and continue from the first unchecked task or the next post-sprint step. Don't restart from scratch.

## One-time setup (per environment)

Nothing to set up in a checkout of `qariah-main`. Since 2026-09-27 `.claude/settings.json` is **committed**. It wires two `PreToolUse` hooks in every checkout, cloud sessions included:
- `.claude/hooks/qariah-publish-guard.sh` (matcher `Bash`) — hard rules #6/#7/#8 always, and the publish ceiling while `.claude/.autonomous-run` exists.
- `.claude/hooks/qariah-run-limits.sh` (matcher `*`) — the limits of a scheduled run (`runLimits` in `docs/operations/auto-sprint-policy.json`). It does nothing in an interactive session.

Check both with `bash .claude/hooks/test-guards.sh` (exit 0 = all pass). A checkout of a branch that is older than 2026-09-27 (for example `release/3.2.0-pre-sdk56`) has no `.claude/settings.json`, so its sessions get no hook from the repository.

## Optional: schedule the unattended portion

For a hands-off overnight run, the user can approve scope now and have the autonomous portion run later: after GATE 1, the post-approval pipeline can be launched via `/schedule` (a cloud cron agent) or kicked off in a background session. The scope gate stays human; only the unattended middle is scheduled. Don't schedule across the scope gate — approval must precede the marker.

---

## When to use this skill

- The user wants a full sprint run with minimal intervention: "run sprint N", "autonomous sprint", "/qariah-sprint-run".
- The `qariah-daily-auto-sprint` scheduled task fires (policy mode — see above).
- They've accepted that internal/beta publishing happens without them, and they'll review the outcome + decide on wider promotion.

## When NOT to use this skill

- The user wants to drive the sprint hands-on — invoke `qariah-sprint-kickoff` / `qariah-sprint-execute` / `qariah-post-sprint` directly instead.
- A hotfix or one-off outside the sprint cadence (`qariah-triage-remediate`).
- Any run where the user wants to publish public-beta or prod as part of the flow — that needs direct supervision by design; the wrapper deliberately can't.

---

## Maintenance note

This wrapper is intentionally thin — all real work lives in the three sub-skills + `qariah-boot-gate-verify` + `docs/operations/verification-tiers.md` + `docs/operations/regression-test-plan.md` (the 3-stage device-validation plan the boot-gate + Tier-2 run) + the publish-guard hook. If you find yourself adding sprint logic here, it probably belongs in one of those instead. Keep this file about **orchestration + gates + guardrails** only.

**Sibling skill:** `qariah-contribute` is the contributor-facing counterpart — same engine (`qariah-sprint-execute`) + same `docs/operations/verification-tiers.md`, but its own scope-intake (a contributor's idea, not our sprint sources) and no publish/close. Keep shared rules in the canonical sources so the two can't drift; `qariah-hygiene-sweep` checks for duplication.
