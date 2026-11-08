---
name: qariah-boot-gate-verify
description: Verifies Qariah v2 launches past splash on iOS (the agent test iPhone when attached, else a sim) AND Android emulator. The single source of truth for hard-rule #5 (boot-gate verification, both platforms, no exceptions). Use whenever you would otherwise inline "run `npm run ios` + `npm run android` and check it launches" — including from qariah-sprint-kickoff Step 7, qariah-post-sprint Step 5, after a close-out commit that touches UI surface, and before any TestFlight / Play upload. Returns explicit per-platform pass/fail with evidence; never silently skip a platform.
---

# Qariah v2 Boot-Gate Verification

> **Standing rules to load first:** read `docs/operations/standing-rules/ios-build.md`, `docs/operations/standing-rules/android-build.md`, `docs/operations/standing-rules/verification-testing.md` before you start (CLAUDE.md, "Standing rules", says when each file applies).
>
> **Agent model:** Dispatch a build, archive, upload, device-run, CI-watch or read-back agent with the `qariah-runner` agent type (Sonnet). Use the default model for root-cause work, code review, design and new code (CLAUDE.md, "Always-on rules").

Single source of truth for the "did it actually launch past splash?" check. Called by both `qariah-sprint-kickoff` and `qariah-post-sprint`, and standalone whenever you need an unambiguous pass/fail before doing something downstream.

**Hard-rule #5 (CLAUDE.md) is the operative rule:** typecheck-passing is not enough. A sprint, a publish, or a close-out commit is not done until both `npm run ios` and `npm run android` build and launch past splash. The phrases "deferred to next-build window," "real-device verification pending," and "matches Sprint N pattern" are BANNED as substitutes for running it. Sprints 12, 13, 14 each invoked one of those phrases and each one was the bug, not the precedent.

---

## Inputs

Confirm before starting:

