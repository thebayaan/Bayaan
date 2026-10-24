# Divergence audit: sheets_settings_data (prefix SHT)

- Area: verse sheets, Collection tab, Settings tab, annotation DB, tafseer / translation / WBW / rewayah services, non-player stores, WhatsNew modal, BottomSheetModal, reciter collections, adhkar routes.
- Files covered: 70 (48 M, 22 A, 0 D, 0 R).
- Diverged lines in M files: 2,293 (+1,969 / −324), from `git diff --numstat upstream/develop HEAD`.
- Base: HEAD `11f77f38`, `upstream/develop` `5a813e23`.

## Big-picture facts found (read these first)

1. **Upstream builds its own QF integration.** Branch `upstream/feature/qf-integration` (last commit 2026-10-12, not in develop, 171 files, +45k lines) adds BFF-based QF sign-in, an outbox-based annotation sync (bookmarks, notes, highlights), reading sessions and settings sync. It changes `VerseActionsSheet.tsx` (800 lines), `VerseAnnotationDatabaseService.ts` (885), `VerseNoteSheet.tsx` (149), `selectionAnnotations.ts` (91), `notes.tsx` (55), `bookmarks.tsx` (47) and adds `<QfAccountCard />` to Settings. Open PRs #354, #355, #357 build on it. Qariah PR #362 (approved, `branding.qfBffBase`) is the seam that lets Qariah point that stack at its own BFF. When the branch lands, every Qariah QF hunk in these files conflicts. Its `userSyncV1` migration keeps extra fork columns (`PreservedSchema`), so `qf_note_id` / `qf_post_id` survive the table rebuild. Upstream drops public notes (`saveToQR: true`) from its projection, so the Qariah "Reflections" feature (QuranReflect publish) stays Qariah-only.
2. **RFC-007 left the flag call sites to a follow-on PR that nobody sent.** `docs/rfcs/007-app-layer-multi-tenancy.md` line 118: "This RFC adds the file; call-site adoption is a follow-on PR." Upstream has one `isFeatureEnabled` consumer (`services/car/CarSnapshotService.ts`). Qariah carries every gate in inherited files.
3. **`components/BottomSheetModal.tsx` is dead code upstream.** No upstream file imports it (`docs/features/player-transition.md`: "Never imported"). Only Qariah's three auth modals use it.
4. **Persist versions:** no divergence in this area's stores. `tafseerStore` is `version: 3` on both sides. `reciterStore` and `adhkarSettingsStore` have no version on either side. The storage swap keeps the same JSON format.

## A. Upstream candidates

