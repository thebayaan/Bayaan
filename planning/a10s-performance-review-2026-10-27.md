# Qariah on a Samsung Galaxy A10s — performance review (2026-10-27)

**Status: DONE.** I measured 9 stock apps and about 20 Qariah journeys on the A10s, and I took 28 system traces. The main findings: a 10 s cold start, with a 3.6 s tajweed load and the JS thread busy 79% of that time; a high UI cost while audio plays; and a verdict on PR #703.

**What Omar must do:** Nothing. Each recommendation is a code change that an agent can make. This task did not allow edits to the repo. I can do them. Reply "go".

**Where each thing is:**
- This report: `this file (`planning/a10s-performance-review-2026-10-27.md`)`
- Raw data (videos, traces, logcat, meminfo) and the analysis scripts: `~/claude/.scratch/a10s-perf-review-2026-10-27/perf-review/` (the file list is in section 9).
- PR #703: branch `qariah/mushaf-boot-load`, commit `c473a180`.

**Device state at the end:** the PR #703 fix build is installed (md5 `0971807d…`, the same file as `qariah-3.2.2-3632-78b70538-lab.apk` (the PR #703 fix, telemetry off), dexopt `speed-profile [reason=install]` as found). Font scale is 1.1. "Stay awake" (`stay_on_while_plugged_in=7`) and the screen timeout (30 s) did not change. `always_finish_activities` is back to unset. `security.perf_harden` is back to 1. Tracing is off. gnirehtet was not touched; the phone has internet (HTTP 200 over the USB VPN at the end).


**Checked by the main session (2026-10-27), before the report was committed:**
- **The tajweed attribution is proven.** A lab build of PR #703 without the `preloadTajweedData()` effect, same phone, same app data, 5 cold starts each in the control arm: the splash hid at **7.1–7.4 s against 10.6–10.8 s**, and the Mushaf data was ready at 17.2–17.5 s against 20.5–23.6 s.
- **The code claims hold:**
  - React Native 0.86.3 marks `InteractionManager.runAfterInteractions` deprecated and runs the task through `setImmediate` (`node_modules/react-native/Libraries/Interaction/InteractionManager.js`).
  - `app/_layout.tsx` preloads tajweed through it, and `showTajweed` defaults to `false`.
  - expo-sqlite runs its calls in `CoroutineScope(Dispatchers.IO)`.
  - `NowPlayingIndicator` returns `width` from its animated style.
  - `data/QPC Hafs Tajweed 2.json` is 8.7 MB.
- **The correction to PR #703 is accepted.** Its commit message, comments and ledger row say the read held the shared Expo native queue. The traces show a blocked JS thread instead, so that text must change.
- **Raw data** (1.0 GB: traces, videos, logs, scripts) is kept outside the repo in `~/claude/.scratch/a10s-perf-review-2026-10-27/`.

---

## 1. Calibration — is 10 s normal on this phone?

**No.** On this phone, the built-in apps show usable content in 0.7–1.7 s. The heaviest Google apps (YouTube, Maps, Play Store) need 2.2–2.8 s. Qariah needs 9.9 s with PR #703 and 17 s without it. That is 3.5 times YouTube on the same phone. Google's Android vitals flags a cold start as slow at 5 s (warm 2 s, hot 1.5 s), and it measures the time to the first displayed frame. Your instinct is calibrated: 3–4 s would match a heavy app on this phone; 10 s is an outlier.

**Method.** Each app was force-stopped, then launched with `am start` while `screenrecord` ran (360×760, 2 Mbit/s). "Displayed" is the system's `ActivityTaskManager: Displayed` value (time to initial display, TTID), measured from the launch intent. "First content" and "visually complete" come from the video: ffmpeg scene scores per frame, measured from the first visual response (the starting window, about 0.1 s after the intent). Visually complete is the end of the last burst of changes that is followed by 2 s of a static screen. 3 runs each, medians. All runs had a warm page cache (the app's files had been read before). Font scale 1.1.

