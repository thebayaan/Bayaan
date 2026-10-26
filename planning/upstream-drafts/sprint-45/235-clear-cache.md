# Upstream PR draft B: Clear cache stops the audio and clears the lock screen

**Status:** a draft only. Nothing is pushed or posted. Omar reads it first.

| Item | Value |
|---|---|
| Target | `thebayaan/Bayaan`, base `develop` at `6dd37983` |
| Local branch | `upstream-draft/s45-235` at `a423f5e8` (1 commit off `upstream/develop`) |
| Built from (Qariah) | `0daa40d1`, `4a2f2a9d`, and the `cleanup()` part of `8c13a7a2`. Also part (2) of TECH_DEBT #218 (`ExpoAudioService.cleanup()` keeps the player); see below. |
| Leak check | `bash scripts/rfc-leak-check.sh <worktree> upstream/develop <PR text>` on this branch: `CLEAN` (exit 0) |
| TypeScript | `NODE_OPTIONS=--max-old-space-size=8192 npx tsc --noEmit`: exit 0 |
| Jest | the three new files: 13 of 13 pass, and 6 of them fail on `develop`. Full suite: 195 suites and 2,369 tests pass, 14 suites skipped (second run; see the flaky test below). |
| Prettier / ESLint | prettier 3.8.1 (the upstream lockfile version): clean on each changed file. ESLint: no new problems. `LockScreenService.ts` keeps its 1 error and 1 warning from `develop` (empty constructor, unused import). `playerStore.ts` has 12 warnings before and after. |
| Device | Not run. |

## Before you push

1. Rename the branch to an upstream prefix: `fix/clear-cache-stops-audio`. Upstream's `CONTRIBUTING.md` requires a `fix/` prefix. The current name holds a sprint label and a TECH_DEBT id, and upstream keeps the branch name in its merge commit.
2. Open this PR after drafts A and C. Replace `#TBD-A` with draft A's number and `#TBD-C` with draft C's number. Then replace `#TBD-B` in the #315 reply with this PR's number.
3. Run the leak check again on the renamed branch with the PR text, and push only when it exits 0 (`CONTRIBUTING-QARIAH.md`, "Upstreaming workflow").

## Decision for Omar: merge order or a stacked branch

Draft B depends on draft A. I proved it on B alone: a removal of the only track while it plays gave 0 `pause()` calls, 1 lock-screen clear, and the state `'playing'`. So without A, B clears the lock-screen controls while the audio plays. The PR body asks Osman to merge B after A. The other choice is to rebuild B on top of A (a stacked branch). Then the GitHub diff of B also shows A until A merges.

## Added beyond the given scope

The port adds part (2) of TECH_DEBT #218: `ExpoAudioService.cleanup()` keeps the injected player, and `reset()` (tests only) drops it. Reason: on upstream, `cleanup()` sets the player to null before the store reset runs the `LockScreenService` subscription. Without part (2), the lock-screen clear finds no player and does nothing on the Clear cache path. Part (2) also fixes a second upstream bug: after Clear cache, every `loadTrack()` throws `Player not set` until a restart.

## What did not port, and why

- The lock-screen test "remove the only track while it plays" did not port, because it needs draft A. It passed on a local merge of A and B.
- The mocks for `diagBreadcrumb`, `playbackHealth` and `recentlyPlayedStore` did not port. Upstream does not have the first two, and its real `recentlyPlayedStore` loads in Jest.
- The service test is a new file. Upstream's `ExpoAudioService.test.ts` is not prettier-clean, so I did not edit it.

## Flaky test (not related)

`services/mushaf/__tests__/hafsOnlyRenderer.test.ts` failed once in the first full run on this branch. It passed alone and in a second full run. This change does not touch Mushaf code.

## Diff stat

`git diff --stat=110,75 upstream/develop..upstream-draft/s45-235`

