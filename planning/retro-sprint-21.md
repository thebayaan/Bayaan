# Sprint 21 — Retro

**Closed:** 2026-05-19 (original); 2026-05-20 (post-close rounds 3 + 4)
**Branch:** `sprint-21-qariah-userfb-and-community-notes`
**Worktree:** `~/claude/qariah-v2-sprint-21/`
**Format:** Single-session autonomous run; user briefed scope at kickoff then went to bed with "finish everything else and ask me at the end" instruction.

## Headline

8 stories shipped: 4 user-feedback fixes (U1 cross-reciter recitations on surah-tile, U2 community reflections sheet, U3 country silhouette gap-fill closing TECH_DEBT #60, U4 "Browse" heading consistency), 1 RFC doc-only PR upstream (RFC-012 composable Search filters, PR [thebayaan/Bayaan#265](https://github.com/thebayaan/Bayaan/pull/265)), and 3 maintenance items (S21.5 upstream merge absorb closing TECH_DEBT #39 + #47 + #48, S21.6 iOS boot-gate non-reproducer, S21.7 Android emu visual verify).

## Commits

| SHA | Story | Files | Notes |
|---|---|---|---|
| `da3b79c` | Kickoff | 2 / +232/−28 | sprint-21-plan.md + ACTIVE_SPRINTS manifest registration |
| `84668de` | S21.5 — upstream/develop merge | 12 / merge | Absorbed PRs #244, #251, #255. 3 hand-resolved conflicts (ReciterImage, verify-version-sync.js, ios-archive.sh) + auto-merged analytics events.ts shape |
| `55890e7` | S21.5 — TECH_DEBT row updates | 1 / +3/−3 | Close #39, #47, #48 |
| `7d8688e` | S21.U4 — "Browse by Rewaya" | 2 / +6/−5 | Listen-tab heading consistency |
| `23a70dc` | S21.U3 — country silhouette gap-fill | 6 / +67/−7 | PS (Mandatory Palestine, Wikipedia Commons CC BY-SA 4.0) + XJ (Xinjiang for East Turkistan, same source). TECH_DEBT #60 RESOLVED; #72 opened for the XJ bbox-crop follow-up |
| `cc19ac1` | S21.U1 — surah → cross-reciter recitations | 1 / +97/−9 | Inline tap-to-play flat-list view in BrowseReciters when `surahId` is set |
| `f90e3c5` | S21.U5 — RFC-012 plan doc | 1 / +188/+0 | Qariah-side RFC doc; companion to upstream PR #265 |
| `39a4553` | S21.U2 — community reflections | 4 / +645/+0 | SDK wrapper + new sheet + VerseActionsSheet entry. v1 = read + like; comment composing wired in SDK but UI deferred to S22 |

## What went well

- **Cleanup-first kickoff cleared the deck.** Stale-worktree + stale-branch cleanup at the top of the session removed 4 dead branches and the sprint-20 worktree before any S21 work started. Clean working set for the rest of the sprint.
- **Three upstream PRs merged on the same day.** PRs #244 / #251 / #255 all merged 2026-05-18 → 2026-05-19. S21.5 absorbed them. Closed three tech-debt rows in one merge cycle.
- **`upstream-first-refactor-check` worked.** For U1 the question "could this be upstream?" landed on "yes, but the bigger architectural change deserves an RFC first" — shipped a surgical Qariah-side fix (S21.U1) alongside the RFC (S21.U5) that proposes the upstream-level solution. Matches the Sprint 15 RFC-008 pattern.
- **Code-first instinct on the country silhouette user-feedback was wrong.** The PS (Palestine) and East Turkistan gaps were not technical problems — they were *editorial* ones. Surfaced the boundary choice to the user (1 question, 2 sub-options each) instead of unilaterally picking. User chose; impl was straightforward thereafter. Cost: 1 round-trip; saved: an indefensible default that would have surfaced as a complaint later.
- **U2 SDK probe paid for itself.** Before writing any UI, dumped the operation catalog from the minified SDK JS. Showed the 22 quranReflect post/comment endpoints, including the "all-comments" / "feed" / "by-verse" variants — drove the v1 scope decision (read+like ship now; comment-compose UI deferred to S22 with SDK plumbing already in place).

## What didn't go well

- **PS silhouette sourcing took ~30 min** instead of the planned ~10. The first source (mapsicon) didn't have Palestine — known going in. Reflexively pivoted to a Wikipedia-Commons search → first attempt was a 404 → API search → got results → still had to pick from 8 candidates. Lesson: when sourcing public-domain assets, lead with the API search (always returns metadata), not direct file URLs.
- **East Turkistan / Xinjiang bbox-crop was punted.** The XJ silhouette ships with the source's full China viewBox (2220×1938), which means the Xinjiang shape renders in the upper-left of the icon canvas rather than centered. Visually correct (Xinjiang is in NW China) but small. Documented as TECH_DEBT #72; needs a proper SVG path parser to crop properly.
- **U2 has a runtime unknown.** The SDK operation `postsControllerGetMyPostsByVerse` (path `/v1/posts/by-verse/{verseKey}`) has a name that suggests "my posts" — but the URL path doesn't carry a user-scope segment. If the runtime confirms "my posts only", the sheet will show only the user's own QF posts on this verse, not the community. Then S22 has to switch to filtering `feed` by verse_key or finding a public-community endpoint. Captured in the U2 commit message + the handoff.
- **S21.6 boot-gate "diagnosis" was a non-result.** Sprint 20 deferred iOS sim Debug boot-gate because `expo run:ios`'s embedded `pod install` crashed. In S21 the same command ran clean (pod install completed at line 8 of the output; build proceeded to compilation; exit 0). Either the post-merge state cleared the environmental issue, or Sprint 20's failure was a one-off. No root cause found. The standing rule from S20 (don't trust `expo run:ios` exit codes at face value) still applies as a guard.

## Standing rules added this sprint

1. **SDK operation IDs are not always API contracts.** `postsControllerGetMyPostsByVerse` lives at `/v1/posts/by-verse/{verseKey}` — the operationId implies a scope ("My"), the path doesn't. When the SDK type surface is `[x: string]: (request?: OperationRequest) => Promise<unknown>` (un-narrowed), you can't tell from types alone whether an endpoint returns caller-scoped or broader data. Always test live before assuming scope.
2. **Public-domain silhouettes for contested boundaries should be user-decisions, not Claude-decisions.** Palestine (1948 mandate? 1967? UN State of Palestine?) and East Turkistan (own silhouette? Xinjiang region of China? CN border?) each have multiple defensible representations. Surface the choice; don't pick. This isn't a technical decision.
3. **Upstream-merge conflicts on Qariah-authored chore PRs are common after merge.** When Qariah PRs into Bayaan and the PR collects review revisions before landing, the merged-into-develop version is *more* refined than Qariah-main (which is on the pre-review commit). Default to taking upstream wholesale for these files; carefully merge for files where Qariah has stacked additional changes (like `ios-archive.sh`).

## Deferred to Sprint 22

### Carry-overs from S21

1. **U2 runtime probe.** Test the community-reflections sheet against a live verse with known community posts (Al-Baqarah:255 ayat-al-kursi has hundreds on QR; Al-Fatihah:1 too). Confirm whether `getMyPostsByVerse` returns user-only or community data. If user-only: switch to `posts.feed({query: {verse_key}})` or escalate to QF for a public endpoint.
2. **U2 comment composer UI.** SDK plumbing is in place (`createComment`, `toggleCommentLike` in `services/userState/communityReflections.ts`). Wire a comment composer + comment list UI. User explicitly mentioned "comment on those reflections" — owed.
3. **TECH_DEBT #72 — XJ silhouette bbox-crop.** Currently the Xinjiang shape renders in the upper-left of the country card. Use `svg-path-bbox` (npm) or write a small path-parser to compute bbox, then rewrite XJ.ts with a cropped viewBox + translated paths.
4. **RFC-012 follow-up.** If [thebayaan/Bayaan#265](https://github.com/thebayaan/Bayaan/pull/265) shape clears (Option A vs B), open the code PR.

### Carry-overs still applicable (from prior sprints)

5. **Tier 2 upstream maintenance ping** — Sprint 19 grouped ping was 2026-05-17, 7-day threshold is 2026-05-24. Three PRs merged this week (#244, #251, #255) so the open queue is now 7 PRs (#245, #260, #261, #262, #263, #264, #265). Re-ping if no movement by 2026-05-24.
6. **RFC-008 code-PR** — fires when [thebayaan/Bayaan#261](https://github.com/thebayaan/Bayaan/pull/261) doc-PR shape clears.
7. **Qariah-side RFC-009 adoption** — fires when [thebayaan/Bayaan#262](https://github.com/thebayaan/Bayaan/pull/262) merges.
8. **`services/auth/qfOAuth.ts` shrink** — blocked on TECH_DEBT #53.
9. **Bucket B/C carry-overs:** #29 (Play Store keystore, external), #30 (phone screenshots, paired with prod TestFlight), #34 (Apple symbols, accepted), #36 (mushaf timing, multi-week), #53 (QF public client, external), #56 (speculative XF), #70 (audio URL builder, trigger-gated).

## Boot-gate

| Check | Status |
|---|---|
| `tsc --noEmit` | ✅ clean after every commit |
| `npm run ios` (`pod install` + build phase) | ✅ ran clean (S21.6 non-reproducer — Sprint 20's deferral did not reproduce) |
| `npm run android` + emulator install | ✅ APK built (`app-debug.apk` 110 MB) + installed (`com.qariah.app`) on `qariah_pixel_7`. Visual verify of S20.2a passed both checks (screenshots archived at `planning/s21.7-android-launcher-icon.png` + `planning/s21.7-android-splash.png`): launcher icon shows full C glyph with comfortable margin under Pixel circular mask (no edge clip); splash logo renders at quiet 30% scale, centered, no clipping. The OBVIOUS shade-difference boundary that Sprint 20 fixed is gone; the faint residual anti-aliasing line (TECH_DEBT #71) is visible only on close inspection. |
| Branding-conformance lint | ✅ (no Sprint-21 introductions; pre-existing matches are inherited code or rationale comments) |
| iOS Release archive (TestFlight beta) | (pending — pairs with S21.close) |

## TestFlight

- TBD at sprint close — successor to `3.1.5 (979)`.
- Marketing version stays 3.1.5 unless commit count drops below 979.

## Open questions for the user (at sprint close)

1. **U2 — community vs own posts.** The SDK endpoint we used (`postsControllerGetMyPostsByVerse`) may return only the caller's own QF posts on a verse, not community posts. Want me to: (a) defer U2 testing to your next walkthrough and pivot in S22 if needed, or (b) probe the runtime now (requires a signed-in test account with known community posts on a verse)?
2. **U2 — comment composer.** SDK plumbing is in; UI deferred. Want it as an S22 follow-up or in this sprint's beta?
3. **TECH_DEBT #72 — XJ silhouette crop.** Currently visually small + offset (Xinjiang renders in the upper-left of the icon canvas because the SVG has the full China viewBox). Crop with a real SVG path parser is ~1-2 hr of work. Want it in S22 or defer indefinitely (cosmetic)?

---

## Post-close rounds 3 + 4 (2026-05-20, foreground with omarzarka)

After the original close on 2026-05-18, two foreground user-test rounds landed 10 more commits on the same sprint branch on 2026-05-20. Rounds 3+4 together pivoted U2's scope (community reflections → user's own published reflections), polished the round-3 split UX, applied the Mushaf-tab mesh-gradient treatment to the Listen-tab surfaces, and closed a marketing-version drift class. **Final TestFlight beta:** `3.1.5 (1016)` on `com.qariah.app.beta` (Delivery UUID `04858049-edbd-489a-8447-6b71b680178e`). **Signed Android APK** at `/tmp/qariah-3.1.5-976-s21.apk`; AAB at `/tmp/qariah-3.1.5-976-s21.aab` is built but blocked on a Play Console upload-key reset (filed by user).

### Round 3 — Personal Notes / Reflections split (7 commits)

User feedback after the initial U2 community-reflections sheet shipped: tapping the sheet returned 403s on Al-Baqarah:255 (a verse known to have hundreds of community posts on QuranReflect). Investigation tree:

1. `ffe11bc` feat — `ReflectionDetailSheet` comment composer UI built (the original S22-deferred work).
2. `119b971` fix — switched from `posts.<methodName>(...)` to `posts.raw.<operationId>(...)`. The SDK auto-derives method names via `F(op)`: for paths like `/v1/posts/by-verse/{verseKey}` with 3 segments where the last is a placeholder, the falls through to `d(operationName)` which keeps the controller-prefixed operationId. The minified raw-map lookup is bulletproof; the friendly-method name is not.
3. `3ba8deb` fix — moved Community Reflections from EXPLORE to STUDY card on `VerseActionsSheet`; added actionable 403 hint copy.
4. `350a013` fix — root-cause for the 403: QF's Hydra silently drops parent OAuth scopes if the client isn't approved for them. Our client had bare `post` (parent); we needed children. Swapped to `post.read`, `post.create`, `post.update`, `post.delete`, `post.like`, `post.save`, `comment.read`, `comment.create`, `comment.like`. After re-sign-in, 403 turned into a successful response — but the body was empty for any verse, because QF's `by-verse/{verseKey}` endpoint is user-scoped ("my posts"), not community-scoped. **No community-by-verse read endpoint exists in the public SDK.**
5. **User-driven pivot:** when surfaced, user said "do a clean split between the two types of notes: Personal Notes / Published Reflections. Each should have its own button when long pressing. And each should have its own collection."
6. `e041583` feat — `VerseActionsSheet` long-press split into two entries: "Add Personal Note" / "Edit Personal Note" / "Remove Personal Note" + "Publish Reflection" / "Edit Reflection" / "Remove Reflection". Pre-fetch effect partitions by `qfPostId` (notes with a post id = Reflections; without = personal). Same SQLite table; no migration.
7. `0a45adc` feat — Collection screen `notes.tsx` accepts `?type=personal|reflection`, filters at load time, dynamic title + empty-state.
8. `2073f64` chore — deleted `CommunityReflectionsSheet.tsx` + `ReflectionDetailSheet.tsx` (round-3 work obviated them).

### Round 4 — UI polish + mesh gradients + drift fix (3 commits)

User feedback on the round-3 build: "Add Reflection" should read "Publish Reflection" (verb matches the action); personal-note editor still rendered a publish toggle (orphaned from the pre-split UI); and the Listen-tab Browse-by surfaces felt visually flat next to the Mushaf-tab gradient treatments.

1. `16219ba` fix — `NoteContent.tsx` + `VerseNoteSheet.tsx`: removed the Switch toggle entirely; `defaultPublish` is now set at mount time from the entry-point (`activeScreen === 'reflection'`). Personal-note path never shows the publish UI; reflection path shows a static "Publishing to QuranReflect — visible on QF community surfaces under your name" hint row (user-requested: "keep the text that says it's publishing"). Save button label flips: `Save Note` / `Update Note` / `Publish Reflection` / `Update Reflection`.
2. `f6b4c91` feat — applied `SurahGradientMesh` (the Mushaf-tab radial-blob component) to three Listen-tab surfaces:
   - `ListenTabTopGrid` "Browse by" hero — session-seeded palette (matches `SurahsHero` cycling).
   - `RewayatCard` — per-tile djb2-hashed palette keyed on `rewayat.displayName`.
   - `CountryCard` — per-tile djb2-hashed palette keyed on ISO code (`country.id` fallback).
   New `paletteForKey(string): MeshPalette` helper added to `SurahGradientMesh.tsx`; the existing 6-palette `MESH_PALETTES` set is reused. User-confirmed "per-tile unique gradient" choice via AskUserQuestion.
3. `abe1c3d` chore — closed a marketing-version drift class. The round-4 TestFlight archive succeeded with the correct version `3.1.5 (1016)` in Info.plist (auto-patched by `VERIFY_FIX=1`), but the archive filename read `Qariah-beta-3.1.2-1016.xcarchive` — `scripts/ios-archive.sh` sources the filename from `package.json.version`, which had drifted to `3.1.2` (last manual bump weeks ago) while git tags advanced to `v3.1.5`. Fix: `verify-version-sync.js` now treats `package.json` as a fourth in-scope file alongside `Info.plist` + `build.gradle` + `generate-version.js` (truth). New `readVersionFromPackageJson` + `patchPackageJson` (anchored regex; preserves formatting per npm/yarn/pnpm sensitivity). 6 new unit tests; 27/27 green.

### Round 3+4 deliverables landed in beta

- iOS TestFlight `3.1.5 (1016)` on `com.qariah.app.beta` (BETA-banded icon + "Qariah Beta" display name from Sprint 19 user-feedback round 1). Delivery UUID `04858049-edbd-489a-8447-6b71b680178e`.
- Android signed APK + AAB at `/tmp/qariah-3.1.5-976-s21.{apk,aab}` (3.1.5 / versionCode 976). APK is sideloadable today; AAB awaits the Play Console upload-key reset Google approves.

### New standing rules (post-close rounds)

4. **QF parent OAuth scopes are silently dropped by Hydra if the client isn't approved.** Always request the granular child scopes (`post.read` / `post.create` / `comment.like` / etc.) rather than the bare parent (`post` / `comment`). Without the children, requests get 403'd with no useful error message even when the access token returned successfully. Captured in `services/auth/config.ts`.
5. **SDK auto-derived method names break on path-with-placeholder shapes.** `quranReflect.v1.posts.<methodName>` works for `/v1/posts` (path-segment-derived name like `findAll`) but fails for `/v1/posts/by-verse/{verseKey}` (placeholder last segment → name keeps the controller-prefixed operationId like `postsControllerGetMyPostsByVerse`). Use `quranReflect.v1.posts.raw.<operationId>(...)` for any endpoint where the SDK's friendly name is suspect. The raw map is the underlying lookup table; calling through it bypasses the auto-derivation entirely.
6. **External-state read endpoints can be user-scoped by JWT at the resolver layer.** QuranReflect's `posts/by-verse/{verseKey}` returns only the caller's own published posts on that verse, not the community. There's no public "community posts by verse" endpoint in the current SDK. The lesson: for any social-content surface, never assume an endpoint is global-scoped just because the URL doesn't carry a user-id segment. Probe live before building UI.
7. **Marketing-version drift loops through `package.json.version` even when Info.plist + build.gradle are in sync.** `scripts/ios-archive.sh` reads `package.json.version` for the archive filename. If `verify-version-sync.js` doesn't include `package.json` in its check/fix scope, the artifact filename can lie about the marketing version even when the actual upload is correct. Sprint 21 round-4 codified `package.json` as a fourth in-scope file in the verifier (alongside `Info.plist`, `build.gradle`, `generate-version.js` truth).

### Boot-gate (post-close)

| Check | Status |
|---|---|
| `tsc --noEmit` (after each commit) | ✅ clean |
| iOS sim Debug launch (rounds 3 + 4 visual verify) | ✅ launched + tested by user; round-3 sheet split + round-4 gradients confirmed visually |
| iOS Release archive `3.1.5 (1016)` → TestFlight beta upload | ✅ Delivery UUID `04858049-edbd-489a-8447-6b71b680178e` |
| Android `bundleRelease` + `assembleRelease` (signed) | ✅ AAB 222 MB + APK 294 MB at `/tmp/qariah-3.1.5-976-s21.*` |
| Android Play Store closed-testing AAB upload | ⏳ blocked on upload-key reset filed via Play Console (user expected 24-48h Google approval) |
| `verify-version-sync.js` unit tests | ✅ 27/27 green (6 new for `package.json`) |

### Final TestFlight + distribution status

- **iOS beta (`com.qariah.app.beta`):** `3.1.5 (1016)` — uploaded 2026-05-20. Delivery UUID `04858049-edbd-489a-8447-6b71b680178e`. Visible in App Store Connect → TestFlight after Apple processing.
- **iOS prod (`com.qariah.app`):** not advanced this round. Last prod is whatever Sprint 19's user-feedback round 2 shipped (`3.1.5 (973)`).
- **Android sideload APK:** `/tmp/qariah-3.1.5-976-s21.apk` (294 MB, signed with `~/.android/keystores/qariah-upload-key.jks`). Install via `adb install`.
- **Android Play Store AAB:** `/tmp/qariah-3.1.5-976-s21.aab` (222 MB). Awaits Google's approval of the upload-key reset request before Closed-testing upload is possible.
