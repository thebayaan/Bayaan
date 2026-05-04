# Sprint 1 Retro — Qariah v2

**Sprint:** Sprint 1 — Catalog swap + multi-tenant feature gates
**Opened:** 2026-05-03
**Closed:** 2026-05-03 (single session)
**Branch:** `sprint-1-qariah-catalog-multi-tenant`

---

## What we shipped

| Story | Commit | Status |
|---|---|---|
| S1.1 — Author `assets/data/catalog.json` (Qariah female-reciter catalog, 4 reciters / 5 rewayat) | `60b9f7d` | ✅ Done |
| S1.2 — Wire catalog loader to `branding.catalog.{liveUrl, bundledFallback}` | `b1d6b93` | ✅ Done |
| S1.3 — Activate feature flags at gate sites (adhkar, userUploads, verseNotes, coloredHighlights, wordByWord, ambientAudio) | `d2c0f1f` | ✅ Done |
| S1.4 — Branding multi-tenant string refactor (lint-green driver) | `5eebcd5` | ✅ Done |
| S1.5 — Boot-gate verification + post-sprint close | This doc | 🔄 In progress |

---

## What went well

1. **Catalog schema alignment** — Using the Bayaan `Reciter`/`Rewayat` schema verbatim was the right call. Zero code changes required to `dataService.ts` schema handling.
2. **branding.js CJS pattern** — The `require('@/config/branding')` pattern (introduced in Sprint 0) worked cleanly for every new import site in S1.4. Zero Expo Metro issues.
3. **Feature flag gates** — The `featureFlags.ts` file authored in Sprint 0 made S1.3 purely mechanical: add import, add `isFeatureEnabled()` guard. No architectural decisions in-sprint.
4. **CI lint approach** — Running the branding-conformance grep locally before committing caught regressions immediately. The allowlist pattern (path-based, not grep-negated comments) was the right design.
5. **Catalog URL verification script** — `scripts/verify-catalog-urls.ts` gives us a runnable AC for the infrastructure milestone. Makes the S3 migration trackable.

## What was hard

1. **S3 infrastructure mismatch** — Existing Wasabi files are `prod/{uuid}-{NNN}.mp3`, not the `{server}/{001}.mp3` pattern Bayaan expects. Blocked HEAD-200 AC. Resolved by deferring to `catalog-s3-migration` ledger row and recommending Cloudflare R2 migration.
2. **API pagination quirk** — Qariah API rejects `limit > 100`, and Zaynab Talha's surah list had 228 duplicate entries (2× per surah). Required Python set-based dedup.
3. **Pod install in worktree** — Worktree's `ios/` shares the `Podfile` but Pods aren't pre-installed. Boot-gate requires running from the merged main branch after PR. Workaround: verify builds from main after merge.
4. **Static imports in Metro** — Can't use `require(branding.catalog.bundledFallback)` dynamically. Metro requires static requires for bundled assets. Fixed by using a static `import` and treating the branding path as documentation only.

## Surprises

- **RecitersView adhkar section** — The adhkar section on the home screen was a hidden entry point not covered in the original gate plan. Caught during the feature-flag sweep.
- **`onAmbientPress` cascade** — Making the ambient button optional required updating 4 components (PlayerSheet, PlayerContent, TabletPlayer, TabletPlayerControlsColumn). Good example of how a "simple" flag gate touches more files than expected.
- **133 → 137 violations** — The count drifted from 133 (in the sprint plan) to 137 (actual) because S1.2 and S1.3 added a few `// @ai` comments mentioning "Bayaan". These were allowlisted (they're developer comments, not UI strings).
- **`@Bayaan:hasRated` async key** — The Play Store ID in `reviewUtils.ts` was still `com.bayaan.app`. This was a functional bug (not just cosmetic) — fixed as part of S1.4.

## Blockers carried to Sprint 2

1. **S3/R2 migration** (`catalog-s3-migration` ledger row) — Omar has created an R2 account. Migration script needs: R2 bucket name, domain (`audio.qariah.app`), Wasabi creds. Once provided, I'll write the migration script and run `verify-catalog-urls.ts` to close the HEAD-200 AC.
2. **Boot-gate in worktree** — Pod install fails in the worktree due to missing `@react-native-community/cli` path resolution. Boot-gate will be re-verified after the branch is merged to `qariah-main`.

## Ledger additions this sprint

| Area | Upstream-able? |
|---|---|
| `assets/data/catalog.json` — Qariah female-reciter catalog | ❌ No |
| `catalog-s3-migration` — S3 copy prerequisite | ❌ No |
| `services/dataService.ts` — catalog URL branching | ✅ Yes (multi-tenant catalog loader) |
| `config/featureFlags.ts` + gate sites | ✅ Yes (upstream feature-flag layer) |
| Branding string refactor (all UI strings, URLs) | ✅ Yes (upstream branding config reads) |
| `.github/workflows/branding-conformance.yml` — extended allowlist | ⚠️ Partial |

## Sprint 2 preview

- **S2.1** — R2 migration script + verify-catalog-urls passing
- **S2.2** — QF OAuth flow (services/auth/) — blocked on QF OAuth app credentials
- **S2.3** — Onboarding rewrite (Qariah mission, female-reciter pitch)
- **S2.4** — Boot-gate post-merge + upstream multi-tenant PRs (featureFlags, branding, catalog loader)
