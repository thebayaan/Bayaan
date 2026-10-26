# Draft for Bayaan: a widget play button does nothing when the app is stopped (TECH_DEBT #374)

**Status:** a draft only. Nothing is posted. The owner decides if and when it goes to `thebayaan/Bayaan`.

**Where the Qariah fix is:** branch `qariah/3718-ios-fixes`, file `modules/bayaan-car/ios/BayaanCarSceneBridge.swift`
(one line in `configure()` and one marked block), guard test `modules/bayaan-car/__tests__/widgetCommandColdStart.test.ts`.
`DIVERGENCE_LEDGER.md` has the rows. When Bayaan merges an equivalent fix, take Bayaan's file and drop the
Qariah block.

**Checked against upstream:** `upstream/develop` at `11a074c8` (2026-10-26). `modules/bayaan-car/ios/`,
`plugins/withBayaanCar.js` and `targets/widgets/_shared/PlaybackIntents.swift` are the same as in Qariah, and
`targets/widgets/_shared/WidgetCommandQueue.swift` differs only by Qariah's App Group fallback. No open Bayaan
issue or PR names this defect (searched "widget" on 2026-10-26).

## PR title

`fix(ios): start React when a widget play button launches the app in the background`

## PR body (the text to post)

> **Problem.** On iOS, with the app stopped (swiped away), a tap on a widget play button does nothing: Quick
> Surah, Continue Listening, Recently Played, Pinned Reciter, Spotlight, the Live Activity button and the
> playlist/bedtime buttons. With the app in the background, the same taps play.
>
> **Cause.** The buttons are `AudioPlaybackIntent`s. They run in the app process and only queue a command
> (`WidgetCommandQueue.enqueue`), which JS reads in `drainWidgetCommands()`. With the app stopped, iOS launches
> it in the background to run the intent, and it connects no scene. Since the UIScene change for CarPlay,
> `AppDelegate` no longer starts React Native in `didFinishLaunching`: it hands the start to
> `BayaanCarSceneBridge`, and only `PhoneSceneDelegate`, `CarPlaySceneDelegate` and a background Siri launch
> (`BayaanCarSiri.handle`) call `ensureStarted()`. So JS never runs, and the command expires after 60 s
> (`selectFreshCommands`).
>
> **Change** (`modules/bayaan-car/ios/BayaanCarSceneBridge.swift`, about 35 lines):
> - `configure()`, which the app delegate calls at every launch, adds an observer for
>   `BayaanWidgetCommandQueued`, the notification that `WidgetCommandQueue.enqueue` already posts in the app
>   process.
> - When no React host exists yet, the observer starts React offscreen with `ensureStarted()`, the same path
>   as a CarPlay-first or background Siri launch (offscreen layout and the `RCTTiming` guard included).
> - It also holds a 25 s `beginBackgroundTask`, so that iOS does not suspend the process while JS boots.
>   When the audio plays, the audio background mode keeps the app running. When the user opens the app,
>   `PhoneSceneDelegate` adopts the host window, as after a CarPlay-first launch.
> - When React already runs, the observer does nothing: the JS module's `onCommandQueued` event drains the
>   queue, as today.
>
> The intents and the widget extension do not change. The extension never posts the notification in the app
> process, so it cannot start React.
>
> **Testing.** On a physical iPhone 15 Pro (iOS 27, Release build), with the app stopped: Quick Surah play and
> Continue Listening play each played within 10 s, 3 of 3 times each (the audio started 3.4 to 4.3 s after
> the tap). Before the change, the same tap launched the app, which stayed suspended and played nothing. With
> the app in the background, both still play. When the user opens the app after such a launch, the phone scene
> adopts the React window and the Listen tab shows the playing track. A Jest test reads the Swift sources and checks that `configure()` observes the notification and
> that the bridge, `WidgetCommandQueue.swift` and `BayaanWidgetsModule.swift` use the same name.

## Notes for the owner

- The numbers in "Testing" come from the test iPhone run of 2026-10-26 (`~/claude/.scratch/3718-fixes/ios/374-fix/`).
- One more thing seen in that run, not part of this PR: after a force-quit while audio plays, the Continue
  Listening widget still shows Pause (no snapshot write at a force-quit). A tap then sends "pause" and nothing
  plays; the widget then shows Play, and the next tap plays. Upstream has the same code.
- Alternative shapes for Bayaan, if the maintainer does not want `bayaan-car` to know the widget
  notification: the same observer in the `withBayaanCar` app delegate block, or an app delegate subscriber in
  `bayaan-widgets` that calls the bridge. Both need more files; the bridge is already the one place that
  starts React for a launch with no phone scene.
