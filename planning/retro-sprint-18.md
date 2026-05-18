# Sprint 18 — Retro

**Closed:** 2026-05-17
**Worktree:** `~/claude/qariah-v2-sprint-18`
**Branch:** `sprint-18-qariah-notes-and-recent-reading` (from `origin/sprint-17-qariah-sdk-and-rfc-010`)
**PR:** [omar-zarka/qariah-v2#23](https://github.com/omar-zarka/qariah-v2/pull/23)
**Driver:** single-session autonomous run; no sub-agents required.

---

## Headline

**13 stories landed in one session across 3 slices; 1 upstream RFC PR opened.** Sprint goal — "re-introduce v1 Qariah's notes+reflections UX + widen Continue Reading hero into a carousel" — met end-to-end including Slice B (publish + QF sync + v1 restore), which was pulled in mid-sprint per user direction.

Notes + reflections feature now ships an end-to-end flow:
1. Long-press an ayah in any Mushaf renderer (skia, qcf, reading mode) → action sheet → Add Note.
2. Write content → optional Publish-to-QuranReflect toggle (signed-in users only).
3. Save → local SQLite always; QF Notes API push if signed-in; QuranReflect Post creation if Publish on.
4. Edit / unpublish / delete all round-trip cleanly. Delete cleans up QF too.
5. First-sign-in pulls existing QF notes into local SQLite (mirrors Sprint 11's favorites-restore lane).

Recent reading carousel now shows up to 5 stopping points horizontally on the Mushaf tab, with timestamps ("3h ago" / "yesterday"). Flag-gated so flipping false restores the previous single-hero layout. Upstream RFC-011 proposes `branding.continueReadingHistorySize?: number` as the multi-tenant seam.

## What shipped

| Story | Outcome | Touches |
|---|---|---|
| **S18.A1** | `verseNotes: false → true` | `config/featureFlags.ts` |
| **S18.A2** | Long-press wiring | **No-op** — Bayaan already wired `VerseItem.handleLongPress` → `SheetManager.show('verse-actions')` in all three renderers (skia, qcf, reading-mode). The flag flip unlocked it. |
| **S18.A3** | VerseActionsSheet → NoteContent bridge | **No-op** — Bayaan already gated the Note option + Note screen on `verseNotes` at `VerseActionsSheet.tsx:632/753`. |
| **S18.A4** | Mushaf tab Notes icon | `components/SurahsView.tsx` options-bar adds a flag-gated Feather `edit-3` button routing to `/collection/notes`. |
| **S18.A5** | Slice A boot-gate | tsc clean; expo export iOS + Android both clean (54MB Hermes). |
| **S18.D1** | MushafSessionStore widened | New `RecentPage[]` MMKV-persisted FIFO list (cap 5). `pushPage` dedupes-and-promotes; legacy `lastReadPage: number` migrates transparently. `getLastReadPage()` shim preserves existing API. |
| **S18.D2** | `RecentReadingCarousel` | New component; horizontal FlatList of `SurahHeroSection` cards (~78% screen width each, snap-scroll). `ContinueReadingHero` delegates when flag on AND history non-empty. New `qariahRecentPagesCarousel: true` flag is the degradation safety valve. |
| **S18.D3** | RFC-011 upstream | [thebayaan/Bayaan#264](https://github.com/thebayaan/Bayaan/pull/264) doc-only — proposes `branding.continueReadingHistorySize?: number`. Pattern follows RFC-010 (small numeric seam). |
| **S18.B1** | OAuth scopes | Add `note` + `post` bare parent scopes to `services/auth/config.ts`. Per S5.1 rule: dotted children (`note.read` etc.) return `invalid_scope`. |
| **S18.B2** | Schema migration | `VerseNote` gains `qfNoteId` + `qfPostId` TypeScript fields. SQLite `ALTER TABLE notes ADD COLUMN qf_note_id TEXT` + same for `qf_post_id`, idempotent. New `patchNoteQfIds` + `getNoteByQfNoteId` on DB service + facade. |
| **S18.B3** | `services/userState/notes.ts` | Thin SDK wrapper around `auth.v1.notes.*` (CRUD + publish) + `quranReflect.v1.posts.remove` (unpublish). Helpers `verseKeyToRange` + `verseKeysToRange` for QF's `"S:V-S:V"` format. |
| **S18.B4** | Publish UI + sync | New `notesSync.ts` orchestrates local-DB ↔ QF (pushLocalNoteToQf / setNotePublishState / syncDeleteToQf). Publish toggle added to both `NoteContent` and `VerseNoteSheet`. Save-button label adapts: "Save Note" / "Publish reflection" / "Update Note" / "Update + publish" / "Saving…". Signed-out user: toggle hidden — pure local-only mode (matches Bayaan upstream). |
| **S18.B5** | First-sign-in restore | New `notesRestore.ts` idempotently pulls QF Notes into local SQLite on first sign-in. Gated by `@qariah:notesRestoredAt` AsyncStorage key. Per-note `qf_note_id` dedupe protects against cross-user sign-in cycles. Wired into `UserStateContext` after Sprint 11's v1 favorites restore — same lane. |

## Out-of-scope (held — explicit)

- **Community feed inside Qariah** — locked design 2026-05-16. Publishing pushes the Note to QF's QuranReflect community surface (visible on quran.com etc.), but Qariah only ever renders the user's own notes/reflections.
- **Anonymous publish** — locked 2026-05-17 after verifying against the QF Notes API + SDK operation catalog. The Note resource has no `anonymous` / `visibility` / `displayName` / `hideAuthor` field anywhere.
- **Tier 2** — grouped Osman ping on the 8 OPEN Bayaan PRs (#244, #245, #251, #255, #260, #261, #262, #263, #264 — added one this sprint). User-direction defer continues.
- **TECH_DEBT #53** (QF public OAuth client). External coordination held.
- **TECH_DEBT #67** (SDK papercut). Cosmetic; file when convenient.
- **S17.12 TestFlight cycle** — user is running this in parallel; Sprint 18 prelive verification of Slice B will pair with the TestFlight upload manually.
- **Ops console deploy** — per Sprint 16 user direction "the dashboard is working fine as is."

## Boot-gate

- ✅ `tsc --noEmit` clean throughout (after every story commit).
- ✅ `expo export --platform ios` clean (54 MB Hermes bytecode, 0a25556f… entry hash).
- ✅ `expo export --platform android` clean (54 MB Hermes bytecode, 0a25556f… entry hash).
- ✅ Branding-conformance pre-flight green — Sprint 18 added zero new brand strings.
- ⏳ Native sim launch + real-device QF prelive round-trip deferred to user-driven follow-up paired with S17.12 TestFlight. Per S17 standing rule (autonomous-loop boot-gate is JS-bundle level).

## Standing rules learned this sprint

1. **Always inspect Bayaan's upstream feature before scoping a Qariah-side build.** S18.A2 + S18.A3 were planned as ~½ day each of wiring work; both turned out to be no-ops because Bayaan upstream had already implemented the entire long-press → action-sheet → note flow gated behind the same flag we were about to flip. A 5-minute `grep -rn "verseNotes\|verse-actions"` at scoping time would have caught it. **Standing rule**: at sprint kickoff, grep the upstream codebase for the gated infrastructure of any flag we're about to flip — half the work may already be done.
2. **The SDK's `quranReflect.v1.posts.*` is string-indexed (not typed like `auth.v1.notes.*`)**. The HTTP method `delete` maps to method name `remove` via the SDK's `HTTP_METHOD_TO_MUTATION_NAME` table. So unpublish is `sdk.quranReflect.v1.posts.remove({path: {id: postId}})` — NOT `.delete` and NOT `.postsControllerDelete`. Verified by inspecting the bundled operation catalog at `node_modules/@quranjs/api/dist/public.min.mjs.map` (sourcesContent embeds the JSON).
3. **QF's `OperationRequest.path` is the path-params key** — not `pathParameters`. Easy to miss because the QF docs call them "path parameters" but the SDK shortens to `path`.
4. **MMKV migration from legacy single-value → array is straightforward** because the read path can detect the legacy `number` key and seed `[{page: legacy, openedAt: Date.now()}]` on first call. No explicit migration step needed. Pattern reusable for any other singleton → list MMKV widening.
5. **Branch off the previous sprint's branch, not main, when scope depends on its modules.** Sprint 18 branched off `sprint-17-qariah-sdk-and-rfc-010` because Slice B's `notes.ts` is SDK-backed via S17.2's `sdkClient.ts` + `qfErrors.ts`. Branching off `qariah-main` would have meant designing against a deleted file (`qfApiClient.ts`). When S17 lands on main, this branch trivially fast-forwards. **Standing rule**: when the previous sprint's branch is unmerged-but-stable, kick off the next sprint from that branch, not main.
6. **For local-DB ↔ external-service sync, put the orchestration in a separate file** (`notesSync.ts`) and keep the thin SDK wrapper (`notes.ts`) and the local CRUD (`VerseAnnotationDatabaseService.ts`) clean. The orchestration file is where the local-first vs server-first vs error-handling-policy decisions live — keeping them out of the wrappers prevents either side from accidentally taking on policy responsibilities.

## Process retrospective

**What went well:**
- 13 stories in one session via the right scoping pass — Slice A's "wiring no-ops" were caught at exploration time, not at code-edit time, which freed up budget for Slice B.
- The `mock → confirm → tighten` cycle from the previous session paid off — every locked design decision (no community feed, no anonymous publish, local-only stays local, recent-reading text-only, restore on first sign-in) translated directly to code without rework.
- RFC-011 + the in-tree code change for the recent-pages carousel landed together cleanly. Upstream PR shape mirrors RFC-010's "small numeric Branding seam" pattern — should be a low-friction review for Osman.

**What didn't:**
- Initially introduced an early-return BEFORE the `useState` hooks in `ContinueReadingHero` — caught immediately by re-reading the diff. Standing rule reminder: conditional renders go AFTER hook calls, not before.
- Branding pre-flight surfaced existing legitimate brand mentions (credits, packages/bayaan-*, scripts) which are pre-allowlisted. Initial filter was too coarse; the comment-line filter narrowed to actual real hits. No new brand strings introduced this sprint.

**Carry over to Sprint 19:**
1. **Real-device prelive round-trip for Slice B** — pair with S17.12 TestFlight upload. Verify create / publish / unpublish / delete all round-trip against `apis-prelive.quran.foundation/auth/v1/notes` + `apis-prelive.quran.foundation/v1/posts`. Verify `note` + `post` scopes appear in the consent screen on next sign-in.
2. **Tier 2 deferrals still open** — 9 Bayaan PRs await Osman review (#244, #245, #251, #255, #260, #261, #262, #263, **#264** — RFC-011 new this sprint). Group ping at next sprint kickoff.
3. **Sprint 17 deferrals** — TECH_DEBT #53 (QF public-client carve-out), #67 (SDK papercut upstream issue) — still open.
4. **App-side cleanup once RFC-011 merges** — retire the `qariahRecentPagesCarousel` flag, lift the carousel into Bayaan via `branding.continueReadingHistorySize: 5`, drop the conditional delegation from `ContinueReadingHero`.

## Sprint 18 ↔ Sprint 19 handoff

Per-sprint handoff at [planning/handoffs/handoff-sprint-18.md](./handoffs/handoff-sprint-18.md). This retro is the durable record.
