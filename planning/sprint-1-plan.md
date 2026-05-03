# Sprint 1 — Catalog swap + multi-tenant feature gates

**Opens:** 2026-05-03 (immediately after Sprint 0 close)
**Estimated duration:** ~1 week
**Worktree:** `~/claude/qariah-v2-sprint-1` (fresh sprint-coded worktree per the `qariah-sprint-kickoff` skill — created from `qariah-main` at session start, removed at close)
**Branch:** `sprint-1-qariah-catalog-multi-tenant` → fast-forwards to `qariah-main` at close

## Goal

Make the running app actually feel like Qariah, not a renamed Bayaan: load Qariah's female-reciter catalog, hide Bayaan-only features behind flag gates, and refactor every inherited "Bayaan" / "thebayaan.com" UI string to read from `config/branding`. By close, the home screen shows Qariah's reciters and the branding-conformance CI lint is GREEN.

## Pre-flight (done at kickoff)

- ✅ Upstream check: `upstream/develop` is at `qariah-main`; no pending sync PRs (skill step 1)
- ✅ Divergence ledger reviewed; no rows blocking new sprint scope (skill step 2)
- ✅ Sprint 0 close pushed to `origin/qariah-main`; baseline boot-gate ✓ both platforms (skill step 5 done at Sprint 0 close)

## Stories

### S1.1 — Author Qariah's `catalog.json` (schema-aligned)

Build `assets/data/catalog.json` matching `data/reciters-fallback.json`'s schema (top-level array of reciters, each with `id`, `name`, `date`, `image_url`, `rewayat[].{id, reciter_id, name, style, server, surah_total, surah_list}`).

Source data: existing Qariah female-reciter inventory. Cross-ref with the archived `~/claude/quran-core-archived-sprint-10/` data files for the canonical list of audio paths. Image URLs left null where artwork is pending; design team supplies later.

**ACs:**
- `assets/data/catalog.json` exists and validates against a TS type generated from one of `data/reciters-fallback.json`'s entries
- Catalog has ≥1 reciter with full ayah-timing data (the launch-day follow-along reciter)
- All `server` URLs resolve (HEAD 200, content-type `audio/mpeg`) — verify with a short script

### S1.2 — Wire catalog loader to read from `config/branding`

Refactor `services/dataService.ts` (or wherever `data/reciters-fallback.json` is currently consumed) to read both the live URL and the bundled-fallback path from `branding.catalog.{liveUrl,bundledFallback}` instead of hardcoding. Keep Bayaan's runtime semantics (live fetch with bundled fallback on offline / first launch).

**Multi-tenant upstream PR:** "Bayaan: read catalog source from `config/branding`". Bayaan's defaults preserve current behavior; Qariah just sets a different `liveUrl`. Open this PR after merge.

**ACs:**
- App loads Qariah's catalog from `branding.catalog.liveUrl` on launch (verify with a network log)
- App falls back to bundled `assets/data/catalog.json` when offline (verify with airplane-mode launch)
- Bayaan's `data/reciters-fallback.json` no longer referenced from runtime code (only from a migration shim if needed)

### S1.3 — Activate feature flags at gate sites

Wire `config/featureFlags.ts` reads at the entry points for:
- Adhkar / Tasbeeh module (route entry, tab, home cards)
- Ambient audio overlay (player options sheet)
- User uploads / custom MP3 imports (settings, share-intent handler)
- Word-by-word transliteration (mushaf settings)
- Push notifications (notifications init, settings)
- Colored highlights + per-verse notes (mushaf interactions)
- Background-video overlay (already absent in Bayaan — verify with grep, document as `// permanent: true` no-op gate)

For each: instead of deleting Bayaan's code, wrap the entry point in `if (isFeatureEnabled('adhkar')) { ... }` or equivalent. Hide nav items, no-op handlers, return null from cards.

**Multi-tenant upstream PR:** "Bayaan: introduce `config/featureFlags.ts` layer with multi-tenant defaults". Bayaan ships with all flags `true` (current behavior); Qariah's `featureFlags.ts` overrides specific ones to `false`. Open this PR after merge.

**ACs:**
- On a fresh install, none of the hidden features are reachable from any UI surface (verify by walking nav with Maestro or manual)
- The hidden features' code still exists in source (so weekly upstream sync stays clean)
- Flag flip → re-show works (verify by toggling one flag and rebuilding)

### S1.4 — Branding multi-tenant string refactor (lint-green driver)

Refactor every inherited Bayaan UI string to read from `config/branding`. Sprint 0's lint pre-flight surfaced 133 violations across:

- `app/(tabs)/(d.settings)/{index,_layout,about,credits}.tsx` — "About Bayaan", `https://thebayaan.com/{support,terms,privacy}`, `https://github.com/thebayaan/Bayaan`
- `app/(tabs)/(a.home)/adhkar/[superId]/{index,[dhikrId]}.tsx` — share captions
- `components/sheets/{PlayerOptionsSheet,HomeCardOptionsSheet,SurahOptionsSheet}.tsx` — share captions
- `components/{tablet/TabletSidebar,mushaf/main,reciter-profile/ReciterProfile,share/*,system-playlist/SystemPlaylistHeader,modals/WhatsNewModal}.tsx` — brand strings, share captions, watermark
- `utils/{reviewUtils,shareUtils}.ts` — `@Bayaan:hasRated`, `https://app.thebayaan.com`
- `scripts/{toggle-killswitch,resize-splash-images}.{ts,js}` — paths and identifiers
- `packages/bayaan-types/src/errors.ts` — package-internal type names

