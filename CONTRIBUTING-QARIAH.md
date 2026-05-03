# Contributing to Qariah v2

Qariah v2 is a fork of `thebayaan/Bayaan` rebranded for the female-reciter Quran app market. Most of the contribution model inherits from Bayaan's `CONTRIBUTING.md` — read that first.

This file documents the **Qariah-specific** rules layered on top.

## Operating principles

1. **Multi-tenant first.** Before adding any divergent change, ask: *"can this be a multi-tenant config in Bayaan?"* If yes, refactor in Bayaan and PR upstream; Qariah's config differs.
2. **Feature flags, not deletions.** Hide features Qariah doesn't want via `config/featureFlags.ts`; never delete the upstream code. Deletions are merge-conflict nightmares.
3. **DIVERGENCE_LEDGER.md is the single source of truth** for fork debt. Every divergence gets a row.
4. **Branding-conformance lint is a hard CI gate** — hardcoded "Bayaan" or "thebayaan.com" outside `config/branding.ts` fails the build.

## Branch model

- `qariah-main` — primary working branch. Tracks `origin/qariah-main`. Periodically merges from `upstream/develop` (Bayaan's main feature branch).
- `chore/upstream-sync-{date}` — created weekly by the upstream-sync cron; reviewed manually before merging into `qariah-main`.
- `qariah/{feature}` — feature branches off `qariah-main`. PR'd into `qariah-main`.
- Sprint worktrees per the inherited Sprint discipline from `~/claude/quran-core` (see `~/.claude/skills/qariah-sprint-kickoff/SKILL.md`).

## Pull request discipline

- **PR target is `qariah-main`**, not `main`.
- Before opening a Qariah PR: run `npx prettier --write` and `npx tsc --noEmit` (same as Bayaan).
- **Branding check:** if your PR adds any hardcoded brand string, the `branding-conformance.yml` CI workflow will fail. Move the string to `config/branding.ts` or, if it's genuinely allowed (a docs file, a comment, etc.), add the file path to the allowlist in `.github/workflows/branding-conformance.yml`.
- **Divergence-ledger update:** if your PR introduces or removes a divergence from upstream Bayaan, update `DIVERGENCE_LEDGER.md` in the same PR.
- **Boot-gate verification:** PR description must include confirmation that you ran `npm run ios` and `npm run android`, the app launched past splash, and the changed surface works end-to-end. Typecheck-passing alone is not sufficient.
- **Multi-tenant discipline:** if your PR is the *implementation* side of a multi-tenant refactor that should be upstreamed, link the upstream Bayaan PR in your description.

## Upstreaming workflow

When a divergence is identified as upstream-able:

1. Run the `upstream-first-refactor-check` skill to design the multi-tenant refactor.
2. Create a feature branch in `~/claude/Bayaan` (the Bayaan working tree, not qariah-v2). Push to `omar-zarka/Bayaan`. Open PR to `thebayaan/Bayaan develop`.
3. Once that PR merges, the next weekly upstream-sync into Qariah picks it up automatically. Qariah's `config/branding.ts` (or equivalent) just sets a different value.
4. Update `DIVERGENCE_LEDGER.md` row from "Local-only" to "Upstream PR merged."

## Sprint discipline

Sprints run in worktrees. Each sprint:

1. Kickoff: `qariah-sprint-kickoff` skill (reviews divergence ledger, checks for pending upstream merges).
2. Work in worktree branch.
3. Post-sprint: `qariah-post-sprint` skill (boot-gate verification on iOS + Android, retro, update divergence ledger and TECH_DEBT.md).

## Where things live

- `config/branding.ts` — every brand string, link, color, asset path.
- `config/featureFlags.ts` — every feature gate.
- `services/auth/` — Qariah-only (Bayaan has no auth).
- `services/userState/` — Qariah-only (QF user-store sync layer).
- `assets/data/catalog.json` — Qariah's bundled reciter catalog fallback.
- `data/reciters-fallback.json` — replaced with Qariah's catalog (Bayaan schema preserved).
- `planning/` — Qariah-specific planning docs and ADRs.
- `DIVERGENCE_LEDGER.md` — the single source of truth on fork debt.
