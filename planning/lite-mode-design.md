# Lite mode — design (2026-10-27)

**Status: step 1 is a prototype.** Branch `qariah/lite-mode-step1`, built on PR #703 (`qariah/mushaf-boot-load`). It was measured on the Samsung Galaxy A10s (section 7). Nothing is merged. The owner decisions are in section 10.

**What it is:** one switch that makes Qariah fast enough on low-end Android phones. It keeps the core of the app: listening, reciter profiles, downloads, background audio, and Mushaf reading. It removes or delays the work that the core does not need.

---

## 1. Why

- **The phones are real and many.** In the last 30 days (PostHog, lab devices excluded), 44% of 3,757 Android users had a Samsung, and the largest model group was low-end Galaxy A. Sentry's `ram_tier` tag counts 95 Android users with less than 3 GB of RAM, about 13% of the tagged users.
- **They have the worst experience.** 51% of them hit `splash-hide-timeout` (QARIAHV2-S), against 8% of the other Android users. Play's ANR rate is 2.57% for 4 GB phones against 0.60% for 8 GB phones.
- **Qariah is an outlier on such a phone.** On the A10s, the built-in apps show content in 0.7–1.7 s, and YouTube, Maps and Play Store in 2.2–2.8 s. Qariah needed 17 s before PR #703 and 9.9 s with it. Google Play's Android vitals counts 5 s as slow (`planning/a10s-performance-review-2026-10-27.md`).

## 2. What users do (PostHog, Android, 30 days, 3,802 users)

| Feature | Users | In Lite mode |
|---|---|---|
| Play a recitation | 65% | Kept |
| Open a reciter profile | 62% | Kept |
| Open a Mushaf page | 31% | Kept; the Mushaf data loads when the Mushaf opens |
| Favourites | 9% | Kept |
| Downloads | 8% | **Kept** (owner decision, 2026-10-27: offline listening matters on these phones) |
| Search | 8% | Kept |
| Sign-in completed | 8% | Kept |
| Share | 5% | Kept |
| Playback speed | 4% | Kept |
| Translations | 2% | Kept, loaded on demand (as today) |
| Playlists | 1% | Kept |
| Tajweed colours | not tracked; off by default | Kept; the data loads only when the reader turns tajweed on |

## 3. Principles

1. **Keep the core.** Lite mode removes cost, not features. A feature that stays must still work, perhaps after a short wait.
2. **Load heavy data when a screen needs it, not at startup.**
3. **Draw less:** flat colours instead of SVG gradients, no shadows, no animations that run all the time.
4. **One switch, fixed for the process.** Components switch on it during render. If the mode changed in the middle of a session, a component could change its hooks, so a change in Settings applies at the next launch.
5. **Fork discipline.** Nothing is deleted. The code reads `isLiteMode()` at small seams. The upstream files that change are listed in section 9.

## 4. The switch (`services/lite/liteMode.ts`)

- **Automatic (default):** on for an Android phone with less than 3 GiB of RAM as reported by the system (the same line as the `ram_tier: low` Sentry tag), or with no 64-bit ABI. Off on iOS in step 1.
- **Override:** Settings → Lite mode → Automatic / On / Off (Android only in step 1). The row shows the current value, for example "Automatic (on for this phone)". The choice applies at the next launch.
- **Storage:** MMKV id `qariah-lite`. It opens lazily and never throws into the boot path (a module-level MMKV once crashed boot on the iOS Simulator).
- **Telemetry:** every PostHog event carries `lite_mode` and `ram_gb` (the RAM a phone is sold with, in GB), and Sentry has a `lite_mode` tag, so field data can compare Lite and full users of the same RAM tier.

## 5. Step 1 contents (the prototype)

| Item | What changes in Lite mode | Where | Cost it removes (A10s, from the review) |
|---|---|---|---|
| Startup diet: tajweed (now every phone, section 5b) | No tajweed load at boot. It loads when the reader turns tajweed on. | `app/_layout.tsx` (upstream), `hooks/useTajweedOnDemand.ts` | 3.4 s of JS at every cold start (proven on the phone) and about 57 MB of heap |
| Startup diet: Mushaf data | No Mushaf data at boot. It loads when the Mushaf tab, the reader, a `quran/` link, Bookmarks, Mushaf settings or Reading theme opens, or when the player's "Show text" is pressed. | `services/qariahBoot.ts`, `hooks/useLiteOnDemandData.ts`, `services/lite/startMushafDataLoad.ts` | about 7 s of JS after every cold start, 33 MB of heap |
| ~~Startup diet: no Mushaf restore~~ | **Retired 2026-10-29 (section 11b):** Lite mode restores the reader again; the per-page load made it cheap. | `app/_layout.tsx` (upstream) | was: the 22 s path to a readable page |
| Flat cards | The gradient mesh behind Surah, rewaya, country and top-grid cards becomes one flat tint. No shadows on Surah cards and on the top tiles. | `components/hero/SurahGradientMesh.tsx` (upstream), `components/cards/SurahCard.tsx`, `components/hero/ListenTabTopGrid.tsx` | GPU-bound scrolling (4 SVG radial gradients per card) |
| Photos | No 100 ms cross-fade per photo; 16-bit colour on Android (half the bitmap memory and GPU upload). | `components/ReciterImage.tsx` (upstream) | decode, upload and fade work while scrolling |
| Still "now playing" bars | Plain views at fixed heights instead of three animated gradients. | `components/QariahNowPlayingBars.tsx`, picked in `components/NowPlayingIndicator.tsx` (upstream) | 57–74% UI-thread load while audio plays |
| Lite player | The full player shows the surah, the reciter and a "Show text" button instead of the verse text. The text appears on request. | `components/player/v2/PlayerContent/index.tsx` (upstream), `components/lite/LitePlayerTextCard.tsx` | about 4 s to show the text and 5 s of JS work at each opening |
| Bookmark guard (all devices) | Opening a bookmark waits for the Mushaf data, instead of opening page 1 when the data is not loaded yet. | `app/(tabs)/(c.collection)/collection/bookmarks.tsx` (upstream) | a wrong page, found in the PR #703 review |

