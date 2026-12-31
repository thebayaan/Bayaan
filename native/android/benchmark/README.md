# Bayaan Android Macrobenchmark & Physical Hardware Sign-Off (`:benchmark`)

This module is an **opt-in** Jetpack Macrobenchmark (`com.android.test`) scaffold targeting
`com.bayaan.app` (`:app`) for physical-device Android A12 performance validation and pre-Play-Store
hardware QA sign-off (`HW-01`..`HW-06`).

---

## 1. Honest Verification Boundary: Modal Cloud vs. Physical Android Hardware

Modal headless Linux containers verify 100% of deterministic Rust JNI latency (`openFast`, search
`p95`, QCF V4 patching, Mushaf shaping, Home 12-shelf feed, Widget/Car snapshots), Release APK/AAB
sizes, 16 KB ELF alignment, and Compose compiler stability metrics via the cloud benchmark harness.

However, headless Linux containers have **no physical GPU/HWUI compositor, no AudioFlinger, no
Android Auto head unit, no Launcher RemoteViews host, and no foldable hinge**. Therefore, final
Google Play sign-off requires running this `:benchmark` module and completing the `HW-01`..`HW-06`
hardware checklist below on real physical Android devices.

---

## 2. Opt-In Module Configuration (Standard `:app` Builds Never Break)

`:benchmark` is intentionally kept **opt-in** so standard CI/Modal `:app` builds (`assembleDebug`,
`assembleRelease`, `bundleRelease`, `testDebugUnitTest`, `lintDebug`) never depend on benchmark
tooling or connected devices.

### 2.1 Enabling `:benchmark` in `android/settings.gradle.kts`

Ensure `android/settings.gradle.kts` contains the opt-in inclusion guard:

```kotlin
rootProject.name = "BayaanNative"
include(":app")
if (providers.gradleProperty("bayaanIncludeBenchmark").map { it.equals("true", ignoreCase = true) }.getOrElse(false)) {
    include(":benchmark")
}
```

### 2.2 Profileable `benchmark` Build Type & TTFD Hooks

`:app` defines a debug-signed, non-debuggable `benchmark` buildType (`initWith(release)`) paired with
`<profileable android:shell="true" tools:targetApi="29" />` in `android/app/src/benchmark/AndroidManifest.xml`,
keeping production `release` strictly unsigned/non-profileable while enabling unlocked Perfetto profiling on
non-rooted Android 10–16 devices.

- **TTFD (`timeToFullDisplayMs`):** `HomeScreen` (`ReportDrawnWhen { hydrated.feed != null }`) and
  `MushafScreen` (`ReportDrawnWhen { uiState.pageDataMap[uiState.currentPage] != null }`) report full
  display readiness directly to `StartupTimingMetric()`.
- **UiAutomator Selectors:** `HomeScreen` exposes `testTagsAsResourceId = true` for `home_screen_root` /
  `home_shelf_list`, and `BenchmarkConfig.waitForMushafPageRendered` matches the whole description
  `Mushaf, Page <N>, <Surah>`, which a page only has once its data is loaded.
- **Baseline Profile Resilience:** Suites configure
  `CompilationMode.Partial(baselineProfileMode = BaselineProfileMode.UseIfAvailable, warmupIterations = 3)`
  so physical-device runs work cleanly both before and after shipping custom `baseline-prof.txt` profiles.

---

## 3. Running Macrobenchmarks on a Physical Android Device

> **Operational Policy:** Never run `./gradlew` on the 31 GiB-constrained iOS Mac workstation.
> Run physical-device hardware QA from a dedicated Android QA workstation (Linux/macOS with
> Android SDK 36 + NDK `27.2.12479018` + USB-connected physical Android phone/tablet/foldable).

### 3.1 Pre-Flight Device Hygiene

1. Connect a physical Android device (API 29+ recommended; 120 Hz Pixel / Samsung One UI device for `HW-01`).
2. Confirm `adb devices` shows exactly one authorized device (`device`, not `offline`).
3. Keep battery `>= 30%`, disable adaptive battery throttling, unlock the screen, and stay on Wi-Fi or offline airplane mode (consistent across runs):
   ```bash
   adb shell svc power stayon usb
   adb shell input keyevent 82
   ```
4. Ensure 16 KB aligned `libbayaan_ffi.so` (`armeabi-v7a` / `arm64-v8a` / `x86` / `x86_64`) and staged parity assets are built into `:app`.

### 3.2 Run All Macrobenchmarks (`ColdStartupBenchmark` + `MushafScrollBenchmark`)

