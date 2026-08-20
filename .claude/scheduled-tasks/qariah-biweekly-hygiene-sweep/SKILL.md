---
name: qariah-biweekly-hygiene-sweep
description: Bi-weekly Qariah v2 docs/state hygiene sweep (proposal-only — audits CLAUDE.md rotation, memory single-home rule, ledgers; never auto-commits to qariah-main)
---

Run the bi-weekly Qariah v2 documentation + project-state hygiene sweep.

Guard first: if `~/claude/qariah-v2` is missing or the machine is offline (no `gh auth status` / network), note the skip reason and exit cleanly — do not retry.

Work from the MAIN checkout `~/claude/qariah-v2` (branch `qariah-main`; `git fetch origin` first). Invoke the project skill `qariah-hygiene-sweep` (in `.claude/skills/`) and follow it — it is PROPOSAL-ONLY: it audits CLAUDE.md, memory/, TECH_DEBT.md, DIVERGENCE_LEDGER.md, planning/ACTIVE_SPRINTS.md, skills cross-references, and stale file/flag/script references, then writes a report or opens a chore PR. It NEVER auto-commits to qariah-main. Honor that constraint absolutely.

In addition to the skill's own checklist, audit these two conventions established 2026-07-19:
1. **CLAUDE.md rotation:** `## Last updated` holds at most 3 full dated entries; older entries are one-liners in `## Dated history (collapsed …)`; new standing rules live in the themed `## Standing rules (consolidated …)` section (deduplicated), not only inside dated entries. If a sprint close violated this, include the exact proposed collapse/fold in the report or chore PR.
2. **Memory single-home rule:** in `~/.claude/projects/-Users-omarzarka-claude-qariah-v2/memory/`, `project_sprint_state.md` must contain ONLY sprints whose PRs are still unmerged (check each referenced PR with `gh pr view N --json state`); merged sprints' sections + their MEMORY.md index lines should be deleted (CLAUDE.md owns merged history). Also verify every `[...](file.md)` link in MEMORY.md resolves to an existing file. Memory-file fixes may be applied directly (memory is not the repo); repo fixes stay proposal-only.

Output: a concise report of findings + proposals (and the chore-PR link if one was opened). If everything is clean, say so in two sentences and stop — do not invent work.