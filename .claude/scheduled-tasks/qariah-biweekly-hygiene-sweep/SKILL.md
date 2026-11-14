---
name: qariah-biweekly-hygiene-sweep
description: Bi-weekly Qariah v2 docs/state hygiene sweep (proposal-only — audits CLAUDE.md rotation, memory single-home rule, ledgers; never auto-commits to qariah-main)
---

> **Standing rules to load first:** read `docs/operations/standing-rules/process-agents.md` before you start (CLAUDE.md, "Standing rules", says when each file applies).

> **DISABLED on 2026-11-06 (owner plan).** The weekly retro (`.claude/routines/qariah-weekly-retro.md`) runs this sweep every second week, and the Mac task `bi-weekly-claude-self-improvement` does the memory check. This file stays for its history; the task does not fire.

Run the bi-weekly Qariah v2 documentation + project-state hygiene sweep.

Guard first: run `bash ~/.claude/skills/machine-preflight/preflight.sh`. If `~/claude/qariah-v2` is absent, or the machine is offline, or `auth:gh` reports a gap, note the named skip reason from the preflight output and exit cleanly — do not retry.

## Step 1 — set up a clean audit worktree (do NOT assume the checkout's branch)

`~/claude/qariah-v2` is routinely parked on a release branch with uncommitted work, and a branch that lacks the audit script gives `MODULE_NOT_FOUND` — the TECH_DEBT #187 failure exactly. Never switch that checkout's branch, never stash, never commit in it. Instead:

```
cd ~/claude/qariah-v2
git fetch origin
git worktree add -f .claude/worktrees/hygiene-audit origin/qariah-main --detach
```

Keep the worktree INSIDE the repo — `.claude/worktrees/` is the repo's convention and is gitignored, so it never dirties `git status`. Do not use `/tmp`: paths outside the project directory draw extra permission prompts, and macOS clears `/tmp` between runs. Remove it at the end with `git worktree remove --force .claude/worktrees/hygiene-audit`.

## Step 2 — run the audit script FIRST

```
node .claude/worktrees/hygiene-audit/scripts/hygiene-sweep-audit.mjs
node .claude/worktrees/hygiene-audit/scripts/hygiene-sweep-audit.mjs --json
```

It is strictly read-only and collapses the whole read phase into one invocation: CLAUDE.md rotation compliance, branch-model-vs-reality, the working-memory path, stale evergreen path references, stale branches and PRs, ACTIVE_SPRINTS truthfulness, feature flags, skills cross-references, and the upstream PR queue.

Do NOT hand-roll compound shell pipelines to re-derive what it already reports. Every ad-hoc `git show … | grep …; gh pr view …` string is unique, so no permission allowlist can match it and each one re-prompts — that is the exact cost this script removes. If you need a check it does not cover, ADD IT TO THE SCRIPT and mention that in your report.

Use the `--ref=<ref>` flag to target a different ref. Do NOT use `HYGIENE_REF=<ref> node …`: an env-var prefix moves the command outside the allowlisted `node …` prefix and re-prompts.

**The script fails loudly on purpose.** If it exits non-zero, fix the input — do not proceed to write a report. Never judge the run by piping it through `head`/`sed`, which masks the exit code.

## Step 3 — judgment, proposals, report

Invoke the project skill `qariah-hygiene-sweep` (in `.claude/skills/`) and follow it. It is PROPOSAL-ONLY: it writes a report or opens a chore PR and NEVER auto-commits to `qariah-main`. Honor that absolutely — unless the owner is present in the conversation and explicitly tells you to implement the recommendations.

Two items the script deliberately leaves to a human read:

1. **Memory single-home rule:** in the qariah-v2 memory folder `~/.claude/projects/-$(printf %s "${HOME#/}" | tr / -)-claude-qariah-v2/memory/` (derive it each run: the folder name follows the macOS user, and it changed with each account move), `project_sprint_state.md` must contain ONLY sprints whose PRs are still unmerged — check each with `gh pr view N --json state`. Merged sprints' sections and their MEMORY.md index lines should be deleted (CLAUDE.md owns merged history). Verify every `[...](file.md)` link in MEMORY.md resolves. Memory-file fixes may be applied directly (memory is not the repo); repo fixes stay proposal-only.

2. **Forward-port debt between `qariah-main` and the release branch.** Run
   `bash ~/.claude/bin/qariah-forward-port-debt.sh`. It is read-only. It lists every
   `fix`/`feat`/`perf` commit from the last 14 days that sits on one branch only.
   Production ships from the release branch, so a fix on `qariah-main` alone never
   reaches users. Omar gave the same instruction three times in two days — 2026-09-01
   (twice) and 2026-09-02: "merge to both release and main". Report the count and the
   tooling commits. **Do not cherry-pick.** The branches sit on different Expo majors,
   and much of the divergence is deliberate. Two limits to state in the report: the
   script matches subject lines, so an adapted port can still show as debt; and a
   long-running release line always carries real divergence.

3. **DIVERGENCE_LEDGER drift** — a light pass only. The deep quarterly pass is the separate `qariah-quarterly-divergence-audit` task; do not duplicate it here.

The CLAUDE.md rotation convention (established 2026-07-19, first actually enforced on `qariah-main` by commit `b557bcdb` / PR #359 on 2026-09-01): since 2026-11-08, `## Last updated` in CLAUDE.md holds the newest dated entry (the script allows at most 3); older entries and the `## Dated history (collapsed …)` one-liners live in `docs/operations/claude-md-history.md`; new standing rules are folded, deduplicated, into the theme files in `docs/operations/standing-rules/` (CLAUDE.md keeps the index, `## Standing rules (consolidated …)`). The script checks all three mechanically.

Output: a concise report of findings + proposals (and the chore-PR link if one was opened). If everything is clean, say so in two sentences and stop — do not invent work.