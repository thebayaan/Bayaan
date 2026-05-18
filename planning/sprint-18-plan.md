# Sprint 18 — Plan

**Kickoff:** 2026-05-17
**Closed:** 2026-05-17 (single-session autonomous run)
**Worktree:** `~/claude/qariah-v2-sprint-18`
**Branch:** `sprint-18-qariah-notes-and-recent-reading` (from `origin/sprint-17-qariah-sdk-and-rfc-010` — Sprint 17 close not yet merged to `qariah-main` per user direction; user is testing in parallel)
**PR:** [omar-zarka/qariah-v2#23](https://github.com/omar-zarka/qariah-v2/pull/23)
**Descriptor (kickoff skill):** `sprint-18-qariah-notes-and-recent-reading`

---

## Status at close (2026-05-17)

**13 of 13 in-scope stories landed** across 9 commits + the divergence-ledger update. Slice B was pulled in mid-sprint (user direction: "Do slice B also. I'm testing S17.12 in parallel.") and shipped end-to-end with the original Slice A + D scope.

- ✅ S18.A1 — `verseNotes: false → true`
- ✅ S18.A2 — Mushaf long-press wiring (no-op; Bayaan already had it gated behind the flag)
- ✅ S18.A3 — VerseActionsSheet → NoteContent bridge (no-op; Bayaan already wired it)
- ✅ S18.A4 — Notes shortcut icon in `SurahsView` options bar
- ✅ S18.A5 — Slice A boot-gate (tsc + expo export both platforms clean)
- ✅ S18.D1 — `MushafSessionStore` widened to `RecentPage[]` with dedupe-and-promote
- ✅ S18.D2 — `RecentReadingCarousel` behind `qariahRecentPagesCarousel: true` flag
- ✅ S18.D3 — RFC-011 upstream PR opened: [thebayaan/Bayaan#264](https://github.com/thebayaan/Bayaan/pull/264)
- ✅ S18.B1 — `note` + `post` bare OAuth scopes added
- ✅ S18.B2 — `VerseNote` schema gains `qfNoteId` + `qfPostId` + SQLite migration
- ✅ S18.B3 — `services/userState/notes.ts` SDK wrapper
- ✅ S18.B4 — Publish toggle in `VerseNoteSheet` + `NoteContent` + `notesSync.ts` orchestration
- ✅ S18.B5 — First-sign-in restore via `notesRestore.ts`

**Surprise**: Slices A2 + A3 were no-ops because Bayaan upstream had already implemented the entire long-press → action sheet → note bridge gated behind the `verseNotes` flag. The flag flip unlocked it for free.

---

> **Branch-base note.** Standard kickoff branches off `qariah-main`. We branched off the Sprint 17 close commit instead because Slice B (deferred to Sprint 19) depends on `services/auth/sdkClient.ts` + `services/userState/qfErrors.ts` introduced in S17.2 — designing Slice A/D against `qariah-main` would mean writing code that references a deleted file (`qfApiClient.ts`). When Sprint 17 merges to `qariah-main`, this branch trivially fast-forwards.

---

## Goal

Re-introduce v1 Qariah's full notes+reflections UX **inside the Mushaf reading flow** end-to-end:
- **Slice A** — long-press an ayah → write a note; visible in the collection tab; local-only baseline.
- **Slice D** — widen the "Continue Reading" hero into a horizontal carousel of the last 5 reading stopping points.
- **Slice B** — Publish-to-QuranReflect + QF Notes sync (auth.v1.notes.* + quranReflect.v1.posts.delete) + v1 notes restore on first sign-in.

All three slices in one sprint per user direction 2026-05-17 ("Do slice B also. I'm testing S17.12 in parallel so don't wait."). Slice B's prelive round-trip will be exercised on the sim during dev rather than blocking on a TestFlight cycle.

---

## Out of scope (explicit)

- **Community feed / reading others' reflections.** Explicit user decision 2026-05-16. We never render others' content inside Qariah.
- **Anonymous publish.** Verified against QF Notes API docs + SDK operation catalog — QF does not support it.
- **Tier 2 — grouped Osman ping** on 7 OPEN Bayaan PRs (#245, #251, #255, #260, #261, #262, #263). Hold continues from Sprint 17.
- **TECH_DEBT #53** (QF public OAuth client coordination). External; held.
- **TECH_DEBT #67** (upstream SDK papercut — `UserSession`/`TokenStorage` re-export). Cosmetic; file when convenient.
- **Ops console deploy + CF Access policy + first e2e.** Per user direction since Sprint 16: "the dashboard is working fine as is."
- **Qariah-side impl of Bayaan PR #262 provider seams.** Fires when #262 merges (gated on Tier-2 ping we are not doing).

---

## Stories (13 stories across 3 slices, ordered for landability)

### Slice A — Private notes + Mushaf long-press (local-only)

#### S18.A1 — Flip `verseNotes` feature flag + branding-conformance check
**Touches:** `config/featureFlags.ts:43`
**Effort:** ~5 min
- Flip `verseNotes: false` → `verseNotes: true` with annotation `// v2 — Sprint 18 launch`
- Branding-conformance lint passes (no string changes)
**Acceptance:** `tsc --noEmit` clean; lint green; the Notes row in `app/(tabs)/(c.collection)/collection/notes.tsx` is reachable from the collection tab (was previously gated).

#### S18.A2 — Wire Mushaf long-press → action sheet
**Touches:** `components/player/v2/PlayerContent/QuranView/VerseItem.tsx` (and any text-mode verse renderer surfaced during exploration — confirm before edit)
**Effort:** ~½ day
- Add `onLongPress` prop to the existing `<Pressable>` wrapping each ayah.
- Open `SheetManager.show('verse-actions', { verseKey, surahNumber, ayahNumber, rewayah })`.
- Verify the `verse-actions` sheet entry exists in `components/sheets/sheets.tsx` registry — if not, register it.
- Gate the long-press behind `isFeatureEnabled('verseNotes')` so the flag controls both the surface AND the entry point.
**Acceptance:** Long-press on any ayah opens the existing action sheet (no new sheet code needed in this story). Tap "Note" → opens `VerseNoteSheet`. Save flow works against local SQLite. iOS + Android sim verified.

#### S18.A3 — VerseActionsSheet → VerseNoteSheet wiring audit
**Touches:** `components/sheets/VerseActionsSheet.tsx` + `components/sheets/verse-actions/NoteContent.tsx` (these exist upstream; verify the bridge from VerseActions → VerseNote is wired)
**Effort:** ~½ day
- Trace the Note action from `VerseActionsSheet` to `VerseNoteSheet`.
- If the bridge is broken (likely — upstream gated it behind `verseNotes` and the flag was never flipped), wire `SheetManager.hide('verse-actions')` → `SheetManager.show('verse-note', { … })` cleanly.
- Confirm the existing edit/delete paths work (`noteId` payload).
**Acceptance:** Round-trip works: long-press → action sheet → Note → write text → save → close → reopen via long-press shows "Edit Note" mode with prior content.

#### S18.A4 — Mushaf top-bar Notes shortcut
**Touches:** A new component or extension to whatever wraps the Mushaf tab (likely `app/(tabs)/(c.collection)/index.tsx` or a header surface — confirm during impl)
**Effort:** ~½ day
- Per mock screen 1: add a notes icon (Feather `edit-3` or similar) to the Mushaf tab top bar that deep-links to `app/(tabs)/(c.collection)/collection/notes.tsx`.
- Show a small badge dot when the user has ≥1 unread/recent note (deferred for now — just the static icon in S18, badge in a later sprint).
**Acceptance:** Icon visible on Mushaf tab; tap navigates to Notes list; visual matches mock screen 1 within tolerance.

#### S18.A5 — Acceptance walkthrough + boot-gate
**Touches:** N/A (verification only)
**Effort:** ~1 hr
- Create a note on iOS sim against 5 different ayahs (mix of single-verse + range-range — VerseNoteSheet supports `verseKeys` ranges).
- Repeat on Android sim.
- Verify the collection tab list renders all 5; tap each to edit; delete one.
- Verify SQLite persistence across kill-and-reopen.
**Acceptance:** All paths work on both platforms; no Sentry errors; `tsc --noEmit` clean.

---

### Slice D — Recent reading carousel + upstream RFC

#### S18.D1 — Widen `MushafSessionStore`
**Touches:** `services/mushaf/MushafSessionStore.ts`
**Effort:** ~½ day
- Add `getRecentPages(): number[]` (returns ordered most-recent-first, max 5) backed by MMKV key `lastReadPages` (JSON-stringified `number[]`).
- Add `pushPage(p: number): void` — dedupe (remove existing occurrence), prepend, slice to 5.
- Migration: on first read, if `lastReadPages` is absent but legacy `lastReadPage` is set, seed `[lastReadPage]`.
- Retain `getLastReadPage()` + `setLastReadPage()` as thin shims over the array (backward compat) — `getLastReadPage` returns `getRecentPages()[0] ?? null`; `setLastReadPage` calls `pushPage`.
**Acceptance:** Existing callers continue to work without code changes (shim layer). Unit test for dedupe-and-promote behavior. No regression in cold-start hero display.

#### S18.D2 — `RecentReadingCarousel` hero + flag
**Touches:** new `components/hero/RecentReadingCarousel.tsx`, `app/(tabs)/(c.collection)/index.tsx` (or wherever `ContinueReadingHero` is mounted), `config/featureFlags.ts`
**Effort:** ~1 day
- New `RecentReadingCarousel` component:
  - Reads `mushafSessionStore.getRecentPages()` on focus (re-read via `useFocusEffect` per existing `ContinueReadingHero` pattern).
  - Renders a horizontal `FlatList` (5 items max).
  - First card = full `SurahHeroSection` (preserves existing Continue-Reading hero affordance with `resumePage`).
  - Cards 2–5 = compact "resume here" cards with surah title + page + relative timestamp (per mock screen 1, gradient backgrounds).
  - Empty array → fallback to `ContinueReadingHero`'s Surah-of-the-Day branch.
- New feature flag `qariahRecentPagesCarousel: true` in `config/featureFlags.ts`. When `false`, mount `ContinueReadingHero` (current behavior) — safety valve for perf or layout regressions on low-end devices.
- Persisted timestamp: extend MMKV value from `number[]` to `Array<{page: number; openedAt: number}>` to support "3h ago" labels. Migration path: legacy `number` values get `openedAt: Date.now()` on first read.
**Acceptance:** Carousel renders correctly on both platforms. Tap a card → opens that page. Flag-off restores prior `ContinueReadingHero` exactly. No layout shift relative to the existing hero height (`moderateScale(150)`).

#### S18.D3 — RFC-011 doc-only upstream PR
**Touches:** `~/claude/bayaan/docs/rfcs/011-continue-reading-history-size.md` (in the Bayaan tree, not Qariah)
**Effort:** ~½ day
- Doc-only RFC against `thebayaan/Bayaan` following the RFC-008 pattern (component-as-config required doc-first per S15 lesson).
- Proposed config: `branding.continueReadingHistorySize?: number` — defaults to `1` (today's behavior). Qariah ships at `5`.
- Alt 2: separate `branding.continueReadingHero?: React.ComponentType` (like RFC-008's `listenTabTopComponent`). RFC argues for the numeric config because the carousel layout is shaped by the count — a component override is more invasive than necessary.
- Open PR; expect ~1 week review cycle. Code PR fires once shape approved (Sprint 19+ candidate).
**Acceptance:** PR opened upstream with link captured in `DIVERGENCE_LEDGER.md`. PR description references the visual mock at `/tmp/qariah-notes-reflections-mock.html`.

---

## Divergences planned

To be added to `DIVERGENCE_LEDGER.md` as one new H3 (`### 2026-05-17 — Sprint 18`):

| Row | File | Status | Notes |
|---|---|---|---|
| `verseNotes` flag flipped on | `config/featureFlags.ts` | Qariah-only | Bayaan inherited; only the boolean differs |
| `qariahRecentPagesCarousel` flag added | `config/featureFlags.ts` | Qariah-only | Pairs with RFC-011 |
| `VerseItem.tsx` long-press wiring | upstream file | Qariah edit | Flag-gated; multi-tenant candidate (could RFC) |
| Mushaf top-bar Notes icon | upstream file | Qariah edit | Flag-gated; UX-specific |
| `MushafSessionStore` widened | upstream file | Qariah extension | Shim preserves upstream API; pairs with RFC-011 |
| `RecentReadingCarousel` component | new Qariah-only | Net-new | Replaces `ContinueReadingHero` when flag on |
| RFC-011 doc-only | upstream (Bayaan) | Upstream PR opened | `branding.continueReadingHistorySize?: number` |
| `note.*` + `post.delete` scopes | `services/auth/config.ts` | Qariah-only | No equivalent upstream (Bayaan has no auth) |
| `qfNoteId` + `qfPostId` on `VerseNote` | `types/verse-annotations.ts` + SQLite schema | Qariah extension | Bayaan's `VerseNote` is local-only |
| `services/userState/notes.ts` | new Qariah-only | Net-new | SDK-backed, two QF services |
| Publish toggle in `VerseNoteSheet` | upstream file | Qariah edit | Hidden when signed-out |
| v1 notes restore on first sign-in | `services/userState/qfUserInfo.ts` | Qariah extension | Pairs Sprint-11 favorites lane |

---

## Upstream PRs planned

- **RFC-011 doc-only** → `thebayaan/Bayaan` — `branding.continueReadingHistorySize?: number` config seam. Doc-only first per S15 standing rule for unusual structural patterns.

---

## Boot-gate verification plan

Per the Sprint 17 standing rule on autonomous-loop boot-gate:

- After **every** story commit: `tsc --noEmit` must be clean.
- After **each slice closes**: `expo export --platform ios` + `expo export --platform android` clean.
- At **sprint close**: branding-conformance lint green; both `DIVERGENCE_LEDGER.md` + `TECH_DEBT.md` updated in-story per S17 cadence.
- **Real-device launch deferred** to user-driven follow-up paired with S17.12 TestFlight refresh (per S17 retro).

---

## Convenience items (close if cheap, not committed scope)

- **S17.12 carry-over** — `scripts/ios-archive.sh --upload` + signed APK for 3.1.3 (5–10 min if Xcode/CocoaPods sandbox is clean).
- **TECH_DEBT #67** — file the SDK papercut as an upstream issue against `quran/api-js` (~10 min).
- **Tier 2 grouped Osman ping** — if velocity allows; one grouped comment across 7 PRs.

These are not commits; only ship if velocity allows.

---

### Slice B — Publish + QF Notes sync + v1 restore

#### S18.B1 — Add `note.*` + `post.delete` OAuth scopes
**Touches:** `services/auth/config.ts`
**Effort:** ~10 min
- Append `note.read note.create note.update note.delete note.publish` to the auth-service scope list.
- Add `post.delete` to the quranReflect-service scope list (or a parallel scope-set if config separates services).
**Acceptance:** Re-sign-in on prelive surfaces all new scopes in the consent screen; `tsc --noEmit` clean.

#### S18.B2 — Extend `VerseNote` schema + SQLite migration
**Touches:** `types/verse-annotations.ts`, `services/database/VerseAnnotationDatabaseService.ts`
**Effort:** ~½ day
- Add `qfNoteId: string | null` + `qfPostId: string | null` to the `VerseNote` type.
- SQLite migration: `ALTER TABLE notes ADD COLUMN qf_note_id TEXT`, same for `qf_post_id`. Idempotent (catch + ignore "duplicate column" errors).
- Bump a schema-version constant if the DB service tracks one.
**Acceptance:** Migration runs cleanly on a DB with existing rows; new rows can write null + later be patched with values.

#### S18.B3 — Build `services/userState/notes.ts` (SDK-backed)
**Touches:** new `services/userState/notes.ts`
**Effort:** ~1 day
- Mirror the Sprint-17 `services/userState/bookmarks.ts` shape (SDK singleton + `withRetry()` 401 wrapper + typed errors via `qfErrors.ts`).
- Methods: `listNotes`, `createNote`, `updateNote`, `deleteNote`, `publishNote`, `unpublishNote(qfPostId)` (the unpublish calls `sdk.quranReflect.v1.posts.delete`, not auth.v1.notes — confirmed against operation catalog).
- Returns SDK shapes adapted to local `VerseNote`.
**Acceptance:** Manual sim round-trip: sign in → create note → see it on QF prelive via direct API call → update → publish → unpublish → delete. Log evidence captured.

#### S18.B4 — Add Publish toggle to `VerseNoteSheet`
**Touches:** `components/sheets/VerseNoteSheet.tsx`
**Effort:** ~½ day
- Add a "Publish to QuranReflect" toggle row beneath the text input (per mock screen 3).
- On save: if toggle on AND not already published → call `notes.publishNote(noteId)`; store returned `postId` locally.
- If toggle off AND `qfPostId` set → call `notes.unpublishNote(qfPostId)`; null the local field.
- Signed-out user: hide the toggle entirely (local-only mode, matches Bayaan upstream behavior).
**Acceptance:** Toggle UI matches mock; round-trip works both directions; signed-out path unaffected.

#### S18.B5 — v1 notes restore on first sign-in
**Touches:** `services/userState/qfUserInfo.ts` (or wherever Sprint-11's restore lane lives), `services/userState/notes.ts`
**Effort:** ~½ day
- On first sign-in after install (or upgrade-from-pre-Sprint-18), pull `GET /v1/notes` and merge into the local DB.
- Each restored note: insert with `qfNoteId` set + `qfPostId` set if published (per QF response — check whether `published` info comes back in the list or requires per-note enrichment).
- Sidecar key `@qariah:notesRestoredAt` tracks completion; no re-run.
- Telemetry: count restored notes + log via existing PostHog/Sentry path.
**Acceptance:** Sign-in with a prelive account that has 1-2 hand-seeded notes → notes appear in collection tab post-sign-in. Subsequent sign-ins don't duplicate.

---

## Slice B follow-ups (post-sprint)

- Real-device prelive verification paired with the next TestFlight build.
- If QF prelive throws scope-not-granted on existing tokens: bump the OAuth refresh path so users get the new scopes without a full re-auth.

Full design at `/tmp/qariah-notes-reflections-mock.html` engineering notes.