- **Branch** — name + `git rev-parse HEAD` SHA. The boot-gate result is for that exact tree state.
- **Variant** — `debug` (default) or `release`. Debug uses Metro; Release uses the embedded bundle.
  - **Scope caveat (hard-rule #15):** this skill verifies the app *launches past splash, renders, and functions* — it does NOT validate responsiveness. A debug build is a valid signal for launch/render/function only. It runs the dev JS bundle 5–10× slower than release, with dev-mode overhead + ballooned memory, so it reads as janky/"unusable" on older low-RAM devices even when the code is fine (confirmed on a Pixel 3, 4 GB: skipped frames + GC thrash + high input latency, all build-variant artifacts). Never judge scroll smoothness / jank / "is it fast enough" from a `debug` run, and never hand a user a debug build on a physical device for a UX impression — use `variant: release` (and a release APK / `--configuration Release`).
- **Platforms** — `both` (default) / `ios` / `android`. Per hard-rule #5, only `both` is acceptable for a sprint close or pre-publish; the single-platform modes exist only for explicit recovery cycles (e.g., re-verifying iOS after a sim re-pair) and must be paired with a follow-up `both` run before the gate is considered passed.

If the caller asks for `ios` only or `android` only without a stated recovery reason, push back before running.

---

## Pre-flight checks

Skip steps that don't apply, but explicitly note each skip with one-line reason.

### Common

1. **Branch is clean or known-dirty.** `git status --short` — surface any modified files. Boot-gate is for the tree under HEAD; uncommitted changes are intentional only if the caller declared them.
2. **JS bundle dependencies installed.** `node_modules/.package-lock.json` exists and matches `package.json` mtime. If not, `npm install`.
3. **Metro is running** (Debug only). `lsof -i :8081 | head -2` shows a `node` process. If not, `npx expo start --dev-client` in a separate process. Don't share Metro with the main interactive session if Metro will block the bash slot.

### iOS

4. **Xcode platform support is current** (hard-rule + Sprint 13 retro). If Xcode was auto-updated since the last successful archive on this machine, run `xcodebuild -downloadPlatform iOS` (not `-downloadAllPlatforms` — watchOS/tvOS are wasted bytes). Heuristic: `ls -t ~/Library/Developer/CoreSimulator/Profiles/Runtimes/*.simruntime | head -1` mtime newer than the last successful boot-gate run.
5. **DerivedData is fresh** (hard-rule #13). After a Xcode major-version bump: `rm -rf ~/Library/Developer/Xcode/DerivedData/Qariah-*`. Symptom of skew: Debug sim crashes with `swift_abortRetainUnowned` in `RNSTabBarAppearanceCoordinator`. Release/TestFlight unaffected.
6. **CocoaPods sandbox in sync.** Run from `ios/`: `LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 pod install`. Skip only if `Podfile.lock` mtime > all `Pods/Pods.xcodeproj/*` mtimes.

### Android

7. **Java 21 is active.** `java -version 2>&1 | head -1` shows `21.x` (NOT 25; see CLAUDE.md inherited Android build notes). `npm run android` already bakes `JAVA_HOME=java21` per Sprint 13's fix, so this is a fallback check for `gradlew` invoked directly.
8. **Emulator is running OR will be started.** `adb devices` shows at least one `emulator-*` line in `device` state. If not, list the user's AVDs (`emulator -list-avds`) and pick `qariah_pixel_7` if present, else surface and ask.
9. **`adb reverse` will be set after install** (hard-rule #11). Note this; the sub-step inside the run section actually does it. Without `adb reverse tcp:8081 tcp:8081`, the emulator hits Expo CLI's host LAN IP it can't reach, falls back to stale cached bundle, and the app appears to install but renders the old build. Pure-evil failure mode: `pm dump` shows the new `versionName` while the app's Settings → About reads the old version.
10. **Reciter-profile render is verified as a plain warm assertion — no cold-pressure setup.** The #114 single-tab skeleton hang is checked by a straight "do the surah rows render?" assertion in the run steps below. The earlier "arm cold-pressure (`always_finish_activities` / `background_process_limit` / CPU throttle) to force the race ×5" technique was **dropped — the pressure theory never panned out.** The real freeze cause was an invisible UI layer (the gorhom `BottomSheetBackdrop` eating touches; the Redmi-freeze H3 fix, PR #214/#227), and the cold-pressure repro was probabilistic and chasing the wrong variable. A real-world reciter-profile hang is now caught **in the field** by the reciter-profile surah-list watchdog (`reciter-profile-surahs-stalled`), not by a brittle local repro. See `docs/operations/regression-test-plan.md` §Instrumentation.

---

## Run procedure

### Automated flows (Maestro) — the codified Stage-1 pass

The `.maestro/flows/smoke/` suite encodes exactly the assertions below (launch past splash · all 5 tabs render · browse → single-rewaya reciter → **surah rows render, not skeleton (#114)** · Mushaf opens past the DigitalKhatt spinner) as portable YAML that runs **identically on a local attached device and on BrowserStack** — this is Stage 1 of `docs/operations/regression-test-plan.md`. The four flows automate the Stage 1 agent cases QP-01, QP-03, QP-04 and QP-09 of that doc's case catalog. The other Stage 1 agent cases (QP-05, QP-08) are not part of this gate: `qariah-post-sprint` Step 5 runs them after this skill passes. Prefer it as the mechanical pass:

```bash
export JAVA_HOME=$(/usr/libexec/java_home -v 21)
export PATH="$HOME/.maestro/bin:$HOME/Library/Android/sdk/platform-tools:$PATH"
# There is ONE Pixel. Acquire the device lock so a parallel run (the daily
# triage-loop smoke, another sprint's boot-gate) can't collide — see gotcha #7
# / .maestro/README.md "Device contention". Hold it for the WHOLE device session.
# In a scheduled run, put a wall clock in front (the run-limits hook asks for it):
#   bash scripts/bounded.sh <runLimits.commandMinutes.build> -- scripts/with-device-lock.sh ...
scripts/with-device-lock.sh --label="boot-gate smoke" -- \
  maestro test .maestro/flows/smoke/        # local attached device (preferred)
# no local device attached → scripts/browserstack/run-maestro.sh --set=smoke (needs BROWSERSTACK_* creds)
```

The raw-`adb` platform steps below share that one device too. If a parallel device workflow may be running, run the whole session inside a held lock (`scripts/with-device-lock.sh --label="boot-gate" -- bash` then work in that subshell) rather than per-command — the lock is re-entrant, so nested `scripts/*` device calls (e.g. `android-device-smoke.sh`, which self-locks) won't deadlock. Run the smoke suite against the build under test, then use the platform steps below for the pieces the flows don't yet assert on their own — the release-build variant, the **audio-onset** advisory, the raw **logcat / sim-log** crash-marker tail, and screenshot evidence. Maestro text selectors are **full-match regex** and the S33 background-playback prompt can steal launch focus — the flows already handle both (see `.maestro/README.md`); if you hand-write a new assertion, wildcard it (`.*JUZ.*`) and dismiss the prompt first. A red Maestro flow is a boot-gate FAIL exactly like a failed manual step. When the sprint added/changed a user-facing feature, its flow should have been added/updated at close (`qariah-post-sprint` Step 6.5) — a stale suite that no longer covers a shipped feature is itself a gap to flag.

### iOS — physical test iPhone (preferred when attached)

The agent test iPhone is an iPhone 15 Pro on iOS 27.0, attached by USB. It is the agent's device: install and uninstall on it freely. **Never install a local build on the owner's own iPhone.** That phone gets TestFlight betas only. Every step below ran on 2026-10-18 at `bffe2891` (evidence: `~/claude/.scratch/test-iphone/evidence/`). Use the simulator section below when the test iPhone is not attached.

1. **Readiness.** Find the udid, then check the device:
   ```bash
   xcrun devicectl list devices | grep 'iPhone16,1'   # expect "available (paired)" and "physical"
   U=<the udid on that line>
   xcrun devicectl device info details --device "$U" | grep -E 'Developer Mode Status|Pairing State|OS Version'
   xcrun devicectl device info ddiServices --device "$U" | grep -E 'isUsable|contentIsCompatible'
   ```
   Pass: `Developer Mode Status: Enabled`, `Pairing State: paired`, `isUsable: true`. If the device is missing or not paired, ask the owner to unlock the phone and tap "Trust" on the "Trust This Computer?" alert.
2. **Lock the device for the session.** There is one test iPhone. The lock script takes the udid as its name: `scripts/with-device-lock.sh --serial="$U" --label="test-iphone boot gate" -- bash`, then work in that subshell.
3. **Free disk.** Keep at least 15 GB free (S42). The device build wrote 4.1 GB of DerivedData.
4. **Build a Release app for the device.** Put DerivedData in `~/claude/.scratch/<task>/dd`, never in `/tmp`:
   ```bash
   TEAM=$(grep '^APPLE_TEAM_ID=' .env.local | cut -d= -f2- | tr -d '"')
   KID=$(grep '^APP_STORE_CONNECT_API_KEY_ID=' .env.local | cut -d= -f2- | tr -d '"')
   ISS=$(grep '^APP_STORE_CONNECT_ISSUER_ID=' .env.local | cut -d= -f2- | tr -d '"')
   OUT="$HOME/claude/.scratch/<task>"; mkdir -p "$OUT"
   env LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 \
     SENTRY_DISABLE_AUTO_UPLOAD=true EXPO_PUBLIC_SENTRY_DSN= EXPO_PUBLIC_POSTHOG_API_KEY= \
     xcodebuild -workspace ios/Qariah.xcworkspace -scheme Qariah -configuration Release \
       -destination "id=$U" -derivedDataPath "$OUT/dd" \
       -allowProvisioningUpdates -authenticationKeyID "$KID" -authenticationKeyIssuerID "$ISS" \
       -authenticationKeyPath "$HOME/.appstoreconnect/private_keys/AuthKey_${KID}.p8" \
       DEVELOPMENT_TEAM="$TEAM" build > "$OUT/xcodebuild-device.log" 2>&1
   ```
   - **Identity:** `com.qariah.app`, signed for development. The test iPhone has no App Store Qariah, so nothing collides. A command-line `PRODUCT_BUNDLE_IDENTIFIER` does not work: it gives one id to all three targets (app, share extension, widget).
   - **Telemetry off:** the empty `EXPO_PUBLIC_SENTRY_DSN` and `EXPO_PUBLIC_POSTHOG_API_KEY` turn off Sentry and PostHog in this build. A Release build on a physical device otherwise reports as a production user, and each `clearState` run adds a new user. Expo does not replace a variable that the shell already sets. To check, search `strings main.jsbundle` for the org id of our DSN (the `o…` part of `EXPO_PUBLIC_SENTRY_DSN` in `.env.local`): this build has 0 hits, and a normal build has 1. Do not search for `ingest.sentry.io`: the Sentry SDK carries its own constant with that host (`diagnose-sdk`), so every build has 1 hit (2026-10-28). `SENTRY_DISABLE_AUTO_UPLOAD=true` stops the dSYM and source-map upload.
   - **QF:** the build reads `.env.local`, so it signs in to QF prelive.
   - **Signing:** the API key let Xcode make the missing development profile for `com.qariah.app.widget`. The API key cannot register a new App ID.
   - The build ran in about 4 minutes. `xcodebuild` writes `** BUILD SUCCEEDED **` and exits 0.
5. **Install and launch:**
   ```bash
   APP="$OUT/dd/Build/Products/Release-iphoneos/Qariah.app"
   xcrun devicectl device install app --device "$U" "$APP"
   xcrun devicectl device info apps --device "$U" --bundle-id com.qariah.app      # shows Qariah
   xcrun devicectl device process launch --device "$U" --terminate-existing com.qariah.app
   ```
6. **Verify "launched past splash"** 20 seconds after the launch:
   ```bash
   xcrun devicectl device info processes --device "$U" | grep -c 'Qariah.app/Qariah '   # 1 = still alive
   xcrun devicectl device capture screenshot --device "$U" --destination "$OUT/qariah-bootgate-iphone.png"
   xcrun devicectl device info files --device "$U" --domain-type systemCrashLogs | grep -ci qariah   # 0
   ```
   A fresh install shows the welcome screen and the What's New card. That is past splash. The driver in step 8 then goes through onboarding to the Listen tab (`.maestro/flows/smoke/00-launch.yaml`).
   - **Black screenshot:** when the screen is off, the screenshot is all black (about 40 KB). `xcrun devicectl device info displays --device "$U" | grep backlight` then shows "backlight is off". An app launch turns the screen on. Auto-Lock is set to Never on this phone.
7. **Other tools that work:** `xcrun devicectl device orientation set --device "$U" landscapeLeft` (and `portrait`) turns the device, and the next screenshot is 2556×1179. `xcrun devicectl device capture screen-record` fails with "not supported by this device", so a ROT frame count needs another recorder.
8. **Drive the phone: the iPhone driver (Sprint 50, TECH_DEBT #299).** Maestro does not support a physical iPhone. The driver runs the same `.maestro` flows through WebDriverAgent (the XCUITest runner of Appium), over the CoreDevice USB tunnel. It needs no owner action beyond the Apple account in Xcode → Settings → Accounts (signed in since 2026-10-18). Design and probe: `planning/sprint-50-iphone-driver-probe.md`.
   ```bash
   # Install the build from step 4 and run the Stage 1 flows (the device lock and the
   # WebDriverAgent start are inside; WebDriverAgent builds once into ~/Library/Caches):
   scripts/iphone-device-test.sh --app "$APP" .maestro/flows/smoke/
   # Case ids run their flows, or a device case script (QP-06, QP-07, QP-08):
   scripts/iphone-device-test.sh QP-05 QP-06 NTF-08
   ```
   - **Evidence:** PASS or FAIL, screenshots and `summary.json` in `~/claude/.scratch/iphone-device-test/<time>/` (or `--out`). Exit 0 = all PASS.
   - **clearState** uninstalls and installs the app again. The keychain survives an uninstall, so a QF sign-in survives too (the v1-restore sheet then shows at onboarding; the onboarding subflow taps "Skip for now").
   - **By hand** (the peer of `adb shell input`): `scripts/iphone.sh tap|type|swipe|wait|tree|screenshot|a11y|record|alert|lock|unlock|orientation|open …` (header of `scripts/iphone/cli.mjs`). `a11y <png>` draws each VoiceOver element; `record <dir>` saves frames from the WebDriverAgent MJPEG stream (for the QP-10 frame count; devicectl cannot record this phone).
   - **Limits:** a screenshot of the locked screen needs the screen on: `POST /wda/pressButton {name:"home"}` wakes it and keeps it locked (a black file means that the screen is off). The cases read the system media controls in Control Center (the same remote commands). A cold start of the iOS Settings app opens at its "Apps" list (iOS 27); a second "Open Settings" opens the app's page. The MJPEG frames keep one buffer orientation: judge a rotation frame by its content.
   - **Results on 2026-10-21** (iOS 27.0, 3.2.2 (3367) Release with the Sprint 50 changes): smoke 4/4, NTF-08 (both halves), NTF-01 (the banner), QP-06, QP-10 PASS. Evidence: `~/claude/.scratch/sprint-50/driver/`, `~/claude/.scratch/sprint-50/qp10/`.

### iOS — simulator (fallback)

1. **Boot a sim if none is booted.** `xcrun simctl list devices booted` — if empty, `xcrun simctl boot "iPhone 17 Pro"` (default sim; substitute if the user specified another).
2. **Build + install + launch.** `npm run ios` is the default path; for explicit-variant cases use `xcodebuild` directly with `-configuration Debug` or `Release`.
   - Note: `npm run ios` exits before xcodebuild finishes (Sprint 19 standing rule). Do NOT treat the shell exit as build-complete. Watch `ps aux | grep xcodebuild` or poll `xcrun simctl get_app_container booted com.qariah.app` until it returns the installed-app path or errors. Background the build with a watcher PID.
3. **Verify "launched past splash."** Confirm BOTH:
   - `xcrun simctl get_app_container booted com.qariah.app` returns the app container path (install succeeded).
   - Screenshot via `xcrun simctl io booted screenshot "$TMPDIR/qariah-bootgate-ios.png"` shows content beyond the splash logo. Inspect the image — splash is centered logo on background; "past splash" is the Listen tab / sign-in / onboarding card / actual content.
4. **Tail the system log for the last 30 seconds.** `xcrun simctl spawn booted log show --last 30s --predicate 'subsystem == "com.qariah.app"'` (or `com.qariah.app.beta` for variants). No `Crashed:` or `swift_abortRetainUnowned` lines.

### Android

1. **Boot the AVD if not running.** `emulator -avd qariah_pixel_7 -no-snapshot-load &` (background, ~30s to ready). Poll `adb shell getprop sys.boot_completed` until `1`.
2. **Build + install + launch.** `npm run android` — bakes Java 21 + handles the Metro reverse-tunnel setup. Same exit-before-finish caveat as iOS; watch `ps aux | grep gradle`.
3. **`adb reverse tcp:8081 tcp:8081`** after install (hard-rule #11). Without this, the Debug launch resolves to a stale bundle and your "past splash" check passes on the wrong build.
4. **Launch the app explicitly** if `npm run android` didn't auto-open it:
   - Dev client URL: `am start -a android.intent.action.VIEW -d 'exp+qariah://expo-development-client/?url=http%3A%2F%2Flocalhost%3A8081'`
   - Release/installed app: `monkey -p com.qariah.app -c android.intent.category.LAUNCHER 1`
5. **Verify "launched past splash."** Confirm BOTH:
   - `adb shell dumpsys activity activities | grep -i topResumedActivity` shows `com.qariah.app/.MainActivity` (or the variant) — NOT the splash activity, NOT the system launcher.
   - Screenshot via `adb exec-out screencap -p > "$TMPDIR/qariah-bootgate-android.png"` shows content beyond splash.
6. **Reciter-profile render check (TECH_DEBT #114 — Android-only).** The 2026-06-04 whole-catalog hotfix shipped a single-tab reciter-profile **skeleton hang** that the splash/Listen-tab gate was blind to — and iOS structurally cannot catch it (Android's `ScrollView` skips `onContentSizeChange` for a non-scrollable single-tab pager, so the `neighborsReady` gate never lifts; UIScrollView always fires the callback). Verify the surah list renders:
   - From the Listen tab, tap a reciter card: `adb shell input tap <x> <y>` (device-coordinate caveat — Sprint 15: read coords from the screencap header, not the on-screen viewer). Open a **SINGLE-REWAYA** reciter — exactly one rewaya tab (e.g. a Hafs · Murattal reciter such as **Zaynab Talha** or **Hajjah Maria Ulfah**; Chaymae Belhadri / Bara'a Mahfouz / A'tii Qah Suhaimi also work). Most of the Qariah catalog is `userUploads:false` single-rewayah — exactly the class that hung.
   - Screencap: `adb exec-out screencap -p > "$TMPDIR/qariah-bootgate-android-reciter.png"`.
   - **Assert the surah rows RENDER within ~6s** — numbered surah names (Al-Fatihah, Al-Baqarah, …), not skeleton/shimmer placeholders.
   - **No cold-pressure setup, no ×5 loop.** The "force a cold launch under load to win the race" technique was dropped — the pressure theory didn't pan out (real cause: the gorhom-backdrop invisible-UI-layer, Redmi H3 fix, PR #214/#227). A skeleton hang here is a **dropped fix to find in the diff** (see Failure handling), and real-world recurrence is caught in the field by the reciter-profile surah-list watchdog (`reciter-profile-surahs-stalled`). RELEASE is still preferred — debug slowness is a separate non-signal (hard-rule #15).
7. **Audio-onset stutter check (RELEASE, advisory — note in report, NOT a hard gate yet).** On the same single-rewaya reciter, start playback (tap a surah row) and capture audio-buffer logs for ~10s starting at playback onset:
   `adb logcat -v time | grep -iE 'AudioTrack|underrun|AudioFlinger.*underrun|buffer.*(under|empty)'` (run for ~10s, then Ctrl-C, or `timeout 10 adb logcat -v time | grep -iE ...`).
   A **cluster of underrun lines at playback start** indicates the start-of-playback stutter class — cold-start CPU/IO contention starving the audio buffer as the surah list + audio init compete for the main thread. Note the count + whether it clusters at onset in the report. Advisory only for now: record it, don't fail the gate on it.
8. **Tail logcat for the last 30 seconds.** `adb logcat -d -t 30 *:E | head -50`. No `FATAL EXCEPTION` or `AndroidRuntime` crash lines.
9. **Teardown:** none required — this gate no longer modifies any device settings (cold-pressure knobs were removed).

---

## Pass / Fail criteria

Return a structured result. Either platform passes ONLY if all of:
- Build succeeded (xcodebuild exit 0 / gradle BUILD SUCCESSFUL).
- App is installed (`get_app_container` resolves / `devicectl device info apps --bundle-id` lists it on the test iPhone / `pm list packages` shows the package).
- App is foreground (`get_app_container` returns container / on the test iPhone the `Qariah.app/Qariah` process is alive 20 s after the launch / `topResumedActivity` is the MainActivity).
- Screenshot shows content past splash (visual inspection, not automated).
- **(Android) a SINGLE-REWAYA reciter profile's surah list renders actual rows within ~6s, not the skeleton** (TECH_DEBT #114 — Android-only; skip on iOS, which can't exhibit the bug).
- Last 30s of logs contain no crash markers.

The **audio-onset stutter check** (Android run step 7) is **advisory** — note its result in the report but it does not flip the gate to FAIL.

Per hard-rule #5, the overall gate result is `PASS` ONLY if `ios.PASS && android.PASS`. There is no "partial pass." Surface the per-platform result regardless — both halves are useful diagnostic — but the gate decision is the conjunction.

---

## Failure handling

Boot-gate failures are NOT auto-recoverable. They are real signal — either a regression in the tree under HEAD, an environmental issue that needs a human fix, or a build pipeline problem that retry-with-backoff won't solve. Stop the calling workflow.

When reporting the failure, include:
- Which platform failed (or both).
- Which check failed (build / install / foreground / screenshot / logs).
- Last 50 lines of the relevant log (`xcodebuild.log` / gradle output / logcat / sim log).
- Any pre-flight check that was skipped with its reason — the issue may be the skip.
- A plausible-cause shortlist drawn from the recurring failure patterns below.

### Recurring iOS failure patterns (from prior sprint retros)

- `swift_abortRetainUnowned` in `RNSTabBarAppearanceCoordinator` → DerivedData skew (hard-rule #13). Purge `~/Library/Developer/Xcode/DerivedData/Qariah-*` and retry.
- `iOS 26.5 platform not installed` → run `xcodebuild -downloadPlatform iOS` (Sprint 13 retro).
- `Sandbox: bash deny file-read-data` mid-build → CocoaPods sync drift. `pod deintegrate && pod install`.
- `npm run ios` returns exit 0 but no app appears → the wrapper exited before xcodebuild finished (Sprint 19 standing rule). Watch `ps aux | grep xcodebuild` instead.
- App launches then crashes silently → check Sentry breadcrumbs first; the failure may be runtime, not native.

### Recurring Android failure patterns

- App installs (`pm dump` shows correct `versionName`) but Settings → About reads stale version → missing `adb reverse tcp:8081 tcp:8081` (hard-rule #11). Run it, re-launch.
- Gradle `BUILD SUCCESSFUL in <20s` followed by nothing on the emulator → incremental build returned cached APK; force-stop + reinstall: `adb shell am force-stop com.qariah.app && adb install -r android/app/build/outputs/apk/release/app-release.apk`.
- `Java HOME` mismatch (Java 25 picked up instead of 21) → re-export `JAVA_HOME=$(/usr/libexec/java_home -v 21)` and retry. Don't trust `gradlew` to pick the right toolchain on its own.
- Emulator hung at "Android" boot logo → `adb emu kill && emulator -avd <avd> -no-snapshot-load -wipe-data`. Last-resort because `-wipe-data` clears app state.
- Reciter profile stuck on the skeleton forever (header renders, surah list never does) → the single-tab `neighborsReady` gate (TECH_DEBT #114). Confirm the `tabs.length <= 1` gate-dismiss `useEffect` still exists in `components/reciter-profile/ReciterProfile.tsx` — it's a confirmed Sprint-24-rule-#4 recurrence site (TECH_DEBT #115; carries a "DO NOT DROP" comment); any wholesale upstream-take of that file can silently drop it. (The earlier "the Samsung recurrence is a cold-pressure race the warm gate can't reproduce" theory **did not pan out** — the real freeze cause was an invisible UI layer, the gorhom backdrop / Redmi H3 fix, PR #214/#227. So a skeleton hang here is a **dropped fix to find in the diff**, not a pressure race to reproduce.) The durable cure is render-derived single-tab dismissal with a timeout backstop; the field detector for any real-world recurrence is the reciter-profile surah-list watchdog (`reciter-profile-surahs-stalled`).

---

## Output shape (when invoked by a parent skill)

Return this structure (Markdown or JSON, depending on caller):

```
Boot-gate result for <branch> @ <short SHA>
  Variant: <debug | release>
  iOS:     PASS | FAIL — <one-line reason>
           Screenshot: $TMPDIR/qariah-bootgate-ios.png
           Build log:  <path or "n/a">
  Android: PASS | FAIL — <one-line reason>
           Screenshot:       $TMPDIR/qariah-bootgate-android.png
           Reciter (#114):   $TMPDIR/qariah-bootgate-android-reciter.png  (single-rewaya: surah rows render <6s, not skeleton)
           Audio onset:      advisory — <no underrun cluster | N underrun lines at playback start>
           Build log:        <path or "n/a">
  Overall: PASS | FAIL  (PASS iff both halves PASS; audio-onset is advisory, never flips this)

  Skipped pre-flight checks:
    - <check name>: <reason>

  Recurring patterns matched (if any):
    - <pattern name>: <suggested fix>
```

When invoked directly by a user (not from another skill), produce the same structure in chat and stop there — the user decides what to do with a failure.

---

## When NOT to use this skill

- After a pure docs / planning / prose-only commit that doesn't change the JS bundle, native config, or assets. Boot-gate is signal-free in that case. Document the skip with the commit SHA.
- During an active beta upload (altool / Play upload in flight) — don't kick off a Debug sim launch that competes for resources mid-upload. Sprint 26 rule #2 forbids concurrent iOS xcodebuild + Android gradle anyway; this rule extends it.
- For a hotfix where the user has explicitly accepted the risk in writing (record the acceptance in the handoff). Even then, prefer running it.

---

## Reciprocal expectations

Callers (kickoff Step 7, post-sprint Step 5, close-out commit verification, pre-publish gate):
- MUST invoke this skill rather than inlining their own boot-gate procedure.
- MUST treat the `Overall: FAIL` result as a stop condition, not a warning.
- MUST record the `Overall: PASS` evidence in their handoff / retro / ACTIVE_SPRINTS row, including the SHA and screenshot paths.
- MAY pass a `variant: release` for archive-time gates and a `variant: debug` for in-development gates; the skill handles both shapes identically except for the build command.