| App (version on this phone) | Displayed (TTID) | First content | Visually complete |
|---|---|---|---|
| Settings | 0.75 s | 0.64 s | 0.67 s |
| Calendar | 0.85 s | 0.62 s | 0.81 s |
| Gallery | 0.83 s | 0.91 s | 1.69 s |
| Chrome 81 (first-run screen) | 0.89 s | 0.43 s | 1.36 s |
| Phone | 1.39 s | 1.18 s | 1.22 s |
| Messages | 1.43 s | 1.15 s | 1.30 s |
| Play Store 53.7 (signed out) | 1.89 s | 1.40 s | 2.18 s |
| YouTube 21.32 | 2.60 s | 2.37 s | 2.83 s |
| Maps 10.36 | 2.65 s | 2.44 s | 2.79 s |
| **Qariah, PR #703 fix build, control arm, Listen** | **9.75 s** | **9.67 s** | **9.95 s** |
| Qariah, fix build, treatment arm (non-blocking splash), Listen (n=2) | 0.81 s | 10.43 s | 10.70 s |
| Qariah, fix build, fully AOT-compiled (`-m speed`), Listen | 9.24 s | 9.15 s | 9.68 s |
| **Qariah, before the fix (`edacdc50`), control, Listen (n=2)** | **17.01 s** | **16.89 s** | **16.93 s** |

Notes:
- Only Play Store is a 2026 version. YouTube, Chrome and Maps are the 2020–2021 factory versions, so their current versions would be somewhat heavier.
- Qariah's photos appear about 0.3 s after its first content (from the disk cache).
- **Hot start** (HOME, then the launcher icon): 0.10–0.21 s (`am start -W` TotalTime, 6 runs). That is well under the 1.5 s bar.
- **Warm start** was not measurable: BACK on the Listen root keeps the activity (the next launch is HOT). See section 7.
- The treatment arm only moves TTID. It shows the first frame at 0.8 s, so Android vitals would count it as fast. But the user sees content 0.6 s *later* than in the control arm.

## 2. Cold start, phase by phase (fix build, control arm, Listen path)

**Impact:** the JS thread is the critical path. It runs 7.8 s of the 9.9 s before the splash hides (79% of the wall time). Native start-up (process, Application, Activity, splash frame) takes only 0.74 s.

Method: `atrace` (sched, freq, gfx, view, am, wm, input, dalvik, binder, res, disk) for 32 s from the launch. Phase limits come from the trace (fork, `bindApplication`, `activityStart`, first `doFrame`) and from the app's own logcat lines, placed on the trace clock through the realtime sync marker. 2 traces on the Listen path, 2 on the Mushaf-restore path; the numbers below agree within 0.1 s. Files: `perf-review/traces/fix-listen-cold-{1,2}.*`.

