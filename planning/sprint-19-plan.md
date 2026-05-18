# Sprint 19 — Plan

**Branch:** `sprint-19-qariah-browse-by-and-techdebt`
**Worktree:** `~/claude/qariah-v2-sprint-19`
**Base:** `qariah-main` @ `566160f` (post Sprint 17 + Sprint 18 merges)
**Kickoff:** 2026-05-17

---

## Goal

Ship "Browse by" Listen-tab top redesign (V1) + Bucket A tech-debt sweep + upstream PR housekeeping.

## Sprint shape

Mixed feature + infra sprint. One user-visible feature story (S19.1) carries the design refresh the user mocked up; the remaining stories pay down 4 small Bucket A tech-debt rows plus a Tier 2 upstream-PR maintenance pass. No new divergence rows planned — the feature evolves an existing divergence (TECH_DEBT #59 / RFC-008 component body).

## Stories

### S19.1 — Listen-tab top "Browse by" redesign (V1) [FEATURE]

Rewrite `components/hero/ListenTabTopGrid.tsx` to a single "Browse by" card with 3 equal-width tiles: Reciters, Surahs, Shuffle. V1 chrome (white tiles on cream `backgroundSecondary` card). Matches user mockup approved 2026-05-17.

**Acceptance criteria:**
- Outer card: `backgroundSecondary` (`#edebe3`) bg, `borderRadius: moderateScale(22)`, ~`paddingHorizontal: 14 / paddingVertical: 18`.
- Eyebrow "START LISTENING" — Manrope-Bold, 11pt, uppercase, 1.2px letter-spacing, muted-gray color.
- Title "Browse by" — Manrope-Bold, ~24pt, `theme.colors.text`.
- 3 tiles, equal `flex: 1`, white bg, `borderRadius: 16`, subtle shadow, ~`padding 18/8/16`, icon centered + label below.
- Icons: Feather `user` (Reciters, teal `#2f5059`), `book-open` (Surahs, accent `#5645a1`), `shuffle` (Shuffle, amber `#c97a3b`).
- Labels: Manrope-Bold, 14pt, `theme.colors.text`.
- Tap targets:
  - Reciters → existing Browse All Reciters route.
  - Surahs → existing `browse-all-surahs` route.
  - Shuffle → existing `RandomRecitationHero` random-recitation handler.
- `components/hero/SurahPill.tsx` — delete (no longer needed; it's now a sibling tile).
- DIVERGENCE_LEDGER row for `ListenTabTopGrid.tsx` — annotate Sprint 19 evolution (same row, status note).
- `tsc --noEmit` clean.
- Branding-conformance lint clean.

**Visual mock reference:** `/tmp/qariah-listen-tab-top-browse-by-mock.html` (V1 frame).

### S19.2 — Close TECH_DEBT #58 [TECH DEBT, status-only]

`qariahExploreBySurahRow` was removed in Sprint 17 S17.7 alongside 10 other dead flags (row #65). Row #58's status row not updated.

**Acceptance criteria:**
- TECH_DEBT.md row #58 marked `RESOLVED Sprint 17 (S17.7)` with a cross-reference to row #65.

### S19.3 — TECH_DEBT #62: AST-based metadata mutation

`scripts/apply-reciter-metadata.ts` replaces `HONORED_RECITER_NAMES` and `PARADISE_RECITER_NAMES` arrays via a regex with `[\s\S]*?`. Fragile if a future CSV name contains a literal `];`.

**Acceptance criteria:**
- Replace regex `writeList` with TypeScript Compiler API (`ts.createSourceFile` + `ts.transform`) — emit modified source via the official AST.
- Pre-flight validation kept as belt-and-suspenders: bail with a clear error if any name contains `];`.
- Existing CSV → constants round-trip still works (run against current `planning/reciter-metadata.csv`; output diff is byte-identical to the regex output for today's 8 paradise + 5 honored names).
- TECH_DEBT.md row #62 marked Resolved.

### S19.4 — TECH_DEBT #67: file `quran/api-js` GH issue

S17.2 follow-up — file an upstream papercut at the `quran/api-js` repo: `/public` entrypoint doesn't re-export `UserSession` / `TokenStorage` type literals. Internal-only DX nit, no PR.

**Acceptance criteria:**
- Issue filed at `quran/api-js` describing the missing re-exports + a one-line repro showing the type-import path doesn't resolve from `/public`.
- TECH_DEBT.md row #67 marked Resolved + link to the filed issue.

### S19.5 — TECH_DEBT #68: catalog slug backfill (two-part)

S17.13 user-test discovery — `assets/data/catalog.json` has empty `slug` field on ~63/67 reciters. The v1-restore name-fallback (`findReciter(slug, name)`) is a runtime workaround; the catalog itself is the long-term source of truth.

**Two-part fix:**

1. **App-side one-shot backfill script** (`scripts/backfill-catalog-slugs.ts`) — for each row in `assets/data/catalog.json` where `slug` is empty, set `slug = nameToSlug(name)`. Run once; commit the catalog rewrite + bump `DATA_VERSION` per the Sprint-14 release-checklist rule. Then `scripts/upload-catalog.mjs`.

2. **Ops-console writer change** — add a `slug = slug || nameToSlug(name)` line to `qariah-ops-console`'s `mutateCatalog` writer (`functions/_lib/catalog.ts`) so any new + edited reciter row always emits a derived slug if blank. This is in the separate repo — branch + PR there.

**Acceptance criteria:**
- All 67 reciter rows in `assets/data/catalog.json` have non-empty `slug` post-backfill.
- `DATA_VERSION` bumped + R2 catalog reuploaded.
- Ops-console PR opened (separate repo).
- TECH_DEBT.md row #68 marked Resolved with disposition note.

### S19.6 — Tier 2 upstream PR maintenance

9 open Bayaan PRs from us: #244 (10d stale, prop-drop fix), #245 (tsx standardization), #251 (verify-version-sync, in re-review), #255 (analytics reciter_name), #260 (homeRowConfig RFC #54), #261 (RFC-008 doc-only), #262 (RFC-009 doc-only, not ours but Qariah-side impl candidate), #263 (RFC-010 code+doc), #264 (RFC-011 doc-only).

**Acceptance criteria:**
- One grouped, polite Osman ping comment on the queue (single comment on whichever is most visible, listing the others — not nine separate pings).
- If #261 (RFC-008 doc) clears mid-sprint: open the code-PR for RFC-008 (`branding.listenTabTopComponent`) — Qariah's `ListenTabTopGrid.tsx` (post-S19.1) becomes the natural reference implementation.
- If #262 (RFC-009 translation/tafsir provider seams) merges mid-sprint: open the Qariah-side impl PR.

## Boot-gate verification plan

- `tsc --noEmit` clean throughout (run after every story commit).
- Branding-conformance lint clean (`.github/workflows/branding-conformance.yml` rules).
- `expo export --platform ios` + `--platform android` clean (JS-bundle level boot-gate).
- **iOS sim launch past splash** — verify new "Browse by" tile renders correctly, all three tap targets resolve.
- **Android emulator launch past splash** — same. Hard-rule #5: not optional.

## Divergences planned

None new. S19.1 evolves the existing `ListenTabTopGrid.tsx` divergence (already covered by TECH_DEBT #59 / RFC-008 upstream PR #261). S19.5 part 2 evolves the ops-console `mutateCatalog` writer (separate repo, not a fork-divergence concern).

## Upstream PRs planned

- TECH_DEBT #67 — GH issue at `quran/api-js` (not a PR).
- Conditional: RFC-008 code-PR at `thebayaan/Bayaan` if #261 doc-PR clears mid-sprint.
- Conditional: Qariah-side impl PR if #262 merges mid-sprint.

## Risks / unknowns

- `RandomRecitationHero` currently owns Shuffle's tap behavior. The V1 redesign extracts only its tap-handler, not its visual chrome. Need to confirm the tap handler is exported or accessible — likely a small refactor inside the component file.
- The eyebrow + title copy ("START LISTENING" / "Browse by") match the user mockup verbatim. If the surrounding row labels change, copy may revisit.

## Out of scope

- S17.12 TestFlight push — user-driven; deferred again unless user invokes.
- Phone screenshots (TECH_DEBT #30) — deferred (pairs with TestFlight cycle).
- B3 dual-player RFC, D2 Cloudflare Worker — still deferred (no triggers).
- TECH_DEBT #53 (QF public OAuth client), #56 (speculative XF), #36 (mushaf timing coverage) — external/multi-week.
