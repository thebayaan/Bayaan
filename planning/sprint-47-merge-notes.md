# Sprint 47 — Pass C merge notes (Task 1, S47.1)

Merge commit `5b63e227`. Parents: `ce8e5dff` (sprint branch) and `91c63554` (`upstream/develop`, 2026-10-18).
Merge base: `fca03eed` (the Pass B base). 63 files had a conflict. 3 of them were modify/delete.
`git show --remerge-diff 5b63e227` shows each hand resolution.

Rule used in each file: take upstream's change, then apply each Qariah piece again on top.
Where Qariah copy has the same meaning as upstream text, the merge uses upstream's `t()` key.
Where Qariah copy is different, it stays an English literal. Tasks 5–6 move these literals to the `qariah` namespace.

## 1. Modify/delete decisions

| File | Decision | Notes |
|---|---|---|
| `app.config.js` | Kept deleted (Qariah uses `app.config.ts`). | Ported to `app.config.ts`: `['expo-localization', {supportedLocales: {ios: ['en', 'ar']}}]` and the six no-option plugins `expo-asset`, `expo-font`, `expo-image`, `expo-sharing`, `expo-status-bar`, `expo-web-browser`. No Bayaan names, URLs or identifiers. `npx expo config --type prebuild` evaluates. |
| `ios/Bayaan/Info.plist` | Kept deleted (Qariah uses `ios/Qariah`). | `CFBundleLocalizations` (`en`, `ar`) added to `ios/Qariah/Info.plist` (the `expo-localization` plugin writes the same value). `RCTMetroPort = $(RCT_METRO_PORT)` is left for the Task 3 prebuild. |
| `components/ReciterBrowse.tsx` | Upstream deletion accepted. | Dead file on both sides (no imports). The Qariah change from Sprint 30 is not needed. |

## 2. Hand-resolved files

