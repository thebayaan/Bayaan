# Divergence audit — area `shell_boot_obs` (prefix `SHL`)

- **Area:** app shell, boot, splash, observability, analytics, persisted-store guard, catalog loader.
- **Files covered:** 63 of 63 (15 M, 48 A, 0 D, 0 R).
- **Diverged lines in M files:** 1,320 (+1,128 / −192), from `git diff --numstat upstream/develop HEAD`.
- **Base:** HEAD `11f77f38`, `upstream/develop` `5a813e23` (2026-10-19).

Line counts per intent are from `git diff -U0` hunk headers. Counts marked "~" are hand splits of one hunk between two intents.

**Main findings, in one line each:**

- About 140 of the 337 diverged lines in `app/_layout.tsx` come from the re-indentation of the provider tree, not from logic. Three open upstream PRs (#387, #389, #371) edit lines inside that tree, so every absorption conflicts there.
- `CatalogProvider` cannot retire the `dataService.ts` divergence. It is a synchronous, read-only view of `RECITERS` with no fetch path, and no upstream code calls `getCatalogProvider()`. The fetch-side seam that is missing is upstream's own RFC-007 field `branding.catalog.source`, which upstream declares but nothing reads.
- PR #380 retires the store-level guard lines. Qariah's stored-wins merge replay (#457) is a generic fix that #380 lists as an open follow-up.
- The fail-closed analytics consent is already upstream (Bayaan #304). Qariah diverges there only in the storage adapter line.

---

## A. Upstream candidates

| id | class | title | files | Qariah commits / PRs / ids | proof that upstream is still broken | impact for Bayaan | size | dependencies on Qariah code | conf. |
|---|---|---|---|---|---|---|---|---|---|
| SHL-U1 | GENERIC-FIX | The root ErrorBoundary reports to Sentry, flushes, shows the event id, gives a readable screen with a top inset, and offers "Try again" (2 per incident) | `components/ErrorBoundary.tsx`, test `components/__tests__/ErrorBoundary.test.tsx` | `280d02f6`, `164d16af`, `3b556527` (GitHub #455), `19c72de5`, `14841fe2` | Upstream `componentDidCatch` only calls `console.error`, which is not a Sentry event, and the boundary stops the global handler. Upstream renders an unstyled `<View><Text>` under the status bar, with no way out. The file has had no upstream fix since July (only i18n commits `2102d32d`, `ecd2d653`). | A root render crash in Bayaan reaches Sentry with a stack, and the user can recover without a force quit. | ~+170 code, test travels | The copy uses `qariah:errorBoundary.*` keys and "Qariah" fallback strings. For upstream, use `home:errorBoundary.*` keys with `{{appName}}` from `branding.appName`. Qariah then sets its wording in `i18n/overrides/`. | high |
| SHL-U2 | GENERIC-FIX | A wedged boot step cannot hold the splash forever: bounded `AppInitializer` awaits (10 s per critical service, 10 s for the non-critical batch), a 12 s splash force-reveal, a 4 s deadline on the Mushaf-restore gate, and a `forceReveal` bypass of the `return null` guard. Optional: the per-service init snapshot, so `slow-cold-start` names the slow service. | `services/initTimeout.ts`, `services/AppInitializer.ts` (~+150/−21), `hooks/useSplashRevealWatchdog.ts`, `app/_layout.tsx` (~+50/−11), test `services/__tests__/initTimeout.test.ts` | `711c0814` (PR #102, issue #53); S34.1 snapshot (TECH_DEBT #234) | Upstream `initialize()` awaits each critical `service.initialize()` with no deadline. `Promise.allSettled` absorbs rejections but not hangs. `onLayoutRootView` needs all 5 gates. The restore effect sets `mushafRestoreHandled` only inside `InteractionManager.runAfterInteractions`, which an interaction handle can starve. Qariah has a Sentry `splash-hide-timeout` event from a Samsung A35 with only that gate still false at 17 s. Upstream has only the report-only `slow-cold-start` message (from Qariah PR #303). | A Bayaan user on a slow OEM phone gets a degraded app, not an endless splash. | ~200 lines + test | `useSplashRevealWatchdog` also calls `qariahAnalytics` and `enrolBootRisk`. Remove those calls and keep `Sentry.captureMessage`. `getInitSnapshot` is needed only for the optional part. | med-high |
| SHL-U3 | GENERIC-FIX | Add `.catch` to `SystemUI.setBackgroundColorAsync` (2 calls) and `ScreenOrientation.lockAsync`. They reject with "current activity is no longer available" when an OEM kills the Activity. | `app/_layout.tsx` (+23/−5) | `928517c9` (PR #62, QARIAHV2-C, #54) | The upstream module-scope call, the theme effect and the portrait lock have no `.catch`. | Removes unhandled-rejection noise on Samsung, OnePlus and Xiaomi. | +23/−5 | none | high |
| SHL-U4 | GENERIC-FIX (cross-area file) | `enableNativeFramesTracking: false` in `Sentry.init`. It closes the fatal EXC_BAD_ACCESS in RNSentry `fetchNativeFrames` on a finished transaction (QARIAHV2-9). | `services/diagnostics/qariahSentryOptions.ts` (seams list) → upstream `app/_layout.tsx` | `928517c9` (PR #62) | Upstream `Sentry.init` does not set the option. The SDK is `~7.11.0` on both sides, the same version as when Qariah saw the crash. `tracesSampleRate` is 0.2 on both sides. | Removes a fatal iOS crash surface. Bayaan reads no native-frame metrics, so it loses nothing. | 1 line | none | med |
| SHL-U5 | GENERIC-FIX (follow-up to #380) | Replay a write held during hydration as a stored-wins merge (`{...deferred, ...stored}`), and skip the replay when versions differ or nothing new is added. | `services/storage/hydrationGuardedStorage.ts` (`mergeDeferredWrite`), test `services/storage/__tests__/hydration-guarded-storage.test.ts` | `0f03d322`, `26d5839b` (GitHub #329, TECH_DEBT #191, QARIAHV2-20), the three-state fix for GitHub #457, `beaea815` (#398) | The #380 body says under "Follow-ups": "a write made before a store's first read resolves still replaces the stored value with the pre-hydration snapshot". #380's `finishRead` sends the newest held write verbatim. | A `set()` before hydration no longer writes defaults over stored keys. | ~60 lines + tests | Sentry calls → use #380's `setPersistStorageErrorHandler`. | med-high (open after #380 merges) |
| SHL-U6 | SEAM-CANDIDATE | Root-provider slots in `app/_layout.tsx`: `branding.rootSlots?: {outer?, inner?, effects?}`, each a `ComponentType<{children: ReactNode}>`. The default (`undefined` → Fragment) keeps Bayaan's tree. `outer` wraps `LocaleDirContext.Provider` (Qariah `AuthProvider` + `AuthTelemetry`). `inner` wraps the children of `GestureHandlerRootView` (Qariah `UserStateProvider`: the V1RestoreModal needs gorhom). `effects` wraps `AnalyticsConnector` (Qariah `QariahRootEffects`, which needs effect order). Use getters, as `listenTabTopComponent` does. | `app/_layout.tsx` | provider wrap from S11/S17; `a324f979` (TECH_DEBT #243) | Upstream has no slot, so Qariah re-indents about 75 JSX lines. The open upstream PRs #387 (adds a `settings` Stack.Screen), #389 (`PlayerSheet`→`PlayerHost`) and #371 (TV) each edit lines inside that block. | No change for Bayaan. Forks add root providers without editing the tree. | Retires ~146 diverged lines (tree +79/−59, 4 import lines, 4-line onboarding entry) | none | med |
| SHL-U7 | SEAM-CANDIDATE | A boot-hook registry in `services/appBoot.ts`: `setBootHooks(h: Partial<BootHooks>)` with `started`, `step(step)`, `slowBootThresholdMs(default)`, `reportSlowColdStart(step)`, `afterAudioReady`, `afterCatalogReady`, `beforeInit(initializer)`, `completed`. The default is no-ops. Each call runs in a try/catch (`guardHook` semantics). Add `unregisterService(name)` and `replaceServiceInitializer(name, fn)` to `AppInitializer`. | `services/appBoot.ts` (+27/−6), `services/AppInitializer.ts` (~31), `services/__tests__/AppInitializer.characterization.test.ts` (+6) | Pass B `32391cf9` adoption; `c7c1b437`, `8b25ec10` (TECH_DEBT #240, #243, #253) | Upstream `runBoot()` has no extension point. Qariah needs 7 named imports and 7 calls in it. | No change for Bayaan. A fork configures the boot from one module. | Retires ~70 diverged lines | `services/qariahBoot.ts` registers itself through the API. | med |
| SHL-U8 | SEAM-CANDIDATE | Build upstream's own RFC-007 catalog source in `dataService.ts`: `branding.catalog.source: 'remote'` + `liveUrl` (a static JSON array, 10 s abort) + `bundled?: () => Reciter[]` (lazy-require getter that replaces the hard `reciters-fallback.json` import). Also build RFC-010's `refetchCatalogToVersion(version, versionedUrl?)` and call `initCatalogVersionPolling` after `getAllReciters()`. Optional: `branding.catalog.cacheVersion` for `DATA_VERSION`. | `services/dataService.ts`, `config/branding.d.ts` | `b1d6b93d`, `590dd1ba` (S17.6), `48083436` | Upstream declares `BrandingCatalogConfig {source, fallbackPath}`, but no upstream code reads `branding.catalog`. Upstream RFC-010 (`docs/rfcs/010-…`) names `refetchCatalogToVersion` as "a small new export on dataService.ts", but upstream never added it, and nothing calls `initCatalogVersionPolling`. `CatalogProvider` cannot do this job: `getAllReciters(): Reciter[]` is synchronous, has no fetch, cache or killswitch path, and has no caller upstream. | Completes two seams that upstream already accepted. Bayaan's behavior does not change (`source: 'bundled'`). | Retires ~100 diverged lines (~72 source wiring + 25 refetch + 2 version) | none | med |
| SHL-U9 | GENERIC-FIX | The first launch does not block the splash on the live catalog. Either seed from the bundled catalog and refresh in the background (Qariah `bundleFirstCatalog`), or add a timeout to `fetchAllRecitersFromApi`. | `services/dataService.ts` (~+19/−2) | `9dc108a8` (Sprint 30 B2) | The upstream first-launch path awaits `fetchAllRecitersFromApi()`, a paginated `fetch` loop with no AbortController (the only abort in the file is the killswitch probe). A stalled network holds the splash until the OS fetch timeout. | Faster first launch, and offline first launch works. | ~20 lines | none (upstream could ship it behind a flag, default off) | med |
| SHL-U10 | GENERIC-FIX (pending proof) | Android non-blocking boot splash: hide `SplashScreenManager` at once and keep a native overlay until JS hides the splash, so the window has input focus during a long boot. `utils/bootSplash.ts` is the drop-in `hideAsync`. | `utils/bootSplash.ts` (25), `app/_layout.tsx` (+3/−1); native parts `modules/qariah-boot-splash/`, `withNonBlockingSplash.js` (native area) | `1f6023f2`, PR #451 `b289172e`, PR #507 (TECH_DEBT #223) | Upstream holds the expo-splash-screen through `bootApp()` with the same gates, so a BACK/VOLUME key during a long hold gives a "No focused window" ANR. Lab A/B (TECH_DEBT #223): control 30/30 ANR, treatment 0/30 on the Expo 55 Pixel 3 under load. | Fewer ANRs on low-end Android while the splash is held. | native module + plugin + ~30 TS lines | Remove the PostHog experiment harness (`services/bootSplash/*`, `boot_risk`, exit attribution). | low-med (TECH_DEBT #223 item (e) waits for the field arm result) |
| SHL-U11 | GENERIC-FIX | Close the open action sheets before a link navigates (`redirectSystemPath` in `app/+native-intent.ts`). | `app/+native-intent.ts`, `services/closeSheetsBeforeLink.ts` (other list), test `services/__tests__/closeSheetsBeforeLink.test.ts` | `62299ceb`, `0ce0f13c`, `94660964` (TECH_DEBT #261) | Upstream has no `+native-intent` file. `SheetProvider` renders above the `Stack`, so a widget link (upstream `aa336b88`) opens under an open sheet. | Links and widget taps open in front of the sheet. | ~110 + test | `deepLinkTargetPath` (Qariah diagnostics) → replace it with a small "navigational link" check. | med |
| SHL-U12 | GENERIC-FIX (cross-area) | A warm link to the open Mushaf reader turns its page and names the surah. | `hooks/useReaderLinkPage.ts`, test `hooks/__tests__/useReaderLinkPage.test.tsx`; caller `app/mushaf.tsx` (mushaf area) | `51ad326a`, `78ad0959` (TECH_DEBT #281) | Upstream `app/mushaf.tsx` reads the page param only at mount. A second link only changes the params. | Widget and link taps to the Mushaf work while the reader is open. | ~37 + test | none | med (the mushaf agent must confirm the caller) |
| SHL-U13 | SEAM-CANDIDATE | Add `fallbackRouteName = '(tabs)'` to upstream `useLeaveLinkRoute(onLeft?)`. Then a flag-off route (`adhkar`, `userUploads`) can leave itself when a link opens it. | `hooks/useLeaveHiddenRoute.ts` (A, 33), caller `app/(tabs)/(a.home)/adhkar/_layout.tsx` | `945d548c` (Sprint 47 Task 10) | `useLeaveHiddenRoute` is `useLeaveLinkRoute` with a different REPLACE target (`'index'` in a nested stack). Upstream flags hide the navigation entries, but a link still reaches the route. | No change for Bayaan (flags on). Forks can hide a route safely. | +2 lines upstream; −33 A lines downstream | none | low-med |
| SHL-U14 | GENERIC-FIX (perf) | `useReciterSelection` subscribes to the whole `recentlyPlayedStore`. Use the selector `s => s.startNewChain`. | `hooks/useReciterSelection.ts` (+1/−1) | `9dc108a8` (Sprint 30 B3) | Upstream line 10 is `const {startNewChain} = useRecentlyPlayedStore();`. This is the same class as Qariah #316, which upstream merged. | Fewer re-renders in the 7 callers on every recently-played change. | 1 line | none | high |
| SHL-U15 | GENERIC-FIX | Send `rewayah_id` on `playback_completed`, as `playback_started` and `meaningful_listen` already do. | `services/analytics/events.ts` (+1), `services/audio/ExpoAudioProvider.tsx` (+3, player area), test `ExpoAudioProvider.playbackCompleted.test.tsx` | `1a396914` (TECH_DEBT #296) | Upstream `PlaybackCompletedProps` has no `rewayah_id`. | Bayaan can show a completion rate for each riwayah. | +4 + test | none | med (open PR #387 edits other lines of `events.ts`) |
| SHL-U16 | GENERIC-FIX (latent) | A PostHog `before_send` that removes query strings and fragments from URL-valued properties. | `services/analytics/scrubEventUrls.ts`, test `services/analytics/__tests__/scrubEventUrls.test.ts` | `7a3c6bdd`, `4c5c774b` (issue #609) | Upstream `PostHogProvider` uses `autocapture`, so the lifecycle capture is on and records the launch URL in `Application Opened`. Upstream `develop` has no OAuth yet. The risk applies to link parameters now and to the QF sign-in later. | Keeps link parameters (later the OAuth codes) out of PostHog. | ~100 + test; upstream needs only one `before_send:` option line | none | low-med |
| SHL-U17 | GENERIC-FIX (policy) | Drop dev-build and simulator events at the PostHog capture chokepoint (`DROP_NON_PROD_INGESTION = __DEV__ \|\| !Device.isDevice`). Sentry mirror: `environment` + the `beforeSend` dev/simulator drop (`qariahSentryOptions.ts`, cross-area). | `services/analytics/AnalyticsService.ts` (+17), test (+8) | `#190` ingestion guard, `81b59458` | Upstream `capture()` has no build or device check. | Cleaner funnels and fewer false Sentry users. | ~25 | none | low-med (a policy choice) |
| SHL-U18 | SEAM-CANDIDATE | A fork API on `AnalyticsService`: a public `captureEvent(name, props)` through `capture()` (consent gate + drop), and `setSessionProperty(key, value)`, which `applyConsent` and `setPostHogInstance` apply again. | `services/analytics/AnalyticsService.ts` | `fba10d0b`, `d5bb49de`, `9750eb0f` | Upstream adds each event as a method in the shared file (open PR #387 adds 5 Moments methods in this way). Upstream has no hook for fork events or session properties. | No change for Bayaan. | Retires ~56 diverged lines (`captureDiagnosticEvent` 14, `signedIn` ~42) | `qariahEvents.ts` and `AuthTelemetry` switch to the API. | med |
| SHL-U19 | SEAM-CANDIDATE (perf) | Cold-start levers. (a) `AppInitializer` skips `Adhkar Service` and `Adhkar Store Data` when upstream's own `adhkar` flag is off. (b) Defer `Uploads Service` and `Verse Annotations` (upstream already opens both on first use: `UploadsService` lazy init, `VerseAnnotationDatabaseService.ensureReady()`). (c) Defer the Mushaf preload (upstream readers use `useMushafFontMgr` since #277). | `services/qariahInitConfig.ts` (A), `services/__tests__/deferNonCriticalBootServices.test.ts` | `9dc108a8` (S30), `49d4c6bd` (S38.2) | The upstream registrations run whatever the flags say. A fork with `adhkar: false` still seeds the adhkar DB at every cold start (~2.5 s on a Pixel 3 for `loadCategories`). | (a) completes the flag seam. (b)/(c) are measured cold-start wins (Mushaf defer −0.6 s in a device A/B). | ~40 | (b)/(c) need checks of the Bayaan home tab | low-med |
| SHL-U20 | GENERIC-FIX | Wrap `startCarIntegration()` in a try/catch. A synchronous throw now rejects `initialize()` after `initialized = true` was set. | `services/AppInitializer.ts` (+14/−1) | Sprint 46 Pass B review | The upstream call has no guard inside the `try` that rethrows. | A car-setup throw cannot fail a phone boot. | 14 | none | low (a review finding, no field event) |
| SHL-U21 | GENERIC-FIX lead (cross-area) | Guidance after an OEM background-audio kill: a bounded prompt (3 times at most, 7-day cooldown) that opens the battery settings. | `hooks/useBackgroundPlaybackPrompt.ts` | S33.2 | Upstream has no guidance. The kill detection is in the player area (`ExpoAudioProvider`, `playbackSentinel`). | Bayaan Android users learn why playback stops. | ~150 + detection | Needs the kill detection and the `qariah:` copy moved to upstream keys. | low |

---

## B. Simplify downstream

Items S1–S8 do not need an upstream merge. Items S9–S14 follow an upstream candidate.

| id | class | what to do | files | lines retired | risk | conf. |
|---|---|---|---|---|---|---|
| SHL-S1 | ADOPT-UPSTREAM | When #380 merges, change the 18 `persist(` call sites to `createGuardedJSONStorage(...)`. Send Sentry events and the out-of-space notice through `setPersistStorageErrorHandler` from a Qariah module. Keep a thin wrapper only for the merge replay until SHL-U5 lands. | `store/analyticsConsentStore.ts`, `store/devSettingsStore.ts`, `store/themeStore.ts`, `hooks/useSettings.ts`, ~14 stores in other areas, `services/storage/hydrationGuardedStorage.ts` | 32 inherited lines here become identical to #380 (~6 more per store elsewhere). About 300 of the 397 lines in the A module go. | #380 has no handler kind for "write refused after a failed read", so the `persist-write-suppressed` event and the deferral breadcrumb go away unless a kind is added. #380 also skips `removeItem` after a failed read, and Qariah does not. #380 replays held writes verbatim until SHL-U5 lands. | med-high |
| SHL-S2 | REVERT (dead code) | Delete the "Most Played by You" row. `branding.homeRowConfig` has `{id: 'most-played', enabled: false}` since Sprint 13, but `useMostPlayedReciters` still reads MMKV on every `recentTracks` change in `RecitersView`. The branding comment calls it a "Flag-hidden Bayaan default", but it is a Qariah row (Sprint 8) that upstream's `HomeRowId` does not have. | `services/analytics/LocalAggregationStore.ts` (44), `hooks/useMostPlayedReciters.ts` (47, A), `components/RecitersView.tsx` call (listen_ui) | 44 inherited + 47 A + the RecitersView lines | The owner loses a dormant row (git keeps it). Alternative MOVE-OUT: compute it in the hook with the public `getDailyAggregate(date)`. | med-high |
| SHL-S3 | MOVE-OUT | Move `getSurahMetadataSync` and `formatAyahRange` (Qariah `surah_metadata` schema) out of `dataService.ts` into a Qariah module, for example `utils/surahMetadata.ts`. Change the imports in the callers, which already diverge for this feature. | `services/dataService.ts` | ~27 (+2 imports) | none | high |
| SHL-S4 | MOVE-OUT | Move `applyQariahInitConfig(appInitializer)` from the end of `AppInitializer.ts` (module load) into `qariahBootStarted()`. Only `bootApp()` calls `initialize()` (`git grep`), and `runBoot()` calls that hook before any await. Then remove the flag mock from the upstream characterization test. | `services/AppInitializer.ts`, `services/__tests__/AppInitializer.characterization.test.ts`, `services/qariahBoot.ts` | 8 + 6 inherited | A throw in the hook is caught, and then nothing is skipped (a slower boot, not a broken one). The `unregisterService` and `replaceServiceInitializer` methods stay until SHL-U7. | med-high |
| SHL-S5 | REVERT | Undo the lint-only drift: `private deviceId = ''`, `enabled = true`, `sessionListenMs = 0` (types removed) and the two deleted `eslint-disable-next-line @typescript-eslint/no-require-imports` lines. | `services/analytics/AnalyticsService.ts`, `services/analytics/__tests__/AnalyticsService.test.ts` | 3/3 + 2/2 | none (if the local ESLint version reports an unknown rule for the disable comment, keep those 2 lines) | high |
| SHL-S6 | REVERT | Remove the `onboarding` `Stack.Screen` entry. `screenOptions` already sets `headerShown: false` and `animation: 'fade'`, and expo-router registers the route without the entry. | `app/_layout.tsx` | 4 | No functional change expected. Check with one device launch of the onboarding flow. | med |
| SHL-S7 | REVERT (test) | Try upstream's `waitForConsentHydration` (`onFinishHydration`) again. Qariah changed it to `rehydrate()` in the #304 back-port (`81b59458`), before the storage guard existed. | `services/analytics/__tests__/AnalyticsService.test.ts` | 9/8 | The test can be flaky if the Qariah Jest preset needs the forced rehydrate. | low |
| SHL-S8 | REVERT (option) | In the Mushaf-restore effect, use upstream's `Linking.getInitialURL()` (upstream `fca03eed`, `0fa659fe`) instead of `whenColdStartDeepLinkKnown()`. Keep the 4 s deadline (SHL-U2). | `app/_layout.tsx` | ~10 (+1 import back) | A cold start from the QF OAuth redirect or from a share import then skips the Mushaf restore (cosmetic, rare). | low |
| SHL-S9 | ADOPT-UPSTREAM (after U13) | Delete `useLeaveHiddenRoute`. Call `useLeaveLinkRoute(undefined, 'index')`. | `hooks/useLeaveHiddenRoute.ts` | 33 (A) | none | med |
| SHL-S10 | MOVE-OUT (after U6) | Put `AuthProvider`+`AuthTelemetry`, `UserStateProvider` and `QariahRootEffects` into the three slots from one Qariah module. | `app/_layout.tsx` | ~146 | Provider order must stay the same (`UserStateProvider` inside GHR, `QariahRootEffects` around `AnalyticsConnector`). | med |
| SHL-S11 | MOVE-OUT (after U7) | Register `qariahBoot` hooks through `setBootHooks`. | `services/appBoot.ts`, `services/AppInitializer.ts` | ~70 | none (the hooks keep their order) | med |
| SHL-S12 | MOVE-OUT (after U8/U9) | Set `branding.catalog.{source,liveUrl,bundled}` and drop the inline catalog-URL path, `fetchCatalogFromLiveUrl`, `refetchCatalogToVersion` and `bundleFirstCatalog`. | `services/dataService.ts` | ~120 | `markLiveCatalogLoaded()` still needs a "network fill" signal (an optional `source` argument to `markRecitersUpdated`). | med |
| SHL-S13 | MOVE-OUT (after U18) | Move `signedIn` into a Qariah module that uses `setSessionProperty`. Delete `captureDiagnosticEvent`. | `services/analytics/AnalyticsService.ts` | ~56 | none | med |
| SHL-S14 | MOVE-OUT (after U1) | Move the ErrorBoundary wording to `i18n/overrides/<lang>.json`. | `components/ErrorBoundary.tsx` | ~176 | none | high |
| SHL-S15 | MOVE-OUT / delete (owner) | Put the asset-proxy rewrite (`rewriteAssetHost`, `applyAssetProxy`, `fetchAudioUrl` wrap) behind a transform seam (`branding.catalog.transformReciters?`, an audio-URL transform). Or delete it if the owner drops the production cut-over (TECH_DEBT #107). The beta builds use it today (`.env.local`). | `services/dataService.ts` | ~33 | Removal breaks the media-proxy beta builds. | low |

---

## C. Keep (justified)

- **QF auth and sync providers** (`AuthProvider`, `UserStateProvider`, `AuthTelemetry` in `_layout.tsx`): Qariah product. Keep them, but move them out through SHL-U6/S10.
- **First-launch onboarding redirect** (~15 lines in the restore effect, `services/onboarding/onboardingState.ts`): Bayaan has no first-launch flow. A seam (`branding.beforeSessionRestore?: () => Promise<{redirect?: string}>`) would retire about 15 lines. That is low value, so this report does not propose it as a candidate.
- **Sentry options spread + `initQariahSentryScope()`** (8 lines in `_layout.tsx`): this is already a one-line seam consumer. An upstream `branding.sentryOptions` seam would retire only those 8 lines. Upstream the generic contents instead (SHL-U4, SHL-U17).
- **Module-scope PostHog client** (`createQariahPostHogClient`, ~15 lines): the boot-splash experiment must attach before the first flag request. That is Qariah-only. Only the `before_send` scrub is generic (SHL-U16).
- **`restored: '1'` param and `markMushafRestoreHandled()`** (~10 lines): Qariah telemetry and the Sprint 48 notification-tap wait.
- **`debug_id` super property** (~19 lines in `AnalyticsService`): the Qariah support flow (Settings → copy the debug id).
- **`services/analytics/qariahEvents.ts`, `signInFunnel.ts`, `verseAnnotationEvents.ts`, `AuthTelemetry.tsx`**: Qariah events, already outside the inherited files. The inherited sheets need one import and one call each (6 files).
- **`services/bootSplash/*`, `qariahPostHogClient.ts`**: the Qariah PostHog experiment harness for TECH_DEBT #223.
- **`hooks/useContentReadyWatchdog.ts`, `useSplashRevealWatchdog.ts` (telemetry half)**: report-only Qariah telemetry. A no-op upstream `useScreenReady` hook would retire only the call sites in 3 inherited files (other areas).
- **`services/qariahBoot.ts`, `services/qariahInitConfig.ts`**: already the Qariah side of a hook pattern. They become consumers of SHL-U7.
- **`services/liveCatalogSignal.ts`, `hooks/useRecitersVersion.ts`**: Sprint 48 notification and Listen-row signals. Generic value is small.
- **`storageWriteNotice.ts`**: the out-of-space toast (#398). Keep it through #380's error handler after SHL-S1.
- **`DATA_VERSION` bumps**: Qariah catalog schema. They become a seam consumer if SHL-U8 adds `cacheVersion`.
- **`recitationAudioUrl` in `fetchAudioUrl`** (TECH_DEBT #70): this is the Qariah `surah_metadata` schema. A `branding.recitationAudioPath?` seam would also cover `utils/audioUtils.ts` (player area).
- **Analytics consent fail-closed:** it is already upstream (Bayaan #304), and no Qariah divergence is left there.

---

## D. Coverage

### M files (15)

| file | +/− | classes |
|---|---|---|
| `app/_layout.tsx` | 232/105 | GENERIC-FIX (U2 ~50/11, U3 23/5); SEAM-CANDIDATE (U6 ~146); QARIAH-ONLY (Sentry/PostHog 15, onboarding ~15, telemetry ~10, ANR import 3/1); REVERT (S6 4, S8 option ~10) |
| `components/ErrorBoundary.tsx` | 176/9 | GENERIC-FIX (U1); MOVE-OUT of copy (S14) |
| `hooks/useReciterSelection.ts` | 1/1 | GENERIC-FIX (U14) |
| `hooks/useSettings.ts` | 12/2 | ADOPT-UPSTREAM (S1, #380) |
| `services/AppInitializer.ts` | 180/22 | GENERIC-FIX (U2 ~150/21, U20 14/1); SEAM-CANDIDATE (U7 ~31); MOVE-OUT (S4 8) |
| `services/__tests__/AppInitializer.characterization.test.ts` | 6/0 | MOVE-OUT (S4) / SEAM-CANDIDATE (U7) |
| `services/analytics/AnalyticsService.ts` | 95/4 | GENERIC-FIX (U17 17); SEAM-CANDIDATE (U18 ~56); QARIAH-ONLY (`debug_id` 19); REVERT (S5 3/3) |
| `services/analytics/LocalAggregationStore.ts` | 44/0 | REVERT dead code (S2) |
| `services/analytics/__tests__/AnalyticsService.test.ts` | 182/11 | QARIAH-ONLY tests (signed_in, debug_id, module-scope connect); GENERIC-FIX test infra (U17 Device mock 8); REVERT (S5 2/2, S7 9/8) |
| `services/analytics/events.ts` | 1/0 | GENERIC-FIX (U15) |
| `services/appBoot.ts` | 27/6 | SEAM-CANDIDATE (U7) |
| `services/dataService.ts` | 163/23 | SEAM-CANDIDATE (U8 ~100); GENERIC-FIX (U9 ~20); MOVE-OUT (S3 ~29, S15 ~33); QARIAH-ONLY (`recitationAudioUrl` 7, live-catalog signal 5) |
| `store/analyticsConsentStore.ts` | 3/3 | ADOPT-UPSTREAM (S1, #380) |
| `store/devSettingsStore.ts` | 3/3 | ADOPT-UPSTREAM (S1, #380); open PR #389 also edits this file |
| `store/themeStore.ts` | 3/3 | ADOPT-UPSTREAM (S1, #380) |

### A files (48)

| file | class |
|---|---|
| `app/+native-intent.ts` | GENERIC-FIX (U11) |
| `hooks/__tests__/adhkarIndexFlagGuard.qariah.test.tsx` | QARIAH-ONLY test (Qariah flag guard in an inherited screen; upstream has no guard there) |
| `hooks/__tests__/adhkarLayoutGate.qariah.test.tsx` | QARIAH-ONLY test (goes with U13) |
| `hooks/__tests__/notesScreenFlagGuard.qariah.test.tsx` | QARIAH-ONLY test (Qariah guard; upstream `notes.tsx` has no flag check) |
| `hooks/__tests__/uploadsScreenFlagGuard.qariah.test.tsx` | QARIAH-ONLY test (same) |
| `hooks/__tests__/useReaderLinkPage.test.tsx` | GENERIC-FIX test (U12) |
| `hooks/__tests__/useReciterProfileSurahsWatchdog.test.tsx` | QARIAH-ONLY test (telemetry) |
| `hooks/__tests__/useTrendingReciters.qariah.test.tsx` | QARIAH-ONLY test (dormant row) |
| `hooks/useBackgroundPlaybackPrompt.ts` | QARIAH-ONLY now; GENERIC-FIX lead (U21) |
| `hooks/useContentReadyWatchdog.ts` | QARIAH-ONLY (telemetry) |
| `hooks/useLeaveHiddenRoute.ts` | SEAM-CANDIDATE (U13) → ADOPT-UPSTREAM (S9) |
| `hooks/useMostPlayedReciters.ts` | REVERT dead code (S2) |
| `hooks/useReaderLinkPage.ts` | GENERIC-FIX (U12) |
| `hooks/useRecitersVersion.ts` | QARIAH-ONLY |
| `hooks/useSplashRevealWatchdog.ts` | GENERIC-FIX (U2, force-reveal) + QARIAH-ONLY (telemetry) |
| `hooks/useTrendingReciters.ts` | QARIAH-ONLY (row off since 2026-10-18; owner keeps it) |
| `services/__tests__/appBoot.qariah.characterization.test.ts` | QARIAH-ONLY test |
| `services/__tests__/closeSheetsBeforeLink.test.ts` | GENERIC-FIX test (U11) |
| `services/__tests__/deferNonCriticalBootServices.test.ts` | QARIAH-ONLY test; lead U19 |
| `services/__tests__/initTimeout.test.ts` | GENERIC-FIX test (U2) |
| `services/__tests__/liveCatalogSignal.test.ts` | QARIAH-ONLY test |
| `services/__tests__/qariahInitConfig.test.ts` | QARIAH-ONLY test |
| `services/analytics/AuthTelemetry.tsx` | QARIAH-ONLY |
| `services/analytics/__tests__/AuthTelemetry.test.tsx` | QARIAH-ONLY test |
| `services/analytics/__tests__/qariahEvents.test.ts` | QARIAH-ONLY test |
| `services/analytics/__tests__/qariahPostHogClient.scrub.test.ts` | QARIAH-ONLY test (pins the scrub on the Qariah client) |
| `services/analytics/__tests__/scrubEventUrls.test.ts` | GENERIC-FIX test (U16) |
| `services/analytics/__tests__/signInFunnel.test.ts` | QARIAH-ONLY test |
| `services/analytics/__tests__/verseAnnotationEvents.test.ts` | QARIAH-ONLY test |
| `services/analytics/qariahEvents.ts` | QARIAH-ONLY (event sink module) |
| `services/analytics/qariahPostHogClient.ts` | QARIAH-ONLY |
| `services/analytics/scrubEventUrls.ts` | GENERIC-FIX (U16) |
| `services/analytics/signInFunnel.ts` | QARIAH-ONLY |
| `services/analytics/verseAnnotationEvents.ts` | QARIAH-ONLY |
| `services/bootSplash/__tests__/bootSplashExperiment.test.ts` | QARIAH-ONLY test |
| `services/bootSplash/__tests__/wiring.test.ts` | QARIAH-ONLY test |
| `services/bootSplash/bootSplashExperiment.ts` | QARIAH-ONLY |
| `services/bootSplash/index.ts` | QARIAH-ONLY |
| `services/initTimeout.ts` | GENERIC-FIX (U2) |
| `services/liveCatalogSignal.ts` | QARIAH-ONLY |
| `services/onboarding/onboardingState.ts` | QARIAH-ONLY |
| `services/qariahBoot.ts` | QARIAH-ONLY (becomes a U7 consumer; S4 target) |
| `services/qariahInitConfig.ts` | QARIAH-ONLY; lead U19 |
| `services/storage/__tests__/hydration-guarded-storage.test.ts` | ADOPT-UPSTREAM (S1) / GENERIC-FIX test (U5) |
| `services/storage/__tests__/storage-write-notice.test.ts` | QARIAH-ONLY test |
| `services/storage/hydrationGuardedStorage.ts` | ADOPT-UPSTREAM (S1) + GENERIC-FIX remainder (U5) |
| `services/storage/storageWriteNotice.ts` | QARIAH-ONLY (keep through the #380 handler) |
| `utils/bootSplash.ts` | GENERIC-FIX (U10, pending proof) |

---

## E. Notes for the adversarial reviewer

1. **Seam sizing (the orchestrator's three leads).**
   - (1) An observability seam as a branding hook retires only ~23 lines (Sentry spread/scope 8, PostHog client ~15). The observability code already sits in A files. The large wins are generic fixes inside the inherited files: ErrorBoundary ~176 (U1), bounded init ~150 (U2), `enableNativeFramesTracking` (U4).
   - (2) The analytics event sink is already isolated. The inherited cost is ~56 lines in `AnalyticsService` (U18) and one import plus one call in each of 6 inherited sheets.
   - (3) Pass B boot hooks cannot pull more out of `_layout.tsx`. The remaining Qariah code there runs at module scope (before `bootApp`) or in RootLayout state (splash gates, restore effect). The provider slots (U6) are the large `_layout.tsx` win. The hooks can pull 8 more lines out of `AppInitializer.ts` now (S4), with no upstream change.
2. **SHL-U2 acceptance risk.** "Continue the boot when a critical service timed out" changes upstream's contract (`@throws Error if any critical service fails`). Upstream may want the timeout on the non-critical batch only, and the force-reveal. The field evidence (QARIAHV2-G/-N/-S, OnePlus 8 Pro, Xiaomi, builds 1277–1293) comes from Qariah devices. The wedged services are upstream services.
3. **SHL-U4.** I did not prove that `@sentry/react-native` 7.11 still has the `fetchNativeFrames` race on current iOS. Qariah saw it on 7.11 (`928517c9`), and nothing in upstream changes that.
4. **SHL-U10.** The field arm result is not in. The 2026-10-24 RCA (`planning/android-anr-boot-stall-rca-2026-10-24.md`) found no 2027-vs-1717 difference (p = 0.80). That comparison is not the experiment-arm comparison.
5. **SHL-S1 semantics.** #380 and Qariah differ in 3 places: (a) Qariah does not guard `removeItem`; (b) Qariah sends `persist-write-suppressed` and a deferral breadcrumb; (c) Qariah's replay is a merge. Do not delete `hydrationGuardedStorage.ts` before SHL-U5 has a home.
6. **Possible Qariah bug (not divergence).** `isOnboarded()` returns `false` when the AsyncStorage read throws. In the QARIAHV2-20 read-failure case (a wake before the first unlock, a full disk), an onboarded user is sent to `/onboarding`.
7. **Weak keeps.** `useTrendingReciters` (154 lines + test) sits behind a row that is off by owner decision. Keep it only if the owner plans to turn it on again. `useRecitersVersion` and `liveCatalogSignal` have one consumer each. The asset proxy (S15) depends on a go-live decision that has been open since Sprint 28.
8. **SHL-S2 (most-played):** the hook does work on each Listen render for a row that has been off for about 5 months. Unless the owner objects, delete it rather than move it.
9. **Cross-area files that I used but do not own:** `services/diagnostics/qariahSentryOptions.ts` (U4, U17; its hard-coded `'com.qariah.app'` release fallback is a possible REVERT for the seams agent, because upstream's guard is already safe), `services/closeSheetsBeforeLink.ts` (U11), `app/mushaf.tsx` (U12), `services/audio/ExpoAudioProvider.tsx` (U15), `modules/qariah-boot-splash/` and `withNonBlockingSplash.js` (U10), `components/RecitersView.tsx` (S2).
10. **Upstream changes on these files since July** that overlap Qariah: `32391cf9` (`bootApp`, adopted); `fca03eed`/`0fa659fe` (the restore yields to a launch link, which Qariah partly duplicates, see S8); `9ae92be6` (analytics ready listeners, a different answer to "capture before connect"). No upstream commit fixes U1, U2, U3, U4, U9 or U14.
11. **I could not open** `DIVERGENCE_LEDGER.md` by rule. One `git grep` printed 3 ledger lines about the asset proxy. I did not use them for a verdict.
