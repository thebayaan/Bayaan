<!-- PR title: perf: narrow SurahItem and recently-played store subscriptions -->
<!-- Branch: perf/surah-item-scalar-selectors, base: develop -->

## Summary

The `SurahItem` version of #316 that you asked for, plus the same narrowing for the nine whole-store `useRecentlyPlayedStore()` subscriptions. One small behaviour fix rides along: the "currently playing" check now matches the rewayah, as `isCurrentTrack` already does.

(The #316 description said `SurahItem` already had this pattern. That was true of a downstream fork's copy, not of `develop`. This PR brings it to `develop`.)

## 1. SurahItem

`components/SurahItem.tsx:97-99` subscribes every row to `playback.state`, `queue.currentIndex` and the whole `queue.tracks` array. `updateQueue()` assigns a new `tracks` array on every play, so every mounted row re-renders on each play and on each playback-state change (play, pause, buffering).

Each row now selects two booleans, `isCurrentlyPlaying` and `isCurrentTrack`, with the current-track lookup inside the selector. zustand's `Object.is` check then re-renders a row only when its own state flips. `NowPlayingIndicator` reads the per-row `isCurrentlyPlaying` instead of the global playback state.

Rewayah fix (separate commit): `isCurrentTrack` compares `rewayatId`, but the old `isCurrentlyPlaying` (`SurahItem.tsx:116`) did not. When a reciter has the same surah in two rewayat, the row of the rewayah that is not playing announced "currently playing" to screen readers, while its indicator stayed hidden.

## 2. Recently-played subscriptions

Nine call sites subscribed to the whole store and destructured one field:

- `startNewChain` (8 sites): `collection/loved.tsx`, `BrowseReciters.tsx`, `RandomRecitationHero.tsx`, `ReciterDownloadsList.tsx`, `ReciterProfile.tsx`, `SystemPlaylistDetail.tsx`, `TabletPlayerReciterColumn.tsx`, `hooks/useReciterSelection.ts`
- `recentTracks` (1 site): `RecitersView.tsx:448`

While audio plays, `ExpoAudioProvider` writes progress into this store every 10 s and on each 1% of progress, so each write re-rendered all nine. The eight `startNewChain` sites now select the action, a stable reference, so store writes no longer re-render them. `RecitersView` selects `recentTracks`, so it re-renders only when that array changes, not on writes that touch only the progress and duration maps. No other behaviour changes. After this PR, `git grep "useRecentlyPlayedStore()"` finds nothing.

## Tests

New `components/__tests__/SurahItem.test.tsx`, 5 tests, all of which fail on `develop`:

- Five rows, with a render count for each row: a play re-renders only the row that starts to play; a new `tracks` array with the same current track re-renders no row; a track change re-renders only the old and the new row; a pause re-renders only the current row and stops its indicator.
- The rewayah case: only the row of the rewayah that plays announces "currently playing".

One note on the counts: `useTranslation` sets its state to the same value in a mount effect, and React keeps that update queued at a lower priority, so the first store-driven re-render of a row runs once more to apply it. The suite re-renders every row once before it counts (comment in the test).

## Verification

- `npx tsc --noEmit` (with `NODE_OPTIONS=--max-old-space-size=8192`): no errors
- Jest: `SurahItem.test.tsx` plus the suites that import the touched files (`MushafSearchView.units`, `bulkDownloadSurahs`, `AdhkarSessionOptionsSheet`): 28 of 28 pass. I did not run the full suite.
- `prettier --check` (3.8.1): clean on all 11 files. ESLint: the same findings as `develop` on the 10 changed files (all on lines this PR does not touch); the new test file has none.
- No Bayaan build and no device run. A downstream fork runs the same `SurahItem` selectors and the same recently-played selectors. There they shipped with another change in the same release, so I make no device claim for this part alone.

## Checklist

- [x] Ran prettier on all changed files
- [x] Ran `npx tsc --noEmit`: no new type errors
- [x] Branch targets `develop`
- [x] No `console.log` debug statements left in
- [x] AI assistance used: yes, AI-written lines are marked with `// @ai` (most changed lines already sit in upstream `@ai` blocks)

🤖 Generated with [Claude Code](https://claude.com/claude-code)
