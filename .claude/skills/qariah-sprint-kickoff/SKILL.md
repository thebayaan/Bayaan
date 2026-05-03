---
name: qariah-sprint-kickoff
description: Kicks off a Qariah v2 sprint with fork-discipline pre-checks. Use this skill when the user says "start sprint N", "begin sprint", "kickoff sprint", or similar. Reviews divergence ledger, checks for pending upstream merges, sets up the sprint worktree, and finalizes scope. Replaces the generic sprint-planning workflow because Qariah v2 has fork-specific pre-flight items.
---

# Qariah v2 Sprint Kickoff

Run these steps in order to start a sprint cleanly. The first hour of every sprint is spent reviewing upstream and the divergence ledger before any new feature work begins — this prevents merge conflicts compounding across sprints.

---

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

- Has Bayaan upstreamed similar functionality independently this week? If yes, the row may be obsolete — drop the diff.
- Are any rows blocking the new sprint's scope? Address before scoping.

## Step 3 — Scope the sprint

Use the rebuild plan (`~/claude/qariah-v2/planning/qariah-v2-rebuild-plan.md`) as the source of truth for sprint sequence (Sprint 0–5). For sprints beyond 5 (v2.x backlog), reference the deferred-features register.

For each sprint story, ask:
- Does this story require a divergence from upstream Bayaan? If yes, run the `upstream-first-refactor-check` skill before scoping it.
- Can the story be implemented as a multi-tenant refactor PR'd upstream first, then a Qariah config change? Default to yes.
- Are there any blocking divergences in the ledger that need to land first?

Document scope in a sprint-plan file: `~/claude/qariah-v2/planning/sprint-{N}-plan.md`. Include:
- Goal (one sentence)
- Stories (with acceptance criteria)
- Divergences planned (cross-ref ledger)
- Upstream PRs planned (with target PR titles)
- Boot-gate verification plan

## Step 4 — Set up the sprint worktree

```bash
cd ~/claude/qariah-v2
git worktree add ../qariah-v2-sprint-{N} -b sprint-{N}-qariah-{descriptor} qariah-main
cd ../qariah-v2-sprint-{N}
npm install
```

The worktree pattern keeps sprint work isolated from the main `qariah-v2` checkout, so the main tree stays available for upstream-sync reviews and emergency fixes.

## Step 5 — Verify the worktree builds

Before writing any code:

```bash
npm run ios     # build verify (let Metro start, app launches past splash, then stop)
npm run android # build verify (same)
```

If either build is broken on the inherited Bayaan source, surface to the user immediately. Sprint scope can't proceed if the baseline is red.

## Step 6 — Update memory

Add a sprint-state entry to `~/.claude/projects/-Users-omarzarka-claude-qariah-v2/memory/`:
- Sprint N goal
- Stories scoped
- Worktree path
- Date kicked off

This makes the sprint resumable across Claude Code sessions.

---

## When to use this skill

- Starting a new sprint in Qariah v2.
- User says "start sprint", "begin sprint", "kickoff sprint", "next sprint."
- After a sprint closes (post-sprint skill done) and the next is queued.

## When NOT to use this skill

- Mid-sprint scope changes — those are story-level adjustments, not kickoffs.
- One-off feature work outside a sprint context.
- Work in upstream Bayaan or `~/claude/quran-core` (the archived RN rewrite). This skill is qariah-v2-specific.
