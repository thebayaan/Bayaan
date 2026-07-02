# Redmi Note 9 play-path UI freeze — investigation log

> **⚠️ POST-SCRIPT (2026-06-30):** the **H1 `launchOnMain`** fix was later **A/B-proven redundant and REVERTED (PR #227)** — **H3 (the gorhom backdrop gate) is the sole load-bearing fix.** The "Both stacked bugs fixed: H1 + H3" framing in the status block below predates that revert. The event-driven `waitForLoaded` was kept as a strictly-safer pattern, not as the freeze fix. The "pressure/race" theory for the reciter-skeleton (#114) class also did not pan out — see `samsung-hang-hypotheses-2026-06-08.md`'s superseded banner.

**Living document.** Captures every hypothesis tried, what ruled it in/out, the
findings, the fixes, the validation chronology, and the open questions.
Updated 2026-06-19. **STATUS: ✅ RESOLVED — tester CONFIRMED build 1365 cleared the freeze on the real
Redmi Note 9 ("IT WORKED"). Both stacked bugs fixed: H1 (`launchOnMain` keeps the JS thread alive) + H3
(gating the gorhom backdrop frees the touches). The validated build 1365 carried experimental residue +
throwaway diagnostics; the SHIPPING fix is curated clean on branch `fix/redmi-play-freeze-clean` =
ONLY H1 (`ExpoAudioService` event-driven `waitForLoaded` + the `launchOnMain` expo-audio patch) + H3
(`PlayerSheet` backdrop-gate + Body guard) + the Xiaomi `forceDarkAllowed=false` main-thread hardening.
Dropped from the merge: the throwaway heartbeat/root-touch/sheetMode probes, and the ruled-out
experimental changes (reciter-profile progressive mount, QuranView mount-gate, Driver perf tweaks). NEXT:
PR `fix/redmi-play-freeze-clean` → `qariah-main`; upstream `launchOnMain` (expo-audio) + the backdrop-gate
(Bayaan, since `elevation:20`/the sheet came from Bayaan #26); promote to prod once boot-gated.**

**Original root-cause record (kept for the audit trail):** (1) H1 — JS-thread→main `runBlocking` park at `replace()`/`play()`; fixed by the `launchOnMain` expo-audio
patch (build 1359 heartbeat proved JS stays alive through play where 1347/1351 went JS-dead 65 s). Fixing
H1 REVEALED (2) H3 — touch dead while JS alive (heartbeat ticks through play, audio plays, only hardware
BACK works); CONFIRMED an overlay via the tester's UI Inspector (taps resolved to MIUI launcher nodes).
FIRST GUESS (Body `elevation:20` overlay → `pointerEvents:'none'` when `sheetMode !== 'full'`) DID NOT
clear the freeze on build 1362 — because the **gorhom `BottomSheetBackdrop` is a SEPARATE SIBLING VIEW the
Body style never reaches.** ROOT CAUSE (confirmed in gorhom 5.2.8 source + RN/gorhom-expert review): the
backdrop MOUNTS `pointerEvents:'auto'` (full-screen `absoluteFillObject`, opacity-0-but-hit-testable,
wrapped in a Tap `GestureDetector`) and only flips to `'none'` via a `useAnimatedReaction → runOnJS →
setState` chain gated on its internal `animatedIndex` settling to `disappearsOnIndex (-1)`. On the slow
Helio G85 the closed-sheet layout race delays that settle → the backdrop keeps eating EVERY touch while
the sheet is logically hidden. FIX (`06d226f7`): `renderBackdrop` returns `null` unless `sheetMode ===
'full'` — keyed off the LOGICAL `sheetMode` (set SYNCHRONOUSLY in `expandPlayerSheet()` before `expand()`,
so the open path renders the scrim from frame 1 = no regression; the resting-hidden freeze case never
renders the backdrop = immune to SoC speed by construction, no reaction/runOnJS/race). **Expert verdict:
SHIP** (also ruled out `pressBehavior="none"`/`enableTouchThrough` — the reaction defeats both; render-gate
is the only race-immune approach). Body guard kept (belt-and-suspenders, different view). NEXT: tester runs
build 1365 → if the freeze CLEARS, done; if it persists, the ride-along probe (`[QHB] root-touch x,y`
capture-phase logger on the RN root + `sheetMode` log) localizes RN-level vs native-level. **Requires a
PHYSICAL tap** (not the mirror tool — BrowserStack-class injection/screenshot confound, §9). Then revert
the throwaway heartbeat/probe, PR `fix/redmi-play-freeze-real`, upstream `launchOnMain` (expo-audio) + the
backdrop-gate (Bayaan #26 inherited `elevation:20`).**
The freeze is a **play-time JS-thread hard-lock** (open app → play any recitation → all UI dead,
audio keeps playing) caused by **`ExpoAudioService.waitForLoaded` busy-polling the synchronous
`player.isLoaded` getter, which round-trips through `runOnMain`→`runBlocking(mainQueue)` on the JS
thread** (~110 reads at play) — wedging the JS thread behind a saturated main thread on the slow
Redmi. The earlier nav-mount "fix" (`bce6f3c4`) and the QuranView mount-gate are BOTH ruled out (1341
carried them, still froze). **FIX (commit `9e77a3f2`):** `waitForLoaded` is now event-driven — awaits
expo-audio's `playbackStatusUpdate` event (pushed native→JS via the JSI EventEmitter, no
`runOnMain`/`runBlocking`), armed before `replace()`, never reads `isLoaded`; requires an
`isLoaded:false` before accepting `isLoaded:true` (event-driven port of the old anti-stale Phase-1)
with a 500 ms grace fall-through. Expert review (SHIP-WITH-CHANGES) caught + fixed the stale-true
race. tsc clean. **Pixel-3 functional smoke-test PASS** (release 1351): boots → Shuffle loads + plays
audio in ~870 ms (event-driven `waitForLoaded` resolves, no 5 s timeout stall) → mini-player renders →
pause control responds (`state:paused`) → no ANR/crash. (Pixel 3 never froze regardless — fast CPU;
this only rules out a normal-playback regression.) **Validation = the tester plays a recitation on
build 1351 on the Redmi and the UI stays responsive** (the only true proof; App Automate masks this —
§9). APK: `~/qariah-releases/qariah-redmi-FREEZE-FIX-1351.apk` (md5 `2605adcd…`). See §0.

**2026-06-19 07:03 — tester re-froze, but on the WRONG (pre-fix) build.** The tester ran
`qariah-redmi-FIX+DIAG-f8fa9f50.apk` (**build 1347** — QuranView mount-gate only, the suspect I
RULED OUT; does NOT contain the `waitForLoaded` audio fix, which is only in **1351**). So the freeze
is fully expected and does NOT test the fix. Confirmations from this round:
- **Sentry has 0 events for build 1347** (queried `dist:1347`, 6h). This is the predicted structural
  truth: a pure JS-thread hard-lock can't self-report — `captureAndFlush` (diagnostic-js-stall) and
  the native-watchdog listener are both dispatched ON the JS thread, and on-error replay needs an
  error event; the tester force-restarted before any OS ANR. So the diagnostic build's value for THIS
  bug is near-zero — there's nothing to flush.
- `diagBreadcrumb` only adds a **Sentry** breadcrumb (no logcat line), so the `play:*` breadcrumbs are
  NOT in the f8fa9f50 logcat. But the logcat IS the cleanest single-capture field corroboration of the
  mechanism on the **actual tester device** (Redmi Note 9, `M2003J15SC`/`merlinnfc`, MediaTek/MTK OMX
  codec, Android 10/API 29). PID 30457 timeline at the play tap:
  - `10:01:53.364–.375` — `ReactNativeJS: Using remote URL for Chaimae Zaroual - Surah 1, 4, 12…`
    (the `updateQueue` run) — **this is the LAST ReactNativeJS line in the entire capture.**
  - `10:01:53.443` `MediaController Init` → `10:01:53.79–.96` `AudioCapabilities` + `OMX.MTK.AUDIO.DECODER.MP3`
    (MediaCodec init, expensive on this SoC) → `10:01:54.40` `AudioTrack set`+`setVolume` → **audio starts.**
  - `10:01:54` → end of capture (`10:02:59`, ~65 s later): the app process emits **only**
    `E/memtrack: Couldn't load memtrack module` every ~5 s (a system GC/memory probe) — **zero**
    ReactNativeJS lines, zero touch handling. JS thread is dead; AudioTrack plays on. Textbook the
    busy-poll lock (`waitForLoaded`→`isLoaded`→`runOnMain`→`runBlocking(mainQueue)` on the JS thread,
    blocked behind the main-thread controller-connect + codec-init storm). `f8fa9f50` still has that
    busy-poll; **1351 replaces it with an event listener.** So this capture *confirms the cause and the
    pre-fix state* — it does not (and structurally cannot) test the fix.
- **Action: the tester must run build 1351** (the `waitForLoaded` fix), not f8fa9f50. 1351 is a clean
  RELEASE build (no diagnostics needed — see the structural point above; if 1351 still froze we'd cut
  a diagnostic build, but the cause is proven so release is the right validation artifact).

**2026-06-19 07:16 — tester froze a THIRD time, again on f8fa9f50/1347.** Identical capture
(`M2003J15SC`, last `ReactNativeJS` = the Chaimae queue burst at `10:15:45.009`, then
MediaController→OMX.MTK.MP3→AudioTrack, then no JS for the rest of the log). The loop's root cause is
a **naming mistake of mine**: the pre-fix diagnostic APK was named `qariah-redmi-FIX+DIAG-f8fa9f50.apk`
("FIX" = the old mount-gate fix, NOT the `waitForLoaded` fix), so the tester keeps re-installing it.
**Quarantined** all three 1347-era APKs in `~/qariah-releases/` (renamed
`PREFIX-DO-NOT-INSTALL-build1347-*`). The ONE file to install is
**`qariah-redmi-FREEZE-FIX-1351.apk`** (md5 `2605adcd…`). Discriminator: **Settings → About must read
build 1351** (the frozen one reads 1347). 1351's `index.android.bundle` md5 (`9dcd5b6e…`) differs from
1347's (`67541c32…`) — a confirmed fresh rebundle with the changed audio code; fix verified present in
source commit `f65f9d77`. **Standing learning: never put "FIX" in the filename of a build that predates
the fix it's named for.**

**2026-06-19 07:45 — tester ran the REAL fix (build 1351, confirmed `{"pkg":"com.qariah.app","ver":"1351"}`
in logcat) — and it STILL FROZE, IDENTICALLY.** Last `ReactNativeJS` line = the Chaimae queue burst at
`14:44:55.093`, then `MediaController Init`→`OMX.MTK.AUDIO.DECODER.MP3`→`AudioTrack` (audio starts), then
**zero JS for the rest of the capture.** ⇒ **This invalidates the sole-root-cause claim.** The `isLoaded`
busy-poll in `waitForLoaded` was NOT the dominant blocker — removing it changed nothing observable. The
freeze is dominated by a call present in BOTH builds.

**Re-narrowed mechanism (still solid):** expo-audio's `runOnMain`→`runBlocking(appContext.mainQueue)` blocks
the JS thread for EVERY player `Function`/`Property` invoked from JS (the Qariah patch only fixed the
*same-thread* self-deadlock; the JS-thread→main-thread blocking is untouched). On the play path the
remaining synchronous blocking calls in BOTH builds are **`player.replace()` (`ExpoAudioService.ts:146`)**
and **`player.play()` (`:255`)** — both synchronous `Function`s. An exhaustive Explore-agent trace confirms
there is **NO sustained per-tick player getter** for a no-timestamps reciter: `useAyahTracker` is inactive
(no timestamps), `ExpoAudioProvider` drives steady-state off the pushed `useAudioPlayerStatus` event (not
getters), and the one direct getter at `ExpoAudioProvider.tsx:343` (`player.playbackRate`) is short-circuited
when `storedRate === 1` (default) and only runs on the play→playing transition.

**Two live hypotheses for the PERMANENT freeze:**
- **H1 — `replace()`/`play()` `runBlocking` on the JS thread** doesn't return promptly because the main thread
  stays saturated (codec init + MediaController IPC + MediaSession + status callbacks) → JS pinned.
- **H2 — the `useAudioPlayerStatus` (~500ms) re-render cascade** keeps the JS thread saturated in React
  render work (main thread idle, waiting for JS to commit). This fits **QARIAHV2-19** (OS ANR on a Xiaomi,
  foreground, **idle** main-thread stack) BETTER than H1.

**Fix under RN/expo-expert review (before building):** make the void player `Function`s
(`replace`/`play`/`pause`) **non-blocking** in the patch (post to the main queue, don't `runBlocking`). This
removes the most direct suspect AND acts as the **H1/H2 discriminator** on the next BrowserStack A/B: if the
freeze clears, it was H1; if it persists, pivot to H2 (throttle/decouple the status-driven re-render). The
`waitForLoaded` event-driven fix is KEPT (correct; removes one real blocker) but is NOT sufficient alone.
**No third build ships to the tester until validated on the BrowserStack Redmi via the §7.1 logcat A/B.**

**2026-06-19 — FIX v2 IMPLEMENTED + RN/expo-EXPERT-VALIDATED (verdict: H1).** A deep expert review
(read `SyncFunctionComponent.kt` → JSI `Function`s run inline ON THE JS THREAD; `runBlocking` is the only
thread-hop and it parks JS) confirmed **H1** and explained the permanence: `runBlocking(Dispatchers.Main)`
from the JS thread sets up a **mutual JS/main-thread starvation** — JS parks waiting for the main-thread
continuation while the main thread's media3/MediaSession/Fabric work needs the (parked) JS thread to settle
the frame; on the slow G85 the two latch and never recover (fast devices clear the burst in <16 ms before
it latches). Reconciles all three clues: JS dies exactly at `replace()`; 1351 froze identically (only the
`isLoaded` poll was fixed, not `replace`/`play`); idle-main-thread ANR (QARIAHV2-19) is *predicted* by H1.
**Fix:** `patches/expo-audio+55.0.8.patch` adds a `launchOnMain` helper that posts to `appContext.mainQueue`
(a `CoroutineScope`, `AppContext.kt:92` — the **same idiom expo already uses for `setPlaybackRate`**,
FIFO-ordered, lifecycle-cancelled) and **returns to JS immediately**; `play`/`pause`/`replace` switched from
blocking `runOnMain` → non-blocking `launchOnMain`. Value-returning `Property` getters stay on `runOnMain`
(not on the hot path for a no-timestamps reciter). Ordering preserved (single-threaded main queue); the
event-driven `waitForLoaded` (build 1351) is a **prerequisite** — it already decouples readiness from
`replace()`'s return, so making `replace` async is safe. Patch re-applies clean (`expo-audio@55.0.8 ✔`),
1 file / 76 lines. **Success signal (BrowserStack logcat A/B):** after PLAY, `ReactNativeJS` keeps emitting
>1 s past the first `AudioTrack set`, and a pause/scroll exercise registers (≥2 play-bursts / screen
changes) — vs the current signature of JS going silent at the queue burst. Building release APK → §7.1 A/B
(control = a busy-poll build that froze, e.g. 1351; test = this `launchOnMain` build) before any tester ship.

**2026-06-19 — BrowserStack A/B was INCONCLUSIVE + a tester clue REFRAMES the diagnosis.** Two things:

**(A) BrowserStack can't validate this.** Control 1351 froze on BrowserStack's Redmi (tab-tap 27 s
post-play didn't register; 1 queue-burst; 143-msg backlog) — but the device RECOVERED by ~90 s (a late
An-Nisa tap registered), where the real device stays frozen. And critically: **Appium's `element.click`
hits nodes via the accessibility layer, which BYPASSES a touch-capturing overlay a real finger would hit**
— so App Automate structurally masks an overlay-class freeze (§9). Coordinate taps via `mobile:
clickGesture` throw `UnknownMethodException` on BrowserStack's Appium, so a real-finger-proxy probe wasn't
possible. The fix build 1358 did show a lower peak backlog (51 vs 143 msg), but that's not a verdict.
**BrowserStack is retired for this bug.**

**(B) Tester clue (2026-06-19, omarzarka) — the hardware BACK button WORKS while touch is dead:**
1. **No progress bar exists in the Qariah UI** (so there's no in-app JS-driven element to eyeball for
   JS-liveness).
2. **The system media notification's progress bar DOES advance** with the audio. ⚠️ But that is driven by
   the NATIVE media3 `MediaSession`/ExoPlayer position, NOT by JS — so it only proves native audio is
   alive (already known), it does **NOT** prove the JS thread is alive.
3. **Hardware/nav-bar BACK works:** while frozen, two back presses navigated ReciterProfile → Browse-All-
   Surahs → Listen tab. Logcat `…8_33_26` confirms: `miui.intent.KEYCODE_BACK` at 15:31:54 + 15:31:57
   (~53 s & 56 s after the play burst at 15:31:01), screens changed — with **zero ReactNativeJS** in
   between or after.

**What (B) means — and why it does NOT (yet) pick H1 vs a new H3:**
- **H1 (JS thread blocked):** back can still work because Expo Router uses react-native-screens
  **native-stack** — the hardware back pops the native screen + shows the cached previous screen WITHOUT
  the JS thread. So "back works" is consistent with a blocked JS thread.
- **H3 (touch-capturing overlay, JS ALIVE):** an invisible full-screen view swallows touch events; the
  BACK *key* event bypasses it; audio + notification (native) are unaffected; Appium element-clicks bypass
  it (explaining the BrowserStack masking). Also fully consistent.
- The overlay static-hunt found NO clean device-specific candidate: the player's gorhom sheet is mounted
  whenever a track plays (`zIndex:2000`) but sits at `index={-1}` where gorhom sets the backdrop
  `pointerEvents:none`; if it captured unconditionally, EVERY device would freeze — only the slow Redmi
  does. So H3 would need a *stuck-state* overlay, not the always-mounted sheet.
- Logcat forensics: a transient `InputDispatcher: Window{…MainActivity} has no registered input channel`
  fired 3× at 15:30:47 (~14 s BEFORE play) then normal input dispatch resumed — a pre-play blip, not the
  freeze cause. No ANR in this capture.

**The one bit that resolves H1 vs H3: is the JS thread alive during the freeze?** `babel.config.js` has NO
`transform-remove-console`, so **`console.log` survives in release** (the `ReactNativeJS: Using remote URL`
lines prove it). So a plain `console.log` heartbeat (`setInterval … 1 s`) will show JS-liveness directly in
logcat. **Next: build an INSTRUMENTED `launchOnMain` build** = 1358 tree + (a) a 1 s JS heartbeat
`[QHB] tick`, (b) timestamped `console.log`s around `player.replace()`/`player.play()` (measures whether
those calls block on-device + whether `launchOnMain` made them non-blocking). Ship that ONE build to the
tester. Outcomes:
- heartbeat **keeps ticking** through the freeze → **JS ALIVE → H3 (overlay)**; hunt the stuck overlay.
- heartbeat **stops** at freeze → **JS BLOCKED → H1**; and the replace/play timestamps say whether
  `launchOnMain` fixed the block or a different blocker remains.
- if `launchOnMain` simply **fixes it** (no freeze) → done.

**2026-06-19 12:20 — INSTRUMENTED build 1359 BUILT + verified in-APK; ready for the tester.** Branch
`fix/redmi-play-freeze-real` @ `d3d02b97`, off the 1358 `launchOnMain` tree + a throwaway `[QHB]`
heartbeat (`services/diagnostics/jsHeartbeat.ts` — self-starting 1 s `setInterval`; side-effect import
in `app/_layout.tsx`; `qhbLog` timestamps around `player.replace()`/`player.play()` in
`ExpoAudioService.ts`). Anti-stale verification on the archived APK:
- **`launchOnMain` × 4 in the dex** (`unzip -p … 'classes*.dex' | strings | grep -c launchOnMain`) — the fix is in.
- **`[QHB] heartbeat started` + `replace-start`/`replace-returned`/`play-start`/`waitForLoaded-resolved`
  all present** via raw-byte grep on `assets/index.android.bundle`. NOTE: Hermes packs its string table,
  so plain `strings` mangles these (showed 0); `grep -a` on the raw bundle is the reliable check — they're
  all there. `createBundleReleaseJsAndAssets` ran fresh (not UP-TO-DATE), HEAD = `d3d02b97` ⇒ a genuine
  rebundle carrying the diagnostic code.
- Artifact: `~/qariah-releases/qariah-1359-redmi-FIX+HEARTBEAT.apk` (= `…/qariah-3.1.8-1359-d3d02b97.apk`).
  Tester discriminator: **Settings → About reads 3.1.8 (1359)**.

**Tester steps (one capture settles H1 vs H3):** install 1359 → open app → play any recitation → let the
UI freeze → grab `adb logcat` (filter `QHB|ReactNativeJS`). Read it against:

| logcat signature during the freeze | verdict | next move |
|---|---|---|
| `[QHB] tick` keeps printing (`gap≈1000 ms`) | JS **ALIVE** → **H3 overlay** | hunt the stuck touch-capturing view |
| `[QHB] tick` stops; last line is `play-start` / `replace-start` | JS **BLOCKED** → **H1**, `launchOnMain` didn't clear it | the blocking call is named by the last `qhbLog` |
| `replace-start`→`replace-returned` gap small + ticks continue + **no freeze** | **`launchOnMain` FIXED it** | revert heartbeat → PR + upstream |
| `[QHB] tick` shows one huge `gap=NNNNN ms` then resumes | JS starved that long, then recovered | partial — measure the stall |

This is the decisive single experiment: it ships the candidate fix AND, if the freeze survives, says
exactly whether the JS thread is dead (H1) or alive (H3) — the one bit BrowserStack structurally could
not give us. **Revert `services/diagnostics/jsHeartbeat.ts` + its imports + the `qhbLog` calls before any
merge** (throwaway diagnostic, NOT FOR MERGE).

**2026-06-19 19:59 — DECISIVE capture: build 1359 on the Redmi Note 9 — the JS thread STAYED ALIVE through
play. `launchOnMain` eliminated the hard-lock.** Tester ran 1359 (`[QHB]` heartbeat present = unique to this
build; device `M2003J15SC`/merlin; 19,343-line full logcat). The play burst (`Using remote URL for Chaimae
Zaroual` ×14 at `02:59:17.83` → `MediaController Init [merlin]` at `17.97`) is the EXACT point where JS died
in 1347/1351 (that burst was the last JS line, then 65 s of silence). In 1359:
- `replace-start 02:59:17.901 → replace-returned 02:59:18.343` — **442 ms but it RETURNED** (the old blocking
  `runBlocking` parked the JS thread here permanently). Ticks continued *during* it (tick 26 mid-replace).
- `waitForLoaded-resolved 18.710 → play-start 18.711 → play-returned 18.714` — `play()` **returned in 4 ms**.
- Heartbeat **ticks 26→40 at clean 1000–1020 ms gaps** from 18.574 through 32.697 (last tick, ~1 s before the
  capture ends at 33.660). **No stop, no large gap after play.** (The only 2.2–2.4 s gaps are ticks 1–4 + 19,
  all during cold-boot/nav GC BEFORE play.)
- No ANR, no `no input channel`, no overlay/input signature in the play window. The pre-play "Slow Looper" /
  "Long monitor contention" lines are all system_server / PackageInstaller / MIUI-ads boot noise, other PIDs.

**Verdict: H1 confirmed AND fixed.** The JS-thread→main `runBlocking` park at `replace()`/`play()` was the
freeze; making those `launchOnMain` (post to the main queue, return immediately) keeps the JS event loop
pumping. A `setInterval` firing on the millisecond straight through play is direct proof the JS thread is not
blocked — so touch handlers would run too. **Residual the logcat cannot see: touch-responsiveness** — an H3
overlay would let JS tick while swallowing taps. But the prior freezes were JS-DEAD (not alive-with-overlay),
there's no overlay signature, and the capture ends clean after only ~15 s (a frozen tester would have kept
recording, as in the 65 s captures). So this is very likely a FULL fix — **CLOSE gate = tester confirms the
UI responds on 1359 (pause / hardware-back to a tab / tap another surah / scroll).** On confirmation: revert
the heartbeat diagnostic, open the Qariah PR off `fix/redmi-play-freeze-real`, and upstream the real
`runBlocking`-on-the-JS-thread issue to expo-audio.

**2026-06-19 — H3 CONFIRMED by the tester, then ROOT-CAUSED + FIXED. There were TWO STACKED BUGS.** On build
1359 the UI still did not respond, and the tester ran an on-device **UI Inspector** during the freeze. The
decisive evidence: **tapping where the app's Play button / JUZ list / surah rows visually are, the inspector
selected `com.miui.home.launcher.ScreenView` (MIUI launcher) nodes — NOT Qariah's buttons — "nothing
clickable, the targets don't match the UI."** Combined with the 1359 heartbeat (JS ALIVE), that is textbook
**H3: a touch-capturing overlay** — the app composites on screen, JS runs, audio plays (native), the BACK
*key* works, but the app window isn't receiving touches. So `launchOnMain` was real and necessary (it
un-froze the JS thread) but it merely **un-masked** the second, independent bug.

**H3 root cause (gorhom + Android elevation).** `components/player/v2/PlayerSheet.tsx` is a gorhom
`<BottomSheet snapPoints={['100%']} index={-1} animateOnMount={false} style={{zIndex:2000, elevation:20}}>`
that MOUNTS whenever a track plays (`shouldShow = !loading.stateRestoring && !!currentTrack`). In gorhom
5.2.8 the user `style` prop is applied to **`BottomSheetBody`** (`BottomSheet.tsx:1801`; `BottomSheetBody`
renders `<Animated.View style={[style, …]} collapsable>`), so the `elevation:20` lives on the Body. Only the
INNER `BottomSheetContent` gets `pointerEvents="box-none"` (`BottomSheet.tsx:~1812`); **the elevated Body
does not.** On Android, `elevation` drives *touch* dispatch order, not just z-draw. On the slow Helio G85 the
*closed* sheet's container-height measurement races the mount, so the empty full-screen Body isn't translated
off-screen → it sits over the whole app and, being elevated, swallows every touch. Fast devices settle layout
in <1 frame so it never bites. The `elevation:20` is **inherited from Bayaan #26** (OKKHALIL3), not a Qariah
change → the fix is an upstream candidate.

**H3 fix (one prop, surgical).** `style={[styles.sheet, sheetMode !== 'full' && styles.sheetUntouchable]}`
with `sheetUntouchable: { pointerEvents: 'none' }`. It removes the elevated Body + subtree from RN→Fabric
hit-testing whenever the sheet isn't the full player; keyed off the **logical** `sheetMode` (not gorhom's
racing `animatedIndex`/position) so it neutralizes the *exact* mis-positioned-closed state. The mini-player
that opens the full player is a SEPARATE component (`tabs/_layout`) → tap-to-expand unaffected; pan-to-close
runs only while `sheetMode==='full'` (style not applied). **RN-0.83.2 / gorhom-5.2.8 expert review = VERDICT
correct / minimal / no-regression** — confirmed style-form `pointerEvents` lands on the Body's Fabric
Animated.View, `collapsable` doesn't change it, ancestor `none` dominates the inner `box-none`, and
`onChange`→`sheetMode='full'` fires at open-animation *completion* (so the brief untouchable-during-open
window is harmless: opening is Reanimated-driven, not touch-driven).

