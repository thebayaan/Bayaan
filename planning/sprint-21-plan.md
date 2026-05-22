# Sprint 21 — Plan

**Branch:** `sprint-21-qariah-userfb-and-community-notes`
**Worktree:** `~/claude/qariah-v2-sprint-21`
**Branched off:** `qariah-main` at `e6f25db` (post-PR-#34)
**Kicked off:** 2026-05-19

---

## Goal

Ship 4 user-feedback fixes from the TF beta `3.1.5 (979)` walkthrough, fold in a couple of bounded maintenance items, and open one upstream RFC seeding a longer-term filter-architecture refactor. Close with a fresh TestFlight beta on `com.qariah.app.beta`.

## Pre-conditions

- [x] Sprint 20 merged on `qariah-main` (PR #34, `e6f25db`).
- [x] `ACTIVE_SPRINTS.md` shows no overlap with another in-flight sprint.
- [x] `npm install` complete; `.env.local` copied from sibling.

## Stories

### S21.U1 — Listen → Surah tile shows recitations across reciters (Option A surgical fix)

User-feedback: tapping Surah Al-Baqarah from the Listen page currently routes to a reciter-list filtered to those who have Al-Baqarah, requiring the user to tap a reciter → find Al-Baqarah again in their list → tap to play. Should jump straight to "all recitations of Al-Baqarah, tap to play."

Current path: `components/browse/BrowseSurahs.tsx:285` (`forceBrowseAll`) → `router.push('./reciter/browse', {view: 'all', surahId})` → `components/browse/BrowseReciters.tsx` filters reciters by `rewaya.surah_list?.includes(surahId)`.

Two implementation directions, decide at story start (probe both for cleanliness):

| | (a) Tap-to-play reciter card | (b) Flat recitations list |
|---|---|---|
| **Surface** | Same `BrowseReciters` screen; reciter card tap → `playWithReciter(reciter, surahId)` straight away. | New `BrowseRecitations` screen; each row is a reciter+rewaya combo, tap-to-play. |
| **UI change** | Smaller (already partially wired at `BrowseReciters.tsx:452`). | New component or `BrowseReciters` variant. |
| **Multi-rewaya handling** | Falls through to reciter's default rewaya (loses information when a reciter has the surah in multiple narrations). | Surfaces every rewaya as a separate row (truer to the data). |

**Acceptance:**
- Tapping a surah on the Listen tab → tapping a card plays immediately (no intermediate reciter-detail navigation).
- The list shows reciter name, rewaya, country (consistent with browse-all-reciters card layout).
- No regression on the other entry points to `BrowseReciters` (Country / Rewaya / Translation).

### S21.U2 — QuranReflect community notes & reflections (read + like + comment)

User-feedback: enable viewing and interacting with community reflections on a verse. Today the long-press note sheet (Sprint 18 S18.B) only shows the user's own note; QuranReflect community posts on the same verse aren't surfaced.

QF SDK surface to probe (already imported via `services/auth/sdkClient.ts`):
- `quranReflect.v1.posts.list` (or similar — verify operation name) — list reflections, filterable by verse key
- `quranReflect.v1.posts.get` — single post detail
- `quranReflect.v1.posts.likes.*` (or whatever the operation is called) — like / unlike
- `quranReflect.v1.posts.comments.list` / `comments.create` — list + post comments

Surface design (mock first per Sprint 19 standing rule):
1. **Where it lives.** Two candidates: (a) extend `VerseNoteSheet` with a "Community reflections" tab/section, (b) new "Reflections" sheet opened from the long-press menu. Decide at mock review.
2. **Read view.** Author name, body (markdown-safe), like count, comment count, timestamp. Pagination on scroll.
3. **Like flow.** Tap → optimistic toggle → SDK call → revert on failure.
4. **Comment flow.** Tap card → comment sheet/screen → list + add comment input.
5. **Auth gating.** Like + comment require signed-in QF user. Read is public.

**Acceptance:**
- On a verse with ≥1 community reflection (use Al-Baqarah:1 or similar high-engagement verse for testing), long-press → see the community reflection list.
- Like toggle works end-to-end (verified by re-opening the sheet and seeing the persisted state).
- Posting a comment + immediately seeing it in the list works end-to-end.
- Signed-out user sees the read view but like/comment surfaces auth prompt.

**Scoping note:** this is the largest story. If SDK probe surfaces gaps (no `comments` operation, etc), narrow scope to read + like, defer comment to S22.

### S21.U3 — Country silhouette gap-fill (close TECH_DEBT #60)

Catalog has 27 unique country values; `assets/country-shapes/` has 25 silhouettes (DZ, AU, CM, CA, EG, ES, FI, GM, GN, ID, JO, KE, MA, MR, MY, NG, PH, PK, RU, SG, SO, TN, TZ, US, YE). Missing: Palestine (PS — mapsicon omits), East Turkistan (no ISO 3166-1).

Action: re-check `djaiss/mapsicon` for PS (may have been added since Sprint 17 vendor). For East Turkistan, decide whether to ship a custom silhouette or accept the monogram fallback (likely the latter — no widely-recognized silhouette exists; the territory isn't ISO-coded).

**Acceptance:**
- `assets/country-shapes/` covers every ISO2 in the catalog that mapsicon has a path for.
- `components/country/CountryShape.tsx` monogram fallback shows only for codes mapsicon doesn't provide.
- Visual check on the Listen-tab Browse-by-Country row: every card shows either a real silhouette or a clearly-intentional monogram badge.

### S21.U4 — "Browse" heading consistency

`components/RecitersView.tsx` row title `"Explore by Rewaya"` → `"Browse by Rewaya"`. Comments at lines 42, 75, 750-751 mention "Explore by"; rename for consistency. `config/branding.js:146` comment too.

**Acceptance:**
- Every Listen-tab row heading starts with "Browse by".
- `changelog.json` historic entry (line 65) untouched (it's history).

### S21.U5 — RFC: composable Search-tab filters (Option C, doc-only upstream PR)

Tied to the conversation that scoped this sprint: today's "Browse by X" rows on the Listen tab each route into `BrowseReciters` with a pre-set filter param, but the filter isn't editable in-place. Long-term: move filter composition into the Search tab, let users add/remove dimensions (Country, Rewaya, Translation, Has-surah-X, Honored, etc), and the Listen tiles become preset deeplinks. RFC pattern matches Sprint 15's RFC-008 — doc-only PR upstream first, see if Bayaan signals receptive, only then commit to implementation.

Deliverable: `planning/rfc-NNN-composable-search-filters.md` + corresponding upstream PR against `thebayaan/Bayaan` (doc-only, no code). Cover:
- Problem statement (filter dims hidden behind tiles)
- Proposed shape (`branding.searchFilterDimensions: FilterDim[]`? or a `<SearchFilters>` slot component?)
- Three alternatives considered
- Migration plan for existing Browse-by-X tiles
- Open questions

**Acceptance:**
- Doc lands in `planning/`.
- Upstream PR opened, links back to this RFC.
- TECH_DEBT row reserved for the Qariah-side adoption (fires when shape clears).

### S21.5 — Close TECH_DEBT #47 + absorb upstream verify-version-sync

Upstream PR [thebayaan/Bayaan#251](https://github.com/thebayaan/Bayaan/pull/251) merged 2026-05-19. `upstream/develop` is 10 commits ahead of `qariah-main`; all 10 are Qariah-authored chore work (own `scripts/verify-version-sync.js`). Weekly sync cron will absorb it; this sprint can fast-forward early.

**Acceptance:**
- `TECH_DEBT.md` row #47 → RESOLVED with PR-merge reference.
- `upstream/develop` ahead-of-main reduced to 0.

### S21.6 — Diagnose + fix `expo run:ios` pod-install crash (S20 carryover)

Sprint 20 deferred iOS sim Debug boot-gate verification because `expo run:ios`'s embedded `pod install` crashed reproducibly (standalone `pod install` had succeeded with 150 pods). Per Sprint 20 standing rule #5: don't trust `expo run:ios` exit code at face value. This sprint diagnoses + fixes so the iOS boot-gate isn't deferred again.

Possible angles (from S20 handoff): dirty `Podfile.lock`, rbenv ruby vs system Ruby mismatch in the expo CLI's spawn env, `bundle exec pod install` vs bare. Probe each.

**Acceptance:**
- `npm run ios` from a clean worktree successfully runs `pod install` + builds + launches sim past splash.
- Root-cause documented in retro.
- If fix requires a `package.json` script change, candidate for goodwill upstream PR.

### S21.7 — Android emulator visual verify of S20.2a (S20 carryover)

Sprint 20's safe-zone math fix (adaptive-icon foreground 70% → 55%, splash 50% → 30%) was visually verified only on iOS. JS-bundle export was clean. Capture the launcher icon (Pixel circle mask + Samsung-style squircle if available) + cold-boot splash on Android emulator; confirm full C glyph visible with margin + no edge clipping.

**Acceptance:**
- Screenshot of Pixel emulator home screen showing the launcher tile.
- Screenshot of cold-boot splash.
- Notes added to S20 retro / S21 retro confirming visual outcome.

### S21.8 (conditional) — Tier 2 upstream maintenance re-ping

Sprint-19 grouped Osman ping at [#251](https://github.com/thebayaan/Bayaan/pull/251) was 2026-05-17. Re-ping threshold is ≥7 days (2026-05-24). This story fires ONLY if the sprint close lands on or after that date AND no movement on any of the open PRs (#244, #245, #255, #260, #261, #262, #263, #264 — note #251 itself merged 2026-05-19 so drops from the list).

## Divergences planned

This sprint mostly *closes* divergences (S21.U4 string consistency, S21.U3 country shape completeness) and seeds an *upstream-first* refactor (S21.U5). The new ones:

- **S21.U1** — `BrowseReciters` Qariah-side modification to tap-to-play when `surahId` is set (or new `BrowseRecitations` component). Could be upstreamed but tap-to-play is a UX choice Bayaan may or may not share; ship Qariah-only first, ledger row, revisit at next divergence audit.
- **S21.U2** — new community-reflections UI (sheet + list). Pure additive UI, likely zero shared-file divergence with Bayaan (Bayaan may add their own UI for the same SDK).
- **S21.U5** — RFC doc only; not a runtime divergence.

## Upstream PRs planned

- **S21.U5** — RFC doc-only PR (target: `thebayaan/Bayaan`, new branch `xf-NNN/rfc-composable-search-filters`).
- **S21.6** — possible goodwill PR if the iOS pod-install fix is a script change Bayaan would benefit from.

## TECH_DEBT rows being closed / opened

**Closing:**
- #47 — `verify-version-sync.js` upstream PR — RESOLVED via [thebayaan/Bayaan#251](https://github.com/thebayaan/Bayaan/pull/251) merged 2026-05-19.
- #60 — country silhouette coverage — RESOLVED if PS lands and ET monogram is accepted.

**Opening:**
- One row for the deferred Qariah-side adoption of the S21.U5 RFC (fires when upstream approves shape).
- One row for #36 mushaf timing (unchanged — re-stated as still-deferred carryover).

## Reserved counter ranges

- `DIVERGENCE_LEDGER.md` rows: next available after Sprint 20's row (anticipate 1–3 new rows under a new "2026-05-19 — Sprint 21" section).
- `TECH_DEBT.md` rows: #72 and #73 reserved.
- `DATA_VERSION`: no bump expected (no catalog write planned).

## External-state-write claims

- **TestFlight beta upload** at sprint close on `com.qariah.app.beta` (build number = commit count post-merge; marketing 3.1.5 unchanged unless commit count drops).
- **No R2 catalog mutation** planned — S21.U3 only adds local SVG assets.
- **Upstream PR target:** `thebayaan/Bayaan` — single new RFC PR (S21.U5).

## Boot-gate verification plan

Per hard-rule #5, both platforms, every sprint, no exceptions:

- **iOS sim Debug:** S21.6 is the prereq. Once `expo run:ios` is fixed, sim boot past splash + tap a Listen-tab Surah-tile and confirm the new behavior end-to-end.
- **Android emulator:** S21.7 covers the visual verify of S20.2a. Same boot-past-splash + Listen-tab tap path also covers S21.U1/U3/U4 end-to-end.

## Story execution order

1. **S21.5** (close #47 + absorb upstream) — 30 min, clears tech-debt before any feature work
2. **S21.U4** (Browse heading) — 5 min, lowest risk
3. **S21.U3** (country silhouettes) — ~30 min, bounded
4. **S21.U1** (surah → cross-reciter) — ~1–2 hr, surgical
5. **S21.6** (iOS boot-gate diagnosis) — open-ended; tackle before the largest story so we have a working sim for S21.U2 testing
6. **S21.U2** (community notes) — multi-hr; SDK probe → mock → impl
7. **S21.U5** (RFC) — doc-only, can interleave or close-time
8. **S21.7** (Android visual verify) — close-time
9. **S21.8** (conditional re-ping) — close-time gated on date
