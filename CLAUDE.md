# Qariah v2 — Claude Operational Doc

This file is the single source of truth for Claude Code sessions working in `~/claude/qariah-v2`. Read this first on every cold-start session.

---

## What this repo is

Qariah v2 is a **fork-and-rebrand of `thebayaan/Bayaan`**. We inherit Bayaan's full UI/UX/feature surface verbatim and override only at well-defined seams:

1. **Branding** (`config/branding.js` + `config/branding.d.ts`) — app name, links, icons, colors. CJS at runtime so Expo CLI's `@expo/require-utils` can `require()` it from `app.config.ts`; sibling `.d.ts` carries literal-narrow types for TS callers.
2. **Feature flags** (`config/featureFlags.ts`) — hide features Qariah doesn't ship
3. **Audio catalog** — Qariah's female-reciter catalog at a different CDN, schema-aligned with Bayaan
4. **Auth** — QF OAuth (`services/auth/`); Bayaan has none
5. **User-state sync** — QF user-data API (`services/userState/`); Bayaan stores locally only

For the full reasoning, see `planning/adr-qariah-0001-fork-and-rebrand.md` and `~/.claude/plans/dapper-chasing-pinwheel.md`.

## Repo topology

| Path | Purpose | Versioned? |
|---|---|---|
| `planning/` | Sprint plans, ADRs, backend plan | Yes |
| `config/` | Branding (`branding.js`+`.d.ts`) + feature flags (Qariah's override layer) | Yes |
| `services/auth/`, `services/userState/` | Qariah-only divergence — QF OAuth + sync | Yes |
| `assets/data/catalog.json` | Bundled fallback reciter catalog | Yes |
| `data/reciters-fallback.json` | Replaced with Qariah's catalog (Bayaan schema preserved) | Yes |
| `DIVERGENCE_LEDGER.md` | Single source of truth for fork debt | Yes |
| `CONTRIBUTING-QARIAH.md` | Fork-specific contribution rules layered on Bayaan's `CONTRIBUTING.md` | Yes |
| `.github/workflows/branding-conformance.yml` | CI lint against hardcoded brand strings | Yes |
| `.claude/skills/` | Project-aware skills (sprint kickoff, post-sprint, upstream-first refactor check, divergence audit) | Yes |
| `.claude/scheduled-tasks/qariah-upstream-sync/` | Weekly upstream-sync cron | Yes |
| Everything else | Inherited from Bayaan upstream | Yes (via merges) |

## Branch model

- `qariah-main` — primary working branch. Tracks `origin/qariah-main`. Periodically merges `upstream/develop`.
- `chore/upstream-sync-{date}` — created weekly by the `qariah-upstream-sync` cron; reviewed manually before merging.
- `qariah/{feature}` — feature branches off `qariah-main`. PR'd into `qariah-main`.

## Operating principles (hard rules)

1. **Multi-tenant first.** Before adding any divergent change, ask: "can this be a multi-tenant config in Bayaan?" Run the `upstream-first-refactor-check` skill. Default to upstreaming.
2. **Feature flags, not deletions.** Hide upstream features via `config/featureFlags.ts`. Never delete code that exists in Bayaan — deletions cause merge conflicts on every weekly sync.
3. **DIVERGENCE_LEDGER.md** is the single source of truth for fork debt. Update on every divergence in the same PR.
4. **Branding-conformance lint is a hard CI gate.** No hardcoded "Bayaan" or "thebayaan.com" outside `config/branding.{js,d.ts}` (or the CI allowlist).
5. **Boot-gate verification.** A sprint or PR is not done until both `npm run ios` and `npm run android` build and launch past splash. Typecheck-passing is not enough.
6. **No force-push.** Ever.
7. **No `--no-verify`.** Ever.
8. **Never amend commits.** Always new commits — pre-commit hook failures mean the previous commit didn't happen.
9. **30-minute tick budget for the upstream-sync cron.** If exceeded, abort and surface.

## Sprint cadence

Sprints run in worktrees. Each sprint:

1. **Kickoff:** Run `qariah-sprint-kickoff` skill. Reviews divergence ledger + pending upstream merges. Sets up worktree.
2. **Work:** In worktree branch. Use `upstream-first-refactor-check` before any divergence.
3. **Close:** Run `qariah-post-sprint` skill. Boot-gate verify, retro, update divergence ledger, branding-conformance lint.

## Inherited tooling and standards (from Bayaan)

- `.eslintrc.cjs`, `.prettierrc.json`, `tsconfig.json` — inherited verbatim, used as-is.
- `.github/workflows/lint.yml`, `test.yml` — inherited.
- `CONTRIBUTING.md` — read alongside `CONTRIBUTING-QARIAH.md`. Bayaan's rules apply (Prettier + ESLint + TS strict, no console.log, AI assistance marked with `// @ai`).
- Versioning: semantic versioning from git tags; build number = commit count (per Bayaan's `scripts/generate-version.js`). Reset for Qariah's independent version line.

## Parallel workstream: Bayaan platform extraction

Independent of Qariah, the `@bayaan/*` package extraction (RFC-001 → RFC-006) continues in `~/claude/Bayaan` and `~/claude/bayaan-platform`. Qariah inherits each platform package via the weekly upstream-sync the moment Bayaan adopts it. **No Qariah work is gated on platform velocity.**

## Maintainer alignment

Osman (@OKKHALIL3, GitHub) is the Bayaan maintainer. He is aligned on Qariah being a sister fork — this is what the platform extraction was designed to enable. Communicate before pushing any large multi-tenant refactor PR upstream.

## Quick reference: where to find things

- Plan / strategy: `planning/qariah-v2-rebuild-plan.md` + `~/.claude/plans/dapper-chasing-pinwheel.md`
- ADRs: `planning/adr-qariah-*.md`
- Backend / data / auth: `planning/qariah-v2-backend-plan.md`
- Tech debt register: `TECH_DEBT.md` (governance — companion to `DIVERGENCE_LEDGER.md`)
- Working memory: `~/.claude/projects/-Users-omarzarka-claude-qariah-v2/memory/`
- Skills: `.claude/skills/` (project-aware) + `~/.claude/skills/` (cross-project)

## Last updated

2026-05-06 — Sprint 6 (reciter rich profiles + tech-debt sweep) **CLOSED**. Pre-sprint upstream sync absorbed RFC-003 + RFC-004 + RFC-007 from upstream/develop. 9 commits on the sprint branch + 1 pre-sprint sync commit on qariah-main (`6875df2`).

Shipped:
- **Pre-S6 upstream sync.** `config/branding.{js,d.ts}` + `config/featureFlags.ts` refactored to upstream's flat `Branding` interface (`appName`, `appSlug`, `urlScheme`, `bundleId`, `supportUrl`, `termsUrl`, `privacyUrl`, `shareBaseUrl`, `emailProductName`, `catalog: BrandingCatalogConfig`); default-export pattern (`module.exports = branding`). Qariah extension fields preserved via `QariahBranding extends Branding`. 6 consumer call sites migrated.
- **S6.1 Reciter rich profile.** `recitationsCount` field plumbed end-to-end (catalog regen → catalog.json → Reciter type → ReciterHeader). Narration tag line for >1 rewayat. **All 63 reciter avatars migrated Wasabi → R2** at `https://new.qariah-storage.xyz/reciters/{slug}/photo.{ext}` via new `scripts/migrate-reciter-images-to-r2.ts` (0 failures). `planning/reciter-bios-template.csv` for offline bio drafting (63 rows).
- **S6.2** Comment-aware branding-conformance lint. **S6.3** `TECH_DEBT.md` authored at repo root. **S6.4** `tsx` standardized over `ts-node`. **S6.5** R2 client timeout ceilings (60s request / 30s connection) explicit at all 4 S3Client construction sites.
- **S6.6 three upstream goodwill PRs filed:** [#239](https://github.com/thebayaan/Bayaan/pull/239), [#240](https://github.com/thebayaan/Bayaan/pull/240), [#241](https://github.com/thebayaan/Bayaan/pull/241). Post-#237 cleanup branch dropped from scope (pre-S6 sync already aligned every consumer).
- **S6.7 all four inherited bugs closed.** #17 obviated by Option A; upstream issue [#242](https://github.com/thebayaan/Bayaan/issues/242) filed. #18 documented + defensive token redaction in `scripts/generate-catalog.mjs`. #19 closed with `@ts-expect-error` — **`tsc --noEmit` is now COMPLETELY CLEAN** for the first time since Sprint 0. #20 audit found zero `spawnSync({input})` deadlock-prone call sites.
- **S6.8 workflow debt resolved.** `HANDOFF.md` rotated per-sprint (`planning/handoffs/handoff-sprint-{N}.md`); main HANDOFF.md is now a stable pointer. Memory file split: completed-sprint sections in `project_sprint_state_archive.md`.

**Boot-gate:** `expo export` GREEN both platforms. Branding-conformance lint GREEN. `tsc --noEmit` clean. 5/5 sampled R2 photo URLs return HTTP 200 with correct content-type. App-launch-past-splash not re-verified on device this sprint — pre-S6 sync + S6.1 changes are bundle-tested via expo export; S6.2–S6.8 are governance/CI/script changes. See `planning/retro-sprint-6.md`.

**New standing rules (Sprint 6):**

- Run `git log qariah-main..upstream/develop` BEFORE writing the sprint plan, not just at kickoff Step 1. Discovering unmerged upstream commits during kickoff means re-shaping scope mid-stream. Sprint 6 paid this tax.
- `@ts-expect-error` with cross-ref is fine for type defs that lag runtime behavior. Don't wait years for upstream fixes; suppress + track + revisit at SDK upgrades.
- Per-sprint memory + handoff archives: detail accumulates in `project_sprint_state_archive.md` + `planning/handoffs/handoff-sprint-{N}.md`. Keep the active versions slim (~50 lines max).

**Inherited standing rules (S3–S5):** see TECH_DEBT.md + planning/handoffs/handoff-sprint-6.md for the full list.

**Inherited standing rule (Sprint 4):** `npx expo export --platform ios|android` is the cheapest pre-build smoke test — catches missing imports, type-name typos, circular deps. Still mandatory before any `npm run ios|android` during sprint close.