```bash
cd android
./gradlew :benchmark:connectedBenchmarkAndroidTest \
  -PbayaanIncludeBenchmark=true
```

> **Use a test device.** On non-rooted Android 7–13 every startup test, and every Mushaf test without the
> `keepAppData` argument of section 3.4, reinstalls the app and deletes all of its data.

### 3.3 Run Individual Suites or Override Iterations

```bash
# Cold & Warm Startup TTID / TTFD only (10 iterations):
./gradlew :benchmark:connectedBenchmarkAndroidTest \
  -PbayaanIncludeBenchmark=true \
  -PbayaanBenchmarkIterations=10 \
  -Pandroid.testInstrumentationRunnerArguments.class=com.bayaan.nativeapp.benchmark.ColdStartupBenchmark

# 120 Hz Mushaf Pager / Digital Khatt Canvas / QCF V4 Scroll Jank only:
./gradlew :benchmark:connectedBenchmarkAndroidTest \
  -PbayaanIncludeBenchmark=true \
  -PbayaanBenchmarkIterations=8 \
  -Pandroid.testInstrumentationRunnerArguments.class=com.bayaan.nativeapp.benchmark.MushafScrollBenchmark
```

### 3.4 Benchmarking QCF V4 `COLR`/`CPAL` vs. Digital Khatt

1. **Digital Khatt (`dk_v2`, default):** Run `MushafScrollBenchmark` on a fresh install.
2. **QCF V4 (`qcf_v2`, `COLR`/`CPAL`):** Open Bayaan -> Mushaf Settings -> select **QCF 1440** -> browse pages 1, 2, 42–70, 293, 294, 603, 604 (or allow on-demand QCF font download to cache `<filesDir>/qcf-fonts/p{page}-v4.ttf`), then run `MushafScrollBenchmark` across both Light (`v4`), Dark (`v4-dark`), and Tajweed-off (`v4-mono`) themes with the app data kept:

```bash
./gradlew :benchmark:connectedBenchmarkAndroidTest \
  -PbayaanIncludeBenchmark=true \
  -Pandroid.injected.androidTest.leaveApksInstalledAfterRun=true \
  -Pandroid.testInstrumentationRunnerArguments.bayaan.benchmark.keepAppData=true \
  -Pandroid.testInstrumentationRunnerArguments.class=com.bayaan.nativeapp.benchmark.MushafScrollBenchmark
```

Without `keepAppData`, Macrobenchmark uninstalls and reinstalls the app on non-rooted Android 7–13 devices.
**That deletes all app data**, the renderer choice and the cached fonts included, and the numbers are those of
Digital Khatt. With it, the compilation state on those devices is left as it is, so compile the app once beforehand
(`adb shell cmd package compile -m speed-profile -f com.bayaan.app`) and compare only runs made this way. The prepared
app must be the `benchmark` build. `leaveApksInstalledAfterRun` stops Gradle from uninstalling the app after the run.
Check that the page on screen during the run is QCF: the benchmark itself cannot tell the renderers apart.

### 3.5 Reading Results & Memory (`dumpsys meminfo`) Comparison

Macrobenchmark writes Perfetto traces (`.perfetto-trace`) and machine-readable JSON summaries to:

```text
android/benchmark/build/outputs/connected_android_test_additional_output/benchmark/connected/<device>/
```

Supplement Macrobenchmark TTID/TTFD with direct shell timing and steady-state PSS memory checks
against `origin/develop@e7495f2e` React Native Release:

```bash
# Cold launch wall-clock verification (TotalTime / WaitTime):
adb shell am force-stop com.bayaan.app
adb shell am start -W -n com.bayaan.app/com.bayaan.nativeapp.MainActivity

# Steady-state memory PSS after opening Home -> Mushaf (scroll 20 pages) -> Audio Playback:
adb shell dumpsys meminfo com.bayaan.app | grep -E "TOTAL PSS|Native Heap|Dalvik Heap|Graphics|GL mtrack"
```

---

## 4. Mandatory Physical-Device Hardware Sign-Off Matrix (`HW-01`..`HW-06`)

Every item below MUST be signed off on physical hardware prior to Google Play production rollout
(matching `ANDROID_FEATURE_PARITY_MATRIX.md §0.3` and `ANDROID_CLOUD_BUILD_PLAN.md §5`):

