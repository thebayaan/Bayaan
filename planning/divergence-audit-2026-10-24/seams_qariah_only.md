# Area `seams_qariah_only` (prefix `SEM`)

- Files covered: 170 of 170 (13 M, 157 A, 0 D, 0 R).
- Diverged lines in the 13 M files: **1,054** (+960 / −94).
- Base: HEAD `11f77f38`, `upstream/develop` `5a813e23`.
- Class counts (intents): GENERIC-FIX 4 · SEAM-CANDIDATE 7 · SEAM-CONSUMER 18 · QARIAH-ONLY ~20 · REVERT 8 · MOVE-OUT 1 · ADOPT-UPSTREAM 2.

Two finished upstream branches already exist in `origin` and were never posted:
`origin/upstream-pr/consume-feature-flags` (2026-10-02) and `origin/upstream-pr/branding-name-sweep` (2026-10-02).
Six more `origin/upstream-pr/*` branches from the same day belong to other areas (audio-load-path,
mushaf-layout-fixes, skia-deferred-dispose, small-fixes-bundle, startup-timeouts, store-selector-freeze-r3,
timestamp-has-source). No upstream PR exists for any of them (`gh pr list -R thebayaan/Bayaan --author omar-zarka`).

---

## A. Upstream candidates

| id | class | title | files | Qariah commits / PRs | proof upstream is still broken | impact for Bayaan | size | Qariah deps | conf. |
|---|---|---|---|---|---|---|---|---|---|
| SEM-U1 | SEAM-CANDIDATE | Make RFC-007 feature flags real: gate the upstream UI on `adhkar`, `userUploads`, `ambientAudioOverlay`, `wordByWordTransliteration`, `coloredHighlights`, `verseNotes` | ~16 inherited files (adhkar `_layout`/`index`, `adhkar-playing`, collection `index`/`notes`/`uploads`, `RecitersView`, `PlayerSheet`, `TabletPlayer`, `ControlButtons`, `ReciterProfile`, `VerseActionsSheet`, `AddToCollectionSheet`, `sheets.tsx`, `ExpoAudioProvider`) | branch `origin/upstream-pr/consume-feature-flags` (8 commits `ff750fed`…`e95cbec8`, +331/−133, base `6cce2ddf` 2026-09-20); TECH_DEBT #236 (hooks fix) | `git grep isFeatureEnabled upstream/develop` → 1 file (`services/car/CarSnapshotService.ts`, `userUploads`). Native widgets read 3 flags. No upstream screen reads any flag, so a fork that sets `adhkar: false` still shows Adhkar. | None at default (all flags `true`). Any fork can hide a feature as RFC-007 promised. | ~330/130 lines; retires about 40 gate sites (est. 200–300 inherited lines) plus `test-utils/upstreamFeatureFlags.ts` mocks in 6 suites | `hooks/useLeaveHiddenRoute.ts` (Qariah A file) travels with it. Rebase over Pass C first (branch base is pre-SDK 57). | high |
| SEM-U2 | GENERIC-FIX | expo-sqlite Jest mock leaks a temp folder per import and per `resetDatabases()` | `test-utils/mockExpoSqlite.ts` (+22/−4), `test-utils/__tests__/mockExpoSqlite.test.ts` (+45/−1) | `a5ea5e1a`; TECH_DEBT #317 (resolved) | Upstream line 6: `let currentDir = fs.mkdtempSync(...)` at import, and `resetDatabases()` makes a new folder with no `rmSync`. | Each full local Jest run leaves about 1 GB in `$TMPDIR` (Qariah saw 34 GB). CI is not hit. | ~70 lines incl. 3 tests | none | high |
| SEM-U3 | SEAM-CANDIDATE | `branding.appStoreId` and `branding.githubUrl` (Qariah: `urls.github`) | `utils/reviewUtils.ts` (1 line), Settings `index.tsx` (1 line), `config/branding.{js,d.ts}` | branch `origin/upstream-pr/branding-name-sweep` (7 files, +97/−4; also routes `appName` in the tablet sidebar and What's New) | `upstream/develop:utils/reviewUtils.ts:6` hardcodes `'6648769980'`; Settings `index.tsx:312` hardcodes `https://github.com/thebayaan/Bayaan`. | A fork's "Write a review" and AGPL source link point at the fork, not Bayaan. Follows merged #271. | ~100 lines; retires 2 inherited lines + ~11 `QariahBranding` lines | Rename Qariah `urls.github` → `githubUrl` on adoption. | high |
| SEM-U4 | GENERIC-FIX | iOS: sync the per-app language (`AppleLanguages`) with the in-app language, so UIKit "natural" text alignment follows Arabic; invert native sliders inside `forceLTR` when UIKit runs RTL | `i18n/language.ts` (+19/−4), `i18n/qariahIosLanguage.ts` (150), `modules/qariah-memory/ios/QariahMemoryModule.swift` (+29), 4 slider call sites | `d63d6ae7`, `81c8304d` (Sprint 47 Tier 2) | `upstream/develop:i18n/language.ts` `applyDirection()` calls only `I18nManager.forceRTL`; `git grep AppleLanguages upstream/develop` is empty; upstream ships an `ar` iOS localization. | Bayaan iOS users with an English device and Arabic in-app language see left-aligned Arabic labels and a right-filling progress slider. | ~180 TS + 29 Swift + 131 test lines; retires 23 lines in `language.ts` + 12 in 4 upstream slider files | Native setter lives in Qariah's `modules/qariah-memory`; move it to a Bayaan module (or `expo-localization` call if one exists). | med |
| SEM-U5 | GENERIC-FIX | Arabic reciter name for an id-only reciter (queued track, lock screen) from the in-memory catalog | `i18n/format.ts` (+7), `i18n/qariahReciterNames.ts` (52) | Sprint 47 Tier 2 | `getReciterDisplayName` falls back from `data/reciterNamesAr.json` (by id) to English-name key, then to the English name. A reciter added to the API after the build has no bundled entry. | Mini player and lock screen show English names in the Arabic UI for new reciters. | ~60 lines + 101 test lines | none (`RECITERS`, `getRecitersVersion` are upstream) | med |
| SEM-U6 | GENERIC-FIX | Replay the cold-start deep link after the navigator is ready | `services/diagnostics/deepLinkColdStartReplay.ts` (184) + 2 helpers from `deepLinkWatchdog.ts` + mount (`app/_layout.tsx`, area shell_boot_obs) | `4502c83d` (#225), issue #105 | `upstream/develop:app/_layout.tsx:470` returns `null` until fonts, player and `appIsReady`; expo-router reads the initial URL once; upstream has no replay. | Under a slow cold boot a widget/share link lands on Home and the target is lost (repro 3/3 on a Samsung A35). | ~230 lines | Sentry breadcrumbs only; drop the report-only watchdog and its `qariahAnalytics` import. | med |
| SEM-U7 | SEAM-CANDIDATE | RFC-011 code PR: `branding.continueReadingHistorySize` (default 1 = Bayaan's single card) | `components/hero/ContinueReadingHero.tsx` (+17), `services/mushaf/MushafSessionStore.ts` (+59/−2), `RecentReadingCarousel.tsx`, `continueReadingHistorySize.ts` | doc merged upstream #264 (2026-05-22); code never sent | `upstream/develop:config/branding.d.ts` has no such field. | Optional carousel of the last N reading positions. | ~250 lines; retires ~78 inherited lines + 11 d.ts lines | none | med |
| SEM-U8 | SEAM-CANDIDATE | Fork i18n overlay: extra namespaces, overrides of upstream keys, extra post-processors (`branding.extraLocaleResources` or similar; default undefined) | `i18n/resources.ts` (+9/−2), `i18n/index.ts` (+6/−1), `i18n/qariahOverrides.ts` (119) | Pass C; ask already posted on Bayaan #359 (TECH_DEBT #249 d, 2026-10-17) | Upstream `resources` is a fixed `as const` literal; no hook for a fork namespace or override. | Forks change copy without editing locale files. | ~120 lines; retires 18 inherited lines | none | med |
| SEM-U9 | SEAM-CANDIDATE | Hide the "Recitation Styles" filter section when the catalog has fewer than 2 distinct styles (data-driven; no config) | `components/browse/FilterModal.tsx` (53-line re-indent), `components/browse/BrowseReciters.tsx` (14) | Sprint 11 flag `qariahRecitationStyleFilter` | Upstream always renders 3 style chips. Qariah catalog: 79 of 79 rewayat are `murattal` (`assets/data/catalog.json`). | None for Bayaan (3 styles). Any single-style fork gets a clean filter. Alternative: RFC-020 code (#317) moves the chips under `searchFilters`. | ~20 lines; retires the flag + ~67 inherited lines | none | med |
| SEM-U10 | SEAM-CANDIDATE | Fix RFC-007's dead catalog seam: replace `catalog.source`/`fallbackPath` (unread) with `catalog.remoteUrl?: string` + `catalog.bundled?: () => Reciter[]` | `config/branding.{js,d.ts}`, `services/dataService.ts` (area listen/data) | TECH_DEBT #10 | `source` and `fallbackPath` have 0 readers in both repos. `getCatalogProvider`/`setCatalogProvider` have 0 callers in both repos. A string `fallbackPath` cannot drive a Metro static import. | Upstream removes or repairs 2 dead config fields and a dead port. | ~60 lines; retires ~60–80 of dataService's +163 and the `liveUrl` extension | none | low |
| SEM-U11 | SEAM-CANDIDATE | `branding.supportEmail?`: Support / Feature Request open `mailto:` when set, else `supportUrl` | Settings `index.tsx` (area sheets_settings_data) | Sprint 32 | Upstream opens `supportUrl` only. | Small: forks with a support mailbox. | ~30 lines | none | low |

---

## B. Simplify downstream

| id | class | what to do | files | lines retired | risk | conf. |
|---|---|---|---|---|---|---|
| SEM-S1 | REVERT | Delete the write-only QF cache and the unreachable sync paths. `getCachedPreference`, `getCachedReadingSession`, `getCachedBookmarks` have 0 readers; no code enqueues a `bookmark` or `collection` row (the 4 `enqueueWrite` calls are in `syncBus.ts`: preference + reading_session); `enqueuePreferenceSync` has 0 callers. So `pullQfStateIntoCache()` makes 5 QF calls per sign-in to fill tables nothing reads. Remove: cache tables + get/upsert functions, `getQueueDepth`, `_resetUserStateDb`, the pull, `bookmarks.ts`, `collections.ts`, the bookmark/collection dispatch, `enqueuePreferenceSync`, `QARIAH_PREF_KEYS.defaultReciter/theme/defaultRewayah`, unused barrel type exports. | `services/userState/{db,syncQueue,syncBus,UserStateContext,preferences,readingSessions,bookmarks,collections,index}.ts` | ~600–700 (Qariah-only) | None at run time. It touches the #245 freeze ("no Qariah sync work beyond #244"), but it is deletion that shrinks the Pass D absorption. **Finding:** favourites are push-only; QF→app restore never runs. TECH_DEBT #245 (d) assumes Qariah has favourite sync. | high |
| SEM-S2 | REVERT | Delete the dead QuranReflect wrappers: `listPostsByVerse` (the file says "left in place but unused"), `getPost`, `togglePostLike`, `listAllComments`, `listComments`, `createComment`, `toggleCommentLike`, `authorLabel`, types `QfReflectionPost`/`QfComment`/`QfReflectionAuthor`. 0 references each. | `services/userState/communityReflections.ts` | ~210 of 447 | none | high |
| SEM-S3 | REVERT | Drop 9 OAuth scopes no code uses: `collection`, `bookmark`, `goal`, `streak`, `post.like`, `post.save`, `comment.read`, `comment.create`, `comment.like`. | `services/auth/config.ts` | ~15 + shorter consent screen | Check one sign-in on prelive: `note.*` and `post.read/create/update/delete` must still be granted (Hydra quirks, see file comments). | med |
| SEM-S4 | REVERT | Remove unread branding: `assets.appIcon.iosLegacy` (0 readers); `storageKeyPrefix` (1 reader; `@${branding.appSlug}` gives the same key `@qariah:onboarded`, upstream's own pattern in `reviewUtils`); the `QariahBranding.catalogVersionEndpoint` re-declaration (upstream `Branding` has it); stale comments (duplicate-`homeRowConfig` tombstone, RFC-014/015/018 retirement notes, "PR #237 … once merged"). Optionally reset `catalog.source`/`fallbackPath` (unread) to upstream values. | `config/branding.{js,d.ts}`, `services/onboarding/onboardingState.ts` | ~45 | none (key value is identical) | high |
| SEM-S5 | MOVE-OUT | Keep upstream's `Branding` interface byte-identical: restore the 17 RFC-014/015 doc lines that Qariah deleted (drift), and move `audioStreamProxy` (22 lines) and `BrandingCatalogConfig.liveUrl` into `QariahBranding`. `branding.d.ts` has 19 upstream commits (the most churned seam file), so in-place edits there cost merge conflicts. `HomeRowId` (+15) can stay or widen inside `QariahBranding`. | `config/branding.d.ts` | ~42 in-place lines leave the upstream region | types only | high |
| SEM-S6 | REVERT | Delete `onboardingReciterNudge` (false since 2026-06-20), its branch in `app/onboarding/done.tsx`, and the always-false `reciter_nudge` analytics property. | `config/featureFlags.ts`, `app/onboarding/done.tsx` | ~25 | none | high |
| SEM-S7 | REVERT | If SEM-U1 is not posted: the `verseNotes` gates are no-ops (Qariah value `true` = upstream): `notes.tsx` split, collection `index.tsx`, `VerseActionsSheet` ×3. Keep the `SurahsView` notes button gate (Qariah UI). `pushNotifications: false` has 0 readers in both repos. | listed files (other areas) | ~30 | none | high |
| SEM-S8 | REVERT | Delete dead exports: barrel `services/notifications/index.ts` (0 importers); `_resetQfClientCredentialsCache`, `_resetSdkClientForTests` (0 tests use them); `notes.ts` `listNotesByVerseKey`, `getNote`; `notesRestore.ts` `clearNotesRestoredFlag`; `syncBus.ts` `getAuthSnapshot`, `_getPendingBufferDepth`; `schema.ts` `RecentlyPlayedItem`. | `services/{auth,userState,notifications}` | ~70 | none | high |
| SEM-S9 | REVERT | Dedupe helpers (TECH_DEBT #247, still OPEN): `memoryWatch.ts` has its own `consumeDailyBudget` + `utcDay` beside `deviceDailyBudget.ts`; 5 copies of `createMMKV({id:'analytics'})` in diagnostics (`bootSentinel`, `deviceDailyBudget`, `mainThreadStallCount`, `memoryWatch`, `playbackSentinel`); 6 copies of `unwrapList` in userState. | `services/diagnostics/*`, `services/userState/*` | ~80 | low | high |
| SEM-S10 | ADOPT-UPSTREAM | Replace Qariah QF auth + sync with Bayaan's engine (`upstream/feature/qf-integration`; #320 merged there 2026-10-11). Replaceable: `services/auth` ~1,140 of 1,265 lines; `services/userState` sync ~3,200 of 5,196; QF hooks in ~12 inherited files; `VerseNote.qfNoteId` → upstream `remoteId`. Stays: `v1Restore` (611), `schema` (128), reflections (`communityReflections*`, `postsRestore`, `qfPostId`) until the reflections RFC, `exportImport` (→ RFC-022). Blockers in section E. | see (g) | ~4,300 Qariah-only + ~12 inherited files | Decided (TECH_DEBT #245, 2026-10-12); blocked by timing | med |
| SEM-S11 | ADOPT-UPSTREAM | Move local export/import to upstream through RFC-022 (doc #363 approved; Qariah writes the code PR). | `services/userState/exportImport.ts` (256), `components/auth/ImportConfirmModal.tsx` (207) | ~460 | Owner-authored; low | med |

---

## C. Keep (justified)

- `services/auth/*` — QARIAH-ONLY QF OAuth (PKCE + confidential client). Keep until SEM-S10.
- `services/userState` live paths — notes sync/restore, QR posts restore, favourites + reading-session push, account check (#244), `v1Restore` (v1 Flutter migration; organic merges seen in PostHog per CLAUDE.md 2026-09-21).
- `services/notifications/*` (6,276 lines) — Phase 1 local notifications (Sprint 48), shipped in public beta 3506.
- `services/diagnostics/*` — Qariah telemetry; the 3 probes carry `review-by: 2027-01-15` (TECH_DEBT #234).
- `components/auth`, `components/notifications`, `components/settings/notificationsSettingsItem.ts` — Qariah UI for the modules above.
- i18n `qariah` namespace, `overrides/`, `qariahAppName`, `qariahCatalog`, `qariahRewayah`, `qariahList` (Hermes has no `Intl.ListFormat`), `qariahBidi` (Qariah-added credit line), `i18n/native/*` — Qariah strings.
- `config/iosAppGroup.{js,d.ts}`, `config/qariahAnnouncement.ts`, `config/__tests__/*.qariah*`/`branding-invariants`/`iosAppGroup` tests — Qariah config + guards.
- `config/nativeWidgets.config.js` — SEAM-CONSUMER (RFC-021 `widgets` list, owner decision O5).
- `config/__tests__/nativeWidgets.test.ts` (+14) — needed while Qariah's flags and widget list differ (upstream asserts Bayaan's actual config).
- `test-utils/upstream*.ts`, `test-utils/reviewPack.ts` — fork test infra; shrinks after SEM-U1.
- `types/verse-annotations.ts` (+13) — QF ids; becomes `remoteId` at SEM-S10.
- `i18n/__tests__/languages.test.ts` (+5/−3) — follows the `app.config.js` → `app.config.ts` divergence (area native_build).
- Branding SEAM-CONSUMER values (table a) and Qariah-only perf/telemetry flags (table c2).

### (a) Branding fields that differ from upstream

| field | upstream field? | readers (prod, whole repo) | class |
|---|---|---|---|
| `appName`, `appSlug`, `bundleId`, `shareBaseUrl`, `termsUrl`, `privacyUrl`, `supportUrl` | yes | many (`appName` ~40 files; `appSlug`/`bundleId` app.config.ts, reviewUtils, scripts; `shareBaseUrl` shareUtils; `supportUrl` credits only) | SEAM-CONSUMER |
| `urlScheme` | yes | `app.config.ts` only (upstream `app.config.js` reads no branding) | SEAM-CONSUMER |
| `emailProductName` | yes | `services/emailService.ts` — 0 callers in both repos | SEAM-CONSUMER (inert) |
| `catalog.source`, `catalog.fallbackPath` | yes | **0 readers in both repos** | REVERT/SEM-U10 |
| `catalog.liveUrl` | no (added inside upstream type) | `services/dataService.ts`, `services/notifications/catalogTask.ts` | QARIAH-ONLY; SEM-S5, SEM-U10 |
| `catalogVersionEndpoint` | yes | `catalogVersionPoll` (upstream), `qariahBoot`, `catalogTask` | SEAM-CONSUMER; d.ts duplicate → SEM-S4 |
| `audioStreamProxy` | no (inserted into upstream `Branding`) | `services/dataService.ts`; prod off, betas on (TECH_DEBT #107) | QARIAH-ONLY; SEM-S5 |
| `associatedDomain` | no | `app.config.ts` (`env ?? branding`; upstream uses the env only) | QARIAH-ONLY |
| `supportEmail` | no | Settings `index.tsx`, `app.config.ts` | QARIAH-ONLY; SEM-U11 |
| `appStoreId`, `urls.github` | no | `utils/reviewUtils.ts`; Settings `index.tsx` | SEAM-CANDIDATE SEM-U3 |
| `storageKeyPrefix` | no | `services/onboarding/onboardingState.ts` | REVERT SEM-S4 |
| `assets.*` (except `iosLegacy`) | no | `app.config.ts` | QARIAH-ONLY |
| `assets.appIcon.iosLegacy` | no | 0 | REVERT SEM-S4 |
| `stats.topRecitersUrl` | no | `hooks/useTrendingReciters.ts`; fetched only when the `trending` row is on (it is off since 2026-10-18) | QARIAH-ONLY (dormant) |
| `continueReadingHistorySize` | no | 4 files (hero, carousel, helper, MushafSessionStore) | SEAM-CANDIDATE SEM-U7 |
| `homeRowConfig` (+9 Qariah ids) | yes | `RecitersView`, `NewlyAddedRecitationsRow`, `data/*` | SEAM-CONSUMER (owner skipped `extraHomeRows`, TECH_DEBT #248) |
| `playerMushafScrollBehavior`, `timestampCdnBase`, `timestampLocalProvider`, `timestampLocalSurahList`, `initialPlayerVerseKey`, `communityReflectionsProvider`, `listenTabTopComponent`, `ayahCommunityReflectionsComponent` | yes | each has its upstream consumer | SEAM-CONSUMER |

No Qariah field duplicates an upstream seam except the `catalogVersionEndpoint` type re-declaration.

### (c) Feature flags

c1 — flags that hide upstream features (upstream value `true`):

| flag | feature hidden | Qariah gates (inherited files) | product reason | could Qariah accept upstream's feature? |
|---|---|---|---|---|
| `adhkar` | Adhkar/Tasbeeh routes, Listen row, 2 sheets, adhkar audio branch, DB seed at boot, Tasbeeh/Adhkar widgets | ~7 sites, 6 files, ~50 lines | "no women-audio canon"; boot −2.5 s on Pixel 3 (2026-06-01). 54 MB adhkar/ambient mp3 still ship (TECH_DEBT #118). | No (brand + perf). Cut cost through SEM-U1 and the A8 audio-loader seam (#118). |
| `ambientAudioOverlay` | ambient-sound sheet, player control, Bedtime ambient option | PlayerSheet ×3, sheets.tsx; ~21 lines | `d6cc731e` (#51): "not part of the women-reciter mission" — scope, not a defect | Yes, no brand conflict. Owner's call. With SEM-U1 the cost is 0 either way. |
| `userUploads` | My Uploads (collection entry, screen, reciter tab, sheet, car list) | 5 files, ~60 lines | DRM ambiguity, malware risk | No (stated risk). SEM-U1. |
| `wordByWordTransliteration` | WBW actions in the verse sheet | VerseActionsSheet ×2 | "separate render path" (scope) | Yes, no brand conflict. SEM-U1. |
| `coloredHighlights` | 5-colour highlights | VerseActionsSheet ×2 | "keep simple binary bookmarks" (scope) | Yes. SEM-U1. |
| `pushNotifications` | nothing (0 readers in both repos) | 0 | — | Value is inert. |
| `qariahRecitationStyleFilter` (Qariah flag) | Recitation Styles chips | FilterModal, BrowseReciters; ~67 lines | catalog is 100% murattal | SEM-U9 makes it data-driven. |

`verseNotes`, `multiTranslation`, `tafsir`, `sleepTimer`, `backgroundVideoOverlay` keep upstream values (comment-only diff).

c2 — Qariah-only flags: `deferMushafPreload`, `bundleFirstCatalog`, `lazyOpenFeatureDbs`, `deferNonCriticalBootServices` (perf kill switches, all `true` since June; read in Qariah files except `bundleFirstCatalog` in `dataService.ts`; their GENERIC value belongs to shell_boot_obs — note `upstream-pr/startup-timeouts` holds "open feature databases on first use"); `memoryPressureProbe`, `mainThreadWatchdog`, `playbackHealthTelemetry` (report-only, review-by 2027-01-15); `nonBlockingSplash` (experiment, TECH_DEBT #223); `onboardingReciterNudge` (→ SEM-S6).

### (g) Upstream QF code vs `services/auth` + `services/userState`

| Qariah | upstream (`feature/qf-integration`, not `develop`) | overlap |
|---|---|---|
| `qfOAuth.ts`, `pkce.ts`, `tokenStore.ts`, `config.ts`, `AuthContext.tsx`, `sdkClient.ts` (~1,140) | `bayaanAuthService.ts` (442), `bayaanBffClient.ts` (223), `bayaanSessionStorage.ts` (149), `store/bayaanAuthStore.ts`, `config/bayaanAuth.ts`, `app/oauth/callback.tsx` | full; upstream keeps the client secret on a BFF (fixes TECH_DEBT #53) |
| `syncQueue`, `syncBus`, `db` (outbox) | `services/sync/qfSyncCoordinator` (1,430), `qfSyncDatabaseService` (2,699), `qfSyncLifecycle` (836), migrations `userSyncV1–V5` | full |
| `notes`, `notesSync`, `notesRestore`; `qfNoteId` | NOTE resource, `remoteId` | full; needs a `qf_note_id` → `remote_id` migration |
| `readingSessions` push | `qfReadingSessionService` | full |
| `bookmarks`, `collections` (dead, SEM-S1) | BOOKMARK, COLLECTION_BOOKMARK | upstream adds what Qariah never wired |
| favourites push (`qariah:favoriteReciterIds` preference) | settings sync lacks favourite reciters | gap upstream (TECH_DEBT #245 d) |
| `communityReflections*`, `postsRestore`, `qfPostId` | none (reflections RFC not written) | none |
| `v1Restore`, `accountCleanup` (#244) | `qfGuestImportService` (guest→account merge), owner scope | partial (account switch only) |
| `exportImport` | RFC-022 doc #363 (approved) | Qariah-authored |
| open PRs #354 (activity days), #355/#357 (QF translations content sync) | target `feature/qf-integration` | Qariah has no equivalent; #357 deletes 126k lines of bundled translations — a later absorption trap |

ADOPT-UPSTREAM size: about 4,300 Qariah-only lines out, plus QF hooks in ~12 inherited files (`VerseActionsSheet`, `VerseNoteSheet`, `NoteContent`, `selectionAnnotations`, collection `index`/`notes`, Settings `index`, `app/_layout`, `AnalyticsService`, `VerseAnnotationDatabaseService`, `favoriteRecitersStore`, `recentlyPlayedStore`, `types/verse-annotations`).

---

## D. Coverage (every M file; no D or R files in this list)

| file | numstat | class(es) |
|---|---|---|
| `config/branding.js` | +389/−42 | SEAM-CONSUMER (13 fields), QARIAH-ONLY (8 fields), SEAM-CANDIDATE (U3, U7, U10, U11), REVERT (S4) |
| `config/branding.d.ts` | +149/−19 | QARIAH-ONLY (`QariahBranding`), MOVE-OUT (S5), REVERT (S4: duplicate declaration, doc drift) |
| `config/featureFlags.ts` | +272/−17 | SEAM-CANDIDATE (U1 value side, U9), QARIAH-ONLY (perf/telemetry flags), REVERT (S6, S7) |
| `config/nativeWidgets.config.js` | +10/−1 | SEAM-CONSUMER |
| `config/__tests__/nativeWidgets.test.ts` | +14/−0 | QARIAH-ONLY (test infra) |
| `i18n/language.ts` | +19/−4 | GENERIC-FIX (U4) |
| `i18n/index.ts` | +6/−1 | SEAM-CANDIDATE (U8) |
| `i18n/resources.ts` | +9/−2 | SEAM-CANDIDATE (U8) |
| `i18n/format.ts` | +7/−0 | GENERIC-FIX (U5) |
| `i18n/__tests__/languages.test.ts` | +5/−3 | QARIAH-ONLY (follows app.config.ts) |
| `test-utils/mockExpoSqlite.ts` | +22/−4 | GENERIC-FIX (U2) |
| `test-utils/__tests__/mockExpoSqlite.test.ts` | +45/−1 | GENERIC-FIX (U2, tests) |
| `types/verse-annotations.ts` | +13/−0 | QARIAH-ONLY → ADOPT-UPSTREAM later (S10) |

A files by group: `services/auth/*` QARIAH-ONLY (S3, S8, S10); `services/userState/*` QARIAH-ONLY + REVERT (S1, S2, S8, S9) + ADOPT-UPSTREAM (S10, S11); `services/notifications/*` QARIAH-ONLY (S8 barrel); `services/diagnostics/*` QARIAH-ONLY + GENERIC-FIX (U6) + REVERT (S9); `components/{auth,notifications,settings}/*` QARIAH-ONLY; `i18n/qariah*.ts`, `i18n/overrides/*`, `i18n/locales/*/qariah.json`, `i18n/native/*` QARIAH-ONLY (U4, U5, U8 parts); `config/iosAppGroup.*`, `config/qariahAnnouncement.ts`, `config/__tests__/*` QARIAH-ONLY; `test-utils/upstream*.ts`, `test-utils/reviewPack.ts`, `__mocks__/react-native-mmkv.js` QARIAH-ONLY test infra.

---

## E. Notes for the adversarial reviewer

**(b) verified.** `branding.catalog.source` and `.fallbackPath` have 0 readers in Qariah and in upstream. `setCatalogProvider()`/`getCatalogProvider()` have 0 callers in both. `services/dataService.ts:13` imports `assets/data/catalog.json` statically (the comment claims `fallbackPath` drives it; it does not) and line 30 reads `branding.catalog.liveUrl`. The older review is still correct.

**SEM-S10 blockers** (TECH_DEBT #245, memory `project_bayaan_320_qf_signin`):
1. `feature/qf-integration` is not merged into `develop`; no date. Last move 2026-10-12. QF production `/v1/sync` returned 404 on 2026-10-08.
2. Qariah needs its own BFF (Cloudflare Worker). No published contract; derive it from `bayaanBffClient.ts` + `bayaanSyncApiClient.ts`.
3. `branding.qfBffBase` seam — Bayaan #362, approved 2026-10-16, not merged.
4. One-time `qf_note_id` → `remote_id` mapping, or QF notes push twice.
5. Favourite-reciter sync is absent upstream. (SEM-S1 shows Qariah only pushes; nothing restores.)
6. Reflections publish (`qfPostId`) stays Qariah until a reflections RFC.
7. `config/bayaanAuth.ts` always blocks `EXPO_PUBLIC_QF_CLIENT_SECRET` (after `fb04ed83`), so the Qariah env must drop it first.
8. Memory note says the owner "has not decided"; `TECH_DEBT.md` #245 says DECIDED 2026-10-12. TECH_DEBT is newer and in the repo. The memory note is stale on that point.

**Weak or uncertain verdicts.**
- SEM-U4: device-proven on Qariah only. Not checked on a Bayaan build. Upstream labels may set `textAlign` in more places than Qariah's. Medium.
- SEM-U5: real only if Bayaan's `reciterNamesAr.json` lags its API. Not checked.
- SEM-U6: overlaps the shell_boot_obs area (mount in `app/_layout.tsx`). The repro device was a Samsung A35 under load.
- SEM-U10: Bayaan may prefer to delete the dead fields instead of a new seam. Low.
- SEM-S1: the deletion is safe, but the owner froze Qariah sync work. A reviewer may argue to wait for Pass D. Cost of waiting: 5 QF calls per sign-in and ~650 lines carried.
- SEM-S3: scope removal was not tested against prelive Hydra.
- `__mocks__/react-native-mmkv.js`: upstream `test-utils/setupI18n.ts` already mocks `react-native-mmkv` in `setupFilesAfterEnv`. The global `__mocks__` file may be redundant. I did not run Jest (brief forbids it). Weak keep.
- `stats.topRecitersUrl` and the trending path: dormant since 2026-10-18 (row off, fetch off). Kept on the owner's "back with one flag" note. Weak keep.
- Disabled Qariah-only home rows (`newly-added`, `trending`, `translations`, `most-played`) keep row code alive in `RecitersView` (listen_ui area). Weak keep.
- Time-boxed code to remove later: `config/iosAppGroup.js` `MOVE_DATA_FROM_PRODUCTION_GROUP = true` ("for ONE beta release", #289); `services/notifications/holdoutEnrollment.ts` (365 lines) for the 15% holdout; the 3 probes (review-by 2027-01-15). The memory probe's remote key fails closed (#407); whether PostHog sets `memoryProbe: true` today was **not checked** (no PostHog read in this audit).
- `services/notifications` is 6,276 lines for 5 notification types (`tapRouter.ts` 425 lines for about 4 routes). I found no dead module there except the barrel. Size alone is not evidence; low confidence for a cut.
- Trivial duplicates not listed in B: `i18n/qariahRewayah.ts` `showsArabic` = upstream's private `usesArabicContent` (`i18n/format.ts:35`); `services/notifications/localDay.ts` = upstream's private `localDateKey` in `CarSnapshotService.ts`.
- SEM-U1 and SEM-U3 have finished branches from 2026-10-02 that nobody posted. Ask why before you write them again.
