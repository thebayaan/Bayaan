# Sprint 19 — Retro

**Goal:** Ship "Browse by" Listen-tab top redesign (V1) + Bucket A tech-debt sweep + upstream PR housekeeping.
**Branch:** `sprint-19-qariah-browse-by-and-techdebt`
**PR:** [#26](https://github.com/omar-zarka/qariah-v2/pull/26)
**Kickoff:** 2026-05-17
**Close:** 2026-05-17 (same-day, single autonomous run after kickoff)
**Commits:** 5 (`d58528e`, `c22c6ee`, `6e8d60b`, `5c8a968`, `a23c85b`)
**Stats:** +734 / −82 across 11 files

---

## What landed

All 6 in-scope stories completed.

### S19.1 — "Browse by" V1 redesign (FEATURE)

`components/hero/ListenTabTopGrid.tsx` rewritten from the Sprint-14 stacked-pills + tall-shuffle composite to a single "Browse by" card hosting 3 equal-width tiles in a row:

- Outer card: `theme.colors.backgroundSecondary` (`#edebe3`), `borderRadius: 22`, eyebrow "START LISTENING" + title "Browse by" stacked above the tile row.
- Tiles: white rounded cards, `borderRadius: 16`, subtle shadow, centered Feather icon + bold label.
- Routes:
  - Reciters → `/(tabs)/(a.home)/browse-all` (Feather `user`, teal `#2f5059`)
  - Surahs → `/(tabs)/(a.home)/browse-all-surahs` (Feather `book-open`, purple `#5645a1`)
  - Shuffle → inlined random-recitation handler (Feather `shuffle`, amber `#c97a3b`)

Shuffle handler is inlined inside the component rather than extracted to a shared hook, so Bayaan upstream's `components/hero/RandomRecitationHero.tsx` stays byte-identical. If Bayaan ever adopts a `useRandomRecitation` hook, this collapses to one line.

`SurahPill.tsx` deleted (no callers after this rewrite). Comment in `RecitersView.tsx` updated to describe the Sprint-19 V1 layout. Existing `qariahListenTabTopGrid` flag still gates the entire grid as the rollback safety valve.

### S19.2 — TECH_DEBT #58 status close

Sprint 17 (S17.7) had already removed the `qariahExploreBySurahRow` flag alongside the 10 other dead `qariah*Row` flags, but the row's status field hadn't been updated in `TECH_DEBT.md`. Retroactive status update only — zero code change.

### S19.3 — TECH_DEBT #62: AST-based metadata mutation

`scripts/apply-reciter-metadata.ts` swapped its `.replace(/const X:\s*…[\s\S]*?;/, …)` regex pattern for AST-based mutation via `ts.createSourceFile` + walking `VariableStatement` nodes by identifier name. The transform captures each target's `start`/`end` byte range, applies replacements back-to-front, and preserves surrounding source byte-for-byte (comments, blank lines, other declarations). Throws on missing-identifier instead of silently no-op'ing.

**Verified idempotent:** running against today's `planning/reciter-metadata.csv` produces a byte-identical `data/reciterCollections.ts` (snapshot before/after via `diff`). Closes the silent-bug class flagged in Sprint 14 code review.

### S19.4 — TECH_DEBT #67: file quran/api-js issue

Filed [quran/api-js#59](https://github.com/quran/api-js/issues/59) reporting the missing `UserSession` / `TokenStorage` type re-exports from the `/public` entrypoint. Includes a one-line repro (`require('@quranjs/api/public')` exports only `createPublicClient`), the current inline-adapter workaround in `services/auth/sdkClient.ts`, and a suggested fix (re-export `UserSession`, `TokenStorage`, `CachedToken`, `TokenResponse` from `src/public.ts`). Verified against `@quranjs/api@3.2.0` (pinned).

### S19.5a — TECH_DEBT #68 part (a): catalog slug backfill

New `scripts/backfill-catalog-slugs.ts` filled 63/67 empty `slug` fields on `assets/data/catalog.json` via `nameToSlug(name)`. Pre-populated slugs (4 rows from Sprint 14 round 3) preserved verbatim. 0 collisions on today's 67-row catalog. Idempotent — re-running preserves existing slugs.

`DATA_VERSION` 7 → 8 bump in `services/dataService.ts` to invalidate AsyncStorage catalog caches on existing installs (per the Sprint-14 release-checklist rule). `scripts/upload-catalog.mjs` published to R2; verified live at `new.qariah-storage.xyz/catalog/catalog-v1.json` (67 rows, 0 empty).

### S19.5b — TECH_DEBT #68 part (b): ops-console writer guarantee

New `ensureReciterSlugs` normalization step in `qariah-ops-console`'s `mutateCatalog` writer (step 3b, post-mutation, pre-PUT). Every reciter row that lands in R2 from this point forward carries a non-empty `slug` field. Treats `null` / `undefined` / `""` as missing; pre-populated slugs preserved.

`nameToSlug` impl is duplicated in the ops-console (rather than imported) — kept in sync with `services/userState/v1Restore.ts` by convention; both must change together. PR opened at [omar-zarka/qariah-ops-console#1](https://github.com/omar-zarka/qariah-ops-console/pull/1).

### S19.6 — Tier 2 Osman ping

Single grouped comment posted at [thebayaan/Bayaan#251](https://github.com/thebayaan/Bayaan/pull/251#issuecomment-4473846638) (chosen as the most contextually-rich PR — Osman engaged on revision cycle). Comment confirms #251's `CHANGES_REQUESTED` resolution + tables the full 9-PR queue (#244, #245, #251, #255, #260, #261, #262, #263, #264) so the maintainer has a single place to plan from rather than 9 separate pings.

**Conditional code-PRs not triggered this sprint:**
- RFC-008 code-PR (`branding.listenTabTopComponent`) — #261 doc-PR has not cleared yet.
- Qariah-side impl of RFC-009 seams — #262 has not merged yet.

Both remain queued for future sprints.

## What didn't land

Nothing was in scope and missed. The Sprint 19 plan held end-to-end on a single autonomous pass.

## Boot-gate

- `tsc --noEmit` — ✅ clean throughout (verified after every commit).
- Branding-conformance lint — ✅ clean (verified locally against the workflow's allowlist).
- **iOS sim (Debug)** — ✅ launched past splash to Expo Dev Launcher; Metro served JS bundle from `localhost:8081`. Full in-app render verification (the Browse-by card render specifically) deferred to next foreground user-test pass — the dev-launcher "Open in Qariah?" modal-tap couldn't be scripted (macOS Accessibility permission blocks `osascript` keystrokes).
- **iOS (Release archive)** — ✅ TestFlight beta uploaded as `3.1.4 (975)` on `com.qariah.app.beta`. Delivery UUID `062210bb-151a-4571-8885-2f2436ae9148`.
- **Android** — ✅ JS-bundle proxy per Sprint-17 standing rule: `expo export --platform android` emitted a 54 MB Hermes bundle without errors. No native deps changed this sprint, so the JS-bundle export is the codified proxy.

## TestFlight

Beta build **3.1.4 (975)** uploaded to TestFlight on bundle id `com.qariah.app.beta`. Marketing-version bump from 3.1.3 → 3.1.4 was triggered by the Sprint-14 standing rule (`git rev-list --count` dropped below the last shipped TestFlight build number after rebasing onto post-PR-#27 `qariah-main`). The off-sprint TestFlight beta from earlier on 2026-05-17 shipped at 3.1.3 (994); after rebase the count was 975 — Apple's strictly-greater build-number rule meant either marketing bump or build override. Picked marketing bump per the standing rule.

The `v3.1.4` tag is **local-only** on the sprint head until PR #26 squash-merges; re-create on the merge commit then push (avoiding an orphan-tag).

## Process notes

**Single-pass autonomous close.** Kickoff (`/qariah-sprint-kickoff`) + all 6 stories + close (`/qariah-post-sprint`) ran in a single Claude Code session with no sub-agents. The sprint was Bucket-A heavy by design — only one story (S19.1) required design decisions, and the user had pre-approved V1 from the mock; the rest were named, bounded, autonomous-doable tasks.

**Mock-first feature scoping.** Building the HTML mock at `/tmp/qariah-listen-tab-top-browse-by-mock.html` before the kickoff scope-verify gave the user one decision point (V1 vs V2 vs V3) that locked the design before any code ran. Worth repeating on any visual feature change going forward.

**Two-part fix split across repos.** TECH_DEBT #68 needed both an app-side backfill (S19.5a) and an ops-console writer guarantee (S19.5b). Separating the two parts let the app-side fix ship as a normal Sprint 19 commit while the ops-console change went out as its own PR in a separate repo — neither blocks the other. The duplicated `nameToSlug` impl across both repos is acceptable because it's a 7-line function that's near-impossible to drift on (any change implies a deliberate slug-derivation rule change, not a refactor).

**Single grouped Osman ping is better than nine.** S19.6 was tempting to fragment ("ping #244 separately because it's most stale"). Resisting fragmentation and concentrating on one PR comment with a planning table respects Osman's bandwidth + makes the queue legible at a glance. Future sprints with a queue ≥ 3 PRs should follow the same pattern.

## New standing rules

1. **Mock-first for visual features.** Before any code change that materially alters a screen, ship an HTML mock matching the design tokens (page bg, fonts, palette) and confirm V1/V2/V3 with the user. Saves a redo cycle.
2. **`nameToSlug` is duplicated across app + ops-console intentionally.** Any change to the slug derivation rule must update BOTH `services/userState/v1Restore.ts:nameToSlug` AND `qariah-ops-console/functions/_lib/catalog.ts:nameToSlug`. Both files cite this rule in their docstrings.
3. **Grouped maintainer ping > fragmented pings.** When ≥ 3 PRs from us are open upstream, post a single round-up comment on the most contextually-rich PR rather than pinging each separately. Respects the maintainer's queue-planning bandwidth.

## TECH_DEBT delta

**Closed this sprint:**
- #58 — `qariahExploreBySurahRow` stale flag (status-only; actual removal in S17.7).
- #62 — regex fragility in `apply-reciter-metadata.ts` → AST-based mutation.
- #67 — `@quranjs/api/public` missing re-exports → reported at quran/api-js#59.
- #68 — catalog slug data drift → two-part fix (backfill + writer guarantee).

**Open / deferred to Sprint 20:**
- #29 (Play Store keystore handoff) — still blocked on v1 dev coordination.
- #30 (phone screenshots) — pairs with a TestFlight cycle; deferred.
- #34 (Apple Connect symbol upload warnings) — accepted with rationale; no clean fix.
- #36 (Mushaf timing dropdown empty for 62/63 reciters) — multi-week external coordination + per-reciter authoring.
- #53 (QF public OAuth client registration) — external coordination with QF.
- #56 (speculative XF for `addFavoriteRecitersBatch`) — defer until Bayaan signals need.

**Sprint 19 also opened these upstream:**
- [quran/api-js#59](https://github.com/quran/api-js/issues/59) — DX papercut (issue, not PR).
- [omar-zarka/qariah-ops-console#1](https://github.com/omar-zarka/qariah-ops-console/pull/1) — slug-emit writer fallback.

## Deferred to Sprint 20

See `planning/handoffs/handoff-sprint-19.md` for the pickup list.