**Headline learning — TWO stacked bugs with one symptom.** H1 (JS-thread `runBlocking` hard-lock) and H3
(touch-eating elevated overlay) both present as "audio plays, UI dead," and H1 *masked* H3 — a JS-dead thread
can't tick, so the heartbeat couldn't reveal H3 until H1 was fixed. The instrumented `[QHB]` build is what
separated them (JS-alive + touch-dead = unique H3 signature) and the UI Inspector clinched it. **NEXT: ship
build = launchOnMain + the `pointerEvents` overlay fix + heartbeat → tester confirms the UI now RESPONDS to
touch on play → revert the throwaway heartbeat → PR `fix/redmi-play-freeze-real` → upstream `launchOnMain`
(expo-audio) + the `pointerEvents` guard (Bayaan #26 code).**

**2026-06-19 21:05 — the H3 `pointerEvents` fix (build 1362) DID NOT clear the freeze; pivoting from guess
to measurement (build 1363).** Tester ran `qariah-3.1.8-1362-64675b1a.apk` (= launchOnMain + the
`pointerEvents:'none'`-on-Body overlay fix + heartbeat). Result: **"didn't work"** — JS still alive
(heartbeat ticks through play), touch still dead. So the gorhom `BottomSheetBody` is **not** the layer
eating the touch — or the style-form `pointerEvents` didn't take on that view under Fabric, or the touch
never reaches React at all. Two things from the 1362 logcat reframe the search:
- **Mirror-tool confound (BrowserStack-class, §9).** The tester drives via a UI-Inspect/mirror tool that
  (a) **injects** input — `Asynchronous input event injection succeeded` ×92 in logcat — and (b)
  continuously screenshots the app surface (`SurfaceFlinger: screenshot (com.qariah.app/MainActivity)`
  ~24 fps). Injected events are NOT a physical finger and may not exercise the same dispatch path; the UI
  Inspector hit-targets even resolved to `com.miui.home.launcher.ScreenView` (MIUI launcher) nodes
  ("nothing clickable, targets don't match the UI"). This is the SAME masking class that made App
  Automate lie about the freeze (§9). So the 1362 "no response" is partly untrustworthy as a touch test.
- **Stop guessing the layer; measure the one bit that halves the problem.** I've now chased gorhom (this
  attempt) and toast (ruled out — native `Toast.makeText`, not an RN view). Instead of a third guess,
  build 1363 answers: *do touches even reach React, or are they blocked below it?* — the touch-domain
  analogue of how the heartbeat settled JS-alive vs JS-dead.

