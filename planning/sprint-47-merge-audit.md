# Sprint 47 — divergence-survival audit of the Pass C merge (Task 2, S47.1)

Merge commit `5b63e227`. Parents: `ce8e5dff` (Qariah) and `91c63554` (upstream). Merge base: `fca03eed`.
This audit applies S24 rule #4: each Qariah piece in a hand-resolved file must survive the merge.

## Method

- File list: `git show --remerge-diff --name-only 5b63e227` (76 files, which include the 3 modify/delete files
  and the test and tooling files that the merge commit also changed).
- Qariah pieces: the net Qariah diff `git diff fca03eed ce8e5dff -- <file>`, the Qariah commits
  `git log --no-merges ce8e5dff ^91c63554 -- <file>`, and the `DIVERGENCE_LEDGER.md` rows for the file.
  The net diff also holds the edits that the Pass A and Pass B merge commits made.
- Survival check, two passes:
  1. A script found each Qariah-added line that is not in `HEAD`, and each Qariah-removed line that is in `HEAD`
     again. A person then read each hit in `HEAD`.
  2. A script checked that each Qariah hunk occurs in `HEAD` in the same order, so a line that matches by chance
     at a different location does not count. A person then read each hunk that failed.
- Then a person read the high-risk files in full at `HEAD`: `QCFPage.tsx`, `QCFLayoutCacheService.ts`,
  `app/_layout.tsx`, `ReciterProfile.tsx`, `mushafSettingsStore.ts`, `LockScreenService.ts`, the Settings
  screens and the mini-player.
- Scripts and per-file output: `~/claude/.scratch/sprint-47/task2/`.

Result: no Qariah piece was lost. Each missing line is one of these:

- A Qariah English literal that changed to an upstream `t()` key with the same English text.
- A Qariah line that upstream made RTL-aware (for example `inverted` → `inverted={!isRTL}`).
- A Qariah piece that upstream now does in the same way.

Four copy strings now show upstream's English, not Qariah's English. The "Superseded" list below names them for Task 6.
No restore commit was necessary.

## Table

