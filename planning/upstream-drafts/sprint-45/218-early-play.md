# Upstream PR draft C: an early play tap waits for the player

**Status:** a draft only. Nothing is pushed or posted. Omar reads it first.

| Item | Value |
|---|---|
| Target | `thebayaan/Bayaan`, base `develop` at `6dd37983` |
| Local branch | `upstream-draft/s45-218` at `89603129` (2 commits off `upstream/develop`: `2baf8d63` and `89603129`) |
| Built from (Qariah) | `70cf5383` (the merge of Qariah PR #425: `d16b73bb` and `74188fc8`) and `3885b659` (the `loadTrackAtIndex` part of the whole-branch review fix). Part 5 of TECH_DEBT #218 only. |
| Leak check | `bash scripts/rfc-leak-check.sh <worktree> upstream/develop <PR text>` on this branch with the PR text below: `CLEAN` (exit 0), re-run 2026-10-13 |
| Merge with drafts A and B | `git merge-tree --write-tree` merges draft C with draft A, with draft B, and with A and B together, with no conflict (2026-10-13) |
| TypeScript | `NODE_OPTIONS=--max-old-space-size=8192 npx tsc --noEmit`: exit 0 |
| Jest | the five new files: 22 of 22 pass, and 13 of them fail on `develop`. With the load-generation check in `play()` removed, 4 safety tests fail. With the `playOpId` check after `play()` in `loadTrackAtIndex()` removed, 1 test fails. Full suite: 197 suites and 2,378 tests pass, 14 suites skipped. |
| Prettier / ESLint | prettier 3.8.1 (the upstream lockfile version): clean on each changed file. ESLint: no new problems (`playerStore.ts` 12 warnings and `ExpoAudioProvider.tsx` 2 warnings, before and after; `playerStore.playWait.test.ts` 0). |
| Device | Not run. |

## Before you push

1. Rename the branch to an upstream prefix: `fix/early-play-waits-for-player`. Upstream's `CONTRIBUTING.md` requires a `fix/` prefix. The current name holds a sprint label and a TECH_DEBT id, and upstream keeps the branch name in its merge commit.
2. This PR does not depend on drafts A or B. Replace each `#TBD-C` in draft B and in the #315 reply with its number.
3. Run the leak check again on the renamed branch with the PR text, and push only when it exits 0 (`CONTRIBUTING-QARIAH.md`, "Upstreaming workflow").

## Scope: part 5 only

TECH_DEBT #218 (the row on the PR #425 branch) says "Port all five together". This task asked for part 5 only. The branch also carries the `loadTrackAtIndex` guard of the review fix `3885b659`, because that guard covers the player wait that part 5 adds. Impact on upstream without parts 1 to 4: when the session-restore load runs before `setPlayer()`, it still throws `Player not set`, so the restored track has no source. With this PR, when that load fails during the tap's wait, the tap ends on Play with no audio (the failed load cancels the tap). When the load failed before the tap, the tap still ends on Pause with no audio, as before. Parts 1 to 4 fix both cases. The PR body offers the `loadTrack()` wait as a follow-up PR.

## Changes for upstream's code

- `play()` uses upstream's public `waitForPlayer()` (an array of waiters). Qariah has a private version with a `Set`.
- Upstream `loadTrack()` has no stale-load logic, so `loadGeneration` serves only the `play()` cancel.
- `cleanup()` increments `loadGeneration` at the end of the method, not at the top as in Qariah. So the `cleanup()` edits in drafts B and C are not adjacent, and the two drafts merge cleanly.
- `playerStore.play()` keeps the `playOpId` check: upstream has `playOpId` now (from #315). The TECH_DEBT #218 row says upstream has none; that text is out of date.
- `loadTrackAtIndex()` checks `playOpId` after `play()` and returns `false`, `'loaded'` or `'played'`. `skipToNext()` and `skipToPrevious()` write `'playing'` only for `'played'`.

## What did not port, and why

- `notePlaybackPlayRequested` (`playbackHealth`) did not port. It is Qariah-only telemetry.
- The `diagBreadcrumb` calls did not port. They are Qariah-only.
- The `removeFromQueue()` part of the Qariah fix did not port. Upstream writes no playback state after its reload, so it needs no guard.
- The Qariah test "remove the only track during the wait" did not port. It needs `pauseForEmptyQueue()` (draft A). Three tests in `playerStore.playWait.test.ts` replace it.
- Upstream has no `@testing-library/react-native`. The two component tests use `react-test-renderer`, as upstream's own tests do. Typed mock factories replace the `@ts-expect-error` lines. The new store test uses `jest.mocked()` with no `as unknown as`.
- Test E3 changed. With no player, upstream `loadTrack()` throws, so the newer pick fails with an error and nothing plays. The test checks that the stale tap starts no audio and writes no `'playing'`.
- Qariah test E5 (a service `loadTrack()` during the wait) became P5 at the service level.
- The `restoreSession` test R-d did not port, because it needs part 1.

## Diff stat

`git diff --stat=110,75 upstream/develop..upstream-draft/s45-218`

```
 components/player/v2/PlayerContent/PlaybackControls/Controls.tsx      |   6 +
 .../PlaybackControls/__tests__/controlsOptimistic.test.tsx            | 126 +++++++++++++++++
 components/player/v2/TabletPlayer.tsx                                 |   5 +
 components/tablet/TabletPlayerControlsColumn.tsx                      |   5 +
 services/audio/ExpoAudioProvider.tsx                                  |   9 +-
 services/audio/ExpoAudioService.ts                                    |  53 ++++++-
 services/audio/__tests__/ExpoAudioProvider.init.test.tsx              | 149 ++++++++++++++++++++
 services/audio/__tests__/ExpoAudioService.earlyPlay.test.ts           | 138 +++++++++++++++++++
 services/player/store/__tests__/playerStore.earlyPlay.test.ts         | 236 ++++++++++++++++++++++++++++++++
 services/player/store/__tests__/playerStore.playWait.test.ts          | 201 +++++++++++++++++++++++++++
 services/player/store/playerStore.ts                                  |  66 +++++++--
 11 files changed, 978 insertions(+), 16 deletions(-)
```

## PR title

```
fix(audio): an early play tap waits for the player
```

## PR body

Paste everything below the line. It is the exact text that passed the leak check.

---

## What does this PR do?

On a cold start, `ExpoAudioProvider` renders its children before it calls `expoAudioService.setPlayer()` (that runs after `await expoAudioService.initialize()`). A tap on the mini-player's play button in that window reached `expoAudioService.play()` with no player. `play()` returned at once with no error, and `playerStore.play()` still wrote `'playing'`. The user saw Pause and heard nothing.

Fix:

- `ExpoAudioService.play()` waits for the player through the existing `waitForPlayer()`, for at most `PLAYER_WAIT_MS` (10 s, the same as the car bridge's wait). It now returns `true` when it called `player.play()`, and `false` when no player came, or when a `pause()`, a `cleanup()` or a newer `loadTrack()` happened during the wait. `pause()` bumps a pause generation before its player check; `loadTrack()` and `cleanup()` bump a load generation. Callers that ignore the result are unaffected.
- `playerStore.play()` writes `'playing'` only when the service returned `true`. If a `cleanup()` or a newer load moved `playOpId` during the await, it writes nothing: the newer action owns the state.
- `loadTrackAtIndex()` (the skips' load) uses the same two rules. It checks `playOpId` after `play()` and returns `false` when a newer op owns the state, so a skip that a `cleanup()` or a newer skip superseded during the wait writes nothing. Otherwise it returns `'played'` or `'loaded'`, and `skipToNext()` and `skipToPrevious()` write `'playing'` only for `'played'`. A skip whose `play()` did not play settles `'ready'`, or keeps the state that a newer action wrote during the wait (for example the `'paused'` of a `pause()`).
- `ExpoAudioProvider`: a failed `initialize()` (`setAudioModeAsync`) no longer stops `setPlayer()`. Without that, every `play()` would wait the full 10 s and play nothing. The error is still logged.
- `Controls.tsx`, `TabletPlayer.tsx` and `TabletPlayerControlsColumn.tsx` read the store state after the awaited play/pause. `play()` can now return with no state change, so the optimistic Pause would otherwise stay on screen.

Scope: this covers the tap. On the same cold start, the session-restore load can also run before `setPlayer()`; `loadTrack()` then throws `Player not set` and the restored track has no source. That is a separate fix (`loadTrack()` waits for the player the same way), and we can send it as a follow-up if you want it.

## Type of change

- Bug fix

## Testing

Five new test files, 22 tests. 13 fail on `develop`. 9 pass on both: 8 safety tests and one check that a skip that played still writes `'playing'`. With the load-generation check in `play()` removed, 4 of the safety tests fail. With the `playOpId` check after `play()` in `loadTrackAtIndex()` removed, 1 test fails.

- `services/audio/__tests__/ExpoAudioService.earlyPlay.test.ts`: `play()` waits and then plays; resolves `false` after the full wait with no timer left; a `pause()`, a `cleanup()` or a `loadTrack()` during the wait starts no audio.
- `services/player/store/__tests__/playerStore.earlyPlay.test.ts` (the real service and store, a fake native player): no `'playing'` during the wait; plays once the player arrives; no stuck `'playing'` when no player comes; a newer queue, a `cleanup()` or a `pause()` during the wait wins; a native `play()` rejection is recorded; two taps during the wait.
- `services/player/store/__tests__/playerStore.playWait.test.ts` (the store and a mocked service, as in `playerStore.loadRace.test.ts`): a skip writes no `'playing'` after a `play()` that did not play. The cases: a `pause()` during the wait, no player in time (`skipToNext()` and `skipToPrevious()`), a `cleanup()` during the wait, and a newer skip during the wait, whose `'loading'` stands until its own `play()` ends.
- `components/player/v2/PlayerContent/PlaybackControls/__tests__/controlsOptimistic.test.tsx`: the button goes back to Play when `play()` returns with no state change.
- `services/audio/__tests__/ExpoAudioProvider.init.test.tsx`: `setPlayer()` runs even when `initialize()` throws.

Checks:

- `npx tsc --noEmit` (with `NODE_OPTIONS=--max-old-space-size=8192`, as in `lint.yml`): no errors
- Full Jest suite: 197 suites and 2,378 tests pass (14 suites skipped, as on `develop`)
- `prettier --check` (3.8.1) clean on the changed files; ESLint: no new problems
- Not run on a device yet

## Checklist

- [x] Ran prettier on all changed files
- [x] Ran `npx tsc --noEmit`: no new type errors
- [x] Branch targets `develop`
- [x] No `console.log` debug statements left in
- [x] AI assistance used: yes, the AI-written blocks are marked with `// @ai`
