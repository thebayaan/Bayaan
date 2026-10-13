# Upstream absorption plan: CarPlay, Android Auto and native widgets (Bayaan #334–#338, #343)

Written 2026-10-12 (ops session, not a sprint); updated the same day after the whole stack and the fork
seams (Bayaan #343, RFC-021) merged on `upstream/develop`. For the next sprint that scopes an upstream absorption.
TECH_DEBT **#226** (Pass A), **#240** (Pass B), **#242** (Pass C: Expo SDK 57 + Arabic/RTL, which landed
upstream on 2026-10-13). The upstream asks (#241) are resolved. Carryover pointer: `HANDOFF.md`.

## 1. Summary

On 2026-10-12 Osman (Bayaan maintainer) tagged @omar-zarka on Bayaan #334 about a stack of native
features for `upstream/develop`. By the end of that day the whole stack was merged (`develop` tip
`2ad8a5ee`): CarPlay + Android Auto, 18 widget surfaces, Live Activity, iOS 18 controls and Siri
shortcuts. It also includes **#343**, which adds the four fork seams Qariah asked for (§8). From the
pre-CarPlay point it is 412 files, +62.7k lines: the largest upstream change since the SDK 56 absorption.
Fork model (ADR-0001): Qariah inherits upstream features by default, so we absorb it, on purpose, in its own sprint.

**Recommendation:**

1. **First, land PR #507** (the ANR hotfix v2 port, hard-rule #16). It edits `app/_layout.tsx`, the file
   upstream rewrote. Its code merges cleanly; it still owes both boot gates.
2. **Pass A = TECH_DEBT #226:** absorb `upstream/develop` up to `8504298b` (just before CarPlay). That is
   the existing drift; it has nothing to do with CarPlay.
3. **Pass B = TECH_DEBT #240:** absorb `develop` up to **`fca03eed`** (the whole stack + #343 + #331,
   still Expo SDK 56) in ONE merge. It needs its own sprint with an internal verification beta. Upstream
   is no longer a blocker: the gate is steps 1 and 2. Qariah sets config for the seams; the only native
   patch expected is the Xcode 26.5 CarPlay compile fix (§6 B1).