**Build 1363 — the localization probe (THROWAWAY diag, NOT FOR MERGE).** APK
`~/qariah-releases/qariah-3.1.8-1363-9d3f1f46.apk` (versionCode 1363, SHA `9d3f1f46`). Contents =
launchOnMain (H1 fix) + the 1362 overlay fix + heartbeat + TWO new probes:
- `app/_layout.tsx`: `onTouchStartCapture` on `GestureHandlerRootView` (the RN root) → logs
  `[QHB] root-touch x,y`. **Capture phase** = fires before anything in the tree could consume the tap, so
  it's purely "did a touch reach the React root," independent of any overlay/handler below it.
- `components/player/v2/PlayerSheet.tsx`: logs `[QHB] sheetMode=<full|hidden>` on change → confirms
  whether the `sheetMode !== 'full'` fix-condition even holds while frozen (if `sheetMode==='full'`, the
  `pointerEvents:'none'` was never applied → that explains 1362 with the gorhom theory still alive).
- Anti-stale verified in-APK: `root-touch` ✓, `sheetMode=` ✓, `[QHB]` ✓, `onTouchStartCapture` ✓ in the
  bundle; `launchOnMain` ×4 in dex.

**Interpretation key (read straight off the next capture):**
| Physical tap during freeze produces… | Meaning | Next move |
|---|---|---|
| `[QHB] root-touch x,y` | touches **REACH** React | RN-level overlay/handler is eating them below the root — hunt the specific Fabric view (check `sheetMode` log: if `full`, the overlay fix never applied → gorhom theory revives; if `hidden`, gorhom Body is exonerated, look elsewhere in the RN tree) |
| nothing (heartbeat keeps ticking, no `root-touch`) | touches **BLOCKED BELOW** React | native/window-level — a native overlay, the app window gone non-touchable, or the native touch dispatcher wedged. **gorhom path closed for good**; different fix class |

