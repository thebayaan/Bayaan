# Divergence audit — area: mushaf (`MSH`)

- **Files covered:** 62 of 62 in `lists/mushaf.txt` (22 M, 40 A, 0 D, 0 R). Also covered, because the
  orchestrator put them in scope: the 3 M files in `components/player/v2/PlayerContent/QuranView/`
  (they are also in `lists/player_audio.txt`) and the JS API of `modules/rotation-stage/` (native list).
- **Diverged lines in the 22 M files:** 1,421 (1,104 added, 317 removed). Without whitespace: 1,043.
  About 380 lines are re-indent only: the rotation-stage wrapper in `main.tsx` (~206) and the
  removed gate in `MushafSettingsContent.tsx` (~160).
- Base: HEAD `11f77f38`, `upstream/develop` `5a813e23`.

## Lead check (short answers)

| Lead | Result |
|---|---|
| #349 phone-landscape safe area | Upstream still broken: `getMushafLayout` phone-landscape branch returns `pageWidth: width, pageOffsetX: 0` (upstream `constants.ts` L237–238) and never reads `insets.left/right`. → MSH-U2. |
| #364 QCF renderer ignored metrics | **Upstream fixed it on its own**: `699dccb5` (2026-10-12) passes `metrics` to `QCFPage` and keys the cache by content width. Qariah keeps a second, redundant mechanism. → MSH-S1 (ADOPT-UPSTREAM). |
| #358 blank pages 1–2 in phone landscape | Upstream still broken: `calculateLineYPositions` centres pages 1–2 unconditionally (upstream `constants.ts` L515). → MSH-U4. |
| #475 page labels clipped | Upstream still broken: `main.tsx` passes `headerHeight = toolbarHeight = 0` under `USE_GLASS` (L647–648) and draws labels at `paddingTop - 30` / `paddingBottom - 35`. → MSH-U3. |
| #284 landscape pager item width | **No Qariah code on `qariah-main`.** RN 0.86 (Pass C `5b63e227`) fixed it (`WindowMetrics`). Only the release lines (RN 0.85) still have it. Nothing to do here. |
| #315 reader blank after device-language change | Upstream still broken: pagers use `inverted={!isRTL}` + `appLayoutDirection` (app language, L1239/L1296); upstream's own `utils/rtl.ts` says horizontal FlatLists follow the native direction, and `i18n/language.ts` applies `forceRTL` only at the next launch. → MSH-U8. |
| #258 orientation key remount (Bayaan #312) | Upstream now has `key={orientationKey}`. Qariah diverges only by the #275 extension (`readerListKey`). → MSH-U6. |
| Bookmark highlight (#276 → Bayaan #314) | **Converged.** No bookmark hunk remains in `SkiaPage.tsx`, `ReadingPageView.tsx` or `main.tsx`. |
| `deferMushafPreload`, `lazyOpenFeatureDbs` | The flags live in Qariah-only `services/qariahInitConfig.ts` / `qariahBoot.ts` (shell area). In this area they leave: 5 lazy-open guards in `QulDataService` (MSH-U14) and the DK-cache subscription in `app/mushaf.tsx` (keep, C). |
| `MushafPreloadService`, `QCFLayoutCacheService` | Preload: a hydration timeout (MSH-U15). Cache: redundant shape change (MSH-S1). |
| `MushafScreenLoadError` + test, `useMushafFontMgr` | `useMushafFontMgr`: converged (no diff). The test diff covers the DK-cache subscription and the link hook. |
| Links #281, #282, #283 | #281/#282: upstream still broken (`<Redirect>` + mount-only page). → MSH-U9. #283: fixed by upstream #372; no Qariah code. |
| Pass C hidden upstream surfaces | None in this area. No `isFeatureEnabled` call in any mushaf file diff. |
| Ayah community reflections | `QuranReflectAyahReflections.tsx` is a pure RFC-018 seam consumer (A file). Keep. |
| Upstream open PRs | #354 edits the same `onViewableItemsChanged` hunk as MSH-U7 (conflict). #357 edits `ReadingPageView`/`ContinuousListView`/`MushafSettingsContent`/`QuranView` but not Qariah's lines. #321 edits `MushafSettingsContent` + `mushafSettingsStore` (no line overlap found). #380 (Qariah's) already carries the store guard (MSH-U16). #333 (Maestro CI) would use the testIDs in MSH-U11. |
| Rotation stage generic? | The native module API is generic (a from/to rect mapping, a `pictureTestID`, a backdrop colour, a `ready()` handle; Mushaf appears only in comments). The JS consumer (`MushafRotationStage.tsx`, `rotationStageGeometry.ts`, `rotationTurnState.ts`, `pageDrawReport.ts`, `useCommitReport.ts`) is Mushaf-specific. → MSH-U17. |

## A. Upstream candidates

| id | class | title | files | Qariah commits / PRs | proof upstream is still broken | impact for Bayaan | size | deps on Qariah code | conf |
|---|---|---|---|---|---|---|---|---|---|
| MSH-U1 | GENERIC-FIX | Defer Skia paragraph dispose behind a UI-queue barrier (#458, Sentry QARIAHV2-3X) | `utils/skiaDeferredDispose.ts` (A), `components/mushaf/skia/SkiaLine.tsx`, `QuranView/SkiaVerseText.tsx`, `QuranView/WBWVerseView.tsx` | `62335a37` (PR #466 via #468) | Upstream `SkiaLine.tsx` L324–325 calls `dispose()` in the effect cleanup; upstream's own #312 key remount rebuilds every line in one commit, so a queued UI draw replays freed memory. | Fixes a fatal iOS abort when the reader rotates. | helper ~100 (without `runAfterPendingDraws`) + ~30 in 3 files; test 107 | None (`react-native-worklets` `runOnUIAsync`, same version) | high |
| MSH-U2 | GENERIC-FIX | Phone landscape: keep the page out of the iPhone cutout (GH #349) | `constants.ts` (iOS-gated insets, `usesSymmetricPageEdges`), `main.tsx` (`DKSpreadView` `paddingLeft`) | `ec91aaf5`, `432d7ccb`, `69d85ef4` (PR #386) | See lead table: `pageWidth: width, pageOffsetX: 0`, side insets unused. | On notched / Dynamic Island iPhones the sensor housing covers line ends in landscape. | ~40 logical (~125 with comments) + `mushafLayout.test.ts` #349 cases | None | high |
| MSH-U3 | GENERIC-FIX | Keep page labels on the page: `PAGE_LABEL_BAND` floor + `getPageLabelOffsets` (GH #475) | `constants.ts`, `main.tsx` | `65e53cd4` (PR #485) | See lead table: glass chrome passes 0, labels land at `29 - 35 = -6`. | Surah/juz/page labels are clipped on iOS 26 phone landscape and iPad. | ~35 logical (~100 with comments) + test cases | None | high |
| MSH-U4 | GENERIC-FIX | `centerShortPages`: pages 1–2 start at the top inside a short scroll viewport (GH #358) | `constants.ts`, `SkiaPage.tsx`, `QCFPage.tsx`, `main.tsx` | `326aab78`, `4f0ff769` (PR #386) | See lead table. | Al-Fatiha and page 2 read as blank in phone landscape until the user scrolls. | ~45 | None | high |
| MSH-U5 | GENERIC-FIX | List + Horizontal page takes the live pager item size (TECH_DEBT #265) | `reading/ReadingPageView.tsx`, `main.tsx` (2 lines) | `be244ce7`, `65b73292` (PR #617) | Upstream `styles.page` is `SCREEN_WIDTH × SCREEN_HEIGHT` at module load (L463–466) while `getItemLayout` uses `metrics.screenWidth`. | Empty grey page in list mode in landscape (and on iPad when the container differs from the window). | 64/12 + test 251 | Cutout half needs MSH-U2's `pageOffsetX`; the size half stands alone | high |
| MSH-U6 | GENERIC-FIX | Remount the reader lists on item width, not orientation (TECH_DEBT #275) | `readerListKey.ts` (A), `main.tsx` (4 keys) | `421bb4d5` (PR #583) | Upstream keys the 4 lists on `orientationKey` (L1186–1250); a Split View / Stage Manager resize keeps the orientation and the pixel offset. | iPad window resize jumps the reader to another page (50 → 136). | 32 + ~8 + test 92 | None | high |
| MSH-U7 | GENERIC-FIX | A spread keeps the reader's page (`pageForSpread`) | `main.tsx` (`onViewableItemsChanged`, `currentPageRef`), helper now in `rotationTurnState.ts` | `5e8c62ea` (PR #583); TECH_DEBT #268 | Upstream L924 sets the page to `spreadPrimaryPage` (the right page) for every spread. | iPad landscape-and-back moves an even page to the odd page beside it (50 → 49). | ~15 + helper (move to its own file) + test cases | None | high; **conflicts with open #354** |
| MSH-U8 | GENERIC-FIX | Pagers follow the native layout direction (TECH_DEBT #315) | `pagerDirection.ts` (A), `main.tsx` | `b0e60d90` (PR #668) | See lead table. | After a device-language change, one launch shows a blank reader and a reversed swipe. | 32 + 10 + test 45 | None | high |
| MSH-U9 | GENERIC-FIX | A link to the open reader turns it; one reader in the stack (#281, #282) | `ReaderLinkRedirect.tsx` (A), `hooks/useReaderLinkPage.ts` (shell list), `store/mushafNavigationStore.ts` (`navigateToPage`, `targetSurahId`), `app/mushaf.tsx` (3), `app/mushaf/[page].tsx`, `app/quran/[surah].tsx` (listen list), `main.tsx` (6) | `51ad326a`, `e5359b24`, `78ad0959` (PR #628) | Upstream `app/mushaf/[page].tsx` returns `<Redirect>` (a push), and `MushafViewer` reads its page only at mount. | A widget or link tap with the reader open does nothing, or stacks a second reader. | ~110 code + ~490 test | None | high |
| MSH-U10 | GENERIC-FIX | Guard keep-awake and orientation calls on an OEM-killed Activity (QARIAHV2-C, #54) | `main.tsx` (`suppressDeactivateWarnings`), `app/mushaf.tsx` (`.catch`) | `928517c9` (PR #62), `ee986352` (PR #106) | Upstream `useKeepAwake()` (L536) and bare `unlockAsync`/`lockAsync` (L107–109). | Removes unhandled rejections (Sentry noise) on Samsung/OnePlus/Xiaomi. | ~18 | None | high |
| MSH-U11 | GENERIC-FIX | Accessibility labels: word-by-word checkboxes (TECH_DEBT #316), iOS 26 header share/settings buttons (#259); testIDs for the settings control | `MushafSettingsContent.tsx`, `main.tsx` | `c622ccc5` (PR #668), `7d5b5ec6` (PR #617) | Upstream `Pressable`s have a role and no label (settings L940–980; `main.tsx` `headerRight`). | VoiceOver reads "checkbox" / an unlabelled button. | ~15 + test 79 | Move `qariah:a11y.sharePage` into upstream's `reader` namespace, then drop `'qariah'` from `useTranslation` | high; testIDs align with open #333 |
| MSH-U12 | GENERIC-FIX | Vertical list: correct the cold `initialScrollIndex` with a 2-rAF scroll (#55); `ListRenderItemInfo` type | `reading/ContinuousListView.tsx` | `928517c9` (PR #62), `3b89ae3b` (PR #84) | Upstream relies on `initialScrollIndex` alone (L365, L520); FlashList v2 mis-lands it before measurement. Upstream's file also has a `react/no-unused-prop-types` warning that the type change removes. | Opening a surah in the list view lands past ayah 1. | ~44 | None | med |
| MSH-U13 | GENERIC-FIX | QCF surah-header font memo depends on `fontMgr`; never cache a zero calibration width | `qcf/QCFPage.tsx` | `4f0ff769` | Upstream `surahHeaderFonts` memo deps are `[CONTENT_WIDTH]` (L189–203) and the header draws only if `dividerFont` (L950); upstream `SkiaPage` already adds `fontMgr` for this race. Upstream caches `fontSize = Infinity` when `widestRef` is 0. | A QCF page mounted before the preload has no surah-header divider for its life. | ~10 | None | med |
| MSH-U14 | GENERIC-FIX | Lazy-open guards in `QulDataService`; prettier and ESLint fixes in mushaf services | `services/mushaf/QulDataService.ts`, `JustificationService.ts` | `ffa8fa90` (PR #191), `e7eaad6a`, `d5d9ff86` | Upstream query methods return `[]` when the DB is not open yet (no lazy init). Upstream `QulDataService.ts` fails prettier 3.8.1 (its own pin; checked). Upstream `JustificationService.ts` has 5 ESLint errors (`prefer-const`, `no-inferrable-types`; checked). | Themes / similar verses are empty if a sheet opens before the boot open ends; lets Bayaan skip the boot open (−230 ms measured in Qariah). | ~25 | None | med |
| MSH-U15 | GENERIC-FIX | Bound the preload's wait for settings hydration (5 s + late rewayah resync) | `services/mushaf/MushafPreloadService.ts` | `f2ebfc6a` | Upstream `waitForSettingsHydration` waits only for `onFinishHydration`, which zustand never fires after a rejected read; upstream's retry UI (#329) shows only for `'failed'`, not `'loading'`. | A full device (QARIAHV2-20) leaves the Mushaf on an endless spinner. | 44 + test 121 | Needs #380 merged first (else the unblocked UI invites a write that overwrites saved settings) | med |
| MSH-U16 | GENERIC-FIX (in flight) | Hydration-guarded storage for `mushafSettingsStore` / `mushafPlayerStore` | `store/mushafSettingsStore.ts`, `store/mushafPlayerStore.ts` | `0f03d322`, `6459ff5a` | Already in open upstream **#380** (both stores are in its file list). After merge: ADOPT-UPSTREAM — import upstream `utils/guardedJSONStorage`, delete Qariah's `services/storage/hydrationGuardedStorage.ts`. | Stops a failed read from wiping settings. | 6 here | — | high |
| MSH-U17 | GENERIC-FIX | iOS rotation stage + page draw report (#272, #264 class) | `modules/rotation-stage/` (native), `MushafRotationStage.tsx`, `rotationStageGeometry.ts`, `rotationTurnState.ts`, `pageDrawReport.ts`, `useCommitReport.ts`, `main.tsx` (wrapper, `DKPageView` memo, `onDraw`, testID, `onScroll`), `SkiaPage.tsx`/`QCFPage.tsx` (`onDraw`, single-commit font state) | `ba923c25`, `bfee1e24`, `5e8c62ea`, `f01d550d`, `6b7106f2`, `36c96c48` (PR #583 and follow-ups); TECH_DEBT #268 | Upstream renders the lists bare; the 300 ms UIKit morph shows cropped, neighbour or blank pages. | Cosmetic: a clean rotation on iOS. | ~920 native+JS + ~1,800 test; ~265 lines in `main.tsx` (206 re-indent) | `runAfterPendingDraws` (MSH-U1), `usesSymmetricPageEdges` (MSH-U2) | low (large native module; maintainer appetite unknown) |
| MSH-U18 | GENERIC-FIX (UX) | Always show the Arabic size / translation / transliteration controls in the Mushaf settings sheet (#234, S38.4a) | `components/MushafSettingsContent.tsx` | `49d4c6bd` (PR #250) | Upstream gates the section on `context !== 'mushaf' \|\| viewMode === 'list'`. | Users can find the translation toggles from page view. | 3 logical + ~160 re-indent | None | low (a product choice; fallback MSH-S4) |
| MSH-U19 | SEAM-CANDIDATE | RFC-011 code: `MushafSessionStore` recent pages + `branding.continueReadingHistorySize` | `services/mushaf/MushafSessionStore.ts` (+ hero files, listen area) | `566160f8` (PR #23), `40fa5411` (PR #38) | Upstream merged the RFC-011 **doc** (#264, 2026-05-22) but has no code: no `getRecentPages`, no branding field. | None by default (`?? 1` keeps the single hero). | Seam: `continueReadingHistorySize?: number`, default 1, store cap 10. Retires 61 lines here + the hero divergence. | — | med |
| MSH-U20 | SEAM-CANDIDATE | Complete the RFC-013 seam: the `initialScrollIndex` memo depends on catalog readiness | `QuranView/index.tsx` | `40fa5411` (PR #38) | Upstream memo deps omit any catalog signal; a fork's `initialPlayerVerseKey` that reads the async catalog caches `undefined`. | None (Bayaan has no hook → early return). | Seam completion: add `useReciterStore(s => s.isInitialized)` to the deps. Retires ~13 lines. | — | med |

**Bundling advice.** Send U2+U3+U4 as one "phone landscape" PR (one test file). U5 next (it uses U2's
metrics). U6, U7 (after #354 lands, or rebased on it), U8 small and separate. U1 alone, first (fatal crash).
U17 only after U1, U2 and U7.

## B. Simplify downstream

| id | class | what to do | files | lines retired | risk | conf |
|---|---|---|---|---|---|---|
| MSH-S1 | ADOPT-UPSTREAM | Drop Qariah's #364 mechanism and use upstream `699dccb5`: remove the 7 override props, the optional `metrics` + portrait-default fallback, the `widestRef` cache shape (schema 3) and `qcfFontSizing.ts`. Keep `centerShortPages` (U4), the `fontMgr` dep + zero guard (U13) and `onDraw` (U17). Shrink `main.metrics-parity.test.ts` to the `centerShortPages` parity. | `qcf/QCFPage.tsx`, `main.tsx` (7 props + 7-line "DO NOT DROP" comment), `services/mushaf/QCFLayoutCacheService.ts`, its test; A: `qcfFontSizing.ts`, `qcfLayoutCache.test.ts`, #364 part of `QCFPage.layout.test.tsx` | ~130 in inherited files; ~220 in A files | One re-measure per page: the schema goes 3 → 2 and upstream clears the store on `!==`. No behavior loss: `main.tsx` passes `metrics` and the same values as props today, and Qariah already keys the cache by content width. | high |
| MSH-S2 | REVERT | Restore upstream's RFC-014 comments in `QuranView/index.tsx` (comment-only rewrites that describe Qariah's `'native'` value). | `QuranView/index.tsx` | ~18 | None. | high |
| MSH-S3 | REVERT | Teach `scripts/check-branding.sh` to skip `{/* */}` JSX block comments, then restore upstream's RFC-018 comment layout (the reflow exists only so the lint accepts "Bayaan"). | `components/MushafSettingsContent.tsx` | 5 | None after the lint change (tooling area owns the script). | med |
| MSH-S4 | REVERT | If Osman declines MSH-U18, restore upstream's gate. | `components/MushafSettingsContent.tsx` | ~170 (3 logical) | Users lose the page-view discoverability; TECH_DEBT #166 (the Mushaf↔Listen FR) is the long-term fix. | low |
| MSH-S5 | REVERT | Probe, then drop `key={currentSurah}` on the QuranView FlashList. Its comment says it is orthogonal to the gorhom race, and Qariah now runs `playerMushafScrollBehavior: 'native'`. | `QuranView/index.tsx` | 8 | A rapid surah switch could land on a recycled index; needs a device probe of partial-ayah starts first. | low |

Follow-ups that need no new id: after #380 merges, MSH-U16 becomes ADOPT-UPSTREAM (6 lines + one Qariah
file). After each upstream merge of U1–U15, the matching Qariah hunks drop to zero on the next absorption.

## C. Keep (justified)

- `components/mushaf/QuranReflectAyahReflections.tsx` — SEAM-CONSUMER of RFC-018 (`ayahCommunityReflectionsComponent`); QF reflections; A file, no merge cost.
- `app/mushaf.tsx` content-ready watchdog + `restored` param (~20 lines) — QARIAH-ONLY telemetry. No seam can host a screen-level readiness hook without more upstream surface than it saves.
- `app/mushaf.tsx` DK-cache `useSyncExternalStore` (~8 lines) — QARIAH-ONLY: needed only because `deferMushafPreload` moves the preload off the boot; upstream's own comment says DK is "always true by the time MushafScreen mounts". Goes away if the deferred preload is ever upstreamed.
- `store/mushafSettingsStore.ts` v17 migration guard (5 lines) — QARIAH-ONLY: Qariah persisted `showCommunityReflections` at v16 (Sprint 27); upstream's unconditional reset would turn off every Qariah opt-in. No-op for Bayaan users.
- `utils/mushafAudioUtils.ts` → `recitationAudioUrl` (3/3 lines) — QARIAH-ONLY catalog rule (`audio_path: 'suffixed'` partials, TECH_DEBT #70). The helper serves 3 builders; the player_audio area should decide whether to offer the single URL builder upstream.
- `services/mushafRestoreSignal.ts` + test — QARIAH-ONLY (notifications wait for the cold-start restore). A file, imported by `app/_layout.tsx`.
- `assets/screenshots/**/0[34]-mushaf-dark.png` (6) — QARIAH-ONLY store assets.

## D. Coverage

M files (numstat added/removed):

| file | numstat | class(es) |
|---|---|---|
| `app/mushaf.tsx` | 47/6 | U9, U10, QARIAH-ONLY (watchdog, DK subscription) |
| `app/mushaf/[page].tsx` | 6/2 | U9 |
| `components/MushafSettingsContent.tsx` | 97/86 | U11, U18 (or S4), S3 |
| `components/mushaf/__tests__/MushafScreenAnchorFlash.test.tsx` | 4/0 | U9 (mocks), C (DK subscription mocks) |
| `components/mushaf/__tests__/MushafScreenLoadError.test.tsx` | 53/6 | U9 (mocks), C (DK subscription test) |
| `components/mushaf/constants.ts` | 189/15 | U2, U3, U4, U17 (`usesSymmetricPageEdges` shared with U2) |
| `components/mushaf/main.tsx` | 278/133 | U17 (~265 incl. re-indent), U2, U3, U4, U5, U6, U7, U8, U9, U10, U11, S1 |
| `components/mushaf/qcf/QCFPage.tsx` | 118/21 | S1 (~90), U4, U13, U17 |
| `components/mushaf/reading/ContinuousListView.tsx` | 44/2 | U12 |
| `components/mushaf/reading/ReadingPageView.tsx` | 64/12 | U5 |
| `components/mushaf/skia/SkiaLine.tsx` | 14/7 | U1 |
| `components/mushaf/skia/SkiaPage.tsx` | 18/1 | U4, U17 |
| `services/mushaf/JustificationService.ts` | 5/5 | U14 (lint) |
| `services/mushaf/MushafPreloadService.ts` | 44/0 | U15 |
| `services/mushaf/MushafSessionStore.ts` | 59/2 | U19 |
| `services/mushaf/QCFLayoutCacheService.ts` | 14/3 | S1 |
| `services/mushaf/QulDataService.ts` | 11/2 | U14 |
| `services/mushaf/__tests__/QCFLayoutCacheService.test.ts` | 5/3 | S1 |
| `store/mushafNavigationStore.ts` | 19/1 | U9 |
| `store/mushafPlayerStore.ts` | 3/3 | U16 |
| `store/mushafSettingsStore.ts` | 9/4 | U16, QARIAH-ONLY (v17 guard) |
| `utils/mushafAudioUtils.ts` | 3/3 | QARIAH-ONLY (catalog) |
| `components/player/v2/PlayerContent/QuranView/index.tsx` (player_audio list) | 41/12 | U20, S2, S5 |
| `components/player/v2/PlayerContent/QuranView/SkiaVerseText.tsx` (player_audio list) | 6/2 | U1 |
| `components/player/v2/PlayerContent/QuranView/WBWVerseView.tsx` (player_audio list) | 12/4 | U1 |

A files: screenshots ×6 → QARIAH-ONLY. `MushafRotationStage.tsx`, `rotationStageGeometry.ts`,
`rotationTurnState.ts` (also U7 helper), `pageDrawReport.ts`, `useCommitReport.ts` and tests
`MushafRotationStage.test.tsx`, `main.rotationStage.test.ts` (one U7 case), `rotationStageGeometry.test.ts`,
`rotationStageGeometry.renderer.test.tsx`, `rotationTurnState.test.ts` (U7 cases), `pageDrawReport.test.tsx`,
`skia/__tests__/pageDrawTriggers.test.tsx` → U17. `ReaderLinkRedirect.tsx`, `ReaderLinkRedirect.test.tsx`,
`MushafScreenLinkPage.test.tsx`, `readerLinkStack.test.ts`, `store/__tests__/mushafNavigationStore.test.ts` → U9.
`pagerDirection.ts` + test → U8. `readerListKey.ts` + test → U6. `mushafLayout.test.ts` → U2, U3.
`ReadingPageView.size.test.tsx` → U5. `main.metrics-parity.test.ts` → S1 (shrink; keep the U4 parity).
`qcf/__tests__/QCFPage.layout.test.tsx` → S1 (#364 part) + U17 (#272 part). `qcfFontSizing.ts`,
`qcfLayoutCache.test.ts` → S1 (delete). `MushafPreloadService.hydration.test.ts` → U15.
`MushafSettingsContent.wbwCheckbox.test.tsx` → U11. `utils/skiaDeferredDispose.ts` + test → U1.
`services/mushafRestoreSignal.ts` + test → QARIAH-ONLY. `QuranReflectAyahReflections.tsx` → SEAM-CONSUMER.

## E. Notes for the adversarial reviewer

- **MSH-U17 is the biggest single item.** It is ~265 of the 411 diverged lines in `main.tsx`. If upstream
  declines a native module, a fallback SEAM-CANDIDATE exists: a `branding.mushafReaderContainer` component
  slot (default: render children) plus a page-paint context. That would retire the ~206-line re-indent and
  the wrapper, but not the `onDraw` props. I did not weigh the stage's user value; it fixes a ~300 ms
  cosmetic artifact with ~2,700 lines of code and tests. A reviewer may fairly argue for dropping the stage
  (REVERT) instead. The cost of that: the iOS rotation artifacts return, and U1's crash fix still stays.
- **MSH-U13 confidence is medium.** Upstream boots the preload early, so the race needs a cold mount before
  the preload. I did not reproduce it.
- **MSH-U12** rests on Qariah's #55 device report; I did not re-verify on upstream code.
- **MSH-U14's perf half** only pays for Bayaan if Bayaan also skips the boot open. The race half (empty
  sheet before the boot open ends) stands on its own but is timing-dependent.
- **MSH-U15** must wait for #380. Without the write guard, the timeout trades an endless spinner for a
  possible settings wipe.
- **MSH-U18 / S4** is a product choice, not a bug. I list it as GENERIC-FIX only so Osman decides; the
  minimum-divergence answer is S4 if he declines.
- **Weak keep:** the DK-cache subscription in `app/mushaf.tsx`. It exists only because of
  `deferMushafPreload`. If the shell area decides to upstream the deferred preload as a boot option, this
  becomes part of that PR.
- **Weak keep:** the v17 migration guard. It can go once no Qariah install still has persisted version < 17.
  I did not check which version production 3.2.1 (release lines, Expo 55) persists.
- **QuranView** is also in the player_audio list. U1, U20, S2 and S5 should be de-duplicated with that report.
- **Comment weight.** U2 and U3 carry ~150 lines of comments in `constants.ts`. Trim them in the upstream PR;
  the line counts above give both the logical and the commented size.
- Prettier and ESLint claims in U12/U14 come from running the pinned `node_modules` prettier 3.8.1 and ESLint
  on `git show upstream/develop:<file>` via stdin (read-only).
