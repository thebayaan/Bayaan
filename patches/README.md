# Native tab direction

Expo SDK 57+ / React Native Screens 4.26+ support native tab direction. Bayaan
passes `unstable_nativeProps={{direction: appDirection}}` to `NativeTabs`,
placing Home on the right and the separate Search button on the left in Arabic
while keeping the normal platform design. No Screens patch is required.

The Yoga wrapper remains LTR to preserve the native mini-player accessory's
coordinates; screen and player contents apply the selected app direction.
Language changes persist the native direction. Android relaunches the app
process to apply it; iOS applies it the next time the app is opened. The app
is never reloaded in process (see i18n/language.ts).

When upgrading Router or Screens, verify Arabic and English tab order, Search
placement, tab switching, and regular/minimized mini-player accessories.

# expo-audio lock screen next/previous

`expo-audio+58.0.10.patch` adds opt-in next/previous track commands for a
single `AudioPlayer` to the lock screen (iOS `MPRemoteCommandCenter`, Android
media session `SEEK_TO_NEXT` / `SEEK_TO_PREVIOUS`). Upstream SDK 58 only offers
these for `AudioPlaylist`; the patch plugs into the same `supportsNextTrack` /
`nextTrack()` hooks. A player opts in per activation with
`setActiveForLockScreen(..., {trackControls: {previous, next}})`, updates them
with `setLockScreenTrackControls`, and receives `lockScreenTrackCommand`
events. Players that do not opt in behave as upstream. Adhkar playback is the
only user (`services/audio/LockScreenService.ts`).

On iOS the patch also stops upstream from claiming `nextTrackCommand` /
`previousTrackCommand` for players that did not ask for them. Upstream 58
registers failing targets and disables both commands on every activation,
which would take next/previous away from the CarPlay Now Playing screen
(`modules/bayaan-car/ios/CarNowPlaying.swift`).

On Android the patch also fixes upstream `AudioControlsService` / binding
defects that broke Quran media notifications and adhkar track navigation:
- Detaches (`removeSession`) before releasing a `MediaSession`, assigns unique
  session IDs, and guards async session creation with a generation counter so
  re-activating the same player (e.g. surah changes or car-mode toggles) never
  throws `Session ID should be unique` in `MediaSessionService.addSession`.
- Updates metadata/artwork in place in `setPlayableOptions` when lock screen
  options are unchanged, posts notification updates even when consecutive items
  share the same `artworkUrl`, and falls back to `NotificationManager.notify`
  if `startForeground` is rejected.
- Leaves `SLOT_BACK` / `SLOT_FORWARD` unset in `updateSessionCustomLayout` when
  `TrackControlsPlayer` is active so Media3 keeps native
  `ACTION_SKIP_TO_PREVIOUS` / `ACTION_SKIP_TO_NEXT`, and explicitly removes
  unsupported track commands in `AudioMediaSessionCallback`.
- Adds default values to `AudioLockScreenOptions.showSeekForward`/`showSeekBackward`
  so Kotlin generates a 0-arg constructor (preserving the 10 s seek defaults),
  retries binding from `FAILED` in `LockScreenPlayable`, guards `startService`
  against `BackgroundServiceStartNotAllowedException`, syncs `lockScreenOptions`
  in `setLockScreenTrackControls`, and scopes `unregisterPlayable` to the
  active playable.

Expo ships expo-audio prebuilt (an xcframework on iOS, an AAR in
`local-maven-repo` on Android), which would ignore the patch, so
`package.json` sets `expo.autolinking.buildFromSource: ["expo-audio"]`.
When upgrading expo-audio, regenerate the patch against the new version and
keep that setting.

# react-native-draggable-flatlist drag state

`react-native-draggable-flatlist+4.0.3.patch` fixes three ways a drag left
stale state behind in the iPad queue (`components/player/v2/tablet/QueuePane.tsx`,
the only user):

- A row dropped where it started changes no data, so upstream never reset
  the drag. The next drag of that row started from the old scroll offset and
  landed rows away from the finger. The patch resets after a drop in place.
- A plain scroll of the list wrote its distance into the drag offset. The patch
  only tracks the pan while a row is lifted.
- When the scroll view took a touch from a lifted row, the pan ended without
  `onEnd` or a touch up, so the row stayed lifted and the next swipe dragged
  it. The patch ends the touch on cancel and finalize, which drops the row
  in place.

Metro reads the package's `src` (its `react-native` field), so only `src` is
patched. When upgrading the library, check whether these are fixed upstream
before regenerating the patch.

# @tilawa/core recitation engine

`@tilawa+core+0.4.0.patch` changes the package's `dist` only. What each change is
for is said beside it in the code. Beyond the earlier speed and flag fixes it adds:

