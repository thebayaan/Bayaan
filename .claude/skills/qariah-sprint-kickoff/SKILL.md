---
name: qariah-sprint-kickoff
description: Kicks off a Qariah v2 sprint with fork-discipline pre-checks. Use this skill when the user says "start sprint N", "begin sprint", "kickoff sprint", "/qariah-sprint-kickoff", or similar. Cold-start safe — reads CLAUDE.md + HANDOFF.md first so a fresh session has full context. Reviews divergence ledger + TECH_DEBT, scopes the sprint, presents scope back to user, sets up the worktree, and verifies builds.
---

# Qariah v2 Sprint Kickoff

Run these steps **in order** to start a sprint cleanly. This skill is **cold-start safe**: invoking `/qariah-sprint-kickoff` in a fresh session is sufficient — the early steps bootstrap context before any decisions are made.

The first hour of every sprint is spent on context-load + upstream review + divergence/tech-debt review before any new feature work begins. This prevents merge conflicts compounding and keeps tech-debt from rotting across sprints.

---

## Step 0 — Cold-start context load

Before doing anything else, read these two files in full:

1. `~/claude/qariah-v2/CLAUDE.md` — operational doc, hard rules, latest sprint summary.
2. `~/claude/qariah-v2/HANDOFF.md` — stable pointer to the most recent per-sprint handoff (under `planning/handoffs/handoff-sprint-{N}.md`). Follow the pointer and read that handoff too — its "Deferred to Sprint N+1" section is the primary input to scope.

Also surface from memory: `~/.claude/projects/-Users-omarzarka-claude-qariah-v2/memory/MEMORY.md` is auto-loaded; skim the **Current state** section for the latest sprint-state entry.

After this step, state in one sentence: which sprint just closed, what the headline carryover items are, and what sprint number is being kicked off.

## Step 1 — Review upstream Bayaan changes

```bash
cd ~/claude/qariah-v2
git fetch upstream
git log --oneline qariah-main..upstream/develop | head -30
```

If `upstream/develop` is ahead:
- Are there commits that affect files Qariah has diverged from? Cross-reference with `DIVERGENCE_LEDGER.md`.
- Did the weekly upstream-sync cron already merge them? Check open PRs:
  ```bash
  gh pr list --state open --search "Sync upstream"
  ```
- If the sync cron hasn't run yet (or has a pending PR awaiting review), **resolve that first** before starting sprint work. Otherwise the sprint will accumulate conflicts.

## Step 2 — Review the divergence ledger

Open `~/claude/qariah-v2/DIVERGENCE_LEDGER.md`. For each row:

- Has Bayaan upstreamed similar functionality independently this week? If yes, the row may be obsolete — drop the diff and mark Resolved.
- Are any rows blocking the new sprint's scope? Address before scoping.
- Are any open upstream RFC PRs (XF-NNN) close to merging? If yes, the matching Qariah-side adoption is a natural sprint candidate.

## Step 3 — Review TECH_DEBT.md

Open `~/claude/qariah-v2/TECH_DEBT.md`. Walk every open row and bucket each into one of three buckets:

**Bucket A — Autonomous-closable (fold into sprint scope as explicit stories):**
A row qualifies for Bucket A when ALL of:
- Scope is bounded and well-understood (no external dependency, no design decision pending).
- Fix path is named in the row body or trivially derivable from the codebase.
- No user input, external coordination, or product judgment required.
- Touches files Claude can verify with `tsc --noEmit` + boot-gate.

