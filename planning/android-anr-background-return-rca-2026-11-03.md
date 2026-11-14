# Android ANR: the stall when the app returns from the background (2026-11-03)

## Result

A long listen with the full player open froze the app when the user returned to it. On a Samsung Galaxy A10s after 60 min, the longest frame fell from 5,965 ms to 767–881 ms with this change. This is a lab result. Play vitals must show the effect on real users.

## Field signal

Build 2027, Sentry foreground stall sample: 15 of 23 events came just after a return from the background, 6 came at startup, and 2 were neither. In many return events, audio was playing. The startup group is a different cause. The non-blocking splash addresses it (TECH_DEBT #223).

## Mechanism

1. Android pauses the activity, and Fabric queues each UI change that JS sends.
2. On return, Android runs the whole queue in one Choreographer frame (`FabricUIManager$DispatchUIFrameCallback` → `MountItemDispatcher.dispatchMountItems`).
3. Touch input waits for that frame. A long enough frame can become an ANR.

## What fills the queue

A React probe (16 min in the background, emulator, full player, playing, across track changes) listed the host changes:

| Build | New host views | Host updates (in the top 45 probe entries) |
|---|---|---|
| Position fix only | 1,281 | 996 |
| Position fix + queue fix | 0 | 825 |

- **A track change costs the most.** Each one made the full player mount a new verse list in the background (`QuranView`, keyed on the surah). The emulator profile showed `createViewUnsafe`, `preallocateView`, `ReactTextView.<init>` and `SkiaPictureView.onSurfaceTextureCreated` in the return frame.
- **The position tick costs less.** It updated the controls and the verse highlight.

The first explanation was the position tick alone. It was too strong: the position fix removed only 30% of the stall at 60 min.

## The change

`services/player/store/foregroundPlayerState.ts` holds the position and the queue for the UI while the app is in the background. The store stays live for the car, the widgets and session restore. On return, the UI reads the live values once, so at most one new verse list mounts.

## Results

Samsung Galaxy A10s, Android 11, JS-only lab APK on the native layer of build 3791, telemetry off. Longest frame on return. Each value is one run.

| Scenario | Baseline | Position fix | Position + queue fix |
|---|---|---|---|
| Full player, playing, 20 min | 2,036 ms | 1,739 ms | Not run |
| Full player, playing, 60 min | 5,965 ms | 4,185 ms | 881 ms, 767 ms |
| Mini player, playing, 60 min | 566 ms | 555 ms | Not run |
| Full player, paused, 60 min | 380 ms | Invalid run (the pause tap came before the track loaded) | 465 ms; see "Open points" |

A return after 5 s with the mini player took 406 ms. So about 400 ms does not depend on the time in the background.

The emulator check after a real track end: Al-Mulk ended in the background after 390 s. On return, the header and the verses showed Al-Qalam within 3 s, and the highlight followed the audio.

## Open points

- **One process loss.** In the first paused run of the combined fix, the process was gone after 60 min. The repeat run kept the process. Another session reinstalled the app before its exit record was read, so the cause is unknown.
- **Remaining stall.** 767–881 ms at 60 min, and about 400 ms at any time. ExpoAudioProvider still commits about 2 times a second, and the player buttons still change state in the background. TECH_DEBT #396.
- **Background frames.** The app drew at 60 fps in the background (239–240 frames in 4 s). The cause was react-native-worklets 0.10.1: it never registered its pause listener, so a repeating Reanimated animation kept running. Fixed by `patches/react-native-worklets+0.10.1.patch` on 2026-11-06 (TECH_DEBT #397, resolved).
- **Not tested.** Background playback with the Mushaf screen open, which has a verse tick and page turns. TECH_DEBT #398.
- **Lab limits.** One device and single runs. Sentry drops a `main-thread-stall` over 30 s, so the longest field stalls may be missing.