**Not in step 1:** fewer Listen rows, plain reciter rows, lazy sheets, real thumbnails, the page-image Mushaf (section 8).

## 5b. Changes for every phone (owner decision 5)

These have no switch. They apply to iOS and Android, full mode and Lite mode.

| Change | Where | Why |
|---|---|---|
| **Tajweed on demand.** The tajweed data loads after the splash hides, and only when the reader has tajweed on. The old code loaded it at every cold start. | `hooks/useTajweedOnDemand.ts`; the boot effect in `app/_layout.tsx` (upstream) is removed | 3.4 s of JS and about 57 MB at every A10s start, for the 31% of users who open the Mushaf, and fewer with tajweed on |
| **Cheaper "now playing" bars (Android).** The bars use React Native's native animation driver: it sets `transform` and `opacity` on the views directly. Reanimated sends each animated frame through a React Native commit on Android (its `ANDROID_SYNCHRONOUSLY_UPDATE_UI_PROPS` flag is off), so a "transform only" Reanimated version did not help (60% on a Pixel 3). The bars stop when their screen is not focused or the app is in the background. iOS keeps the upstream bars (owner decision 2026-10-28): the cost comes from an Android setting, and no iPhone measurement shows a problem. | `components/QariahNowPlayingBars.tsx`; `components/NowPlayingIndicator.tsx` (upstream) keeps its Reanimated bars and picks the Qariah bars | Pixel 3, playing on Listen: UI thread 61% → 15–16%; 4.5% on another tab |
| **A real deferral.** `runAfterFirstPaint` (2 animation frames, then a timer) replaces `InteractionManager.runAfterInteractions`, which React Native 0.86 runs at once. | `utils/runAfterFirstPaint.ts`; 4 call sites (`components/reciter-profile/ReciterProfile.tsx`, `components/reciter-profile/components/SurahList/index.tsx`, `components/hero/BrowseAllHero.tsx`, `components/hero/ScrollingReciters.tsx`) | the deferred work ran in the same frame as the screen it was meant to wait for |
| **Words while the reader loads.** When the wait passes 3 s, the reader's spinner gets "Preparing the Mushaf. This may take a few seconds." | `components/QariahMushafLoading.tsx`; one line each in `app/mushaf.tsx` and `app/quran/[surah].tsx` (upstream) | a slow phone can wait about 12 s on a bare spinner (section 7c) |
| **The bookmark guard.** Opening a bookmark waits for the Mushaf data. | `app/(tabs)/(c.collection)/collection/bookmarks.tsx` (upstream) | a bookmark opened before the data loaded went to page 1 |