| Phase (time from `am start`) | Duration | What runs (thread CPU in the phase) |
|---|---|---|
| 0 → 0.57 s: fork, `bindApplication` (Application.onCreate) | 0.57 s | main thread 0.36 s. Biggest items: dex open 14 ms, Sentry class verification 20 ms |
| 0.57 → 0.74 s: Activity created, splash drawn | 0.17 s | main thread |
| 0.74 → 1.57 s: React Native host, Hermes, bundle mapped → `Running "main"` | 0.83 s | RN background thread 0.55 s, JS 0.22 s |
| 1.34 → 3.15 s: bundle module evaluation + root render | 1.80 s | **one JS stretch of 1.80 s** |
| 3.24 → 6.90 s: first `InteractionManager.runAfterInteractions` task → `[AppInitializer] Starting` | 3.65 s | **one JS stretch of 3.62–3.76 s (7 traces, 3 builds).** Anonymous RSS grows +57 MB in this window (65 → 122 MB, sampled every 0.1 s; `perf-review/raw/rss-cold-1.*`) |
| 6.90 → 7.04 s: all AppInitializer services | 0.14 s | small (the services are not the problem) |
| 7.04 → 9.90 s: first render of the tabs and Listen, mount, splash hide | 2.86 s | JS stretch 1.88 s + 0.3 s; main thread 1.76 s (Fabric view pre-allocation and mount 1.23 s, first draws 0.36 s); ART JIT 1.7 s on other cores |
| 9.90 → 19.6 s: after the splash, the deferred Mushaf load (PR #703) | 9.7 s | JS 7.0–7.3 s in 0.45–0.6 s chunks, plus a 1.2 s chunk just after the hide; SQLite on `Dispatchers.IO` threads 2.0 s; Java GC 1.0 s |

**What the 3.65 s block is.** RN 0.86 made `InteractionManager.runAfterInteractions` a stub around `setImmediate` (`node_modules/react-native/Libraries/Interaction/InteractionManager.js:87-189`). So the "deferred" `preloadTajweedData()` in `app/_layout.tsx:262-268` runs right after the first commit. It loads the 8.7 MB `QPC Hafs Tajweed 2.json`, runs 207,933 regex passes and keeps three copies of the data (`utils/tajweedLoader.ts:114-149`). The tajweed setting is off by default (`store/mushafSettingsStore.ts:223`). This attribution comes from the call order, from the +57 MB heap growth, and from the fact that nothing else is scheduled in that window. Release Hermes has no sampling profiler, and simpleperf cannot attach (the app is not profileable), so I did not see a stack. One lab build without the call would prove it.

**Before the fix, the block was the JS thread, not the native queue.** In the pre-fix trace (`perf-review/traces/pre-listen-cold-1.*`), the single 83,668-row read ran on one `Dispatchers.IO` thread for 1.8 s. Then the JS thread ran one continuous 6.66 s stretch: it converted the rows to JS objects and built the word maps. `expo.modules.AsyncFunctionQueue` (shown as `ncFunctionQueue`) was almost idle during the load (0.33 s at its start, then no stretch over 0.12 s). The earlier observation that "`getInfoAsync` waited 3.8 s" fits a blocked JS thread: the native call finished, but JS could not take the result. expo-sqlite 57 runs `getAllAsync` on `Dispatchers.IO` (`node_modules/expo-sqlite/android/.../SQLiteModule.kt:30,236-238`), not on the shared queue.

**AOT test (upper limit of a baseline profile).** I compiled the fix build with `cmd package compile -m speed -f` (79 s). That removed 2.5 s of JIT CPU. But the splash hid only 0.3–0.4 s earlier (9.58 s against 9.86 s in the video medians; 9.50 s in the trace). The JS blocks did not change (the tajweed block was 3.58 s). After the test, I restored the dexopt state with a reinstall.

## 3. Other journeys (fix build, app idle ≥ 40 s after the boot unless noted)

Method: one `atrace` capture for each action. The tap time is Samsung's `ViewRootImpl … ViewPostIme pointer 1` logcat line (finger up, when `onPress` fires), placed on the trace clock. "Settled" is the end of the last main-thread frame ≥ 20 ms. Note: `adb shell input tap` itself needs about 0.7 s on this phone before the app sees the touch. My numbers start at the touch; earlier numbers that started at the adb command were about 0.7 s higher.

| Journey | Tap → first frame of the new screen | Tap → settled | JS CPU | Main cause | Files (`perf-review/inter/`) |
|---|---|---|---|---|---|
| Browse → Surahs (2 runs) | 2.0–2.2 s, then a 380–400 ms mount frame (visible at about 2.4–2.6 s) | 2.9–3.3 s | 2.8–3.0 s | JS renders 50 `SurahCard`s + 25 hidden `SurahItem`s (about 1,750 views, one SVG mesh per card); the UI thread pre-allocates views in 8 ms slices, then mounts in 2 long frames | `surahs-1.*`, `surahs-2.*` |
| Browse → Reciters ("Browse All") | 0.33 s | 2.5 s | 1.5 s | 68 photo cards (`drawDistance={2000}`); one 309 ms frame | `reciters-1.*` |
| Reciter profile (27 surahs) | 0.4 s | 1.8 s (JS idle at 2.3 s) | 2.0 s | all rows inline, no virtualization; the "rest after interactions" batch runs at once (stub) | `profile-1.*` |
| Play a surah (tap row → audio) | — | **audio started 1.64 s after the tap** | 1.7 s | load and prepare over the USB-tethered network (`dumpsys audio` "state:started") | `play-1.*` |
| Full player (tap the mini player) | sheet at about 0.9 s | Arabic verse text at about 4 s; JS busy until 5.2 s | 5.2 s | JS stretches of 0.9 + 1.7 + 2.6 s render the QuranView and the Skia verse text | `fullplayer-1.*` |
| Tab: Settings (first / second visit) | 0.55 / 0.13 s | 0.81 / 0.27 s | 0.55 / 0.13 s | fine | `tab-settings-*` |
| Tab: Search, Collection (first visit) | 0.23 / 0.31 s | 0.34 / 0.44 s | 0.34 / 0.44 s | fine | `tab-search-1.*`, `tab-collection-1.*` |
| Tab: back to Listen | 0.08 s | 0.23 s | 0.09 s | fine | `tab-listen-1.*` |
| Tab: Mushaf (first visit; data ready) | 0.6 s (420 ms frame) | 1.5 s | 1.1 s | surah grid with the same card mesh | `tab-mushaf-1.*` |
| Mushaf reader open (Continue reading) | 0.4 s | 2.9 s (JS idle at 3.4 s) | 3.0 s (one 3.06 s stretch) | page layout in JS | `mushaf-open-1.*` |
| Mushaf page turn (10 swipes) | swipe animation smooth: RenderThread 9.9 ms/frame mean, 8% of frames over 16.7 ms | — | **1.2–1.3 s per new page**, 0.5 s per cached page; one 4.35 s stretch when I reversed direction | page layout in JS | `mushaf-pages.*` |
| Cold start, Mushaf-restore path (the last screen was the reader) | splash hides at 10.0–10.3 s, then a spinner, then a grey page at 19.3 s | **readable page at 21.7–24.7 s (median 22.1 s, 5 runs)**; before the fix: 18.0 s (1 run) | — | the reader waits for the deferred preload | `qcold/*`, `prefix/pre-restore-1.*` |

**Listen scroll** (8 swipes, playback paused, 60 s after the boot; `inter/scroll-listen-paused.*`): gfxinfo shows 551 frames, 70% janky, p50 18 ms, p90 25 ms, p99 48 ms. The trace splits each frame:
- RenderThread `DrawFrame`: mean 14.5 ms, 19% over 16.7 ms. Inside it: GPU command flush 4.8 ms, and `dequeueBuffer` waits of 2.3 ms (the GPU has not finished the previous frame).
- UI thread `traversal`: mean 9.5 ms, 6% over 16.7 ms. View re-recording takes 6.8 ms of that, outside `Record View#draw()`.
- The big CPU cluster ran at 1.79 GHz, so there was no thermal limit.

So scrolling is **GPU-bound**, plus a heavy UI-thread redraw. The cause in the code is the per-card SVG gradient meshes, the shadows, `removeClippedSubviews` on the outer ScrollView, and full-size photos (section 5, items 5 and 7). The per-frame gfxinfo `framestats` data was not usable: it kept only 2 rows, and `reset` did not always apply. The trace frames replace it.

**The UI while audio plays** (`inter/idle-playing.*`, `playing-settings.*`, `playing-listen.*`, `paused-listen.*`; 6.9 s idle windows, nothing touched):

| State | Main thread busy | RenderThread busy | Frames drawn |
|---|---|---|---|
| Paused, Listen | 8.5% (0.9 ms/frame, the normal Fabric frame callback) | 0% | 0 |
| Playing, Settings tab (no indicator visible) | **57%** (8.6 ms/frame of `animation` callbacks) | 0% | 0 |
| Playing, Listen | 63% | **76%** | 420 (29% janky while idle) |
| Playing, reciter profile | 74% | 73% | 405 |

**Impact:** while audio plays, the UI thread spends about 8 ms of every 16.7 ms frame on animation callbacks, even when nothing on screen animates. Every tap, scroll and navigation during playback competes with this, and it drains the battery. The likely source is `components/NowPlayingIndicator.tsx` (upstream-identical): 3 `Animated.createAnimatedComponent(LinearGradient)` bars per instance. Each bar runs `withRepeat`, and the animated style returns `width: barWidth` (a layout prop) every frame (`:177`), which keeps Reanimated on the slow commit path. The instances on hidden screens keep animating, because the tab screens are not frozen. This is inferred: I measured the cost, but I did not remove the component in a build.

## 4. Memory and process kills

| Moment | PSS | Notes |
|---|---|---|
| 32 s after a cold start, Listen | 292–330 MB | "Unknown" (mostly the Hermes heap) 97 MB, Native 73–75 MB, Graphics 20 MB |
| 32 s after a cold start, Mushaf restored | 373 MB | Native 127 MB, Graphics 39 MB |
| After 10 Mushaf page turns | 550 MB | Native 175 MB, Unknown 109 MB, GL 77 MB, 1,674 views, 65 MB already swapped to zram |
| 10-minute scripted session (every screen, 6 loops, audio playing) | 517–599 MB (22 samples) | MemAvailable 330–445 MB |
| Same, then in the background behind 5 heavy apps | 389–423 MB, of which 150–238 MB swapped | Qariah survived: `oom_score_adj` 200 (foreground media service) |

Method: `dumpsys meminfo com.qariah.app` every 20 s (`perf-review/session/mem.txt`), `logcat -b events`, lmkd lines.

**Impact:** Qariah takes about 30% of the RAM while in use. During the 10-minute session, 26 other processes died as lmkd reclaimed memory, and the cached-process count fell to 25–28 (`am_low_memory`). The list includes Photos, Play Store, Chrome's helper and the media provider (`perf-review/session/events.txt`, `perf-review/session/kills.txt`). Qariah itself was never killed, because its media service keeps it at "perceptible" priority, also when playback is paused (`perf-review/playcost.log`). The cost of this is that the user's other apps restart cold. The anonymous heap growth at the boot (+57 MB tajweed, +33 MB DK maps) is the largest single item that the app can remove.

## 5. Recommendations, ranked by user-visible impact on this phone

Ownership: "upstream" means that the file is upstream-identical Bayaan code (a fix should go upstream too, and it helps every Bayaan user); "Qariah" means Qariah-only or Qariah-modified. "Verified" means measured on the A10s; "inferred" means estimated from the trace, the code or a measurement on another build.

| # | Change | User-visible impact on the A10s | Cause it removes | Effort | Risk | Owner | Evidence |
|---|---|---|---|---|---|---|---|
| 1 | **Stop the tajweed preload at boot.** Load it when a tajweed surface first needs it and `showTajweed` is on, or build it one verse at a time. Remove the `preloadTajweedData()` effect in `app/_layout.tsx:262-268`. | **−3.6 s on every cold start** (9.9 → about 6.3 s, −37%); −55 MB JS heap; less GC on the JS thread (Hermes on armv7 is "hades (incremental)", so its GC runs on the JS thread) | a 3.6–3.8 s JS block before `AppInitializer` | S | Low. Tajweed users get a short wait the first time they open it; prefetch at idle 30 s after the boot if needed | upstream (`app/_layout.tsx`, `utils/tajweedLoader.ts`) → upstream PR | JS block and heap growth verified (7 traces, RSS sampling); attribution inferred. Confirm with one lab build |
| 2 | **Replace `InteractionManager.runAfterInteractions` with a real deferral** (after the first frame plus an idle delay, or `requestIdleCallback`) wherever the code expects a wait: tajweed, `ReciterProfile.tsx:1462`, `SurahList/index.tsx:292-299`, `ScrollingReciters.tsx:284`, `BrowseAllHero.tsx:155`, the Mushaf restore gate | Makes #1 safe as a deferral, and lets the profile and hero screens paint their first batch earlier (est. −0.3 to −0.8 s on the profile) | RN 0.86 turned the API into a `setImmediate` stub | S | Low | upstream | Stub verified in `node_modules`; impact inferred |
| 3 | **Stop building the whole Mushaf at boot** (follow-up to PR #703). Read per page: a per-page table or prebuilt per-page JSON, or `SELECT … WHERE page = ?` with an index (the bundled DBs have no index on `id`). Keep only the visible page ± 2 in memory. Use the existing `surah`, `ayah`, `word` columns instead of splitting `location` | Removes about 7 s of JS CPU and 10 s of reduced responsiveness after **every** cold start; −33 MB heap; the Mushaf-restore path gets a readable page at about 11–12 s instead of 22 s | an O(83,668 words) build in JS on every launch | L | Medium (data pipeline for 8 words DBs, the rewayah switch, the search features that need all words) | upstream (`services/mushaf/DigitalKhattDataService.ts`) → upstream RFC | Cost verified (traces); gain inferred |
| 4 | **Make the playing indicator cheap.** In `NowPlayingIndicator`, move `width` to the static style and animate only `transform`/`opacity`; use plain Views, not an animated LinearGradient; pause the animation when the screen is not focused or the app is in the background. Also consider `freezeOnBlur` on the tab screens (test it against the F8 profile-skeleton issue) | Frees 0.5–1.4 cores during playback: main thread 57–74% → about 9%; fewer janky frames while playing (29% at idle now) | about 8 ms of UI-thread animation work per frame, also for hidden instances | S | Low | upstream → upstream PR | Cost verified (playing against paused, same screen); source inferred |
| 5 | **Lighter cards and lists.** Replace the per-card `SurahGradientMesh` (18 SVG nodes, 4 radial gradients) with a pre-rendered small bitmap or one linear gradient; remove elevation shadows on cards; remove `removeClippedSubviews` from the outer Listen ScrollView and move to a virtualized vertical list; in Browse → Surahs, render 8–10 cards first, do not mount the hidden list view (`display:'none'` still renders it), and hoist `StyleSheet.create` out of render (`SurahCard.tsx:222`, `BrowseSurahs.tsx:54-160`); in Browse → Reciters, lower `drawDistance={2000}` | Listen scroll jank 70% → est. 20–30%; Browse → Surahs 3.3 s → est. 1.2 s; Browse → Reciters 2.5 s → est. 1.2 s; Mushaf tab first visit 1.5 s → est. 0.7 s | GPU-bound frames (DrawFrame 14.5 ms mean), 9.5 ms UI redraws, about 1,750 views per Surahs open | M | Low–medium (visual change; design sign-off) | mixed: the mesh and lists are upstream; Qariah added the mesh to rewaya, country and top-grid cards | Costs verified; gains inferred |
| 6 | **Shrink the work before the first frame.** Render only the first 2–3 Listen rows before the splash hides, and the rest after the first frame; register the 28 sheets lazily (`app/_layout.tsx:38`); skip `Sentry.init` and the PostHog client when the key is empty; stop `i18n/format.ts:13-20` from walking the 510 KB `reciters-fallback.json` at import; consider expo-router async routes | est. −1 to −2 s of the 1.8 s bundle evaluation and the 2.9 s first render | eager module evaluation and a large first render | M | Low–medium | mixed | Phase costs verified; split inferred. Add `performance.now()` marks in a lab build to split them |
| 7 | **Serve reciter thumbnails.** The 68 catalog photos have a median of 1000×1000 px (94 KB) and a maximum of 3213×5712 px (1.9 MB, `meriem-ahmed`); 10.4 MB in total. Cards show about 300 px. Generate 256 and 512 px variants in the ops console / R2 and put them in the catalog | Less decode and upload work while scrolling, less GPU memory (Graphics 20 → 62–96 MB in use), about 1 MB instead of 10 MB of first-run data | full-size originals decoded on a weak CPU and GPU | S–M | Low | Qariah (catalog, ops console) | Sizes verified (curl); impact inferred |
| 8 | **Faster full player and Mushaf reader.** Render fewer verses at first in the player's QuranView; cache verse layouts; prefetch the next Mushaf page at idle; persist page layouts across launches | Full player text 4 s → est. 1.5 s; Mushaf open 2.9 s → est. 1 s; page turn JS 1.2 s → est. < 0.3 s for prefetched pages | JS layout of Skia text on the main JS thread | M–L | Medium | upstream | Costs verified; gains inferred |
| 9 | **Memory budget.** Items 1, 3 and 7 remove about 100 MB. Also drop image and page caches in `onTrimMemory`/AppState background, and stop the player's foreground service soon after a long pause | Fewer kills of the user's other apps; fewer cold starts of Qariah when it has no media session | 520–600 MB PSS in use on a 1.8 GB phone | M | Low | mixed | Verified (session) |
| 10 | **Build levers.** (a) Add an app start-up baseline profile (Macrobenchmark), and get Play cloud profiles: upper limit −0.3 to −0.4 s (−4%), verified with `-m speed`. (b) R8 minify (TECH_DEBT #80): start-up gain ≤ 0.4 s (same limit), −30 MB or more of dex, less `.dex mmap` (19 MB PSS). (c) Remove `expo-dev-client` from release dependencies (`package.json:99`; its modules register at boot): small. (d) Move large data out of the Hermes bundle (the 11.1 MB tafseer JSON is about 19 MB of the 48.7 MB bundle; tajweed 8.7 MB) into assets or SQLite read on demand: smaller APK and less file-backed memory. The bundle is already bytecode, stored uncompressed and mapped, which is correct. | ≤ 0.4 s start-up together; APK −50 MB or more | Java JIT, bundle size | S–M each | (b) Medium: keep rules for reflection in RN/Expo modules | Qariah build config | (a) verified; (b)–(d) inferred |
| 11 | **Do not count the non-blocking splash as a speed-up.** Keep it only for the ANR goal. | Treatment: TTID 0.8 s, but content 10.4 s against 9.7 s in control | — | — | — | Qariah | Verified (n=4 per arm over 2 paths) |

**Expected result.** Items 1 + 2 + 6 bring the Listen cold start from 9.9 s to about 5–6 s (inferred). Items 3–5 remove the slow period after the splash, the playback cost and the scroll jank. A 3–4 s cold start, like YouTube on this phone, needs all of these plus a smaller bundle evaluation; RN host start-up alone is 1.6 s.

## 6. PR #703 — verdict: change it, then merge

**Impact:** PR #703 makes the common cold start 7 s faster (17.0 → 9.9 s, same day, same phone). But it makes the Mushaf-restore start about 4 s slower to a readable page (18.0 → 22.1 s), and it leaves the JS thread busy for about 10 s after the splash.

| | Before (`edacdc50`) | PR #703 fix build |
|---|---|---|
| Listen path, splash hidden | 17.05 s (n=2 video + 1 trace) | 9.86 s (n=3 video + 2 traces) |
| Listen path, Mushaf data ready | 17.0 s (before the hide) | 19.4–20.0 s |
| Mushaf-restore path, readable page | **18.0 s** (n=1 video + 1 trace) | **21.7–24.7 s** (n=5 videos) |
| JS after the splash | idle | 0.45–0.6 s chunks for about 10 s, one 1.2 s chunk right after the hide, and a final chunk of 0.6 s (Listen) to 1.9–4.3 s (restore path, where the reader renders) |

What is right in the PR:
- Deferring the load off the splash and yielding between pages is the correct direction, and the gain on the common path is large and real.
- The paged read returns all rows in the old order. The PR's Jest test (`DigitalKhattDataService.paging.alldbs.test.ts`) checks this against the real Hafs DB, and the static review found rowid order equal to the old read order in all 9 bundled DBs. I did not run the test again.

What must change before the merge:
1. **The restore path.** When the boot restores the Mushaf (`mushafSessionStore.getLastScreenWasMushaf()`, or a deep link to `/mushaf`), start the preload at once, not after the splash. Also make `app/mushaf.tsx` call `mushafPreloadService.initialize()` when it mounts and the state is idle. This also removes the risk that a future hide path outside `utils/bootSplash.ts` never resolves `whenSplashHidden()`, which would leave the reader on a spinner for good.
2. **Smaller slices.** 8,000 rows give 0.45–0.6 s JS blocks on this phone. Use about 1,500–2,000 rows, or a time budget (about 50 ms per slice). Slice `groupByVerse` and `buildLayoutData` too (one block of 0.6–4.3 s at the end).
3. **Robust paging.** Use `SELECT rowid AS rid …`, throw when a full page has no `rid`, and check the final row count. Without that, a words table with `id INTEGER PRIMARY KEY` would return the rowid under the name `id`, and the loop would stop after 8,000 rows with no error.
4. **Correct the mechanism text.** The commit message, the code comments and the DIVERGENCE_LEDGER entry say that the read "held the shared Expo native queue for about 7 s". The traces show that the JS thread was blocked (one 6.66 s stretch), that the SQLite read ran on `Dispatchers.IO` for 1.8 s, and that the shared queue was almost idle. The next person who reads the comment must not hunt in the wrong place.

The replacement design is recommendation #3: load per page, and do not build all 83,668 words at boot. PR #703 is a good interim step once the 4 changes are in.

## 7. What I could not measure, and why

- **A function-level JS profile.** Release Hermes has no sampling profiler, and simpleperf gets "Permission denied" (the app is neither debuggable nor profileable; `perf_event_paranoid=3`). So the tajweed attribution and the split of the 1.8 s bundle evaluation are inferences. A lab build with `performance.now()` marks, or a profileable build, would settle them.
- **Warm start.** BACK on the Listen root keeps the activity (the next launch is HOT, 0.1 s). The developer option "Don't keep activities" did not take effect without a restart of the activity manager, so I set it back to unset and did not measure the activity-recreate path.
- **A cold start with a cold page cache** (files evicted). Dropping caches needs root. All numbers have a warm page cache, so a launch after heavy use of other apps will be slower.
- **A background kill without a media session.** The app kept its foreground media service even when paused (`oom_score_adj` 50 → 200), so it survived 5 heavy apps twice. I did not find a state with no service in the time available.
- **Real network conditions.** The phone uses gnirehtet over USB. The play-start time (1.64 s) includes this network. The app showed a "No internet connection" toast on every cold start although HTTP works (NetInfo reachability is a false negative through this VPN), so network-dependent boot work may have been skipped.
- **gfxinfo per-frame data.** `framestats` kept only 2 rows and `reset` did not always apply, so I used the atrace frame slices for the jank split. The gfxinfo totals (jank %, percentiles) are from `dumpsys gfxinfo`.
- **Not in scope:** iOS, production telemetry builds, a physical finger (all input came from `adb shell input`), and font scale 1.0 (I kept the owner's 1.1).

## 8. Method notes

- Every device command ran under `scripts/with-device-lock.sh --serial=R9AR20A7FPJ`. All runs used release lab builds (telemetry off, QF prelive, armeabi-v7a). Control arm (`--ez qariah_lab_nonblocking_splash false`) unless stated.
- Builds:
  - PR #703 fix: `qariah-3.2.2-3632-78b70538-lab.apk` (the PR #703 fix, telemetry off).
  - Before the fix: `~/qariah-releases/qariah-3.2.2-3633-edacdc50-lab.apk`.
- Mushaf-restore runs: the earlier session had left the reader open, so the first cold-start batch (`perf-review/qcold/`) is the restore path. The second batch (`perf-review/qcold-listen/`) ran after BACK to Listen.
- Trace analysis is my own ftrace-text parser (`perf-review/bin/tr.py`), because no trace_processor was available on the Mac. Thread states come from `sched_switch` and `sched_wakeup`. No events were lost: "entries-in-buffer" equals "entries-written" in every trace.

## 9. Files

All paths are under `~/claude/.scratch/a10s-perf-review-2026-10-27/perf-review/`:

- `calib/` — stock-app videos, logcat, `summary.txt` (section 1).
- `qcold/`, `qcold-listen/`, `aot/`, `prefix/` — Qariah cold-start videos and logcat: Mushaf-restore path, Listen path, AOT test, the build before the fix.
- `traces/` — cold-start atrace text, thread lists, logcat, meminfo:
  - `fix-cold-{1,2}` — restore path.
  - `fix-listen-cold-{1,2}` — Listen path.
  - `speed-listen-cold-1` — AOT.
  - `pre-listen-cold-1`, `pre-restore-cold-1` — the build before the fix.
- `inter/` — per-interaction traces, logcat and screenshots (section 3), and the playback-cost traces.
- `session/` — the 10-minute session (`mem.txt`, `events.txt`, `kills.txt`, `meminfo-end.txt`); `session.log`, `playcost.log`, `warmhot.log`.
- `raw/rss-cold-1.*` — RSS sampling during a cold start.
- `code-notes/` — the static code analysis (bundle composition per module).
- `bin/` — the scripts:
  - `launch_rec.sh`, `calib_all.sh`, `qariah_cold*.sh`, `coldtrace.sh`, `itrace.sh`, `session.sh`, `playcost.sh`, `aot.sh`, `prefix.sh`, `warmhot.sh`, `rss_cold.sh` — device runs.
  - `tr.py`, `phases.py`, `busy.py`, `interact.py`, `frames.py`, `gfx.py`, `vidtimes.py`, `summarize_launch.py` — analysis.
