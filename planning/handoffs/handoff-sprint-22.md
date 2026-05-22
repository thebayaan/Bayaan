# Handoff — Sprint 22 close (2026-05-22)

## Headline

Sprint 22 closed both in-scope stories in a single autonomous session: the surah-filtered recitation list now shows ayah ranges for partial recitations, and tapping a recitation opens the Mushaf at its starting ayah instead of bouncing to Browse Surahs.

## What landed

PR: [#37](https://github.com/omar-zarka/qariah-v2/pull/37) <!-- PR_NUMBER --> · 2 commits (kickoff + feature), `+63/−18` on `components/browse/BrowseReciters.tsx`.

- **S22.1** — ayah range appended same-line to the recitation row's secondary text for partial recitations (`Warsh · ayahs 1–45`). Reuses Sprint 20's `getSurahMetadataSync` + `formatAyahRange`.
- **S22.2** — `handleRecitationPress` now `router.push('/mushaf', {surah, ayah, page})` to the recitation's starting ayah (`range.from` for partials, `1` for full); page resolved via `digitalKhattDataService.getPageForVerse`. Audio keeps playing via the mini-player.

## What didn't land

Nothing — both stories were in scope and both shipped.

## Boot-gate result

- `tsc --noEmit` ✅ · prettier ✅ · branding-conformance ✅
- iOS sim (iPhone 17 Pro) ✅ launched past splash to the Listen tab.
- Android emulator (Pixel 7) ✅ launched past splash; both S22 stories verified end-to-end (ayah-range rows + Mushaf nav to the correct page).

## Publish

- **TestFlight beta — ✅ shipped.** `3.1.6 (982)` on `com.qariah.app.beta`, uploaded 2026-05-22, Delivery UUID `14425a39-d551-40df-be3b-a71bd8c84b19`. Archive `Qariah-beta-3.1.6-982.xcarchive`. Marketing was bumped 3.1.5 → 3.1.6 (new `v3.1.6` tag) because the Sprint-21 squash-merge dropped the commit count below the last beta `3.1.5 (1016)`. The `v3.1.6` tag is local-only on the sprint head — re-create it on the PR-#37 squash-merge commit and push then.
- **Google Play internal-testing AAB — built, upload pending.** `android-archive.sh --bundle` produced a signed `app-release.aab` (versionCode 977, QF production). Upload to `com.qariah.app` is blocked on the Play Console upload-key reset (TECH_DEBT #29, filed 2026-05-20); the user expects it to clear 2026-05-23.

## Deferred to Sprint 23

- Carryovers from the Sprint 21 handoff that were not picked up this sprint (Sprint 22 was a tightly-scoped user-feature sprint): Tier 2 upstream maintenance / Osman re-ping, RFC-012 code-PR (fires when [thebayaan/Bayaan#265](https://github.com/thebayaan/Bayaan/pull/265) shape clears), the S21.U2 `postsControllerGetMyPostsByVerse` community-vs-own-posts runtime probe + comment-composer UI, TECH_DEBT #72 (XJ silhouette bbox-crop), and the standing Bucket B/C carryovers. See `planning/handoffs/handoff-sprint-21.md` for the full list.
- **Observed during the Sprint 22 iOS boot-gate:** a red `[postsRestore] sync-error QF /posts/my-posts…` toast on cold launch. This is the S21.U2 `postsRestore` path erroring against QF prelive — likely the same `postsControllerGetMyPostsByVerse` scope ambiguity S21 flagged for a runtime probe. Sprint 23 should diagnose: confirm the endpoint shape, and either fix the call or gate `postsRestore` so a sync failure doesn't surface a user-facing red toast on every cold start.
- No new debt opened by Sprint 22 itself.

## New standing rules

None.
