# Boot restore vs. player mount order — plan (Phase 1)

- **Date:** 2026-09-13
- **Branch:** `qariah/boot-restore-player-order` (worktree `.claude/worktrees/boot-restore-order`)
- **Base:** `origin/qariah-main` at `25b3b097` (PR #417 merge)
- **Scope:** plan only. This branch holds no app code change.
- **Line numbers** refer to `25b3b097`.

## 0. Summary

- **Verdict: REAL but LATENT.** The code has no ordering contract between the restore load and `setPlayer`. The failure mode is proven on a device. In normal scheduling, the race did not reproduce on the slowest test device.
- **Natural order, Pixel 3 release, 12 cold starts:** `setPlayer` ran first 12 of 12 times, with a lead of 142-173 ms. The "100 ms" timer really fires at 508-556 ms, because the first render holds the JS thread and the passive effects flush first (section 2.2). A tap played audio from the saved position (section 2.3).
- **Forced order, same build variant, 3 cold starts:** the load threw `Player not set`. The floating player still showed the track. A tap showed **Pause** and played **nothing** (`t=0`, media session state 0). The next tap only toggled back (section 2.4). Nothing recovers it, and the release catch is silent.
- **Upstream:** `restoreSession.ts` is byte-identical to Bayaan `develop`. The same order and the same throw exist there (section 4.0).
- **Recommended fix:** Option A. `ExpoAudioService.loadTrack` waits (bounded, 10 s) for `setPlayer` instead of throwing. It is one already-diverged file plus tests, it needs no change to `restoreSession.ts`, it keeps the `notePlaybackLoad`-first contract from PR #417, and it is an upstream candidate (section 5).
- **Priority: LOW.** It needs Omar's decision because of `TECH_DEBT.md` #207 (section 5.1).

## 1. Is the race real? (code evidence)

### 1.1 Cold-start order

1. `app/_layout.tsx:727` — `prepare()` awaits `expoAudioService.initialize()`.
   This sets the audio mode only. It does not create a player.
2. `app/_layout.tsx:761-784` — the catalog load, then `appInitializer.initialize()`, then the store pre-warm.
3. `app/_layout.tsx:788` — `await restoreSession()`.
   - `restoreSession.ts:63` waits for the `playerStore` hydration (3 s timeout).
   - `restoreSession.ts:184-189` (Phase 1) writes the queue and `state: 'paused'` into the store.
     The mini-player and the floating player render from this data.
   - `restoreSession.ts:201` (also `:93` for a persisted upload and `:126` for an upload in the recent tracks) calls `loadAudioInBackground()`.
   - `restoreSession.ts:210` schedules the load with `setTimeout(..., 100)`.
     `restoreSession()` then returns at once.
4. `app/_layout.tsx:796-797` — `setIsPlayerReady(true)` and `setAppIsReady(true)`, a few microtasks after the timer was scheduled.
5. `app/_layout.tsx:1046` — until those flags are true, `RootLayout` returns `null`. So `ExpoAudioProvider` (`app/_layout.tsx:1073`) mounts only on the render that follows step 4.
   That render mounts the full tree: PostHog, Auth, Stack, tabs and the Listen screen.
6. `ExpoAudioProvider.tsx:182-261` — a passive `useEffect` runs after that commit.
   It does `await expoAudioService.initialize()` (`:186`), which is already done but still yields one microtask.
   Only then does it call `expoAudioService.setPlayer(player)` (`:189`).

The 100 ms timer (step 3) and the passive effect (step 6) have no ordering contract.
The timer wins when the first full-tree render, commit and passive-effect flush take longer than about 100 ms on the JS thread.

### 1.2 What happens when the timer wins

- `ExpoAudioService.ts:129` — `notePlaybackLoad(url)` runs first (PR #417). It records `loadedUrl`.
- `ExpoAudioService.ts:131-135` — `this.player` is `null`, so `loadTrack` throws `Player not set`.
  The throw is **before** the `try`. So `playbackState` stays `'idle'`, `currentUrl` stays `null`, and no listener is told.
- `restoreSession.ts:219-223` — the catch logs only under `__DEV__`. In release the failure is silent.
- Nothing retries. `setPlayer` (`ExpoAudioService.ts:100-103`) only stores the player. It does not load a pending source.
- The store still shows the restored track as `'paused'`. **So the restored track is shown in the mini-player but is not loaded.**

### 1.3 Existing guards and retries

| Place | Guard | Covers this case? |
|---|---|---|
| `restoreSession.ts:21-49` | Hydration wait with a timeout | No. It waits for the store, not the player. |
| `restoreSession.ts:210` | A 100 ms `setTimeout` | No. It is a guess, not a wait. |
| `restoreSession.ts:219-223` | `catch`, dev-only log | No. It swallows the error. |
| `ExpoAudioService.ts:131` | Throws when there is no player | It detects the case but does not recover. |
| `ExpoAudioService.ts:262` (`play`) | Returns early when there is no player | Not relevant at tap time. The player exists by then. |
| `ExpoAudioProvider.tsx:265` | Status effect returns when `!status.isLoaded` | It hides the case. The store is never corrected. |
| `playerStore.ts:92-97,122,143,166` (`playOpId`) | Supersedes an in-flight `loadTrackAtIndex` | No. `restoreSession` does not go through `loadTrackAtIndex`. |
| `TECH_DEBT` #204 wedge re-load | A re-load when no press can reach `play()` | Only on `release/3.2.0-pre-sdk56`. It is not on `qariah-main` (#207). |

### 1.4 What a tap on play does

All the in-app play buttons call `usePlayerStore.getState().play()` (`hooks/usePlayerActions.ts:16`):

- the mini-player, iOS 26+: `components/player/v2/MiniPlayer/index.tsx:36-42`;
- the floating player, Android and iOS < 26: `components/player/v2/FloatingPlayer/index.tsx:60-66`;
- the full player sheet: `components/player/v2/PlayerContent/PlaybackControls/Controls.tsx:32-50`;
- the tablet docked player: `components/tablet/TabletDockedPlayer.tsx`.

`playerStore.play()` (`playerStore.ts:214-240`) does not load anything. It calls `expoAudioService.play()`, then sets `state: 'playing'` with no condition.

| Service state at the tap | `ExpoAudioService.play()` | What the user gets |
|---|---|---|
| A. The restore load ran after `setPlayer` (`currentUrl` set, `'ready'`) | `player.play()` on the loaded source | Audio from the saved position. Correct. |
| B. The restore load threw (`player` set now, `currentUrl` null, `'idle'`) | `notePlaybackPlayRequested` starts an attempt. `player.play()` runs on the `useAudioPlayer(null)` player, which has **no source**. | No audio. The store says `'playing'`, so the button shows **Pause**. The provider status effect never fires (no `isLoaded`), so nothing corrects it. A second tap pauses. After 6 s in the foreground, `playback_health_no_audio` fires with `player_state: 'idle'` (`playbackHealth.ts:30-31` already names this case). |
| C. A tap before `setPlayer` (not reachable) | Early return at `:262` | The UI cannot render before the provider mounts, so this row is theoretical. **⛔ CORRECTED (third review of PR #422, 2026-09-13):** this row is reachable. `ExpoAudioProvider` renders with the UI and calls `setPlayer` only after `await initialize()`. A tap in that window returned at once, and the store wrote `playing`: Pause with no audio. `play()` now waits for the player (branch `qariah/early-play-waits-for-player`). |

In state B the user recovers only through an action that goes through `loadTrackAtIndex`: a tap on a surah or a reciter (`updateQueue`), skip next, or skip previous.
The lock-screen and notification controls are native to expo-audio (`LockScreenService.ts:5`). They also act on the empty player.
`LockScreenService` activates the lock screen only when a track changes. So after a restore it may show no controls at all.

## 2. Device evidence (RELEASE build, Pixel 3)

### 2.1 Method

- **Build:** `bash scripts/android-archive.sh --prelive` from this worktree at `25b3b097`, plus temporary instrumentation (never committed, now removed). The APK is a release APK, versionCode 1941 (prelive QF), installed with `install -r` over vc1940, so the app data stayed.
- **Device:** Pixel 3 `8BNX1CU9Z`, Android 12. Every command ran inside `scripts/with-device-lock.sh`.
- **Instrumentation:** `console.log` is removed in release builds, so each probe called `globalThis.nativeLoggingHook(msg, 1)`. That hook is bound in release by `JReactInstance.cpp:80` and writes to logcat tag `ReactNativeJS`. The probes were:
  - `restore:schedule-timer` — at `restoreSession.ts:210`;
  - `layout:setAppIsReady` — just before `app/_layout.tsx:796`;
  - `provider:effect-start` and `provider:setPlayer` — `ExpoAudioProvider.tsx:183` and just after `:189`;
  - `restore:timer-fire hasPlayer=<bool>`, `restore:load-ok`, `restore:load-FAIL` — inside the timer;
  - `service:loadTrack-THROW-no-player` — at `ExpoAudioService.ts:131`;
  - `service:play …` and `service:play+4s playing=… t=…` — at `ExpoAudioService.ts:261`.
- **Session:** a scratch Maestro flow (no `clearState`) opened a reciter, played "Ad-Dukhan" (Abeeer Alhomaidi) for about 15 s, and paused. After that, the Listen tab showed "Continue Listening" and the floating player showed the track.
- **Cold start:** `am force-stop`, then `logcat -c`, then `am start -W`, then a 9-10 s wait, then a read of the probes.
- **Tap:** `adb shell input tap 829 1771`, which is the floating player's play button in device pixels. After it: a 7 s wait, a screencap, and `dumpsys media_session`.

### 2.2 Natural order — 12 cold starts with a restorable session

All times are in ms. The zero point is `layout:setAppIsReady`, which comes within 1 ms of `restore:schedule-timer`.

| Run | `setPlayer` | Timer fire | Timer fire − `setPlayer` | `hasPlayer` at fire | Load result (ms after fire) | `am start -W` TotalTime |
|---|---|---|---|---|---|---|
| 1 | 380 | 527 | +147 | true | ok (934) | 4110 |
| 2 | 393 | 556 | +163 | true | ok (874) | 4017 |
| 3 | 359 | 530 | +171 | true | ok (891) | 4021 |
| 4 | 359 | 510 | +151 | true | ok (886) | 3927 |
| 5 | 357 | 520 | +163 | true | ok (881) | 3971 |
| 6 | 354 | 527 | +173 | true | ok (881) | 4007 |
| 7 | 366 | 508 | +142 | true | ok (891) | 3947 |
| 8 | 361 | 518 | +157 | true | ok (874) | 4067 |
| 9 | 350 | 523 | +173 | true | ok (873) | 3972 |
| 10 | 369 | 513 | +144 | true | ok (924) | 3964 |
| tap-1 | 362 | 518 | +156 | true | ok (887) | — |
| tap-2 | 352 | 513 | +161 | true | ok (918) | — |

Also, one cold start with **no** session (the first launch after install) gave `setPlayer` at +462 ms.

**Result: `setPlayer` ran first in 12 of 12 starts, with a margin of 142-173 ms. The `Player not set` throw never happened.**

The "100 ms" timer never fires at 100 ms. It fires at 508-556 ms. The timer is armed a few microtasks before `setAppIsReady`. Then the first full-tree render takes the JS thread for about 300 ms, and React flushes the passive effects, including `setPlayer`, **before** the JS thread returns to the timer queue. On this device the order is safe because of that scheduling, not because of a contract. Nothing in the code states or tests it.

### 2.3 Tap on play in the natural order (state A)

| Run | `service:play` log | 4 s later | `media_session` |
|---|---|---|---|
| tap-1 | `hasPlayer=true currentUrl=set state=ready isLoaded=true` | `playing=true t=11.768` | `state=3` (playing), position 7872 |
| tap-2 | `hasPlayer=true currentUrl=set state=ready isLoaded=true` | `playing=true t=18.164` | `state=3` (playing), position 14265 |

Audio started from the saved position both times. The screencaps showed the Pause icon.

### 2.4 Forced order — what state B does on the device

The natural order never lost. To see what a user gets when it does, a second temporary build made `loadAudioInBackground` run the load at once, with no timer, so it ran before `setAppIsReady`. Nothing else changed. The build was the same release variant, the same device and the same session. There were 3 cold starts.

| Run | Probe order | Tap 1 → `service:play` | 4 s later | `media_session` | Screen |
|---|---|---|---|---|---|
| F1 | `FORCED-run hasPlayer=false` → `loadTrack-THROW-no-player` → `load-FAIL Player not set` → `setAppIsReady` → `setPlayer` (+414) | `hasPlayer=true currentUrl=null state=idle isLoaded=false` | `playing=false t=0 isLoaded=false` | `state=0`, position 0 | Before: Play. After tap 1: **Pause**, plus the "now playing" bars on the Continue Listening card. **No audio.** After tap 2: Play. |
| F2 | The same, `setPlayer` at +357 | The same | `playing=false t=0` | `state=0` | The same |
| F3 | The same, `setPlayer` at +363 | The same | `playing=false t=0` | `state=0` | The same |

The second tap wrote no `service:play` line. The store said `'playing'`, so the button called `pause()`.
Screencaps: `~/claude/.scratch/boot-restore-order/forcedB-{1,2,3}-{before,after,tap2}.png`. Raw logs: `~/claude/.scratch/boot-restore-order/{order-loop,tapA,forcedB}.txt`.

**This confirms the section 1.4 state B on the device.** When the restore load loses the race:
- the restored track shows in the floating player;
- a tap on play shows Pause and plays nothing;
- the next tap only toggles back.

Nothing recovers until the user starts a track some other way.

### 2.5 What was not measured, and why

- **iOS.** The Release simulator cannot take injected taps in this environment (CLAUDE.md standing rule, 2026-07-03). Simulator scheduling also does not represent a device. iOS runs the same JS and the same React scheduling, so the Android result is the best proxy. The section 6.3 simulator launch can log the order but cannot prove a device margin.
- **Other Android devices.** The Pixel 3 is the only device. A faster device renders faster, but it also flushes the passive effects sooner, so the margin should not shrink in proportion. That is a reasoned claim, not a measurement.
- **Telemetry.** The `playback_health` PostHog flag gates the telemetry, and it starts OFF. So there is no field rate for `no_audio` with `player_state: 'idle'` yet.

## 3. Root cause

**The defect is real, but it is latent. It did not reproduce in normal scheduling on the slowest test device.**

`restoreSession` hands the restore load to a fixed 100 ms `setTimeout` (`restoreSession.ts:210`). That load has a hard dependency on a player that `ExpoAudioProvider` injects (`ExpoAudioProvider.tsx:189`). The provider mounts only after `setAppIsReady(true)` (`app/_layout.tsx:797`, `:1046`). No code, test or comment ties these two together.

Today they come out in the safe order only because of scheduling:
1. The timer is armed a few microtasks before `setAppIsReady`.
2. The first full-tree render then holds the JS thread for about 300 ms.
3. React flushes the passive effects, and with them `setPlayer`, before the JS thread returns to the timer queue.

On a Pixel 3 release build that gave `setPlayer` a lead of 142-173 ms in 12 of 12 cold starts.

If anything makes the timer win, the failure is silent and sticky, as section 2.4 showed:
- `loadTrack` throws before its `try` (`ExpoAudioService.ts:131-135`);
- the catch is dev-only (`restoreSession.ts:220-223`);
- `setPlayer` does not re-load (`:100-103`);
- `playerStore.play()` writes `'playing'` with no condition (`playerStore.ts:224-230`);
- the provider never corrects that, because an empty player sends no `isLoaded` status (`ExpoAudioProvider.tsx:265`).

Things that could make the timer win:
- a yield between the commit and the passive-effect flush, for example a transition or a Suspense boundary above the provider;
- a lighter first screen;
- a provider that mounts lazily;
- an `ErrorBoundary` reset that re-mounts the provider after a restore.

The same code exists on Bayaan `develop`.

## 4. Fix options

### 4.0 Upstream-first check (hard rule 1)

| File | Bayaan-inherited? | State vs. `upstream/develop` (`ffc75664`) | Race upstream? |
|---|---|---|---|
| `services/player/utils/restoreSession.ts` | Yes | **Byte-identical** | Yes. The same 100 ms timer. |
| `app/_layout.tsx` (order) | Yes, heavily diverged | The same order: `await restoreSession()` → `setAppIsReady(true)` → `ExpoAudioProvider` is mounted only after the gate (upstream `:304`, `:313`, `:500`, `:522`) | Yes |
| `services/audio/ExpoAudioProvider.tsx` | Yes | Diverged (+196 lines, telemetry). The mount effect is the same: `await initialize()` then `setPlayer`. | Yes |
| `services/audio/ExpoAudioService.ts` | Yes | Diverged (+100/−35: the event-driven `waitForLoaded`, the playback-health hooks). Upstream `loadTrack` throws the same `Player not set`, and upstream `play()` has the same early return. | Yes |
| `services/player/store/playerStore.ts` `play()` | Yes | `play()` is the same as upstream apart from `diagBreadcrumb` | Yes |

So the bug is Bayaan's too. The fix is an upstream candidate, not a multi-tenant seam. It needs no config and no branding.
No Bayaan PR or issue covers it. A search of `thebayaan/Bayaan` found only #56 (2026-01, "Add missing restoreSession call on app startup", closed), which added the call that races.

### 4.1 Option A — `loadTrack` waits for the player (a ready promise in the service) — **recommended**

- In `ExpoAudioService`, add a private `playerReady` promise and its resolver.
  - `setPlayer(player)` resolves it.
  - `cleanup()` / `reset()` arm a new one.
- In `loadTrack`, keep `notePlaybackLoad(url)` first. Then replace the throw with `const player = await this.waitForPlayer(PLAYER_WAIT_MS)`.
  - Use a bounded wait. Proposal: 10 s. It is longer than any realistic mount on a slow device, and it stops a hang when the provider never mounts (the `setupError` screen).
  - When the wait times out, throw the same `Player not set` error, so the error contract stays.
- **Why it is the root cause:** the defect is that one caller can reach the service before its only dependency is injected. The service owns that dependency, so it should own the wait. Every caller gets the fix: `restoreSession` today, and any future early caller.
- **Cost:** about 20 lines in one file that is already a Qariah divergence (`DIVERGENCE_LEDGER.md:749`, `:815`). No new diverged file. It upstreams cleanly.
- **Playback-health interaction:** `notePlaybackLoad` stays before the wait. So a load that times out still spends the load-then-play mark, and the test at `ExpoAudioService.test.ts:180-189` keeps its intent. On success, the attempt model does not change. The restore load is not a tap, so a later `play()` counts from `play()`. `player_state: 'idle'` on a no-audio event then means "the load timed out waiting for a player" or "no load ran". The comment at `playbackHealth.ts:30-31` needs one sentence of update.
- **`playOpId` interaction:** none for `restoreSession`, because it does not claim an op. `loadTrackAtIndex` already re-checks `opId` after `await loadTrack`. A wait inside `loadTrack` is one more await in the same place, so a `stop()` during the wait still supersedes it.
- **Risk:** a user action that calls `updateQueue` during the wait now waits instead of throwing. It cannot happen in practice, because no UI renders before the provider.
- **Trade-off:** the restore load starts after the mount instead of about 100 ms after the restore. That delay is the time the load already needed and did not have.

### 4.2 Option B — `restoreSession` defers Phase 2 until the player exists

- In `loadAudioInBackground`, replace the fixed 100 ms `setTimeout` with a wait on the player: a small `expoAudioService.onPlayerSet()` subscription, or a poll of `hasPlayer()`.
- **Pro:** it is local to the only known caller.
- **Con:**
  - `restoreSession.ts` is byte-identical to upstream today. This adds a new diverged file.
  - A poll adds a timer loop at boot.
  - A subscription still needs a service change, so it is Option A split across two files.
  - It fixes one caller, not the service contract.

### 4.3 Option C — `play()` re-loads the current track when nothing is loaded

- In `playerStore.play()`, if `expoAudioService.getCurrentUrl()` is not the URL of the current queue track, go through `loadTrackAtIndex(tracks, currentIndex, position, true)`.
- **Pro:** it also recovers from any other "shown but not loaded" state, for example a restore load that failed for a network reason.
- **Con:**
  - It treats the symptom at tap time. The restore still fails silently.
  - It changes the hot play path for every press.
  - It is the same shape as the release-only wedge re-load that the owner decided **not** to port (`TECH_DEBT.md` #207, 2026-09-13).
  - It changes the playback-health attempt model. A load inside `play()` must mark `notePlaybackAutoPlayLoad`, or the attempt counts from the wrong time.
  - It must claim a `playOpId` to stay safe against the #266 stop race.
- **Not recommended** for this bug. Keep it as a separate decision under #207, if the telemetry shows a real rate for other causes.

### 4.4 Option D — mount the player before the restore

- Mount `ExpoAudioProvider` above the `appIsReady` gate, or create the player in the service with `createAudioPlayer`.
- **Con:**
  - It restructures `_layout.tsx`, which is the most diverged file in the fork.
  - It changes the lifetime of the `useAudioPlayer` hook, which `stop()` relies on (`playerStore.ts:277-286`).
  - It adds cold-start work before the splash hides.
- **Not recommended.**

## 5. Recommended fix

### 5.1 Decision needed first

**Option A is recommended, at LOW priority.** Omar decides whether Phase 2 runs now. The reasons:

- The bug did not reproduce in 12 natural cold starts on the slowest test device. Users are probably not hitting it today.
- `TECH_DEBT.md` #207 (owner decision, 2026-09-13) says that `qariah-main` gets report-only playback telemetry and no player behaviour change, "unless that telemetry shows a real no-audio rate". Option A is an ordering fix at the load chokepoint. It is not the stall or auto-recovery work that #207 excludes. It still changes player code, so it needs Omar's yes.
- The fix is small (one file plus tests). It removes a failure that is silent and sticky, and it is an upstream candidate.

Two paths:
1. **Fix now.** Do sections 5.2 to 6. The cost is about 20 lines, the tests and one release gate.
2. **Wait for data.** Turn on the `playback_health` flag for a cohort. Fix when `playback_health_no_audio` with `player_state: 'idle'` shows a non-zero rate on a real device. In the meantime, record the latent defect as a TECH_DEBT row.

### 5.2 Files and functions (Option A)

1. `services/audio/ExpoAudioService.ts`
   - New private fields: `playerWaiters: Array<(p: AudioPlayer) => void>`, and a constant `PLAYER_WAIT_MS = 10000`.
   - `setPlayer(player)`: store the player, then resolve every waiter and clear the list.
   - New private `waitForPlayer(timeoutMs): Promise<AudioPlayer | null>`:
     - it resolves at once when `this.player` is set;
     - otherwise it pushes a waiter and arms a `setTimeout` that resolves `null`;
     - it never rejects, and the timer is always cleared.
   - `loadTrack(url)`: keep `notePlaybackLoad(url)` as the first line. Replace the `if (!this.player) throw` block with:
     `const player = this.player ?? (await this.waitForPlayer(PLAYER_WAIT_MS)); if (!player) throw new Error('[ExpoAudioService] Player not set. Call setPlayer first.');`
     Use `player` or `this.player` below as before. `waitForLoaded` already reads `this.player`.
   - `cleanup()`: leave the waiters in place. A later `setPlayer` still resolves them, and the timeout bounds them. Do not resolve them with `null` from `cleanup()`, because `playerStore.cleanup()` can run during a re-mount.
     **⛔ CORRECTED 2026-09-13 (review of PR #422, finding M1):** this bullet is wrong. No re-mount calls `setPlayer` again. The `ExpoAudioProvider` effect depends on `[player]`, and the `useAudioPlayer` instance never changes. So after Settings → Clear cache (`playerStore.cleanup()` → `expoAudioService.cleanup()`, which set `player = null`), every later load waited 10 s and then failed. Before this PR it failed at once. The fix is at the root: `cleanup()` now keeps the injected player. See section 8.1.
   - Add a comment with `@ai` that names the boot race and this plan file.
2. `services/player/utils/restoreSession.ts`: **no change** in the minimal fix. The file stays byte-identical to upstream.
   Optional hardening, from the section 7 risk "user tap during the wait": after `await expoAudioService.loadTrack(url)`, skip the seek when the current queue track URL is no longer `url`. That adds a divergence to a clean file. Do it only if the Jest case in 5.3 shows the overlap can happen.
3. `services/diagnostics/playbackHealth.ts`: comment only (`:30-31`). `player_state: 'idle'` now means "no load ran, or the load timed out waiting for a player".

### 5.3 Tests

In `services/audio/__tests__/ExpoAudioService.test.ts`, which has the `FakeAudioPlayer` already:

1. **Regression (fails before the fix):** *"loadTrack() called before setPlayer() waits for the player and then loads"*.
   - `service.reset()`, then `const p = service.loadTrack(url)` with no player.
   - Flush the microtasks, then `service.setPlayer(fake)`, then `fake.simulateLoaded(120)`, then `await p`.
   - Expect `fake.replace` to have been called with `{uri: url}`, `getCurrentUrl() === url`, and `getPlaybackState() === 'ready'`.
   - Before the fix, `p` rejects with `Player not set`, so the test fails.
2. **Timeout keeps the error contract:** *"loadTrack() rejects with Player not set when no player arrives within PLAYER_WAIT_MS"*.
   - Use `jest.useFakeTimers()` and `advanceTimersByTime(10000)`.
   - Expect the rejection, and expect `notePlaybackLoad` to have been called first.
   - Change the existing test at `:180-189` into this case, because it asserts an immediate reject today.
3. **No waiting when a player already exists:** `makeService()`, `loadTrack`, then `replace` runs in the same tick. The existing A3/A4 tests already cover this, so it needs only a short assertion.
4. **Boot-order characterization:** a new file, `services/player/utils/__tests__/restoreSession.test.ts`.
   - Mock `dataService`, `recentlyPlayedStore` and `uploadsStore`. Keep the real `ExpoAudioService` with a fake player that `setPlayer` injects 300 ms later (fake timers).
   - Expect the restore load to call `replace` after `setPlayer` and to seek to the saved position.
   - Before the fix it fails, because `replace` is never called. This is the end-to-end regression for the exact bug.
5. **`playOpId` safety:** in `services/player/store/__tests__/playerStore.stopRace.test.ts`, make `loadTrack` a promise that stays pending. `stop()` during it, then resolve it. Expect no `expoAudioService.play()`. The existing tests already cover this, so re-run them unchanged and add a case only if the mock shape changes.

Run order: write tests 1 and 4 first and run them on the unfixed code. Record the failures in the PR body. Then apply the fix and run the full suite.

### 5.4 Upstream

- After the Qariah PR merges, port Option A and tests 1 and 2 to `thebayaan/Bayaan` `develop`. `ExpoAudioService.ts` is diverged, so hand-port only the logical lines onto develop's formatting (standing rule S30/S36).
- The PR body states the proxy caveat, and cites sections 2.2 and 2.4 as the device evidence.

## 6. Verification plan

Run every step in the Phase 2 worktree. Put scratch files in `~/claude/.scratch/boot-restore-order/`.

### 6.1 Static gates

1. `npx tsc --noEmit` — 0 errors.
2. `npx jest` — the full suite passes. Run the new test alone first, and confirm that it fails on the unfixed code (see section 5).
3. `npx eslint <changed files>` — no new warnings above the baseline.
4. `node node_modules/prettier/bin/prettier.cjs --check <changed files>` — clean. Do not use `npx prettier`, because it resolves a hoisted 2.8.8.
5. The branding-conformance grep (the CI workflow command) and `bash scripts/check-url-leaks.sh` — both exit 0. Chain the commit with `&&`.

### 6.2 Android release, Pixel 3 (`8BNX1CU9Z`)

Wrap every device command in `bash scripts/with-device-lock.sh --serial=8BNX1CU9Z -- …`.

1. Keep at least 15 GB free before the build. Purge DerivedData, the android build directories and the gradle cache if needed.
2. `cd <worktree> && bash scripts/android-archive.sh --prelive`.
3. Read the installed versionCode with `dumpsys package com.qariah.app | grep versionCode`. If it is higher than the new build, uninstall first. `adb install -r` of an older versionCode prints `Success` and does not install.
4. Maestro smoke: `maestro test .maestro/flows/smoke/`. All five flows must pass, including `04-mini-player-close.yaml`, which is the #266 stop and next-play check.
5. The cold-start tap repro, before and after the fix, on the same device and the same build variant. Use the section 2 procedure, about 10 cold starts each:
   - Before (code at `25b3b097`): record how many starts give "Pause shown, no audio".
   - After: expect 0.
   - Prove audio with `dumpsys media_session` (state 3 = playing), and with the position moving in two screencaps 4 s apart.
   - Use temporary `nativeLoggingHook` lines for the order, and remove them before the commit.
6. Revert the version-sync edits that `android-archive.sh` makes (`android/app/build.gradle`, `ios/Qariah.xcodeproj/project.pbxproj`, `ios/Qariah/Info.plist`), unless the PR intends them.
7. Delete the worktree's `android/app/build` when done.

### 6.3 iOS Release simulator launch (hard rule 5)

1. In the worktree: `npm ci` (its own `node_modules`, not the symlink, because the shared copy has empty Skia simulator slices). Then `cd ios && LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 pod install`.
2. Build:
   `SENTRY_DISABLE_AUTO_UPLOAD=true SENTRY_ALLOW_FAILURE=true LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 xcodebuild -workspace ios/Qariah.xcworkspace -scheme Qariah -configuration Release -sdk iphonesimulator -derivedDataPath ~/claude/.scratch/boot-restore-order/dd build`
3. `xcrun simctl install booted <app>`, then `xcrun simctl launch booted com.qariah.app`.
4. Take a screenshot after about 10 s. The app must be past the splash with the Listen tab visible.
5. The iOS sim cannot take injected taps here. So check the restore on iOS as a mechanism only: launch twice with a seeded session, and read the `[BRO]` lines from `xcrun simctl spawn booted log stream` if they are temporarily added.
6. Delete the `dd` folder when done.

### 6.4 Documents in the same PR

- `DIVERGENCE_LEDGER.md`: extend the `ExpoAudioService.ts` row (`:749`) with the player-ready wait. Mark it **✅ upstream candidate**. Add a dated note line.
- `TECH_DEBT.md`: add a new row with the next free id (the marker says `#217` today; re-read it). The row says: "Upstream the player-ready wait in `ExpoAudioService.loadTrack` to Bayaan (the boot-restore race exists on `develop`)." Bump the marker.
- `TECH_DEBT.md` #207: add one sentence. This fix is an ordering fix at the load chokepoint, not the stall or auto-recovery work that #207 excludes.
- `services/diagnostics/playbackHealth.ts:30-31`: update the comment on `player_state: 'idle'`.

## 7. Risks and regressions

| Area | Risk with Option A | Check |
|---|---|---|
| Lock-screen and notification resume | Remote play and pause are native to expo-audio. After the fix the restored source is loaded, so a remote Play plays the right track, which is better than today's empty player. A risk only if `LockScreenService.startSync()` (`ExpoAudioProvider.tsx:192`) now races the restore load. It runs after `setPlayer` in the same effect, as before. | Cold start, lock the device, and press Play on the lock screen. Expect audio. |
| Auto-advance | `handleTrackEnd` → `skipToNext` → `loadTrackAtIndex`. The player exists by then, so the wait resolves at once. | Let a short track end. The next track plays. |
| The #266 stop race and `playOpId` | `stop()` during the wait. `restoreSession` has no op id, so a restore load that finishes after `stop()` still `replace()`s the source into a paused player with an empty queue. It does not play. Today the same load (when it wins) behaves the same way. | A new Jest case: `stop()` while `loadTrack` waits → no `play()`. Maestro `04-mini-player-close.yaml`. Optionally, have `restoreSession` skip the load when the queue changed during the wait. |
| Repeat track | `seekTo(0)` + `play()` on a loaded source. There is no load, so no change. | Repeat-one, let the track end, and confirm the replay. |
| Downloads (local `file://` URL) | `loadTrack` takes the same path. A local file loads fast, so the wait is the only delay. | Cold start with a downloaded track as the last session, then tap play. |
| User uploads (`restoreSession.ts:71-94`, `:103-127`) | The same `loadAudioInBackground`, so the same fix. | One cold start with an upload as the last track. |
| A provider that never mounts (`setupError`, `forceReveal` degraded state) | The wait times out after 10 s and throws the same error. `restoreSession` catches it. No hang, because the restore is fire-and-forget after its timer. | A Jest fake-timers case. |
| A user tap during the wait | `updateQueue` → `loadTrackAtIndex` → `loadTrack` waits. Two loads now queue on one player. The later `opId` wins, and the restore load can land after the user's `replace()`. **This is the one real ordering risk.** It cannot happen in practice (no UI before the mount), but the code does not enforce it. | Make the restore load check, after the wait, that the store's current track URL is still its URL. If not, skip. Add a Jest case. |
| Playback-health telemetry | `no_audio` with `player_state: 'idle'` should drop to near zero on fixed builds. A remaining non-zero rate points at a different cause. | Compare the PostHog rate before and after, per build. |
| Cold-start time | None. The load already ran off the critical path. | No TTI change expected. Optional `am start -W` A/B. |

## 8. Phase 2 result (2026-09-13)

Omar approved Option A. Commit `4ea6b899` on this branch holds the fix, the tests and the docs.

### 8.1 What changed from section 5

- `ExpoAudioService.loadTrack` waits for `setPlayer` as planned (`PLAYER_WAIT_MS` = 10 s). The waiters are a `Set` of release functions, and each one clears its own timer.
- The optional `restoreSession` guard is **required**, not optional. With the wait alone, Jest R-b failed: a user pick during the wait got the restore seek (the user track went to 30 s). `isStillRestoreTrack(url)` now runs before the load and after it.
- **Review of PR #422 (SHIP WITH NITS), closed on the same branch:**
  - **M1, root fix:** `cleanup()` keeps the injected player. `ExpoAudioProvider` owns that persistent `useAudioPlayer()` instance and injects it only on mount, so the old `player = null` stopped every later play until a restart. That was already true before this PR, but then a play failed at once. With the wait, it waited 10 s first. Nothing reads a null player after cleanup: `LockScreenService` only clears or activates through `getPlayer()`, and no app code adds state listeners. `reset()` is test-only, and it now sets the player to null and releases the waiters. Test B4: load, cleanup, load → `replace` runs on the same player in the same tick.
  - **L1:** a load generation counter. `loadTrack` increments it, and so does `cleanup()`. A load that waited for the player returns without `replace()` when the counter moved during the wait. The only callers are `loadTrackAtIndex` (stopped by `playOpId`) and `restoreSession` (stopped by its second guard). Tests B5, R-b (the restored URL never reaches `replace`) and S-a2 (no `replace` after `cleanup()`).
  - **L2:** R-a1 and R-a2 are renamed S-a1 and S-a2 (safety tests). `stop()` does not touch the service, so S-a1 still allows the stale `replace` into a paused player with an empty queue. It asserts no `play()`.
  - **L3:** B3 no longer asserts exactly one timer.
  - **L4:** the media-session positions in 8.3 were invalid, and are replaced. See 8.3.
  - **L5:** the 3 s hydration timer in `restoreSession` is cleared when hydration settles first.

### 8.2 Tests first

On the unfixed code (`jest-unfixed.txt`), 5 of 16 failed:
- B1: the load settled at once, so there was no wait.
- B2: the load rejected at once, not after 10 s.
- B3: `getTimerCount()` was 0, not 1.
- T4: `replace` was never called with the restore URL.
- R-b: the user URL was never loaded.

R-a1 and R-a2 passed, because the unfixed load throws instead of waiting.

With the wait but no guard, only R-b failed (`seekTo` was called with 30). With the guard, all 20 passed across the three suites (`ExpoAudioService`, `restoreSession`, `playerStore.stopRace`).

### 8.3 Device, Pixel 3, release vc1953

| Build | Runs | Result |
|---|---|---|
| Forced order WITH the fix (temporary instrumentation, not committed) | 3 cold starts plus a tap | Each run: `FORCED-run hasPlayer=false` → `loadTrack-WAIT-for-player` → `setPlayer` (+420-455 ms) → `wait-ended hasPlayer=true` → `load-ok`. The tap found `currentUrl=set state=ready`. The full player showed Pause, and its elapsed time moved 0:34 → 0:38 between two screencaps (run 1). **⛔ CORRECTED (review L4):** an earlier version also cited "live position 75.6 s → 80.4 s". That number is invalid. The track is 1:09 long, and the script computed `position + now - updated`, which grows with clock time. Do not use it. |
| Forced order WITHOUT the fix (section 2.4, for comparison) | 3 | `Player not set`. The tap showed Pause, `t=0`, media session `state=0`, no audio. |
| Clean build of `4ea6b899` (no instrumentation), natural order | 5 cold starts plus a tap | `state=3` each run. The full player moved 0:29 → 0:36 (run 1) and 0:02 → 0:07 (run 5, after auto-advance to Al-Hashr). |
| Clean build, Maestro `.maestro/flows/smoke/` | 5 flows | 5/5 passed. |

### 8.4 Re-verification after the review fixes (head `27a13a71`, release vc1955)

| Check | Result |
|---|---|
| Clean build, Maestro `.maestro/flows/smoke/` | 5/5 passed (installed vc1955 confirmed with `dumpsys package`). |
| Forced order WITH the fix (temporary instrumentation, not committed), 3 cold starts plus a tap | Each run: `FORCED-run hasPlayer=false` → `loadTrack-WAIT-for-player gen=1` → `setPlayer` (+444-477 ms) → `wait-ended hasPlayer=true gen=1/1` → `load-returned` → the tap found `currentUrl=set state=ready`. The Qariah media session showed `state=3` in both samples. **UI proof:** the full player showed Pause, and the elapsed time moved exactly 4 s between two screencaps: 0:16 → 0:20 (run 1), 0:26 → 0:30 (run 2), 0:37 → 0:41 (run 3). |
| M1: Settings → Storage → Clear cache, then play a track in the same process (clean build) | **Audio at once (root fix works).** A Maestro flow opened Storage by deep link (`qariah://storage`), tapped Clear, confirmed the dialog ("Cache has been cleared."), opened a reciter by deep link, and tapped a surah row. `MainActivity` is `singleTask`, and the app process (pid 27534) started at 17:54:01, before the cache clear at 17:54:17–23. So the same process played, with no relaunch. **⛔ Evidence note (second review, L2):** the pid and its start time came from a live `adb shell ps` check that was not saved to a file. Section 8.5 holds a re-run with the pid and timestamps saved. The Qariah media session showed `state=3` at the first poll after the tap step ended (the tap ran 17:54:25–30), so audio started within about 5 s of the tap. The full player showed Pause, and the elapsed time moved 0:06 → 0:10 between two screencaps 4 s apart. Before the fix, each play after Clear cache waited 10 s and then failed. **This last sentence is code reasoning plus Jest B4, not a device result:** no device run used the pre-fix M1 build. Two earlier attempts through tab-bar taps went to the wrong screen and are not evidence. |
| iOS Release simulator (`27a13a71`) | `** BUILD SUCCEEDED **`. Launched past splash to onboarding at 20 s and 30 s. |

### 8.5 Second review of PR #422 (SHIP WITH NITS, three Lows), head `ec26f576`

**L1.** `TECH_DEBT.md` #218 now lists the four parts that an upstream port must take together:
1. the wait;
2. `cleanup()` keeps the player;
3. the load generation;
4. the restore guard.

It also lists the full test list. Without part 2, a port would make Bayaan wait 10 s and then fail after Clear cache.

**L2.** Section 8.4 marks the pid claim as a live check that was not saved, and marks "each play waited 10 s and failed" as code reasoning plus Jest B4. The saved re-run is below.

**L3, same-URL case.** When the user picks the **same** surah as the restore, a URL-only guard stays true. Two orders showed the defect:
- **User first** (before the restore timer): the user's load was the older generation. It returned without `replace()`, and `play()` ran on the empty player. The restore then loaded the source, wrote `ready` over `playing`, and seeked to the restored position.
- **Restore first:** the stale restore load returned, and the restore then seeked the user's track.

**The fix:**
- `restoreSession.restoreStillOwnsPlayer(url, generation)` also requires that `ExpoAudioService.getLoadGeneration()` has not moved since the restore scheduled its load. It checks before the load (the scheduled generation) and after it (the scheduled generation + 1).
- `loadTrack` writes no state when a newer load or `cleanup()` superseded it during its load.
- A finished load never writes `ready` over `playing`.

**Why the generation, and not `playback.state !== 'paused'`:** the provider maps a status with `isBuffering` to `buffering`. That can happen during a normal restore load, and a state check would then skip a real resume. A `play()` tap on the restored track during its load starts no load, so the generation stays the same and the resume seek still runs. Test B6 keeps the service state `playing` in that case.

**Test-first:** R-c1, R-c2, B6 and B7 fail against `ede0b58d` (`jest-l3-unfixed.txt`) and pass on `ec26f576`.

**Gates on `ec26f576`:**
- tsc: exit 0.
- Full Jest: 38 suites, 391 tests.
- eslint: no new errors.
- prettier, url-leaks and branding: clean.
- `--detectOpenHandles`: 0 handles in the restore suite. Two older handles exist outside this change: test A4's 5 s `waitForLoaded` timer after a rejected `replace()`, and the Sentry module interval that the stop-race suite loads.

| Device and build check (`ec26f576`) | Result |
|---|---|
| Android release build | vc1957 (`ec26f576`) built. It was installed over vc1955, and `dumpsys package` confirmed vc1957. |
| Maestro smoke, clean build | **5/5 passed** (3 m 53 s) on the clean vc1957 |
| Natural cold start plus a tap (UI elapsed time) | Cold start (`am start -W` TotalTime 4948 ms), then a tap on the floating player play button. The media session showed `state=3` in both samples. The full player showed Pause, and the elapsed time moved **0:18 → 0:22** between two screencaps 4 s apart. |
| M1 re-run with saved pid and timestamps (`~/claude/.scratch/boot-restore-order/m1-evidence-ec26f576.txt`) | **Audio at once, same process, proof saved** (`~/claude/.scratch/boot-restore-order/m1-evidence-ec26f576.txt`). vc1957 installed. `pidof com.qariah.app` = **30747** (process start `18:22:44`) at all three saved points: before the cache clear (`18:23:00`), after the cache clear (`18:23:18`, after the "Cache has been cleared." assertion passed) and after the play (`18:23:44`). The surah-row tap step ended at `18:23:36`. The Qariah media session showed `state=3` at the first poll after that. The full player showed Pause, and the elapsed time moved **0:08 → 0:12** between two screencaps 4 s apart. Each Maestro part ran without `launchApp`, and navigation used deep links. |
| iOS Release simulator build and launch | `** BUILD SUCCEEDED **` (own `derivedDataPath`, `SENTRY_DISABLE_AUTO_UPLOAD=true SENTRY_ALLOW_FAILURE=true`). Launched on the iPhone 17 Pro simulator (iOS 26.5) past splash to onboarding at 20 s and 30 s, with one running instance. `ios/Podfile.lock` reverted after the build. Free disk fell to 1.4 GB at the end of this build and went back to 11 GB after DerivedData was deleted. |
