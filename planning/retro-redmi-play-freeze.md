# Retrospective — Redmi Note 9 play-time UI freeze

**Incident:** On a slow Xiaomi Redmi Note 9 (M2003J15SC / merlinnfc / Helio G85 / Android 10 / 4 GB / MIUI), opening the app and playing **any** recitation froze the entire UI — pause, back, the Mushaf tab, every button stopped responding — while **audio kept playing** and only the hardware BACK key worked. Device-specific: fast/modern devices (Pixel 3, Samsung A35) never reproduced it.

**Outcome:** Two stacked bugs, root-caused and fixed. Tester-confirmed on the real device ("IT WORKED"). Fix shipped clean in [PR #214](https://github.com/omar-zarka/qariah-v2/pull/214). Full chronology in [`planning/redmi-play-freeze-investigation.md`](redmi-play-freeze-investigation.md).

**TL;DR of the two bugs (same symptom, H1 masked H3):**
- **H1 — JS-thread hard-lock.** expo-audio's `player.play()`/`replace()` are synchronous JSI `Function`s that `runBlocking(mainQueue)` **on the JS thread**. On the slow SoC the main thread was saturated (MediaController IPC + MTK codec init + MediaSession), so the JS thread parked indefinitely. Fix: `launchOnMain` (post to main queue, return immediately) + event-driven `waitForLoaded`.
- **H3 — touch-capturing overlay.** The gorhom `BottomSheetBackdrop` (mounted by the closed PlayerSheet on play) starts `pointerEvents:'auto'` and only flips to `'none'` via a `useAnimatedReaction → runOnJS → setState` chain gated on its internal `animatedIndex` settling to `-1`. The slow-CPU closed-sheet layout race delayed that settle → the full-screen backdrop ate every touch while logically hidden. Fix: gate the backdrop render on logical `sheetMode` + a Body `pointerEvents:'none'` guard.
- Plus `forceDarkAllowed=false` to stop MIUI's per-mount ~150-view force-dark walk (part of the main-thread pressure that made the races bite — and part of why this was Xiaomi-specific).

---

## 1. Detection

- **Caught by a human tester on a specific low-end device**, relayed through the product owner — NOT by automated tests, CI, or internal QA. The repro ("open → play any recitation → UI frozen, audio plays on") was a manual report.
- **Every automated and internal gate passed:** `tsc`, branding-conformance, the boot-gate (Pixel 3 + A35), and prior release regressions all green. None exercise the slow-CPU timing window.
- **Sentry had a related-but-unactionable signal:** QARIAHV2-19 (an OS ANR on a Xiaomi, foreground, idle main-thread stack) pointed at the right device class but not the mechanism. Crucially, **a pure JS-thread hard-lock cannot self-report** — `captureAndFlush` and the JS heartbeat both run on the dead JS thread — so H1 produced **zero** Sentry events (confirmed `dist:1347/1351`, 0 events). Field observability for H1 was structurally near-zero until OS-level ANR fired.
- **The decisive instrument was a dev-loop JS-thread heartbeat** (`setInterval` logging to logcat): build 1359 showed JS staying alive through play (H1 fixed) where pre-fix builds went JS-dead for 65 s. That same heartbeat then *revealed* H3 (JS alive + touch dead = a unique signature the heartbeat could only show once H1 was fixed).

---

## 2. Root Cause Analysis (5 Whys)

### H1 — JS-thread hard-lock

1. **Why did the UI freeze on play?** The JS thread stopped processing — no touch handling, no renders.
2. **Why did the JS thread stop?** It was parked inside a synchronous `runBlocking(mainQueue)` call.
3. **Why was it calling `runBlocking` on the JS thread?** expo-audio routes every player `Function`/`Property` invoked from JS through `runOnMain → runBlocking(appContext.mainQueue.coroutineContext)`; our wrapper called `player.replace()`/`play()` synchronously on the play path.
4. **Why did `runBlocking` never return?** On the Helio G85 the main thread was saturated for seconds at play time (MediaController connect IPC, the MTK `OMX` MP3 codec init, MediaSession setup), so the queued work couldn't drain — the JS thread waited forever behind it.
5. **Why didn't we catch this before shipping?** On fast devices the main thread drains in **<1 frame**, so the cross-thread block is invisible. We only test on fast/modern devices, where the pathology never manifests.

**Core issue:** *synchronous cross-thread blocking calls on the JS thread are a latent freeze that only manifests when the main thread is slow to drain — i.e., only on low-end CPUs we don't test on.*

### H3 — touch-capturing overlay (gorhom backdrop)

1. **Why was touch still dead after JS was alive?** A full-screen view was consuming all touches above the app.
2. **Why was a full-screen view consuming touches?** The gorhom `BottomSheetBackdrop` (mounted by the PlayerSheet, which mounts on play) was `pointerEvents:'auto'`, full-screen (`absoluteFillObject`), opacity-0-but-hit-testable, wrapped in a Tap `GestureDetector`.
3. **Why was the backdrop touchable while the sheet was hidden?** Its `pointerEvents` only flips to `'none'` via a `useAnimatedReaction → runOnJS → setState` reaction gated on `animatedIndex.value <= disappearsOnIndex (-1)`.
4. **Why didn't that reaction fire promptly?** On the slow CPU the *closed* sheet's container-height layout measurement races the mount, so `animatedIndex` doesn't settle to `-1` promptly → the predicate stays false → the backdrop stays `'auto'`.
5. **Why didn't we catch it (twice)?** (a) Fast devices settle layout in <1 frame, so the backdrop is never touchable-while-hidden. (b) Our **first** H3 fix targeted the wrong gorhom sibling — the `BottomSheetBody` (`elevation:20`) — because that's where our `style` lands; the backdrop is a separate sibling the Body style can't reach. Build 1362 still froze.

**Core issue:** *gorhom disables backdrop/Body touch via async (`runOnJS`) reactions gated on a layout settle that only loses the race on slow CPUs; the touch-disable is not keyed off logical open/closed state.*

### Contributing factors

- **No low-end device in the regular test loop.** Boot-gate + regression run on Pixel 3 / A35 (both fast, ample RAM). The exact class (slow Helio G85, 4 GB, MIUI) was unrepresented until a tester surfaced it.
- **Two bugs, one symptom, with H1 masking H3.** "Audio plays, UI dead" had two independent causes; a JS-dead thread can't reveal a touch-eater, so they could only be separated sequentially (heartbeat → JS-alive-but-touch-dead → overlay).
- **Tester tooling masked the touch test.** The tester drove via a mirror/UI-Inspect tool that **injects** input events + continuously screenshots the surface — a BrowserStack-class confound (injected events ≠ a physical finger). The freeze was nearly dismissed as "env." A physical-tap confirmation was needed for a clean signal.
- **A self-inflicted naming error cost ~3 cycles.** A pre-fix diagnostic APK was named `…FIX+DIAG-…` ("FIX" = an *old, ruled-out* fix), so the tester re-installed the wrong (pre-fix) build three times before we caught it via Settings→About build number.
- **Inherited footgun.** The PlayerSheet's `elevation:20` (the original H3 suspect) and the gorhom sheet came from **Bayaan #26** — a latent cross-fork issue, not Qariah-introduced.
- **H1 is invisible to JS-thread crash reporting**, so there was no field breadcrumb trail until an OS ANR happened to fire.

---

## 3. Testing & Process Gaps

- **Test coverage:** No unit/integration test could realistically catch either bug — both are **device + timing dependent** (a slow-CPU thread-drain race and a slow-CPU layout-settle race). Standard tests don't exercise expo-audio's threading or gorhom's layout timing. This is a class where **a representative slow device is the only reliable detector**, not assertions.
- **Environment fidelity:** The failure was **device-class**, not env. Staging (QF prelive) vs prod was irrelevant; the gap was that our verification fleet (Pixel 3, A35) has no slow/low-RAM/MIUI member. The one tool we *did* have for it (BrowserStack Redmi Note 9) **masks touch-level bugs** because Appium/injected clicks bypass the overlay (documented as §9 in the investigation log).
- **Acceptance criteria:** "Play a recitation" was an acceptance criterion and passed on fast devices. "Play a recitation **on a low-end device and the UI stays responsive**" was never a criterion — the slow-CPU edge case was absent from the spec.
- **Observability gap:** We had no field signal that distinguishes "playback started but UI frozen" from normal playback, and the JS-thread-based diagnostics can't report a JS-thread lock. The OS-ANR path is the only existing field detector for H1, and **nothing** detects H3 (no thread stalls).

---

## 4. Preventative Actions & Action Plan

### Code fixes (DONE — PR #214)

| Fix | File | Owner | Status |
|---|---|---|---|
| H1: non-blocking `launchOnMain` for `play`/`pause`/`replace` | `patches/expo-audio+55.0.8.patch` | done | ✅ shipped in #214 |
| H1: event-driven `waitForLoaded` (no `isLoaded` busy-poll) | `services/audio/ExpoAudioService.ts` | done | ✅ |
| H3: gate gorhom backdrop render on logical `sheetMode` | `components/player/v2/PlayerSheet.tsx` | done | ✅ |
| H3: Body `pointerEvents:'none'` guard (belt-and-suspenders) | `components/player/v2/PlayerSheet.tsx` | done | ✅ |
| Xiaomi: `forceDarkAllowed=false` | `android/.../values/styles.xml` | done | ✅ |

### Process improvements (action items)

1. **Add a low-end device to the regression matrix for audio + sheet interaction.** Either keep a physical slow device (Helio-class, 4 GB) or define a "slow-device audio-play + try-to-pause" check. *Note:* BrowserStack is **not** sufficient for touch bugs (injection masking) — needs a physical-tap or a non-injecting harness. Owner: product/eng. Target: before the next audio-path change.
2. **Retain guarded field telemetry (DONE in #214).** Kept the play-path `diagBreadcrumb`s (guarded `if (!enabled) return`) + the foreground-gated main-thread-stall watchdog, so a field recurrence of the *H1 class* is diagnosable (which play phase stalled) via the diagnostics cohort. The existing `diagnostic-js-stall` heartbeat + native ANR-watchdog remain the JS/main-thread-stall detectors.
3. **Upstream both fixes** so the ecosystem + Bayaan benefit and the source footgun is fixed: `launchOnMain` → **expo-audio**; the backdrop-gate + the `elevation:20`/sheet-overlay pattern → **Bayaan** (PR #26 origin). Owner: me. (Task #45.)
4. **Naming discipline — codified standing rule:** *never put "FIX" in a build filename that predates the fix it's named for.* Cost ~3 wasted tester cycles here.
5. **Physical-tap verification for touch bugs.** When a tester uses a mirror/inspector tool, require at least one **physical-finger** confirmation before trusting a "touch dead" / "touch works" signal — injected events don't traverse the same dispatch path.
6. **Document the gorhom-overlay footgun** (a closed `BottomSheet` keeps its backdrop/Body mounted and disables touch via async `runOnJS` reactions gated on layout settle) so future sheet work gates such overlays on logical state, not gorhom's internal animated index.

### H3 detectability note

H3 is now **structurally prevented** (the backdrop never renders while hidden), so it cannot recur without a code regression that re-introduces a touch-eating overlay. It produces no thread stall, so existing watchdogs wouldn't catch a recurrence — the realistic guard is the slow-device regression check (action #1) + the documented footgun (action #6), not runtime telemetry.

---

## 5. Team Learnings & Metric Tracking

### Architectural learnings (worth sharing widely — and upstreaming)

1. **Synchronous cross-thread blocking on the JS thread is a latent freeze that only fires on slow CPUs.** Any native API that `runBlocking`s the JS thread (here expo-audio's player Functions) is a timebomb on low-end hardware. Prefer non-blocking/fire-and-forget for void operations; prefer event-driven waits over busy-polling synchronous getters.
2. **gorhom bottom-sheet disables overlay touch asynchronously and racily.** Both the backdrop and the Body rely on `runOnJS`/reaction-driven `pointerEvents` flips gated on layout settling. On slow CPUs the closed sheet can sit full-screen-touchable. Gate such overlays on **logical** open/closed state.
3. **A pure JS-thread hard-lock is invisible to JS-based crash reporting.** The only field signals are native-thread/OS ANR. Plan observability for "the reporter itself is on the stalled thread."
4. **One symptom can hide two bugs; fix-and-measure iteratively.** "Audio plays, UI dead" was H1 *and* H3. The heartbeat (JS-alive vs JS-dead) and the root-touch probe (RN-level vs native-level) were the two binary discriminators that decomposed it. When a fix "doesn't work," **measure the next bit** rather than guessing the next layer.
5. **Expert validation against library source pays off.** Reading the gorhom 5.2.8 source (not guessing) located the true touch-eater (backdrop sibling) after the first fix (Body) missed, and confirmed the fix was regression-free (`setSheetMode` is synchronous before `expand()`).

### Knowledge sharing

- This retro + the full investigation log ([`redmi-play-freeze-investigation.md`](redmi-play-freeze-investigation.md), ~860 lines with every ruled-out hypothesis).
- Upstream PRs (expo-audio + Bayaan) will carry the diagnosis so other forks/apps benefit.
- New standing rules captured into CLAUDE.md (naming discipline; slow-device-is-the-only-detector; gorhom overlay footgun; physical-tap for touch bugs).

### Quality targets / metrics

- **Zero play-time-freeze reports** from the low-end-device class after this ships (track via support + the guarded diagnostics cohort).
- **Add slow-device audio-play to the regression checklist** (action #1) — measure by its presence in the next release's regression record.
- **If the diagnostics cohort surfaces any `play:*` breadcrumb that stalls** (a play phase with no following breadcrumb before a stall), treat as an early-warning of an H1-class regression and investigate.

---

*Authored 2026-06-19 (Claude Opus 4.8). Fix validated on the real Redmi Note 9; shipped in PR #214.*
