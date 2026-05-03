# Qariah v2 — Rebuild Plan

## Strategy

**Fork-and-rebrand of `thebayaan/Bayaan`.** Qariah v2 inherits Bayaan's full UI/UX/feature surface verbatim and overrides only at well-defined seams: branding, audio catalog, auth/identity, and a small set of feature gates.

This is intentionally not a clean rebuild. The full reasoning is in `adr-qariah-0001-fork-and-rebrand.md` and the upstream planning doc at `~/.claude/plans/dapper-chasing-pinwheel.md`.

## Divergence model

Every divergence from upstream Bayaan falls into one of three buckets:

1. **Multi-tenant config** — branding strings, feature flags, catalog source URLs, etc. Refactor in upstream Bayaan to read from config; Qariah's config is just different. PR upstream so Bayaan stays a clean multi-tenant base. *This is the preferred mode for most divergences.*
2. **Qariah-only divergence** — auth flow (Bayaan has none), QF user-state sync (Bayaan stores locally only). Lives in Qariah-only files; minimal touch on Bayaan source. Optional upstream PRs to add opt-in seams (low priority).
3. **Permanently dropped** — background video overlay (legacy Flutter Qariah feature, not in Bayaan and not coming back).

Every divergence is logged in `DIVERGENCE_LEDGER.md` with a "Upstream-able?" status.

## Sprint plan

### Sprint 0 — Repo + SDLC bootstrap (~3–5 days) ✅ COMPLETE 2026-05-03
Repo forked, SDLC scaffolding in place, qariah-v2 builds on both platforms with placeholder Qariah branding. (See sprint plan in dapper-chasing-pinwheel.md for the full task list.)

**Acceptance criteria — all met:**
- ✅ Repo forked from `thebayaan/Bayaan` to `omar-zarka/qariah-v2`
- ✅ SDLC scaffolding in place: `DIVERGENCE_LEDGER.md`, `config/branding.{js,d.ts}`, `config/featureFlags.ts`, branding-conformance CI lint, fork-discipline skills, weekly upstream-sync cron
- ✅ Multi-tenant identity layer: `app.config.ts` reads name/slug/scheme/bundleId/icon/splash/privacy URL from `config/branding`
- ✅ Boot-gate verified on both platforms: Android emulator (`com.qariah.app` installed, "Qariah" label, launched past splash); iOS Simulator iPhone 16 Pro (Welcome-to-Qariah onboarding rendered, brand icon visible)

Retro: see [retro-sprint-0.md](./retro-sprint-0.md).

### Sprint 1 — Catalog swap + multi-tenant feature gates (~1 week)
Author `catalog.json` from existing Qariah reciter data, schema-aligned with Bayaan's `reciters-fallback.json`. Bundle as fallback. Hide adhkar / ambient / push / background-video via feature flags. PR multi-tenant refactors upstream to Bayaan. Refactor every inherited Bayaan UI string (settings, share text, credits, watermark, etc.) to read from `config/branding` so the branding-conformance CI lint goes green.

**Sprint 1 exit criteria (must be met before close):**
- All Sprint 1 acceptance criteria pass on device (catalog rendered, hidden features actually hidden)
- **Branding-conformance CI lint is GREEN** — every hardcoded "Bayaan" / "thebayaan.com" outside the workflow allowlist either reads from `config/branding` or has been moved to a justified allowlist exception
- Boot-gate passes on iOS + Android with the Qariah catalog loaded
- New divergence rows in `DIVERGENCE_LEDGER.md` for each multi-tenant refactor; upstream PRs drafted for the ✅ ones

### Sprint 2 — Audio playback against Qariah catalog (~1 week)
Verify audio URL resolution, fix any CDN-specific quirks, wire one reciter's existing ayah-timing data to validate the follow-along codepath at launch.

### Sprint 3 — QF OAuth auth (~1–2 weeks)
Scaffold `services/auth/` with OAuth2 PKCE. Use existing api-v2 dev `client_id`/`client_secret`. Login screen + token persistence + refresh.

### Sprint 4 — User-state sync via QF (~1–2 weeks)
Scaffold `services/userState/` as typed wrappers over QF's `/collections`, `/bookmarks`, `/reading-sessions`, `/preferences`. Local SQLite write-through cache + offline queue. Map favorites → `collection.__default__` + bookmarks; last-played → reading-session.

### Sprint 5 — Production readiness + launch (~1–2 weeks)
Request fresh prod QF credentials. Final branding pass. Migration story for Flutter prod users. App Store + Play Store submission. TestFlight / Internal Testing rollout.

## Feature surface for v2 (what's in / what's out)

### Kept from Bayaan (inherited automatically)
Audio playback engine (via `@bayaan/audio` adapter once RFC-004 lands), reciter browse, surah list, downloads, simple bookmarks, theme picker, default reciter, onboarding, search, **multi-translation overlay + reordering** (kept — great feature), **tafsir overlay** (kept — Bayaan's Quran.com integration is solid), **sleep timer** (kept — standard Quran-app feature).

### Hidden via feature flags in v2 (revisitable in v2.x)
Adhkar / Tasbeeh module, user uploads / custom MP3 imports, word-by-word transliteration, ambient audio overlay, push notifications, colored highlights + per-verse notes (binary bookmarks only at launch).

### Permanently dropped
Background video overlay (legacy Flutter Qariah feature; not in Bayaan; not worth the maintenance cost).

### Deferred for ayah-timing reasons
Ayah follow-along works for one reciter at v2 launch (the one with existing timing data). v2.x backfill via aeneas + manual review pipeline, reciter-by-reciter rollout.

## v2.x backlog (captured for visibility)

Notes, colored highlights, reciter rich profiles, push notifications, CarPlay/Android Auto, ayah-timing pipeline rollout, catalog CMS, expanded user-state sync (notes/highlights once feature flags un-hide), ambient audio overlay re-evaluation.

## Verification triggers

The plan is right if, six weeks from now:
- `~/claude/qariah-v2` builds cleanly on both iOS and Android
- A user can sign in via QF OAuth, play a Qariah female-reciter surah end-to-end, mark a favorite, uninstall and reinstall, sign back in, and see the favorite restored
- At least 4 successful weekly upstream sync merges from `thebayaan/Bayaan develop`
- DIVERGENCE_LEDGER.md has fewer than ~15 entries (we successfully upstreamed most)
- api-v2 marked deprecated in planning docs
