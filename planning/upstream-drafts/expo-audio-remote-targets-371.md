# Drafts for expo and Bayaan: iOS remote command targets stay after a clear (TECH_DEBT #371)

**Status:** drafts only. Nothing is posted. The owner decides if and when each text goes out.

**Where the Qariah fix is:** branch `qariah/3718-ios-fixes`, the `ios/MediaController.swift` section of
`patches/expo-audio+57.0.5.patch`, the guard test `patches/__tests__/expo-audio-remote-command-targets.test.ts`,
and a section in `patches/README.md`.

## What the check found (read this first)

expo already fixed the defect on its `main` branch, so a new expo issue or PR would be a duplicate.
Checked on 2026-10-26 with `gh` (read-only) on `expo/expo`:

| Where | `removeRemoteCommandTargets()` (targets kept by token) |
|---|---|
| `sdk-57` branch, expo-audio 57.0.5 (the `sdk-57` npm tag; Qariah and Bayaan use it) | No. `enableRemoteCommands()` adds block targets; `disableRemoteCommands()` calls `removeTarget(self)` |
| expo/expo#46020 "[audio] Support lockscreen controls with playlists." (merged 2026-06-26) | Yes. It added the token list as part of the playlist work |
| `sdk-58` branch, expo-audio 58.0.10 (npm `latest`) | Yes |

The Qariah hunk does the same as #46020 for these lines, and nothing else: it keeps each target that
`enableRemoteCommands()` adds, removes the old set before it adds a new one, and removes all of them in
`disableRemoteCommands()`.

**Recommendation.**
1. expo: nothing to post. Optional: the short backport request below, if you want SDK 57 users to get it.
2. Bayaan: the patch file is Bayaan's (`patches/expo-audio+57.0.5.patch`), so offer the hunk to Bayaan. Bayaan
   has the same defect: a player that clears its lock screen entry keeps its handlers, and each activation adds
   one more set.
3. Qariah: remove the hunk (and keep the guard test) when Qariah moves to expo-audio 58 or later. The test then
   still passes.

## Optional comment for expo (backport request on expo/expo#46020)

> Thanks for this. The token list in `MediaController.swift` also fixes an SDK 57 defect: in expo-audio 57.0.5,
> `disableRemoteCommands()` calls `removeTarget(self)`, which does not remove the block targets that
> `enableRemoteCommands()` added. After `clearLockScreenControls()` the app keeps its play/pause/seek handlers,
> and iOS keeps showing it in Control Center as an empty Now Playing card (title gone, app name and play button
> still there). Each `setActiveForLockScreen(true, …)` also adds one more set of handlers.
>
> Would you take a backport of only the target-token part to the `sdk-57` branch? It is about 20 lines in
> `ios/MediaController.swift`. We carry it as a patch-package patch today and checked it on an iPhone 15 Pro
> (iOS 27): after the clear, the card goes away.

## PR or comment for Bayaan (the hunk for `patches/expo-audio+57.0.5.patch`)

> **Problem.** On iOS, when a player clears its lock screen entry (`clearLockScreenControls()`), expo-audio
> 57.0.5 sets `nowPlayingInfo` to nil but leaves the play, pause, seek and skip handlers registered:
> `disableRemoteCommands()` calls `removeTarget(self)`, and the handlers are block targets. iOS then keeps the
> app as the Now Playing app, and Control Center shows an empty card with the app name. Each activation also adds
> one more set of handlers, because `enableRemoteCommands()` never removes the earlier ones.
>
> **Change.** In the `ios/MediaController.swift` section of `patches/expo-audio+57.0.5.patch`: keep each target
> that `enableRemoteCommands()` adds in `remoteCommandTargets`; remove the earlier set first; remove all of them
> in `disableRemoteCommands()`. It is the same approach as expo/expo#46020 (expo-audio 58), so the hunk goes away
> at the SDK 58 upgrade. The next/previous targets of the Bayaan track-controls hunk do not change.
>
> **Testing.** A Jest test reads the installed `MediaController.swift` and fails when `disableRemoteCommands()`
> leaves a block target or `enableRemoteCommands()` throws a token away (it passes for expo-audio 58 too). On a
> physical iPhone 15 Pro (iOS 27, Release build): play a surah, clear the player, and Control Center no longer
> shows the empty card.

## Notes for the owner

- The device result in the two texts above comes from the test iPhone run of 2026-10-26
  (`~/claude/.scratch/3718-fixes/ios/371-fix/`): "Not Playing" after Clear cache, 4 of 4.