| Gate ID | Hardware Surface | Exact Verification Procedure & Pass Criterion | Target / Sign-Off |
|---|---|---|---|
| **`HW-01`** | **Real GPU/HWUI 120 Hz Frame Pacing & OEM `COLR`/`CPAL` Rendering** | Run `MushafScrollBenchmark` on a 120 Hz Pixel (stock Android 15/16) AND Samsung One UI device + visual spot-check on Android 7–10 (API 24–29 `drawTextRun` compat). Verify `dk_v1`, `dk_v2`, `dk_indopak` (Hafs), and `qcf_v2` (`v4`, `v4-dark`, `v4-mono`) render crisp glyphs/Tajweed colors with zero clipping, `frameDurationCpuMs` P95 `<= 8.33 ms` (120 Hz) / `<= 16.67 ms` (60 Hz), and jank `< 1%`. | `[ ]` Pass |
| **`HW-02`** | **Real AudioFlinger, Bluetooth AVRCP, Headset Buttons, Focus & Lock Screen** | Play Surah + Ambient mixer + Adhkar Play-All via `BayaanMediaService`. Test: (1) Bluetooth headset disconnect (`ACTION_AUDIO_BECOMING_NOISY` auto-pauses), (2) incoming phone call audio-focus duck/pause/resume, (3) AVRCP next/prev on Adhkar Play-All advances dhikr cleanly, (4) screen-off Doze playback for 15+ min with zero gaps, (5) Android 14+ notification & lock-screen media controls + artwork. | `[ ]` Pass |
| **`HW-03`** | **Android Auto Head Unit / Desktop Head Unit (DHU) Projection** | Connect device to Google Android Auto `desktop-head-unit` (DHU) or vehicle head unit. Verify all 4 root tabs (`Home`, `Library`, `Reciters` <= 250, `Surahs` grouped by 30 Juz), grid/list styles, `CarArtworkProvider` IPC artwork tiles, voice search (`"Play Surah Al-Kahf by Mishary"` + `"Play my loved recitations"`), and custom Now Playing actions (`bayaan.cycleRate`, `bayaan.toggleLove`, `bayaan.cycleRepeat`). | `[ ]` Pass |
| **`HW-04`** | **Physical Launcher Glance AppWidgets, Resizing & Reboot Alarms** | Pin all **12 Jetpack Glance widgets** (`ContinueListening`, `ContinueReading`, `QuickSurah`, `PinnedReciter`, `AyahOfTheDay`, `Tasbeeh`, `RecentlyPlayed`, `LibraryShelf`, `Bedtime`, `ReciterSpotlight`, `Adhkar`, `BayaanNow`) + configure all **5 `APPWIDGET_CONFIGURE` activities**. Resize `2x2`..`4x2`, tap `Tasbeeh` + `Adhkar` interactive counters, force-stop app and tap cold Play button (verifying Android 14+ FGS eligibility via translucent `WidgetCommandActivity`), and reboot device to confirm `BOOT_COMPLETED` / `ContextClockReceiver` re-arming. | `[ ]` Pass |
| **`HW-05`** | **Live In-Place `adb install -r` Upgrade Over `origin/develop` RN APK** | Install signed `origin/develop@e7495f2e` RN APK (`com.bayaan.app`). Create bookmarks, multi-verse notes, highlights, playlists, favorite reciters, loved surahs, listening history, downloaded surahs, cached QCF V4 fonts, user uploads, Arabic locale, and pinned Glance widgets. Run `adb install -r app-release.apk` (`com.bayaan.app`, `versionCode >= 2906`). Assert zero crashes, 100% migrated data in Rust `UserDb`, zero re-downloads of cached MP3/QCF files, and 100% survival of pinned widget `config.<appWidgetId>`. | `[ ]` Pass |
| **`HW-06`** | **Physical TalkBack Ergonomics, Foldable Hinge, Cold TTID & `dumpsys meminfo` PSS** | (1) Run `ColdStartupBenchmark` (`startupColdCompilationPartial`) and confirm cold TTID `>= 2.5x–3x` faster than `origin/develop` RN Release. (2) Capture `dumpsys meminfo com.bayaan.app` steady PSS and confirm `>= 40–60%` RAM reduction vs RN Hermes+Skia. (3) Enable TalkBack and traverse all 5 tabs (`Home`, `Surahs`, `Search`, `Collection`, `Settings`), Mushaf, VerseActions, and Player in both `en` (LTR) and `ar` (RTL). (4) Unfold/fold physical foldable (`674x841dp` <-> `360x841dp`) verifying seamless 2-page Mushaf spread & 2-column Settings split-view continuity with zero state loss. | `[ ]` Pass |