| File | Qariah pieces | Status |
|---|---|---|
| `android/app/src/main/res/values/bayaan_widgets.xml` | Scheme `qariah`, "Qariah Now", widget booleans (`d759febb`, #270, #153)<br>Hijri / Occasion booleans, "occasions" in the Now description | kept<br>superseded: upstream removed the Hijri and Occasion widgets (both were off) |
| `app.config.js` | File deleted; Qariah config is `app.config.ts` (`a9bf4289`) | kept (deleted); upstream's plugin changes are in `app.config.ts` |
| `app.config.ts` | All Qariah config (15 commits: OAuth scheme strip `378ad5e5`, widgets `d759febb`, boot splash `1f6023f2`, EAS ids) | kept (the merge only added the Pass C plugins) |
| `app/(tabs)/(a.home)/_layout.tsx` | No dead `settings/*` screens (`ebfa964d`)<br>`browse-all-surahs` screen and title (`86f44ade`) | kept<br>kept (titles use upstream keys, same English) |
| `app/(tabs)/(a.home)/adhkar/saved/index.tsx`, `[dhikrId].tsx` | `ListRenderItemInfo` typing (`f6a52f8a`) | kept |
| `app/(tabs)/(a.home)/reciter/browse.tsx` | `country`, `countryName`, `translation`, `translationName` params and titles (`04ac169b`, `c00879e6`); `hasPhoto` (RFC-012) | kept (the surah title and "Browse All" use upstream keys, same English) |
| `app/(tabs)/(c.collection)/collection/notes.tsx` | `verseNotes` gate (`d2c0f1f2`)<br>Personal Notes / Reflections views (`6dc85513`, `1af1fb12`, `33c6f9b5`)<br>Personal empty subtitle "Add personal notes to verses to see them here." | kept<br>kept (personal count uses upstream key, same English)<br>superseded: upstream key, same meaning ("Add notes to verses…"); Task 6 `en` override if wanted |
| `app/(tabs)/(c.collection)/collection/uploads.tsx` | `userUploads` gate (`d2c0f1f2`) | kept |
| `app/(tabs)/(c.collection)/index.tsx` | Personal Notes / Reflections split (`33c6f9b5`); `verseNotes`, `userUploads` gates (`d2c0f1f2`) | kept (uploads row uses upstream keys, same English) |
| `app/(tabs)/(d.settings)/_layout.tsx` | No `account` screen; `sign-in`, `data` screens (`590dd1ba`, `73c93b26`, `b143041b`) | kept |
| `app/(tabs)/(d.settings)/about.tsx` | Sprint 32 copy (`a42abeca`); 5-tap Sentry test (`a920c656`); build number (`f4f250dc`); three removed rows | kept (`QARIAH_HIDDEN_ABOUT_KEYS` filters `personalization`, `wordByWord`, `learningTools`) |
| `app/(tabs)/(d.settings)/credits.tsx` | "Built on" section (`590dd1ba`, `cf958b15`) | kept |
| `app/(tabs)/(d.settings)/default-reciter.tsx` | Full sorted list when the query is empty; list header hint; `keyboardShouldPersistTaps` (`590dd1ba`)<br>Name-substring search<br>Hint "Only reciters with the complete Quran are shown" | kept<br>superseded: upstream's `rankReciters` ranks a query<br>superseded: upstream key, same meaning (no "the"); Task 6 `en` override if wanted |
| `app/(tabs)/(d.settings)/index.tsx` | Account section, sign-out modal; Background Playback row (`c5ddce27`); analytics toggle (`81b59458`); Copy debug ID + support email with debug block (`abc54961`, `a7a26b52`); `branding.urls.github`<br>GitHub row "is open source" | kept (analytics text uses upstream keys, same English)<br>superseded until Task 6: upstream says "is now open source" (merge notes §4) |
| `app/(tabs)/_layout.tsx` | Tab names Listen and Mushaf, headphones icon, no `home` PNG (`4232e1b3`) | kept |
| `app/_layout.tsx` | Qariah import block (#243, `a324f979`); `qariahSentryOptions()` + `initQariahSentryScope()`; module-scope PostHog client (`912e60a4`); `QariahRootEffects`; `AuthProvider` + `AuthTelemetry`; `UserStateProvider` inside the gesture root; `onboarding` screen; boot path, splash watchdog, #53 force-reveal; cold-start link replay (39 commits)<br>Mushaf screen `animation: 'slide_from_right'` | kept<br>superseded: upstream picks the side by RTL |
| `app/mushaf.tsx` | Content-stall watchdog (`1e5fc5ce`); DK readiness (`54797bfe`, `e68eeec7`); orientation guard (`ee986352`) | kept |
| `components/BackButton.tsx` | No safe-area inset (`5365375f`, TECH_DEBT #274) | kept |
| `components/ErrorBoundary.tsx` | #455 screen: report, flush, retry, reference (`280d02f6`, `164d16af`, `3b556527`) | kept |
| `components/MushafSettingsContent.tsx` | #234: the font-size / translation section is not gated on view mode (`49d4c6bd`) | kept (labels use upstream keys, same English) |
| `components/ReciterBrowse.tsx` | `startNewChain` selector (`9dc108a8`) | superseded: upstream deleted the file; no file imports it |
| `components/RecitersView.tsx` | Country and translation rows, callbacks, memo comparators, `getItemLayout` widths (21 commits, `c00879e6`…`3a11aac4`)<br>"Browse by Rewaya" title<br>`MemoizedFlatList` comparator without `theme` (`9a3b521a`) | kept (adhkar tile offset added)<br>superseded until Task 6: upstream key "Explore by Rewayah" (merge notes §2)<br>superseded: a lint-only removal; upstream compares `theme` again (a theme change re-renders, no other effect) |
| `components/SurahItem.tsx` | Ayah range (`e6f25db5`); narrow player selectors (`b1e3b3f2`) | kept (range text through `localizeDigits`) |
| `components/SurahsView.tsx` | Open Notes button (`566160f8`, `90aac5d9`) | kept |
| `components/auth/__tests__/V1RestoreModal.zeroMerge.test.ts` | Zero-merge tests (`97c1ea0e`, `dcb923e0`) | kept (MMKV mock moved into the factory) |
| `components/browse/BrowseReciters.tsx` | Country / translation filters, surah recitation rows, count line (11 commits, `04ac169b`…`fef54bf0`) | kept (search uses upstream's `rankReciters`; reciter count uses upstream key, same English) |
| `components/browse/BrowseSurahs.tsx` | `forceBrowseAll` (`86f44ade`) | kept |
| `components/browse/FilterModal.tsx` | `qariahRecitationStyleFilter` gate (`75f908d5`) | kept (labels use upstream keys, same English) |
| `components/cards/RewayatCard.tsx` | Gradient mesh palette (`04ac169b`, `86f44ade`, `33c6f9b5`) | kept |
| `components/cards/SurahCard.tsx` | Ayah range (`e6f25db5`); scalar selectors (`2f03e8ae`, #173) | kept |
| `components/hero/BrowseAllHero.tsx` | `RECITERS` faces (`331acbba`); letter spacing 0.5 | kept (through `latinLetterSpacing`) |
| `components/hero/RandomRecitationHero.tsx` | Single "Shuffle" label and style (`331acbba`); store selector (`9dc108a8`) | kept |
| `components/modals/WhatsNewModal.tsx` | Title "What's new in Qariah" (`5eebcd55`) | superseded: upstream's `Trans` with `branding.appName` gives the same text |
| `components/modals/WhatsNewOnboarding/DotIndicator.tsx` | `DOT_INDICATOR_HEIGHT` (`330c3b68`) | kept |
| `components/modals/WhatsNewOnboarding/index.tsx` | #351 card height budget; button above the dots; button role and label; resize re-anchor (`330c3b68`) | kept (re-anchor uses `scrollToIndex` for RTL; `getItemLayout` is present) |
| `components/mushaf/__tests__/rotationStageGeometry.renderer.test.tsx` | Renderer cross-check (`2f03edb0`) | kept (font-variant mock added) |
| `components/mushaf/main.tsx` | `MushafRotationStage`; `listKey` (#258, #275); `DKPageView` memo (#272); `metrics` on `ReadingPageView` (#265); settings `testID` (`7d5b5ec6`); keep-awake guard; metric props to `QCFPage` (#364)<br>`inverted`, "Juz N" and page labels | kept<br>superseded: upstream `inverted={!isRTL}` and localized labels |
| `components/mushaf/qcf/QCFPage.tsx` | Seven optional metric props (#364, `efca38af`); `centerShortPages` (#358, `4f0ff769`); `onDraw` + `useCommitReport` + set-ready-once (#272, `6b7106f2`); zero-width guard; divider `fontMgr` dependency; memoised page style | kept (font size from `widestRef` and the live width) |
| `components/mushaf/qcf/__tests__/QCFPage.layout.test.tsx` | #364 geometry tests; #272 source guard (`3d596ddc`, `4f0ff769`, `6b7106f2`) | kept (adapted to upstream's canvas overflow and `setLoadedFont`) |
| `components/player/v2/FloatingPlayer/index.tsx` | Separate a11y controls + `testID`s (`67690145`, `bfa06a50`); spacing (`96c8c53c`); load-race `busy` state; ✕ (`4cacd7ac`, #266) removed by #227 (`55405337`) | kept (a11y text uses upstream keys, same English; no ✕) |
| `components/player/v2/MiniPlayer/index.tsx` | Same as FloatingPlayer, plus iOS 26 row centring (`4d77e494`, #421) | kept |
| `components/player/v2/PlayerContent/QueueList.tsx` | Remove control on each row (`84e8bdbf`); queue title dependency | kept |
| `components/player/v2/PlayerContent/QuranView/WBWVerseView.tsx` | `disposeAfterPendingDraws` (`62335a37`, #458) | kept |
| `components/player/v2/PlayerContent/TrackInfo.tsx` | Ayah range (`e6f25db5`) | kept (through `localizeDigits`) |
| `components/reciter-profile/ReciterProfile.tsx` | "DO NOT DROP" single-tab gate (`cae7bb06`, `1c01970a`); stall watchdog (`3c6b217a`); `uploadsTabEnabled` (`d2c0f1f2`); Qariah events (`fba10d0b`) | kept (uploads label uses upstream key, same English) |
| `components/reciter-profile/components/ReciterHeader/index.tsx` | Recitation count, narration line (`7e53df73`); country / translation chips, bio with Read more (`c00879e6`)<br>Centred layout | kept<br>superseded: upstream #378 editorial header, start-aligned (Task 4 design review) |
| `components/sheets/VerseActionsSheet.tsx` | Personal Notes / Reflections entries; `coloredHighlights`, `verseNotes` gates (10 commits) | kept (highlight labels use upstream keys, same English) |
| `components/sheets/VerseNoteSheet.tsx` | Saving state; Reflection labels; background QF push; pulled-reflection edit (`2fec8a2e`) | kept ("Save Note" / "Update Note" use upstream keys, same English) |
| `components/sheets/verse-actions/NoteContent.tsx` | Saving state; Reflection labels (`566160f8`, `33c6f9b5`) | kept |
| `components/tablet/TabletSidebar.tsx` | Brand text "Qariah" (`4232e1b3`) | superseded: upstream shows `branding.appName` |
| `data/changelog.json` | Qariah What's New entries (`590dd1ba`, `a42abeca`) | kept |
| `data/onboardingPages.ts` | Qariah page set and copy (6 commits, `dd8d8e7b`…`cf958b15`) | kept (10 Qariah pages; upstream's 2.3 pages not shipped) |
| `i18n/__tests__/languages.test.ts` | None (upstream test) | n/a (reads `app.config.ts`) |
| `ios/Bayaan/Info.plist` | File deleted (`43d7ca5a`) | kept (deleted); `CFBundleLocalizations` is in `ios/Qariah/Info.plist` |
| `ios/Podfile.lock` | `ExpoSecureStore`, `QariahMemory`, `RotationStage` pods (`75e4c326`, `ba923c25`, `e359d1e3`) | kept (checksums: Task 3 `pod install`) |
| `ios/Podfile.properties.json` | None | n/a (`mainTarget` set to `Qariah` in the merge) |
| `ios/Qariah.xcodeproj/project.pbxproj` | Project identity, widget target (`e359d1e3`, `1d1dc948`), build numbers<br>Widget compile conditions | kept<br>superseded: the plugin output for upstream's widget set (no Hijri / Occasion; VOTD accessory off) |
| `ios/Qariah/Info.plist` | All Qariah keys (33 commits) | kept |
| `ios/ShareExtension/PrivacyInfo.xcprivacy` | Qariah entries (`f800474e`) | kept (same entries, upstream order) |
| `modules/bayaan-car/ios/CarTemplateBuilder.swift` | Pass B temporary Xcode 26 fix (ledger, Sprint 46 row) | superseded: `HEAD` is byte-identical to upstream `91c63554` |
| `package-lock.json` | Lockfile | n/a (regenerated; `npm ci` passed) |
| `package.json` | `name`, `version`; `bootstrap`, `android` (Java 21), `publish-trending` scripts; jest ignore + react single-instance pin; Qariah dependencies (`8b25ec10`, `75e4c326`, `3c06b537`, `0fb6b0a6`)<br>Android-only `expo-audio` `buildFromSource` (`70d381c6`)<br>`expo-secure-store` `~56.0.0` | kept<br>superseded: upstream builds `expo-audio` from source on both platforms; the runBlocking patch it served was reverted (`577c11f1`, #227)<br>superseded: SDK 57 version `~57.0.4` |
| `scripts/check-branding.sh` | Qariah script (`32b284a1`) | kept (allowlist line added for an upstream test fixture) |
| `services/analytics/AnalyticsService.ts` | `signedIn` super property (`d5bb49de`, `9750eb0f`); privacy back-port (`81b59458`); other Qariah events (20 commits) | kept |
| `services/analytics/__tests__/AnalyticsService.test.ts` | `expo-device` / `__DEV__` stubs; signed-in tests | kept |
| `services/audio/ExpoAudioProvider.tsx` | Playback sentinel (`f52f66c7`); background-stop report (`aec8b021`); POST_NOTIFICATIONS request (`73c93b26`, `10506c3e`); `stop()` session release (`96576cc1`) | kept |
| `services/audio/LockScreenService.ts` | Clear the main controls when the queue has no track (`4a2f2a9d`, `8c13a7a2`, #235) | kept (inside upstream's adhkar guard; adhkar is off, so the behaviour is the same) |
| `services/dataService.ts` | Live catalog URL, `catalogFallback`, `bundleFirstCatalog`, `applyAssetProxy`, `DATA_VERSION = '9'`, `SurahMetadata` / `formatAyahRange` (13 commits) | kept |
| `services/mushaf/QCFLayoutCacheService.ts` | `widestRef` shape and validator (`efca38af`, `4f0ff769`) | kept (key now carries the content width, from upstream; `SCHEMA_VERSION` 3) |
| `services/mushaf/__tests__/QCFLayoutCacheService.test.ts` | None (upstream test) | n/a (adapted to the Qariah shape) |
| `services/mushaf/__tests__/qcfLayoutCache.test.ts` | #364 cache tests (`3d596ddc`, `4f0ff769`) | kept (width argument added) |
| `services/userState/__tests__/v1Restore.merge.test.ts` | v1 restore merge tests (`97c1ea0e`, `7545a9b3`, `dcb923e0`, `0ae3a830`) | kept (MMKV mock moved into the factory) |
| `services/widgets/__tests__/enabledWidgets.test.ts` | Pass B merge edits (Qariah flag isolation) | kept |
| `store/adhkarSettingsStore.ts` | `guardedJSONStorage` (`0f03d322`, #329) | kept |
| `store/mushafSettingsStore.ts` | `guardedJSONStorage` (`0f03d322`); v17 migration keeps a saved choice (`b143041b`) | kept (`version: 19`; both migrations run) |

## Restored

None. No Qariah piece was dropped, so no restore commit was necessary.

## Superseded

Upstream does the same thing, or the piece is no longer necessary:

1. `components/ReciterBrowse.tsx`: upstream deleted the dead file.
2. `modules/bayaan-car/ios/CarTemplateBuilder.swift`: identical to upstream. The Pass B fix retires.
3. `package.json` Android-only `expo-audio` build-from-source: upstream covers both platforms. The patch that needed it was reverted in #227.
4. `components/modals/WhatsNewModal.tsx`, `components/tablet/TabletSidebar.tsx`: upstream reads `branding.appName`.
5. RTL-aware upstream lines: `inverted={!isRTL}` and the localized labels in `components/mushaf/main.tsx`; the
   Mushaf screen animation in `app/_layout.tsx`.
6. The Hijri / Occasion widget values in `bayaan_widgets.xml` and the pbxproj compile conditions: upstream removed
   those widgets.
7. `default-reciter.tsx` search: upstream's `rankReciters` ranks the query. The full list for an empty query stays.
8. `RecitersView.tsx` `theme` in the `MemoizedFlatList` comparator: a lint-only Qariah removal. Upstream's comparison is harmless.
9. `ReciterHeader` centred layout: upstream's editorial header. Task 4 reviews the design.
10. Qariah English literals that became upstream `t()` keys with the same English text (list in the table).

Copy strings that now show upstream's English. Each has the same meaning. Task 6 can restore the Qariah wording
with an `en` override in the `qariah` namespace:

| Where | Qariah English | Upstream English now | Key |
|---|---|---|---|
| `components/RecitersView.tsx` | Browse by Rewaya | Explore by Rewayah | `home:home.exploreByRewayah` (merge notes §2) |
| `app/(tabs)/(d.settings)/index.tsx` | {appName} is open source. … | {appName} is now open source. … | `settings:index.items.github.description` (merge notes §4) |
| `app/(tabs)/(d.settings)/default-reciter.tsx` | Only reciters with the complete Quran are shown | Only reciters with complete Quran are shown | `settings:defaultReciter.completeOnly` (new in this audit) |
| `app/(tabs)/(c.collection)/collection/notes.tsx` | Add personal notes to verses to see them here. | Add notes to verses to see them here | `collection:notesScreen.emptySubtitle` (new in this audit) |

## TECH_DEBT #207 and the CarTemplateBuilder fix

- **TECH_DEBT #207 ("Upstream the QCF landscape/iPad metrics fix to Bayaan"): can close.** Upstream commit
  `699dccb5` ("fix: size QCF pages for responsive reader layouts", in `91c63554`) fixes the same defect in a
  different shape:
  - `QCFPage` takes a required `metrics: MushafLayoutMetrics`, and `main.tsx` passes it.
  - The layout cache key includes the content width, so a portrait font size cannot reach a landscape render.

  The Qariah PR to upstream is not necessary now. Qariah's seven optional metric props are redundant: `main.tsx` passes `metrics` and the same seven
  values. A later cleanup can remove them, and the `widestRef` cache shape too, to make the fork smaller. Update
  the `DIVERGENCE_LEDGER.md` #207 rows ("upstream PR owed") at close. `centerShortPages` (#358) and the #272
  `onDraw` work are not in upstream and stay Qariah divergences.
  Note: `TECH_DEBT.md` has three rows with the id #207 (the QCF row, the playback-wedge decision row and the
  splash force-reveal row). This verdict is for the QCF row only.
- **CarTemplateBuilder (Pass B temporary fix): can close.** `git diff 91c63554 HEAD --
  modules/bayaan-car/ios/CarTemplateBuilder.swift` is empty. Upstream uses the same
  `CPListImageRowItemCardElement.maximumImageSize` call. No `#available(iOS 27` check remains in `modules/` or
  `targets/`. Change the ledger row from "Temporary" to "Retired" at close. Task 3 builds iOS with Xcode 26, which
  confirms the compile.
