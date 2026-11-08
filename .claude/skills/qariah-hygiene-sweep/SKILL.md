---
name: qariah-hygiene-sweep
description: Periodic (every second week, from the weekly retro) documentation + project-state hygiene sweep for Qariah v2. PROPOSAL-ONLY — it audits CLAUDE.md, memory/, TECH_DEBT, DIVERGENCE_LEDGER, ACTIVE_SPRINTS, skills cross-references, and stale file/flag/script references, then writes a report or opens a chore PR; it NEVER auto-commits to qariah-main. Use when the user says "hygiene sweep", "clean up the docs", "audit CLAUDE.md", "tidy project state", or when the weekly retro runs it (every second week).
---

# Qariah v2 Hygiene Sweep (proposal-only)

> **Standing rules to load first:** read `docs/operations/standing-rules/process-agents.md` before you start (CLAUDE.md, "Standing rules", says when each file applies).

CLAUDE.md is large and append-only; `memory/`, `TECH_DEBT.md`, `DIVERGENCE_LEDGER.md`, and `ACTIVE_SPRINTS.md` drift between sprints. This sweep keeps them honest **without** the risk of an autonomous agent silently rewriting the operational source of truth. Like the upstream-sync cron and the triage-bot, it **proposes; the human approves** — it writes a report / opens a PR, and **never auto-commits to `qariah-main`.**

**Cadence:** every other week (the 1-day sprint cadence churns these files fast). Trigger-on-size is a fine alternative — also run when CLAUDE.md crosses a line budget.

## Run the audit script FIRST — do not hand-roll the read phase

**Do not assume the checkout is on `qariah-main`.** `~/claude/qariah-v2` is routinely parked on a
release branch with uncommitted work, and a branch that lacks the script gives `MODULE_NOT_FOUND` —
the TECH_DEBT #187 failure exactly. Run it from a throwaway worktree pinned to the ref you are
auditing:

```bash
cd ~/claude/qariah-v2
git fetch origin
git worktree add -f .claude/worktrees/hygiene-audit origin/qariah-main --detach
node .claude/worktrees/hygiene-audit/scripts/hygiene-sweep-audit.mjs           # human-readable
node .claude/worktrees/hygiene-audit/scripts/hygiene-sweep-audit.mjs --json    # machine-readable
```

Remove it when done: `git worktree remove --force .claude/worktrees/hygiene-audit`.

**Keep the worktree inside the repo, not in `/tmp`.** `.claude/worktrees/` is the repo's existing
convention (hard-rule #10) and is gitignored (`.gitignore:179`), so it never dirties `git status`.
Paths outside the project directory draw extra permission prompts — the very cost this design removes
— and macOS clears `/tmp`, so a `/tmp` worktree silently disappears between runs.

The script resolves the repo root from its own file location, so the caller's working directory does
not matter — but the file still has to exist on disk, which is what the worktree guarantees.

One strictly read-only invocation covers items 1–9 below that a script can settle: CLAUDE.md rotation
compliance, branch-model-vs-reality, the memory-dir path, stale evergreen path references, stale
branches + PRs, ACTIVE_SPRINTS truthfulness, feature-flag declarations, skills cross-references, and
the upstream PR queue. It prints findings with severities; **your job is the judgment, the proposals,
and the report** — the script never writes anything and never decides anything.

**Why this matters operationally:** the sweep used to issue ~20 ad-hoc compound shell pipelines
(`git show … | grep …; echo …; gh pr view …`). Every one is a unique command string, so a permission
allowlist can never match them and each run re-prompts a dozen-plus times. One script = one allowlist
entry. **If you find yourself writing a new compound pipeline to audit something, add it to the script
instead** — that is the whole point, and it makes the check repeatable next fortnight.

It reads via `git -C <root> show <ref>:<path>`, so a dirty checkout is neither read from nor
disturbed. Override the target with the **`--ref=` flag** (default `origin/qariah-main`) — not the
`HYGIENE_REF` env var, which still works but breaks the allowlist match (see Permissions). `git fetch
origin` first: the script aborts on an unresolvable ref rather than guessing.

**It fails loudly on purpose.** An unreadable ref or tree used to yield empty strings that scored as
"convention violated", producing confident HIGH findings against a compliant repo at exit 0. It now
validates the repo and ref at startup and aborts non-zero on any failed load-bearing read. **If it
exits non-zero, do not proceed to write a report — fix the input.** And never judge a run by piping it
through `head`/`sed`, which masks the exit code.

Two things still need a human read, and the script says so: **memory single-home compliance** (verify
each PR referenced in `project_sprint_state.md` with `gh pr view N --json state`) and
**DIVERGENCE_LEDGER drift**.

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

## Permissions

The sweep is read-only apart from writing its own report, so it should run with almost no prompting.
Add these to `.claude/settings.local.json` (both settings files are gitignored, so this cannot be
committed — it is per-machine setup):

```jsonc
"Bash(node .claude/worktrees/hygiene-audit/scripts/hygiene-sweep-audit.mjs:*)",  // the whole read phase
"Bash(node scripts/hygiene-sweep-audit.mjs:*)",                                   // when cwd IS a qariah-main tree
"Bash(git fetch:*)", "Bash(git show:*)", "Bash(git ls-tree:*)", "Bash(git ls-remote:*)",
"Bash(git rev-list:*)", "Bash(git log:*)", "Bash(git merge-base:*)", "Bash(git worktree:*)",
"Bash(gh pr list:*)", "Bash(gh pr view:*)", "Bash(gh pr diff:*)", "Bash(gh variable list:*)"
```

Use `--ref=<ref>`, never `HYGIENE_REF=<ref> node …`: an env-var prefix moves the command outside the
`node …` prefix and re-prompts — reintroducing the exact problem this script removes.

The **write** phase (report file, `chore/hygiene-{date}` branch, `gh pr create`) is deliberately NOT
allowlisted: those are real mutations and should be approved each time. So it is the *read* phase that
runs prompt-free, not the whole sweep.

Keep entries **prefix-shaped** (`git show:*`), not literal one-off command strings — the existing
allowlist has accumulated dozens of hyper-specific entries like a full `npx create-expo-app …` line,
which match exactly once and never again. And prefer one script invocation over a compound pipeline:
`a && b | c` is a single opaque string to the matcher, so it prompts every time even when every
component is allowlisted.

⚠️ **Before concluding the allowlist "works", check the effective permission mode.** As of 2026-09-01
`.claude/settings.local.json` sets `permissions.defaultMode: "bypassPermissions"` at project scope,
which overrides the user-scope `default` — so on this machine nothing prompts regardless of the allow
list, and the allowlist's benefit cannot be observed locally. Treat allowlist correctness as reasoned,
not measured, until that mode changes.

## Guardrails

- **Proposal-only.** No writes to CLAUDE.md / memory / ledgers on `qariah-main` without the user merging the PR.
- This is documentation hygiene — it does **not** touch app code, run the boot-gate, or publish.
- A stale reference that turns out to be a real bug (a hard-rule pointing at a deleted guard) is **signal** — flag it prominently, don't bury it in the report.

## When NOT to use

- Mid-sprint (it'll churn files the sprint is editing). Run between sprints.
- As a substitute for the quarterly `divergence-audit` (that's the deep ledger pass).