```
 services/audio/ExpoAudioService.ts                            |   9 +-
 services/audio/LockScreenService.ts                           |  20 ++++
 services/audio/__tests__/ExpoAudioService.cleanup.test.ts     |  83 +++++++++++++++++
 services/audio/__tests__/LockScreenService.queueEmpty.test.ts | 199 ++++++++++++++++++++++++++++++++++++++++
 services/player/store/playerStore.ts                          |  27 +++++-
 services/player/utils/__tests__/clearPlayerCache.test.ts      | 181 ++++++++++++++++++++++++++++++++++++
 6 files changed, 517 insertions(+), 2 deletions(-)
```

## PR title

```
fix(player): Clear cache stops the audio and clears the lock screen
```

## PR body

Paste everything below the line. It is the exact text that passed the leak check.

---

## What does this PR do?

Settings → Clear cache while audio plays (`clearPlayerCache()` → `playerStore.cleanup()`):

1. `cleanup()` emptied the queue, so the mini-player went away, but it did not pause the native player. The audio kept playing with no control in the app.
2. The lock-screen and notification controls stayed. expo-audio handles a remote Play natively, so Play there resumed the old source while the app showed no player.
3. `ExpoAudioService.cleanup()` set `player = null`. `ExpoAudioProvider` injects the shared player only on mount, so after a Clear cache every `loadTrack()` threw `Player not set` until a restart. It also left nothing to clear the lock screen on.

Fix:

- `playerStore.cleanup()`: a small helper, `pauseForEmptyQueue()`, ends the in-flight loads (`invalidatePlayOps()`) and then awaits `expoAudioService.pause()` before the reset. A pause failure is caught, so the reset still runs. Both `cleanup()` callers get it (`clearPlayerCache()` and `clearStoredData()`).
- `LockScreenService`: when the main queue has no current track, the main-store subscription clears the main player's controls once and sets `lastTrackId` back to `null`, so the next play of the same track shows them again. A track change cannot reach this, because every queue write sets the tracks and the index together. The Mushaf player is never touched. If the queue empties while the Mushaf plays, the main controls clear when the Mushaf goes idle.
- `ExpoAudioService.cleanup()` keeps the player. `reset()` (tests only) still drops it.

**Merge order:** please merge this after #TBD-A (`removeFromQueue` settles the loading state). Both PRs add the same `pauseForEmptyQueue()` helper, byte-identical and at the same place, so they merge cleanly in either order. But this PR's lock-screen change needs that one: without it, a removal of the only track while it plays clears the lock-screen controls while the audio keeps playing.

## Type of change

- Bug fix

## Testing

Three new test files, 13 tests. 6 fail on `develop`; 7 safety tests pass on both.

- `services/player/utils/__tests__/clearPlayerCache.test.ts`: the pause comes before the service reset; a pause failure still resets; a load in flight during the clear (or one that ends during the pause) starts no audio; the next track still plays.
- `services/audio/__tests__/LockScreenService.queueEmpty.test.ts` (the real `playerStore` and `LockScreenService`, fake native players): `cleanup()` clears the main controls once and the next play shows them again; the Mushaf case; no clear on any track change (skip, new queue, add, move, remove) or on an empty queue at start.
- `services/audio/__tests__/ExpoAudioService.cleanup.test.ts`: `cleanup()` keeps the player and a later `loadTrack()` reaches it; `reset()` still drops it.

Checks:

- `npx tsc --noEmit` (with `NODE_OPTIONS=--max-old-space-size=8192`, as in `lint.yml`): no errors
- Full Jest suite: 195 suites and 2,369 tests pass (14 suites skipped, as on `develop`)
- `prettier --check` (3.8.1) clean on the changed files; ESLint: no new problems
- The merge of this PR with #TBD-A and #TBD-C (the early play tap): no conflicts, `tsc` clean, and the full suite passes
- Not run on a device yet

## Checklist

- [x] Ran prettier on all changed files
- [x] Ran `npx tsc --noEmit`: no new type errors
- [x] Branch targets `develop`
- [x] No `console.log` debug statements left in
- [x] AI assistance used: yes, the AI-written blocks are marked with `// @ai`