**Tester instruction that matters this round: tap with a PHYSICAL finger during the freeze** (a few
buttons), not the mirror tool — injected taps may not reach the window the same way; a physical tap
definitely does. Then grab the logcat.

**2026-06-19 21:30 — ROOT CAUSE FOUND (while 1363 built): the gorhom BACKDROP, not the Body. Fix
expert-validated SHIP → build 1365 (fix + ride-along probe).** Instead of waiting on the probe, I read the
actual gorhom 5.2.8 source for `BottomSheetBackdrop` and `BottomSheet` and found the real touch-eater — a
*sibling* view my Body fix never touched. Evidence (exact lines):
- `BottomSheetBackdrop.tsx:64-65` — `const [pointerEvents, setPointerEvents] = useState(enableTouchThrough ? 'none' : 'auto')`.
  We don't pass `enableTouchThrough` → `DEFAULT_ENABLE_TOUCH_THROUGH = false` → backdrop **mounts touchable**.
- `BottomSheet.tsx:1788` injects `style={StyleSheet.absoluteFillObject}` on the backdrop → it's **full-screen**.
- `BottomSheetBackdrop.tsx:99-109` — opacity interpolates to **0** when closed, but opacity 0 ≠ non-hit-testable.
- `BottomSheetBackdrop.tsx:117-126` — the ONLY thing that sets `pointerEvents:'none'` is
  `useAnimatedReaction(() => animatedIndex.value <= disappearsOnIndex, … runOnJS(handleContainerTouchability))`
  → a UI-thread→JS-thread hop + `setState` re-render. We pass `disappearsOnIndex={-1}`, so it frees touches
  only at **fully-closed (index −1)**. On the slow Helio G85 the closed-sheet container-height layout race
  keeps `animatedIndex` from settling to −1 promptly → the full-screen, opacity-0, **touchable** backdrop
  (wrapped in a Tap `GestureDetector`, `pressBehavior` default `'close'`, `BottomSheetBackdrop.tsx:157-161`)
  sits over the app and **eats every touch**. Fast devices settle within a frame, so it never bites.
- The backdrop is rendered as a **sibling** of the sheet-hosting container (`BottomSheet.tsx:1784` vs `1791`),
  while the Body `pointerEvents:'none'` lands on `BottomSheetBody` (`1801`) — so the Body guard **provably
  cannot reach the backdrop.** That is exactly why build 1362 still froze.

**Fix (`06d226f7`):** `renderBackdrop` returns `null` unless `sheetMode === 'full'`. Keyed off the LOGICAL
`sheetMode`, immune to gorhom's racing internal `animatedIndex`.

**Expert review (senior RN 0.83 / Fabric / gorhom-5.2.8) — VERDICT SHIP.** Key findings:
- Confirmed the hypothesis against the source (quotes above are its citations).
- Corrected my open-path worry: `services/player/sheetRef.ts:expandPlayerSheet()` calls `setSheetMode('full')`
  **synchronously, before** `expand()` (verified at all 4 open call sites: MiniPlayer, FloatingPlayer,
  TabletDockedPlayer, BrowseReciters). So on open, `sheetMode='full'` from frame 1 → backdrop renders the
  scrim normally → **no scrim-pop, no missing-backdrop window, no regression.**
- The freeze case is **resting-hidden**: `sheetMode` is `'hidden'` from mount and never flips → backdrop
  **never renders → nothing eats touches, immune to SoC speed by construction** (no reaction, no `runOnJS`).
- Returning `null` from `backdropComponent` is a safe React idiom in 5.2.8 (gorhom renders `<BackdropComponent/>`;
  null = nothing; the `isMounted`-ref guard prevents setState-after-unmount).
- Close path: scrim removed one frame earlier (instant vs fade) — cosmetic only, and *desirable* on the freeze device.
- Ruled out the alternative (`pressBehavior="none"` + `enableTouchThrough`): `enableTouchThrough` only sets the
  *initial* state and the `useAnimatedReaction` re-enables `'auto'` the instant `animatedIndex` rises;
  `pressBehavior="none"` only drops the Tap wrapper but the bare `pointerEvents:'auto'` View still occludes.
  **Render-gating is the only race-immune approach.** Keep the Body guard too (belt-and-suspenders, different view).

**Build 1365 — `~/qariah-releases/qariah-3.1.8-1365-06d226f7.apk` / `/tmp/qariah-1365-redmi-BACKDROP-FIX.apk`**
(md5 `4b2a7632…`, versionCode 1365, SHA `06d226f7`). Contents: launchOnMain (H1) + Body guard + **backdrop-gate
fix** + heartbeat + the `root-touch`/`sheetMode` ride-along probe. Anti-stale verified in-APK (probes present,
`launchOnMain` ×4 in dex, HEAD clean at the backdrop-fix commit). Why ship the fix WITH the probe rather than
probe-first: the fix is now EVIDENCE-backed (not a guess), and if it somehow still froze the probe localizes
RN-vs-native + the `sheetMode` value in the same round — strictly better than a probe-only round.

**Interpretation of the 1365 capture:**
- **Freeze CLEARS** → backdrop (or Body) was the eater; ship it for real (revert diag, PR, upstream). The
  `sheetMode=hidden` log corroborates the closed-sheet-overlay mechanism.
- **Freeze PERSISTS + `[QHB] root-touch` fires on a physical tap** → touches reach React but a *different* RN
  view eats them (check the `sheetMode` log — if `full`, the full player is up and ITS controls are dead = a
  different bug class; if `hidden`, hunt another closed-sheet sibling).
- **Freeze PERSISTS + no `root-touch`** → blocked BELOW React (native overlay / wedged native dispatcher);
  the entire gorhom path is closed and we pivot to native.

---

## 0. TL;DR / current status

### ⚠️ THE REPRO — authoritative (from the user/tester; DO NOT re-interpret or narrow this)
1. **Open the app.**
2. **Play ANY recitation** — any reciter, any surah. NOT specific to Chaimae, NOT specific to a
   reciter profile. Just play something.
3. **The entire UI freezes:** pause, back, Mushaf, every button and all other UI stop responding —
   **while the AUDIO KEEPS PLAYING.** The user restarts the app rather than wait it out.