4. **Pass C = TECH_DEBT #242:** absorb the rest of `develop`: Expo SDK 57 (Bayaan #345) and Arabic
   localization + RTL (Bayaan #349). Separate sprint after Pass B; do not fold it into Pass B (§6b).

Do not merge a weekly `upstream-sync` PR (or act on an `upstream-sync needed` issue, #519 / #547 and the
ones after them) that contains `e2d17f94` or later without following this plan.

## 2. What upstream shipped

| Bayaan PR | What | Merge commit on `develop` |
|---|---|---|
| [#337](https://github.com/thebayaan/Bayaan/pull/337) | CarPlay + Android Auto (system templates, Siri `INPlayMediaIntent`, headless Android Auto JS root) | `e2d17f94` |
| [#334](https://github.com/thebayaan/Bayaan/pull/334) | Widgets 1a: Continue Listening, the `modules/bayaan-widgets` bridge, `@bacons/apple-targets` | `c2ece1e2` |
| [#335](https://github.com/thebayaan/Bayaan/pull/335) | Widgets 1b: Quick Surah, Pinned Reciter, Ayah of the Day, Continue Reading, Tasbeeh, Lock Screen | `87551388` |
| [#336](https://github.com/thebayaan/Bayaan/pull/336) | Live Activity, Dynamic Island, iOS 18 controls, Siri/Shortcuts (`plugins/withAppShortcuts.js`) | `f5577a10` |
| [#338](https://github.com/thebayaan/Bayaan/pull/338) | Widgets 3: Recently Played, Library, Bedtime, Spotlight, Adhkar, Hijri, Occasion, Bayaan Now | `cd7b6f33` |
| [#343](https://github.com/thebayaan/Bayaan/pull/343) | Fork seams (RFC-021, `docs/rfcs/021-native-widget-seams.md`): scheme, name + mark, per-widget list, artwork base (`plugins/withBayaanWidgets.js`, `config/nativeWidgets.config.js`) | `2ad8a5ee` |

All merged 2026-10-12. Then, on top of the stack:

| Bayaan PR | What | Merge commit | Pass |
|---|---|---|---|
| [#331](https://github.com/thebayaan/Bayaan/pull/331) | Mushaf line justification (16 files, `services/mushaf/`) | `fca03eed` (2026-10-12) | B |
| [#345](https://github.com/thebayaan/Bayaan/pull/345) | **Expo SDK 56 → 57**: `expo ^57.0.28`, RN `0.86.3`, reanimated 4.5.1, Expo Router 57; native folders regenerated with prebuild; removes `patches/expo-modules-autolinking+56.0.13.patch`; six new no-op config plugins; drops the direct `@react-navigation/*` deps. Reviewed and approved by osmansaeday; iOS archive + Android debug build checked. Audio, deep links, QF OAuth, share intent, CarPlay and widgets **not exercised**. | `a681e623` (2026-10-13) | C |
| [#349](https://github.com/thebayaan/Bayaan/pull/349) | **Arabic localization + RTL** (266 files, +12k): `i18n/` with en/ar locales, `expo-localization`, `intl-pluralrules`, IBM Plex Sans Arabic, mirrored navigation, Arabic reciter names and search. Also carries the CarPlay Xcode 26.5 compile fix (`CarTemplateBuilder.swift`). Android visual validation was incomplete at merge; a reviewer found English reciter names in the Arabic mushaf picker. | `6d0e9807` (2026-10-13) | C |

Quality signals (from the PR pages): **no reviews on any of the six PRs**. They
were tested on simulators and emulators only. The authors' own checklists leave real phones, real car
head units and Android Auto DHU unchecked. Android widget card rendering was not verified on a device.

Platform facts:

- Up to `fca03eed` (Pass B): same Expo `^56.0.5` / RN `0.85.3` as `qariah-main`, so no SDK bump. The
  SDK 57 bump arrives with Pass C.
- New deps: `@bacons/apple-targets` `5.0.0`; `bayaan-widgets` (`file:./modules/bayaan-widgets`).
  `modules/bayaan-car` autolinks as a local module.
- `package.json` `main` changes from `expo-router/entry` to `entry.ts` (registers the Android Auto
  headless root and its keep-alive task). Take it.
- The iOS widget extension has `deploymentTarget: '17.0'`. The app stays at 16.4; widgets are simply absent on 16.x.
- iOS switches to the scene lifecycle: `plugins/withBayaanCar.js` adds `UIApplicationSceneManifest`
  (`PhoneSceneDelegate`, `CarPlaySceneDelegate`), sets `UIApplicationSupportsMultipleScenes`, and replaces
  the AppDelegate window block. **Qariah's `ios/Qariah/AppDelegate.swift` window block matches the
  plugin's `ORIGINAL_WINDOW_BLOCK` exactly** (checked 2026-10-12), so the plugin applies.
- Upstream moved the boot sequence out of `app/_layout.tsx` into `services/appBoot.ts` (`bootApp()`,
  run-once, shared with the Android Auto root). Same steps (audio init, `getAllReciters`,
  `appInitializer.initialize`, `restoreSession`), new home.

## 3. Trial merge (sized 2026-10-12)

`git merge-tree --write-tree` of each upstream point into `qariah-main` `aff16bee`:

| Merge up to | Conflicted files |
|---|---|
| `8504298b` (develop just before CarPlay) | **35**: Pass A |
| `2ad8a5ee` (develop tip: the whole stack + #343) | **49** (+14 for Pass B) |

Pass A conflicts (35): `.github/workflows/test.yml`, `.gitignore`, `app/(tabs)/(c.collection)/collection/notes.tsx`,
`app/mushaf.tsx`, `components/MushafSettingsContent.tsx`, `components/cards/SurahCard.tsx`,
`components/mushaf/AyahCommunityReflections.tsx`, `components/mushaf/main.tsx`,
`components/mushaf/reading/ReadingPageView.tsx`, `components/mushaf/skia/ContinuousMushafView.tsx`,
`components/mushaf/skia/SkiaPage.tsx`, `components/player/v2/FloatingPlayer/index.tsx`,
`components/player/v2/MiniPlayer/index.tsx`, `components/player/v2/PlayerContent/QuranView/{SkiaVerseText,VerseItem,index}.tsx`,
`components/screens/TranslationsContent.tsx`, `components/sheets/{VerseActionsSheet,VerseNoteSheet,sheets}.tsx`,
`components/sheets/verse-actions/{CommunityReflectionsContent,NoteContent,ShareContent,WBWContent}.tsx`,
`config/branding.{js,d.ts}`, `package.json`, `package-lock.json`, `services/player/store/playerStore.ts`,
`store/__tests__/verseAnnotationsStore.test.ts`, `store/{mushafPlayerStore,mushafSettingsStore,timestampStore,verseAnnotationsStore}.ts`,
`types/verse-annotations.ts`. Several are Qariah's own fixes that Bayaan merged (#314, #315, #316, #306, #292).

Added by Pass B (14): `app.config.js`, `app/_layout.tsx`, `components/hero/{ContinueReadingHero,RandomRecitationHero}.tsx`,
`ios/Bayaan/Info.plist`, `ios/Podfile.lock`, `ios/Qariah.xcodeproj/project.pbxproj`, `scripts/generate-surah-og-images.ts`,
`services/AppInitializer.ts`, `services/audio/{ExpoAudioProvider.tsx,ExpoAudioService.ts,LockScreenService.ts}`,
`services/player/utils/restoreSession.ts`, and `ios/Qariah/BayaanAppShortcuts.swift` (directory-rename
detection put upstream's `ios/Bayaan/BayaanAppShortcuts.swift` under `ios/Qariah/`).

Later the same day `develop` moved to `fca03eed`: Bayaan #331 (Mushaf line justification, 16 files in
`services/mushaf/` and tests). Re-sized: still **49**, the same list, so #331 rides Pass B with no new conflict.

On 2026-10-13 `develop` moved to `6d0e9807` (#345 SDK 57 + #349 Arabic/RTL). Merging the tip into
`qariah-main` `aff16bee` gives **83** conflicting files (+34 for Pass C): `app/(tabs)/_layout.tsx`,
`app/(tabs)/(a.home)/_layout.tsx`, `app/(tabs)/(a.home)/reciter/browse.tsx`, `app/(tabs)/(b.search)/_layout.tsx`,
`app/(tabs)/(c.collection)/{index,collection/uploads}.tsx`, `app/(tabs)/(d.settings)/{_layout,about,credits,default-reciter,index}.tsx`,
`components/{ErrorBoundary,RecitersView,SurahItem,SurahsView}.tsx`, `components/browse/{BrowseReciters,BrowseSurahs,FilterModal}.tsx`,
`components/cards/RewayatCard.tsx`, `components/collection/SectionHeader.tsx`, `components/hero/BrowseAllHero.tsx`,
`components/modals/{WhatsNewModal,WhatsNewOnboarding/index}.tsx`, `components/player/v2/PlayerContent/{QueueList,TrackInfo,QuranView/WBWVerseView}.tsx`,
`components/reciter-profile/{ReciterProfile,components/ReciterHeader/index}.tsx`, `components/system-playlist/SystemPlaylistHeader.tsx`,
`components/tablet/TabletSidebar.tsx`, `data/onboardingPages.ts`, `ios/ShareExtension/PrivacyInfo.xcprivacy`,
`services/dataService.ts`, `store/adhkarSettingsStore.ts`. Many are Qariah hot files: `RecitersView.tsx`,
`ReciterProfile.tsx` (S24 rule #4 recurrence site, the "DO NOT DROP" single-tab gate), the tab layout,
Settings/About/Credits and `dataService.ts` (`DATA_VERSION`). That is why Pass C is its own sprint.

Re-size at kickoff with a throwaway merge (S39/S40 rule); triage-bot counts under-report.

## 4. Prerequisites and order

| # | Step | Gate to start | Owner |
|---|---|---|---|
| P0 | Land PR #507 (ANR v2 port) | Run its Android + iOS release boot gates (≥ 15 GB free disk) | Sprint or session |
| P1 | Pass A (TECH_DEBT #226) | — | Sprint |
| P2 | ~~Multi-tenant asks~~ **Done:** posted on Bayaan #334, delivered in Bayaan #343 (§8) | — | — |
| P3 | Pass B (TECH_DEBT #240), merge `fca03eed` | P0 + P1 done | Sprint |
| P4 | Pass C (TECH_DEBT #242), merge `develop` from `a681e623` on (SDK 57 + Arabic/RTL) | P3 done and its internal beta healthy | Sprint |
| O7 | ~~Ship the Arabic UI and RTL from #349?~~ **Decided 2026-10-13 (owner): yes.** Pass C includes the Qariah i18n work in §6b | — | — |
| O8 | Arabic reciter names for the 67 catalog reciters (exact spelling), and a native-speaker review of the Qariah Arabic copy | Before the Pass C beta | Owner / curator |
| O9 | Optional: localize the app's display name (home-screen label) and store listing in Arabic | Before an Arabic release | Owner |
| O1 | Apple CarPlay audio entitlement | **Requested by the owner 2026-10-12.** Apple grants it; it is not self-serve. Until granted, pass `carPlayAudioEntitlement: false` | Owner |
| O2 | Siri capability on the App ID (self-serve) | Decide: enable, or `siri: false` | Owner |
| O3 | App IDs `com.qariah.app.widget` and `com.qariah.app.beta.widget` with App Group `group.com.qariah.app` | Before the first Pass B archive | Owner (automatic signing may create them) |
| O4 | Android Auto Play Console opt-in | **Not during Pass B.** Opting in makes every production release go through a blocking car-quality review | Owner, later |
| O5 | Product: which widget surfaces Qariah ships (`config/nativeWidgets.config.js`, §6 B5) | Before Pass B scope is final | Owner |
| O6 | Qariah brand mark as a single-colour vector (PDF/SVG for iOS, a 600 × 500 vector drawable for Android) | Before B3 | Owner / design |

Pass B merges exactly `fca03eed`. Before Pass C, list what landed after the last absorbed point:
`git fetch upstream develop && git log --first-parent --oneline fca03eed..upstream/develop`
(on 2026-10-13: `a681e623` #345, `6d0e9807` #349).

## 5. Pass A (TECH_DEBT #226)

#226 already holds the detail (RFC-018 type conflict, `mushafSettingsStore` persist v17, one toggle,
`keyboardShouldPersistTaps`). Merge `8504298b`, not `upstream/develop`, so Pass A stays free of CarPlay.
MERGE commit, never squash (S41). Internal verification beta (S29). Close the duplicate
`upstream-sync needed` issues (#282–#547 and any later) that Pass A covers.

## 6. Pass B (TECH_DEBT #240): stories

### B1. The merge

- Merge exactly `fca03eed` in one merge commit, not the `develop` tip (the tip carries SDK 57: Pass C).
  Never squash (S41).
- **Xcode 26.5 compile fix:** at `fca03eed`, `modules/bayaan-car/ios/CarTemplateBuilder.swift` (~L473)
  calls `CPThumbnailImage.maximumImageSize`, which exists only in the iOS 27 SDK, so the app does not
  compile with Xcode 26.5 (Bayaan #345 "known issues"). Check `xcodebuild -version` on the Mac. On Xcode
  26.x, port the 13-line fix from Bayaan #349 (`6d0e9807`, uses `CPListImageRowItemCardElement.maximumImageSize`
  only) and record it in DIVERGENCE_LEDGER as temporary; Pass C absorbs the same change and retires it.
- **Native trees: regenerate, don't hand-merge** (S40): `expo prebuild --platform ios` with `LANG=en_US.UTF-8`
  (S40). `@bacons/apple-targets` generates the widget target from `targets/widgets/`, and
  `plugins/withBayaanWidgets.js` writes the seam values (below). Then verify each Qariah customization
  survived: the OAuth callback scheme strip (#207: the shipped IPA has only `qariah` and `exp+qariah`),
  App Group, Sentry build phase, icons, ShareExtension, and the new items (widget target, scene
  manifest, entitlements). Android: the same prebuild pass for the plugin output. Where a native file is
  kept by hand, mirror the RFC-021 values as #343 lists them: `BayaanURLScheme` in the app Info.plist,
  `BAYAAN_URL_SCHEME` in both `BayaanWidgetsExtension` build configurations, `SWIFT_ACTIVE_COMPILATION_CONDITIONS`
  on the widget target, and `bayaan_widgets_url_scheme` + the widget booleans in
  `android/app/src/main/res/values/bayaan_widgets.xml`.
- `ios/Bayaan/Info.plist`: Qariah uses `ios/Qariah/`; drop upstream's path. `BayaanAppShortcuts.swift`:
  `plugins/withAppShortcuts.js` places it; check it lands in the Qariah app target.
- `app.config.js` (modify/delete conflict): Qariah owns `app.config.ts`; keep it. Port by hand:
  `ios.appleTeamId`, `infoPlist.BayaanAppGroup: group.<bundle id>`, `infoPlist.NSSupportsLiveActivities`,
  plugins `'@bacons/apple-targets'`, `['./plugins/withBayaanCar.js', {carPlayAudioEntitlement, siri}]`
  (decisions O1/O2), `'./plugins/withAppShortcuts.js'`, `'./plugins/withBayaanWidgets.js'`. Upstream's
  `IOS_BUNDLE_ID` env maps to `branding.bundleId.ios`. `name` and `scheme` already come from branding;
  the plugin takes the FIRST entry of `scheme`, which is `branding.urlScheme` (`qariah`), not the OAuth
  callback scheme (checked in `resolveScheme`, 2026-10-12). Keep that order.
- `package.json`: take `main: entry.ts`, the two deps and the widget scripts. Regenerate the lockfile
  with the repo tooling; never `--no-package-lock` (S42).
- Boot path (`app/_layout.tsx`, `services/appBoot.ts`, `AppInitializer.ts`, `restoreSession.ts`,
  `ExpoAudio*`, `LockScreenService.ts`): see §7. This is the riskiest resolution in the merge.
- Heroes: Qariah divergences in `ContinueReadingHero` / `RandomRecitationHero` stay. The Random
  Recitation hero now calls upstream's `pickRandomRecitations` (same behaviour).
- After the merge: grep merged config objects for duplicate keys (S23/S26 rule).

### B2. iOS release tooling

- `scripts/ios-archive.sh --beta` rewrites only the app and share-extension bundle ids (around L216 and
  L453–460). Add the widget: `com.qariah.app.widget` → `com.qariah.app.beta.widget`. Without it Xcode
  rejects the archive: an extension's bundle id must start with the parent app's id.
- Check `--public-beta` (prod bundle id) still works with the extension.
- `scripts/verify-version-sync.js`: upstream added `isExtensionInfoPlistPath` for `../targets/` plists.
  Qariah's copy differs from upstream by 4 lines; merge both, then run `--fix` and the archive pre-flight.
- `ios/ExportOptions*.plist` use automatic signing; confirm `-allowProvisioningUpdates` registers the
  new App ID, or create it by hand (O3).

### B3. Branding through the RFC-021 seams (hard-rule #4)

Set config; don't patch widget sources. Each item is a config-layer override (a DIVERGENCE_LEDGER row
only where Qariah adds a file):

| Seam | Qariah action |
|---|---|
| Deep-link scheme | Nothing beyond B1: `scheme[0]` is `qariah`. Verify on device that a widget tap opens `qariah://…` (the old hardcoded `bayaan://` sites are gone on `develop`). |
| App name | Nothing: widgets, CarPlay and Android Auto read the display name / app label at runtime, and the plugin regenerates the Android "Bayaan Now" picker label. The literal `"Bayaan"` remains only as a fallback when the name cannot be read (`AppIdentity.swift`, `AppBrand.kt`, `CarBrand.*`). |
| App Intent strings | Four compile-time strings in `targets/widgets/_shared/PlaybackIntents.swift` still say "Bayaan" (Siri/Shortcuts descriptions, "Play or Pause Bayaan"). Add `Localizable.xcstrings` entries keyed by the English text with Qariah wording (new file, ledger row). |
| Brand mark | iOS: `targets/widgets/Assets.xcassets/BrandMark.imageset/` with a single-colour PDF/SVG, Preserve Vector Data (drawn as a white template in a 6:5 frame). Android: `android/app/src/main/res/drawable/bayaan_mark.xml`, a vector with a 600 × 500 viewport (overrides the library drawable by name). Needs O6. |
| Artwork | Copy the car surah tiles (`{id}.png`, `{id}-light.png`) to Qariah's R2 and set `branding.surahArtworkCdnBase` (https). Widgets and car both follow it now (`services/widgets/surahArtwork.ts`, `utils/surahArtworkBase.ts`). Until then they hotlink Bayaan's CDN. |

Still fine, no action: App Group and extension bundle id derive from the bundle id; the Android Auto
artwork provider authority is `${applicationId}.bayaancar.artwork`; widget pickers and the spotlight
read the live `RECITERS` catalog at runtime (`services/widgets/buildCatalog.ts`); Siri phrases use
`.applicationName`. Known upstream limit: Bayaan's own Share Extension keeps the `bayaan` scheme;
Qariah's `ios/ShareExtension/` has no `bayaan` reference (checked 2026-10-12), but re-check after prebuild.

### B4. Branding lint

- `.github/workflows/branding-conformance.yml` scans only `.ts/.tsx/.js/.jsx`. On the stack it reports
  about 100 identifier hits (module names such as `BayaanWidgets`, `BayaanCar`). Allowlist
  `modules/bayaan-`, `plugins/withBayaanCar.js`, `plugins/withAppShortcuts.js`, `plugins/withBayaanWidgets.js`,
  `services/car/`, `services/widgets/`, `targets/widgets/expo-target.config.js`, the same way `packages/bayaan-` is.
- Add a check for user-visible string literals in `.swift`, `.kt` and `.xml` under `modules/` and
  `targets/` (identifiers and the documented fallbacks excluded), so new brand literals are caught.

### B5. Which widgets ship (owner decision O5)

`config/nativeWidgets.config.js` (`widgets: undefined` = ship all) lists the surfaces:
`ContinueListening`, `ContinueReading`, `QuickSurah`, `PinnedReciter`, `AyahOfTheDay`, `Tasbeeh`,
`RecentlyPlayed`, `LibraryShelf`, `Bedtime`, `ReciterSpotlight`, `Adhkar`, `HijriDate`, `Occasion`,
`BayaanNow`, and iOS-only `ListeningAccessory`, `LiveActivity`, `PlaybackControl`, `PlaySurahControl`.
Feature flags apply on top (`config/nativeWidgets.js`). With Qariah's flags today: `adhkar: false`
removes Tasbeeh, Adhkar and Bayaan Now's adhkar cards; `ambientAudioOverlay: false` removes Bedtime's
ambient sound; `sleepTimer: true` keeps Bedtime; `userUploads: false` hides the car Uploads row. The file
is plain CommonJS with no imports; a change needs a native build. Setting a list = a fork-config
divergence (ledger row).

### B6. Verification

- Tier 1: `tsc`, Jest (upstream adds about 400 tests, plus plugin tests for #343; keep the react
  single-instance `moduleNameMapper` pin, S40), prettier with the pinned binary, branding (with B4), URL leaks.
- Upstream raised the CI tsc heap to 8 GB (`lint.yml`); check Qariah's `lint.yml` typecheck job.
- **Tier-2 RELEASE boot gate on both platforms** (hard-rule #5). Plus this regression list:
  - deep links `qariah://…`, share intent, **QF sign-in on iOS and Android** (scene lifecycle change);
  - background audio, lock screen controls, cold-start TTI on a RELEASE build (hard-rule #15);
  - the ANR telemetry still fires after the re-home: `cold_start_began` with the #507 props,
    `boot_splash_flag_resolved`, `boot_risk_enrolled`, `splash_stalled`;
  - add each shipped widget on the Pixel 3 and on a TestFlight iPhone; tap each one (opens Qariah, right
    screen); check the name, the Qariah mark and the artwork; check that the hidden widgets are absent;
  - Live Activity starts and ends; iPad refuses a second phone scene;
  - CarPlay Simulator once O1 is granted; Android Auto DHU is optional (O4 is later).
- Internal verification beta on both platforms (S29). Run `stamp-fixed-in.mjs` as usual.

### B7. Documentation

DIVERGENCE_LEDGER rows for the fork config (`config/nativeWidgets.config.js` list, `surahArtworkCdnBase`,
the mark assets, `Localizable.xcstrings`); TECH_DEBT rows for deferred items; close the
`upstream-sync needed` issues the merge covers.

## 6b. Pass C (TECH_DEBT #242): Expo SDK 57 + Arabic/RTL (outline)

Scope: merge `upstream/develop` from `a681e623` on (Bayaan #345 + #349, and whatever lands after). The
S40 SDK-absorption pattern applies: merge commit, regenerate native with prebuild, verify every Qariah
native customization, internal verification beta, Tier-2 release boot gate on both platforms.

- **SDK 57 (#345):** `expo ^57.0.28` (the upgrade guide warns against ≤ 57.0.8), RN `0.86.3`,
  reanimated 4.5.1, worklets 0.10.1, react-native-screens 4.26.2, Expo Router 57, `expo-share-intent ^8.0.1`.
  The autolinking patch goes away; the direct `@react-navigation/*` deps go (imports come via
  `expo-router`); six config plugins are added with no options. Re-check the RN-version rules in
  CLAUDE.md "iOS build & toolchain" / "Verification" (timer handle types, jest single-instance pin,
  TS CLI flags) against RN 0.86. Regenerate the lockfile with the repo tooling (S42).
- **Arabic + RTL (#349):** new `i18n/` with en/ar locales, `expo-localization`, `intl-pluralrules`, a
  Jest `setupFilesAfterEnv` (`test-utils/setupI18n.ts`), IBM Plex Sans Arabic aliased for Manrope
  (`i18n/fonts.ts`). It touches 34 more files that Qariah also changed (§3). Every Qariah-only
  divergence in those files must survive (diff against the sprint-commit log after the merge, S24 rule
  #4). The Arabic UI ships (O7), so the Qariah strings need keys (next bullet). The upstream locale files
  carry no "Bayaan" brand string (only the tafsir name "Tafsir Ahsanul Bayaan").
- **Qariah i18n work (owner decision 2026-10-13: ship the Arabic UI).** Upstream translates only
  upstream screens; Qariah's own UI stays English until Qariah adds keys:
  - *Qariah-only screens:* 21 `.tsx` files exist only in the fork; about 15 carry user-visible text
    (sized 2026-10-13): the verse copy/share sheets (`components/sheets/{VerseCopySheet,VerseShareSheet,SimilarVersesSheet,VerseHighlightSheet}.tsx`,
    `components/sheets/verse-actions/CopyContent.tsx`), `components/hero/{ListenTabTopGrid,RecentReadingCarousel}.tsx`,
    Settings → Your data (`app/(tabs)/(d.settings)/data.tsx`), sign-in (`app/onboarding/{index,sign-in}.tsx`,
    `app/(tabs)/(d.settings)/sign-in.tsx`), `components/auth/{SignOutConfirmModal,V1RestoreModal}.tsx`, and the
    alerts in `services/auth/AuthContext.tsx` / `services/userState/UserStateContext.tsx`.
  - *Qariah strings inside upstream files:* the divergences listed in DIVERGENCE_LEDGER that add copy
    (curated home-row titles, the battery-unrestrict prompt, the background-playback guidance, About,
    Credits, the analytics toggle, onboarding pages). Sweep them after the merge.
  - *Where the keys go:* a Qariah namespace (`i18n/locales/{en,ar}/qariah.json`), not the upstream
    locale files, so weekly syncs don't conflict on shared JSON. Ledger row for the namespace.
  - *Reciter names:* `i18n/format.ts` `getReciterDisplayName` shows `reciter.name_arabic`, then
    Bayaan's bundled `data/reciterNamesAr.json` (keyed by Bayaan reciter ids), then a name-key match,
    then the English name. Qariah's catalog (67 reciters) has no `name_arabic`, and none of its UUIDs
    match Bayaan's map (checked 2026-10-13), so Arabic mode would show every Qariah reciter in English.
    Add `name_arabic` to the catalog: an R2 catalog write (four keys, hard-rule #14, ops-console),
    the bundled `assets/data/catalog.json`, a `DATA_VERSION` bump, and ops-console support for the field
    (separate `qariah-ops-console` repo). Names come from the owner (O8).
  - *Country names:* Qariah's country cards (`components/cards/CountryCard.tsx`) need Arabic country names.
  - Claude can draft the Arabic strings; a native speaker reviews them before the beta (O8), religious
    terms especially.
- **Known upstream gaps to verify on Qariah builds:** Android RTL visual validation was incomplete at
  merge; English reciter names in the Arabic mushaf reciter picker (reviewer on #349); the iOS 27
  search tab merging into the tab row (#345); the `BayaanNowWidget` WidgetKit assertion on the iOS 26.5
  simulator (#345; check it on Pass B already).
- Device checks beyond the B6 list: switch the language to Arabic and back (reload), RTL layout on the
  Pixel 3 and an iPhone, Mushaf rendering in Arabic mode, Arabic search with Arabic/Persian digits.

## 7. ANR interaction (TECH_DEBT #223)

- **The fix is already on `qariah-main`.** `modules/qariah-boot-splash` (the non-blocking boot splash)
  and the `MainActivity` hook are there; the build flag `nonBlockingSplash` is `true`. The port report
  (`planning/anr-hotfix-v2-main-port-report.md` on the #507 branch) found the native module identical on
  both lines before v2.
- **Missing on `qariah-main`: the v2 wiring in #507.** That means the `nonblocking_splash_v2` flag
  controller, boot-risk enrolment, outcome telemetry on `cold_start_began`, and a module-scope PostHog
  client in `app/_layout.tsx`. PR #471 instruments the OLD v1 flag, which #507 removes. It is probably
  superseded; check before closing it.
- **Upstream does not contain a fix.** Bayaan still holds the splash with `expo-splash-screen`
  (`preventAutoHideAsync`, then `hideAsync`) until the boot finishes. `bootApp()` runs the same steps.
- **Pass B must re-home Qariah's boot instrumentation** from `app/_layout.tsx` into upstream's
  `services/appBoot.ts` / new `_layout.tsx`: `markBootStarted/Step/Completed`, the furthest-step record,
  `cold_start_began` (once per process), `slow-cold-start`, the deep-link watchdog, and #507's code.
  Keep `deferNonCriticalBootServices` and `lazyOpenFeatureDbs`.
- Whether `qariah-main` still has the ANR is unknown: it has never been in production. The 1.30% rate
  is vc1717 (SDK 55). The mechanism (the splash holds while JS boots slowly on low-end phones) is
  unchanged by SDK 56 and by upstream. The vc2027 A/B on the hotfix line answers whether the fix works;
  #507's telemetry answers it for `qariah-main` once a build ships.
- New background entry point: the Android Auto library service. It boots JS (the headless car root) only
  for a car controller (`BayaanLibraryService.onConnect`), so it is not a general cold-start path.

## 8. Upstream asks: resolved (TECH_DEBT #241, archived)

@omar-zarka posted four asks on Bayaan #334 on 2026-10-12: (1) the widget deep-link scheme from config,
(2) the app display name instead of "Bayaan" literals and a replaceable mark, (3) a per-widget on/off
list honoured by both platforms, (4) widget artwork through `branding.surahArtworkCdnBase`. Osman
answered the same day that "all four are in #343", and merged it (`2ad8a5ee`), with RFC-021
(`docs/rfcs/021-native-widget-seams.md`, status Proposed). Checked on `develop`: no hardcoded
`bayaan://` remains in the native widget code; the scheme comes from `scheme[0]`; widgets read
`surahArtworkCdnBase`; `config/nativeWidgets.config.js` + `config/nativeWidgets.js` hold the list and the
flag mapping. Leftovers that are fork config, not upstream asks: the four App Intent strings (B3) and
the `"Bayaan"` fallback name.

## 9. Risks and open questions

| Risk | Mitigation |
|---|---|
| Scene lifecycle breaks deep links, share intent or OAuth on iOS | B6 regression list; verify on a TestFlight build |
| Boot instrumentation lost in the `bootApp()` move | §7 checklist; assert the events in B6 |
| Upstream code is unreviewed and only simulator-tested | Internal beta + device checks before any production release from `qariah-main` |
| A seam value does not reach a native tree (hand-kept file, stale prebuild) | B1 mirror list; B6 device check of every shipped widget |
| Hotlinking Bayaan's CDN | R2 mirror + `surahArtworkCdnBase` |
| Android Auto review blocks production | Do not opt in (O4) until the feature is device-tested |
| Pass B iOS build fails on Xcode 26.5 (`CPThumbnailImage.maximumImageSize`, iOS 27 SDK only) | B1: check `xcodebuild -version`; port the #349 fix if on 26.x |
| `BayaanNowWidget` WidgetKit assertion on iOS 26.5 (seen upstream on the simulator) | B6: add Bayaan Now on a real iPhone; drop it from `config/nativeWidgets.config.js` if it crashes |
| Pass C combined with Pass B (SDK bump + ~75k lines + i18n in one merge) | Keep them separate (§1); Pass B merges exactly `fca03eed` |

Not verified on 2026-10-12: the car artwork images themselves (the session's network blocked the CDN);
whether Qariah's App ID already has Siri; Android Auto visibility without the opt-in (Google's docs
imply it is hidden but don't say so); the #343 seams on a real device (upstream tested them in plugin
unit tests and on simulators).

## 10. References

- Bayaan PRs: [#334](https://github.com/thebayaan/Bayaan/pull/334), [#335](https://github.com/thebayaan/Bayaan/pull/335), [#336](https://github.com/thebayaan/Bayaan/pull/336), [#337](https://github.com/thebayaan/Bayaan/pull/337), [#338](https://github.com/thebayaan/Bayaan/pull/338), [#343](https://github.com/thebayaan/Bayaan/pull/343), [#331](https://github.com/thebayaan/Bayaan/pull/331), [#345](https://github.com/thebayaan/Bayaan/pull/345), [#349](https://github.com/thebayaan/Bayaan/pull/349); RFC-021 at `docs/rfcs/021-native-widget-seams.md` on `upstream/develop`
- Qariah: PR [#507](https://github.com/omar-zarka/qariah-v2/pull/507), PR [#471](https://github.com/omar-zarka/qariah-v2/pull/471), TECH_DEBT #223 / #226 / #240, `planning/anr-hotfix-v2-plan.md` (hotfix branch)
- Apple: [Requesting CarPlay entitlements](https://developer.apple.com/documentation/carplay/requesting-carplay-entitlements); extension bundle-id prefix rule ([forum](https://developer.apple.com/forums/thread/700818))
- Google: [Distribute to cars](https://developer.android.com/training/cars/distribute) (form-factor opt-in, review per track); [library resource priority](https://developer.android.com/studio/projects/android-library) (app resources override library resources)