Examples that have qualified historically: comment-aware lint fixes, dead feature-flag removal, single-script ffmpeg transcodes, regex-fragility hardenings, ESLint rule flips, version-sync helpers. Examples that have NOT qualified: anything blocked on QF (#53 public OAuth client), anything requiring catalog data the user hasn't curated, anything needing UX decisions.

**Bucket B — Lifecycle-recommended (recommend; let scope decision land in step 4):**
Read the latest sprint's retro + handoff to infer where the app is in its lifecycle (e.g., post-TestFlight stabilization, pre-launch polish, mid-feature-build, infra-hardening) and recommend 1–3 TECH_DEBT rows that match. For instance:
- Post-TestFlight cycle → prioritize sync/stability/observability rows.
- User-feedback sprint → prioritize UX-polish rows.
- Pre-launch → prioritize release-checklist and boot-gate-reliability rows.
- Quiet/infra sprint → prioritize upstream-PR debt (chore PRs, RFC follow-ups).

**Bucket C — Defer (do not surface):**
Blocked rows, rows owned externally, rows whose context has changed and need re-triage. Do nothing for these in kickoff.

Output of this step is a draft list:
- Bucket A: rows numbered + one-line fix description each (will become explicit stories in the sprint plan).
- Bucket B: rows numbered + one-line lifecycle rationale (the user will accept/reject in step 4).

## Step 4 — Scope the sprint + verify scope with user

Use the rebuild plan (`~/claude/qariah-v2/planning/qariah-v2-rebuild-plan.md`) as the source of truth for sprint sequence (Sprint 0–5). For sprints beyond 5 (v2.x backlog), reference the deferred-features register and the last handoff's "Deferred to Sprint N+1" section.

For each candidate sprint story, ask:
- Does this story require a divergence from upstream Bayaan? If yes, run the `upstream-first-refactor-check` skill before scoping it.
- Can the story be implemented as a multi-tenant refactor PR'd upstream first, then a Qariah config change? Default to yes.
- Are there any blocking divergences in the ledger that need to land first?

Combine the carryover stories (from handoff) + Bucket A picks (from step 3) + selected Bucket B picks into a sprint plan. Write it to `~/claude/qariah-v2/planning/sprint-{N}-plan.md`. **The plan file lives inside the sprint worktree once created (hard-rule from Sprint 17 retro), so create it after step 5 if cleaner — but stage the contents now.** Include:
- Goal (one sentence)
- Stories (with acceptance criteria) — clearly mark TECH_DEBT pickups with their row numbers
- Divergences planned (cross-ref ledger)
- Upstream PRs planned (with target PR titles)
- Boot-gate verification plan (iOS + Android, both)

**Verify scope back to the user.** Present the scope as a short summary — goal, story list (max 1-line each), divergences, upstream-PR targets, TECH_DEBT rows being bundled. **Proceed unless the user objects in the same turn.** This is a soft gate, not a hard one — for a cold-start `/qariah-sprint-kickoff` the goal is to move into worktree setup without a second prompt unless the user pushes back.

## Step 5 — Set up the sprint worktree

```bash
cd ~/claude/qariah-v2
git worktree add ../qariah-v2-sprint-{N} -b sprint-{N}-qariah-{descriptor} qariah-main
cd ../qariah-v2-sprint-{N}
npm install
```

The worktree pattern keeps sprint work isolated from the main `qariah-v2` checkout, so the main tree stays available for upstream-sync reviews and emergency fixes.

If sprint-plan.md wasn't yet written in step 4, write it now under the new worktree's `planning/`.

## Step 6 — Verify the worktree builds

Before writing any code:

```bash
npm run ios     # build verify (let Metro start, app launches past splash, then stop)
npm run android # build verify (same — Android boot-gate is NOT optional per CLAUDE.md hard-rule #5)
```

If either build is broken on the inherited Bayaan source, surface to the user immediately. Sprint scope can't proceed if the baseline is red.

## Step 7 — Update memory

Add or update the sprint-state entry in `~/.claude/projects/-Users-omarzarka-claude-qariah-v2/memory/project_sprint_state.md`:
- Sprint N goal
- Stories scoped (including TECH_DEBT rows bundled)
- Worktree path
- Date kicked off

This makes the sprint resumable across Claude Code sessions.

---

## When to use this skill

- Starting a new sprint in Qariah v2.
- User says "start sprint", "begin sprint", "kickoff sprint", "next sprint", or types `/qariah-sprint-kickoff`.
- After a sprint closes (post-sprint skill done) and the next is queued.

## When NOT to use this skill

- Mid-sprint scope changes — those are story-level adjustments, not kickoffs.
- One-off feature work outside a sprint context.
- Work in upstream Bayaan or `~/claude/quran-core` (the archived RN rewrite). This skill is qariah-v2-specific.

---

## Maintenance note — skill upstreaming check

When editing this skill, ask: **is this change Qariah-specific, or is it generic sprint hygiene?**

- Qariah-specific (keep here): divergence-ledger review, TECH_DEBT bucket criteria tied to QF/Bayaan dynamics, references to `qariah-main` / `DIVERGENCE_LEDGER.md` / `upstream-first-refactor-check`.
- Generic (consider porting to `~/.claude/skills/sprint-planning/` or the team's base kickoff skill if one exists): cold-start read pattern (CLAUDE.md + HANDOFF.md), TECH_DEBT bucket A/B/C framework itself, scope-verification gate, worktree-isolation pattern.

If a change qualifies as generic, port the relevant section back to the base skill and leave a one-line "see also" pointer in the Qariah version. This keeps the fork-discipline principle (multi-tenant first) consistent across our own tooling, not just app code.