- `recitation/search.js`, the page hint and ties: the open page's ayah no longer wins a
  tie between equally good places until 90 heard chars still fit all of them, so an
  opening shared by many ayat waits for the words that tell them apart, as it does with
  no hint. Until then the search marks its result `tentative`, and the engine sends a
  `tentative` event (surah, ayah, word, totalWords) for the place it would have picked.
  The app shows that place only if it is on the open page, with no verdicts. With no
  hint nothing changes.
- `recitation/junction.js`: did the reader say an ayah's last word? Runs in
  correction mode when the session is given `junction`.
- `gapReport` in the engine config: extra sounds heard between two words, reported
  as `gap` on the right word's verdict, for the added-word mark.
- `recitation/melFrames.js` and `session.readMelFrames`: the last 10 s or so of the
  stream's log-mel frames, so a second model needs no second FFT.
- `session.wordFrames`: a word's first and last tracker frames as known now. Both of
  these count on one clock for the whole take. The decoder starts from 0 again when the
  engine goes idle or finishes a surah; these do not.
- `tracer.verdicts`: the last stretch is aligned once a chunk, not on each of the 4 or 5
  calls, with two rows of costs in memory. The verdicts are the same. The gap report runs
  only on the call that reads it.
- `cutAtJump` in the engine config: a forward jump of more than this many places in the
  text starts a new stretch of alignment. Off when left out. It changes verdicts near
  such a jump.
- The structural rules (skipped and look-alike ayahs) at the end of a take: they ran in
  one piece and held the JS thread for 7.5 s on a 111 s take at 2:215 with a voice behind
  (Hermes on a Mac). They now run in slices of about 12 ms with a pause between them, and
  do less: only the look-alike candidates the pick can choose are timed (in each ayah by
  falling margin until one passes, and never one whose best fit anywhere in the take
  already fails), each one's alignment is read from its own ayah on, and the edit-cost
  steps read each char's costs once. The flags are the same. On that take the stop takes
  2 s, no piece over 50 ms, and its peak memory fell from about 800 MB to 290 MB. Hermes
  runs code in a generator's own body slowly, so the step generators only loop over units
  and yield; the work is in plain functions.

With none of `junction`, `gapReport` and `cutAtJump` passed, the engine behaves as it
did before them. Their numbers were tuned on the model's output, so the patch holds none: the
caller passes them from `services/recitation/followerConstants.npl.json`.

To change the patch, make the new `dist` on a copy, then diff it against the
published package in a scratch git repo laid out as `node_modules/@tilawa/core`:
`git diff --cached --no-color --ignore-space-at-eol --no-ext-diff --src-prefix=a/
--dst-prefix=b/`, which is what patch-package writes. Do not reinstall the package
in the repo to do this: its `prepare` script rebuilds it from source that is not
there. Check the result on a clean copy with `patch-package --error-on-fail`.

# @tilawa/core-v1 (Tilawa v5 / 2.5.1) follower

