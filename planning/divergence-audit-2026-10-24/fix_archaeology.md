# Fix archaeology (id prefix FIX)

- **Area:** cross-cutting, by commit. Range `upstream/develop..HEAD` (`5a813e23..11f77f38`).
- **Commits examined:** 1,106 non-merge commits listed. 410 match the fix keywords. 188 of those touch at least one file that exists at `upstream/develop` (the "kept" set). I also read 17 fix commits that touch only `patches/` or `modules/` (they patch inherited dependencies), scanned the subjects of the 186 other commits that touch upstream files, and read the bodies of 12 sprint squash commits (#49, #191, #251, #250, #155, #38, #40, #64, #73, #62, #47, #26).
- **Commits classified:** 188 of 188 kept commits (Appendix). Plus the 17 patch/module commits and 6 fixes found in squash bodies.
- **Total diverged lines in M files (whole repo, for reference):** +11,956 / −2,287. This report gives sizes per candidate.
- **Upstream drafts that already exist, unsent:** `planning/upstream-drafts/sprint-45/237-remove-from-queue.md` (branch `upstream-draft/s45-237`), `235-clear-cache.md` (`upstream-draft/s45-235`), `218-early-play.md` (`upstream-draft/s45-218`), `planning/upstream-drafts/sprint-48/mock-expo-sqlite-cleanup.md`. None of the three branches is an ancestor of `upstream/develop`.

Class count over the 188 kept commits (primary class of each commit): in a FIX-U group 85 (78 GENERIC-FIX, 5 seam-completion with no Bayaan-user impact, 1 fix to Qariah's own code that travels with its group, 1 comment-only), REVERT / ADOPT-UPSTREAM 2, already SENT upstream 13, REVERTED or GONE in Qariah 7, QARIAH-ONLY 76, mixed/other 5 (test infra, seam consumer, no upstream consumer, two mixed squash commits). The 85 group into 27 upstream candidates (FIX-U1…U27). Section B has 9 simplifications (FIX-S1…S9).

## A. Upstream candidates (ranked by Bayaan impact, then effort)

Rank rule: crash/data loss > freeze/ANR > broken feature > a11y > cosmetic > dev-only. "Proof" = what upstream code does today at the same place.

| Rank | id | Qariah commits | Files | Bug (one line) | Upstream still broken: proof | Bayaan impact | Depends on Qariah code? | PR group | Size | Conf. |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | FIX-U9 | `62335a37` fix(skia): dispose paragraphs after the UI queue drains (#458) | `utils/skiaDeferredDispose.ts` (A, 145), `components/mushaf/skia/SkiaLine.tsx`, `QuranView/SkiaVerseText.tsx`, `QuranView/WBWVerseView.tsx` | iOS fatal "Attempted to access a disposed object" when the Mushaf rotates: a cleanup frees SkParagraphs while a queued UI-thread draw still holds them. | Upstream disposes synchronously in the effect cleanups (`SkiaLine.tsx:270,324`, `SkiaVerseText.tsx:275`, `WBWVerseView.tsx:251,600`) AND remounts every line on rotation (`main.tsx:613` `orientationKey`, from Qariah's #312). Both ingredients are upstream. | Crash (iOS, rotation). | No. Only the `// Qariah #458` comments. | PR-I | ~170 + 108 test | Med. Bug: high. Fix: Qariah issue #458 is still open; no recurrence check on build ≥2013 yet (`docs/operations/triage-state.md:60`). |
| 2 | FIX-U12 | `280d02f6`, `164d16af`, `3b556527`, ErrorBoundary part of `14841fe2` (#455) | `components/ErrorBoundary.tsx` (+176/−9), its test | A root render crash shows a white screen with an unstyled one-line text, no exit, and no Sentry event. | Upstream `componentDidCatch` only calls `console.error`; `render()` returns a bare `<View><Text>`. | Crash class that is unreportable and unrecoverable (force-quit needed). | 3 keys in the `qariah` namespace (`errorBoundary.first/repeat/reference`). Move them to upstream `home:errorBoundary.*`. Sentry is upstream. | PR-L | ~185 + test | High |
| 3 | FIX-U22 | `9c282175` fix(ios): guard MMKV App-Group container init (#69/QARIAHV2-P) | `patches/react-native-mmkv+4.2.0.patch` (A, 22) | `getAppGroupDirectory()` throws when the App Group container is not available at early init, so every module-level `createMMKV()` crashes boot. | Upstream `ios/Bayaan/Info.plist:5` sets `AppGroupIdentifier`, and its lockfile pins mmkv 4.2.0, so the same code path runs. | Boot crash on the affected devices. | No. | Send to `react-native-mmkv`, offer to Bayaan as a patch | 22 | Low-med. The crash device may have lacked the App Group because of Qariah provisioning (see TECH_DEBT #289). Not proven for Bayaan. |
| 4 | FIX-U7 | `b1e3b3f2` (PR #208, QARIAHV2-J 27 users), B3 part of `9dc108a8` (S30, TECH_DEBT #117) | `components/SurahItem.tsx`, `components/player/v2/PlayerSheet.tsx`, 9 call sites of `useRecentlyPlayedStore()` (`loved.tsx`, `RandomRecitationHero`, `ReciterDownloadsList`, `ReciterProfile`, `SystemPlaylistDetail`, `TabletPlayerReciterColumn`, `useReciterSelection`, `BrowseReciters`, `RecitersView`) | Play-tap JS freeze: every SurahItem re-renders on each `updateQueue`; the hidden PlayerSheet mounts the full Skia QuranView on each play; whole-store `recentlyPlayedStore` subscribers re-render on every progress tick. | Upstream `SurahItem.tsx:97-99` subscribes to the whole `queue.tracks`, `currentIndex` and `playback.state`. Upstream `PlayerSheet` renders `PlayerContent` at every `sheetMode`. `git grep "= useRecentlyPlayedStore();"` finds 9 sites upstream, 0 in Qariah. | Freeze (3–20 s on long reciter lists). Osman asked for the SurahItem version on 2026-10-05 (TECH_DEBT #238). | No. | PR-G | ~60 | High |
| 5 | FIX-U15 | `711c0814` (#102), car parts of `c1413e52`, `4502c83d` (#105, deep-link replay) | `services/AppInitializer.ts`, `services/initTimeout.ts` (A, 47), `hooks/useSplashRevealWatchdog.ts` (A), `app/_layout.tsx`, `services/car/CarSnapshotService.ts`, `services/diagnostics/deepLinkColdStartReplay.ts` (A, 184) | Boot can hang on the splash forever: unbounded awaits in the service-init loop and an unbounded mushaf-restore gate; the car snapshot builds a large JSON in every cold start; a car setup throw fails the boot; a cold deep link is lost on a slow boot. | Upstream `AppInitializer.ts` has no timeout around its awaits (only `Promise.allSettled`, which absorbs rejections, not hangs); `appBoot.ts` watchdog only reports; `CarSnapshotService` writes at once; `startCarIntegration()` has no try/catch; `_layout.tsx` returns null until `appIsReady` and replays no initial URL. | Freeze at boot (field data: OnePlus 8 Pro, Xiaomi, Samsung A35). | Sentry tags and `boot_*` telemetry: strip. `useSplashRevealWatchdog` is Qariah-only: port its force-reveal part. | PR-O (split the deep-link replay into its own PR) | ~250 | Med |
| 6 | FIX-U6 | event-driven `waitForLoaded` part of `e7643ad1`; `189a8fe8` (QP-07) must travel with it | `services/audio/ExpoAudioService.ts` | `waitForLoaded()` polls `player.isLoaded` ~110 times; each read is a synchronous JSI round trip to the main thread (`runBlocking`). | Upstream `waitForLoaded()` still has the two poll loops (`Phase 1`/`Phase 2`, 50 ms). | Possible JS-thread stall at play on slow devices. Not proven: the Redmi fix that mattered was the backdrop gate (upstream #308). | No. | PR-F | ~120 | Low-med |
| 7 | FIX-U3 | `0daa40d1`, `4a2f2a9d`, `8c13a7a2` (#235) + part 2 of #218 from `27a13a71` | `services/player/store/playerStore.ts`, `services/audio/ExpoAudioService.ts`, `services/audio/LockScreenService.ts` | Settings → Clear cache leaves audio playing with no player UI and no lock-screen control, and then every later play fails until a restart. | Upstream `ExpoAudioService.cleanup()` sets `this.player = null` and does not pause; `ExpoAudioProvider` calls `setPlayer()` once, on mount (`[player]` effect); `clearPlayerCache()` (`services/player/utils/storage.ts`) calls `playerStore.cleanup()`. | Broken feature: playback dead after Clear cache. | No (draft B strips telemetry). | PR-B = draft B + the `cleanup()` keeps-player change | ~80 + tests | High |
| 8 | FIX-U4 | `ef9c53ff` (#237) | `services/player/store/playerStore.ts` | A `removeFromQueue` that supersedes a loading skip leaves `trackLoading` true and state `'loading'`: the full-player controls go dead. | Osman found and described this exact defect in his #315 approval (2026-10-05). Upstream `removeFromQueue` still clears only `queueLoading`. | Broken feature (dead controls). | No. | PR-A = draft A | ~40 + test | High |
| 9 | FIX-U8 | `4bec7253` (QP-08) | `patches/react-native-screens+4.29.0.patch` (A, 84), `patches/README.md`, `patches/__tests__/react-native-screens-tab-selection.test.ts` | On iOS 26.1+, a mount transaction between `shouldSelectTab` and `didSelectTab` drops the tab selection; expo-router then gives the visible tab `pointerEvents:'none'`. | Upstream pins `react-native-screens ~4.29.0`, has no RNS patch, and uses `NativeTabs.BottomAccessory` (`app/(tabs)/_layout.tsx`), whose change triggers the transaction. | Broken feature: a tab ignores all taps after a mini-player change. | No. Backport of RNS PR #4862 (in 4.30.0). | PR-H (or tell Osman to bump RNS to ≥4.30.0) | ~90 | High |
| 10 | FIX-U2 | `d16b73bb`, `74188fc8`, `3885b659` (#218 part 5) | `ExpoAudioService.ts`, `playerStore.ts` | A play tap before `setPlayer()` returns at once and the store writes `'playing'`: Pause shows, no audio. | Upstream `play()` returns when `!this.player`; `playerStore.play()` writes `'playing'` after any `play()`. | Broken feature on cold start. | No (draft C). | PR-C = draft C | ~120 + 22 tests | High |
| 11 | FIX-U1 | `4ea6b899`, `27a13a71`, `ec26f576` (#218 parts 1, 3, 4) | `ExpoAudioService.ts`, `services/player/utils/restoreSession.ts` | The boot restore load runs on a 100 ms timer before the provider injects the player, so `loadTrack` throws "Player not set": the mini player shows the track, a tap plays nothing. | Upstream `_layout.tsx:470` renders `ExpoAudioProvider` only after `appIsReady`; `restoreSession` (inside `bootApp`) schedules `loadAudioInBackground` on `setTimeout(…,100)`; upstream `loadTrack` throws when `!this.player` (its `waitForPlayer` is used only by `services/car`). | Broken feature on cold start (proved on a Pixel 3 forced-order release build). | No. Not drafted yet. | PR-D (stack on PR-B and PR-C) | ~200 + tests | High |
| 12 | FIX-U11 | `51ad326a` (#281), `e5359b24` (#282), `78ad0959` | `app/mushaf/[page].tsx`, `app/quran/[surah].tsx`, `app/mushaf.tsx`, `store/mushafNavigationStore.ts`, `components/mushaf/ReaderLinkRedirect.tsx` (A, 33), `hooks/useReaderLinkPage.ts` (A), part of `components/mushaf/main.tsx` | A widget or App Link to the reader, with the reader open, stacks a second reader (Back shows the first) or leaves the open reader on its old page. | Upstream `app/mushaf/[page].tsx` and `app/quran/[surah].tsx` hand off with `<Redirect>` (a replace), and `MushafViewer` reads its page only on mount. | Broken feature (widgets, App Links). | No. | PR-K | ~180 + tests | High |
| 13 | FIX-U5 | `2c88098a`, `735d5112`, `5a9f8bd9`, `815b28af` (#271); `33634c36` and `911c44c9` (#285) | `ExpoAudioService.ts`, `playerStore.ts`, `restoreSession.ts`, `ExpoAudioProvider.tsx`, `services/widgets/handleWidgetCommand.ts` | A load that fails (offline, CDN error) is still recorded as the held source, so Play shows Pause with no audio and never reloads; the restore saves position 0 while its seek runs; a cold widget Play reloads a held source on Android. | Upstream `loadTrack` sets `currentUrl = url` and `'ready'` after the 5 s wait whatever the result; upstream `play()` never reloads; upstream provider writes `status.currentTime` during the restore seek; upstream widget command reloads when `getIsLoaded()` is false (also while Android buffers). | Broken feature (silent playback failure). | `notePlayback*` telemetry: strip. Needs PR-D's load generation. | PR-E | ~300 + tests | Med |
| 14 | FIX-U13 | `b0e60d90` (#315), `22e92b83` (#314), `d63d6ae7` + `81c8304d` | `components/mushaf/pagerDirection.ts` (A, 32) + 13 lines of `main.tsx`; `components/listen/RtlRowFlatList.tsx` (A, 115), `components/listen/rowItemLayout.ts` (A, 69), `components/RecitersView.tsx`; `i18n/qariahIosLanguage.ts` (A, 150), `i18n/language.ts`, `modules/qariah-memory/ios/QariahMemoryModule.swift` | (a) After a device-language change, the reader pager runs against the native direction for one launch: blank page, wrong swipe direction. (b) In RTL on iOS first launch, Listen rows open at their last card. (c) On iOS with an English device and Arabic app, UIKit aligns Arabic text left. | (a) Upstream `main.tsx:1239,1296` `inverted={!isRTL}` from the app language. (b) Upstream rows are plain horizontal FlatLists with no RTL start offset. (c) Upstream `i18n/language.ts` calls `forceRTL` only; no `AppleLanguages`. | Broken RTL behavior for Arabic users (upstream ships Arabic since 2026-10-12). | (c) needs a native setter: Qariah put it in its own `qariah-memory` module; for upstream, put it in `modules/bayaan-restart`. | PR-M (a and b first; c separate) | a ~45, b ~200, c ~200 | a, b: Med-high. c: Med |
| 15 | FIX-U18 | `84e8bdbf` (#258), `436745a0` (#295), `0198540b` + `fbaa2552` (#262) | `components/player/v2/PlayerContent/QueueList.tsx`, `PlayerContent/index.tsx`, `MiniPlayer`, `FloatingPlayer`, `TabletDockedPlayer`, `utils/trackArtworkUrl.ts` (A, 26), `components/TrackItem.tsx` | The queue remove control is pushed off screen; the top bar and controls cover the first and last queue rows; mini players and queue rows show the person icon for a reciter with only a remote photo. | Upstream `QueueList.tsx:262-289` puts `TrackItem` (no flex) and the remove `Pressable` in one row; `listContent` has fixed padding; upstream `MiniPlayer.tsx:69` passes only `reciterName` to `ReciterImage`. | Broken feature (cannot remove a queue item). | No. | PR-P | ~120 + tests | Med-high |
| 16 | FIX-U17 | ContinuousListView part of `928517c9` / `3b89ae3b` (#55, TECH_DEBT #124) | `components/mushaf/reading/ContinuousListView.tsx` (+44/−2) | Translations/list view opens past ayah 1 (FlashList v2 `initialScrollIndex` mis-lands before measurement). | Upstream has only `initialScrollIndex`, no deferred re-scroll (same class as the upstream QuranView fix). | Broken feature (wrong start position). | No. | PR-R | ~40 | Med. Overlaps open upstream #357. |
| 17 | FIX-U14 | `326aab78` (#358), `ec91aaf5`/`432d7ccb`/`69d85ef4` (#349), `65e53cd4` (#475), `be244ce7`/`65b73292` (#265), `5365375f` (#274), `421bb4d5` (#275); rotation stage `ba923c25`, `bfee1e24`, `5e8c62ea`, `f01d550d`, `6b7106f2`, `36c96c48` (#272, TECH_DEBT #268) | `components/mushaf/constants.ts` (+189/−15), `reading/ReadingPageView.tsx` (+64/−12), `components/BackButton.tsx`, `skia/SkiaPage.tsx`, part of `main.tsx` (+278/−133 total), `modules/rotation-stage/` (A), `MushafRotationStage.tsx` (A) | Phone landscape: pages 1-2 blank (block centred below the fold), words under the sensor housing, labels cut, List page portrait-sized, back arrow covered; iPad: window resize jumps pages; iOS rotation draws incoherent frames. | Upstream `getMushafLayout` has no landscape side inset; `ReadingPageView` sizes from module-load `SCREEN_WIDTH`; `BackButton` adds the inset twice; list keys use orientation only. Osman's 2026-10-12 commits (`699dccb5`, `0f51eff1`) do not touch these. | Broken feature in landscape (phones, iPad). | `rotation-stage` is a Qariah native module (no brand). | PR-N1 (layout fixes), PR-N2 (rotation stage + `pageForSpread`, per TECH_DEBT #268) | N1 ~350, N2 large | Med |
| 18 | FIX-U21 | S24.1 in `73c93b26`; denial handling in `10506c3e` (#104) | `services/audio/ExpoAudioProvider.tsx` (~30 lines) | Android 13+ never asks for `POST_NOTIFICATIONS`, so the media foreground-service notification may not post and some OEMs stop playback. | Upstream merges the permission from the `expo-notifications` library manifest but never calls `requestPermissionsAsync` (`utils/notificationUtils.ts` has no importer). | Background playback stops on some OEM phones. | `useBackgroundPlaybackStore` (Qariah #104): cut it, keep only the request. | PR-V | ~30 | Low-med. Android 13 exempts media-session notifications; Sprint 33 found battery restriction is the main kill cause. |
| 19 | FIX-U20 | `0f03d322`, `26d5839b` (#329) **sent as upstream #380 (open, no review)**; `f2ebfc6a` | 17 persisted stores; `services/mushaf/MushafPreloadService.ts` (+44) | A failed hydrating read lets the next write overwrite user data; a failed `mushaf-settings` read leaves the Mushaf on a spinner forever. | #380 is unmerged. Upstream `waitForSettingsHydration()` has no exit when `hasHydrated()` stays false. | Data loss (full-device field data, QARIAHV2-20). | `f2ebfc6a` works alone (timeout), and is better with #380. | #380 + PR-R2 (preload timeout) | 44 + test | High (data loss), Med (spinner) |
| 20 | FIX-U24 | `54797bfe`, `e68eeec7` (TECH_DEBT #171, #257) | `app/mushaf.tsx` (+47/−6) | The Mushaf screen reads `digitalKhattDataService.initialized` in render without a subscription: it can stay on the spinner. | Upstream `app/mushaf.tsx:69` plain read. | Rare for Bayaan: the trigger (`deferMushafPreload`) is Qariah's. | No. | PR-R2 | ~40 | Low |
| 21 | FIX-U10 | `ee603a22`, `3eddfed3`, `9d5c163d`, `21117617`, `c622ccc5`, PlayerSheet part of `b965c25b`, `139b8db1` | `PlayerContent/ControlButtons/index.tsx`, `PlaybackControls/Controls.tsx`, `PlaybackControls/ProgressBar.tsx`, `PlayerContent/Header.tsx`, `PlayerContent/TrackInfo.tsx`, `PlayerSheet.tsx`, `browse/BrowseReciters.tsx`, `MushafSettingsContent.tsx` | VoiceOver/TalkBack read no name for 13 full-player controls; the gorhom sheet and a `TouchableWithoutFeedback` each collapse their content into one element; WBW checkboxes have no label; the iOS slider label never reaches VoiceOver. | Upstream files have no `accessibilityLabel`/`testID` on those controls; upstream `PlayerSheet` and `BrowseReciters` have no `accessible={false}`. | A11y (blind users cannot use the full player). | 7 new keys are in the `qariah` namespace: move them to upstream `player`/`common` keys (en + ar). | PR-J (add `BottomSheetModal` `accessible={false}`: upstream has no consumer, so zero risk) | ~160 + 430 test | High. Overlaps open upstream #389 (PlayerSheet). |
| 22 | FIX-U23 | `e2086ce8` | `store/timestampStore.ts` (+19/−1) | The Follow-Along registry reads the raw `has_timestamps` flag, not `timestampFetchService.hasSource()`, so RFC-019 local coverage never shows. | Upstream `timestampStore.ts` still tests `rewayat.has_timestamps`; `hasSource` exists upstream (`TimestampFetchService.ts:75`). | None for Bayaan users (default provider is empty). Fixes upstream's own seam. | No. | PR-S | 19 + test | High |
| 23 | FIX-U27 | `1daf3302`, `e74ba9de`, `945d548c`, `b7045d5e`, `0d9bc2d1` | `ExpoAudioProvider.tsx`, `app/adhkar-playing.tsx`, `app/(tabs)/(a.home)/adhkar/_layout.tsx`, `services/car/CarSnapshotService.ts`, `services/AppInitializer.ts` | With `featureFlags.adhkar` or `userUploads` off, the adhkar engine still starts, adhkar links still open the hidden stack, and the car snapshot still opens the uploads DB. | Upstream flag gates do not cover these sites. | None for Bayaan users (flags on). Completes the upstream flag seam; retires ~80 inherited-file lines in Qariah. | No. | PR-T | ~80 + tests | High |
| 24 | FIX-U19 | `4d77e494` (#421) | `components/player/v2/MiniPlayer/index.tsx` | On iOS 26 the mini-player row sits low in the accessory and clips the artwork. | Upstream `styles.row` has no `flex: 1` (paddingTop 8 / paddingBottom 20) inside a fixed-height accessory frame. | Cosmetic (iOS 26). | No. | PR-W (coordinate with open upstream #389) | 1–4 lines | Med-high |
| 25 | FIX-U25 | `e64bac9b` (#320); `330c3b68`; `661a49b3`; `wikipediaNames` part of `02a0c2f5`; `0f1e16a2`; `ebfa964d`; `7a3c6bdd`; `forceDarkAllowed` part of `e7643ad1` | `ReciterProfile.tsx` + `NavigationButtons`; `WhatsNewOnboarding/*`; `BrowseReciterCard.tsx`, `ActionButtons`; `credits.tsx`; `CommunityReflectionsContent.tsx` + `utils/openExternalUrl.ts` (A, 39); `(d.settings)/_layout.tsx`, `(a.home)/_layout.tsx`; `app/_layout.tsx` + scrub helper; `android/.../styles.xml` | Long reciter name under the share icon; iPad intro button outside the card; Arabic labels cut; "CC BY-SA ٤.٠"; a declined `openURL` is a dead tap; dead `Stack.Screen` routes (`account`, 8× `settings/*`) warn; PostHog `Application Opened` keeps launch-URL query strings; MIUI force-dark cost. | Each upstream file still has the old code (checked: `account` at `(d.settings)/_layout.tsx:60`, `settings/*` at `(a.home)/_layout.tsx:47-…`, bare `Linking.openURL` at `CommunityReflectionsContent.tsx:159`, no `before_send` in the PostHogProvider, `captureAppLifecycleEvents` defaults on). | Cosmetic / noise / preventive privacy (upstream has no OAuth redirect yet). | `openExternalUrl` uses a `qariah` string; styles.xml edits need a config plugin because upstream runs `expo prebuild --clean`. | PR-Q (stability noise), PR-X (cosmetic) | ~250 total | Med |
| 26 | FIX-U16 | `ee986352` (#54), keep-awake/SystemUI part of `928517c9` (TECH_DEBT #123) | `app/_layout.tsx`, `app/mushaf.tsx`, `components/mushaf/main.tsx` | OEM-killed Activity makes `ScreenOrientation.lockAsync/unlockAsync`, `SystemUI.setBackgroundColorAsync` and `useKeepAwake` reject unhandled. | Upstream `_layout.tsx:80,215,303`, `mushaf.tsx:107-110`, `mushaf/main.tsx:536` call them bare. | Sentry noise, no user effect. | No. | PR-Q | ~15 | High |
| 27 | FIX-U26 | `fcbc43a7` (#254); `a5ea5e1a` (#317, draft exists); `8124ab76`, `6496c0a3` | `tsconfig.json`; `test-utils/mockExpoSqlite.ts` + 5 tests; `scripts/generate-version.js` | `tsc` runs out of heap with `ios/Pods` present; each Jest run leaves ~1 GB in `$TMPDIR`; the version derive depends on the cwd and takes the nearest prerelease tag. | Upstream `tsconfig.json` excludes only `node_modules`; upstream mock never removes its folders; upstream `generate-version.js` uses `execSync` relative to cwd. | Developers only. | `scripts/rewayah/sources` entry is upstream too. `VERSION_CODE_OFFSET` is Qariah-only: do not send. | PR-U | ~80 | Med |

### Proposed upstream PR groups (send order)

1. **PR-A** (draft A, #237), **PR-B** (draft B, #235 + `cleanup()` keeps the player), **PR-C** (draft C, #218 part 5). The drafts merge cleanly with each other (`git merge-tree --write-tree`, 2026-10-13). Osman asked for PR-A's fix himself.
2. **PR-G** store-subscription narrowing (Osman asked for SurahItem).
3. **PR-H** RNS patch, or ask Osman to bump RNS to 4.30.0.
4. **PR-I** Skia deferred dispose.
5. **PR-L** ErrorBoundary.
6. **PR-D** boot restore order, then **PR-E** load-error handling (needs PR-D), then **PR-F** event wait + QP-07.
7. **PR-K** reader links, **PR-P** queue list, **PR-J** a11y (after #389 lands), **PR-M** RTL.
8. **PR-O** boot bounds, **PR-R/R2** list scroll + preload timeout + DK readiness, **PR-S** timestamps, **PR-T** flag completeness.
9. **PR-N1/N2** Mushaf landscape and rotation stage (large; TECH_DEBT #268 has the plan).
10. Small: **PR-Q**, **PR-W**, **PR-X**, **PR-U**, **PR-V**.
11. Third-party, not Bayaan: `@bacons/apple-targets` (`0dd59fdf`, TECH_DEBT #294) and `expo-share-intent` (`845839d4`, `1506fea5`). Both bugs occur only with `prebuild --no-clean`; upstream runs `--clean`, so Bayaan users get nothing. The MMKV patch also belongs in `react-native-mmkv`.

Pacing note: 4 Qariah PRs are open upstream (#380, #362, #363, #317). The S29 rule says more than ~6 strains review. Send in the order above, two or three at a time.

### Closed-unmerged Qariah PRs upstream

| PR | Why closed | Resend? |
|---|---|---|
| #273 font-load race | Closed 2026-05-24, but its content is upstream: `hooks/useMushafFontMgr.ts` with `loadError` exists at `upstream/develop`, and #277 (merged) calls itself the follow-up. | No. Nothing is lost. |
| #279 RFC-014 doc | Osman closed it for #285, which merged the doc with the code (`playerMushafScrollBehavior`). | No. |
| #253 theme color overrides | Withdrawn after Osman's review (no `primary`, no RFC). | No. Qariah no longer changes the JS theme files (only native splash colors). |
| #254 tab label overrides | Withdrawn: labels without icons, module-load resolution. | Not as it was. Labels need no upstream change now: move Qariah's "Listen"/"Mushaf" into `i18n/overrides/<lang>.json` for `common:tabs.home` / `tabs.surahs` (FIX-S8). Only the tab icon still needs a seam. |

## B. Simplify downstream

| id | Class | What to do | Files | Lines retired | Risk | Conf. |
|---|---|---|---|---|---|---|
| FIX-S1 | ADOPT-UPSTREAM | Drop Qariah's #364 per-prop overrides (`screenWidth`, `contentWidth`, `baseLineHeight`, …) and the `widestRef` cache shape. Use upstream's required `metrics` prop and its `fontSize`-by-content-width cache from Osman's `699dccb5` (2026-10-12). Keep `centerShortPages` (#358) and `onDraw` (#272) only if a test still needs them. Qariah passes BOTH `metrics` and the overrides today (`main.tsx:315-328`). | `components/mushaf/qcf/QCFPage.tsx` (+118/−21), `services/mushaf/QCFLayoutCacheService.ts` (+14/−3), `services/mushaf/qcfFontSizing.ts` (A), `main.tsx` (~7) | ~120 | Re-check QCF page size in landscape and iPad. Cache schema goes back to upstream's v2 key. | High |
| FIX-S2 | REVERT | Revert the #270 spacing (16/12/12, gap 12) in both mini players. Its reason was the ✕, which Qariah removed (`55405337`), and Qariah told Osman on #315 that it reverted the spacing for that reason. Keep the #421 `flex: 1` and the symmetric vertical padding in `MiniPlayer` (FIX-U19). | `MiniPlayer/index.tsx`, `FloatingPlayer/index.tsx` | ~8 + comments | A small visual change back to upstream. | High |
| FIX-S3 | REVERT | Restore upstream's comment text where Qariah only rewrote comments on code that upstream merged from Qariah: mini-player a11y comments (#315), PlayerSheet backdrop comment (#308), QuranView RFC-014 comments (#285). | `MiniPlayer`, `FloatingPlayer`, `PlayerSheet.tsx`, `QuranView/index.tsx` | ~55 | None (comments only). | High |
| FIX-S4 | REVERT | Revert the lint-only edits (`fontFamily: string =` → `fontFamily =`, `let` → `const`). The `90aac5d9` revert of the S14.3 lint cleanup missed this file. | `services/mushaf/JustificationService.ts` (+5/−5) | 10 | None. | High |
| FIX-S5 | ADOPT-UPSTREAM (when #380 merges) | Replace `services/storage/hydrationGuardedStorage.ts` with upstream's `utils/guardedJSONStorage.ts` in the 17 stores. | 17 store files, 1 Qariah module | ~70 | Parity check of the failure behavior. | Med (depends on #380) |
| FIX-S6 | REVERT (after PR-A…F merge) | Take upstream's player files. Keep the telemetry calls (`notePlayback*`, `diagBreadcrumb`) behind a hook (MOVE-OUT). | `ExpoAudioService.ts` (+357/−54), `playerStore.ts` (+299/−20), `restoreSession.ts` (+226/−32), `LockScreenService.ts` (~40 of +60/−16) | ~800 | Only after the upstream merges. | Med |
| FIX-S7 | REVERT (doc) | Close TECH_DEBT #135 (mailto robustness PR): upstream no longer has any `mailto`/`canOpenURL` code. Same for #123/#124 rows: fold them into PR-Q/PR-R instead of separate PRs. | `TECH_DEBT.md` | 0 code | None. | High |
| FIX-S8 | SEAM-CONSUMER move | Tab labels through `i18n/overrides` instead of edits in `app/(tabs)/_layout.tsx` (3 copies of the labels). The icon edit stays. | `app/(tabs)/_layout.tsx` (+27/−15) | ~20 | None. | Med |
| FIX-S9 | Upstream-to-retire | `BottomSheetModal.tsx` (+30/−2: #267 mount gate, `accessible={false}`) has no consumer upstream. Send it with PR-J (zero risk for Bayaan) to retire the lines. | `components/BottomSheetModal.tsx` | 32 | None for Bayaan. | Med |

## C. Keep (justified)

- **Telemetry and diagnostics** (`playbackHealth`, `diagBreadcrumb`, boot sentinel, stall buffer, Sentry per-process cap `6623aab0`, Sentry filters): Qariah observability. Move the call sites behind hooks when the player files revert (FIX-S6).
- **Notifications, catalog, version offset, QF notes/posts, v1 restore, share domain, branding, archive scripts:** Qariah product or infrastructure (Appendix rows marked QARIAH-ONLY).
- **Reciter-profile single-tab gate** (`cae7bb06`, `1c01970a`): the trigger is Qariah's `userUploads=false`. Upstream always adds an `uploads` tab (`ReciterProfile.tsx:862`), so `tabs.length >= 2` there. Weak keep: it could also go upstream as robustness, but no Bayaan user can hit it.
- **Hooks-before-flag-guard fixes** (`2dea30c2`, `bef98c61`): they fix Qariah's own flag guards; upstream has no guard on those screens.
- **Settings back arrow** (`eda2bb4f`): fixes a Qariah-only arrow.
- **Arabic catalog names on players and lock screen** (`e786ef7c`, `c3c69e22`, `17e07fb8`): need Qariah's catalog Arabic fields.
- **MushafSettings #234 always-render section** (in `49d4c6bd`): a product choice, not a bug fix. Upstream FR at most.
- **Android boot-splash module** (`1f6023f2`, `modules/qariah-boot-splash`): not proven to cut ANRs (vc2027 1.01% vs 1717 0.83%, p = 0.80, `planning/android-anr-boot-stall-rca-2026-10-24.md`). Do not send yet.
- **`key={currentSurah}` and the catalog-init memo dependency in QuranView** (`6f64a6f8` residue): the catalog dependency is Qariah's async catalog; the key fix has no proof. Weak keep.

## D. Coverage by commit

- 1,106 commits listed; 410 keyword matches; 188 kept and classified one by one (Appendix); 17 patch/module fix commits classified (`9c282175` FIX-U22; `38716f4b` expo-audio runBlocking patch: upstream adopted the same patch; `f3f7d573` RNS 4.23 KVO patch: gone with RNS 4.29; `0dd59fdf`, `845839d4`, `1506fea5`: third-party; rotation-stage and boot-splash module commits: FIX-U14 / keep).
- Per-commit mapping: Appendix below.

## E. Notes for the adversarial reviewer

- **FIX-U9 efficacy is unverified.** The bug pattern is clearly upstream. The fix has not been confirmed in the field (issue #458 still open). Ask for a Sentry check of `QARIAHV2-3X` on builds ≥2013 before you send it.
- **FIX-U22 (MMKV) may be Qariah-caused.** The crashing build may have lacked the App Group entitlement (TECH_DEBT #289 fixed the beta App Group later). I did not prove that Bayaan can reach the throw.
- **FIX-U6 is not a proven freeze fix.** The Redmi retro (`planning/redmi-play-freeze-investigation.md:3`) says the event wait was kept "as a strictly-safer pattern". Rank it low. QP-07 (`189a8fe8`) fixes a defect of the event wait itself, so it only travels with FIX-U6.
- **FIX-U21 evidence is weak.** S24 never got device confirmation; Android 13 exempts media notifications; Sprint 33 found battery restriction is the main cause.
- **FIX-U15 force-reveal** shows a degraded app after 12 s. Osman may prefer a hang to a degraded app. Offer the bounded awaits first, the force-reveal second.
- **FIX-U1 boot race:** I verified the ordering from code (`appIsReady` gate + 100 ms timer + throw), not on a Bayaan build. Qariah proved it on its own build, whose provider gate matches upstream's.
- **Overlap with open upstream PRs:** #389 (Osman, morphing mini player) touches `PlayerSheet`, `MiniPlayer`, `FloatingPlayer` → FIX-U7 (mount gate), FIX-U10, FIX-U19, FIX-S2/S3. #357 touches `ContinuousListView`, `MushafSettingsContent`, `AppInitializer` → FIX-U17, FIX-U10 (WBW labels), FIX-U15. #321 touches `MushafSettingsContent`. #333 (Maestro CI) would use Qariah's testIDs.
- **TECH_DEBT text is stale in two places:** #218 says upstream has no `playOpId` (it has, from #315); #177 says the spacing went upstream (Qariah reverted it in #315 before merge).
- I did not read `DIVERGENCE_LEDGER.md`. Commit messages say many of these rows are marked "upstream candidate" there; my verdicts come from the code.

## Appendix: classification of the 188 kept commits

| Commit | Subject | Class / group |
|---|---|---|
| `b0e60d90` | fix(mushaf): the reader pager follows the native layout direction (#315) | FIX-U13 GENERIC-FIX |
| `189a8fe8` | fix(player): a play right after a cold start waits only for the restored track… | FIX-U6 fix-to-Qariah-code (QP-07; travels with U6) |
| `4bec7253` | fix(tabs): the first tap after Clear cache reaches the Listen tab (QP-08) | FIX-U8 GENERIC-FIX |
| `139b8db1` | fix(a11y): the Browse Reciters screen exposes its reciter cards; the runner se… | FIX-U10 GENERIC-FIX |
| `2dea30c2` | fix(collection): the uploads and adhkar screens call their hooks before the fl… | - QARIAH-ONLY (Qariah flag guard) |
| `bef98c61` | fix(collection): the notes screen calls its hooks before the flag guard (TECH_… | - QARIAH-ONLY (Qariah flag guard) |
| `21117617` | fix(a11y): the iOS progress slider says its label and position | FIX-U10 GENERIC-FIX |
| `fbaa2552` | fix(player): the queue row of a tagged upload shows the reciter photo (TECH_DE… | FIX-U18 GENERIC-FIX |
| `3eddfed3` | fix(a11y): name the close, more, love and speed buttons of the full player | FIX-U10 GENERIC-FIX |
| `9d5c163d` | fix(a11y): rename the Mushaf settings testID to player-mushaf-settings | FIX-U10 GENERIC-FIX (testID) |
| `c622ccc5` | fix(a11y): the word-by-word checkboxes have labels (TECH_DEBT #316) | FIX-U10 GENERIC-FIX |
| `ee603a22` | fix(a11y): name the icon buttons of the full player | FIX-U10 GENERIC-FIX |
| `0198540b` | fix(player): the mini player shows the reciter photo (TECH_DEBT #262) | FIX-U18 GENERIC-FIX |
| `e64bac9b` | fix(reciter-profile): a long name does not run under the share icon (TECH_DEBT… | FIX-U25 GENERIC-FIX (cosmetic) |
| `b965c25b` | fix(a11y): expose the content of the bottom sheets to VoiceOver and UI tests | FIX-U10 GENERIC-FIX (PlayerSheet); BottomSheetModal part no upstream consumer |
| `bd0d9e13` | fix(audio): play a partial upload from its suffixed path (TECH_DEBT #70) | - QARIAH-ONLY (catalog partial uploads) |
| `e974489a` | fix(ci): npm run test:scripts runs the node:test script tests (TECH_DEBT #175) | - QARIAH-ONLY (CI) |
| `e9109dd0` | fix(version): raise VERSION_CODE_OFFSET 359 → 385 above the beta floor 3402 … | - QARIAH-ONLY (version offset) |
| `20897550` | fix(notifications): "Choose notifications" closes the full player first | - QARIAH-ONLY (notifications) |
| `d3841d99` | fix(notifications): the branch code-review findings in the catalog check (Spri… | - QARIAH-ONLY (notifications) |
| `6b5000ca` | fix(notifications): a cold-start tap waits for the Mushaf restore (Sprint 48, … | - QARIAH-ONLY (notifications) |
| `3bdc67f5` | fix(notifications): the review findings of 32aac724 (Sprint 48, S48.6, Task 15… | - QARIAH-ONLY (notifications) |
| `6496c0a3` | fix(version): never take the version from a prerelease or test tag (Sprint 48) | FIX-U26 GENERIC-FIX (tooling, low) |
| `7bca9799` | fix(release): the review findings of 9d285bd7 and 1e229871 (Sprint 48, Task 18… | - QARIAH-ONLY (changelog) |
| `3a5ceac9` | fix(settings): the review findings of 79a0b606 (Sprint 48, Task 17) | - QARIAH-ONLY (settings) |
| `22e92b83` | fix(listen): start the horizontal rows at the first card on an Arabic first la… | FIX-U13 GENERIC-FIX |
| `dbcce32a` | fix(listen): cap each reciter on the full dated list, then window and fill (Sp… | - QARIAH-ONLY (Listen rows) |
| `a6c3532e` | fix(listen): getNewlyAddedRecitations — no throw when windowDays puts the cu… | - QARIAH-ONLY (Listen rows) |
| `8e3edb90` | fix(listen): stop the trending fetch while the row is off; reword the workflow… | - QARIAH-ONLY (trending row) |
| `5cc88165` | fix(reciter-profile): show each count once in the reciter header (TECH_DEBT #3… | - QARIAH-ONLY (header meta) |
| `17e07fb8` | fix(i18n): Arabic labels for the catalog's unknown rewayah names and translati… | - QARIAH-ONLY (catalog Arabic labels) |
| `c3c69e22` | fix(i18n): Arabic reciter names on the Mushaf lock screen and car surfaces; Do… | - QARIAH-ONLY (catalog Arabic names) |
| `b710c030` | fix(i18n): keep the Bayaan handle and licence in Latin order in Arabic | - QARIAH-ONLY (Qariah credits) |
| `81c8304d` | fix(i18n): System default on iOS resolves the device language, not Qariah's va… | FIX-U13 GENERIC-FIX (needs native) |
| `d63d6ae7` | fix(i18n): align Arabic text right on iOS with an English device | FIX-U13 GENERIC-FIX (needs native) |
| `02a0c2f5` | fix(i18n): keep Latin digits in handles, licences and e-mail text | FIX-U25 GENERIC-FIX (1 upstream key) + QARIAH-ONLY rest |
| `661a49b3` | fix(i18n): fit the rewayah label and the Shuffle label in Arabic | FIX-U25 GENERIC-FIX (RTL cosmetic) |
| `e786ef7c` | fix(i18n): show Arabic reciter names in the players and on the lock screen | - QARIAH-ONLY (catalog Arabic names) |
| `14841fe2` | fix: whole-branch review fixes (Sprint 47 close) | FIX-U12 GENERIC-FIX (ErrorBoundary part) + QARIAH-ONLY rest |
| `436745a0` | fix(player): keep the queue clear of the full player's overlays | FIX-U18 GENERIC-FIX |
| `911c44c9` | fix(widgets): play the held source on a cold widget Play | FIX-U5 GENERIC-FIX |
| `33634c36` | fix(player): keep the restored position while the restore seek runs | FIX-U5 GENERIC-FIX |
| `78ad0959` | fix(mushaf): a surah link to the open reader names its surah | FIX-U11 GENERIC-FIX |
| `945d548c` | fix(adhkar): links do not open the hidden adhkar stack | FIX-U27 seam-completion |
| `e5359b24` | fix(links): hand a reader link to the open reader, not a second one | FIX-U11 GENERIC-FIX |
| `51ad326a` | fix(mushaf): a link to the open reader turns its page | FIX-U11 GENERIC-FIX |
| `eead2c25` | fix(i18n): Read more case and a feminine picker subtitle (Task 6 review) | - QARIAH-ONLY (i18n) |
| `811d6c1e` | fix(ios-archive): give the Arabic home-screen name the beta name | - QARIAH-ONLY (archive script) |
| `eda2bb4f` | fix(rtl): mirror the Settings back arrow and localize its label | - QARIAH-ONLY (fixes Qariah's own arrow) |
| `e74ba9de` | fix(adhkar): leave the adhkar-playing route when the adhkar feature is off | FIX-U27 seam-completion |
| `1daf3302` | fix(audio): start the adhkar engine only when the adhkar feature is on | FIX-U27 seam-completion |
| `86bd0477` | fix(catalog): refresh the bundled fallback catalog from live; warn when it dri… | - QARIAH-ONLY (catalog) |
| `7d5b5ec6` | fix(boot): no phone boot sentinel for a car-root boot; a testID for the Mushaf… | - QARIAH-ONLY (boot sentinel) + testID |
| `c1413e52` | fix(boot): review fixes for widget links and the car snapshot at cold start | FIX-U15 GENERIC-FIX (car parts) + QARIAH-ONLY (link replay) |
| `65b73292` | fix(mushaf): keep List-view text out of the landscape cutouts (#265) | FIX-U14 GENERIC-FIX |
| `be244ce7` | fix(mushaf): the List + Horizontal page fills the landscape screen (#265) | FIX-U14 GENERIC-FIX |
| `84e8bdbf` | fix(player): every queue row shows its remove control (#258) | FIX-U18 GENERIC-FIX |
| `34618f97` | fix(settings): the closed sign-out sheet draws nothing on Android (#267) | - no upstream consumer (BottomSheetModal); see FIX-S9 |
| `1d1dc948` | fix(release): beta archive for the widget; one App Group; verified restore (B2… | - QARIAH-ONLY (beta archive/App Group) |
| `b7045d5e` | fix(car): do not load uploads at boot when user uploads are off | FIX-U27 seam-completion |
| `36c96c48` | fix(mushaf): drop the portrait picture on immersive, text size and non-turn fr… | FIX-U14 GENERIC-FIX (rotation stage, large) |
| `6b7106f2` | fix(mushaf): keep the portrait picture only while the page has not drawn again… | FIX-U14 GENERIC-FIX (rotation stage, large) |
| `815b28af` | fix(player): show Play after a late load error; a seek during the load wins (#… | FIX-U5 GENERIC-FIX |
| `5a9f8bd9` | fix(player): play() waits for the running load; ignore a stale load error (#27… | FIX-U5 GENERIC-FIX |
| `735d5112` | fix(player): restore the saved queue first; play() loads a track with no sourc… | FIX-U5 GENERIC-FIX |
| `f01d550d` | fix(mushaf): a whole page under the turn snapshot on the way back to portrait … | FIX-U14 GENERIC-FIX (rotation stage, large) |
| `421bb4d5` | fix(mushaf): re-anchor the reader on a width change (TECH_DEBT #275) | FIX-U14 GENERIC-FIX |
| `5365375f` | fix(mushaf): the back arrow is reachable in landscape (TECH_DEBT #274) | FIX-U14 GENERIC-FIX |
| `2c88098a` | fix(player): load the persisted queue when the recent tracks cannot restore it… | FIX-U5 GENERIC-FIX |
| `7a3c6bdd` | fix(analytics): remove the query string from PostHog URL properties | FIX-U25 GENERIC-FIX (privacy, preventive) |
| `5e8c62ea` | fix(mushaf): rotation stage round 2 — iPad page, spread cover, fade guard | FIX-U14 GENERIC-FIX (rotation stage, large) |
| `bfee1e24` | fix(mushaf): rotation stage round 2 — iOS 26, iPad, pages 1-2, touches | FIX-U14 GENERIC-FIX (rotation stage, large) |
| `ba923c25` | fix(mushaf): keep the page coherent while iOS rotates the reader | FIX-U14 GENERIC-FIX (rotation stage, large) |
| `3885b659` | fix(player): do not write 'playing' after a play() that did not play | FIX-U2 GENERIC-FIX (draft C) |
| `f2ebfc6a` | fix(mushaf): stop the preload wait when the settings read fails | FIX-U20 GENERIC-FIX |
| `e68eeec7` | fix(mushaf): re-render the screen when the DK text service becomes ready | FIX-U24 GENERIC-FIX (low) |
| `8c13a7a2` | fix(player): pause before a write that leaves no current track (#235, #237) | FIX-U3 GENERIC-FIX (draft B) |
| `4a2f2a9d` | fix(audio): clear the main lock screen when the queue has no track (#235) | FIX-U3 GENERIC-FIX (draft B) |
| `ef9c53ff` | fix(player): removeFromQueue clears the loading state it supersedes (#237) | FIX-U4 GENERIC-FIX (draft A) |
| `0daa40d1` | fix(player): Clear cache pauses the player before the reset (#235) | FIX-U3 GENERIC-FIX (draft B) |
| `2fec8a2e` | fix(notes): delete and edit a pulled reflection by its post id (H3) | - QARIAH-ONLY (QF notes) |
| `55405337` | fix(player): drop the mini-player close (X); keep a11y + load-race guard (#227… | - mixed: ✕ removal (REVERT toward upstream, done); a11y + race guard already upstream (#315) |
| `9750eb0f` | fix(analytics): keep signed_in in memory for each launch; test the wiring | - QARIAH-ONLY (telemetry) |
| `1178e371` | fix(triage): close three cloud-triage blind spots (CI health, runner check, Po… | - QARIAH-ONLY (CI triage) |
| `40068650` | fix(release): address the PR #529 review of the Play upload guard | - QARIAH-ONLY (release script) |
| `dab8a26f` | fix(share): register qariah.org as the app-link domain (refs #516) | - QARIAH-ONLY (share domain) |
| `ab56baf5` | fix(share): address review — Page Rule steps, accurate qariah.org note, ledg… | - QARIAH-ONLY (share domain) |
| `1d6bdd0f` | fix(share): share links point at qariah.org; the loop tracks the old-host redi… | - QARIAH-ONLY (share domain) |
| `8124ab76` | fix(version): derive the version from the script's own repo, not the cwd | FIX-U26 GENERIC-FIX (tooling, low) |
| `d99f7bcc` | docs(#223): port the ANR hotfix v2 plan + ledger/TECH_DEBT/manifest to qariah-… | - QARIAH-ONLY (ANR plan port) |
| `65e53cd4` | fix(mushaf): keep the page labels on the page in landscape (refs #475) | FIX-U14 GENERIC-FIX |
| `f8c29aae` | fix(#223): emit boot_splash_flag_resolved as an EVENT — the super property r… | - QARIAH-ONLY (telemetry) |
| `3b556527` | fix(errors): make the retry budget per-incident and clear the stale event id | FIX-U12 GENERIC-FIX |
| `62335a37` | fix(skia): dispose paragraphs after the UI queue drains (#458) | FIX-U9 GENERIC-FIX |
| `164d16af` | fix(errors): flush the boundary report and show its event id (#455) | FIX-U12 GENERIC-FIX |
| `280d02f6` | fix(errors): report and recover from a root render crash (#455) | FIX-U12 GENERIC-FIX |
| `1f6023f2` | feat(android): non-blocking boot splash behind a fail-closed flag (ANR WS-C, H… | - QARIAH-ONLY for now (boot-splash module; effect unproven) |
| `2967f826` | fix(player): correct the #270 comment and record #421 in the divergence ledger | FIX-U19 comment/ledger |
| `4d77e494` | fix(player): centre the iOS 26 mini-player row in its accessory (#421) | FIX-U19 GENERIC-FIX |
| `74188fc8` | fix(audio): close the review findings on the early play tap | FIX-U2 GENERIC-FIX (draft C) |
| `d16b73bb` | fix(audio): an early play tap waits for the player | FIX-U2 GENERIC-FIX (draft C) |
| `ec26f576` | fix(audio): close the second PR #422 review findings | FIX-U1 GENERIC-FIX |
| `27a13a71` | fix(audio): close the PR #422 review findings | FIX-U1 GENERIC-FIX |
| `7e251557` | fix(diagnostics): write the stall record on Android only | - QARIAH-ONLY (telemetry) |
| `f0236d97` | fix(diagnostics): report the stall rate per build of the process that ran it | - QARIAH-ONLY (telemetry) |
| `4ea6b899` | fix(audio): wait for the player before the boot restore loads | FIX-U1 GENERIC-FIX |
| `ea0dfc1c` | fix(diagnostics): close the #420 review findings for the stall buffer | - QARIAH-ONLY (telemetry) |
| `39e7c7c6` | fix(diagnostics): close the Low items from the second #417 review | - QARIAH-ONLY (telemetry) |
| `9b361574` | fix(diagnostics): close the #417 review findings in playback-health | - QARIAH-ONLY (telemetry) |
| `bfa06a50` | fix(a11y): adopt PR #284's row shape so the two do not collide | - SENT (upstream #315 merged) |
| `67690145` | fix(a11y): make each mini-player control its own element (#401) | - SENT (upstream #315 merged) |
| `dcb923e0` | fix(v1-restore): stop counting surah favorites a failed write never saved | - QARIAH-ONLY (v1 restore) |
| `6623aab0` | fix(diagnostics): cap Sentry error events per process, so a retry loop cannot … | - QARIAH-ONLY (Sentry quota policy) |
| `e1ba2bff` | fix(ios-archive): anchor the script to the tree it lives in, not the cwd | - QARIAH-ONLY (ios-archive anchor; upstream script differs) |
| `db0cba7a` | fix(v1-restore): count already-present items so the zero-merge alarm stops cry… | - QARIAH-ONLY (v1 restore) |
| `4f0ff769` | fix(mushaf): review fixes for auto/2026-09-07 — QCF centerShortPages, cache … | FIX-U14 / FIX-S1 (QCF part now ADOPT-UPSTREAM) |
| `69d85ef4` | fix(mushaf): correct the landscape cutout numbers to UIKit's symmetric insets … | FIX-U14 GENERIC-FIX |
| `432d7ccb` | fix(mushaf): gate the landscape cutout inset to iOS and make it asymmetric (#3… | FIX-U14 GENERIC-FIX |
| `efca38af` | fix(mushaf): make the QCF renderer follow the mushaf layout metrics (#364) | FIX-S1 ADOPT-UPSTREAM (upstream 699dccb5) |
| `ec91aaf5` | fix(mushaf): keep landscape page clear of the iPhone sensor housing (#349) | FIX-U14 GENERIC-FIX |
| `326aab78` | fix(mushaf): render pages 1-2 in phone landscape (#358) | FIX-U14 GENERIC-FIX |
| `330c3b68` | fix(onboarding): keep the intro Next button inside the card, above the dots | FIX-U25 GENERIC-FIX (iPad) |
| `c9d7ba1f` | fix(telemetry): one stall watcher, and actually emit playback_first_audio | - REVERTED (c23b8dab) |
| `ab5624d1` | fix(audio): scope the readiness-wait handles per load, not per service | - REVERTED (c23b8dab) |
| `81cdc406` | fix(player): root-cause the no-audio reports and make the stall detectable | - REVERTED (c23b8dab) |
| `26d5839b` | fix(storage): guard the 17th persisted store, missed behind a storage alias | FIX-U20 SENT (upstream #380 open) |
| `0f03d322` | fix(storage): stop a failed hydrating read from overwriting user data (#329) | FIX-U20 SENT (upstream #380 open) |
| `3c06b537` | fix(test): install the missing test library and turn the Jest gate back on | - QARIAH-ONLY (test lib; Jest gate) |
| `ba71aa80` | fix(player): make the stall notice fire in the failure users actually hit | - REVERTED (c23b8dab) |
| `74a571ff` | fix(audio): stop reporting an unfinished load as "ready", and tell the user (#… | - REVERTED (c23b8dab) |
| `1c7fd32d` | fix(telemetry): platform on restore events, email-hash preview, honest archive… | - QARIAH-ONLY (telemetry) |
| `0f1e16a2` | fix(reflections): guard external-link opens + Mushaf session-restore regressio… | FIX-U25 GENERIC-FIX (openURL guard) |
| `9e19787f` | fix(#276): mushaf bookmarks paint a persistent highlight; paged pipeline loads… | - SENT (upstream #314 merged) |
| `8a85e5f0` | fix(player): guard in-flight track loads against stop() (#266 review fix) | - SENT (upstream #315 merged, as cleanup race) |
| `96c8c53c` | fix(player): balance mini-player content spacing (#270) | FIX-S2 REVERT (#270 spacing; rationale gone) |
| `2f03e8ae` | perf(player): narrow SurahCard current-track subscription to scalar selectors … | - SENT (upstream #316 merged) |
| `96576cc1` | fix(player): stop() must release the main player's media session (#266) | - GONE (stop() removed in 55405337) |
| `ce452fce` | fix(observability): drop transient network errors from best-effort community-r… | - QARIAH-ONLY (Sentry filter) |
| `b1e3b3f2` | fix(player): narrow SurahItem player-store subscriptions + gate PlayerSheet Qu… | FIX-U7 GENERIC-FIX |
| `e2086ce8` | fix(timestamps): Follow-Along registry derives support from hasSource (seam-aw… | FIX-U23 GENERIC-FIX (seam bug) |
| `99bba96c` | fix(mushaf): mask the reader during rotation re-anchor so the wrong page never… | - GONE (mask dropped in cf7aa727; key remount sent #312) |
| `1288cd8d` | fix(mushaf): preserve current page across rotation (#258) | - SENT (upstream #312 merged) |
| `8a1ea169` | fix(player): bump @gorhom/bottom-sheet 5.2.8→5.2.14 — mini-player tap open… | - SENT (upstream #311 merged) |
| `54797bfe` | fix(mushaf): reactive DigitalKhatt readiness so first-boot restore can't stick… | FIX-U24 GENERIC-FIX (low) |
| `0fa69f0e` | ops: Maestro regression harness + sprint-lifecycle wiring + single-Pixel devic… | - test infra (testIDs); see #333 |
| `49d4c6bd` | Sprint 38 — Launch-readiness reliability (Settings freeze + cold-start + ver… | - SENT part (#310 merged); MushafSettings #234 = product; deferNonCriticalBootServices = flag perf |
| `b002226b` | fix(listen): restore Continue Listening row at top of Listen tab | - QARIAH-ONLY (homeRowConfig consumer) |
| `81b59458` | fix(analytics+sentry): back-port Bayaan #304 privacy + #303 type-guard (Sprint… | - SENT (back-port of #303/#304) |
| `4502c83d` | fix(deeplink): replay cold-start initial URL after navigator is ready (#105) (… | FIX-U15b GENERIC-FIX (deep-link replay, med) |
| `d3b66155` | fix(onboarding): land first-run on Listen home, not the Browse All grid (disab… | - QARIAH-ONLY (flag) |
| `e7643ad1` | fix(redmi): kill the play-time UI freeze on slow Android (JS-thread hard-lock … | - SENT part (#308 merged); forceDarkAllowed = FIX-U25; H1 reverted |
| `5c955713` | S35.2 — media3 OOM: root-cause investigation + report-only memory-pressure f… | - QARIAH-ONLY (telemetry) |
| `eb9670e6` | feat(diagnostics): Android native main-thread freeze watchdog (report-only) (#… | - QARIAH-ONLY (telemetry) |
| `1b815677` | feat(diagnostics): Hermes JS profiling + breadcrumb signal/noise for freeze di… | - QARIAH-ONLY (telemetry) |
| `891bc0e4` | feat(diagnostics): report-only app-memory instrumentation for native-crash tri… | - QARIAH-ONLY (telemetry) |
| `bd9aa1b9` | fix(release): public beta authenticates against QF production, not prelive | - QARIAH-ONLY (release script) |
| `c5ddce27` | fix(audio): bound the battery-unrestrict prompt + add Settings Background Play… | - QARIAH-ONLY (battery prompt) |
| `711c0814` | fix(boot): bound every splash-blocking await + force-reveal at the watchdog (#… | FIX-U15 GENERIC-FIX |
| `ee986352` | fix(stability): guard ScreenOrientation calls against OEM-killed Activity (#54… | FIX-U16 GENERIC-FIX (noise) |
| `1c01970a` | fix(reciter-profile): make single-tab skeleton dismissal render-derived (#67 B… | - QARIAH-ONLY trigger (upstream always has the uploads tab) |
| `aeeb670a` | Observability: detect Samsung cold-start hang classes (report-only) + boot-gat… | - QARIAH-ONLY (telemetry) |
| `928517c9` | fix(stability): disable Sentry native-frames tracking, guard OEM-kill rejectio… | FIX-U16 + FIX-U17 + Sentry nativeFrames (Qariah Sentry options) |
| `b2172a24` | feat(diagnostics): flag-gated catch-all freeze/hang instrumentation (#60) | - QARIAH-ONLY (telemetry) |
| `c3f38214` | Sentry observability: daily triage bot + crash-linking + hygiene (#57) | - QARIAH-ONLY (telemetry) |
| `cae7bb06` | fix(reciter-profile): restore Android single-tab skeleton-gate fallback (#48) | - QARIAH-ONLY trigger (single-tab gate) |
| `1377db77` | fix(sentry): QARIAHV2-7 limit cap + QARIAHV2-5 dev-environment filter + TECH_D… | - QARIAH-ONLY (QF posts) |
| `0d9bc2d1` | perf(startup): skip Adhkar init when flag off (Mushaf change pulled back to S2… | FIX-U27 seam-completion (perf when flag off) |
| `10242101` | fix(build): add VERSION_CODE_OFFSET so iOS + Android share auto-derived build … | - QARIAH-ONLY (version offset) |
| `cf4ab82c` | fix(branding): revert shareBaseUrl to qariah.app; track host migration as TECH… | - QARIAH-ONLY (branding) |
| `35ffd9f1` | fix(branding): rescale AppIcon Q to 60% of canvas (was 85% post-refresh) | - QARIAH-ONLY (brand icons) |
| `6f64a6f8` | fix(player): partial-ayah seek lands on range start in iOS Release | - SEAM-CONSUMER now (RFC-013/014 merged); key={currentSurah} residue low |
| `0d344722` | fix(ci): add ts-node so eas can read app.config.ts | - QARIAH-ONLY (eas) |
| `86f44ade` | fix(s14r3): user-feedback round 3 — 4 issues + 4 missing reciters | - QARIAH-ONLY (catalog feedback) |
| `04ac169b` | fix(s14): user feedback round 2 — country filter, rewayah glyphs, country ba… | - QARIAH-ONLY (country filter) |
| `0c9e3485` | fix(s14): country row + Shuffle pill width per user feedback | - QARIAH-ONLY (Listen rows) |
| `69cb61f7` | fix(s13): banner scrim + Explore by Surah destination (#12) | - QARIAH-ONLY (banner) |
| `75f908d5` | fix: user feedback sprint — scroll, queue, filter, playlists, Mushaf page ju… | - mixed; scroll inset SENT (#274); rest QARIAH-ONLY |
| `06a376e0` | fix(nav): cleaner filled HeadphonesIcon silhouette (#8) | - QARIAH-ONLY (brand icon) |
| `ebfa964d` | fix: drop dead Stack.Screen routes + filter SurahNameV4 typeface noise (#3) | FIX-U25 GENERIC-FIX (dead routes) |
| `6d5c2822` | fix(s9.5): verify-version-sync.js gains --fix flag (TECH_DEBT #39 resolved) | - SENT (#251 merged) |
| `9a9cfea1` | fix(s9.3): wire showFollowAlong on browse + circular reciter cards; Icons file… | - SENT (#252 merged) |
| `a920c656` | feat(about): synthetic crash test gesture (5-tap on version) | - QARIAH-ONLY |
| `030b6353` | fix(ios-archive): App Store Connect API key auth + Xcode-standard archive path | - QARIAH-ONLY (archive script) |
| `830150f6` | fix(ReciterImage): use imageUrl prop — was dropped, masking R2 photos | - SENT (#244 merged) |
| `7383a0c3` | fix(sprint-5): R2 custom-domain swap + repair 10 codec-mismatched audio keys | - QARIAH-ONLY (R2) |
| `950cb57c` | fix(sprint-2): add missing services/auth/config.ts + Sprint 3 plan | - QARIAH-ONLY |
| `a253e0d9` | fix: conform catalog.json rewayah names to Bayaan transliteration standard | - QARIAH-ONLY (catalog) |
| `13c3b567` | fix: home-screen reciters + rewayah filter pills + ambient sounds | - QARIAH-ONLY (flags/catalog) |
