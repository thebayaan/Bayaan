---
name: qariah-hygiene-sweep
description: Periodic (bi-weekly) documentation + project-state hygiene sweep for Qariah v2. PROPOSAL-ONLY — it audits CLAUDE.md, memory/, TECH_DEBT, DIVERGENCE_LEDGER, ACTIVE_SPRINTS, skills cross-references, and stale file/flag/script references, then writes a report or opens a chore PR; it NEVER auto-commits to qariah-main. Use when the user says "hygiene sweep", "clean up the docs", "audit CLAUDE.md", "tidy project state", or on the bi-weekly schedule.
---

# Qariah v2 Hygiene Sweep (proposal-only)

CLAUDE.md is large and append-only; `memory/`, `TECH_DEBT.md`, `DIVERGENCE_LEDGER.md`, and `ACTIVE_SPRINTS.md` drift between sprints. This sweep keeps them honest **without** the risk of an autonomous agent silently rewriting the operational source of truth. Like the upstream-sync cron and the triage-bot, it **proposes; the human approves** — it writes a report / opens a PR, and **never auto-commits to `qariah-main`.**

**Cadence:** every other week (the 1-day sprint cadence churns these files fast). Trigger-on-size is a fine alternative — also run when CLAUDE.md crosses a line budget.

## What it sweeps

1. **Stale references (highest value — this is the class that produced the missing-base-skill bug).** Grep CLAUDE.md + `.claude/skills/` for referenced files, flags, scripts, env vars, and hard-rule numbers; flag any that no longer exist (a `~/.claude/skills/…` pointer to a missing file, a feature flag removed from `config/featureFlags.ts`, a moved script path). The memory system's own rule: a recalled fact naming a file/flag/function must be verified before it's relied on.
2. **CLAUDE.md health** — invoke `claude-md-management:claude-md-improver`. Look for contradictory hard-rules, standing rules duplicated across sprint entries, superseded sprint summaries that should collapse into the "Older sprints" pointer, and rules referencing deleted code.
3. **memory/ consolidation** — invoke `anthropic-skills:consolidate-memory` (or `productivity:memory-management`): merge duplicate memories, fix stale facts, prune the `MEMORY.md` index, reconcile the "Current state" entry against CLAUDE.md's latest sprint.
4. **TECH_DEBT drift** — rows marked resolved in a retro/commit but still open; A/B/C bucket fields that no longer match reality.
5. **DIVERGENCE_LEDGER drift** — divergences Bayaan has since upstreamed (→ Resolved); rows for files that no longer diverge. (The deep pass is the quarterly `divergence-audit` skill; this is the light check.)
6. **ACTIVE_SPRINTS prune** — Closed rows older than 30 days; rows whose worktree no longer exists (`git worktree list`).
7. **Branch / worktree cleanup proposal** — list merged or stale branches + done worktrees. Propose, don't delete.
8. **Skills cross-reference integrity** — broken `qariah-*` references between skills; a skill citing a doc/path that moved (this re-architecture added several cross-refs worth keeping honest). **Shared-core drift:** `qariah-contribute` and `qariah-sprint-run` are two thin front-ends over one engine (`qariah-sprint-execute`) + `docs/operations/verification-tiers.md`. Flag if either skill has grown a *duplicated copy* of a shared rule (fork discipline, the subagent + two-stage-review loop, verification tiers) instead of referencing the canonical source — or if either dropped its `SHARED CORE` header / dual-use note.
9. **Upstream PR queue** — current open Qariah-authored Bayaan PR count + any merged/closed since the last sweep (informs the Tier-2 re-ping cadence).

## How it reports — NEVER auto-commit to `qariah-main`

- Write findings to `planning/hygiene-sweep-{YYYY-MM-DD}.md` — each proposed edit with the exact file + line + before/after.
- For mechanical, unambiguous fixes (a dead path, an already-resolved TECH_DEBT row), open a PR on a `chore/hygiene-{date}` branch for one-click review.
- For judgment calls (collapsing a sprint entry, retiring a divergence row), list them as recommendations — do **not** apply them.
- Surface the report; let the user merge/apply.

## Guardrails

- **Proposal-only.** No writes to CLAUDE.md / memory / ledgers on `qariah-main` without the user merging the PR.
- This is documentation hygiene — it does **not** touch app code, run the boot-gate, or publish.
- A stale reference that turns out to be a real bug (a hard-rule pointing at a deleted guard) is **signal** — flag it prominently, don't bury it in the report.

## When NOT to use

- Mid-sprint (it'll churn files the sprint is editing). Run between sprints.
- As a substitute for the quarterly `divergence-audit` (that's the deep ledger pass).
