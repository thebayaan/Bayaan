# Sprint 18 — Handoff

**Closed:** 2026-05-17
**Sprint goal:** Notes + reflections feature end-to-end (local + QF + first-sign-in restore) + recent-reading carousel + RFC-011 upstream.
**Repo:** `omar-zarka/qariah-v2`
**Branch:** `sprint-18-qariah-notes-and-recent-reading` (PR [#23](https://github.com/omar-zarka/qariah-v2/pull/23))
**Worktree:** `~/claude/qariah-v2-sprint-18`
**Branched off:** `origin/sprint-17-qariah-sdk-and-rfc-010` (S17 not yet merged to qariah-main; user testing S17.12 in parallel)

---

## What shipped (one-line)

**13 stories landed in one session across 3 slices; 1 upstream RFC PR opened.** Notes + reflections feature available end-to-end on a fresh install: local-only when signed-out (matches Bayaan); QF-synced + optionally publishable to QuranReflect when signed-in; pre-existing QF notes restored on first sign-in. Recent reading hero widened to a 5-card carousel.

## Files of note

```
config/featureFlags.ts                              — verseNotes: true; qariahRecentPagesCarousel: true (NEW)
services/auth/config.ts                              — DEFAULT_SCOPES += [note, post]

services/mushaf/MushafSessionStore.ts                — widened to RecentPage[] FIFO
components/hero/RecentReadingCarousel.tsx (NEW)      — horizontal SurahHeroSection cards
components/hero/ContinueReadingHero.tsx              — delegates to carousel when flag on AND history non-empty
components/SurahsView.tsx                            — Mushaf-tab Notes shortcut icon

types/verse-annotations.ts                           — VerseNote += {qfNoteId, qfPostId}
services/database/VerseAnnotationDatabaseService.ts  — ALTER TABLE qf_note_id + qf_post_id; patchNoteQfIds + getNoteByQfNoteId
services/verse-annotations/VerseAnnotationService.ts — facade methods for the above

services/userState/notes.ts (NEW)                    — SDK wrapper for auth.v1.notes.* + quranReflect.v1.posts.remove
services/userState/notesSync.ts (NEW)                — local-first orchestration: pushLocalNoteToQf / setNotePublishState / syncDeleteToQf
services/userState/notesRestore.ts (NEW)             — first-sign-in QF Notes pull; gated by @qariah:notesRestoredAt
services/userState/UserStateContext.tsx              — post-auth hook calls restoreQfNotesOnce()

components/sheets/verse-actions/NoteContent.tsx      — Publish toggle (signed-in only); QF push on save
components/sheets/VerseNoteSheet.tsx                 — same toggle + late-push for pre-sync edits + syncDeleteToQf

planning/sprint-18-plan.md                            — set-out scope + at-close status
planning/retro-sprint-18.md                          — durable record
planning/handoffs/handoff-sprint-18.md                — this file

DIVERGENCE_LEDGER.md                                 — Sprint 18 H3 with 11 substantive rows
```

## Bootstrap for next session

```bash
cd ~/claude/qariah-v2
git fetch
git pull --ff-only origin qariah-main         # may include S17 merge by now

# If S17 still unmerged + S18 PR is the working branch:
git checkout sprint-18-qariah-notes-and-recent-reading

# Confirm sprint-18 status:
gh pr view 23 --repo omar-zarka/qariah-v2

# Upstream PR queue (9 OPEN as of close):
gh pr list --state open --author '@me' --repo thebayaan/Bayaan
# Expected: #244, #245, #251, #255, #260, #261, #262, #263, #264
```

## Next-session decisions / actions waiting

### Already verified at close

- ✅ `tsc --noEmit` clean.
- ✅ `expo export --platform ios` clean (54 MB Hermes bytecode).
- ✅ `expo export --platform android` clean (54 MB Hermes bytecode).
- ✅ Branding-conformance pre-flight green (no new brand strings).
- ✅ DIVERGENCE_LEDGER Sprint 18 section landed (commit `066e601`).
- ✅ PR [#23](https://github.com/omar-zarka/qariah-v2/pull/23) opened.
- ✅ RFC-011 upstream PR [#264](https://github.com/thebayaan/Bayaan/pull/264) opened.

### Pending (user-driven)

```bash
# 1) Merge S17 PR + Sprint 18 PR into qariah-main
cd ~/claude/qariah-v2
git fetch
git checkout qariah-main
git merge --ff-only origin/sprint-17-qariah-sdk-and-rfc-010
git merge --ff-only origin/sprint-18-qariah-notes-and-recent-reading
git push origin qariah-main

# 2) S17.12 TestFlight + sideload APK refresh (held in parallel from S18)
#    Marketing version 3.1.3 already set; build number = commit count.
cd ~/claude/qariah-v2
node scripts/verify-version-sync.js --fix
./scripts/ios-archive.sh --upload   # TestFlight upload

# 3) Real-device prelive round-trip for Slice B (paired with S17.12)
#    On the sim:
#    - Sign into prelive (verifies `note` + `post` scopes appear in consent screen)
#    - Long-press an ayah → Add Note → toggle Publish on → save
#    - Verify with curl:
#        curl -H "x-auth-token: $TOKEN" -H "x-client-id: $CLIENT_ID" \
#             https://apis-prelive.quran.foundation/auth/v1/notes
#    - Verify QuranReflect post exists in the response (postId field)
#    - Toggle publish off → save → verify post is gone
#    - Delete → verify QF note removed
#    - Sign out + back in → verify no duplicate notes (sidecar @qariah:notesRestoredAt)

# 4) Native sim launch verification (real boot-gate)
#    Same as S17 — JS-bundle export caught any regressions; native sim
#    launch is the final word per CLAUDE.md hard-rule #5.
npm run ios      # iPhone 16 Pro sim
npm run android  # qariah_pixel_7 emulator
```

### Carry-overs to Sprint 19

1. **Tier 2 (held since Sprint 17):**
   - Grouped Osman ping on 9 OPEN Bayaan PRs (#244, #245, #251, #255, #260, #261, #262, #263, **#264 NEW this sprint**).
   - Qariah-side impl of PR #262 provider seams when #262 merges.
2. **App-side cleanup post-RFC-011 acceptance:**
   - Retire `qariahRecentPagesCarousel` flag once Bayaan adopts `branding.continueReadingHistorySize`.
   - Lift the carousel into Bayaan via the new config field.
3. **TECH_DEBT carry-overs:**
   - #53 (QF public OAuth client) — gates ADR-0005 Option 3 + S17.2 qfOAuth.ts shrink.
   - #67 (SDK papercut) — file as upstream issue when convenient.
4. **Slice B real-device verification** (see prelive round-trip above).

## Standing rules added this sprint

See `planning/retro-sprint-18.md` for the full list. Highlights:
1. At sprint kickoff, grep the upstream codebase for the gated infrastructure of any flag we're about to flip — half the work may already be done (Slice A2+A3 were no-ops because Bayaan already wired the entire long-press → note flow).
2. The SDK's `quranReflect.v1.posts.*` is string-indexed; HTTP `delete` maps to method name `remove`. So unpublish is `sdk.quranReflect.v1.posts.remove({path: {id: postId}})`.
3. `OperationRequest.path` (not `pathParameters`) is the SDK's path-params key.
4. MMKV singleton → array migration: detect legacy key on first read, seed array transparently. No explicit migration step needed.
5. When the previous sprint's branch is unmerged-but-stable, kick off the next sprint from that branch (not main).
6. For local-DB ↔ external-service sync, separate the orchestration into its own file (`notesSync.ts`) from the thin SDK wrapper (`notes.ts`) and the local CRUD (`VerseAnnotationDatabaseService.ts`).

## Sprint 18 ↔ retro cross-ref

Full retro at `planning/retro-sprint-18.md`. This handoff is the resumable snapshot; the retro is the durable record.
