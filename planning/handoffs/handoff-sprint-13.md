# Sprint 13 Handoff — Listen Tab Redesign + Sprint 11 Polish

**Close date:** 2026-05-13
**Branch shipped:** `sprint-13-qariah-listen-tab` → `qariah-main` (PR pending)
**Worktree:** `~/claude/qariah-v2-sprint-13` (to be cleaned up post-merge)
**Plan / retro:** [`planning/sprint-13-plan.md`](../sprint-13-plan.md) + [`planning/retro-sprint-13.md`](../retro-sprint-13.md)

---

## TL;DR

- Listen tab now renders Qariah's 10-row curated layout: Continue Listening → Explore by Surah → Explore by Rewaya → Explore by Country → Translations → Honored Reciters → Paradise Reciters → Newly Added → Full Recording → Your Favorites → Trending This Week.
- Top banner thinner (150 → 75pt) with reciter-face collage background (flag-gated fallback to colored tiles). Second banner copy: just "Shuffle".
- Sprint 11 polish trio resolved (TECH_DEBT #50/#51/#52). Java 21 baked into `npm run android` (#45).
- Curation CSV scaffold + import script for the user to fill `country/honored/paradise` data offline. Honored Reciters + Paradise Reciters + Explore by Country rows are flag-on but empty-gated until that data lands.
- One pre-existing Sprint 11 bug caught by code-review agent and fixed (mis-bucketed `recitationsSkippedNoSlug` for null-surah case).

---

## Carry-forward standing rules (Sprint 13 additions)

Add these to the prior accumulator (CLAUDE.md hard rules + Sprint 11/12 standing rules):

- **Multi-line JSX `{/* … */}` comments need `* `-prefixed continuation lines** so the branding-conformance comment-line filter matches them. (Caught + fixed at `c96c807`.)
- **When sub-agents touch a shared config file** (`config/featureFlags.ts`, `data/reciterCollections.ts`, etc.), pre-commit the seam inline BEFORE dispatching. Phase 0 prevented merge conflicts between Agents A + B in this sprint.

---

## What's left to do (post-merge, user-paced)

### Fill the curation CSV

`planning/sprint-13-reciter-curation.csv` is in the repo. The user fills the `country` (free-form), `honored` (true/false), `paradise` (true/false) columns offline. Then:

```bash
cd ~/claude/qariah-v2
npx tsx scripts/apply-sprint-13-curation.ts
```

This writes:
- `Reciter.country` into `assets/data/catalog.json` (idempotent — only updates changed values).
- `HONORED_RECITER_NAMES` + `PARADISE_RECITER_NAMES` arrays in `data/reciterCollections.ts` (replaces the empty seed arrays).

Then flip `qariahCountryRow: false → true` in `config/featureFlags.ts` (Country row only — Honored + Paradise are already `true`, they just auto-hide on empty arrays).

Verify: open the Listen tab in the sim — Honored Reciters, Paradise Reciters, and Explore by Country rows should now render. Estimated 15 min once the CSV comes back.

### "Newly Added" row population check

Today's catalog has zero reciters with `date` in the last 30 days, so the row auto-hides. When the next `scripts/generate-catalog.mjs` regen happens:
- Check whether `Reciter.date` gets stamped with current timestamps for NEW reciters (good), or whether the generator preserves the old QF api-v3 `created_at` for everything (bad — the row will stay empty forever).
- If the latter, we need a separate `added_at` field on the schema OR a regen-time decision to override `date` for new entries.

### Boot-gate finalization

- iOS sim launch + scroll-through of the new Listen tab layout — done as part of this PR's close.
- Android real-device verification — deferred (matches Sprint 12 pattern). Run before the next TestFlight build cycle.

### Upstream PR candidates (post-merge)

- **`package.json` Java 21 fix (TECH_DEBT #45)** — goodwill PR against `thebayaan/Bayaan`. Near-zero risk.
- **XF-NNN RFC: `branding.homeRowOrder` + `homeRowVisibility`** — new TECH_DEBT row #54. Bigger than a chore PR. Draft the RFC after the Listen-tab redesign settles; right now we have a concrete divergence (Qariah's 10-row order vs. Bayaan's) that motivates the abstraction.

---

## Deferred / not in Sprint 13

- D2 Cloudflare Worker (server-side sync). Trigger to reconsider: a sync complaint, or the 12-month mark since v1-migration JSONs.
- B3 dual-player RFC.
- F2 / F3 / F5 — cancelled.
- TECH_DEBT #38 Translations row destination route — needs UX decision.
- TECH_DEBT #53 QF public client registration — owner-coordinated.
- Marylin Prince concierge outreach — owner-paced.

---

## Build state at close

- `tsc --noEmit` ✅ COMPLETELY CLEAN.
- Branding-conformance lint ✅ GREEN.
- iOS sim — boot-gate as part of close.
- Android — deferred to next-build window.
- TestFlight — no new upload this sprint (Sprint 12's 3.1.0/926 still the latest live build).

---

## Files of interest (Sprint 13 entry points for next session)

- `components/RecitersView.tsx` — Listen-tab row order. Every row's render block is here.
- `components/hero/BrowseAllHero.tsx` — top banner. The face-collage rendering branch is gated by `qariahReciterFaceCollage`.
- `components/hero/RandomRecitationHero.tsx` — second banner. Single literal "Shuffle" title.
- `config/featureFlags.ts` — 11 new Sprint-13 flags + flipped `qariahMostPlayedRow: true → false`.
- `data/reciterCollections.ts` — `getHonoredReciters`, `getParadiseReciters` (empty), `getNewlyAddedReciters(windowDays=30)`, `getFullRecordingReciters`.
- `planning/sprint-13-reciter-curation.csv` — CSV scaffold for the user.
- `scripts/apply-sprint-13-curation.ts` — CSV import path.
- `services/userState/migrationShim.ts` — tombstoned (no-op).
- `services/userState/qfUserInfo.ts` — added module-level cache.
- `services/player/store/favoriteRecitersStore.ts` — added `addFavoriteRecitersBatch`.
- `package.json` — `"android"` now bakes Java 21 lookup.

For the wider repo charter, hard rules, and prior-sprint context, read `CLAUDE.md` first.
