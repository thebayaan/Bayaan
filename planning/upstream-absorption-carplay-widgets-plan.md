# Upstream absorption plan: CarPlay, Android Auto and native widgets (Bayaan #334–#338)

Written 2026-10-12 (ops session, not a sprint). For the next sprint that scopes an upstream absorption.
TECH_DEBT **#226** (Pass A), **#240** (Pass B), **#241** (the upstream asks). Carryover pointer: `HANDOFF.md`.

## 1. Summary

On 2026-10-12 Osman (Bayaan maintainer) tagged @omar-zarka on Bayaan #334: a stack of native features is
landing on `upstream/develop`. It is the largest upstream change since the SDK 56 absorption: about 61k
added lines and 355 new files. Fork model (ADR-0001): Qariah inherits upstream features by default, so we
plan to absorb it, on purpose, in its own sprint.

**Recommendation:**

1. **First, land PR #507** (the ANR hotfix v2 port, hard-rule #16). It edits `app/_layout.tsx`, the file
   upstream rewrote. Its code merges cleanly; it still owes both boot gates.
2. **Pass A = TECH_DEBT #226:** absorb `upstream/develop` up to `8504298b` (just before CarPlay). That is
   the existing drift; it has nothing to do with CarPlay.
3. **Ask upstream for four multi-tenant seams (#241)**, before Pass B if possible, so that Qariah takes
   seams instead of patching native code.
4. **Pass B = TECH_DEBT #240:** absorb the whole CarPlay + widgets stack in ONE merge, after #338 merges
   upstream. It needs its own sprint with an internal verification beta.

Do not merge a weekly `upstream-sync` PR (or act on an `upstream-sync needed` issue, #519 / #547 and the
ones after them) that contains `c2ece1e2` or later without following this plan.

## 2. What upstream shipped

| Bayaan PR | What | State (2026-10-12) | Head |
|---|---|---|---|
| [#337](https://github.com/thebayaan/Bayaan/pull/337) | CarPlay + Android Auto (system templates, Siri `INPlayMediaIntent`, headless Android Auto JS root) | **Merged** to `develop` (`e2d17f94`) | — |
| [#334](https://github.com/thebayaan/Bayaan/pull/334) | Widgets phase 1a: Continue Listening widget, the `modules/bayaan-widgets` bridge, `@bacons/apple-targets` | **Merged** to `develop` (`c2ece1e2`) | — |
| [#335](https://github.com/thebayaan/Bayaan/pull/335) | Widgets 1b: Quick Surah, Pinned Reciter, Ayah of the Day, Continue Reading, Tasbeeh, Lock Screen | Open (base `develop`) | `4104d2c6` |
| [#336](https://github.com/thebayaan/Bayaan/pull/336) | Live Activity, Dynamic Island, iOS 18 controls, Siri/Shortcuts (`plugins/withAppShortcuts.js`) | Open (stacked on #335) | `1d45260e` |
| [#338](https://github.com/thebayaan/Bayaan/pull/338) | Widgets 3: Recently Played, Library, Bedtime, Spotlight, Adhkar, Hijri, Occasion, Bayaan Now | Open (stacked on #336) | `b87bfa92` |

Size: #337 + #334 = 197 files, +27k lines. #335–#338 = 223 files, +34k lines.

Quality signals (from the PR pages): **no reviews on any of the five PRs**. They were tested on simulators
and emulators only. The authors' own checklists leave real phones, real car head units and Android Auto
DHU unchecked. Android widget card rendering was not verified on a device.

Platform facts:

- Same Expo `^56.0.5` / RN `0.85.3` as `qariah-main`: no SDK bump.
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
| `c2ece1e2` (develop now: + #337 + #334) | **48** (+13) |
| `b87bfa92` (#338 head = the whole stack) | **49** (+1) |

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

Added by #337 + #334 (13): `app.config.js`, `app/_layout.tsx`, `components/hero/{ContinueReadingHero,RandomRecitationHero}.tsx`,
`ios/Bayaan/Info.plist`, `ios/Podfile.lock`, `ios/Qariah.xcodeproj/project.pbxproj`, `scripts/generate-surah-og-images.ts`,
`services/AppInitializer.ts`, `services/audio/{ExpoAudioProvider.tsx,ExpoAudioService.ts,LockScreenService.ts}`,
`services/player/utils/restoreSession.ts`.

Added by #335–#338 (1): `ios/Qariah/BayaanAppShortcuts.swift` (directory-rename detection put upstream's
`ios/Bayaan/BayaanAppShortcuts.swift` under `ios/Qariah/`).

Re-size at kickoff with a throwaway merge (S39/S40 rule); triage-bot counts under-report.

## 4. Prerequisites and order

| # | Step | Gate to start | Owner |
|---|---|---|---|
| P0 | Land PR #507 (ANR v2 port) | Run its Android + iOS release boot gates (≥ 15 GB free disk) | Sprint or session |
| P1 | Pass A (TECH_DEBT #226) | — | Sprint |
| P2 | Multi-tenant asks on Bayaan #334 (§8): **posted 2026-10-12**; open the upstream PRs if Osman prefers | Osman's answer | Owner / session with write access to `thebayaan/Bayaan` |
| P3 | Pass B (TECH_DEBT #240) | #338 merged on `upstream/develop` **and** P0 + P1 done. Prefer: §8 asks merged upstream | Sprint |
| O1 | Apple CarPlay audio entitlement | **Requested by the owner 2026-10-12.** Apple grants it; it is not self-serve. Until granted, pass `carPlayAudioEntitlement: false` | Owner |
| O2 | Siri capability on the App ID (self-serve) | Decide: enable, or `siri: false` | Owner |
| O3 | App IDs `com.qariah.app.widget` and `com.qariah.app.beta.widget` with App Group `group.com.qariah.app` | Before the first Pass B archive | Owner (automatic signing may create them) |
| O4 | Android Auto Play Console opt-in | **Not during Pass B.** Opting in makes every production release go through a blocking car-quality review | Owner, later |
| O5 | Product: which widgets Qariah ships (see §6 B5) | Before Pass B scope is final | Owner |

How to check P3's trigger: `git fetch upstream develop && git log --first-parent --oneline upstream/develop | grep -E '#33[568]'`.

## 5. Pass A (TECH_DEBT #226)

#226 already holds the detail (RFC-018 type conflict, `mushafSettingsStore` persist v17, one toggle,
`keyboardShouldPersistTaps`). Merge `8504298b`, not `upstream/develop`, so Pass A stays free of CarPlay.
MERGE commit, never squash (S41). Internal verification beta (S29). Close the duplicate
`upstream-sync needed` issues (#282–#547 and any later) that Pass A covers.

## 6. Pass B (TECH_DEBT #240): stories

### B1. The merge

- Merge the stack in one merge commit (`upstream/develop` once #338 is in). Never squash (S41).
- **iOS native: regenerate, don't hand-merge** (S40): `expo prebuild --platform ios` with `LANG=en_US.UTF-8`
  (S40). `@bacons/apple-targets` generates the widget target from `targets/widgets/`. Then verify each
  Qariah customization survived: the OAuth callback scheme strip (#207: the shipped IPA has only `qariah`
  and `exp+qariah`), App Group, Sentry build phase, icons, ShareExtension, and the new items (widget
  target, scene manifest, entitlements).
- `ios/Bayaan/Info.plist`: Qariah uses `ios/Qariah/`; drop upstream's path. `BayaanAppShortcuts.swift`:
  `plugins/withAppShortcuts.js` places it; check it lands in the Qariah app target.
- `app.config.js` (modify/delete conflict): Qariah owns `app.config.ts`; keep it. Port by hand:
  `ios.appleTeamId`, `infoPlist.BayaanAppGroup: group.<bundle id>`, `infoPlist.NSSupportsLiveActivities`,
  plugins `'@bacons/apple-targets'`, `['./plugins/withBayaanCar.js', {carPlayAudioEntitlement, siri}]`
  (decisions O1/O2), `'./plugins/withAppShortcuts.js'`. Upstream's `IOS_BUNDLE_ID` env maps to
  `branding.bundleId.ios`.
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

### B3. Branding (hard-rule #4)

Swift, Kotlin and XML carry user-visible "Bayaan". If the §8 seams are merged upstream, wire Qariah's
values through them. If not, these are the fallbacks:

| Item | Where | Fallback if no upstream seam |
|---|---|---|
| **Widget deep links `bayaan://…`** (29 sites) | `targets/widgets/**`, `modules/bayaan-widgets/android/**` (`ui/WidgetUi.kt` `deepLink()` sets the package) | **Blocker.** On Android the tap targets our own package with a scheme we don't handle, so it does nothing. iOS behaviour is unverified. Never add `bayaan` to Qariah's schemes (it collides with the real Bayaan app). Patch the scheme and record a DIVERGENCE_LEDGER row, or hold the widgets until the seam lands. |
| Car empty state "Open Bayaan on your phone…", Android Auto root title "Bayaan", car notification title + channel "Bayaan car" | `modules/bayaan-car/ios/CarTemplateBuilder.swift`, `android/.../CarBrowseTree.kt`, `CarRequestGate.kt`, `BayaanLibraryService.kt` | Patch + ledger row |
| Widget "Open Bayaan" text, Lock Screen "Bayaan", Hijri fallback "Bayaan", iOS gallery name "Bayaan Now" | `targets/widgets/**`, `modules/bayaan-widgets/android/**` | Android widget labels are string resources in `modules/bayaan-widgets/android/src/main/res/values/strings.xml`; override them in the app's own resources (the app wins). iOS: patch + ledger row |
| Bayaan starburst mark | `targets/widgets/BayaanMark.swift`, `modules/bayaan-widgets/android/src/main/res/drawable/bayaan_mark.xml` | Replace with the Qariah mark (patch + ledger row) |
| Surah artwork from Bayaan's CDN | CarPlay: `branding.surahArtworkCdnBase` (new optional field). Widgets: hardcoded in `services/widgets/artworkNames.ts` + native defaults | Mirror the tiles to Qariah's R2 and set `surahArtworkCdnBase`. Widgets keep hotlinking until upstream reads the same field. The upstream `.d.ts` comment's default (`og-images/surah/`) differs from the code (`assets/car/surah/`) |

Already fine, no action: App Group and extension bundle id derive from the bundle id; the Android Auto
artwork provider authority is `${applicationId}.bayaancar.artwork`; widget pickers and the spotlight
read the live `RECITERS` catalog at runtime (`services/widgets/buildCatalog.ts`); Siri phrases use
`.applicationName`. The car artwork generator (`scripts/generate-surah-og-images.ts --car`) hides the
Bayaan wordmark (code read; the images themselves were not viewed).

### B4. Branding lint

- `.github/workflows/branding-conformance.yml` scans only `.ts/.tsx/.js/.jsx`. On the stack it reports
  about 100 identifier hits (module names such as `BayaanWidgets`, `BayaanCar`). Allowlist
  `modules/bayaan-`, `plugins/withBayaanCar.js`, `plugins/withAppShortcuts.js`, `services/car/`,
  `services/widgets/`, `targets/widgets/expo-target.config.js`, the same way `packages/bayaan-` is.
- Add a check for user-visible string literals in `.swift`, `.kt` and `.xml` under `modules/` and
  `targets/` (identifiers excluded), so the B3 strings cannot come back unnoticed.

### B5. Feature flags vs widgets (owner decision O5)

Upstream widgets and car code do not read `config/featureFlags.ts`. Qariah hides `adhkar` and
`ambientAudioOverlay`, yet the stack ships the Adhkar widget, Tasbeeh (adhkar list), Bayaan Now (picks
adhkar by time of day, deep-links to `adhkar`) and Bedtime's ambient sound. Android declares its 16
receivers (14 widget providers) in `modules/bayaan-widgets/android/src/main/AndroidManifest.xml`, so they
ship once the module autolinks; `app.config.ts` cannot switch them off. On iOS all widgets ship in one bundle.

Options: (a) wait for the upstream per-widget switch (§8 ask 3); (b) Android: disable the receivers of
hidden features at runtime (`PackageManager.setComponentEnabledSetting`) or with a manifest
`tools:node="remove"`; iOS: patch the widget bundle (ledger row); (c) ship them all. Recommend (a), with
(b) as the fallback.

### B6. Verification

- Tier 1: `tsc`, Jest (upstream adds about 400 tests; keep the react single-instance `moduleNameMapper`
  pin, S40), prettier with the pinned binary, branding (with B4), URL leaks.
- Upstream raised the CI tsc heap to 8 GB (`lint.yml`); check Qariah's `lint.yml` typecheck job.
- **Tier-2 RELEASE boot gate on both platforms** (hard-rule #5). Plus this regression list:
  - deep links `qariah://…`, share intent, **QF sign-in on iOS and Android** (scene lifecycle change);
  - background audio, lock screen controls, cold-start TTI on a RELEASE build (hard-rule #15);
  - the ANR telemetry still fires after the re-home: `cold_start_began` with the #507 props,
    `boot_splash_flag_resolved`, `boot_risk_enrolled`, `splash_stalled`;
  - add each widget on the Pixel 3 and on a TestFlight iPhone; tap each one (deep links, B3);
  - Live Activity starts and ends; iPad refuses a second phone scene;
  - CarPlay Simulator once O1 is granted; Android Auto DHU is optional (O4 is later).
- Internal verification beta on both platforms (S29). Run `stamp-fixed-in.mjs` as usual.

### B7. Documentation

DIVERGENCE_LEDGER rows for every patch from B3/B5; TECH_DEBT rows for deferred items; close the
`upstream-sync needed` issues the merge covers.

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

## 8. Upstream asks (TECH_DEBT #241)

**Posted on Bayaan #334 by @omar-zarka on 2026-10-12.** Wait for Osman's answer (seams upstream, or
PRs from Qariah) before Pass B; record it in TECH_DEBT #241. The text as posted:

> Thanks for the heads-up, Osman. Qariah will absorb the stack once #338 lands. A few multi-tenant asks, happy to send PRs for any of them:
> 1. **Deep-link scheme:** widgets hardcode `bayaan://` (Swift + Kotlin). A fork with its own scheme gets dead widget taps on Android. Could the scheme come from config (an Info.plist key like `BayaanAppGroup`, and a manifest placeholder on Android)?
> 2. **Brand in native code:** user-visible "Bayaan" literals (car empty state, Android Auto root title, car notification + channel name, widget "Open Bayaan", Lock Screen "Bayaan", "Bayaan Now", the Hijri fallback) could read the app display name. The starburst (`BayaanMark.swift`, `bayaan_mark.xml`) could become an asset a fork can replace.
> 3. **Per-widget on/off:** widgets and car don't read feature flags. A per-widget list in config that both the iOS widget bundle and the Android receivers honour would let forks drop features they hide (we hide adhkar and ambient audio).
> 4. **Artwork:** widgets could follow `branding.surahArtworkCdnBase` like CarPlay (`services/widgets/artworkNames.ts` hardcodes it). Small catch: the `.d.ts` says the default is `og-images/surah/`, the code uses `assets/car/surah/`.

If Osman wants Qariah to send them: one small PR per ask, fork-first is not possible (the code is not
on `qariah-main` yet), so build them on `upstream/develop`, with both-platform build evidence, and run
`scripts/rfc-leak-check.sh` before each push. Ask 3 changes a shape forks depend on: doc-first RFC
(S15 rule, `qariah-rfc-author` skill).

## 9. Risks and open questions

| Risk | Mitigation |
|---|---|
| Scene lifecycle breaks deep links, share intent or OAuth on iOS | B6 regression list; verify on a TestFlight build |
| Boot instrumentation lost in the `bootApp()` move | §7 checklist; assert the events in B6 |
| Upstream code is unreviewed and only simulator-tested | Internal beta + device checks before any production release from `qariah-main` |
| Android widgets dead (scheme) or off-brand | §8 asks 1–2, else B3 fallbacks; do not ship Android widgets with `bayaan://` |
| Hotlinking Bayaan's CDN | R2 mirror + `surahArtworkCdnBase` |
| Android Auto review blocks production | Do not opt in (O4) until the feature is device-tested |

Not verified on 2026-10-12: what iOS does with a widget URL whose scheme the app does not register; the
car artwork images themselves (the session's network blocked the CDN); whether Qariah's App ID already
has Siri; Android Auto visibility without the opt-in (Google's docs imply it is hidden but don't say so).

## 10. References

- Bayaan PRs: [#334](https://github.com/thebayaan/Bayaan/pull/334), [#335](https://github.com/thebayaan/Bayaan/pull/335), [#336](https://github.com/thebayaan/Bayaan/pull/336), [#337](https://github.com/thebayaan/Bayaan/pull/337), [#338](https://github.com/thebayaan/Bayaan/pull/338)
- Qariah: PR [#507](https://github.com/omar-zarka/qariah-v2/pull/507), PR [#471](https://github.com/omar-zarka/qariah-v2/pull/471), TECH_DEBT #223 / #226, `planning/anr-hotfix-v2-plan.md` (hotfix branch)
- Apple: [Requesting CarPlay entitlements](https://developer.apple.com/documentation/carplay/requesting-carplay-entitlements); extension bundle-id prefix rule ([forum](https://developer.apple.com/forums/thread/700818))
- Google: [Distribute to cars](https://developer.android.com/training/cars/distribute) (form-factor opt-in, review per track); [library resource priority](https://developer.android.com/studio/projects/android-library) (app resources override library resources)
