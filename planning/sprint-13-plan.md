# Sprint 13 — Listen Tab Redesign + Sprint 11 Polish

**Kickoff:** 2026-05-13
**Goal:** Reshape the Listen tab to match Qariah's product POV — new row order, three brand-new rows (Honored Reciters / Paradise Reciters / Newly Added / Full Recording / Explore by Surah), banner refresh (thinner top + reciter-face collage + "Shuffle" copy), and tail-clean the Sprint 11 polish items (#50, #51, #52) plus a couple of build-quality wins (#37, #38, #45).
**Worktree:** `~/claude/qariah-v2-sprint-13` on branch `sprint-13-qariah-listen-tab`

---

## Scope decisions (from kickoff Q&A)

- **F2 / F3 / F5** — cancelled, dropped from roadmap entirely.
- **B3 dual-player RFC** — deferred to a later sprint (still on roadmap).
- **D2 Cloudflare Worker** — deferred again. D1 (Sprint 11) + Export/Import covers the current need; no documented sync complaints; Marylin Prince (only real social-auth tail user) handled manually. Revisit at 12-month mark or first sync complaint.
- **TECH_DEBT #53 (QF public client registration)** — owner-coordinated externally; not in Sprint 13 engineering scope.

---

## Stories

### S13.1 — Listen tab row reorder (the big piece)

**Today (`components/RecitersView.tsx:634-876`):** hardcoded JSX, 16 rows, fixed order. 6 row-visibility feature flags exist; no order config.

**Sprint 13 target order:**

