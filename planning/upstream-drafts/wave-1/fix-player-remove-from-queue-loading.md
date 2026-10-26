<!-- PR title: fix(player): settle the loading state that removeFromQueue supersedes -->
<!-- Branch: fix/player-remove-from-queue-loading, base: develop -->

## Summary

Follow-up to your review on #315. Two player fixes where a superseded or skipped operation leaves a pending state that nothing clears:

1. `removeFromQueue()` now clears the loading state of the load it supersedes, autoplays when that load was going to play, and pauses when a removal empties the queue.
2. `pendingRestoreLoad()` now settles when a car request took the queue before the cold-start restore ran.

## 1. removeFromQueue during a loading skip

Repro from your review: tap next, then remove the current track from the queue while it still loads. The skip is superseded (`playOpId`) and returns before its trailing `set()`, and `removeFromQueue()` never cleared the flags itself (`services/player/store/playerStore.ts:649` clears only `queueLoading`):

- `trackLoading` stayed `true`, so the controls stayed dead (`PlaybackControls/Controls.tsx:38`, and the tablet controls).
- `playback.state` stayed `'loading'`, and `ExpoAudioProvider` skips its status sync in that state (`ExpoAudioProvider.tsx:307`), so nothing corrected it.
- The autoplay check read only `'playing'` (`playerStore.ts:631`), so the replacement track loaded paused.

Fix in `removeFromQueue()`, as you suggested (the winning op clears all loading flags):

- The autoplay intent comes from the state before the reload: `'playing'` or `'loading'`. Only the autoplaying loads write `'loading'`.
- After a reload, the trailing `set()` writes `trackLoading: false` and `playback.state` `'playing'` (autoplay) or `'ready'`, position 0. When no reload ran (another track was removed), it leaves both to the op that owns them.
- The `catch` also clears `trackLoading`, as the other load paths do.
- The `playOpId` guard is unchanged: a superseded `removeFromQueue()` still writes nothing.

A second bug in the same function: the queue view has a remove control on every row, the current one too. A removal of the only track (or of the last tracks with the current one) while it played loaded nothing and paused nothing. The state stayed `'playing'`, the mini player hid (it needs a current track), and the audio kept playing with no control in the app. A small helper, `pauseForEmptyQueue()`, now ends the in-flight loads and pauses the native player before the empty-queue write, and the state becomes `'paused'`. If a newer load starts during that pause, the removal writes nothing.

## 2. pendingRestoreLoad after a car takeover

`loadAudioInBackground()` returns on `hasCarReplacedQueue()` before its `try` (`services/player/utils/restoreSession.ts:242`), so the `finally` never calls `settle()` and `pendingRestoreLoad()` never resolves. The widget's `loadAndPlayCurrent()` awaits it (`services/widgets/handleWidgetCommand.ts:112`). So after a car cold start (the car bridge calls `markCarReplacedQueue()`), a widget Play that must load the track hangs until the app restarts.

Fix: the car check moves inside the `try`, next to the `playOpId` check. The `finally` then always settles the load. Separate commit; 3 lines.

## Tests

- New `services/player/store/__tests__/playerStore.removeFromQueue.test.ts`, 11 tests. 7 fail on `develop`: the skip-then-remove race (both orders), a failed reload during a skip, the paused case (`'ready'`, no `play()`), and the three empty-queue cases. The 4 safety tests pass on both. No `as unknown as` casts (`jest.mocked()` and a typed `Track`).
- `services/player/utils/__tests__/restoreSession.loadRace.test.ts`: a `sessionGate` mock and one new case (a car takes the queue before the load runs). It fails on `develop` and passes here.

## Verification

- `npx tsc --noEmit` (with `NODE_OPTIONS=--max-old-space-size=8192`): no errors
- Jest, the two suites above plus the widget suites around `loadAndPlayCurrent()` (`handleWidgetCommand`, `defaultDeps`, `contentRouting`): 48 of 48 pass. I did not run the full suite on this branch.
- `prettier --check` (3.8.1, the lockfile version): clean on all four files. ESLint: no errors; `playerStore.ts` has the same 12 warnings before and after; the new test case adds one `no-void` warning, the same pattern as the existing test above it.
- Not run on a device, and no Bayaan build was made. A downstream fork that carries this store ships the same `removeFromQueue()` change, but I have no device run of this repro to cite.

Not in this PR: a supersede check in the `catch` paths (your optional nit on #315). No `catch` in the store checks it today, so it fits better as one small change across all of them.

## Checklist

- [x] Ran prettier on all changed files
- [x] Ran `npx tsc --noEmit`: no new type errors
- [x] Branch targets `develop`
- [x] No `console.log` debug statements left in
- [x] AI assistance used: yes, the AI-written blocks are marked with `// @ai`

🤖 Generated with [Claude Code](https://claude.com/claude-code)
