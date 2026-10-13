# Upstream PR draft A: removeFromQueue settles the loading state

**Status:** a draft only. Nothing is pushed or posted. Omar reads it first.

| Item | Value |
|---|---|
| Target | `thebayaan/Bayaan`, base `develop` at `6dd37983` |
| Local branch | `upstream-draft/s45-237` at `289594cb` (1 commit off `upstream/develop`) |
| Built from (Qariah) | `ef9c53ff`, and the `removeFromQueue()` part of `8c13a7a2` |
| Leak check | `bash scripts/rfc-leak-check.sh <worktree> upstream/develop <PR text>` on this branch: `CLEAN` (exit 0) |
| TypeScript | `NODE_OPTIONS=--max-old-space-size=8192 npx tsc --noEmit`: exit 0 |
| Jest | the new file: 11 of 11 pass, and 7 of them fail on `develop`. Full suite: 193 suites and 2,367 tests pass, 14 suites skipped. |
| Prettier / ESLint | prettier 3.8.1 (the upstream lockfile version): clean on each changed file. ESLint: `playerStore.ts` has 12 warnings before and after. The test file has 0. |
| Device | Not run. |

## Before you push

1. Rename the branch to an upstream prefix: `fix/remove-from-queue-loading-state`. Upstream's `CONTRIBUTING.md` requires a `fix/` prefix. The current name holds a sprint label and a TECH_DEBT id, and upstream keeps the branch name in its merge commit.
2. Open this PR first. Then replace each `#TBD-A` in draft B (`235-clear-cache.md`) and in the #315 reply (`315-reply.md`) with its number.
3. Run the leak check again on the renamed branch with the PR text, and push only when it exits 0 (`CONTRIBUTING-QARIAH.md`, "Upstreaming workflow").

## What did not port, and why

- The `updateQueue()` empty-list guard from `8c13a7a2` did not port. It is not part of the `removeFromQueue()` fix, and the callers already check for an empty list. Qariah keeps it as a local divergence. Its test (`updateQueue([])` while audio plays) did not port.
- The mocks for `diagBreadcrumb` and `playbackHealth` did not port. Upstream does not have these modules.
- The `as unknown as` casts in the test did not port. Osman asked for fewer casts on #315. The port uses `jest.mocked()` and a typed `Track`.

## Merge with drafts B and C

The `pauseForEmptyQueue()` helper is byte-identical in drafts A and B, at the same place. `git merge-tree --write-tree` shows a clean merge for A+B, A+C and B+C. A local merge of A, B and C (detached HEAD, not kept) gave `tsc` exit 0 and a full Jest pass: 200 suites, 2,396 tests.

## Diff stat

`git diff --stat=110,75 upstream/develop..upstream-draft/s45-237`

```
 services/player/store/__tests__/playerStore.removeFromQueue.test.ts | 374 ++++++++++++++++++++++++++++++++++
 services/player/store/playerStore.ts                                |  72 ++++++-
 2 files changed, 443 insertions(+), 3 deletions(-)
```

## PR title

```
fix(player): removeFromQueue settles the loading state it supersedes
```

## PR body

Paste everything below the line. It is the exact text that passed the leak check.

---

## What does this PR do?

Follow-up to your review on #315. Repro from the review: tap next, then remove the current track from the queue while it still loads. The skip is superseded (`playOpId`) and returns before its trailing `set()`, and `removeFromQueue()` never cleared the flags itself:

- `trackLoading` stayed `true`, so the controls in `Controls.tsx` (and the tablet controls) stayed dead.
- `playback.state` stayed `'loading'`, and `ExpoAudioProvider` skips its status sync in that state, so nothing corrected it.
- The autoplay check read only `'playing'`, so the replacement track loaded paused.

Fix in `removeFromQueue()`, as you suggested (the winning op clears all loading flags):

- The autoplay intent comes from the state before the reload: `'playing'` or `'loading'`. Only the autoplaying loads write `'loading'`.
- After a reload, the trailing `set()` writes `trackLoading: false` and `playback.state` `'playing'` (autoplay) or `'ready'`, position 0. When no reload ran (another track was removed), it leaves both to the op that owns them.
- The `catch` also clears `trackLoading`, as the other load paths do.
- The `playOpId` guard is unchanged: a superseded `removeFromQueue()` still writes nothing.

A second bug in the same function: the queue view has a remove control on every row, the current one too. A removal of the only track (or of the last tracks with the current one) while it played loaded nothing and paused nothing. The state stayed `'playing'`, the mini-player hid (`FloatingPlayer` and the iOS `MiniPlayer` accessory both need a current track), and the audio kept playing with no control in the app. A small helper, `pauseForEmptyQueue()`, now ends the in-flight loads and pauses the native player before the empty-queue write, and the state becomes `'paused'`. If a newer load starts during that pause, the removal writes nothing.

## Type of change

- Bug fix

## Testing

New `services/player/store/__tests__/playerStore.removeFromQueue.test.ts`, 11 tests. 7 fail on `develop`: the skip-then-remove race (both orders), a failed reload during a skip, the paused case (`'ready'`, no `play()`), and the three empty-queue cases. The 4 safety tests pass on both. The file has no `as unknown as` casts (`jest.mocked()` and a typed `Track`).

- `npx tsc --noEmit` (with `NODE_OPTIONS=--max-old-space-size=8192`, as in `lint.yml`): no errors
- Full Jest suite: 193 suites and 2,367 tests pass (14 suites skipped, as on `develop`)
- `prettier --check` (3.8.1, the lockfile version) clean on both files; ESLint: no new warnings
- Not run on a device yet

Not in this PR: a supersede check in the `catch` paths (your optional nit on #315). No `catch` in the store checks it today, so it fits better as one small change across all of them.

## Checklist

- [x] Ran prettier on all changed files
- [x] Ran `npx tsc --noEmit`: no new type errors
- [x] Branch targets `develop`
- [x] No `console.log` debug statements left in
- [x] AI assistance used: yes, the AI-written blocks are marked with `// @ai`