| id | class | title | files | Qariah commits / PRs / ids | proof upstream is still broken | impact for Bayaan | size | Qariah deps | conf |
|---|---|---|---|---|---|---|---|---|---|
| SHT-U1 | GENERIC-FIX | WhatsNew modal: the Next button paints outside the card on iPad; size from live window; re-anchor pager on resize; button a11y role/label | `components/modals/WhatsNewOnboarding/{index,DotIndicator,OnboardingPage}.tsx` | `330c3b68` | Upstream `index.tsx` still uses module-scope `Dimensions.get('window')`, `react-native-size-matters` `moderateScale` (inflates ~2x on iPad), `minHeight: moderateScale(280)`, no `overflow: 'hidden'`. Upstream `9f1a05a7` (2026-10-18) fixed RTL and dot fit only | Every iPad user who updates to 2.3 gets the new 7-page popup with its Next button outside the card, over the welcome CTA | ~110 lines, 3 files | None (`utils/scale` is upstream) | high |
| SHT-U2 | SEAM-CANDIDATE | RFC-007 follow-on: gate features at their call sites with `isFeatureEnabled` (Bayaan default all `true`, so no behavior change) | `VerseActionsSheet.tsx` (wbw, coloredHighlights), `adhkar/_layout.tsx`, `adhkar-playing.tsx`, `collection/uploads.tsx`, `(c.collection)/index.tsx` (uploads row), test pins; plus `hooks/useLeaveHiddenRoute.ts` (A) | `d2c0f1f2` (S1.3), `bef98c61` (#236), Sprint 47 Task 10 | Upstream reads no flag at any of these sites | None for Bayaan users; every fork stops patching inherited files | Retires ~167 lines in this area (VerseActionsSheet ~92, adhkar/_layout 19, adhkar-playing + test 17, uploads 9, collection index 25, units test 5), more in other areas | Upstream tests that exercise gated features must pin flags (Qariah's `test-utils/upstreamFeatureFlags.ts` pattern) | high |
| SHT-U3 | GENERIC-FIX | Close open action sheets before a link navigates (`redirectSystemPath`) | `services/closeSheetsBeforeLink.ts` (A) + `app/+native-intent.ts` (other area) + test | `62299ceb`, `0ce0f13c`, `94660964`; TECH_DEBT #261 (device-verified on test iPhone) | Upstream has no `+native-intent.ts`; `SheetProvider` wraps the `Stack` (`app/_layout.tsx:503`), so a widget / Live Activity / App Link that arrives with a sheet open navigates under it | A link tap with a sheet open leaves the sheet over the new screen | ~80 lines + test | `deepLinkTargetPath` (Qariah `services/diagnostics/deepLinkWatchdog.ts`): inline a ~15-line classifier, drop the OAuth case. Upstream `docs/features/shareable-links.md` plans `app/+native-intent.ts`: coordinate | med-high |
| SHT-U4 | GENERIC-FIX | Test infra: expo-sqlite mock leaks a temp folder per import and per reset | test side here: `services/tafseer/__tests__/TafseerDbService.characterization.test.ts`, `store/__tests__/tafseerStore.characterization.test.ts`, `store/__tests__/verseAnnotationsStore.units.test.ts`; main fix in `test-utils/mockExpoSqlite.ts` (other area) | `a5ea5e1a`; TECH_DEBT #317; draft `planning/upstream-drafts/sprint-48/mock-expo-sqlite-cleanup.md` | Upstream `test-utils/mockExpoSqlite.ts` calls `mkdtempSync` at import (line 6) and on each reset (line 28) and never removes a folder | ~1 GB of temp folders per full local Jest run for Bayaan contributors | ~35 lines here + mock fix | None | high |
| SHT-U5 | GENERIC-FIX | Narrow `recentlyPlayedStore` whole-store subscriptions to selectors | `collection/loved.tsx` here; 8 more files in other areas | `9dc108a8` (B3 `ee896dd`); TECH_DEBT #117 | Upstream still has 9 `useRecentlyPlayedStore()` destructures (loved, RecitersView, BrowseReciters, RandomRecitationHero, ReciterDownloadsList, ReciterProfile, SystemPlaylistDetail, TabletPlayerReciterColumn, useReciterSelection). `updateProgress` mints new maps every few seconds | These screens re-render on every playback progress tick | 2 lines here, ~18 total | None | high |
| SHT-U6 | GENERIC-FIX | BottomSheetModal: `accessible={false}` (gorhom default makes the whole sheet one a11y element) and mount only from first open to close end (#267) | `components/BottomSheetModal.tsx`, `components/__tests__/BottomSheetModal.test.tsx` (A) | `b965c25b`, `34618f97`; TECH_DEBT #267 | gorhom `constants.ts`: `DEFAULT_ACCESSIBLE = true`; upstream file has neither change | None today: upstream never imports the component. Hygiene only (#310 on the same file was merged) | 30 lines + test (the test also covers #310, which went up without a test) | None | med |
| SHT-U7 | GENERIC-FIX | Credits: Arabic shows "CC BY-SA ٤.٠" | `app/(tabs)/(d.settings)/credits.tsx` | `02a0c2f5` | Upstream `i18n/index.ts` applies `localizedDigits` for `ar` (`digits: 'arab'`); `ar/settings.json` `credits.items.wikipediaNames` holds "CC BY-SA 4.0"; upstream `credits.tsx:91` passes no `postProcess` | Arabic users read a broken licence name | 3 lines | None | high |
| SHT-U8 | GENERIC-FIX | Notes collection opens a range note with a single-verse title | `collection/notes.tsx` (`verseKeys: item.note.verseKeys`) | `6dc85513` | Upstream `VerseNoteSheet` builds `verseRefText` from payload `verseKeys`; upstream `notes.tsx` `handleNotePress` omits them | A Hafs note on 2:255-257 opened from Notes shows "2:255" | 1 line | None | high (code read, not device-run) |
| SHT-U9 | GENERIC-FIX | Remove the dead `account` `Stack.Screen` | `app/(tabs)/(d.settings)/_layout.tsx` | `b143041b` | Upstream registers `name="account"` (line 60); no `account` route exists in develop or in `feature/qf-integration` (since `169f531f`) | Dev warning "no route named account" | 1 line | None | high |
| SHT-U10 | GENERIC-FIX | Fork-agnostic ShareContent tests: `BASE = branding.shareBaseUrl` | `components/sheets/verse-actions/__tests__/ShareContent{,.units}.test.tsx` | merge resolution (Pass A/C) | Upstream tests hardcode `'https://app.thebayaan.com'` | None for users; forks stop patching tests | 6 lines | None | high, low value |
| SHT-U11 | GENERIC-FIX | Lazy-open feature DBs: `ensureReady` self-initializes; Ibn Kathir import folded into `initialize`; TafseerContent loads meta on mount | `TafseerDbService.ts`, `TranslationDbService.ts`, `WBWDataService.ts` (1 line), `VerseAnnotationDatabaseService.ts` (9 lines), `TafseerContent.tsx`, 2 characterization tests | `ffa8fa90` (S35.1), `49d4c6bd` (S38.2) | Upstream `ensureReady` throws "not initialized" when no init has started; upstream opens all four DBs at boot (`AppInitializer.ts` 325/408/422/438) | With the boot-side change (shell area, `lazyOpenFeatureDbs`), −230 ms cold start measured in S35; alone, a read before boot init no longer throws | ~45 lines here + boot side | `lazyOpenFeatureDbs` flag lives in Qariah flags: upstream would take the code without the flag. #357 edits `AppInitializer.ts` and `TranslationDbService.ts` (no textual overlap with `ensureReady`) | med |
| SHT-U12 | GENERIC-FIX | Default-reciter picker: `keyboardShouldPersistTaps="handled"`; drop the dead `hasCompleteQuran` check in `renderItem` | `app/(tabs)/(d.settings)/default-reciter.tsx` | `590dd1ba` | Upstream FlatList has the default `"never"`: the first tap on a result only closes the keyboard | Two taps to pick a reciter while searching | ~6 lines (the show-full-list change is UX, see C) | None | med |
| SHT-U13 | GENERIC-FIX | Catch `Linking.openURL` rejections in external links (`openExternalUrl`) | `CommunityReflectionsContent.tsx` here; upstream Settings has 5 and Credits 1 bare calls | Sentry QARIAHV2-1Y | Upstream `index.tsx` `handlePress` awaits bare `Linking.openURL` inside an `onPress` async handler: a declined URL is an unhandled rejection and a silent no-op | Rare; silent dead link | ~12 lines here; upstream PR would add the util + 6 call sites | `utils/openExternalUrl.ts` uses `qariah:links.*` keys: move them to `common` | low-med |
| SHT-U14 | GENERIC-FIX | Note editors: in-flight `saving` guard | `VerseNoteSheet.tsx`, `NoteContent.tsx` | `566160f8` | Upstream `handleSave` has no guard; `canSave` stays true during the `await` | A fast double tap on Save can store two notes | ~16 lines, entangled with QF code | Cut from the QF calls | low (no report) |
| SHT-U15 | GENERIC-FIX (lint) | `ListRenderItemInfo` for `renderItem` (upstream rule `react/no-unused-prop-types`, #248; #275 fixed other files) | `favorite-reciters.tsx`, `playlists.tsx`, `adhkar/saved/index.tsx`, `adhkar/saved/[dhikrId].tsx`, `default-reciter.tsx`, `WhatsNewOnboarding/index.tsx` | `f6a52f8a` | Upstream keeps the inline types in these 6 files | None for users | ~14 lines | None | high, low value (else revert) |
| SHT-U16 | SEAM-CANDIDATE | Settings extension seam: `branding.settings?: {accountSection?: ComponentType; privacyRows?: ComponentType; extraItems?: (t) => Partial<Record<sectionId, Item[]>>; onItemPress?: (type) => boolean \| Promise<boolean>; supportAction?: (kind) => Promise<void>}`; all undefined keeps Bayaan as is | `app/(tabs)/(d.settings)/index.tsx` | Sprints 11, 32, 33, 48 | n/a | None; and upstream gets a slot for its own `QfAccountCard` (feature branch puts it inline at the same place) | Retires ~280 of 359 lines | Qariah components move to Qariah modules (see SHT-S6) | med |
| SHT-U17 | SEAM-CANDIDATE | `branding.sourceCodeUrl` for the GitHub row (default `https://github.com/thebayaan/Bayaan`). AGPL forks must link their own source | `app/(tabs)/(d.settings)/index.tsx` | `5eebcd55` | Upstream hardcodes the URL (`index.tsx:312`) | None | 1 line | Qariah uses `branding.urls.github` (rename) | high |
| SHT-U18 | SEAM-CANDIDATE | Annotation write events: `verseAnnotationService.onUserWrite(listener)` fired after a successful user write (bookmark toggled, highlight changed, note created/updated/deleted); no listener by default | `selectionAnnotations.ts`, `bookmarks.tsx`, `notes.tsx`, `VerseNoteSheet.tsx`, `VerseActionsSheet.tsx` | `6d06233d`; TECH_DEBT #297 | n/a | None | Retires ~38 analytics lines in 5 files; can also carry QF sync triggers | `feature/qf-integration` routes writes through `verseAnnotationService.runInScope`: put the hook there | low-med |
| SHT-U19 | SEAM-CANDIDATE | About: hide feature cards for disabled features (`wordByWord` ↔ `wordByWordTransliteration`) plus `branding.aboutHiddenFeatures` for `personalization`, `learningTools` | `app/(tabs)/(d.settings)/about.tsx` | `a42abeca` (S32) | n/a | None | 12 lines | None | low |
| SHT-U20 | SEAM-CANDIDATE | `branding.defaultReciterId` (or a complete-Hafs fallback) for the first-run default reciter | `store/reciterStore.ts` | `590dd1ba` | Upstream picks Alafasi by name, then any Hafs reciter | None (Alafasi exists in Bayaan) | ~13 lines (the rehydrate reset stays) | None | low |

## B. Simplify downstream

| id | class | what to do | files | lines retired | risk | conf |
|---|---|---|---|---|---|---|
| SHT-S1 | MOVE-OUT | Move the appended Qariah block (curated, honored, paradise, newly added, newly-added recitations, full recording) to `data/qariahReciterCollections.ts`, next to `countryCollections.ts`. Copy the private `findReciterByName` helper (~10 lines). Update imports in `RecitersView.tsx`, `components/listen/*`, `services/notifications/scheduler.ts`, `RecitationCard.tsx`, tests | `data/reciterCollections.ts` | 250 (file becomes identical) | None: pure functions | high |
| SHT-S2 | REVERT | Delete dead code in that block: `getRecitersByTranslation` + `TRANSLATION_RECITER_SLUGS` (only a comment in `reciterData.ts` names it). Also `getNewlyAddedReciters` and `getCuratedReciters`: they feed rows that branding disables (`newly-added`, `exclusives` = `enabled: false`); needs a `RecitersView.tsx` edit (listen area) | `data/reciterCollections.ts` | ~40 sure, ~23 more with the listen change | None | high / med |
| SHT-S3 | MOVE-OUT | Pull the Personal Note / Reflection logic out of `VerseActionsSheet` into a Qariah hook (`useQariahVerseNotes`: note keys, lookup, open, add, publish, remove, sign-in alert) and a `<QariahVerseNoteRows/>` component. Leave ~40 lines of call sites | `components/sheets/VerseActionsSheet.tsx` | ~255 of ~296 | Note-flow regressions; covered by `VerseActionsSheet.noteDelete.analytics.test.tsx` and units tests. Do it before `feature/qf-integration` lands (it rewrites 800 lines of this file) | med |
| SHT-S4 | MOVE-OUT | Move the QF save / update / publish / delete orchestration of `VerseNoteSheet` and `NoteContent` into one Qariah helper (`services/userState/noteEditorSync.ts`) and a shared `<PublishHint/>` component. The two `publishHint` style blocks are duplicates today | `VerseNoteSheet.tsx`, `NoteContent.tsx` | ~200 of ~263 | Same as S3 | med |
| SHT-S5 | MOVE-OUT | Move the Notes split into `useNoteViewMode()`, `useReflectionsBackfill()` and a Qariah `noteCollectionEntries(t, counts)` used by the Collection index | `collection/notes.tsx`, `(c.collection)/index.tsx` | ~120 of ~160 | Low | med |
| SHT-S6 | MOVE-OUT | Without waiting for SHT-U16: Account section → `components/auth/QariahAccountSection.tsx` (with its email effect and `SignOutConfirmModal`); debug-ID row → `components/settings/DebugIdRow.tsx`; `openSupportEmail` → `utils/openSupportEmail.ts`; Android background row → a helper like `notificationsSettingsItem` | `app/(tabs)/(d.settings)/index.tsx` | ~280 of 359 (leaves ~70 call-site lines) | Low: mechanical | high |
| SHT-S7 | ADOPT-UPSTREAM (open PR #380) | Align with #380 before it merges: `createGuardedJSONStorage()` from `utils/guardedJSONStorage.ts`, Qariah telemetry through `setPersistStorageErrorHandler`. Qariah's API (`guardedJSONStorage(name)` in `services/storage/hydrationGuardedStorage.ts`) differs, so every store line conflicts at merge | `store/adhkarSettingsStore.ts`, `store/reciterStore.ts`, `store/tafseerStore.ts` (+ 14 stores in other areas) | ~12 here | Qariah's guard has extra behavior (deferred-write replay that re-reads, the out-of-storage notice #398). Port it into #380 or keep it behind the handler. Verify before switch | med |
| SHT-S8 | REVERT | Remove the `verseNotes` gates. Qariah ships `verseNotes: true`, so they do nothing (same class as TECH_DEBT #230). Keep the #236 hooks-order fix only if a gate stays | `collection/notes.tsx` (outer component), `VerseActionsSheet.tsx` (2 wrappers + reindent), `(c.collection)/index.tsx` (spread wrapper) | ~34 | None. If SHT-U2 lands, these lines become upstream's instead | high |
| SHT-S9 | REVERT | Remove the `adhkar` gate in `adhkar/index.tsx`. Since Sprint 47 `adhkar/_layout.tsx` renders no stack when adhkar is off, so the index never mounts | `app/(tabs)/(a.home)/adhkar/index.tsx` | 13 | Low | med-high |
| SHT-S10 | REVERT | Remove the four flag gates on `registerSheet`. Every caller sits in a gated surface (`PlayerSheet` ambient, uploads screens, `DhikrReader`); a registration costs nothing | `components/sheets/sheets.tsx` | 13 | A future ungated upstream entry point could open a hidden sheet instead of failing. Absorb review catches it | med |
| SHT-S11 | MOVE-OUT | Put the three Qariah About bodies in `i18n/overrides/{en,ar}.json` under `settings.about.*Body` (the existing override seam) and revert the three call sites. The Arabic generator `scripts/i18n-qariah-from-review.mjs` must emit them | `app/(tabs)/(d.settings)/about.tsx` | 9 | Low | high |
| SHT-S12 | MOVE-OUT | Set the titles of `sign-in`, `data`, `notifications` with `<Stack.Screen options>` inside each Qariah screen; drop the 3 entries from the inherited layout | `app/(tabs)/(d.settings)/_layout.tsx` | 13 | Check on device that no file-name title flashes | med |
| SHT-S13 | MOVE-OUT | Wrap the 5-tap synthetic Sentry test in `components/QariahVersionTap.tsx` (or delete it if the owner no longer uses it; organic Sentry events flow since 3.1.x) | `app/(tabs)/(d.settings)/about.tsx` | ~32 | Low | med |
| SHT-S14 | REVERT | Drop the same-colour no-op in `HighlightContent`. Qariah ships `coloredHighlights: false`, so the component never renders; the hunk only avoided a duplicate analytics event | `components/sheets/verse-actions/HighlightContent.tsx` | 7 | None | high |
| SHT-S15 | REVERT | Restore upstream bytes of the prettier reflow (format only; prettier is advisory on both sides, both lock 3.8.1) | `services/wbw/WBWDataService.ts` | 3 | None | high |
| SHT-S16 | REVERT (verify first) | Drop the `requestAnimationFrame` defer before `SheetManager.show` in `handleNotePress`. `6dc85513` put the "flash then close" bug on the CollectionOptionsSheet hide/show race, which #272 fixed upstream. Run a device A/B first | `collection/notes.tsx` | ~25 (incl. reindent) | The flash returns if the row press-out also caused it | low |
| SHT-S17 | ADOPT-UPSTREAM (future, contingent) | When `feature/qf-integration` reaches develop: drop Qariah's QF note sync calls, `qf_note_id` (map to upstream `remote_id`) and the inline Account section; use upstream's sync through a Qariah BFF (#362). Keep only Reflections (QuranReflect publish) | `VerseAnnotationDatabaseService.ts` (~65), `VerseAnnotationService.ts` (6), `notesMigration.test.ts` + `upgrade.golden.test.ts` (9), sync calls in sheets/screens (~60), Settings account (~150) | ~290 | Needs a Qariah BFF and an owner decision; branch timing unknown | low |
| SHT-S18 | MOVE-OUT (fallback to SHT-U6) | If upstream declines SHT-U6: copy the component to `components/auth/` (its only users) and revert the upstream file | `components/BottomSheetModal.tsx` | 32 | None; also removes a modify/delete conflict if upstream deletes the dead file | med |
| SHT-S19 | REVERT (owner) | `components/cards/TranslationCard.tsx` and `data/translationCollections.ts` serve the `translations` row, which branding disables since Sprint 26. A files, not inherited divergence | A files | 223 (A) | Lose a hidden row the owner may re-enable | low |

## C. Keep (justified)

- **Personal Notes vs Reflections split** (`VerseActionsSheet`, `VerseNoteSheet`, `NoteContent`, `notes.tsx`, Collection index): QARIAH-ONLY product (QuranReflect publish). Upstream drops public notes on purpose. Keep the feature; shrink the inherited lines with S3–S5.
- **QF note sync calls** (push, update, publish toggle, delete-first, posts backfill): QARIAH-ONLY until S17.
- **Verse annotation analytics** (TECH_DEBT #297, ~38 lines, 5 files): QARIAH-ONLY; already one import + one call per site. SHT-U18 would retire them.
- **QF columns in the notes table** (`qf_note_id`, `qf_post_id`, `patchNoteQfIds`, `getNoteByQfNoteId`, test exclusions): QARIAH-ONLY. A side table in `services/userState/db.ts` is possible but needs a data move; S17 is the better exit.
- **Settings: Account, Notifications row (holdout), Android background-playback row, debug-ID row, support e-mail with the debug block:** QARIAH-ONLY. The background-playback guide may interest Bayaan later as a feature (OEM battery kills hit Bayaan too).
- **Credits "Built on Bayaan" section** (~20 lines): QARIAH-ONLY AGPL attribution.
- **About `showBuildNumber`** (1 line): QARIAH-ONLY support need.
- **Settings `_layout` bold back arrow** (26 lines): QARIAH-ONLY styling. Weak, see E.
- **`RewayahIdentity` Arabic fallback** (5 lines, TECH_DEBT #304): QARIAH-ONLY (Qariah catalog spellings). Fixing the five catalog spellings (owner content decision) would cut most of it.
- **`reciterStore` complete-Quran default and rehydrate reset:** QARIAH-ONLY (legacy installs defaulted to a 5-surah reciter).
- **Default-reciter shows the full complete-Quran list before a search:** QARIAH-ONLY UX (with the header hint override in `i18n/overrides/en.json`).
- **Test pins `jest.mock('@/config/featureFlags', … upstreamFeatureFlags)`** in `VerseActionsSheet.units.test.tsx` and `adhkarPlayingRoute.test.tsx`: needed while Qariah flags differ.
- **Tafseer characterization expectations `'169'`**: follow SHT-U11's fold-in.
- **`VerseActionsSheet` RFC-018 comment reflow** (6 lines): branding-lint artifact (S13 rule). Retire it by teaching `scripts/check-branding.sh` to skip JSX block-comment bodies (tooling area).
- **Route gates that stay active** (`adhkar/_layout.tsx`, `adhkar-playing.tsx`, `uploads.tsx`, Collection uploads row, WBW and highlight rows): SEAM-CONSUMER of `featureFlags` with deep-link reachability; upstream them via SHT-U2.
- **A files:** `data.tsx`, `notifications.tsx`, `sign-in.tsx`, `store/backgroundPlaybackStore.ts`, `data/countryCollections.ts`, the analytics and newly-added tests, `adhkarPlayingRoute.qariah.test.tsx`, store screenshots: QARIAH-ONLY, outside inherited files.

## D. Coverage (every file in the list)

| file | st | +/− | class(es) |
|---|---|---|---|
| app/(tabs)/(a.home)/adhkar/_layout.tsx | M | 19/0 | SEAM-CANDIDATE (U2) |
| app/(tabs)/(a.home)/adhkar/index.tsx | M | 12/1 | REVERT (S9) |
| app/(tabs)/(a.home)/adhkar/saved/[dhikrId].tsx | M | 9/2 | GENERIC-FIX lint (U15) |
| app/(tabs)/(a.home)/adhkar/saved/index.tsx | M | 2/1 | GENERIC-FIX lint (U15) |
| app/(tabs)/(c.collection)/collection/bookmarks.tsx | M | 5/0 | QARIAH-ONLY analytics (U18) |
| app/(tabs)/(c.collection)/collection/favorite-reciters.tsx | M | 2/1 | GENERIC-FIX lint (U15) |
| app/(tabs)/(c.collection)/collection/loved.tsx | M | 1/1 | GENERIC-FIX (U5) |
| app/(tabs)/(c.collection)/collection/notes.tsx | M | 110/31 | QARIAH-ONLY split + QF sync (S5, S17); analytics (U18); REVERT verseNotes gate (S8); GENERIC-FIX verseKeys (U8); REVERT? rAF (S16) |
| app/(tabs)/(c.collection)/collection/playlists.tsx | M | 2/1 | GENERIC-FIX lint (U15) |
| app/(tabs)/(c.collection)/collection/uploads.tsx | M | 8/1 | SEAM-CANDIDATE (U2) |
| app/(tabs)/(c.collection)/index.tsx | M | 62/23 | QARIAH-ONLY split (S5); SEAM-CANDIDATE uploads gate (U2); REVERT verseNotes wrapper (S8) |
| app/(tabs)/(d.settings)/_layout.tsx | M | 45/3 | QARIAH-ONLY back arrow (keep, weak); MOVE-OUT screen titles (S12); GENERIC-FIX dead `account` (U9) |
| app/(tabs)/(d.settings)/about.tsx | M | 70/9 | MOVE-OUT copy (S11); MOVE-OUT crash tap (S13); SEAM-CANDIDATE hidden features (U19); QARIAH-ONLY showBuildNumber |
| app/(tabs)/(d.settings)/credits.tsx | M | 26/1 | QARIAH-ONLY Bayaan credit; GENERIC-FIX digits (U7) |
| app/(tabs)/(d.settings)/data.tsx | A | — | QARIAH-ONLY |
| app/(tabs)/(d.settings)/default-reciter.tsx | M | 37/29 | GENERIC-FIX keyboard + dead check (U12); lint (U15); QARIAH-ONLY list-by-default |
| app/(tabs)/(d.settings)/index.tsx | M | 326/33 | QARIAH-ONLY sections (S6 / U16); SEAM-CANDIDATE github (U17) |
| app/(tabs)/(d.settings)/notifications.tsx | A | — | QARIAH-ONLY |
| app/(tabs)/(d.settings)/sign-in.tsx | A | — | QARIAH-ONLY (title → S12) |
| app/adhkar-playing.tsx | M | 11/0 | SEAM-CANDIDATE (U2) |
| assets/screenshots/android/ar/06-collection.png | A | — | QARIAH-ONLY |
| assets/screenshots/android/en/05-collection.png | A | — | QARIAH-ONLY |
| assets/screenshots/ios/ar/07-collection.png | A | — | QARIAH-ONLY |
| assets/screenshots/ios/en/07-collection.png | A | — | QARIAH-ONLY |
| assets/screenshots/ipad/ar/06-collection.png | A | — | QARIAH-ONLY |
| assets/screenshots/ipad/en/07-collection.png | A | — | QARIAH-ONLY |
| components/BottomSheetModal.tsx | M | 30/2 | GENERIC-FIX (U6); fallback MOVE-OUT (S18) |
| components/__tests__/BottomSheetModal.test.tsx | A | — | GENERIC-FIX test (travels with U6) |
| components/cards/TranslationCard.tsx | A | — | QARIAH-ONLY; dead row (S19) |
| components/modals/WhatsNewOnboarding/DotIndicator.tsx | M | 12/2 | GENERIC-FIX (U1) |
| components/modals/WhatsNewOnboarding/OnboardingPage.tsx | M | 1/1 | GENERIC-FIX (U1) |
| components/modals/WhatsNewOnboarding/index.tsx | M | 85/24 | GENERIC-FIX (U1); lint (U15) |
| components/sheets/VerseActionsSheet.tsx | M | 338/69 | QARIAH-ONLY notes split + QF (S3, S17); SEAM-CANDIDATE wbw/highlight gates (U2); REVERT verseNotes gates (S8); analytics (U18); comment reflow (keep, tooling) |
| components/sheets/VerseNoteSheet.tsx | M | 171/30 | QARIAH-ONLY QF publish (S4, S17); analytics (U18); GENERIC-FIX saving guard (U14) |
| components/sheets/__tests__/VerseActionsSheet.noteDelete.analytics.test.tsx | A | — | QARIAH-ONLY test |
| components/sheets/__tests__/VerseActionsSheet.units.test.tsx | M | 5/0 | QARIAH-ONLY test pin (retired by U2 if upstream pins flags) |
| components/sheets/__tests__/VerseNoteSheet.analytics.test.tsx | A | — | QARIAH-ONLY test |
| components/sheets/sheets.tsx | M | 9/4 | REVERT (S10) |
| components/sheets/verse-actions/CommunityReflectionsContent.tsx | M | 8/4 | GENERIC-FIX (U13) |
| components/sheets/verse-actions/HighlightContent.tsx | M | 5/2 | REVERT (S14) |
| components/sheets/verse-actions/NoteContent.tsx | M | 83/8 | QARIAH-ONLY QF publish (S4); GENERIC-FIX saving guard (U14) |
| components/sheets/verse-actions/TafseerContent.tsx | M | 8/0 | GENERIC-FIX lazy-open (U11) |
| components/sheets/verse-actions/__tests__/ShareContent.test.tsx | M | 3/1 | GENERIC-FIX test (U10) |
| components/sheets/verse-actions/__tests__/ShareContent.units.test.tsx | M | 3/1 | GENERIC-FIX test (U10) |
| components/sheets/verse-actions/__tests__/selectionAnnotations.analytics.test.tsx | A | — | QARIAH-ONLY test |
| components/sheets/verse-actions/selectionAnnotations.ts | M | 23/6 | QARIAH-ONLY analytics (U18) + returns the saved note for QF push (S17) |
| data/__tests__/countryCollections.lazyI18n.test.ts | A | — | QARIAH-ONLY test |
| data/__tests__/countryCollections.order.test.ts | A | — | QARIAH-ONLY test |
| data/__tests__/reciterCollections.newlyAdded.test.ts | A | — | QARIAH-ONLY test (follows S1) |
| data/countryCollections.ts | A | — | QARIAH-ONLY |
| data/reciterCollections.ts | M | 249/1 | MOVE-OUT (S1); REVERT dead code (S2) |
| data/translationCollections.ts | A | — | QARIAH-ONLY; dead row (S19) |
| services/adhkar/playback/__tests__/adhkarPlayingRoute.qariah.test.tsx | A | — | QARIAH-ONLY test (follows U2) |
| services/adhkar/playback/__tests__/adhkarPlayingRoute.test.tsx | M | 6/0 | QARIAH-ONLY test pin (U2) |
| services/closeSheetsBeforeLink.ts | A | — | GENERIC-FIX (U3) |
| services/database/VerseAnnotationDatabaseService.ts | M | 70/4 | QARIAH-ONLY QF columns (S17); GENERIC-FIX lazy-open (U11) |
| services/rewayah/RewayahIdentity.ts | M | 5/1 | QARIAH-ONLY (#304) |
| services/tafseer/TafseerDbService.ts | M | 19/1 | GENERIC-FIX lazy-open (U11) |
| services/tafseer/__tests__/TafseerDbService.characterization.test.ts | M | 12/1 | GENERIC-FIX test infra (U4); follows U11 |
| services/translation/TranslationDbService.ts | M | 4/1 | GENERIC-FIX lazy-open (U11) |
| services/verse-annotations/VerseAnnotationService.ts | M | 6/0 | QARIAH-ONLY QF (S17) |
| services/wbw/WBWDataService.ts | M | 4/1 | GENERIC-FIX lazy-open 1 line (U11); REVERT reflow 3 lines (S15) |
| store/__tests__/tafseerStore.characterization.test.ts | M | 14/3 | GENERIC-FIX test infra (U4); follows U11 |
| store/__tests__/verseAnnotationsStore.units.test.ts | M | 5/0 | GENERIC-FIX test infra (U4) |
| store/adhkarSettingsStore.ts | M | 3/3 | ADOPT-UPSTREAM #380 (S7) |
| store/backgroundPlaybackStore.ts | A | — | QARIAH-ONLY (S33) |
| store/reciterStore.ts | M | 30/13 | ADOPT-UPSTREAM #380 (S7); QARIAH-ONLY default reciter (U20 optional) |
| store/tafseerStore.ts | M | 3/3 | ADOPT-UPSTREAM #380 (S7) |
| services/database/__tests__/notesMigration.test.ts | M | 5/1 | QARIAH-ONLY (follows QF columns) |
| services/database/__tests__/upgrade.golden.test.ts | M | 3/0 | QARIAH-ONLY (follows QF columns) |

## E. Notes for the adversarial reviewer

- **Lead results.**
  - QF notes seam: no seam can remove the Personal / Reflection UI, because it is product. Two levers remain. (a) MOVE-OUT S3–S5 cuts ~575 inherited lines to ~90 with no upstream work. (b) S17 removes the sync and the DB columns only if Qariah adopts `feature/qf-integration` through a BFF. SHT-U18 removes the analytics calls.
  - `accessible={false}` is generic (gorhom default `true`), but Bayaan never uses the component (U6).
  - `await SheetManager.hide()` before `.show()`: upstream `VerseActionsSheet` awaits every hide; #272 is merged. No divergence left. The #288 reopen race is open in TECH_DEBT with no code. The #310 backdrop/body gate is upstream byte for byte.
  - Settings +326: split in C and S6/U16. The "dead mailto guard" was Qariah's own older code; upstream opens `branding.supportUrl` and has no `mailto`. The App Store id lives in `utils/reviewUtils.ts` (`branding.appStoreId`, other area); upstream #271 left `APP_STORE_ID = '6648769980'` as a literal there, which is a seam candidate for that area's agent.
  - Download guard #292: Qariah has no divergence left in `components/screens/TranslationsContent.tsx`.
  - #355 / #357: no textual overlap with Qariah hunks in `VerseActionsSheet.tsx`, `VerseActionsSheet.units.test.tsx`, `ShareContent.test.tsx`, `TranslationDbService.ts`. #357's migration deletes 64 AlQuranCloud editions and remaps the rest. Qariah sets no `branding.translationProvider`, so the migration will run for Qariah users at the absorption that brings it. That is a product heads-up, not a code conflict. They make no Qariah code in this area redundant.
  - #354: built on `feature/qf-integration` (`QfAccountCard`, `services/sync/*`). Qariah has no activity-days code. Adoption needs the #362 BFF path.
  - #362: approved; it is the enabling seam for S17.
  - Upstream log since July on these files: many adhkar, navigation and i18n fixes, all absorbed. None fixes a Qariah hunk another way. `9f1a05a7` touched the WhatsNew files but left the iPad overflow (U1).
- **Unverified items.** U8 is a code read, not a device run. U14 has no user report. S16 needs a device A/B. U11 gives its perf win only with the boot-side change in the shell area. S12 needs a check for a header title flash.
- **#380 mismatch is real work.** Qariah's guard (three read states, deferred-write replay, out-of-storage notice) does more than #380's. S7 means either porting the extras into #380 or registering them through `setPersistStorageErrorHandler` and accepting #380's write-replay semantics. Do not assume a drop-in swap.
- **Weak keeps.**
  - Settings back arrow (26 lines): pure style; upstream's adhkar stack uses `chevron-back`. A REVERT would only lose the bolder glyph.
  - Credits section (20 lines) and About `showBuildNumber` (1 line): could become branding fields, but the value is small.
  - `reciterStore` rehydrate reset: it mutates the state object inside `onRehydrateStorage` without `set()`, so the reset never persists and runs on every launch. It cannot be removed while old values stay stored. A one-time `set()` would let it go later.
  - `RewayahIdentity` fallback: removable for five of its names if the owner fixes the catalog spellings.
- **Conflict outlook.** The largest absorption risk in this area is `feature/qf-integration`, not open develop PRs. S3–S6 lower that risk before it lands.