| File | Side taken | Qariah pieces kept | Notes / follow-ups |
|---|---|---|---|
| `package.json` | Upstream versions | `name`, `version`, scripts (`bootstrap`, `android` with Java 21, `publish-trending`), jest `modulePathIgnorePatterns` + `moduleNameMapper` (react single-instance pin), Qariah deps (`@quranjs/api`, `expo-secure-store` ~57.0.4, `react-native-mmkv` 4.2.0 exact, `@testing-library/react-native`, `mongodb`, `svg-path-bbox`) | Upstream's jest `setupFilesAfterEnv` added. One `expo` block: upstream's (`install.exclude: react-native-screens`, `autolinking.buildFromSource: ["expo-audio"]` for both platforms, for upstream's lock-screen patch). Qariah's Android-only block removed (its runBlocking patch was reverted in #227). `fuse.js` dropped (upstream removed it; no Qariah import). `expo install --check` wants newer patch versions (expo 57.0.30 and five others); upstream's pins kept. |
| `package-lock.json` | Regenerated | — | `npm install`, then `npm ci` (both exit 0). Patches apply: `expo-audio+57.0.5`, `react-native-mmkv+4.2.0`, `@bacons/apple-targets+5.0.0`. |
| `app.config.ts` | Qariah file | All | See §1. |
| `ios/Qariah/Info.plist` | Qariah file | All | `CFBundleLocalizations` added. |
| `ios/Podfile.lock` | Upstream | `ExpoSecureStore`, `QariahMemory`, `RotationStage` entries | Task 3: `pod install` (the ExpoSecureStore version, 56.0.4, and the Podfile checksum are stale). |
| `ios/Podfile.properties.json` | Merged | — | Upstream's new `expo.inlineModules.xcodeProjectTargets` named `mainTarget: "Bayaan"`; changed to `"Qariah"`. |
| `ios/Qariah.xcodeproj/project.pbxproj` | Qariah | Project identity | Widget `SWIFT_ACTIVE_COMPILATION_CONDITIONS` updated to the plugin output for upstream's widget set (no Hijri / Occasion; `BAYAAN_NO_WIDGET_VERSE_OF_THE_DAY_ACCESSORY` added). Task 3: upstream's prebuild also adds `PODFILE_DIR = "$(SRCROOT)"`. |
| `ios/ShareExtension/PrivacyInfo.xcprivacy` | Upstream | — | Same entries; only the order differed. |
| `modules/bayaan-car/ios/CarTemplateBuilder.swift` | Upstream | — | Retires the Pass B temporary fix: upstream uses the same `CPListImageRowItemCardElement.maximumImageSize` call, so it compiles with Xcode 26.6. Update the ledger row "Temporary" to "Retired" at close. |
| `android/app/src/main/res/values/bayaan_widgets.xml` | Qariah values | Scheme `qariah`, "Qariah Now", widget booleans | Upstream removed the Hijri and Occasion widgets and "occasions" from the Now description. Description is now the plugin output for Qariah: "listening or bedtime". |
| `services/dataService.ts` | Merged | Catalog provider, `catalogFallback`, `applyAssetProxy`, `DATA_VERSION = '9'`, `SurahMetadata` | Upstream's `markRecitersUpdated()` (search index) and `rankSurahs` search added. |
| `services/analytics/AnalyticsService.ts` + test | Both | `signedIn` super property; test's `expo-device` / `__DEV__` stubs | Upstream's `readyListeners` and timestamped capture added. |
| `services/audio/LockScreenService.ts` | Both | Clear main controls after a Mushaf session when the queue lost its track | Now inside upstream's `if (!this.adhkarPlayer)` guard. |
| `services/audio/ExpoAudioProvider.tsx` | Both | Playback sentinel, background-stop report, POST_NOTIFICATIONS request | Upstream starts the adhkar playback engine, Live Activity sync and session saving at every provider init, also with `adhkar` off. **Task 4:** decide whether to gate them on `isFeatureEnabled('adhkar')`. |
| `store/mushafSettingsStore.ts` | Both | `guardedJSONStorage`, v17 reflections migration | `version: 19` (upstream's; it is higher). Upstream's v19 migration sets `showTajweed` for `qcf_v2`. Both migrations run. |
| `store/adhkarSettingsStore.ts` | Both | `guardedJSONStorage` | Upstream's language-aware defaults added. |
| `app/_layout.tsx` | Both | `QariahRootEffects`, `AuthProvider` + `AuthTelemetry`, `UserStateProvider` inside the gesture root, `onboarding` screen, boot path, Sentry options, cold-start link replay | Upstream's `LocaleDirContext.Provider` sits inside `AuthProvider`. Upstream's `adhkar-playing` screen, RTL direction styles and `unstable_settings` added. |
| `app/(tabs)/_layout.tsx` | Upstream structure | Tab names Listen and Mushaf, the headphones SF symbol, no `home` PNG icon | Search, Collection and Settings use upstream's `t()`. |
| `app/(tabs)/(a.home)/_layout.tsx` | Upstream | No dead `settings/*` screens; `browse-all-surahs` screen | Title uses upstream's `t('browse.allSurahs')`. |
| `app/(tabs)/(a.home)/reciter/browse.tsx` | Both | `country`, `countryName`, `translation`, `translationName` params and titles | — |
| `app/(tabs)/(a.home)/adhkar/saved/{index,[dhikrId]}.tsx` | Both | `ListRenderItemInfo` typing | Import union. |
| `app/(tabs)/(c.collection)/index.tsx` | Qariah structure | Personal Notes / Reflections split, `verseNotes` and `userUploads` flags | Uploads row uses upstream's keys. |
| `app/(tabs)/(c.collection)/collection/notes.tsx` | Qariah structure | Personal / Reflection views | Personal count and empty subtitle use upstream's keys. |
| `app/(tabs)/(c.collection)/collection/uploads.tsx` | Both | `userUploads` gate | — |
| `app/(tabs)/(d.settings)/_layout.tsx` | Upstream | No `account` screen; `sign-in` and `data` screens | Upstream's `language` screen added. |
| `app/(tabs)/(d.settings)/index.tsx` | Upstream structure (`getSettingsSections(t)`) | Account section, Background Playback row (Android), support email with debug block, Copy debug ID row, `branding.urls.github`, sign-out modal | Analytics toggle uses upstream's keys (same text). Upstream's Language row added. |
| `app/(tabs)/(d.settings)/about.tsx` | Upstream structure | Sprint 32 copy (Alhamdulillah, mission, commitment), the 5-tap Sentry test, build number | The three removed rows are filtered at render (`QARIAH_HIDDEN_ABOUT_KEYS`), so upstream's key lists stay unchanged. |
| `app/(tabs)/(d.settings)/credits.tsx` | Upstream | "Built on" section | — |
| `app/(tabs)/(d.settings)/default-reciter.tsx` | Both | Full sorted list when the query is empty | A query uses upstream's `rankReciters`. Header hint and empty text use upstream's keys. |
| `app/mushaf.tsx` | Both | Content-stall watchdog import | — |
| `components/BackButton.tsx` | Qariah | No safe-area inset (TECH_DEBT #274) | Upstream's `flipX` icon added; its RTL inset logic is not used. |
| `components/ErrorBoundary.tsx` | Qariah | #455 screen (report, flush, retry, reference) | Upstream only translated its one-line message. |
| `components/MushafSettingsContent.tsx` | Both | #234: the section is not gated on view mode | Labels use upstream's keys. |
| `components/RecitersView.tsx` | Both | Country and translation rows and callbacks | Upstream's adhkar tile offset applied to Qariah's `getItemLayout`. **Task 6:** the Rewaya row now shows upstream's "Explore by Rewayah" (`home.exploreByRewayah`); restore "Browse by Rewaya" with an `en` override. |
| `components/SurahItem.tsx`, `components/cards/SurahCard.tsx`, `components/player/v2/PlayerContent/TrackInfo.tsx` | Both | Ayah range (Sprint 20); SurahItem scalar selectors (#184) | The range follows upstream's meaning line, with `localizeDigits`. `formatAyahRange` is English (Tasks 5–6). |
| `components/SurahsView.tsx` | Both | Open Notes button (`verseNotes`) | — |
| `components/browse/BrowseReciters.tsx` | Both | Country / translation filters, surah recitation rows | Search uses upstream's `rankReciters`. |
| `components/browse/BrowseSurahs.tsx` | Both | `forceBrowseAll` | — |
| `components/browse/FilterModal.tsx` | Both | `qariahRecitationStyleFilter` gate | Labels use upstream's keys. |
| `components/cards/RewayatCard.tsx` | Both | Gradient mesh palette | — |
| `components/hero/BrowseAllHero.tsx` | Both | `RECITERS` faces, letter spacing 0.5 | Through `latinLetterSpacing`. |
| `components/hero/RandomRecitationHero.tsx` | Both | Single "Shuffle" label and its style | Upstream's translated toasts kept. |
| `components/modals/WhatsNewModal.tsx` | Upstream | — | `Trans` with `branding.appName` gives the same "What's new in Qariah". |
| `components/modals/WhatsNewOnboarding/{index,DotIndicator}.tsx` | Both | #351 card height budget, footer order, `DOT_INDICATOR_HEIGHT`, tablet-capped scale, resize re-anchor | Upstream's RTL scroll and dot shrink added. The re-anchor now uses `scrollToIndex` (a raw offset counts from the last page in RTL). Device check owed in Arabic. |
| `components/mushaf/main.tsx` | Qariah render tree | `MushafRotationStage`, `listKey`, `DKPageView` memo (#272), `metrics` on `ReadingPageView` (#265), mushaf settings `testID`, keep-awake guard | Upstream's `inverted={!isRTL}`, `appLayoutDirection`, localized juz and page labels added. |
| `components/mushaf/qcf/QCFPage.tsx` | Upstream (V4 tajweed fonts, error view, `metrics`) | Optional metric props (#364), `centerShortPages` (#358), `onDraw` + `useCommitReport` and the "set ready once" rule (#272), zero-width guard, divider `fontMgr` dependency, memoised page style | Font size comes from Qariah's `widestRef` and the live width. The cache keeps Qariah's shape under upstream's width key. Both sides had fixed #364; TECH_DEBT #207 can probably close (Task 2). |
| `services/mushaf/QCFLayoutCacheService.ts` | Auto-merge + edit | `widestRef` shape | `SCHEMA_VERSION` 3: neither side's v2 store may be reused. |
| `components/player/v2/{FloatingPlayer,MiniPlayer}/index.tsx` | Both | `testID`s, `accessibilityState` busy (#179, #401) | Labels use upstream's keys. |
| `components/player/v2/PlayerContent/QueueList.tsx` | Both | Queue title dependency | — |
| `components/player/v2/PlayerContent/QuranView/WBWVerseView.tsx` | Both | `disposeAfterPendingDraws` (GH #458) | — |
| `components/reciter-profile/ReciterProfile.tsx` | Both | Watchdog, "DO NOT DROP" single-tab gate (present, unchanged), `uploadsTabEnabled` | Uploads label uses upstream's key. |
| `components/reciter-profile/components/ReciterHeader/index.tsx` | Upstream (#378 editorial header) | Recitations count, narration line, country / translation chips, bio with Read more | The Qariah rows sit under the name, start-aligned. **Task 4:** review the design (the meta row and the narration line overlap). |
| `components/sheets/VerseActionsSheet.tsx` | Both | Personal Notes / Reflections entries, `coloredHighlights` and `verseNotes` gates | `QARIAH_SCREEN_TITLES` wins over upstream's title keys for `note` and `reflection`. Highlight labels use upstream's keys. |
| `components/sheets/VerseNoteSheet.tsx`, `components/sheets/verse-actions/NoteContent.tsx` | Both | Saving state, Reflection labels | "Save Note" / "Update Note" use upstream's keys. |
| `components/tablet/TabletSidebar.tsx` | Upstream | — | `branding.appName` shows "Qariah". |
| `data/changelog.json` | Qariah | All Qariah entries | Upstream's 2.3 entry ("Wherever You Are") is a Bayaan release note; not shipped. |
| `data/onboardingPages.ts` | Qariah page set | Qariah pages and copy | Upstream's i18n structure and `updateOnly` field. Pages whose text is the same as upstream use upstream's keys. Upstream's 2.3 pages (widgets, CarPlay, Arabic, adhkar playback, Mushaf 1440, search, iPad) are not shipped. |

### Tests and tooling changed after the merge resolution (in the merge commit)

| File | Change | Reason |
|---|---|---|
| `components/mushaf/qcf/__tests__/QCFPage.layout.test.tsx` | Font-variant mock; canvas height includes `canvasBottomOverflow`; #272 source guard reads `setLoadedFont` | Upstream #350 changed these seams. |
| `components/mushaf/__tests__/rotationStageGeometry.renderer.test.tsx` | Font-variant mock | Same. |
| `services/mushaf/__tests__/qcfLayoutCache.test.ts` | Width argument | Upstream's cache key. |
| `services/mushaf/__tests__/QCFLayoutCacheService.test.ts` (upstream) | `widestRef` shape, schema 3 | Qariah's cache shape. |
| `services/widgets/__tests__/enabledWidgets.test.ts` | The isolated flag mock starts from upstream's values | Upstream added a `doMock` that read Qariah's flags. |
| `i18n/__tests__/languages.test.ts` (upstream) | Reads `app.config.ts` | `app.config.js` is deleted in Qariah. |
| `components/auth/__tests__/V1RestoreModal.zeroMerge.test.ts`, `services/userState/__tests__/v1Restore.merge.test.ts` | MMKV store inside the mock factory | `i18n/language.ts` reads MMKV at import time. |
| `scripts/check-branding.sh` | Allowlist for the `'Bayaan'` fixture in `services/audio/__tests__/LockScreenService.adhkar.test.ts` | Upstream test, kept unchanged. |

## 3. New upstream surfaces to check (Task 4)

- Adhkar playback, adhkar lock-screen next/previous, the `adhkar-playing` route and the adhkar Live Activity. `ExpoAudioProvider` starts the engine at boot with `adhkar` off.
- Verse-of-the-day Lock Screen widget (#374): off in Qariah's widget config (compile condition set).
- What's New 2.3 and the 2.3 onboarding pages: not shipped (see §2).
- Reciter editorial header (#378): merged with the Qariah rows; review.
- Search overhaul (#370) and iOS 27 search tab (#353): auto-merged. Check Qariah's Search divergences (RFC-012 chips, country and translation filters, has-photo).
- Reciter picker (#369), Mushaf 1440 tajweed (#350: `showTajweed` turns on for `qcf_v2` readers at the v19 migration).
- Settings → Language (#379, #382): shipped (owner decision O7).
- Deep-link back stack (#372): `unstable_settings` in the root, Home and Settings stacks. Relevant to Task 10 (#281–#283).
- Upstream removed the Hijri date and Occasion widgets (both were off in Qariah).
- `config/featureFlags.ts`: upstream added no keys.

## 4. Qariah English literals inside upstream i18n code (Tasks 5–6)

- `app/(tabs)/_layout.tsx`: "Listen", "Mushaf" (iOS labels; Android and tablet titles).
- `app/(tabs)/(d.settings)/_layout.tsx`: "Sign in", "Your Data".
- `app/(tabs)/(d.settings)/index.tsx`: ACCOUNT section (Signed in, Quran Foundation account, Your data + description, Sign out + description, Sign in to Qariah + description); Background Playback row; Copy debug ID and its toast and alert; "Email us" alert; support email subject suffixes. Override: upstream's GitHub row says "is now open source"; Qariah said "is open source".
- `app/(tabs)/(d.settings)/about.tsx`: Alhamdulillah, mission and commitment bodies (the 5-tap test alert can stay English).
- `app/(tabs)/(d.settings)/credits.tsx`: "Built on" section.
- `app/(tabs)/(c.collection)/index.tsx` and `collection/notes.tsx`: Personal Notes / Reflections labels, titles, empty texts, reflection count.
- `app/(tabs)/(a.home)/reciter/browse.tsx`: "{translation} translation" title.
- `components/browse/BrowseReciters.tsx`: surah recitation count line.
- `components/RecitersView.tsx`: Qariah row titles (Browse by Country, Browse by Translation, Honored Reciters and the other curated rows); the "Browse by Rewaya" override (§2).
- `components/hero/RandomRecitationHero.tsx`: "Shuffle".
- `services/dataService.ts` `formatAyahRange` ("ayah N", "ayahs N–M"), shown by SurahItem, SurahCard and TrackInfo.
- `components/reciter-profile/components/ReciterHeader/index.tsx`: recitation count, "{translation} translation", Read more / Show less, Expand / Collapse bio.
- `components/sheets/VerseActionsSheet.tsx`: Add / Edit / Remove Personal Note, Publish / Edit / Remove Reflection, `QARIAH_SCREEN_TITLES`.
- `components/sheets/VerseNoteSheet.tsx`, `verse-actions/NoteContent.tsx`: "Saving…", "Update Reflection", "Publish Reflection".
- `components/SurahsView.tsx`: "Open Notes" accessibility label.
- `components/ErrorBoundary.tsx`: the #455 screen text.
- `data/onboardingPages.ts`: welcome subtitle and description, the reciters page, the highlighting and memorize descriptions.
- `data/changelog.json`: Qariah's What's New entries.

## 5. Follow-ups for Task 3 (native)

- `expo prebuild` both platforms; `pod install` (Podfile.lock is a hand merge).
- iOS: confirm `RCTMetroPort`, `PODFILE_DIR`, `CFBundleLocalizations`, the widget compile conditions and the URL schemes (`qariah`, `exp+qariah` only).
- Android: upstream's manifest `configChanges` now has `assetsPaths`; `org.gradle.jvmargs` is 4096m / 1024m. `expo-audio` now builds from source on both platforms.
- `npx expo install --check` lists six newer Expo patch versions (expo 57.0.30). Upstream's pins are kept.

## 6. Gate results at the merge commit

- `NODE_OPTIONS=--max-old-space-size=8192 npx tsc --noEmit`: 0 errors.
- `BAYAAN_OVERLAY_DB_DIR=bundled npx jest`: 331 suites passed, 1 skipped (pre-existing `*.alldbs` guard); 3883 tests passed, 2 skipped.
- `bash scripts/check-branding.sh`: pass. `bash scripts/check-url-leaks.sh`: pass.
- Prettier 3.8.1 (`node node_modules/prettier/bin/prettier.cjs --check`): every hand-resolved file passes. Two auto-merged upstream files fail as upstream ships them (`components/ReadingThemeContent.tsx`, `scripts/upload-adhkar-audio.ts`); not changed (CI Prettier is non-blocking).
- ESLint on the hand-resolved files: 48 errors. All are on HEAD already, or come from verbatim upstream lines. The resolutions add no error class. Most are the rules-of-hooks errors from the flag early return in `collection/notes.tsx` and `collection/uploads.tsx` (each gains one, from upstream's new `useTranslation` call).