**The step 1 finish (from the PR #703 review):**
- The Mushaf data loads when the reader or a `quran/` link opens, also when the restore path skipped the boot load (`app/mushaf.tsx`, `app/quran/[surah].tsx`).
- The words read uses smaller slices: 2,000 rows a page, and a yield to the event loop every 40 ms while the maps build.
- The paging reads by `rowid`, checks that each full page has a rowid, and checks the total against `COUNT(*)`. A short read fails, so the copy is imported again.
- The mechanism text in the code and the ledger is corrected: the JS thread was held for about 6.7 s; the SQLite read itself ran on an IO thread.
- `lazyModules` is dropped (section 7b). The action sheets load at boot as before.

**Small photos need a server change.** The photo host cannot resize on request (`/cdn-cgi/image/…` returns 404), and the app must not write to R2 from a prototype (hard rule #14). Real 256 and 512 px variants need the ops console to make them and the catalog to carry them (step 1b, section 8).

## 6. What Lite mode keeps

Listening and the full player controls, the queue, sleep timer, speed and repeat; background audio and the lock-screen controls; **downloads**; reciter profiles, favourites and search; the Mushaf with bookmarks, notes and settings; tajweed, translations and tafsir on request; sign-in and sync; notifications; widgets.

## 7. Measurements (Samsung A10s, release lab builds, telemetry off, control splash arm)

Same phone, same session, the builds installed over each other (the same app data), control splash arm, release lab builds (telemetry off, QF prelive, `armeabi-v7a`):
- **Today:** `qariah-main` (`edacdc50`).
- **PR #703:** `c473a180`.
- **Lite step 1:** this branch, on PR #703.

Script: `lite-measure.sh`, kept with the raw logs in `~/claude/.scratch/a10s-perf-review-2026-10-27/lite-step1/`.

| Measure | Today | PR #703 | **Lite step 1** |
|---|---|---|---|
| Cold start: process start → splash hidden (5 runs) | 16.9 s | 10.7 s (10.7–11.3) | **7.0 s (6.9–7.1)** |
| First tap: Settings tab 0.5 s after the splash hides (3 runs; each includes a 2.3 s UI dump) | 3.5–4.7 s | 3.6–4.7 s | 3.4–3.9 s |
| Browse → Surahs, app idle (3 runs; each includes a 2.3 s UI dump) | 7.0–7.5 s | 6.9–7.2 s | **4.2–6.2 s** |
| Listen scroll: janky frames, 8 swipes (2 runs) | 70–72%, p99 53–57 ms | 44–68%, p99 53–57 ms | **22–43%, p99 27–32 ms** |
| Memory (PSS on Listen, 25 s after launch) | 320 MB | 347 MB | **219 MB** |
| While audio plays, idle on Listen: UI thread / RenderThread / JS (share of one core, 10 s) | 79% / 94% / 15% | 78% / 92% / 15% | **9.5% / 1.2% / 13%** |
| Opening the full player: JS CPU in the next 8 s | 5.4 s | 5.4 s | **2.2 s** (the text card; the text on request) |

**Function checks on the Lite build (A10s):**
- Maestro smoke 4 of 4, and `mushaf-open-reader` pass: the Mushaf data loads when the reader opens.
- `mushaf-session-restore` fails **by design**: Lite mode never reopens the reader. The suite needs a Lite-aware skip for that flow (step 1b).
- The player card shows the surah, the reciter and "Show text". After a press, the Mushaf data loaded on demand and the verse text of Surah Muhammad rendered.
- Settings → Lite mode shows "Now: Automatic (on for this phone)", and its chooser (Automatic / On / Off) opens.

**Not measured:** a physical finger, iOS (Lite mode is Android only in step 1), and a field cohort. The first-tap numbers are inside the noise of the UI-dump method; the review's trace method would separate them.

## 7b. Step 1c — cold start under 5 s (2026-10-27)

**Boot timing marks.** A lab build with `EXPO_PUBLIC_BOOT_MARKS=1` logs one line, `[BOOT] <name>`, at each phase. In every other build `bootMark()` returns at once (`services/diagnostics/bootMarks.ts`). Lite step 1 on the A10s (5 cold starts, medians from process start):

| Phase | Ends at | Time |
|---|---|---|
| Android starts the app and draws the splash | 0.60 s | 0.60 s |
| React Native and Hermes start; the first JS runs | 1.44 s | 0.84 s |
| The root modules load (with the 28 action sheets) | 2.85 s | 1.41 s |
| The first root render | 3.13 s | 0.28 s |
| Boot: audio 0.39 s, catalog 0.03 s, services 0.18 s, session restore ~0 s | 3.77 s | 0.60 s |
| The app tree renders, until Listen renders | 4.16 s | 0.39 s |
| Listen renders and mounts (JS) | 5.15 s | 0.99 s |
| Waiting before the splash hide call: the onboarding read, then a second render of the whole tree | 6.11 s | 0.96 s |
| The UI thread mounts the tree, then dismisses the splash | 6.99 s | 0.88 s |

**The options.** In Lite mode each is on. A lab build can turn single options off with `EXPO_PUBLIC_LITE_LAB_OFF`.
1. **`firstScreen`** (`hooks/useLiteFirstScreen.ts`): Listen draws its first 2 rows below the top grid before the splash hides, and the others 250 ms after.
2. **`singlePassReveal`** (`app/_layout.tsx`): the onboarding flag is read during the boot, and all the splash gates are set in one batch. The first render of the tree can then hide the splash; there is no second render. A launch that is not onboarded keeps the old path.
3. **`lazyModules`** (`app/_layout.tsx`): the action-sheet registry loads after the splash hides. The Arabic reciter-name map in `i18n/format.ts` is built on first use (every build).

**Results** (A10s, 5 cold starts each, the time when the UI thread dismisses the splash):

| Build | Splash dismissed | What it shows |
|---|---|---|
| Lite step 1 | 6.99 s | — |
| **All three options** | **4.75 s** (4.72–4.77) | −2.24 s |
| All but `firstScreen` | 5.21 s | `firstScreen` is worth 0.46 s |
| All but `singlePassReveal` | 6.04 s | `singlePassReveal` is worth 1.29 s |
| All but `lazyModules` | 4.83 s | `lazyModules` is worth 0.08 s (the sheets cost 0.24 s, and most of it overlaps other work) |
| All three + a full ahead-of-time compile (`cmd package compile -m speed`) | **3.91 s** (3.90–4.46) | the upper bound of option 4: −0.84 s more |

- **What the user sees at 4.75 s:** the Listen layout and its text, with grey placeholders for the photos and the three tile icons. They fill in within 2 s, and the other rows render by then too (screenshots in `~/claude/.scratch/a10s-perf-review-2026-10-27/lite-step1/`).
- **Option 4 is worth more than the review estimated** (−0.84 s against −0.3 to −0.4 s). Once JS no longer blocks the start, Java and Kotlin start-up code (expo-audio set-up, React Native start) is a larger share. The way to ship it is a Baseline Profile (Macrobenchmark, effort M). Play's cloud profiles give part of it to Play installs after some days.

**Risks:**
- **`lazyModules`:** a sheet opened in the first moment after the splash hides (for example by a notification tap at a cold start) could find the registry not loaded yet. It saved only 0.08 s, so it is **dropped** from step 1. The per-sheet version is in step 2.
- **`firstScreen`:** the other rows render about 0.25 s after the hide, while the user may already scroll. That is about 0.5 s of JS work.
- **`singlePassReveal`:** none found. It skips only the second render, and the Mushaf restore that it skips is already off in Lite mode.

## 7c. The first reader open in Lite mode (found in testing, 2026-10-28)

**The problem.** Lite mode loads the Mushaf data when a Mushaf screen opens. On the A10s the reader then showed a spinner for 11.5–13.1 s (4 runs: a tap on a Search result, until the reader controls showed). `qariah-main` opened the same reader in 0.2 s (2 runs), because its boot had loaded the data. The Maestro flow `search-results` failed on its 8 s limit.

**The fix** (`services/lite/liteMode.ts`, `services/lite/startMushafDataLoad.ts`, `services/qariahBoot.ts`):
- A Mushaf screen, or "Show text" in the player, records the time in the Lite store.
- When that record is less than 14 days old, the Lite boot starts the Mushaf data load 3 s after the splash hides. The load is sliced (PR #703), so it does not block the JS thread for long.
- A phone that only listens never loads the data. About 31% of Android users open the Mushaf (section 2).
- The on-demand load also loads the DigitalKhatt fonts for React Native text, as the full boot does.

**Results** (A10s, build 3643, Lite mode):

| Case | Reader open (a tap until the reader controls show) |
|---|---|
| `qariah-main` (data loaded at boot) | 0.2 s (2 runs) |
| Lite before the fix | 11.5–13.1 s (4 runs) |
| Lite with the fix, the first use after an install (no record yet) | 12.4 s |
| Lite with the fix, from Search, later launches | 0.17–0.19 s (2 runs) |
| Lite with the fix, the Mushaf tab right after the launch | 0.7–1.3 s (2 runs) |

The cold start with the record set stays at 3.47 s (3 runs): the load starts after the splash.

**What stays:** the first reader open on a phone with no recent Mushaf use still waits for the data (about 12 s on the A10s). This happens once per new install, and again only after 14 days without the Mushaf. When the wait passes 3 s, the reader now says "Preparing the Mushaf. This may take a few seconds." (`components/QariahMushafLoading.tsx`, every phone, any launch; review pack row 387; wording by the owner, 2026-10-28).

## 7d. The Baseline Profile (step 1d, measured 2026-10-28, not shipped)

**The method.** On the Android 14 emulator, a fresh install of build 3641 ran the onboarding, 6 cold starts and the smoke journeys. `pm dump-profiles --dump-classes-and-methods` then gave 64,614 method rules and 13,929 class rules (most are Compose code that runs at start-up). As `android/app/src/main/baseline-prof.txt`, AGP built them into the APK: `assets/dexopt/baseline.prof` grew from 12 KB (library profiles only) to 54 KB (build 3643). The APK size did not change.

**The A10s results** (each build installed with its own profile in a `.dm` file, as Play installs it; 5 cold starts each):

| Case | Build 3641 (library profile) | Build 3643 (app profile) |
|---|---|---|
| Fresh install, then measure (2 rounds) | 3.75 s, 3.68 s | 3.71 s, 3.69 s |
| Onboarding, then measure | 3.36 s | 3.33 s |

**Why there is no difference.** On this Samsung, `BackgroundDexOptService` compiled the app from its own use about 1 minute after the first launch, in every run. After that, both builds start equally fast. Before that compile, an `install -r` build started in 4.73 s; a forced profile-guided compile gave 3.34 s. So on the A10s the profile can help only the first launch or two after an install or an update.

**Decision:** not shipped. The profile is 78,788 lines of text that must be made again after each native change, for no measured gain. The profile, the generation script and the logs are in `~/claude/.scratch/a10s-perf-review-2026-10-27/baseline-profile/`. Measure it again on a phone where the background compile does not run soon (not a Samsung, or not charging) before you ship it.

## 7e. The test matrix (2026-10-28)

Release lab builds, telemetry off. Android regression = the 13 Android flows of `.maestro/flows/regression/` (the 2 iOS-only flows are left out); iOS regression = all 16 flows with `scripts/iphone-device-test.sh`.

| Device | Mode | Build | Smoke | Regression | Notes |
|---|---|---|---|---|---|
| Samsung A10s (Android 10, 32-bit, 1.8 GiB) | Lite (automatic) | 3641 | 4/4 | 11/13 | Fails by design: `mushaf-session-restore` (Lite does not restore the reader), `search-results` (the first reader open waited 12 s; section 7c) |
| Samsung A10s | Lite | 3643 | 4/4 | 10/13 | The same two, and `play-pause` (see below) |
| Samsung A10s | Lite | 3644 | 4/4 | — | `play-pause` 0/2 |
| Samsung A10s | Lite forced Off | 3641 | — | — | Lab flow PASS: the setting saves, a reciter profile, the reader, the reader restore at the next launch (23.9 s on this phone) |
| Pixel 3 (Android 12, 3.5 GiB) | full | 3641 | 4/4 | 13/13 | |
| Pixel 3 | full | 3644 | 4/4 | 13/13 | Native-driver bars |
| Pixel 3 | Lite forced On | 3641 | — | — | Lab flow PASS: the setting saves, a reciter profile, the reader, no restore at the next launch |
| Emulator (API 34, 3.8 GiB) | full | 3641 | 4/4 | 13/13 | |
| Emulator | full | 3643 | 4/4 | 13/13 | |
| iPhone 15 Pro (iOS 27.0) | full (Lite is Android only) | 3641 | 4/4 | 16/16 | QP-07 and QP-08 PASS |
| Pixel 3 | full | 3649 (per-page) | 4/4 | 13/13 | |
| Emulator | full | 3649 (per-page) | 4/4 | 13/13 | |
| Samsung A10s | Lite | 3768 (per-page + `qariah-main` 2026-10-28) | 4/4 | 12/13 | Only `mushaf-session-restore` fails (by design). `search-results` passes now: the reader opens in about 2 s. `play-pause` passes. The rewayah switch Hafs → Warsh → Hafs renders the right text both ways (lab flow) |
| iPhone 15 Pro (iOS 27.0) | full | 3768 | 4/4 | 16/16 | QP-07 and QP-08 PASS. The two playlist flows failed once because the driver's typing dropped a letter ("PTest"); both passed on the rerun |

**`play-pause` on the A10s is an old test fault, not a regression.** It fails at the same step on `qariah-main` (`edacdc50`) and on 3641 on this phone: the flow scrolls to "Zaynab Talha", the last row of the list, with `centerElement`, and the list cannot scroll far enough to center it. It passes on the Pixel 3 and the emulator.

**Manual checks on the A10s (Lite):**
- A cold deep link `qariah://quran/2?ayah=255`: the reader opens at page 42, with verse 255 on the page (a spinner at 8 s, the page by 24 s).
- Tajweed on demand: the switch colours the page at once; after a cold start with tajweed on, the start stays at 3.36 s and the page shows the colours.

**Not checked on a device:** opening a bookmark before the Mushaf data loads (the guard has no device test), the iPhone on the final head (iOS shows the same bars as `qariah-main`; the other iOS changes were in build 3641), and a physical finger.

**Builds:** 3641 = `c413b127`; 3643 = `030328c8` with an app Baseline Profile (not committed); 3644 = `8f736b20`; 3646 = `5794670f` (the reader loading message); 3649 = `adb681d6` (the words read on demand); 3768 = `6973684a` (that, merged with PR #703 and `qariah-main` `a0784773`). All-DB suites on 3768's tree: 14 passed, 1 skipped (as before).

## 7f. The words read on demand (every phone, 2026-10-29)

**The change** (`services/mushaf/DigitalKhattDataService.ts`, upstream file): the reader no longer builds all 83,668 words at load.
- A `WordStore` per words DB keeps the connection open. The load reads only a verse index (one native `GROUP BY`: the first and last word id of the 6,236 verses) and integrity counts.
- A getter reads the 2,048 ids around a word with `getAllSync`, so every getter stays synchronous and no caller changed. The store keeps 24 chunks and 1,024 verses.
- Surah start pages and verse-to-page come from the verse index and the layout.
- The Skia fonts load while the data loads (`MushafPreloadService.ts`).
- PR #703's paged full read (`readWordRows`) is gone.

**Facts it rests on** (checked on all 8 bundled words DBs): ids run 1..83,668 with no gaps, each verse is one id range, `location` equals `surah:ayah:word`, and no field is NULL. The Hafs DB stores its rows in a shuffled order (rowid ≠ id for 83,663 rows), so a chunk read there is a table scan: 1.6 ms on the Mac, an estimated 40 ms on the A10s, once per 2,048 words.

**Correctness:** `DigitalKhattDataService.perPage.alldbs.test.ts` compares every getter with the old full build on all 8 words DBs: each word text and info, each verse's words and text, each verse's page, the surah start pages, page-to-surah, and every ayah line's text; and a side rewayah. The 39 service unit tests (switching, side copies, supersede, reset, re-import) pass unchanged.

**Results** (Samsung A10s, Lite mode, fresh start each run):

| Measure | Before (build 3648) | Per-page (3649) |
|---|---|---|
| First reader open from Search, no Mushaf record | 11.6–13.3 s | **2.0–2.9 s** |
| First reader open from the Mushaf tab | 8.9–10.0 s | **0.21 s** |
| Words ready after the load starts | about 12 s | 2.0–2.4 s (fonts: 0.35–0.44 s, in parallel) |
| Memory on Listen, Mushaf user | 230 MB | 216 MB |
| Full mode: reader restore after a relaunch | 23.9 s | 9.1 s |
| Reader page swipes, janky frames (4 runs each) | 23–37% | 28–41% (no chunk read in these swipes: noise) |

## 7g. Lite and full mode on the same build (A10s, build 3768, 2026-10-29)

Build 3768 has everything above and `qariah-main` of 2026-10-28. The same phone, Lite (automatic) and then Lite forced Off:

| Measure | Lite | Full |
|---|---|---|
| Cold start to splash hidden (5 runs) | **4.9–5.0 s** | 7.2–7.4 s |
| Listen scroll, janky frames (2 runs) | **18–21%**, p99 32 ms | 73–75%, p99 57 ms |
| Memory on Listen | **227 MB** | 253 MB (`qariah-main`: 320 MB) |
| Opening the full player: JS work in 8 s | **2.6 s** | 5.3 s |
| Browse → Surahs (includes a 2.3 s UI dump) | 4.1–6.2 s | 6.8–7.2 s |

The Mushaf no longer separates the two modes. What still does is drawing: the gradient meshes, shadows, photo fades, the animated bars and the full player's verse text.

## 7h. The reader restore at launch (every phone, 2026-10-30)

A launch whose last screen was the reader opens the reader again at the last page (`app/_layout.tsx` pushes `/mushaf` over the Listen tab). On the Samsung A10s the first page of a restored reader appeared at 10.24 s (Lite) and 11.00 s (full mode) after the process start.

**Where the time went** (lab marks, build 3775, Lite, median of 4 launches):

| Step | Time |
|---|---|
| Boot ready | 4.74 s |
| Listen renders and mounts under the reader, then the restore push | 6.25 s |
| The DB copies open and pass the md5 check | +0.4 s |
| The verse index and the page lines queries | **+2.3 s** (on the Mac: 17 ms and 5 ms; on the phone the async calls wait behind the other launch work) |
| The reader renders, the page waits for the font manager | +0.6 s |
| The paragraphs of the first page (each justified line built twice) | +0.7 s |
| First page ready | 10.35 s |

**The changes:**
1. **A query cache** (`services/mushaf/dkQueryCache.ts`): the verse index and the page lines are stored in MMKV under the content-addressed name of the DB copy. A copy whose md5 matched its asset writes the entry. The page lines then need no DB work, and the verse index waits only for the md5 check of the words copy. A damaged entry falls back to the query.
2. **The Mushaf load starts during the boot on a restore launch** (`services/qariahBoot.ts`). The first try, before the cache, gave no gain: the queries' JS work competed with the boot and moved the push 1.3 s later (build 3773). With the cache, the data and the fonts are ready before the push.
3. **The onboarding flag is read during the boot for a restore too** (`app/_layout.tsx`), so the push does not wait for a storage read after the first render.
4. **The line fits stay across launches** (`services/mushaf/lineFitStore.ts`, a 2-line seam in `justifiedSpace.ts`): the first page builds each justified line once. Every app build starts with an empty store.
5. **Listen waits for the restored reader** (`services/mushaf/readerRestoreGate.ts`, `hooks/useListenWaitsForReader.tsx`). The Listen route draws an empty screen until 1 s after the reader's first page, a return to Listen, a launch that does not push the reader, or 15 s.
6. **The splash stays until the reader draws its first page**, and the restore hides it at that draw. The 4 s gate deadline still reveals a reader that never draws. A first try that hid the splash through the root re-render kept it 1–2 s too long (build 3783): the re-render waited behind the next pages' paragraph builds.

**Results** (A10s, release lab builds, median of 4 restore launches; the page shows when the splash hides):

| Build | Change | First page, Lite | First page, full |
|---|---|---|---|
| 3772 | before | 10.24 s | 11.00 s |
| 3777 | 1, 3 | 9.26 s | 9.52 s |
| 3779 | 1–3 | 9.10 s | 9.06 s |
| 3782 | 1–5 | 7.61 s | 7.44 s |
| 3784 | 1–6 | **7.72 s** (splash hidden 7.94 s) | **6.90 s** (splash hidden 6.90 s) |

What is left: about 1 s from the boot to the push (the tree renders and its effects run), and about 1.1 s from the push to the page (the reader render, the page commit, the paragraphs).

**Trade-offs:**
- On a restore launch the splash stays until the page draws, so the user sees the page with no empty reader frame. The report-only splash watchdog sees a later hide on these launches.
- Listen renders about 1 s after the page. A user who goes back at once sees an empty Listen screen while it renders.
- The first launch after an install or an update runs the two queries once and starts with no line fits.
- MMKV holds about 100 KB of verse index for each rewayah used, 250 KB of page lines, and a few hundred KB of line fits.

**Lab marks removed (2026-10-30).** The restore-path marks of this section (in `app/_layout.tsx`, `app/mushaf.tsx`, the two Skia files and the two Mushaf services) are gone. The step 1c boot timeline (section 7b) stays. To measure the restore path again, revert the removal commit in a lab branch.

## 7i. Three low-end options, measured (2026-11-05)

An Android performance review proposed three more options. Each one ran on a lab build of the same native layer, two rounds on each phone, against a control. These builds did not ship. Do not try these again without new evidence.

| Samsung A10s (Lite on), two runs each | Control | Reader window 3, not 7 | Memory release | Telemetry on |
|---|---|---|---|---|
| Android cold start (`TotalTime`), ms | 4370, 4285 | 4385, 4339 | 4291, 4381 | 4468–4542 |
| Reader memory at page 50, MB | 263, 265 | 252, 253 | 262, 263 | 265–267 |
| Memory after 240 pages, MB | 343, 312 | 315, 318 | 324, 350 | 340–359 |
| Page-turn janky frames, % | 20.0, 18.5 | 17.1, 20.4 | 18.4, 20.4 | 18.7–22.3 |
| Blank page after a fast double swipe | 0 of 32 | **16 of 32** | 0 of 32 | 0 of 64 |
| Background at 120 s, MB | 341, 313 | 316, 319 | 318, 340 | 321–344 |

- **Reader window 3 (FlatList `windowSize`): not shipped.** It saves about 12 MB and shows an empty gray page on half of the fast double swipes. The review estimated 30–60 MB.
- **Memory release: not shipped.** It cleared the Mushaf text and layout caches and the image memory cache on Android memory pressure, and on a move to the background in Lite mode. It ran each time, and no change stands out from the spread between control runs. On the Pixel 3 a pressure release moved memory by 0–1 MB. The review estimated 30–80 MB. The memory is native heap and graphics, not these caches.
- **Telemetry: no change made.** On lab builds with invalid Sentry and PostHog keys, and the production `diagnostics_mode` payload, cold start grows by about 0.1–0.2 s on both phones (Pixel 3: 2385, 2381 ms against 2470–2513 ms). A sampled session costs no more than an unsampled one. Page-turn jank does not change. A failed flag request is not the same as a real one, so this can understate the cost.
- **Shipped from this review:** PostHog events carry `ram_gb`, so field data can size each RAM group before anyone widens Lite mode.
- **Found after this review and shipped (every Android phone, PR #773, 2026-11-07):** the app drew 60 frames a second in the background, also with nothing playing. react-native-worklets 0.10.1 never registers its pause listener, so a repeating Reanimated animation ran in the background. `patches/react-native-worklets+0.10.1.patch` backports the upstream fix (worklets 0.13.0). A10s, 60 s in the background: main-thread CPU 406 → 0 ticks with nothing playing, 424 → 31 while playing (TECH_DEBT #397).
- **The 0.75 s lead was a reader restore, not a defect** (TECH_DEBT #399, resolved 2026-11-06). The lab setup left the reader as the last screen, so each cold start above opened the reader again, and the splash waits for its page by design (section 7h). This is why the table reads about 4.3 s on the A10s against about 3.5 s for a launch to Listen. Every column used the same setup, so the comparison holds.

## 8. Next steps

**Step 1b (small):**
- Maestro: skip `mushaf-session-restore` when Lite mode is on (it tests a restore that Lite mode turns off).
- Thumbnails: the ops console makes 256 and 512 px variants of each reciter photo in R2, and the catalog gets a thumbnail field (needs an owner-run ops-console change). The photos are a median 1000×1000 px, and up to 3213×5712 px.
- Arabic review of the 10 new strings (section P of `planning/pass-c/arabic-review/ui-strings.csv`, rows 377–386).

**Step 1d:** measured, not shipped (section 7d). On the A10s the system compiles the app from its own use about 1 minute after the first launch.

**Step 2 (one sprint):**
- Listen in Lite mode: 3 rows (Continue Listening, Newly Added, the Browse tiles); country, rewaya and the collections become plain lists behind the tiles.
- Plain reciter rows (a small photo and the name), and a virtualized surah list (Browse → Surahs mounts about 1,750 views today).
- Load the 28 sheets lazily.
- The reader on first use in Lite mode: a "Loading the Mushaf" line under the spinner, and a faster first load (step 3).
- Reanimated's `ANDROID_SYNCHRONOUSLY_UPDATE_UI_PROPS`: it would make every Reanimated transform and opacity animation on Android cheaper. It changes all animations, so it needs its own test pass.
- Release the player's foreground service soon after a long pause (memory, and kills of other apps).

**Step 3 (larger):** a Mushaf that does not build all 83,668 words: per-page data, or pre-drawn page images (the approach of quran.com's Android app), Hafs first.

## 9. Fork notes

The seams in upstream files are small:
- `isLiteMode()` reads: `app/_layout.tsx`, `components/hero/SurahGradientMesh.tsx`, `components/ReciterImage.tsx`, `components/player/v2/PlayerContent/index.tsx`, `app/(tabs)/(d.settings)/index.tsx` (one row).
- `components/NowPlayingIndicator.tsx`: upstream's Reanimated bars stay as they are (renamed export); a wrapper at the end picks the Qariah bars.
- `app/mushaf.tsx`, `app/quran/[surah].tsx`: one line each for the loading message, and the load start on the restore path.
- `app/(tabs)/(c.collection)/collection/bookmarks.tsx`: the bookmark guard.
- Four call sites of `runAfterFirstPaint()`.

A "performance tier" seam would help Bayaan users on the same phones, so it is an upstream RFC candidate (owner decision). These changes help **every** phone and need no switch; they are the upstream candidates for after a Qariah beta (owner decision 6):
- tajweed on demand;
- a real deferral instead of `InteractionManager.runAfterInteractions` (React Native 0.86 runs it at once);
- the native-driver playing bars on Android (UI thread 61% → 15–16% on a Pixel 3 while playing);
- the bookmark guard;
- the words under the reader's loading spinner.

**Posted 2026-10-30 (owner):** RFC-023, "A cheaper Mushaf start-up for every phone" ([thebayaan/Bayaan#481](https://github.com/thebayaan/Bayaan/pull/481)). It covers the words on demand (7f), the query cache, the line fits across launches and the restore-launch order (7h). Lite mode itself is not in it: the owner chose to propose the performance tier in a later RFC, with the field data of a Qariah beta.

**Revision 2 (2026-10-31), after Osman's review:** five steps in this order: (1) the Mushaf load leaves the splash path, with the reader waiting for the data; (2) words on demand from words DBs rebuilt with `id INTEGER PRIMARY KEY`, a chunk read as one joined string, a streaming read for the verse-units build; (3) the verse index and the page lines generated at build time (replaces the query cache); (4) the line-fit store keyed on the update id and a format constant; (5) one restore state machine with `onFirstContent` on every surface. It carries a `develop` baseline (`9271fb3`, A10s and Pixel 3, 10 launches each). This branch took two of the changes at once: the DB rebuild (`eb0a6327`) and the joined-string read (`8b34784c`); the reading view's restore signal (`898b9f8b`) closes the gap Osman named. Steps 3–5 stay in their revision-1 form here until the upstream code PRs land.

| Galaxy A10s, release, median of 10 (min–p90) | `develop` | This branch (full mode) |
|---|---|---|
| Cold launch to Home/Listen: the splash hides | 13.95 s (13.88–14.05) | 4.04 s (4.01–4.23) |
| Restore launch, Hafs: the user sees the page | 15.22 s (14.59–15.80) | 5.94 s (5.62–7.60), n=8 |
| Memory with the reader open → after 40 page turns | 417 → 713 MB | 322 → 393 MB |
| A chunk read (2,048 ids) | — (all words at load) | 8–54 ms (row objects: 119–151 ms) |

## 10. Owner decisions (accepted 2026-10-27)

1. **The threshold:** below 3 GiB of RAM as reported, or no 64-bit ABI. This includes most 3 GB phones, about 13% of tagged Android users.
2. **Automatic is on by default** for those phones. Settings → Lite mode can force it on or off.
3. **The name is "Lite mode".** The 10 strings go to the Arabic review (section P of `planning/pass-c/arabic-review/ui-strings.csv`, rows 377–386). The Arabic in the app is generated from that file, as for every other `qariah` string.
4. **Android only.** iOS has no measured low-end cohort.
5. **All four "every phone" changes of section 9 apply to all users now** (section 5b).
6. **Upstream:** offer the "every phone" changes to Bayaan after a Qariah beta has them. That is a later owner decision; nothing goes upstream from this PR.

## 11. How Lite mode evolves (recommendation, 2026-10-29; done the same day, see 11b)

**Keep Lite mode, but make it smaller.** The per-page load fixed the Mushaf part of the slow-phone problem for every phone. What still separates Lite from full mode on the A10s is drawing (section 7g): full mode scrolls Listen with 73–75% janky frames and spends 5.3 s of JS when the full player opens. Those costs come from the visual design, not from data, so removing Lite mode now would make the app slow again on 2 GB phones.

1. **Retire the Mushaf parts of Lite mode** (the per-page load makes them unneeded):
   - Give Lite users the reader restore at launch back. In full mode on the A10s the restore took 9.1 s after a relaunch, and most of that is the cold start.
   - Replace the 14-day Mushaf record and the 3 s preload with one rule for every phone: the verse index loads after the splash (about 2 s, mostly native work, a few MB).
2. **Move one start-up option to every phone after a check on the Pixel 3 and the iPhone:** `singlePassReveal` (−1.3 s on the A10s). It only drops a second render of the whole tree before the splash hides.
3. **Keep these in Lite mode only:** flat cards and no shadows, photos without a fade and in 16-bit colour, still bars, the Lite player text card, and `firstScreen`. They save GPU and JS work that only slow phones feel, and they change the look. The flat tint is a stronger colour than the full-mode gradient (see the screenshots); a softer tint is a small change.
4. **To remove Lite mode later**, make those drawing costs small for everyone: gradient backgrounds as pre-drawn images instead of SVG meshes, no card shadows, the full player's verse text drawn after the player opens, and the animated bars only on screens that need them. That is a design project with the owner, not an engineering switch.

## 11b. The smaller Lite mode (done 2026-10-29, build 3770)

The owner accepted section 11, points 1 to 3.

**What changed:**
- `app/_layout.tsx`: Lite mode restores the reader at launch again. `singlePassReveal` applies to every phone, for an onboarded launch whose last screen was not the reader; a launch that restores the reader keeps the old path (the splash waits for the push), so Listen never flashes before the reader.
- `services/qariahBoot.ts`: every phone loads the Mushaf data after the splash; Lite mode waits 3 s more for its first screen. A Mushaf screen opened sooner starts the load itself (`hooks/useLiteOnDemandData.ts`, Lite only).
- The 14-day Mushaf record is gone (`services/lite/liteMode.ts`, `startMushafDataLoad.ts`). `LiteOption` is now only `firstScreen`.

**Results:**

| Measure | Before (3768) | After (3770) |
|---|---|---|
| A10s, full mode (Lite forced Off), cold start on Listen (5 runs) | 6.62 s | **5.39 s** |
| Pixel 3, full mode, cold start on Listen (5 runs) | 2.71 s | **2.38 s** |
| A10s, Lite, cold start on Listen (5 runs) | 4.73–4.9 s | 4.82 s (no change) |
| A10s, Lite: a reader restore at launch, until the reader controls show (2 runs) | no restore in Lite | 10.5–10.9 s |
| A10s, Lite regression | 12/13 (`mushaf-session-restore` failed by design) | **13/13** |

**Tests on build 3770:** A10s (Lite) smoke 4/4 and regression 13/13; Pixel 3 (full) 4/4 and 13/13; emulator (full) 4/4 and 13/13; iPhone 15 Pro 22/22 (smoke, the 16 regression flows, QP-07, QP-08). Local CI at `654bd80d`: all 7 gates pass.
