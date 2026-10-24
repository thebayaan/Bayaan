<!-- PR title: fix(player): Clear cache stops the audio, keeps the player, clears the lock screen -->
<!-- Branch: fix/player-clear-cache-keeps-player, base: develop -->

## Summary

Settings → Clear cache while audio plays (`clearPlayerCache()` → `playerStore.cleanup()`) left three problems. After this PR the audio pauses, the lock-screen controls clear, and the next play works without a restart.

**Merge order:** please merge this after #390. Both PRs add the same `pauseForEmptyQueue()` helper, byte-identical and at the same place, so they merge cleanly in either order (checked: a local merge of the two branches has no conflict, `tsc` is clean, and the player and audio suites pass). But the lock-screen change here relies on #390: without it, a removal of the only track while it plays clears the lock-screen controls while the audio keeps playing.

## The bugs

1. `cleanup()` empties the queue, so the mini player goes away, but it does not pause the native player. The audio keeps playing with no control in the app.
2. The lock-screen and notification controls stay. expo-audio handles a remote Play natively, so Play there resumes the old source while the app shows no player.
3. `ExpoAudioService.cleanup()` sets `this.player = null` (`services/audio/ExpoAudioService.ts:465`). `ExpoAudioProvider` injects the shared player only on mount (`ExpoAudioProvider.tsx:180`), so after a Clear cache every `loadTrack()` throws `Player not set` until a restart. It also leaves no player to clear the lock screen on.

## The fix

- `playerStore.cleanup()`: a small helper, `pauseForEmptyQueue()`, ends the in-flight loads (`invalidatePlayOps()`) and then awaits `expoAudioService.pause()` before the reset. A pause failure is caught, so the reset still runs. Both `cleanup()` callers get it (`clearPlayerCache()` and `clearStoredData()`).
- `LockScreenService`: when the main queue has no current track, the main-store subscription clears the main player's controls once and sets `lastTrackId` back to `null`, so the next play of the same track shows them again. A track change cannot reach this, because every queue write sets the tracks and the index together. The Mushaf player is never touched: if the queue empties while the Mushaf plays, the main controls clear when the Mushaf goes idle. While an adhkar session holds the lock screen, nothing changes (the existing early returns stay).
- `ExpoAudioService.cleanup()` keeps the player. `reset()` (tests only) still drops it.

## Tests

Three new files, 13 tests. 6 fail on `develop`; the 7 safety tests pass on both.

- `services/player/utils/__tests__/clearPlayerCache.test.ts`: the pause comes before the service reset; a pause failure still resets; a load in flight during the clear (or one that ends during the pause) starts no audio; the next track still plays.
- `services/audio/__tests__/LockScreenService.queueEmpty.test.ts` (the real `playerStore` and `LockScreenService`, fake native players): `cleanup()` clears the main controls once and the next play shows them again; the Mushaf case; no clear on any track change (skip, new queue, add, move, remove) or on an empty queue at start.
- `services/audio/__tests__/ExpoAudioService.cleanup.test.ts`: `cleanup()` keeps the player and a later `loadTrack()` reaches it; `reset()` still drops it.

## Verification

- `npx tsc --noEmit` (with `NODE_OPTIONS=--max-old-space-size=8192`): no errors, on this branch and on a local merge with #390
- Jest: the three new files plus `services/audio/__tests__` and `services/player/store/__tests__` (the existing `LockScreenService` adhkar and car suites included): 10 suites, 78 tests pass. With #390 merged in locally: 12 suites, 94 tests pass. I did not run the full suite.
- `prettier --check` (3.8.1): clean on all six files. ESLint: the same findings as `develop` (no new ones).
- No Bayaan build and no device run. A downstream fork ships this change; I have no device run of this exact repro to cite.

## Checklist

- [x] Ran prettier on all changed files
- [x] Ran `npx tsc --noEmit`: no new type errors
- [x] Branch targets `develop`
- [x] No `console.log` debug statements left in
- [x] AI assistance used: yes, the AI-written blocks are marked with `// @ai`

🤖 Generated with [Claude Code](https://claude.com/claude-code)
