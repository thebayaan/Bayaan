# Divergence audit — area `listen_ui` (prefix `LSN`)

- **Files in list:** 162 (36 M, 126 A, 0 D, 0 R). Every M file is covered in section D. A files in
  `app/`, `components/`, `data/`, `utils/`, `services/` are covered; brand assets, screenshots and
  country shapes are one row.
- **Diverged lines in M files:** 2,357 (+1,747 / −610), plus one binary (`assets/images/icon.png`).
- **Base:** `upstream/develop` `5a813e23`; HEAD `qariah-main` `11f77f38`.
- **Note on scope:** `data/reciterCollections.ts`, `data/countryCollections.ts` and
  `data/translationCollections.ts` are in the `sheets_settings_data` list. I refer to them only where
  an intent in my files depends on them.

## Answers to the leads

1. **`homeRowConfig` and RFC-016 (#289).** No `qariah*Row` flag is left. Sprint 45 (TECH_DEBT #230)
   removed the last six; `enabled` in `branding.homeRowConfig` is the only switch. But RecitersView
   still carries the CONTENT of 9 Qariah rows (about 285 lines: data memos, handlers, two card
   variants threaded through `MemoizedFlatList`/`RenderSectionItem`/`Section`, and 9 row nodes).
   #289 (Osman, open since 2026-05-25, last touched 2026-10-07) changes only where the ORDER comes
   from: `remoteRows ?? branding.homeRowConfig ?? DEFAULT`. It adds no way to supply row content, so
   it retires **zero** Qariah lines. It adds a risk: when `EXPO_PUBLIC_BAYAAN_API_URL` is set, the
   remote order wins over the fork's order (Omar asked about an opt-out on 2026-10-07; no answer).
   The seam that retires the divergence is a row registry (LSN-U12).
2. **RtlRowFlatList (TECH_DEBT #314).** Two parts. The `getItemLayout` part is a real upstream defect
   (LSN-U9). The scroll-to-start part is not proven for upstream: the commit (`22e92b83`) names the
   trigger as the double mount of the Listen screen around Qariah's own onboarding redirect
   (`app/_layout.tsx` → `router.replace('/onboarding')`), and upstream has no onboarding route.
   I did not classify it GENERIC-FIX (see LSN-S13 and section E).
3. **Country / translation filters, BrowseReciters, FilterModal.** The filters and the surah
   recitation rows are already in Qariah's own upstream PR #317 (RFC-020 code, open, `CONFLICTING`,
   no activity since 2026-07-23). The `accessible={false}` fix is generic (LSN-U4). The FilterModal
   flag can become a data rule upstream (LSN-U18).
4. **ReciterProfile `tabs.length <= 1`.** Upstream does not hang today: it ships `userUploads` on, so
   it always has 2+ tabs, and for `rewayat.length === 0` it sets `pagerOpacity = 1` (skeleton
   invisible). The single-tab hang exists only because Qariah hides the "My Uploads" tab. So the
   single-tab code must travel WITH the `userUploads` gate, as one seam (LSN-U13). Upstream fixed the
   known multi-tab miss independently in `43a0435c` (2026-10-12, fractional-density Android), so the
   Qariah 1.5 s multi-tab backstop is a REVERT candidate (LSN-S12). ReciterHeader (+186) is Qariah
   product (TECH_DEBT #306 placed it in upstream's meta row); a header slot seam can pull it out (LSN-U21).
5. **Data files.** `changelog.json`, `onboardingPages.ts` and `systemPlaylists.ts` can each become a
   branding provider so the inherited file stays byte-identical (LSN-U14, LSN-U15). `reciterData.ts`
   type fields can move out with TypeScript module augmentation, with no upstream change (LSN-S9).
6. **Small diffs.** `utils/reviewUtils.ts` is not a revert: upstream hardcodes Bayaan's App Store id
   (`'6648769980'`) and has no branding field for it (LSN-U16). Several small diffs are pure
   comment/type drift (LSN-S4).
7. **Upstream log since July and open PRs.** Relevant upstream commits: `43a0435c` (pager reveal fix,
   see above), `a9e8696b` (editorial header #378, Qariah already rebased onto it), `b213ac60`
   (shared recent card styles), `9f1a05a7` (changelog 2.3 — the kind of change that conflicts with
   Qariah's `changelog.json` every release). #387 (Moments tab) edits `app/(tabs)/_layout.tsx`,
   `components/BottomTabBar.tsx` and `components/tablet/TabletSidebar.tsx`: the same `getIcon` switch
   and tab triggers that Qariah changes, so expect conflicts there (LSN-S3 and LSN-U20 shrink them).
   #386 touches only `tv-app/` and `tv-vega/`: no overlap.

## A. Upstream candidates

| id | class | title | files | Qariah commits / PRs / ids | proof upstream is still broken | impact for Bayaan | size | deps on Qariah code | conf |
|---|---|---|---|---|---|---|---|---|---|
| LSN-U1 | GENERIC-FIX | SurahItem: scalar player-store selectors (play-tap UI freeze) and rewayah match in "is playing" | `components/SurahItem.tsx` | `b1e3b3f2` (PR #208), Sentry QARIAHV2-J / incident #184 (69 events, 27 users); TECH_DEBT #238 says Osman asked for this version | Upstream `SurahItem` still subscribes to `state.queue.tracks`, `currentIndex` and `playback.state` and recomputes in `useMemo`; `updateQueue` makes a new `tracks` array on every play, so every row re-renders in the tap commit | A tap on play in a long reciter profile no longer blocks the JS thread for seconds; a different rewayah of the same surah no longer shows as playing | ~70 lines, no test in fork (add a selector test) | None | high |
| LSN-U2 | GENERIC-FIX | Narrow the `useRecentlyPlayedStore()` whole-store subscriptions | `components/RecitersView.tsx`, `components/browse/BrowseReciters.tsx`, `components/reciter-profile/ReciterProfile.tsx`, `components/reciter-downloads/ReciterDownloadsList.tsx`, `components/system-playlist/SystemPlaylistDetail.tsx`, `components/hero/RandomRecitationHero.tsx` (+ `loved.tsx`, `TabletPlayerReciterColumn.tsx` in other areas) | `9dc108a8` (Sprint 30, "B3") | `git grep "useRecentlyPlayedStore()" upstream/develop` finds 8 sites; the store's `updateProgress` ("High-frequency progress ticker") calls `set()`, so each site re-renders on every tick | Less re-render work in the reciter profile, browse grid and Listen tab during playback | ~16 lines over 8 files | None | high |
| LSN-U3 | GENERIC-FIX | BackButton adds the safe-area inset a second time | `components/BackButton.tsx`, `components/__tests__/BackButton.test.tsx` | `5365375f`, TECH_DEBT #274 | Upstream `mushaf/main.tsx` header pads `Math.max(insets.left, 12)` and upstream `BackButton` also sets `marginStart: insets.left`; BackButton has that one user | In landscape on Android and iOS < 26, a tap on the back arrow opens the surah search (4 of 4 on iOS 18.2) | 17 lines + 63-line test | None | high |
| LSN-U4 | GENERIC-FIX | Browse Reciters is one VoiceOver element | `components/browse/BrowseReciters.tsx` | `139b8db1` (Sprint 50) | Upstream wraps the screen in `<TouchableWithoutFeedback onPress={handleOutsidePress}>` with no `accessible={false}` | VoiceOver and TalkBack users can reach the reciter cards | 1 line (+3 comment); bundle with the `BottomSheetModal` / `PlayerSheet` fixes of other areas | None | high |
| LSN-U5 | GENERIC-FIX | "Download all" accessibility labels are English literals | `components/reciter-profile/components/ActionButtons/index.tsx` | `c3c69e22`, TECH_DEBT #311 | Upstream `getDownloadAllLabel` returns three English strings; upstream `player.json` has no key for them | Arabic screen-reader users hear English on that button | ~8 lines + 3 keys in `player` en/ar | Keys are in `qariah` namespace; move them to upstream `player` | high |
| LSN-U6 | GENERIC-FIX | Arabic text fit: follow-along chip wrap and Shuffle label | `components/browse/BrowseReciterCard.tsx`, `ActionButtons/index.tsx` | `661a49b3` | Upstream ar strings: `followAlongBadge` "المتابعة مع التلاوة" (about 2× "Follow Along"), `actions.shuffle` "تشغيل عشوائي"; upstream rows use `numberOfLines={1}` with no wrap or shrink | In Arabic the rewayah label is cut to one letter and Shuffle reads "تشغيل عش.." | ~16 lines | `isRTL` from upstream `utils/rtl` only | med-high (no upstream screenshot taken) |
| LSN-U7 | GENERIC-FIX | Reciter profile sticky title runs under the icons | `ReciterProfile.tsx` (sticky title), `components/reciter-profile/components/NavigationButtons/index.tsx`, `__tests__/stickyTitleInset.test.tsx` | `e64bac9b`, TECH_DEBT #320 | Upstream sticky title (non-glass: Android, iOS < 26) has no horizontal padding and no `numberOfLines` | A long reciter name (Latin or Arabic) wraps under the share and search icons | ~16 lines + test | None | med-high |
| LSN-U8 | GENERIC-FIX | `search_performed` fires on every debounced keystroke | `components/search/SearchView.tsx` | `9a0f7cc6` (PR #190) | Upstream `performSearch` calls `trackSearchPerformed` for each 300 ms debounced query | One event per search, not one per keystroke (Qariah saw ~1,900 events from one tester); smaller PostHog bill, usable funnel | ~45 lines | None | med |
| LSN-U9 | GENERIC-FIX | Listen row `getItemLayout` uses raw lengths with no `moderateScale` and no gap | `components/listen/rowItemLayout.ts` (+ test), `components/RecitersView.tsx` | `22e92b83`, TECH_DEBT #314 | Upstream `getItemLayout` returns 80/200/140/130/120 with no scale, no 8 pt gap, no 16 pt padding; on an iPhone 16 Pro a card+gap is 148.25 pt, not 130 | VirtualizedList places spacers and the render window about one card off per 8 cards; matters most in RTL | ~45 lines + 71-line test | Drop the `country` / `translation` variants | med (user-visible effect in LTR is small) |
| LSN-U10 | GENERIC-FIX | Home stack registry: 8 dead `settings/*` entries; no `browse-all-surahs` entry | `app/(tabs)/(a.home)/_layout.tsx` | `ebfa964d`, `86f44ade` | Upstream has no `(a.home)/settings/` directory (settings are in `(d.settings)`; #387 moves them to `app/settings/`), so 8 entries name missing routes; upstream `browse-all-surahs.tsx` route has no entry | Removes expo-router "No route named …" dev warnings; the missing entry is latent upstream (only the unused `BrowseAllReciters` pushes to it) | 21 lines | None | high (fact), low (impact) |
| LSN-U11 | GENERIC-FIX (owned with mushaf area) | A reader link stacks a second Mushaf reader | `app/quran/[surah].tsx` (+ `app/mushaf/[page].tsx`, `ReaderLinkRedirect.tsx`, tests) | `e5359b24`, TECH_DEBT #282 | Upstream both link routes still `return <Redirect href={{pathname: '/mushaf', …}}/>` | A widget or App Link with a reader open no longer opens a second reader; Back works | 8 lines here; ~190 with component, tests and the reader param hook | Needs the "reader turns to new params" change (mushaf area) | med |
| LSN-U12 | SEAM-CANDIDATE | Listen row-content registry | `components/RecitersView.tsx` (+ `config/branding.d.ts` union, `components/cards/RewayatCard.tsx`) | Sprints 8, 13, 15, 26, 48 | n/a | Lets any fork add a home row without editing RecitersView | Retires ~285 lines in RecitersView (+68 in RewayatCard if a fork may replace a built-in row; +9 in `branding.d.ts`) | Qariah rows move to a Qariah-only module | med |
| LSN-U13 | SEAM-CANDIDATE | Make `featureFlags.userUploads` hide the "My Uploads" tab (with the single-tab readiness it needs); same for `adhkar` on the home row | `ReciterProfile.tsx`, `RecitersView.tsx` | `cf958b15` (S26 restore), `1c01970a` (#67 Bug A, PR #103), TECH_DEBT #114/#115 | `git grep "isFeatureEnabled(" upstream/develop` finds one read (`CarSnapshotService`); upstream declares 11 flags that do nothing | Upstream flags start to work for forks | Retires ~105 lines in ReciterProfile (+5 in RecitersView) | None | med |
| LSN-U14 | SEAM-CANDIDATE | Release-content provider: changelog and onboarding pages | `data/changelog.json`, `data/onboardingPages.ts` | Sprints 12/13, 25, 48 | n/a (upstream edits `changelog.json` at each release, e.g. `9f1a05a7`) | Forks ship their own What's New without a file fork | Retires 350 lines; removes a sure conflict at each upstream release | `data/qariahReleasePages.ts`, Qariah copy move to a Qariah file | med-high |
| LSN-U15 | SEAM-CANDIDATE | `branding.transformSystemPlaylists(defaults)` | `data/systemPlaylists.ts` | Sprints 12, 14, 25 | n/a | Forks pin reciters on curated playlists | Retires ~207 data lines (the ~22 comment/type lines are LSN-S4) | None | med |
| LSN-U16 | SEAM-CANDIDATE | `branding.appStoreId` | `utils/reviewUtils.ts` | PR #271 (merged upstream) routed `PLAY_STORE_ID`, not `APP_STORE_ID` | Upstream line 6: `const APP_STORE_ID = '6648769980'` | Every fork's iOS rate prompt opens Bayaan's listing | 2 lines here + 1 type field | None | high |
| LSN-U17 | SEAM-CANDIDATE | RFC-011 code: Continue Reading history carousel | `components/hero/ContinueReadingHero.tsx` (+ `continueReadingHistorySize.ts`, `RecentReadingCarousel.tsx`, `MushafSessionStore.ts`) | RFC-011 doc merged upstream as #264 (2026-05-22); code `40fa5411` (S23.3) | `git grep continueReadingHistorySize upstream/develop` finds only the RFC doc | Bayaan can turn the carousel on with one value | Retires 17 lines here + ~59 in `MushafSessionStore.ts`; 3 A files become upstream | None | med-high |
| LSN-U18 | SEAM-CANDIDATE | Hide "Recitation Styles" when the catalog has fewer than 2 styles | `components/browse/FilterModal.tsx`, `BrowseReciters.tsx` | Qariah flag `qariahRecitationStyleFilter` | n/a | A filter with one option no longer shows | Retires 61 lines and one Qariah flag | None | med |
| LSN-U19 | SEAM-CANDIDATE (in flight) | Country / translation browse filters and surah recitation rows (RFC-020 code) | `BrowseReciters.tsx`, `app/(tabs)/(a.home)/reciter/browse.tsx`, `data/reciterData.ts` | Upstream PR #317 (Qariah, open, `CONFLICTING`); Qariah adoption PR #284 closed 2026-10-20 | n/a | See #317 | Retires ~200 lines (BrowseReciters ~165, browse.tsx ~35) | `countryCollections` / `translationCollections` | low-med |
| LSN-U20 | SEAM-CANDIDATE | Home tab icon slot | `components/Icons.tsx`, `BottomTabBar.tsx`, `TabletSidebar.tsx`, `app/(tabs)/_layout.tsx` | Sprint 10 | n/a | Forks pick the Listen tab icon | Retires ~33 lines; avoids #387 conflicts in `getIcon` | None | low (upstream closed the tab-label seam #254 in 2026-05) |
| LSN-U21 | SEAM-CANDIDATE | Reciter header slots (meta-row extra, block under the name) | `components/reciter-profile/components/ReciterHeader/index.tsx` | `5cc88165` (TECH_DEBT #306), Sprints 6, 15, 47 | n/a | Forks add bio, chips, extra counts | Retires ~190 lines | `qariahHeaderMeta.ts`, `i18n/qariahCatalog.ts` move with it | med-low |
| LSN-U22 | SEAM-CANDIDATE | Localized app display name | `components/tablet/TabletSidebar.tsx` (+ `i18n/qariahAppName.ts`, other areas) | Sprint 47 | Upstream sidebar shows `branding.appName` in every language | Arabic name in the sidebar for any fork, including Bayaan | 2 lines here | None | low |
| LSN-U23 | SEAM-CANDIDATE | `subscribeRecitersUpdated` listener on the catalog version | `data/reciterData.ts` | Sprint 48 | Upstream has `getRecitersVersion()` but no subscription | Components can refresh after a background catalog refill | 23 lines | None | low |

### Seam shapes

- **LSN-U12 row registry.** `branding.extraHomeRows?: Record<string, React.ComponentType<HomeRowProps>>`,
  with `HomeRowProps = {onReciterPress(r: Reciter): void; sessionSeed: number}`. Widen
  `HomeRow.id` to `HomeRowId | (string & {})`. In RecitersView:
  `rowNodes[row.id] ?? renderExtra(branding.extraHomeRows?.[row.id])`. Export the row chrome
  (`Section` and the horizontal list) as `components/home/HomeRowSection.tsx` so a fork row looks the
  same. Default `undefined` keeps Bayaan unchanged. Optional: let `extraHomeRows` replace a built-in
  id (Qariah's `rewayat` row then uses its own card, which retires the RewayatCard divergence). This is
  compatible with #289: a server list can name fork ids, and unknown ids already render `null`.
- **LSN-U13 flags.** In ReciterProfile, `const uploadsTabEnabled = isFeatureEnabled('userUploads')`
  drives the tab list, `initialTabIndex` and the initial `scrollX`; `singleTabAtMount` and the
  `tabs.length <= 1` effect come with it, because a fork that turns the flag off gets the Android
  single-tab skeleton hang (Android skips `onContentSizeChange` for an opacity-0 pager that does not
  scroll). Default `true` keeps Bayaan unchanged.
- **LSN-U14 release content.** `branding.changelog?: ChangelogEntry[]` (default
  `require('@/data/changelog.json')`, read in `WhatsNewModal.tsx` and `(d.settings)/whats-new.tsx`)
  and `branding.onboardingPages?: () => OnboardingPage[]` (default `getOnboardingPages`, read in
  `WhatsNewOnboarding/index.tsx`). Qariah copy of upstream keys can also use `i18n/overrides/`.
- **LSN-U15.** `branding.transformSystemPlaylists?: (defaults: SystemPlaylist[]) => SystemPlaylist[]`,
  applied inside `getSystemPlaylists()`. Default identity. Qariah maps items to add `reciterId` and
  adds Al-A'raf; it keeps upstream titles and colors.
- **LSN-U18.** In FilterModal, show the section only when the loaded catalog has 2+ distinct
  `rewaya.style` values; treat `filters.styles` as empty when hidden. Qariah's bundled catalog has one
  value (`murattal` ×79). No flag needed; Bayaan's catalog has several styles, so it is unchanged.
- **LSN-U20.** `branding.homeTabIcon?: {sf?: string; png?: {default; selected}; component?: ComponentType<IconProps>}`.
  Fallback without upstream: overwrite `assets/images/tab-icons/home-*.png` (binary override) for iOS.
- **LSN-U21.** `branding.reciterHeaderSlots?: {meta?: ComponentType<{reciter; surahCount}>; belowName?: ComponentType<{reciter}>}`.

## B. Simplify downstream

| id | class | what to do | files | lines retired | risk | conf |
|---|---|---|---|---|---|---|
| LSN-S1 | REVERT | Restore upstream `BrowseAllHero`. Qariah never renders it: only `RecitersHero` uses it, and RecitersView renders `RecitersHero` only when `branding.listenTabTopComponent` is unset (Qariah sets it). | `components/hero/BrowseAllHero.tsx` | 119 | None (dead code) | high |
| LSN-S2 | REVERT | Restore upstream `RandomRecitationHero`. Its only renderer is `HeroSection` with `randomHero` on, and only `RecitersHero` leaves it on. `ListenTabTopGrid` copies its play logic instead. | `components/hero/RandomRecitationHero.tsx` | 34 | None (its selector change returns via LSN-U2) | high |
| LSN-S3 | REVERT (use existing seam) | Put "Listen" / "Mushaf" (and the Arabic) in `i18n/overrides/{en,ar}.json` as `common.tabs.home` / `common.tabs.surahs`; restore upstream `t('tabs.home')` / `t('tabs.surahs')` and namespaces. Upstream uses those keys only in this file. Delete `qariah:tabs.*`. | `app/(tabs)/_layout.tsx` | ~32 | None; overrides already replace upstream strings | high |
| LSN-S4 | REVERT | Remove comment-only and type-only drift: reciter-profile `SearchView` `ListRenderItemInfo` (whole file), `SystemPlaylistDetail` `ListRenderItemInfo`, ReciterHeader nested-ternary indent, BrowseReciters `// @ai B1` notes, `reciterData` `has_timestamps` comment, `systemPlaylists` header/interface comments and `heightMultiplier: 1 \| 2`, onboardingPages header comment, RecitersView comment-only hunks. Most are left over from the S14.3 lint pass (`f6a52f8a`) that `90aac5d9` undid elsewhere. | 8 files | ~95 | None (no runtime change) | high |
| LSN-S5 | REVERT | Restore `getBayaanOriginalsReciters` for the `exclusives` row. Qariah's config has `{id: 'exclusives', enabled: false}`. Then `getCuratedReciters` in `reciterCollections.ts` has no caller (other area). | `components/RecitersView.tsx` | 4 (+4 other area) | None (row hidden) | high |
| LSN-S6 | REVERT | Drop the `isFeatureEnabled('adhkar') &&` row gate. The row is `enabled: false`, and `qariahInitConfig` skips "Adhkar Store Data" when the flag is off, so `adhkarLoaded` stays false. Or fold it into LSN-U13. | `components/RecitersView.tsx` | 5 | None; update the comment in `services/qariahInitConfig.ts` | med-high |
| LSN-S7 | MOVE-OUT | Move the `marginBottom: moderateScale(16)` wrapper into `ListenTabTopGrid` (Qariah file); restore upstream's `<ListenTabTopComponent />` line. | `components/RecitersView.tsx` | ~14 | None | high |
| LSN-S8 | REVERT (owner decision) | Delete the four config-disabled Qariah rows: `translations`, `newly-added` (reciters), `trending`, `most-played`, and the translation-browse path that only the translations row reaches (`translation` / `translationName` params, BrowseReciters `translation` prop and filter). `useMostPlayedReciters` runs on every Listen mount for a hidden row. | `RecitersView.tsx`, `reciter/browse.tsx`, `BrowseReciters.tsx` (+ hooks and `translationCollections` / `TranslationCard` in other areas) | ~110 here | The owner keeps these "so the row can come back with one flag" (config comments); git restores them | med |
| LSN-S9 | MOVE-OUT | Move the Qariah `Reciter` / `Rewayat` fields and `SurahMetadata` to a Qariah file with `declare module '@/data/reciterData' { interface Reciter {…} interface Rewayat {…} }`. No upstream change; type-only. | `data/reciterData.ts` | ~85 | Low; run `tsc` to confirm the alias resolves in the augmentation | med-high |
| LSN-S10 | MOVE-OUT | Extract the surah recitation rows (rows memo, `handleRecitationPress`, `LegendList` branch) into `components/browse/RecitationsList.tsx`, the same shape as #317. BrowseReciters keeps `surahId ? <RecitationsList/> : <BrowseGrid/>`. | `components/browse/BrowseReciters.tsx` | ~120 → ~8 | Low | med |
| LSN-S11 | MOVE-OUT | Replace the two copies of the ayah-range suffix with one Qariah hook `useAyahRangeSuffix(reciterId, rewayatId, surahId, base)`. | `components/SurahItem.tsx`, `components/cards/SurahCard.tsx` | ~39 → ~8 | Low | med |
| LSN-S12 | REVERT (check data first) | Drop the 1.5 s multi-tab backstop. Upstream fixed the known miss of `handlePagerContentSizeChange` in `43a0435c` (fractional-density rounding). Check `useReciterProfileSurahsWatchdog` stall events on builds after Pass A (2026-10-13) before you drop it. | `ReciterProfile.tsx` | ~18 | Lose a safety net for an unknown Android miss | low-med |
| LSN-S13 | REVERT (check root cause first) | Fix the first-launch double mount in Qariah's onboarding redirect (`app/_layout.tsx`, Qariah code), then drop `RtlRowFlatList` and its use (keep `rowItemLayout`). | `RecitersView.tsx`, `components/listen/RtlRowFlatList.tsx`, `NewlyAddedRecitationsRow.tsx` | ~3 here + 115-line A file + 168-line test | The commit calls the remount only the "likely trigger"; a fresh Arabic iOS install must pass again | low |

## C. Keep (justified)

- **RecitersView Qariah rows** (country, honored, paradise, newly-added-recitations, full-recording;
  ~285 lines with the disabled ones): QARIAH-ONLY product until LSN-U12 exists. Upstream has no row
  content seam.
- **RecitersView `useContentReadyWatchdog`** (13 lines) and **ReciterProfile
  `useReciterProfileSurahsWatchdog`** (12 lines): QARIAH-ONLY telemetry (TECH_DEBT #154, #243). Each is
  already one hook call and one import; a seam would cost more than it retires.
- **ReciterHeader Qariah surfaces** (~190 lines): QARIAH-ONLY (bio, country and translation chips,
  narration line, recitation count; catalog fields Bayaan does not have). Pending LSN-U21.
- **RewayatCard redesign** (68 lines): QARIAH-ONLY design. Pending LSN-U12 (row override).
- **SurahsView notes shortcut** (43 lines): QARIAH-ONLY UX; consumes the upstream `verseNotes` flag.
  Weak keep: a header-accessory slot would pull it out.
- **BrowseSurahs `forceBrowseAll` + `browse-all-surahs.tsx`** (30 lines): QARIAH-ONLY, used by the
  `ListenTabTopGrid` Surahs tile. Weak keep: a 1-prop upstream PR with default `false` is possible.
- **TrackItem `artworkUrl` fallback** (7 lines, `75f908d5`): QARIAH-ONLY. Upstream `TrackItem` finds
  the reciter by id and uses `image_url`; `getReciterArtwork` returns that same URL, so the fallback
  adds nothing for Bayaan. Weak keep (see E).
- **`ListenTabTopGrid.tsx`**: SEAM-CONSUMER of `branding.listenTabTopComponent` (RFC-008).
- **`RecentReadingCarousel.tsx`, `continueReadingHistorySize.ts`**: SEAM-CONSUMER of RFC-011
  (`continueReadingHistorySize`); upstream candidates in LSN-U17.
- **`assets/data/timings/index.ts`**: SEAM-CONSUMER of RFC-019 `timestampLocalProvider`.
- **`data/rewayatArabic.ts`**: already reads upstream `content:rewayat.people.*` (Bayaan #349); keep.
- **Qariah-only A files** (`app/onboarding/*`, `components/listen/*`, `components/cards/CountryCard.tsx`,
  `RecitationCard.tsx`, `components/country/CountryShape.tsx`, `data/countryISO.ts`,
  `data/qariahReleasePages.ts`, `components/reciter-profile/qariahHeaderMeta.ts`,
  `components/QariahRootEffects.tsx` (already a MOVE-OUT of root effects), `utils/trackArtworkUrl.ts`
  (mini-player photo, TECH_DEBT #262; consumers are in the player area), `utils/openExternalUrl.ts`
  (see E), and their tests): QARIAH-ONLY, no inherited-file cost.
- **Assets** (`assets/branding/*`, `assets/screenshots/*`, `assets/country-shapes/*`,
  `assets/data/catalog.json`, `assets/images/icon.png` M binary): QARIAH-ONLY brand and catalog. The
  `icon.png` override is read in-app by 6 upstream files (About, changelog, What's New, onboarding,
  adhkar artwork); a `branding.appIconImage` field would end the binary override, but it conflicts only
  when upstream redraws its icon. Low value.

## D. Coverage (every M file; D = 0, R = 0)

| file | diverged (+/−) | class(es) |
|---|---|---|
| `app/(tabs)/(a.home)/_layout.tsx` | 13/8 | GENERIC-FIX (LSN-U10) |
| `app/(tabs)/(a.home)/browse-all-surahs.tsx` | 1/1 | QARIAH-ONLY (forceBrowseAll consumer) |
| `app/(tabs)/(a.home)/reciter/browse.tsx` | 36/16 | SEAM-CANDIDATE (LSN-U19); REVERT part (LSN-S8 translation path) |
| `app/(tabs)/_layout.tsx` | 27/15 | REVERT (LSN-S3 labels); SEAM-CANDIDATE (LSN-U20 icon) |
| `app/quran/[surah].tsx` | 6/2 | GENERIC-FIX (LSN-U11) |
| `assets/images/icon.png` | binary | QARIAH-ONLY |
| `components/BackButton.tsx` | 7/10 | GENERIC-FIX (LSN-U3) |
| `components/BottomTabBar.tsx` | 4/2 | SEAM-CANDIDATE (LSN-U20) |
| `components/Icons.tsx` | 11/0 | SEAM-CANDIDATE (LSN-U20) |
| `components/RecitersView.tsx` | 333/47 | SEAM-CANDIDATE (LSN-U12 rows, LSN-U13 adhkar); GENERIC-FIX (LSN-U2 selector, LSN-U9 layout); QARIAH-ONLY (watchdog, RtlRowFlatList); REVERT (LSN-S4, S5, S6, S8, S13); MOVE-OUT (LSN-S7) |
| `components/SurahItem.tsx` | 54/37 | GENERIC-FIX (LSN-U1); QARIAH-ONLY + MOVE-OUT (LSN-S11 ayah range) |
| `components/SurahsView.tsx` | 35/8 | QARIAH-ONLY (notes shortcut) |
| `components/TrackItem.tsx` | 6/1 | QARIAH-ONLY (artwork fallback) |
| `components/browse/BrowseReciterCard.tsx` | 5/1 | GENERIC-FIX (LSN-U6) |
| `components/browse/BrowseReciters.tsx` | 177/18 | GENERIC-FIX (LSN-U2, LSN-U4); SEAM-CANDIDATE (LSN-U18, LSN-U19); MOVE-OUT (LSN-S10); REVERT (LSN-S4, LSN-S8) |
| `components/browse/BrowseSurahs.tsx` | 27/1 | QARIAH-ONLY (forceBrowseAll) |
| `components/browse/FilterModal.tsx` | 28/25 | SEAM-CANDIDATE (LSN-U18) |
| `components/cards/RewayatCard.tsx` | 67/1 | QARIAH-ONLY (pending LSN-U12) |
| `components/cards/SurahCard.tsx` | 17/1 | QARIAH-ONLY + MOVE-OUT (LSN-S11) |
| `components/hero/BrowseAllHero.tsx` | 95/24 | REVERT (LSN-S1) |
| `components/hero/ContinueReadingHero.tsx` | 17/0 | SEAM-CANDIDATE (LSN-U17) |
| `components/hero/RandomRecitationHero.tsx` | 10/24 | REVERT (LSN-S2) |
| `components/reciter-downloads/ReciterDownloadsList.tsx` | 1/1 | GENERIC-FIX (LSN-U2) |
| `components/reciter-profile/ReciterProfile.tsx` | 125/24 | SEAM-CANDIDATE (LSN-U13); GENERIC-FIX (LSN-U2, LSN-U7); QARIAH-ONLY (watchdog); REVERT (LSN-S12) |
| `components/reciter-profile/components/ActionButtons/index.tsx` | 13/5 | GENERIC-FIX (LSN-U5, LSN-U6) |
| `components/reciter-profile/components/NavigationButtons/index.tsx` | 8/0 | GENERIC-FIX (LSN-U7) |
| `components/reciter-profile/components/ReciterHeader/index.tsx` | 186/10 | QARIAH-ONLY (pending LSN-U21); REVERT (LSN-S4 format) |
| `components/reciter-profile/components/SearchView/index.tsx` | 10/3 | REVERT (LSN-S4) |
| `components/search/SearchView.tsx` | 37/8 | GENERIC-FIX (LSN-U8) |
| `components/system-playlist/SystemPlaylistDetail.tsx` | 3/2 | GENERIC-FIX (LSN-U2); REVERT (LSN-S4) |
| `components/tablet/TabletSidebar.tsx` | 6/4 | SEAM-CANDIDATE (LSN-U20, LSN-U22) |
| `data/changelog.json` | 103/86 | SEAM-CANDIDATE (LSN-U14) |
| `data/onboardingPages.ts` | 44/117 | SEAM-CANDIDATE (LSN-U14); REVERT (LSN-S4 comment) |
| `data/reciterData.ts` | 112/0 | MOVE-OUT (LSN-S9 types); SEAM-CANDIDATE (LSN-U23 listener; LSN-U19 fields); REVERT (LSN-S4 comment) |
| `data/systemPlaylists.ts` | 122/107 | SEAM-CANDIDATE (LSN-U15); REVERT (LSN-S4) |
| `utils/reviewUtils.ts` | 1/1 | SEAM-CANDIDATE (LSN-U16) |

A files with a classification beyond "QARIAH-ONLY, keep": `components/listen/rowItemLayout.ts` +
test (travels with LSN-U9), `components/listen/RtlRowFlatList.tsx` + test (LSN-S13),
`components/__tests__/BackButton.test.tsx` (LSN-U3), `components/reciter-profile/__tests__/stickyTitleInset.test.tsx`
(LSN-U7), `components/hero/RecentReadingCarousel.tsx` + width test and `continueReadingHistorySize.ts`
(LSN-U17), `components/__tests__/ErrorBoundary.test.tsx` (travels with the ErrorBoundary fix #455 in
`components/ErrorBoundary.tsx`, another area), `services/timestamps/__tests__/TimestampFetchService.local.test.ts`
(SEAM-CONSUMER test of RFC-019), `utils/__tests__/bootSplash.test.ts` (QARIAH-ONLY boot splash module),
`components/__tests__/QariahRootEffects.test.tsx` (QARIAH-ONLY).

## E. Notes for the adversarial reviewer

- **RtlRowFlatList is not proven upstream.** I did not run upstream on an Arabic iOS fresh install.
  If upstream shows the same first-launch row offset, reclassify the scroll-to-start part as
  GENERIC-FIX. If not, LSN-S13 applies only once someone confirms the double mount is the trigger.
- **LSN-U9 impact.** The defect is certain (numbers differ); the user-visible effect in LTR is small
  for rows of about 10 items. The value is higher for RTL rows.
- **LSN-U6 and LSN-U7** rest on string lengths and code reading, not on an upstream screenshot.
- **LSN-U8** changes analytics semantics; Osman may prefer per-debounce events. It is a data-hygiene
  fix, not a crash fix.
- **LSN-U13** is a seam that adds a branch upstream for a value Bayaan never uses; Osman may decline
  it as he declined #253/#254 (theme and tab-label overrides, 2026-05-10). Without it, the ~105
  ReciterProfile lines stay.
- **LSN-U12** is a medium-size upstream change to a hot file (RecitersView) that Osman also edits
  (#289). It needs an RFC first (doc-only), per the standing rule on structural seams.
- **LSN-U19** depends on #317, which is stale and conflicting; the owner closed the downstream
  adoption (#284) and plans to redo RFC-020 on upstream's new search (`79d06463`, `37008415`). Until
  then, LSN-S10 is the cheap step.
- **LSN-S8** is a product decision. The config comments record that the owner keeps the disabled rows
  on purpose. It is still dead code by the brief's definition.
- **LSN-S12** removes a fallback that has no field evidence either way in this audit; read the
  watchdog data first.
- **Weak keeps:** SurahsView notes shortcut, BrowseSurahs `forceBrowseAll`, TrackItem `artworkUrl`.
  For TrackItem, I found no Bayaan path where the track artwork is a remote URL and the reciter's
  `image_url` is not; if Qariah also has no such path now (the TECH_DEBT #262 fix moved mini players
  to `trackArtworkUrl`), the 7 lines are a REVERT.
- **`utils/openExternalUrl.ts`** may have upstream value: upstream
  `components/sheets/verse-actions/CommunityReflectionsContent.tsx:159` calls `Linking.openURL` with
  no `catch` (Sentry QARIAHV2-1Y in Qariah production). That file is in another area; Bayaan may not
  render that surface without an RFC-018 provider, so I left it as a note.
- **Line counts** for intents inside RecitersView, ReciterProfile and BrowseReciters are estimates
  from the hunks (±10%). File totals come from `git diff --numstat`.