`@tilawa+core-v1+2.5.1.patch` adds one line of code to `dist/engine/tracker.js`.
Like 1.0.0-rc.1 and 2.1.0, 2.5.1 holds off a lock right after a phrase (the isti'adha, a basmala) ends,
by `phraseCut`, an offset into the heard phonemes that only acquisition clears. When the first
lock lands in the same 1 s acquisition cell as the end of such a phrase, the offset stays for
the rest of the take. Every later lock found by search (after a jump, a misfit, or a basmala
into a surah other than the next one) then waits until the search window holds enough phonemes
past the offset, or never happens. `startLocal` now clears it with the rest of the acquisition
state. The first lock is unchanged; after it, a lock waits only while a phrase or a repeat is
in progress. `services/recitation/v1/__tests__/enginePatch.test.ts` replays such a take.

Upstream 2.5.1 still has the same bug. On a later release, check whether it is fixed there
before regenerating the patch. Make it as above, in a scratch git repo laid out as
`node_modules/@tilawa/core-v1`. The native iOS bundled `tilawa-embedded.js` carries the same
one-line `phraseCut = 0;` fix.

# react-native-actions-sheet drag threshold

`react-native-actions-sheet+10.1.2.patch` raises the sheet's drag gesture
from 5 pt to 10 pt of movement (`activeOffsetY` and `failOffsetX`). At 5 pt a
small wobble during a tap on a button or a list row started a sheet drag, and
the drag cancelled the tap. 10 pt is close to the distance a native scroll
view waits for. Scrolling inside a sheet is linked to the drag through
`components/sheets/SheetGestures.tsx`; this patch only changes when the drag
starts. When upgrading the library, re-check that both offsets are still
±5 upstream and regenerate the patch.

# FlashList initial scroll

`@shopify+flash-list+2.3.2.patch` changes one method,
`RecyclerViewManager.applyInitialScrollAdjustment`, in `dist/` (the file Metro
bundles) and in `src/`. FlashList recomputes only the rows up to
`initialScrollIndex` while it still estimates row heights, so the rows after
the target keep their old places and the search for the visible rows can return
rows far from the target. The Mushaf's List view then opened many pages away
from the page asked for. The patch recomputes all the rows.

`patches/__tests__/flash-list-initial-scroll-offset.test.ts` drives the
installed `RecyclerViewManager` and fails without the patch. When FlashList is
upgraded, run it without the patch first, and remove the patch if it passes.

# @shopify/react-native-skia native memory leaks & cache bounds

`@shopify+react-native-skia+2.14.0.patch` fixes native GPU/surface/paragraph
memory leaks that caused Mushaf page turns to grow RSS linearly until OOM on
2 GB Android phones (#482), and adds cache bounds and OS memory-pressure
purging on both Android and iOS:

- **Android `ANativeWindow` / `BufferQueue` leak (`RNSkOpenGLCanvasProvider.cpp`,
  `OpenGLWindowContext.h`, `JniSkiaPictureView.h`)**: `ANativeWindow_fromSurface`
  returns a reference (1) and `OpenGLWindowContext` calls `ANativeWindow_acquire`
  (2), while `~OpenGLWindowContext` releases only once (2→1), permanently leaking
  the native window and its `BufferQueue` on every `<Canvas>` unmount. The patch
  drops the extra local ref after `MakeWindow`, calls `Surface.release()` on the
  transient Java `Surface` wrapper, cleans up the `_jSurfaceTexture` global ref
  on overwrite and destruction, unbinds the EGL window surface back to the 1×1
  pbuffer before `eglDestroySurface`, and calls `surfaceDestroyed()` eagerly in
  `JniSkiaPictureView::unregisterView()` instead of waiting for `FinalizerDaemon`.
- **Cross-platform `JsiSkParagraphBuilder` disposal (`JsiSkParagraphBuilder.h`)**:
  switches `JsiSkParagraphBuilder` to `JsiSkWrappingSharedPtrNativeObject` so JS
  `builder.dispose()` immediately frees the native builder and clears its private
  `FontCollection`, disables the unused per-builder 128-slot `ParagraphCache`,
  shares one immutable `SkUnicode` instance across builders, and reports realistic
  external memory pressure (`64 KB` instead of `256 B`).
- **iOS `CAMetalDrawable` retention (`MetalWindowContext.h/.mm`)**: clears
  `_currentDrawable = nil` after `[commandBuffer commit]` and on `resize`, so
  idle `<Canvas>` views do not pin full-screen IOSurfaces.
- **GPU/glyph cache limits & memory-pressure hooks (`OpenGLContext.h`,
  `JniSkiaManager.h/.cpp`, `SkiaManager.java`, `RNSkiaModule.java`,
  `MetalContext.h/.mm`, `RNSkMetalCanvasProvider.mm`)**: caps Ganesh's
  `GrDirectContext` resource cache (32 MB on <=3 GB Android / 64 MB above; 48 MB /
  96 MB on iOS) and Skia's CPU glyph strike cache (4 MB / 256 strikes), purges
  unlocked scratch GPU resources when a canvas surface tears down, and hooks
  Android `ComponentCallbacks2` (`onTrimMemory`/`onLowMemory`) and iOS
  `UIApplicationDidReceiveMemoryWarningNotification` to purge unlocked GPU and
  Skia caches.

When upgrading `@shopify/react-native-skia`, check which of these have landed
upstream before regenerating the patch in a scratch git repo laid out as
`node_modules/@shopify/react-native-skia`.

# Tilawa 2.5 fbank hook

`@tilawa+core-v1+2.5.1.patch` also lets the app swap the streaming listener's
log-mel fbank. `runtime/fbank.js` gains `setFbankFactory` and `createFbank`,
the listener asks `createFbank()` for its fbank, and the package index exports
`Fbank` and `setFbankFactory`. With no factory set, Tilawa runs exactly as
upstream.

The app sets the factory to the native fbank in `modules/bayaan-fbank` once a
2.1 model loads (`services/recitation/v1/nativeFbank.ts`), after checking that
it gives Tilawa's own frames on a fixed signal. When upgrading Tilawa, port
any change to `runtime/fbank.js` into `LogMelFbank.swift` and `LogMelFbank.kt`;
the check falls back to the JS fbank if they drift.