Pattern: extract each string into `branding` (e.g., `branding.share.{caption,watermark}`, `branding.urls.{support,terms,privacy,github}` — already partially populated), update call sites to read from `branding`. Where i18n is involved, the i18n key itself stays as a key but the value comes from `branding`.

For genuine "this string can't move to config" cases (e.g., `@Bayaan:hasRated` is an AsyncStorage key whose value would migrate users on rename — needs a migration path), **add the file to the workflow allowlist** and document the exception in a new ledger row.

**Multi-tenant upstream PR:** "Bayaan: source UI strings (settings, share, credits, watermark) from `config/branding`". Bundle with the catalog source PR (S1.2) into one larger refactor. Bayaan's defaults preserve the current strings; Qariah's `branding` provides overrides.

**ACs:**
- Branding-conformance CI lint exits 0 (i.e., GREEN). This is the **hard exit criterion** for Sprint 1.
- No regression in user-visible copy in Bayaan's default config (verify by checking out the multi-tenant PR against Bayaan's `branding` defaults and confirming UI matches)
- AsyncStorage key migrations (if any) tested with a fresh install + an upgrade-from-Bayaan install
- Every allowlist exception added has a ledger row explaining why

### S1.5 — Boot-gate verification + post-sprint close

Re-run the boot-gate on iOS + Android with the Qariah catalog loaded. Confirm:
- Home screen shows Qariah's reciters (not Bayaan's)
- Hidden features are not reachable
- Branding strings throughout the app say "Qariah" / `qariah.app`
- iOS share extension installs and respects the new bundle id

Then run `qariah-post-sprint` skill (steps 1–11) to close.

**ACs:** Same as Sprint 0's boot-gate definition: build + launch past splash on both platforms; no red-screen JS errors; no native crash dialogs.

## Divergences planned (will land in DIVERGENCE_LEDGER.md at close)

| Row | Upstream-able? | Notes |
|---|---|---|
| `assets/data/catalog.json` (Qariah's catalog) | ❌ No | Fork-specific data; not upstream-able. |
| Catalog loader reads from `branding.catalog.*` | ✅ Yes | Multi-tenant refactor PR'd to Bayaan in S1.2. |
| `config/featureFlags.ts` integration at gate sites | ✅ Yes | Multi-tenant flag layer PR'd to Bayaan in S1.3. |
| UI string refactor — settings, share, credits, watermark, etc. | ✅ Yes | Multi-tenant string refactor PR'd to Bayaan in S1.4. Largest single refactor of the sprint. |
| Allowlist exceptions for storage keys / etc. (TBD count) | ⚠️ Partial | Where strings genuinely can't move to config; documented per-row. |

## Upstream PRs queued (open after Sprint 1 close)

1. **Bayaan PR: Multi-tenant `config/branding` source for `app.config.ts` + UI strings.** Bundles the Sprint 0 `app.config.ts` conversion with the Sprint 1 UI string refactor (S1.4). One large PR is easier to review than two small ones for a cross-cutting refactor.
2. **Bayaan PR: Multi-tenant catalog source via `branding.catalog`.** From S1.2.
3. **Bayaan PR: Multi-tenant `config/featureFlags.ts` layer.** From S1.3.
4. **Bayaan PR: `.gitignore` template that distinguishes machine-local Claude state from project-versioned Claude tooling.** Already in the ledger from Sprint 0; bundle with PR-1 if scope allows, else file separately.

## Boot-gate verification plan

- **Cadence:** end of each story (S1.1 → S1.5). Detected fast-feedback loop: boot-gate after each story to catch regressions early.
- **Auto-detect signal:** before running boot-gate for S1.5, implement the action item from the Sprint 0 retro: `scripts/wait-for-app-launch.sh` that polls `xcrun simctl io booted screenshot` SHA stability OR Metro's `Running "main" with` log. Cuts manual confirmation from the loop.
- **Acceptance:** `npm run ios` and `npm run android` both build, install, launch past splash, AND show Qariah's home screen with Qariah's reciters listed. Capture screenshots at `/tmp/qariah-boot-gate-screenshots/sprint-1-{platform}.png`.

## Risks / pre-mortem

- **AsyncStorage key migration in S1.4** could strand existing Bayaan users on `@Bayaan:hasRated`. Mitigation: write a one-shot migration on first launch that copies `@Bayaan:hasRated` → `@Qariah:hasRated` then deletes the old key. Add to S1.4 ACs.
- **Bayaan's catalog loader may have side effects (caching, ETags, version checks)** that break when we swap source. Mitigation: read the existing loader carefully before the refactor; preserve the cache shape. Don't change runtime semantics in S1.2, just the source URL.
- **Lint-green ambition could blow Sprint 1 scope** if 133 violations turn out to need 100+ tiny PRs. Mitigation: refactor in batches by file, not per-string. One PR per top-level dir (settings, components, utils, etc.) keeps PR review manageable. If it really blows scope, defer the lowest-risk strings (e.g., share captions in less-used flows) to Sprint 1.5 and document the carry-over.
- **Audio CDN HEAD-checks (S1.1 ACs)** may rate-limit if we hit hundreds of URLs at once. Mitigation: stagger checks at 1 RPS, document the script.

## Definition of done

- All 5 stories' ACs pass on device for both iOS and Android
- DIVERGENCE_LEDGER updated with new rows
- Branding-conformance CI lint is GREEN
- 3 multi-tenant upstream PRs drafted (catalog source, feature flags, branding strings) — drafted, not necessarily merged; merge cadence depends on Bayaan maintainer availability
- Boot-gate evidence captured and linked from the Sprint 1 retro
- `qariah-post-sprint` skill steps 1–11 executed
- Sprint 1 retro at `planning/retro-sprint-1.md`
- Memory + CLAUDE.md updated for Sprint 2 readiness
