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
- Working memory: `~/.claude/projects/-Users-omarzarka-claude-qariah-v2/memory/`
- Skills: `.claude/skills/` (project-aware) + `~/.claude/skills/` (cross-project)

## Last updated

2026-05-04 — Sprint 4 (user-state sync via QF user-data API) **CLOSED**. Picks up the Sprint 3 deferred scope unchanged. Shipped `services/userState/` with 11 modules: typed wrappers over QF user-data API using `x-auth-token` + `x-client-id` headers (NOT `Authorization: Bearer`); local SQLite cache (`userState.db` separate from `playlists.db`) with day-one schema versioning; offline write queue with 200/800/3200 ms × 3 exponential backoff; auth-gated side-effects in `favoriteRecitersStore.ts` (favorites → `qariah:favoriteReciterIds` preference) and `recentlyPlayedStore.ts` (`startNewChain` → `reading_session`); idempotent api-v2 → QF migration shim with `@qariah:v2migrationDone` flag; `<UserStateProvider>` wired into `app/_layout.tsx` as a child of `<AuthProvider>`. Sprint 0 carry-overs landed: `LANG=en_US.UTF-8` prefix on `prebuild`, `scripts/bootstrap-android-local-properties.js` chained into `postinstall`, `scripts/wait-for-app-launch.sh` for boot-gate auto-detect. Stretch: `scripts/verify-catalog-urls.ts` now sniffs the first 64 bytes via Range request and asserts magic bytes match the declared content-type (Sprint 3 lesson). Boot-gate verified iOS + Android via `expo export` Metro bundle test (49 MB hbc both platforms) + native builds. See `planning/retro-sprint-4.md`.

**New standing rule (Sprint 4):** `npx expo export --platform ios|android` is the cheapest pre-build smoke test — catches missing imports, type-name typos, circular deps. Run during sprint close before any `npm run ios|android`.

**Pre-Sprint-4 post-fix user verification (same day Sprint 3):** the previously-broken Safa surahs (55/56/57 Qaloon + 29 Susi) all stream cleanly on iOS. See `planning/retro-sprint-3.md`.