| # | Row | Status today | Sprint 13 action |
|---|---|---|---|
| 1 | Continue Listening | exists `:651` | Keep, position #1 |
| 2 | Explore by Surah | ❌ doesn't exist | **NEW** — surah grid/card row, navigates to existing surah-detail route |
| 3 | Explore by Rewaya | exists `:665` as "Explore by Rewayah" | Keep, rename to "Explore by Rewaya" |
| 4 | Explore by Country | hidden `:844` (flag `qariahCountryRow:false`) | Reveal — gated on country CSV being filled (S13.5) |
| 5 | Translations | hidden `:857` (flag `qariahTranslationsRow:false`) | **DEFERRED within sprint** — needs both `CURATED_TRANSLATIONS` data + destination route decision (TECH_DEBT #38). Leave hidden + document. |
| 6 | Honored Reciters | ❌ doesn't exist | **NEW** — new collection tag in `reciterCollections.ts`, curation list from user CSV (S13.5) |
| 7 | Paradise Reciters | ❌ doesn't exist | **NEW** — same pattern |
| 8 | Newly Added | ❌ doesn't exist | **NEW** — filter `reciter.created_at` within last 30 days |
| 9 | Full Recording | ❌ doesn't exist | **NEW** — filter `reciter.surah_list.length === 114` |
| 10 | Your Favorites | exists `:717` | Position #10 (user explicitly kept it; demoted from #7) |
| 11 | Trending This Week | exists `:682` | Demote from #3 to #11 |

**Rows to hide** (currently visible, removed from new flow): "Most Played by You", "New to Quran? Start Here", "Featured Reciters", "Adhkar", "Your Playlists", "Best for Tajweed", "Best for Memorization", "From your Collection". Each gated behind a new feature flag set to `false`.

**Acceptance criteria:**
- Listen tab renders the 10 rows in the order above (skipping any row whose data is empty, per existing per-row gating).
- Each hidden row has a feature flag with a clear comment in `config/featureFlags.ts`.
- "Newly Added" picks up new reciters automatically when `created_at` shifts.
- "Full Recording" picks up automatically when a reciter's `surah_list` grows to 114.

### S13.2 — Banner refresh

**Today:**
- Top banner (`components/hero/BrowseAllHero.tsx`): 150pt height, 20-column animated mosaic of 12 hardcoded colors.
- Second banner (`components/hero/RandomRecitationHero.tsx`): 75pt compact, 6 cycling copy variants.

**Sprint 13 target:**
- Top banner → 75pt height (match second banner).
- Top banner background → mosaic of reciter face tiles drawn from `catalog.json` `image_url`. ~80 distinct reciters tiled with seed across ~280 slots; same scroll animation; opacity stays 0.15–0.40 so the title overlay remains readable.
- Second banner copy → just "Shuffle" (drop the 6-variant cycle).
- Fallback for face-collage failure: keep the colored-tile background. Both branches live behind a feature flag `qariahReciterFaceCollage: true` so we can flip it off if Image-mosaic perf is bad on low-end devices.

**Acceptance criteria:**
- Both banners visually balanced (same height).
- Face collage loads on iOS sim launch without dropped frames during initial scroll.
- Tapping the top banner still navigates to "Browse all reciters" (route unchanged).
- Second banner reads "Shuffle" only.

### S13.3 — Sprint 11 polish trio

Three small post-launch nits surfaced during Sprint 11 self-review. All low-risk.

- **TECH_DEBT #50** — Delete the Sprint-4 `runMigrationShimIfNeeded` in `services/userState/migrationShim.ts`. Replaced by Sprint 11's `v1Restore.ts`; the older shim is dead code on every authenticated mount. Keep the `@qariah:v2migrationDone` AsyncStorage flag as a tombstone (don't re-run on legacy installs).
- **TECH_DEBT #51** — Cache the `fetchQfUserInfo()` result in `tokenStore` (or expose `userEmail: string | null` via AuthContext). Today Settings tab focus pings QF `/userinfo` every time.
- **TECH_DEBT #52** — Wrap the `mergeV1IntoLocalStores()` favorite-merge loop in a batch-mode flag that suppresses `enqueueFavoritesSync` per-call and fires once at the end.

**Acceptance criteria:**
- All three flagged Resolved in `TECH_DEBT.md`.
- `tsc --noEmit` clean.
- Sign-in → restore path still works end-to-end on iOS sim.

### S13.4 — Build-quality fix

- **TECH_DEBT #45** — Bake Java 21 into `npm run android` in `package.json`. Today every Android build from a worktree requires manual `JAVA_HOME=$(/usr/libexec/java_home -v 21) PATH=$JAVA_HOME/bin:$PATH npm run android`. Sketch: `"android": "JAVA_HOME=$(/usr/libexec/java_home -v 21 2>/dev/null) PATH=$JAVA_HOME/bin:$PATH expo run:android"`. Bayaan upstream may want the same — file as an upstream PR after the sprint lands.

**Acceptance criteria:**
- `npm run android` works on a fresh worktree without manual env exports.

### S13.5 — Curation CSV (handed off to user mid-sprint)

Author `planning/sprint-13-reciter-curation.csv` with columns `slug, name, country, honored, paradise` + a `notes` column. Generated from `assets/data/catalog.json` so the user has all 63 reciter slugs. User fills in:
- `country` — 2-letter ISO or human-readable; we'll normalize during import.
- `honored` — boolean `true` for the Honored Reciters tag.
- `paradise` — boolean `true` for the Paradise Reciters tag.

On return: `scripts/apply-sprint-13-curation.ts` reads the CSV, writes `country` into catalog, writes `honored`/`paradise` tags into `data/reciterCollections.ts`, regenerates `assets/data/catalog.json`.

**Closes:** TECH_DEBT #37 (country field empty).
**Does NOT close:** TECH_DEBT #38 (translations curation + destination route) — needs separate UX decision.

---

## Multi-tenant assessment

Per `upstream-first-refactor-check` skill:

- **Row reorder itself** — ❌ Qariah-only product call. Bayaan's order serves their audience; ours doesn't need to match. Inline edits in `RecitersView.tsx` + DIVERGENCE_LEDGER row.
- **`homeRowOrder: string[]` config seam** — ✅ upstream-able as a future XF-NNN RFC. **File as a new TECH_DEBT row at sprint close**; don't block Sprint 13 on it.
- **New row-visibility flags** — same pattern as Sprint 10's `qariahFollowAlongRow` / `qariahExclusivesRow`. Already in the multi-tenant `config/featureFlags.ts`.
- **Reciter-face collage in `BrowseAllHero`** — Qariah-only (Bayaan's reciters don't have curated photos). Flag-gated for fallback safety.
- **Sprint 11 polish (#50, #51, #52)** — Qariah-only (all in `services/userState/`).
- **#45 Java 21 npm script** — ✅ upstream-able as a small chore PR after sprint close.

**Upstream PRs planned (post-close):**
1. XF-NNN RFC: home-row-order config (`branding.homeRowOrder: string[]`).
2. Chore: `npm run android` bakes Java 21 lookup.

---

## Risks / unknowns

- **`reciter.created_at` field** — confirm it exists in `catalog.json`. If it's not present, S13.1's "Newly Added" row needs `scripts/generate-catalog.mjs` to start writing it. Verify in S13.1 phase 0.
- **Face-collage perf** — 280 `<Image>` tiles vs. 280 `<View>` tiles. Pre-cache the URI list; mount tiles with `react-native-fast-image` or `expo-image` if needed. Watch FPS on iOS sim. The feature flag is the safety valve.
- **`Reciter` type extension** — adding `honored`/`paradise`/`isFullRecording` to the type touches Bayaan-shared shape. Add as optional fields on Qariah's `data/reciterData.ts` only; don't propagate upstream.
- **Curation CSV turnaround** — the sprint can ship S13.1 with three rows (Honored, Paradise, Country) hidden behind flags pending CSV return; we don't block the merge on it.

---

## Boot-gate verification

- `tsc --noEmit` clean at every phase commit.
- `expo export --platform ios` GREEN.
- `expo export --platform android` GREEN.
- `npm run ios` launch-past-splash + visual check of new Listen tab layout.
- `npm run android` launch-past-splash + visual check (S13.4 trivially included).
- Branding-conformance lint GREEN.

---

## Out of scope (explicitly)

- D2 Cloudflare Worker (deferred again per kickoff).
- B3 dual-player RFC (deferred).
- F2 / F3 / F5 (cancelled).
- TECH_DEBT #38 translation row (needs UX decision on destination route).
- TECH_DEBT #53 QF public client registration (owner-coordinated externally).
- Marylin Prince outreach (owner-paced).
- App Store / Play Store listing updates.
- Any upstream-Bayaan sync absorption — current 4-commit-ahead upstream is unrelated to our scope; absorb in next weekly sync.

---

## Sprint capacity estimate

| Story | Effort | Owner-touch needed |
|---|---|---|
| S13.1 row reorder + 5 new rows | 1.5–2 days | UI + small data work |
| S13.2 banner refresh | ½ day | UI |
| S13.3 Sprint 11 polish trio | 2–3 hrs | services/userState/ |
| S13.4 Java 21 npm script | 15 min | package.json |
| S13.5 curation CSV authoring | 30 min | NEW script + CSV |
| Boot-gate + close | ½ day | both platforms |
| **Total** | **~3 days** | |

Risk-adjusted: **3.5 days**.