Device: slow/low-tier (Xiaomi Redmi Note 9 / Helio G85 / Android 10 / 4 GB). Fast devices
(Pixel 3, Samsung A35) don't noticeably freeze.

### The load-bearing clue: audio keeps playing while ALL UI is dead ⇒ the JS THREAD is blocked
- Audio runs on its own native thread (ExoPlayer/media3) — it keeps going. The **React/JS thread**,
  which runs every button's touch handler, is **stuck on a synchronous operation**, so nothing
  responds. This is a **JS-thread block (hard-lock / multi-second), triggered BY PLAY** — not by
  navigation, not by opening a reciter profile.
- This is the same *class* as the historical "play-recitation → JS-thread hard-lock (Redmi/1314)"
  (old task #35; the build-1318 expo-audio `runBlocking` patch did NOT durably fix it).

### ✅ ROOT CAUSE — CONFIRMED 2026-06-19 from real-device logcat (build 1341, Redmi Note 9 M2003J15SC, Android 10)
The tester captured a logcat of the freeze happening (`/tmp/redmi-1341.log`). It is a clean capture:
- `14:12:17.931` — last-ever `ReactNativeJS` line: building the auto-advance track list
  (`Using remote URL for Chaimae Zaroual — Surah 1,4,12,…,114`).
- `14:12:18.0` — `MediaSessionImpl Release` (old) + `Init` (new) + `MediaController Init` — expo-audio
  tears down & re-creates its media3 session/controller at play. Main thread now binding to the
  MediaSessionService + enumerating MediaCodec/OMX (`AudioCapabilities`, `OMXClient`, `MtkACodec`).
- `14:12:18.6` — last RN-module log (`StatusBarModule`). **The JS thread emits nothing more, ever.**
- `14:12:19.147` — `AudioTrack start(26)` → audio begins on the native ExoPlayer/AudioTrack thread.
- `14:12:19 → 14:13:28` — audio plays ~69 s with **zero JS, zero Skia, zero touch**. Then track #1
  ends and media3 **auto-advances to track #2 *natively*** (no JS) — audio keeps going, UI still dead,
  `GED ged_boost_gpu_freq level 100` looping ~1×/s to end of log. Exactly the user's repro.

**The blocking line: `ExpoAudioService.waitForLoaded` busy-polls the synchronous `this.player.isLoaded`
getter.** `loadTrack` does `await replace(source)` → `await waitForLoaded(5000)`, and `waitForLoaded`
runs two poll loops (Phase 1 ≤500 ms, Phase 2 ≤5000 ms) reading `this.player?.isLoaded` every 50 ms —
up to ~110 reads. In expo-audio's `AudioModule.kt` **every** player property/Function is wrapped in
`runOnMain { … }` (`Property("isLoaded"){ runOnMain { playbackState == STATE_READY } }`, and
`Function("play"/"replace"/…)` likewise). The Qariah `runOnMain` patch (expo/expo#37712) only fixed
the *already-on-the-main-thread* self-deadlock; its **`else` branch still does
`runBlocking(appContext.mainQueue.coroutineContext)`** for calls off the main thread — i.e. **every
read from the JS thread blocks the JS thread until the main thread drains its queue.** On the Redmi's
weak Helio G85 the main thread is saturated at play (MediaController connect + codec init + GPU), so
the ~110 `isLoaded` round-trips (plus the single `replace`/`play` blocks) serialize the JS thread
behind the pegged main thread and wedge it — permanently from the user's view. Audio is unaffected
(separate native thread), and native auto-advance keeps it going. **This is why build 1318/1341 (which
carried the patch) STILL froze: the patch never addressed the JS→main `runBlocking` contention.**

**Suspect (a) — heavy `PlayerContent`/QuranView first-play MOUNT — is RULED OUT:** build 1341 carried
the mount-gate fix and still froze identically; and the logcat shows the JS thread dying inside the
audio-load path (after the track-list build, at the media3 session re-create), not in a render/mount.

### Real-device evidence (Sentry review 2026-06-19 — corrected; see §9 on why App Automate lied)
**Earlier claim that a Redmi `diagnostic-js-stall` carried "play breadcrumbs before the stall" was
WRONG — retracted.** Full sweep of every diagnostic group (`QARIAHV2-1C`/`-J`/`-G`/`-S`/`-V`/`-19`):
- **`diagnostic-js-stall` (QARIAHV2-J, 73 ev):** 66/73 are **background-suspension artifacts** — the
  `overrun_ms` equals the background→foreground gap *exactly* (Redmi/1314 examples: 217706 ms ≈ the
  3m38s the app was backgrounded; 22733 ms ≈ 24 s; 14122 ms ≈ 14 s). The JS `setTimeout` is suspended
  while backgrounded → catches up on resume → reports the gap as a "stall." **No `play:*` breadcrumbs,
  no touch-then-silence.** (The current build's heartbeat now foreground-gates this; the floods are
  older builds 1293/1301/1314 from before that gate.)
- **`main-thread-stall` (QARIAHV2-1C, 17 ev, all build 1345):** **100 % background false positives** —
  every event `in_foreground:false`, idle `Looper.loop→MessageQueue.next→nativePollOnce` stack, zero
  work frames, on idle high-end Samsung/Huawei (zero Xiaomi). The native ANR-WatchDog mis-fires while
  the OS throttles the Looper during doze. **FIXED 2026-06-19** — added a foreground gate to the
  watchdog listener (`AppState.currentState !== 'active'` → drop), mirroring the heartbeat guard.
- **Structural truth:** a true **JS-thread** hard-lock **cannot self-report** via either watchdog —
  `captureAndFlush` and the native event listener are both dispatched *on the JS thread*, so a locked
  JS thread can't execute them until it releases. So the freeze will NEVER appear as a clean
  foreground `diagnostic-js-stall`. The only faithful captures are: (1) the **OS-level ANR** (native,
  independent), (2) **Sentry session replay** (native video).
- **What DOES corroborate the freeze:** the **OS ANR `QARIAHV2-19`** — **Xiaomi `220733SI`
  (Redmi Note 11 family), Android 12, `in_foreground:true`, build 1293.** Its captured main-thread
  stack is the **idle park** (`main→loop→next→nativePollOnce→dispatchVsync`), NOT a `runBlocking` work
  frame. Idle native main thread + app unresponsive to input = **the JS thread is blocked** (touch
  events queue to the native main thread but can't be dispatched to the locked JS thread → ANR). This
  confirms the freeze is **real, foreground, JS-side, on Xiaomi** — but the native unwind can't name
  the JS culprit.
- **Net:** Sentry confirms the *shape* (real foreground JS-thread lock on Xiaomi) but **does not yet
  name the blocking phase.** The FIX+DIAG build (`f8fa9f50`: play-path breadcrumbs + masked replay) is
  the instrument that will — replay records natively regardless of JS state.

### ❌ RETRACTED: the "reciter-profile NAVIGATION-mount" theory was WRONG
An earlier pass (2026-06-18) concluded the freeze was the profile-screen mount (a react-native-screens
`ScreenContainer` layout flood) and shipped a "fix" — progressive `SurahList` mount +
`forceDarkAllowed=false` (build `bce6f3c4`). **The tester confirmed bce6f3c4 STILL FREEZES** (same
repro above). That whole theory was an artifact of **BrowserStack App Automate**, which does not
render/animate like a real device (it logged **zero `Choreographer: Skipped frames`** even on the
known-frozen control), so it surfaced a *nav-time layout-backlog proxy* unrelated to the user's
*play-time JS-thread* freeze. The progressive-mount change is harmless and may be a minor perf win,
but **it is NOT the fix** — do not treat the freeze as solved.
- **Why every fix so far MISSED:** they all targeted re-render/layout, never the play-path JS-thread
  block. RecitersView `recentTracks` churn, `SurahItem` narrowing, the `updateProgress` source fix
  (all blurred-home/profile re-render); then the nav-mount progressive `SurahList` + `forceDarkAllowed`
  (build `bce6f3c4`). The App-Automate "206→4 backlog" A/B that looked like a win measured a nav-time
  proxy App Automate can't tie to the real freeze. **bce6f3c4 still freezes (tester-confirmed).**

### Strong alt-suspect (b): expo-audio `runBlocking` blocks the JS thread on the synchronous `isLoaded` read
The `patches/expo-audio+55.0.8.patch` comment **describes this exact symptom**: *"wedges
playback/audio-focus paths (UI freezes; media3 audio keeps playing on its own thread)."* The 1318
patch only guards the *already-on-main-thread* self-deadlock; its `else` branch still does
`runBlocking(appContext.mainQueue)`, which **blocks the CALLING (JS) thread until the busy main
thread runs the block**. `ExpoAudioService.loadTrack` → `waitForLoaded` **polls the synchronous
`this.player.isLoaded` getter**; if that getter routes through `runOnMain→runBlocking`, each read
blocks the JS thread while the main thread is busy with the play re-render. So the freeze is plausibly
**main thread busy (re-render) + JS thread synchronously waiting on it (isLoaded) = total UI lock,
audio plays on**. This also explains why the old PlayerContent gate ALONE didn't fix it.

### Builds (all on branch `fix/redmi-play-freeze-real`)
- **`bce6f3c4`** — `qariah-redmi-FREEZE-FIX-final-bce6f3c4.apk` (md5 `d280f00c…`). The (wrong) nav-mount
  fixes. **STILL FREEZES per the tester — not the fix.**
- **`qariah-redmi-DIAG2-playpath-88c5dc5a.apk`** (md5 `1d38087d…`) — pure diagnostics (no fix):
  `EXPO_PUBLIC_DIAGNOSTIC_MODE` + play-path breadcrumbs + replay + js-stall heartbeat. Backup —
  reproduces the UNFIXED freeze + pins the phase via breadcrumbs.
- **`qariah-redmi-FIX+DIAG-f8fa9f50.apk`** (md5 `9db1cef2…`) — **PRIMARY tester build.** = the
  PlayerContent/QuranView mount-gate (candidate fix #a) + the play-path diagnostics. No-lose test:
  **no freeze ⇒ #a was it**; **still freezes ⇒ #a ruled out, breadcrumbs name the real phase** (look
  for `play:load-enter`→`play:load-loadTrack-done` gap ⇒ suspect #b expo-audio; or a different
  `play:*` gap). Sentry: `diagnostic-js-stall` event + masked replay video.

### NEXT STEPS (in order)
1. **PIN the exact blocking JS step** (don't fix blind again). Add timestamped breadcrumbs along the
   play path — `handleSurahPress` start → tracks-built → `updateQueue` optimistic-`set()` done →
   `loadTrackAtIndex` done — build a diagnostic APK, tester reproduces (open → play → freeze), and the
   breadcrumb deltas (+ the replay) name the blocking phase. Suspects, ranked:
   - **(a) the `updateQueue` optimistic `set()` synchronous re-render — especially the first-play
     MOUNT of `PlayerContent`/QuranView** (heavy Skia/RN subtree mounts the instant `currentTrack`
     becomes truthy, even with the sheet at `index={-1}`). The old `fix/redmi-play-freeze` branch's
     `{sheetMode!=='full' ? null : …}` gate targeted exactly this — re-evaluate it.
   - **(b) a synchronous JS↔native call in `loadTrackAtIndex`/expo-audio** — re-open the
     `runBlocking` family; the 1318 patch guarded ONE `runOnMain` site, check for others / a different
     blocking bridge call. ("Audio keeps playing" means the media engine is fine, so this would be a
     load/seek call that blocks JS while the *already-playing* track continues — plausible on
     auto-advance queue setup.)
   - **(c) building/serialising the full auto-advance track list** for a large rewaya.
2. **Fix the pinned step** — move the heavy synchronous work off the play tap (gate the `PlayerContent`
   heavy subtree behind `sheetMode==='full'`; make queue/track build incremental/yield; ensure no
   synchronous bridge call blocks the JS thread).
3. **Validate on a REAL device** — the tester, or a diag build's replay/js-stall. **NOT App Automate**
   (it cannot reproduce this freeze; §9). Keep the progressive-mount change only if it's a clean perf
   win; it is not the freeze fix.
- **Branch:** `fix/redmi-play-freeze-real` (`tsc`+eslint clean) — carries the nav-mount fixes that are
  NOT the freeze fix. Do not merge as "the freeze fix."

---

## 1. The symptom (user repro — authoritative, restated by the tester 2026-06-19)

**The general repro (do NOT narrow this to a specific reciter/screen):**
1. **Open the app.**
2. **Play ANY recitation** (any reciter, any surah, from anywhere — e.g. tap a surah, or the
   mini/now-playing controls). It is NOT specific to Chaimae or to a reciter profile.
3. **The whole UI freezes** — pause, back, Mushaf, every button and all other UI become
   unresponsive — **and the audio KEEPS PLAYING.** Effectively-total UI lock for many seconds; the
   user restarts the app rather than wait it out.

- **Key signal:** audio continues (native media thread) while ALL UI is dead (every touch handler is
  JS) ⇒ **the JS thread is hard-locked by a synchronous operation that play kicks off.**
- (The earlier write-up framed this as "Reciters → Chaimae Zaroual → Al-Fatihah" — that was just one
  instance of step 2. The freeze is general to *playing*, not to that reciter or the profile screen.)
- Reproduced on the diagnostic build `1316`, the "clean fix" APK, AND the nav-mount-fix APK
  `bce6f3c4` — i.e. **none** of the shipped attempts fixed it.
- Device-specific: only slow/low-tier (Redmi Note 9 / Helio G85). Pixel 3 / A35 shrug it off.

---

## 2. What it is NOT (ruled out, with evidence)

| Hypothesis | Verdict | Evidence |
|---|---|---|
| Skia render / allocation storm | **NO** | Clean (Replay-off) build's post-play logcat is quiet: ~2 GCs, **0 Skia surfaces, 0 frame-skips** in 40 s. Cost was never Skia (the cards are **react-native-svg**, not Skia). |
| expo-audio `runBlocking` self-deadlock family (the build-1318 fix) | **RE-OPENED (candidate)** | The 1318 patch (`patches/expo-audio+55.0.8.patch`) guarded ONE `runOnMain`/`Looper.myLooper()==getMainLooper()` site and IS in the binary — but the play-time JS hard-lock persists, and "audio keeps playing while JS is dead" fits a synchronous JS↔native bridge call at queue/track setup. Check for OTHER blocking bridge calls in the play path, not just the one guarded site. |
| Memory / OOM / GC thrash | **NO** | `app_memory` ~136 MB / 4 % of device during the freeze. |
| Single long JS-thread block | **YES — THIS (corrected).** | Real-device Sentry shows a **`diagnostic-js-stall`** (JS thread blocked ≥3 s) on the user's Redmi at play. The earlier "heartbeat stayed silent → not a JS block" reading was a **BrowserStack App Automate artifact** (App Automate doesn't run the app like a real device; see §9). On the real device the JS thread IS blocked — that's the freeze. |
| Native main-thread (UI-thread) block / true ANR | **NO (not the cause)** | The native `main-thread-stall` watchdog only ever fired **background false positives** (`in_foreground:false`, stack = idle `MessageQueue.nativePollOnce`); and 22 s of rapid-tapping produced no input-dispatch ANR. The blocked thread is **JS, not the native UI thread** (consistent with: audio + the native UI keep "running", but JS touch handlers never fire). |
| Pure measurement artifact (BrowserStack recording / Appium) | **NO** | Reproduced by the user manually; and `getCurrentActivity` (a system call) returns fast while `page_source` (needs the app) is slow — but the deciding signal is the **logcat burst-count** (after play, tapping a different surah produces **zero** new "Using remote URL" queue-build bursts = input not processed). |
| Sentry-Replay being the cause | **PARTLY a confound, not the cause** | The Replay-ON diagnostic build is heavier (Replay crushes the slow CPU and made `page_source` time out 55–97 s), which confounded early measurements. But the **Replay-OFF** clean build also freezes → Replay is a confound, not the root. |

---

## 3. What it IS (confirmed mechanism)

- **Main-thread message-queue congestion on play.** Representative logcat (pre-fix):
  ```
  Slow Looper main: doFrame is 333ms late because of 172 msg, msg 81 took 307ms
     h=com.facebook.react.bridge.queue.MessageQueueThreadHandler
     c=com.swmansion.rnscreens.ScreenContainer$$ExternalSyntheticLambda0
  ```
  ~172 queued main-thread messages dominated by the **RN bridge + react-native-screens
  `ScreenContainer`** layout callbacks. The slow Helio G85 drains them over tens of seconds →
  input not dispatched → "frozen", while audio plays on its own thread.
- **Why slow-device-only:** fast CPUs drain the backlog in well under a second (an unnoticed
  hitch); the Helio G85 takes tens of seconds.
- We do NOT use react-native-screens directly in app code — the `ScreenContainer` churn comes
  from **expo-router's native-stack/tabs under `freezeOnBlur`** (set on all 5 tab stacks),
  reacting to the global player-state change on play.

---

## 4. The drivers (the multi-driver pile-up)

### Driver 1 — RecitersView re-render on the progress-ticker `recentTracks` churn (DOMINANT) — FIXED
- Chain: `ReciterProfile.handleSurahPress` → `startNewChain(...)` → `recentlyPlayedStore` writes
  `recentTracks`; **and then the playback progress ticker** (`ExpoAudioProvider` →
  `recentlyPlayedStore.updateProgress`) **rewrites `recentTracks` with a fresh array ~every 0.5 s**
  for the whole track (1 %-progress threshold; for a short surah that's sub-second).
- `RecitersView.tsx:482` subscribed to `recentTracks` at the **top level** → every tick re-ran the
  whole heavy Listen tree. While the Listen home is **blurred** under the pushed profile
  (`freezeOnBlur`), re-reconciling its react-native-svg-mesh rows (Browse by Rewaya, Country…)
  floods `ScreenContainer`.
- Amplifier: `handleRewayatPress` / `handlePlaylistPress` were **plain functions** (recreated each
  render) → defeated the "Browse by Rewaya" `Section` memo → that SVG-heavy row fully re-rendered
  each tick.
- **Result of the fix: backlog 172 → 48** (validated on BrowserStack).

### Driver 2 — SurahItem profile rows broad subscription — fix ported, marginal in the count metric
- `components/SurahItem.tsx` (on `qariah-main`) subscribes to `playback.state` + `currentIndex` +
  the **whole `queue.tracks` array** at the top → `updateQueue` swaps the array on play → **every
  row re-renders** (each does react-native-svg `GradientText` + `getSurahMetadataSync`) → a heavy
  ~710 ms render **frame** on the active profile screen.
- Ported the tested **narrow scalar-selector** fix (`isCurrentlyPlaying` / `isCurrentTrack`
  computed inside the selector → only the now-playing row re-renders).
- Backlog moved 48 → 47 in the *count* (didn't visibly help the count; may reduce the frame *time*;
  also: this branch's repro lands in **list** mode = `SurahItem`; **`SurahCard`** has the same
  broad-subscription smell for **card** mode and is NOT yet fixed).

### "Driver" that turned out to be navigation, not play — the Xiaomi `DcfDecoder` image-decode flood
- The logcat shows a flood of `D/DRM/DcfDecoder: decodeDrmImageIfNeeded ... E/...ClassCastException`
  — **Xiaomi/MIUI's DRM image decoder** wraps every image decode in a slow DRM-check that throws +
  falls back. Several reciter images decoded uncached → heavy frames **on Xiaomi specifically**
  (part of why it's device-specific).
- **BUT** a windowed analysis of the both-fixes run (play→+30 s) found this flood is **NOT in the
  play window** — it's at **navigation / image-loading** time (loading the reciter list / profile
  images), a *separate* cost. Still worth fixing (reciter images appear uncached / re-decoded —
  known tech-debt: `ReciterImage` `cachePolicy`), but it is **not the play-freeze residual**.

---

## 5. RN-expert review (key corrections to the diagnosis)

A senior-RN-expert agent reviewed the diagnosis + fix (adversarially). Corrections:
1. **`freezeOnBlur` is NOT the lever / my mechanism was backwards.** A *fully-frozen* screen can't
   commit re-renders (react-freeze parks them); it just **defers** commits (they flush in a batch
   on thaw). There's a `DelayedFreeze` window (one more render via `setTimeout(0)`) where the
   blurred home is still live. Do **not** touch `freezeOnBlur` (inherited upstream perf feature;
   removing it raises memory/re-render cost on a 4 GB device).
2. **The sustained driver is the progress ticker, not the one-shot tap** (~0.5 s `recentTracks`
   rewrites) — undercounted the storm ~50×.
3. **The card cost is react-native-svg, not Skia** (`SurahGradientMesh` = ~9 `RNSVG` views/card +
   auto-sizing `<Text>`; each fires `requestLayout` → the `ScreenContainer` flood).
4. **Unstable handlers** defeat the Rewaya `Section` memo (Fix 2).
5. Recommended **Fix 1** (isolate `recentTracks`) + **Fix 2** (`useCallback` handlers) + **Fix 3**
   (stop the ticker rebuilding `recentTracks`).
   - **Fix 3 DROPPED:** verified the Continue-Listening card reads progress from
     `recentTracks[0].progress` (`RecitersView.tsx:251` passes `progress={item.progress}`), so the
     expert's store-side change would **freeze the progress bar**. (The expert flagged this exact
     case as "keep narrower or drop".) The safe version of Fix 3 would require `RecentReciterCard`
     to read live progress from `progressMap` instead — deferred.

---

## 6. Fixes implemented (branch `fix/redmi-play-freeze-real` off `qariah-main`)

### 6.0 THE ACTUAL FREEZE FIX — progressive reciter-profile mount (commits `bfd50864` + reset follow-ups)
- **Progressive chunked mount** (`components/reciter-profile/components/SurahList/index.tsx`): the
  `inline` list renders a small first batch (`INITIAL_LIST_BATCH=8`) then ramps the rest a chunk
  (`MOUNT_CHUNK=8`) per `requestAnimationFrame` until all rows are mounted. Previously
  `INITIAL_LIST_BATCH=20` then a single `setExpandedList(true)` mounted everything at once. **This is
  the load-bearing fix — validated: profile-mount main-thread backlog 206 → 4 on the BrowserStack
  Redmi.**
- **Ramp-reset on length change** (same file; expert-review follow-up): the ramp counter only went UP,
  so a loved-filter clear (list grows) on a fully-ramped list re-mounted everything in one frame —
  re-arming the freeze behind the filter control. Reset the counter to the initial batch when the
  list **length** changes (items added/removed), using the React adjust-state-during-render pattern
  (so the reset lands before commit). Gated on length, NOT ref: row keys are stable per surah, so a
  pure reorder (asc↔desc) is a cheap React move — must NOT trigger a re-ramp.
- **`android:forceDarkAllowed=false`** (`android/.../styles.xml`): correctness hardening (the app owns
  its theming). **INERT in testing** (MIUI ForceDarkHelper count unchanged) — kept, but NOT the fix.
- A senior-RN-expert agent reviewed the progressive-mount fix and flagged the ramp-reset gap (the
  filter re-freeze) — fixed as above; the expert also confirmed no breakage of the pager
  `neighborsReady` gate, sticky headers, search, loved-state, or the tablet/FlashList path.

### 6.1 Play-path changes (kept as hygiene; NOT the freeze fix — see §0)
- **Source fix** (`services/player/store/recentlyPlayedStore.ts` +
  `services/audio/ExpoAudioProvider.tsx`): `updateProgress` no longer rebuilds `recentTracks` on the
  steady-state same-surah tick — it updates `progressMap`/`durationMap` only and returns the maps.
  It STILL rebuilds `recentTracks[0]` on structural changes (surah auto-advance / new reciter) and on
  a **forced** persist (new `persist` param, passed as `force` from `persistCurrentProgress`, which
  fires on pause/background/track-end). So the ~2 s array churn that re-rendered every `recentTracks`
  subscriber (→ blurred-home `RecitersView` via `useMostPlayedReciters` → ScreenContainer flood) is
  gone, while the **resume position stays correct** (forced persists refresh `recentTracks[0]`; that
  is also the only persisted field — `partialize` keeps `recentTracks` only). `updateProgress` is the
  sole high-frequency caller (verified). `tsc` clean. **Build 1340 — in BrowserStack A/B.**
- **SurahItem narrowing** (`components/SurahItem.tsx`): KEEP — proven to remove the foreground
  profile-row re-renders (the 206→145 A/B delta). Narrow scalar selectors `isCurrentlyPlaying` /
  `isCurrentTrack` inside the `usePlayerStore` selector (matches reciterId+surahId+rewayatId).
- **Fix 2** (`components/RecitersView.tsx`): KEEP — `useCallback` on `handleRewayatPress` /
  `handlePlaylistPress` (stable refs protect the Browse-by-Rewaya `Section` memo on the legit
  RecitersView re-renders).
- **Fix 1** (`components/RecitersView.tsx`, `ContinueListeningRow` extraction): **REDUNDANT / no-op
  on Qariah** — `continue-listening` is `enabled:false` so the extracted row never mounts, and
  `useMostPlayedReciters` still subscribed to `recentTracks` regardless. Superseded by the source
  fix. **Revert at PR-polish** for a clean diff (keep Fix 2).

- **Fix 1** (`components/RecitersView.tsx`): extracted `ContinueListeningRow` (a `React.memo`
  component) that owns the `recentTracks` subscription + filter + the Continue-Listening `<Section>`.
  **RecitersView no longer subscribes to `recentTracks`** → the ~0.5 s ticker churn can only
  re-render the small isolated row, not the heavy SVG Listen tree.
- **Fix 2** (`components/RecitersView.tsx`): `useCallback`'d `handleRewayatPress` +
  `handlePlaylistPress` (stable refs → protect the Browse-by-Rewaya `Section` memo).
- **SurahItem narrowing** (`components/SurahItem.tsx`): ported the tested narrow scalar-selector
  change from the old branch (`isCurrentlyPlaying` / `isCurrentTrack` computed inside the selector;
  matches `reciterId`+`surahId`+`rewayatId`).
- **Fix 3 NOT applied** (progress-bar risk, see §5).
- `tsc --noEmit` clean.

> Note: the **old** branch `fix/redmi-play-freeze` (build 1342) carried the SurahItem narrowing +
> a `PlayerSheet` "mount QuranView only when expanded" gate + a (now-known-wrong) "Skia render
> storm" framing. The user tested that branch → still froze (it had SurahItem-fix but NOT the
> RecitersView fix). The `PlayerSheet` gate was **not** carried into the new branch (unreviewed,
> and the expert's analysis didn't implicate it).

---

## 7. Validation chronology (BrowserStack Redmi Note 9, repro = play Al-Fatihah then tap An-Nisa)

Signal = logcat **"Using remote URL" burst count** (each surah tap that reaches the JS handler =
one 14-line burst). 1 burst = frozen / tap-ignored; ≥2 = responsive. Plus the post-tap **screenshot**
(does the mini-player switch to An-Nisa?). Plus the **main-thread msg-backlog** from `Slow Looper`.

| Build | RecitersView fix | SurahItem fix | msg-backlog | Burst / screenshot | Verdict |
|---|---|---|---|---|---|
| 1316 diagnostic (pre-fix) | no | no | **172** | 1 / Al-Fatihah | FROZEN |
| 1342 old branch | no | yes | (not measured this way) | frozen (user + repro) | FROZEN |
| 1339 RecitersView-only | **yes** | no | **48** | 1 / Al-Fatihah | FROZEN (driver 2 remained) |
| 1339 both fixes | **yes** | **yes** | **47**, but **play-window otherwise SILENT** (0 ScreenContainer / 0 heavy frames) | 1 / Al-Fatihah | **AMBIGUOUS** (see §8) |

### 7.1 Clean A/B with a TARGETING-FREE probe (2026-06-18) — authoritative

The earlier table used a coordinate-tap probe (ambiguous). Re-ran a **targeting-free** probe
(`/tmp/bs-repro/validate_ab.py`): play Al-Fatihah, then inside the play→+20 s window exercise the
UI with (a) `mobile: scrollGesture` swipes on the list, (b) deterministic tab-bar nav taps, (c) a
UIAutomator text-anchored surah tap — each with a screenshot. Judged by the **device logcat**
(fetched via the session `device_logs_url`): play-burst count + max main-thread backlog. Ran the
**identical** probe on a pre-fix control and the both-fixes build (env held constant, Replay OFF).

| Build | fixes | play-bursts | max main-thread backlog | DcfDecoder | verdict |
|---|---|---|---|---|---|
| **control 1347** (`qariah-main`, no freeze fix) | none | **1** | **206 msg** (`c=…rnscreens.ScreenContainer`) | 194 | FROZEN |
| **test 1339** | RecitersView Fix1+2 + SurahItem narrow | **1** | **145 msg** | 194 | **STILL FROZEN** |

- **Probe discriminates** (control = unambiguously frozen: 1 burst, 206 backlog, scroll/tab/An-Nisa
  all failed to register through the whole battery).
- **SurahItem narrowing is real** — 206→145 is exactly the foreground profile-row re-renders removed.
- **The residual 145 is the blurred-home ticker re-render** (RecitersView via `useMostPlayedReciters`),
  which Fix 1 did **not** actually stop (proven no-op: `continue-listening` is `enabled:false` so the
  extracted `ContinueListeningRow` never mounts, and `useMostPlayedReciters` still subscribes).
- **`DcfDecoder` 194 in both** — the Xiaomi DRM image flood is nav-time, fix-independent (separate item).

**Next A/B:** the source-fix build (1340). Hypothesis: backlog collapses (no per-tick `recentTracks`
churn → no blurred-home re-render) + scroll/tab-nav register (≥2 bursts).

### 7.2 The decisive reframe — the flood is at NAV, not PLAY (2026-06-18)

The source-fix build (1340) did NOT fix it (161-msg backlog, same range). Reading the raw logcat
timeline instead of just counting backlog exposed the real story — **in every build the big flood
fires BEFORE the play tap:**

| build | first `Using remote URL` (PLAY) | big `ScreenContainer` backlog | gap |
|---|---|---|---|
| control 1347 | 03:30:54 | 03:30:44 · 206 msg | **10 s before play** |
| test 1339 | 23:34:36 | 23:34:28 · 145 msg | **8 s before play** |
| source-fix 1340 | 04:50:05 | 04:49:52 · 161 msg | **13 s before play** |
| old branch 1342 | 02:36:01 | 02:35:38 · 203 msg | **23 s before play** |
| diagnostic 1316 | (n/a) | 05:04:30 · 211 msg | ScreenContainer signature |

Every flood is preceded by a **141–185-line `ForceDarkHelper.updateByCheckExcludeList` burst**
(MIUI checking every view of the freshly-mounted profile tree) + 88 `[RNScreens]` prop warnings
(the Screen push). **After** each play tap the logcat is quiet (only GCs). The burst-count signal
was also confounded: An-Nisa (surah 4) is already in Al-Fatihah's auto-advance queue, so tapping it
seeks rather than rebuilds → no new burst even when responsive.

**Dedicated nav-freeze probe** (`/tmp/bs-repro/nav_freeze.py`, control APK): navigate Reciters →
Chaimae, then immediately scroll+screenshot for 16 s with **NO play**. Result: at t=0 (2 s after
the tap) still on the reciter list; the profile is rendered by **t≈7 s**; the Appium screenshot
calls each blocked ~3 s during the mount (main-thread congestion) — **all before any audio.**
Conclusion: tapping a reciter freezes the UI for ~5–7 s on the Redmi purely from the
**profile-mount layout**, independent of playback.

**Fix → `§6` two NAV levers** (forceDarkAllowed=false + progressive SurahList mount). Validation:
re-run the nav-freeze probe on the navfix build; expect mount-to-interactive ~1 s, ForceDarkHelper
≈ 0, ScreenContainer backlog collapsed.

---

## 8. Open question — RESOLVED, and the current validation

**Q: Was the both-fixes build (1339) still frozen, or did the coord-tap just miss?**
**A: Genuinely still frozen.** The clean targeting-free A/B (§7.1) settled it: 1 play-burst + a
**145-msg** main-thread backlog through the whole battery, scroll/tab-nav/surah-tap all unregistered.
The earlier "silent window" reading was wrong (the prior probe windowed too narrowly / the coord-tap
muddied it). The both-fixes build is frozen because its only *effective* change was the SurahItem
narrowing (206→145); the blurred-home ticker re-render (the residual) was untouched (Fix 1 = no-op).

**Current validation (in flight):** the **source-fix build 1340** — A/B with the same targeting-free
probe. Hypothesis being proven: stopping the per-tick `recentTracks` rebuild collapses the 145
backlog and lets scroll/tab-nav register (≥2 bursts) = responsive.

**If 1340 is responsive (expected):**
1. Land the PR off `fix/redmi-play-freeze-real`: **source fix** + **SurahItem narrowing** + Fix 2
   useCallback. Revert the redundant Fix 1 `ContinueListeningRow` extraction (proven no-op) for a
   clean, honest diff.
2. Cut an internal beta / hand the **Redmi Note 9 tester** the 1340 release APK for real-device
   confirmation (the BrowserStack Redmi is the same SoC class, but the tester is the gold standard).
3. Follow-up perf (separate, lower priority): `ReciterImage cachePolicy` for the nav-time
   `DcfDecoder` flood; optional `PlayerContent` mount-gate (defer the heavy first-play mount).

**If 1340 is still frozen (contingency):** add the `PlayerContent` mount-gate (port the proven
`{sheetMode !== 'full' ? null : …}` gate from `fix/redmi-play-freeze`) — defers the first-play
QuranView/Skia mount — and narrow `SurahCard` (card-mode profiles) + the `PlayerSheet` whole-queue
sub. But the ScreenContainer-callback evidence points at screen re-renders (the ticker), not the
player mount, so the source fix is expected to be the cure.

**Definition of done:** on the BrowserStack Redmi Note 9, after playing Al-Fatihah, tapping a
different surah **registers** (2nd play burst + mini-player switches), AND the play→+30 s logcat
window shows no `ScreenContainer`/heavy-frame flood. Then the tester confirms on a real device.

---

## 9. Tooling & methodology notes (so we don't relearn these)

- **BrowserStack blocks `mobile: shell`** (ADB) on App Automate — `echo`/`pidof` error. So no
  on-device `top -H` / `simpleperf` / `am profile` / SIGQUIT. **The device LOGCAT is the deepest
  ground-truth tool available** (and it's what surfaced every driver). App Live has **no** REST API.
- **The custom-diagnostics + native watchdog path is unreliable on BrowserStack for THIS bug:** the
  freeze is *congestion*, not a clean ≥4 s stall, so the `main-thread-stall` watchdog never trips;
  and a diagnostic build's Sentry flush during the freeze didn't land (zero events). Also hit a
  **gradle-daemon stale-env trap** (a warm build reused a daemon whose env lacked
  `EXPO_PUBLIC_DIAGNOSTIC_MODE` → diagnostics silently didn't bake; fix = `./gradlew --stop` before
  the build). Net: **don't rely on the watchdog/Sentry for this — use the logcat.**
- **Reliable validation signals:** (a) logcat **"Using remote URL" burst count**; (b) the post-tap
  **screenshot** (mini-player title); (c) the **`Slow Looper ... because of N msg`** backlog +
  callback class `c=...`. **Unreliable:** Appium `page_source` timeout (confounded by Replay +
  UIAutomator on a slow device) and **fixed-coordinate taps** (can miss).
- **Hold the env constant** when comparing builds (Replay ON vs OFF is a huge confound on a slow CPU).

---

## 10. Branches, builds, artifacts

- **`fix/redmi-play-freeze-real`** (off `qariah-main` @ `3f258c02`) — CURRENT. Fix 1 + Fix 2 +
  SurahItem narrowing. Latest APK build **1339**. BrowserStack app: `bs://89741271a9f69e76c0f2e937ab1c04ebac3e95a2`.
- `fix/redmi-play-freeze` — OLD (build 1342). SurahItem narrowing + PlayerSheet gate + the
  wrong "Skia storm" doc. Durable APK `~/qariah-releases/qariah-3.1.8-1342-086c93e9.apk`.
- Diagnostic build `1316` (Replay ON) — `/tmp/qariah-3.1.8-1316-diagnostic.apk`,
  `bs://48dbd8a839a6ddd0d77136bce1aab8434aedc08f`.
- Repro scripts: `/tmp/bs-repro/*.py` (`responsiveness2.py` = play→tap-An-Nisa; `multiplay.py`;
  `rapid_anr.py`; `shell_probe.py` [shell blocked]; `capture_*.py` [watchdog — unreliable]).
- Saved logcats: `/tmp/bs-repro/devlog_*.txt` (RESP2 = RecitersView-only frozen; VALIDATE2 =
  both-fixes, silent play window).

---

## 11. Standing learnings

- This freeze is a **multi-driver pile-up on a slow Xiaomi**, not a single root cause. Fixing one
  driver exposes the next; **inventory the whole play window at once** rather than peeling.
- The dominant driver class is **a hot Zustand store (recentTracks, rewritten ~0.5 s by the
  progress ticker) re-rendering a heavy screen that happens to be blurred under a pushed screen**,
  which floods react-native-screens `ScreenContainer`. The general fix pattern: **isolate hot-store
  subscriptions into small memo leaf components** + **stable handler refs** so big trees stay out of
  the per-tick render path.
- Reciter images appear **uncached / re-decoded** on Xiaomi (the `DcfDecoder` flood at nav time) —
  a separate `ReciterImage cachePolicy` perf item.
- I reversed the root-cause conclusion several times (Skia storm → runBlocking → RecitersView-only →
  SurahItem → image-decode-at-nav). Each reversal came from **trusting an indirect signal** (Replay-
  confounded `page_source`, a coord-tap, the watchdog) instead of the **logcat + burst-count +
  screenshot triangle**. Anchor on those three.
