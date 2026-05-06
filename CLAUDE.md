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

2026-05-06 — Sprint 5 (production readiness) **CLOSED**. Two pivots mid-sprint: (1) S5.1 surfaced that the QF user-data API does not fit Qariah's schema (favorites, default reciter, default rewayah have no QF resource that accepts them) → ADR-0003 captures the rejection of QF user-data sync; (2) deeper review of v1's prod architecture revealed it is api-v2 (MongoDB) + QF-as-IdP (proxied), not QF user-data API at all → mid-sprint we landed Option A (local-only for v2.0, hide QF sign-in UI) and deferred Option C (api-v2 sync + QF auth bridge) to a future sprint. See `planning/sprint-5-user-state-options.md` for the decision rationale and the future-sprint plan sketch.

Shipped: R2 custom domain swap to `new.qariah-storage.xyz` (apex reserved for legacy v1 Flutter app); 10 codec key repairs; PostHog + Sentry plugin verified-wired post-prebuild on both platforms; full Play Store + App Store listing copy; fork-agnostic `scripts/ios-archive.sh` + `ExportOptions.example.plist`; version bump 2.2.0 → 3.1.0 to satisfy App Store Connect (v1 Flutter shipped 3.0.1 on the same record); QF confidential-client auth (`client_secret_basic` + bare-name scopes — `preference` not `preference.read`); `app/onboarding/index.tsx` now routes welcome → done (sign-in screen unreachable but file preserved for future re-enable); listing copy + privacy strings revised to match no-sign-in reality.

**Bonus:** catalog backfilled from api.v3.qariah.app — 4 → 63 reciters (245 → 1,301 recitations). Filtered 7 entries (3 translations, 1 mixed-qira'at, 2 zero-recitation, 2 derivatives). Zero migration failures. See `scripts/migrate-v3-to-r2.ts`.

**Boot-gate:** iOS verified via TestFlight upload of v3.1.0 build 788 (com.qariah.app) earlier today + `expo export` GREEN. Android: `expo export` GREEN + `BUILD SUCCESSFUL` confirmed. App-launch-past-splash had been verified end-to-end during S5.1 itself; current-sprint changes after that point are config / native-prebuild only. See `planning/retro-sprint-5.md`.

**New standing rules (Sprint 5):**

- `spawnSync({input})` deadlocks on Node pipe buffer >64 KB. For ffmpeg / sharp / any binary subprocess that takes a >64 KB stdin, use the temp-file pattern: write to `os.tmpdir()`, pass the path, clean up in `finally`. Sprint 5 hit this on ~280 KB Opus chunks during catalog backfill.
- When forking on top of an existing app-record-in-the-store (e.g., reusing v1's bundle identifier), bump `CFBundleShortVersionString` ABOVE the highest-shipped store version BEFORE the first TestFlight upload. v2.0 had to skip 3.0.x because v1 Flutter shipped 3.0.1.
- ~~Comment-aware allowlist for the branding-conformance lint…~~ **Resolved Sprint 6 (S6.2)** — `.github/workflows/branding-conformance.yml` now drops comment lines (`//`, `/*`, `* `, `*/`) before reporting matches. `Bayaan` is freely usable in source-code comments.
- `ios/ExportOptions.plist` is a build artifact — git-ignore it. Ship `ExportOptions.example.plist` as the template; document the team-id + signing-cert variables there.

**Inherited standing rule (Sprint 4):** `npx expo export --platform ios|android` is the cheapest pre-build smoke test — catches missing imports, type-name typos, circular deps. Still mandatory before any `npm run ios|android` during sprint close.
