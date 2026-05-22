# Sprint 21 — Handoff

**Closed:** 2026-05-19 (original); 2026-05-20 (post-close rounds 3 + 4)
**Sprint goal:** Ship 4 user-feedback fixes from TF beta `3.1.5 (979)` walkthrough + 1 RFC + maintenance bundle.
**Repo:** `omar-zarka/qariah-v2`
**Branch:** `sprint-21-qariah-userfb-and-community-notes`
**PR:** (to be opened at sprint close)
**Worktree:** `~/claude/qariah-v2-sprint-21`

---

## Headline

8 stories + 2 user-test rounds shipped, 18 commits total + 1 upstream merge (PRs #244 + #251 + #255 absorbed) + 1 new upstream PR ([thebayaan/Bayaan#265](https://github.com/thebayaan/Bayaan/pull/265) RFC-012 doc-only). **Final TestFlight beta: `3.1.5 (1016)` on `com.qariah.app.beta`** (Delivery UUID `04858049-edbd-489a-8447-6b71b680178e`). Android signed APK + AAB built (`3.1.5+976`); APK is sideloadable today, AAB awaits Play Console upload-key reset (filed by user, ~24-48h Google approval). 4 TECH_DEBT rows closed (#39 / #47 / #48 / #60). 1 new TECH_DEBT row opened (#72 XJ silhouette bbox-crop).

Round 3 + 4 pivoted the U2 scope: the original "community reflections" sheet hit a 403 → fixed by swapping parent OAuth scope `post` for granular children → uncovered that QF's `posts/by-verse/{verseKey}` endpoint is user-scoped (no community-by-verse public endpoint in the SDK). User chose a clean split — Personal Notes (private QF Notes) vs Reflections (published QR posts) — same SQLite table, partitioned by `qfPostId`. Round 4 added the Mushaf-tab mesh-gradient treatment to the Listen-tab Browse-by surfaces (hero card + per-tile on `RewayatCard` + `CountryCard`) and closed a marketing-version drift class in `verify-version-sync.js`.

## What landed

| SHA | Story | Files | Notes |
|---|---|---|---|
| `da3b79c` | Kickoff | 2 / +232/−28 | Plan + manifest registration |
| `84668de` | S21.5 — upstream merge | merge | Absorbed PRs #244/#251/#255; 3 conflicts hand-resolved |
| `55890e7` | S21.5 — TECH_DEBT updates | 1 / +3/−3 | Close #39 + #47 + #48 |
| `7d8688e` | S21.U4 — heading | 2 / +6/−5 | "Browse by Rewaya" consistency |
| `23a70dc` | S21.U3 — silhouettes | 6 / +67/−7 | PS + XJ from Wikipedia Commons (CC BY-SA 4.0). Closes #60; opens #72 |
| `cc19ac1` | S21.U1 — surah cross-reciter | 1 / +97/−9 | Tap-to-play recitations list when surahId set |
| `f90e3c5` | S21.U5 — RFC-012 plan doc | 1 / +188/+0 | Local doc; PR #265 upstream |
| `39a4553` | S21.U2 — community reflections | 4 / +645/+0 | New sheet + SDK wrapper + VerseActions entry (round-3 superseded by Personal/Reflections split) |
| `3a51b1e` | S21.close — close-out docs | n / docs | retro + handoff + ledger + CLAUDE.md + manifest |
| `14086a9` | S21.7 — Android visual verify | 1+screens | screenshots + retro update |
| `ffe11bc` | Round-3 step 1 — comment composer UI | new | `ReflectionDetailSheet.tsx`; deleted later when scope pivoted |
| `119b971` | Round-3 step 2 — SDK raw-map | 1 | `communityReflections.ts` switched to `posts.raw.<operationId>` |
| `3ba8deb` | Round-3 step 3 — STUDY relocation + 403 hint | 1 | `VerseActionsSheet` |
| `350a013` | Round-3 step 4 — granular OAuth scopes | 1 | `services/auth/config.ts`: bare `post` → `post.read/create/update/delete/like/save` + `comment.read/create/like` |
| `e041583` | Round-3 step 5 — long-press split | 2 | `VerseActionsSheet` + `NoteContent.tsx` (Personal Note / Publish Reflection) |
| `0a45adc` | Round-3 step 6 — Collection split | 2 | Collection home tile + `notes.tsx?type=personal\|reflection` filter |
| `2073f64` | Round-3 step 7 — dead-sheet purge | 2 | Deleted `CommunityReflectionsSheet.tsx` + `ReflectionDetailSheet.tsx` |
| `16219ba` | Round-4 step 1 — Publish Reflection rename + toggle removal | 2 | `NoteContent.tsx` + `VerseNoteSheet.tsx`; `defaultPublish` set by entry-point, static hint replaces Switch |
| `f6b4c91` | Round-4 step 2 — mesh-gradient treatment | 4 | `SurahGradientMesh` adds `paletteForKey` (djb2); applied to `ListenTabTopGrid` + `RewayatCard` + `CountryCard` |
| `abe1c3d` | Round-4 step 3 — marketing-version drift fix | 4 | `package.json` 3.1.2 → 3.1.5; `verify-version-sync.js` extended to cover `package.json` (6 new unit tests; 27/27 green) |

## What didn't land

- **XJ silhouette bbox-crop.** Currently renders in the upper-left of the country card. TECH_DEBT #72 opened.
- **Android Play Store closed-testing AAB upload.** AAB built + signed locally; blocked because the upload key registered on Play Console for `com.qariah.app` doesn't match the local keystore (`~/.android/keystores/qariah-upload-key.jks`). The original keystore lives on a different device the user no longer has access to. User filed the Play Console upload-key reset request 2026-05-20 (selected "Developer with access to keystore has left my company"; uploaded `~/.android/keystores/qariah-upload-cert.pem`). Google approval is expected in 24-48h. Once approved, AAB at `/tmp/qariah-3.1.5-976-s21.aab` is uploadable as-is.
- **Prod iOS TestFlight build.** Round-4 ran `--beta` archive only. Prod (`com.qariah.app`) stays at whatever Sprint-19 user-feedback round 2 shipped (`3.1.5 (973)`).

### Originally-deferred items that DID land post-close

- **U2 runtime probe.** Done in round 3 — surfaced the 403 + the `getMyPostsByVerse` user-scope answer.
- **U2 comment composer UI.** Built then deleted (`ffe11bc` then `2073f64`) when the scope pivoted to Personal Notes / Reflections split.
- **U2 community-vs-own decision.** Resolved: no community-by-verse public endpoint in the SDK; pivoted to user's own published reflections only.

## Files of note

```
services/userState/communityReflections.ts        — NEW. SDK wrapper for quranReflect.v1.posts/comments
components/sheets/CommunityReflectionsSheet.tsx   — NEW. Verse-scoped reflections sheet
components/sheets/sheets.tsx                      — register 'community-reflections' sheet
components/sheets/VerseActionsSheet.tsx           — new entry: Community Reflections menu item

components/browse/BrowseReciters.tsx              — surahId path now renders flat recitations list (tap-to-play)
components/RecitersView.tsx                       — "Browse by Rewaya" (was "Explore by Rewaya")
config/branding.js                                — comment update only

assets/country-shapes/PS.ts                       — NEW. Mandatory Palestine silhouette
assets/country-shapes/XJ.ts                       — NEW. Xinjiang (synthetic 'XJ' code for East Turkistan)
assets/country-shapes/index.ts                    — register PS + XJ
data/countryISO.ts                                — 'east-turkistan' → 'XJ' synthetic code
components/cards/CountryCard.tsx                  — comment updated; logic unchanged

components/ReciterImage.tsx                       — merge conflict resolved (took upstream comment, kept Qariah parenthesized form)
scripts/verify-version-sync.js                    — taken upstream wholesale (post-PR-#251 refined version)
scripts/generate-version.js                       — taken upstream wholesale
scripts/ios-archive.sh                            — hand-merged: kept Qariah additions (QF env / --beta variant / TEAM_OVERRIDE / Xcode Archives path), picked up upstream's VERIFY_FIX=1 opt-in pattern + --platform=ios scoping
services/analytics/*                              — auto-merged (PR #255 reciter_name additions)

DIVERGENCE_LEDGER.md                              — Sprint 21 section
TECH_DEBT.md                                      — close #39, #47, #48, #60; open #72
CLAUDE.md                                         — "Last updated" + Sprint 21 summary
planning/sprint-21-plan.md                        — sprint plan
planning/retro-sprint-21.md                       — sprint retro
planning/handoffs/handoff-sprint-21.md            — this file
planning/rfc-012-composable-search-filters.md     — RFC doc (Qariah-side companion to upstream PR #265)
planning/ACTIVE_SPRINTS.md                        — Sprint 20 → Closed; Sprint 21 → Active, will move to Closing at close
HANDOFF.md                                        — pointer to this file
```

## Bootstrap for next session

```bash
cd ~/claude/qariah-v2
git fetch
git pull --ff-only origin qariah-main          # after sprint PR merges
git worktree remove ../qariah-v2-sprint-21     # after merge confirmed
```

## Boot-gate

| Check | Status |
|---|---|
| `tsc --noEmit` | ✅ clean throughout (every commit) |
| Branding-conformance lint | ✅ clean (no Sprint-21 introductions) |
| `npm run ios` (S21.6 non-reproducer attempt) | ✅ ran clean. Sprint-20 deferral did not reproduce; standing rule from S20 still applies as a guard. |
| iOS sim Debug launch (rounds 3 + 4 visual verify) | ✅ user-driven walkthrough confirmed split UX + mesh gradients |
| iOS Release archive `3.1.5 (1016)` → TestFlight beta upload | ✅ Delivery UUID `04858049-edbd-489a-8447-6b71b680178e` (2026-05-20) |
| Android `bundleRelease` + `assembleRelease` (signed Release) | ✅ AAB 222 MB + APK 294 MB at `/tmp/qariah-3.1.5-976-s21.{aab,apk}` |
| Android Play Store Closed-testing AAB upload | ⏳ blocked on Play Console upload-key reset (filed 2026-05-20) |
| `verify-version-sync.js` unit tests | ✅ 27/27 (6 new for `package.json` coverage) |

## TestFlight + Android distribution

- **iOS beta:** `3.1.5 (1016)` on `com.qariah.app.beta`. Delivery UUID `04858049-edbd-489a-8447-6b71b680178e` (2026-05-20).
- **iOS prod:** unchanged from Sprint 19 user-feedback round 2 (`3.1.5 (973)` on `com.qariah.app`). Promote when round-3/4 changes have stabilized in beta.
- **Android sideload:** `/tmp/qariah-3.1.5-976-s21.apk` (294 MB, signed). `adb install` works today.
- **Android Play Store:** `/tmp/qariah-3.1.5-976-s21.aab` (222 MB) ready; blocked on Play Console upload-key reset request filed 2026-05-20. Once Google approves (~24-48h), the user uploads the AAB to the Closed testing track and the existing app entry on `com.qariah.app` becomes the beta release vehicle.

## Open questions (post-close rounds resolved most of these)

1. ~~**U2 — community vs own posts.**~~ **RESOLVED** — `posts/by-verse/{verseKey}` is user-scoped at the resolver layer (JWT). No community-by-verse public endpoint exists in SDK. User chose Personal Notes / Reflections split as the cleaner alternative; both run against the same SQLite-backed `VerseNote` table.
2. ~~**U2 — comment composer UI.**~~ **OBVIATED** — Personal/Reflections split made the community comment surface unreachable from current entry points. Comment composer commit was built then reverted (`ffe11bc` → `2073f64`).
3. **TECH_DEBT #72 — XJ silhouette bbox-crop.** Still open. Cosmetic; S22 or defer indefinitely.

## Deferred to Sprint 22

### Sprint 21 carry-overs

1. **TECH_DEBT #72 — XJ silhouette bbox-crop.** Cosmetic; ~1–2 hr SVG path parser work.
2. **RFC-012 code-PR.** Fires when [thebayaan/Bayaan#265](https://github.com/thebayaan/Bayaan/pull/265) shape (Option A vs B) clears review.
3. **Play Store AAB upload to Closed-testing track.** Awaits Google's approval of the upload-key reset (filed 2026-05-20). User action once approved: upload `/tmp/qariah-3.1.5-976-s21.aab` to the Closed-testing track.
4. **Prod TestFlight upload (`com.qariah.app`).** Promote `3.1.5 (1016)` (or the round-5+ successor) once round-3/4 changes have stabilized in beta.
5. **U2 comment surface (community-scoped).** Currently no public QF endpoint exists for community posts by verse. If QF eventually adds one (or grants us elevated access), revive the community-reflections surface as a separate entry point in `VerseActionsSheet`. Lower priority — Personal/Reflections split solves the user need.

### Still applicable (older sprints)

6. Tier 2 upstream maintenance ping — re-ping threshold is 2026-05-24 (8 open Qariah-authored PRs: #245, #260, #261, #262, #263, #264, #265).
7. RFC-008 code-PR — fires when [thebayaan/Bayaan#261](https://github.com/thebayaan/Bayaan/pull/261) clears.
8. Qariah-side RFC-009 adoption — fires when [thebayaan/Bayaan#262](https://github.com/thebayaan/Bayaan/pull/262) merges.
9. `services/auth/qfOAuth.ts` shrink — blocked on TECH_DEBT #53.
10. Bucket B/C carry-overs: #29 (Play Store keystore — now actively in-flight via the reset request; expected to close S22), #30 (phone screenshots, paired with prod TestFlight), #34 (Apple symbols, accepted), #36 (mushaf timing, multi-week), #53 (QF public client, external), #56 (speculative XF), #70 (audio URL builder, trigger-gated), #71 (splash anti-aliasing, designer-blocked).

## New standing rules (Sprint 21 + post-close rounds)

### Core sprint rules

1. **SDK operation IDs are not always API contracts.** The OpenAPI `operationId` field can imply a scope (`postsControllerGetMyPostsByVerse` → "my posts") that the actual URL path doesn't enforce (`/v1/posts/by-verse/{verseKey}` has no user-scope segment). When SDK type surface is `[x: string]: Promise<unknown>` (un-narrowed), test live before assuming endpoint scope.
2. **Public-domain silhouettes for contested boundaries are editorial decisions.** Surface the choice to the user; don't pick.
3. **Upstream-merge conflicts on Qariah-authored chore PRs are common after merge.** Default to taking upstream wholesale; hand-merge files where Qariah has stacked additional changes (the `ios-archive.sh` pattern).

### Post-close rounds 3 + 4

4. **QF parent OAuth scopes are silently dropped by Hydra.** Always request granular child scopes (`post.read` / `comment.like` / etc.) rather than the bare parent (`post` / `comment`). Without children, requests get 403'd even when the access token returned successfully. Codified in `services/auth/config.ts`.
5. **SDK auto-derived method names break on path-with-placeholder shapes.** Use `quranReflect.v1.posts.raw.<operationId>(...)` for any endpoint where the SDK's friendly method name is suspect (paths like `/v1/posts/by-verse/{verseKey}` keep the controller-prefixed operationId). The raw map bypasses the auto-derivation entirely.
6. **External-state read endpoints can be user-scoped at the resolver layer.** QF's `posts/by-verse/{verseKey}` returns only the caller's own posts despite the URL carrying no user-id segment. For social-content surfaces, probe live before building UI.
7. **Marketing-version drift loops through `package.json.version` even when Info.plist + build.gradle are in sync.** `scripts/verify-version-sync.js` now treats `package.json` as a fourth in-scope file (anchored regex; preserves formatting). Without this gate, the archive filename can lie about marketing version even when the upload itself is correct. **This is the third version-drift class closed in this sprint cycle:** PR #251 closed `expo run:ios` filename drift; #251 also closed Info.plist + build.gradle drift via `--fix`; round-4 closes `package.json` drift. Verifier is now exhaustive for the version-bearing files we touch.
