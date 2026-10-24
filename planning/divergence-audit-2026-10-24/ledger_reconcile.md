# Ledger reconciliation — `DIVERGENCE_LEDGER.md` against `qariah-main` `11f77f38`

Area: ledger reconciliation. Base: `upstream/develop` `5a813e23` (= merge base, 0 behind).
Run: 2026-10-24, read-only. No repo file, PR or issue changed.

1. **Status.** `DONE`. This file reconciles all 135 rows of the main ledger table, the 14 dated notes above it,
   and the stale statuses in the audit log. It also lists unledgered divergence, the follow-up of the two earlier
   reviews, the upstream PR queue and the trend.
2. **What Omar must do.** Nothing now. Two items need an owner decision later (they are posts to a third party):
   the upstream round-up comment in section D, and whether to close thebayaan/Bayaan#317.
3. **Where each thing is.** This file:
   `planning/divergence-audit-2026-10-24/ledger_reconcile.md`.
   Working data: `.../scratchpad/audit/ledger/` (`rows.out`, `t2-map.tsv`, numstat lists).

Counts for the main table (lines 65–201, 135 rows): **OK 97 · STALE-STATUS 27 · MISSING-FILES 8 · STALE-IDENTICAL 3**.
Dated notes above the table (lines 15–63): 9 of 14 are stale. Audit-log rows with a stale status: about 40.

---

## A. Ledger rows that need a change

### A1. Main table (line numbers are lines in `DIVERGENCE_LEDGER.md`)

| Line | Row | Flag | Evidence | Proposed new status / text |
|---|---|---|---|---|
| 74 | `utils/openExternalUrl.ts` + call sites | STALE-IDENTICAL (partial) | `components/mushaf/AyahCommunityReflections.tsx` is byte-identical to upstream (Pass A took upstream's RFC-018 wrapper). The call sites now are `components/mushaf/QuranReflectAyahReflections.tsx` (Qariah file) and `CommunityReflectionsContent.tsx` (+8/−4). Verdict "⚠️ To check" is open since 2026-10-04. | Name `QuranReflectAyahReflections.tsx` in place of `AyahCommunityReflections.tsx`. Set a verdict: helper ✅ generic (line 1119 already says ✅ for the upstream call site). |
| 79 | `QueueList.tsx` queue title | STALE-STATUS (numbers) | Row says +36/−3. Now +101/−24: #258 ✕ layout, #295 padding, #262 artwork and i18n a11y were added later (lines 1209, 1488, 1730, 1379). | Update the count; point to those entries. |
| 81 | `CLAUDE.md` versioned | STALE-STATUS | Upstream `.gitignore` line 164 still ignores `CLAUDE.md` after Bayaan #246 merged. This is fork policy, not a pending PR. | "❌ No — fork policy". |
| 87 | Drop `android/app/src/main/play/` + `sentry.properties` | STALE-STATUS | The play half was done in S5.5 (row 135). The Sentry half is N/A. `android/app/build.gradle` applies `sentry.gradle` again (Pass C, line 1247). | "Resolved (S5.5; see line 135)". |
| 94 | `scripts/fix-codec-mismatches.mjs --from-verify-log` | MISSING-FILES | File deleted in `5190bb1b` (2026-10-04, "remove 19 one-off scripts"). | "Retired (deleted `5190bb1b`)". |
| 97 | Branding string refactor | STALE-STATUS | Upstream merged #237, #270, #271, #297, which route the brand strings through `config/branding`. Only Qariah values remain, plus the Arabic app-name post-processor (line 1363). | "Upstream merged (RFC-007 follow-ons); values only". |
| 98, 102 | `branding-conformance.yml` (Sprint 0/1 rows) | STALE-STATUS | Both say "superseded by the Sprint 6 row". | Fold into line 154 or mark "Superseded". |
| 104 | `.claude/scheduled-tasks/qariah-upstream-sync/` | MISSING-FILES | Path does not exist. The row text already says retired in S37. Status still "Local-only". | "Retired (S37; `.github/workflows/upstream-sync.yml`)". |
| 116 | `scripts/fix-safa-formats.mjs` | MISSING-FILES | Deleted in `5190bb1b`. | "Retired (deleted)". |
| 123 | `scripts/bootstrap-android-local-properties.js` | STALE-STATUS | Upstream merged the base script (#239, 2026-05-07). Qariah adds +158/−1: a Linux path, the `.env.local` hint (TECH_DEBT #46) and a Java 17 toolchain check (TECH_DEBT #206). | "Base upstream (#239). Qariah extensions Local-only; ✅ goodwill candidate". |
| 125 | `scripts/verify-catalog-urls.ts` magic-byte sniff | STALE-IDENTICAL | File is byte-identical to upstream. Upstream merged #247 (2026-05-08). Row says "❌ Qariah-only, Local-only". | "Upstream merged (#247). No divergence". |
| 130 | `planning/adr-qariah-0003-…` | STALE-STATUS | "Proposed (Sprint 5)". Line 138 and the S11 decisions superseded it (QF OAuth + QF user-data sync are live). | "Superseded". |
| 133 | R2 ops helpers | MISSING-FILES | `scripts/r2-binding-test.mjs` and `scripts/fix-codec-mismatches.mjs` deleted in `5190bb1b`. `r2-inspect.mjs` and `upload-catalog.mjs` remain. | Drop the two names. |
| 139 | Welcome screen skips sign-in | STALE-STATUS | Text says "Reversed (S11)". Status still "Local-only (Sprint 5)". | "Reversed (S11)". |
| 140 | Listing copy without sign-in | STALE-STATUS (product risk) | `android/app/src/main/play/listings/en-US/full-description.txt` line 33 still says "We don't ask you to sign in. The only network calls Qariah makes are to fetch audio and … crash reports". That is false since S11 (QF sign-in), plus PostHog analytics and notifications. | "Stale copy — rewrite before the next listing upload (owner)". |
| 141 | `app.json` / `app.config.ts` version bump | MISSING-FILES | No `app.json` on either side. The version now comes from `scripts/generate-version.js` (3.2.2). | "Historical". |
| 142 | `scripts/ios-archive.sh` + `ios/ExportOptions.example.plist` | MISSING-FILES | `ios/ExportOptions.example.plist` exists on neither side. Qariah tracks `ios/ExportOptions.beta.example.plist`. `ios-archive.sh` is +779/−67 (a full divergence, line 1550). | Name the beta template; mark the base "historical". |
| 143 | `services/auth/` idle but provisioned | STALE-STATUS | Sign-in is on since S11. `services/userState/qfApiClient.ts` was deleted in S17 (`590dd1ba`). | "Superseded (S11, S17)". |
| 149 | `ReciterHeader` count + narration line | STALE-STATUS (text) | TECH_DEBT #306 moved the count into upstream's `metaParts` and the narration line under it, with `components/reciter-profile/qariahHeaderMeta.ts` (line 1540). Now +186/−10. | Point to line 1540. |
| 150 | `scripts/migrate-reciter-images-to-r2.ts` | MISSING-FILES | Deleted in `5190bb1b`. | "Retired". |
| 154 | `branding-conformance.yml` comment filter | STALE-STATUS (text) | The workflow now calls `scripts/check-branding.sh` and `scripts/check-native-branding.mjs` (Pass B, line 1203). The allowlist lives in `check-branding.sh` line 52 and still holds the 7 entries that the Q4 audit called dead. | Name the script; note the 7 dead entries. |
| 156 | `package.json` tsx over ts-node | STALE-STATUS | Row says "#245 OPEN". #245 MERGED 2026-05-22. Upstream `package.json` runs scripts with `tsx`. | "Upstream merged (#245)". |
| 157 | 4 `S3Client` sites | MISSING-FILES | 2 of the 4 files are deleted (`migrate-reciter-images-to-r2.ts`, `fix-codec-mismatches.mjs`). | "2 sites remain". |
| 162 | `-allowProvisioningUpdates` | STALE-STATUS | Upstream `scripts/ios-archive.sh` lines 152–175 pass it on the archive and the export (upstream `e2931a4b`). | "Upstream has it". |
| 163 | pbxproj `DEVELOPMENT_TEAM = 9FX2C39549` (5 sites) | STALE-STATUS | The committed `ios/Qariah.xcodeproj/project.pbxproj` has `S4W5Q2L53W` at 6 sites, the same value as upstream. `ios-archive.sh` line 541 sets `DEVELOPMENT_TEAM=$APPLE_TEAM_ID` at build (TECH_DEBT #28). | "No divergence in the committed file; the team is set at archive time". |
| 179 | `components/ReciterImage.tsx` `imageUrl` | STALE-IDENTICAL | File is byte-identical to upstream. Row says "Upstream PR drafted (#244)". #244 MERGED 2026-05-19. | "Upstream merged (#244)". |
| 180 | `scripts/verify-version-sync.js` | STALE-STATUS | Upstream merged it (#251, then #280). Qariah keeps +3/−1 (`cwd: REPO`, the `generate-version` fix). | "Base upstream (#251, #280). Qariah +3/−1". |
| 181 | `ios-archive.sh` calls verify-version-sync | STALE-STATUS | Upstream `ios-archive.sh` lines 105–111 call it. | "Upstream has it". |
| 183 | Bundled timings + `'local'` source | STALE-STATUS | RFC-019 merged (#302, #305). `TimestampFetchService.ts` is identical. What remains: the bundled registry (Qariah-only) and `store/timestampStore.ts` +19/−1 (`hasSource`), a generic fix that was never posted (Q4 item 6). | "Seam upstream (RFC-019). Registry Qariah-only. `timestampStore` fix = upstream candidate". |
| 187, 188, 189 | Country / translation / most-played rows | STALE-STATUS (text) | Each row cites a flag that no longer exists (`qariahCountryRow`, `qariahTranslationsRow`, `qariahMostPlayedRow`). `branding.homeRowConfig` switches them: `country` on, `translations` and `most-played` off. | Replace the flag text with the `homeRowConfig` id. |
| 190 | Trending This Week | STALE-STATUS | The row is off since Sprint 48 (`{id: 'trending', enabled: false}`, line 1587). `.github/workflows/publish-trending.yml` runs by hand only. The hook and `branding.stats` stay. | "Off (S48); code kept". |
| 195 | Sprint 10 flags `qariahFollowAlongRow`, `qariahExclusivesRow` | STALE-STATUS | Text says "Removed (S17.7)". Status still "Local-only". | "Retired (S17.7)". |
| 196 | Tab labels | STALE-STATUS (text) | Labels are now i18n keys `qariah:tabs.listen` / `qariah:tabs.mushaf` (Pass C, line 1366). | Point to line 1366. |
| 198 | Home-row order | STALE-STATUS | Bayaan #260 (`homeRowConfig`) merged 2026-05-22. Qariah only sets the value. | "Upstream merged (#260); seam value". |
| 200 | `SENTRY_IGNORED_ERROR_SUBSTRINGS` filter in `app/_layout.tsx` | STALE-STATUS | Removed in Sprint 24 (TECH_DEBT #74); the real fix is `useMushafFontMgr` (S17.11). Qariah Sentry options now live in `services/diagnostics/qariahSentryOptions.ts` (comment at lines 48–56). | "Retired (S24)". |

Minor number drift, no flag: line 80 (+60/−22 → +62/−23), line 89 (63 → 68 reciters), line 103 (13 skills now).

### A2. Dated notes above the table (lines 15–63)

| Line | Note | Flag | Evidence | Proposed |
|---|---|---|---|---|
| 15 | Rotation follow-ups "not pushed" | STALE-STATUS | `components/mushaf/readerListKey.ts`, `pageDrawReport.ts`, `useCommitReport.ts` are on `qariah-main`. | "Merged with Sprint 45". |
| 25, 27, 29 | Sprint 45 "PR #583, open" | STALE-STATUS | #583 merged 2026-10-18 (`fac47aa2`). Item (5) "events.ts byte-identical" is no longer true: +1 line (`rewayah_id`, Pass C line 1449). "Still open for Pass B: hook `prepare()` onto `appBoot.ts`" is done (`services/qariahBoot.ts`, line 1185). | Update all three. |
| 41 | #458 Skia dispose "draft PR" | STALE-STATUS | `utils/skiaDeferredDispose.ts` and the 3 call sites are on `qariah-main`. Upstream PR still not posted. | "Merged; upstream PR not posted". |
| 43 | #455 ErrorBoundary "draft PR" | STALE-STATUS | On `qariah-main` (+176/−9). Not posted upstream. | Same. |
| 45 | #421 mini-player `flex: 1` "draft PR" | STALE-STATUS | `MiniPlayer/index.tsx` line 138 has `flex: 1`. Not posted. | Same. |
| 47 | #401 mini-player a11y "goodwill PR owed" | STALE-STATUS | The a11y core went upstream in Bayaan #315 (merged 2026-10-05). The testIDs and `accessibilityState={{busy}}` remain Qariah. | "Upstream merged (#315); testIDs remain". |
| 49 | #276 bookmark paint "✅ upstream candidates" | STALE-IDENTICAL | Bayaan #314 merged 2026-10-05. `ContinuousMushafView.tsx` and `store/verseAnnotationsStore.ts` are byte-identical to upstream. `BOOKMARK_HIGHLIGHT_COLOR` is upstream's teal token (line 1122). | "Upstream merged (#314); Pass A took upstream". |
| 51 | Sprint 42 "goodwill PRs owed" | STALE-STATUS | `playOpId` went upstream in #315, SurahCard selectors in #316 (both merged 2026-10-05). SurahCard keeps +17/−1, which is the Sprint 20 ayah range. | "Upstream merged (#315, #316); #270 spacing remains". |
| 57 | Sprint 38 "PR pending" | STALE-STATUS | Merged long ago. The `BottomSheetModal` gate went upstream as #310. | "Merged; gate upstream (#310)". |

### A3. Audit-log rows with a stale status (outside the main table)

| Lines | Status now | Fact |
|---|---|---|
| 365 | "Pending PR #260 merge" | #260 merged 2026-05-22. |
| 483 | "Pending … (#268)" | #268 merged 2026-05-23. |
| 503 | "Pending upstream (RFC-011 code-PR)" | No code PR was ever posted. Upstream `Branding` has no `continueReadingHistorySize`. Say "code PR not posted". |
| 505, 517, 543, 554, 555 | "Pending upstream review" | #263, #265, #266, #267, #270–#272, #274–#276, #280, #281 all merged. #273 and #279 closed. |
| 621 | "Pending upstream review (#296)" | #296 merged. Upstream `.eslintrc.cjs` line 26 has `'no-dupe-keys': 'error'`. Qariah's `.eslintrc.cjs` now differs by an 8-line comment only (+8/−1). That is the only comment-only diverged file in the tree: a REVERT candidate. |
| 882–883, 990–1009, 1164–1167 | "Local (this PR)" | All on `qariah-main`. |
| 913, 1019, 1030–1033, 1048 | "Draft (unmerged)" | All on `qariah-main` (`sentryEventBudget.ts`, `modules/qariah-boot-splash/`, `utils/bootSplash.ts`, `getPageLabelOffsets()`; #475 adopted in `46e3763b`). |
| 998 | "upstream PR owed" | #380 carries the read half and the boot race only. `storageWriteNotice.ts` is still not posted. |
| 1070 | "reaches `qariah-main` with the sprint PR" | Merged (#583). |
| 1095 | Hardcoded "Qariah" in `WhatsNewModal.tsx`, `TabletSidebar.tsx` | `WhatsNewModal.tsx` is identical to upstream. Upstream `TabletSidebar.tsx` line 192 now uses `branding.appName`. Qariah's remaining diff is the Arabic name (`getAppDisplayName`, line 1382). Retire the brand half. |
| 1097 | `useRecentlyPlayedStore` call sites | `components/ReciterBrowse.tsx` was deleted in Pass C (line 1240). Add `hooks/useReciterSelection.ts` (same fix, Sprint 30, not listed). |
| 1098 | Sentry release fallback in `app/_layout.tsx` | The literal moved to `services/diagnostics/qariahSentryOptions.ts` line 42. Still open. |
| 1289 | "RFC-020 … on PR #284 (not merged)" | #284 closed unmerged 2026-10-20 (owner). |

---

## B. Divergence with no ledger row

Scope: 231 M/D/R files outside `planning/`, `docs/`, `.claude/`, `scripts/`, `.maestro/`, `assets/` and images.
159 are named by full path in the ledger. Of the other 72, 38 map by a brace list, a group name or a rename
(for example line 991 `store/{reciter,tafseer,…}Store.ts`, line 1206 `{enabled,syncConfigured,…}Widgets.test.ts`,
line 973 `WhatsNewOnboarding/{index,DotIndicator,OnboardingPage}.tsx`, line 194 `BottomTabBar`, line 86 for the
0/0 iOS renames). The other 34 follow: 15 in B1, 19 in B2.

### B1. No row names the file or its intent (about 200 diverged lines in 15 files)

| File | Lines | Intent (commit) | Note |
|---|---|---|---|
| `.github/ISSUE_TEMPLATE/feature_request.md` | +2/−9 | Repairs the YAML front matter (`194139cc`). Upstream's copy starts with `---` then `## name: Feature request`, so GitHub ignores the template metadata. | GENERIC-FIX candidate; tiny. |
| `.github/ISSUE_TEMPLATE/bug_report.md` | +23/−12 | Qariah triage policy: label `feedback`, not `bug` (`194139cc`). Also repairs the same front matter. | Qariah-only; the front-matter part is generic. |
| `.planning/codebase/INTEGRATIONS.md`, `STACK.md` | +4/−4, +1/−1 | Upstream planning docs edited for `QARIAH_UPLOAD_*` and `tsx`. | Doc drift. REVERT the env names; the `tsx` line is also true upstream since #245. |
| `store/reciterStore.ts` | +30/−13 (about 25 unledgered) | Default reciter must have a complete (114-surah) Quran, plus an `onRehydrateStorage` reset (`590dd1ba`, Sprint 17). The guard part maps to line 991. | Needs a row. |
| `components/TrackItem.tsx` | +6/−1 | `artworkUrl` fallback when the catalog `image_url` is null (Sprint 12 "C2", `75f908d5`). | Needs a row. |
| `components/search/SearchView.tsx` | +37/−8 | `search_performed` fires once on the settled query, not per keystroke (#190, `9a0f7cc6`). Plus S14.3 type residue. | The Q4 report lists it (§4.2 "small fixes"); the ledger does not. |
| `components/sheets/verse-actions/HighlightContent.tsx` | +5/−2 | A tap on the current colour writes nothing and sends no event (`14841fe2`, Sprint 47 review). | Needs a row (fits the line 1447 analytics entry). |
| `hooks/useReciterSelection.ts` | +1/−1 | Narrow `useRecentlyPlayedStore` selector (`9dc108a8`, Sprint 30). | Add to line 1097. |
| S14.3 renderItem typing residue (`f6a52f8a`): `app/(tabs)/(a.home)/adhkar/saved/[dhikrId].tsx`, `…/adhkar/saved/index.tsx`, `app/(tabs)/(c.collection)/collection/favorite-reciters.tsx`, `…/collection/playlists.tsx`, `components/reciter-profile/components/SearchView/index.tsx` | +9/−2, +2/−1, +2/−1, +2/−1, +10/−3 | `ListRenderItemInfo<T>` in place of `{item: T}`. Type-only. Line 1100 covers the other S14.3 commit (`9a3b521a`) only. | REVERT candidates (25 added lines, no behavior). |
| `i18n/__tests__/languages.test.ts` | +5/−3 | The upstream test reads `app.config.ts`, not `app.config.js`. | Test adaptation; add to the Pass C test list. |

### B2. An entry covers the intent but does not name the file

| File | Lines | Covering entry | Proposed |
|---|---|---|---|
| `components/sheets/verse-actions/TafseerContent.tsx` | +8/−0 | S35.1 lazy-open (line 753): loads downloaded tafseer meta on mount. | Add the name. |
| `services/mushaf/QulDataService.ts`, `services/wbw/WBWDataService.ts` | +11/−2, +4/−1 | Line 753 names `*DbService.ts`; these two are `*DataService.ts`. Both also carry prettier-reflow lines. | Add the names. |
| `services/car/CarRoot.tsx` + `__tests__/CarRoot.test.tsx` | +2/−0, +5/−0 | Pass B boot hooks (line 1185): `markCarRootBoot()`. | Add the names. |
| `ios/ShareExtension/{ShareExtension-Info.plist, ShareExtension.entitlements, ShareViewController.swift}`, `ios/.targets/BayaanWidgetsExtension/generated.entitlements`, `android/settings.gradle`, `android/app/src/main/res/values{,-night}/colors.xml`, `Qariah.xcscheme`, `contents.xcworkspacedata`, `SplashScreenBackground.colorset/Contents.json`, `SplashScreen.storyboard`, `MainApplication.kt` | about +32/−32 | Line 86 (native identity) names only `ios/Qariah*` and `android/com/qariah/app/`. These hold the App Group, the share scheme, the project name and the brand colours. | Extend line 86 with this list. |
| `services/mushaf/__tests__/QCFLayoutCacheService.test.ts`, `test-utils/__tests__/mockExpoSqlite.test.ts` | +5/−3, +45/−1 | Tests for lines 1242 and 1559. | Add the names. |

---

## C. Status of earlier audit recommendations

### C1. Q4 quarterly audit (`planning/divergence-audit-2026-Q4.md`, 2026-10-02)

| # | Recommendation | Status | Evidence |
|---|---|---|---|
| 1 | Close duplicate upstream-sync issues #282–#440 | DONE | All closed by 2026-10-21 (#637 last). |
| 2 | Make `upstream-sync.yml` comment on the open issue, not open a new one | OPEN | Still `github.rest.issues.create` (line 169). |
| 3 | Absorb upstream as the first story of the next sprint | DONE | Pass A 10-12, Pass B 10-18, Pass C 10-19, Sprint 48 10-20. 0 behind. |
| 4 | Remove the mini-player ✕ that the fork promised in Bayaan #315 | DONE | Sprint 45 (`55405337`). No `mini-player-close` in `components/`. |
| 5 | Sentry release fallback `'com.qariah.app'` → `branding.bundleId` | OPEN | `services/diagnostics/qariahSentryOptions.ts:42`. The simplify review skipped it on purpose (release-health matching). |
| 6 | `ErrorBoundary.tsx` "Qariah hit…" → `branding.appName` | PARTIAL | Text goes through `qariah:errorBoundary.*`; the English fallback literals at lines 121 and 125 still name Qariah. |
| 7 | `scripts/resize-splash-images.js` points at `ios/Bayaan/` | OPEN | Identical to upstream; the folder does not exist in the fork. |
| 8 | Remove 7 dead allowlist entries | OPEN | Now in `scripts/check-branding.sh` line 52. |
| 9 | Upstream PR: persist-hydration guard | IN REVIEW | Bayaan #380, opened 10-17, no review. |
| 10 | Upstream PR: audio load path | OPEN | Drafts in `planning/upstream-drafts/sprint-45/`; not posted. |
| 11 | Upstream PR: store selectors | PARTIAL | #316 (SurahCard) merged 10-05. `SurahItem` and the other call sites not sent. |
| 12 | Upstream PR: Skia deferred dispose (#458) | OPEN | Not posted. |
| 13 | Upstream PR: Mushaf layout #349/#358/#364/#475 | PARTIAL | #364 superseded by upstream `699dccb5` (Pass C). #349, #358, #475 not sent. |
| 14 | Upstream PR: `timestampStore` uses `hasSource()` | OPEN | Still +19/−1. |
| 15 | Fix hooks order in the 3 flag-gated screens | DONE | Sprint 50, TECH_DEBT #236 (line 71). |
| 16 | Upstream reads its own RFC-007 flags | OPEN | Upstream reads flags in 2 files (`services/car/CarSnapshotService.ts`, `services/widgets/enabledWidgets.ts`). Qariah gates in 26 files. |
| 17 | Upstream PR: ErrorBoundary Sentry + retry | OPEN | Not posted. |
| 18 | Brand-name sweep | PARTIAL | Upstream now uses `branding.appName` in `WhatsNewModal` and `TabletSidebar`. Still open: `appStoreId` (`utils/reviewUtils.ts`), `urls.github` (Settings), `BAYAAN_UPLOAD_*` in `withAndroidSigning.js`, a tab label/icon seam. |
| 19 | Startup timeouts + lazy DB open; RFC-011 code; small fixes bundle | OPEN | None posted. |
| 20 | Prettier 3.8.1 format-only files | DONE | 0 diverged files have an empty `git diff -w`. Reflow hunks remain inside mixed files. |
| 21 | Restore `keyboardShouldPersistTaps` in `BrowseReciters.tsx` | DONE | Lines 712 and 865. |
| 22 | Remove unread flags and the redundant `qariahTranslationsRow` | DONE | `fef54bf0`; Sprint 45 `3a11aac4`. |
| 23 | Remove flag overrides equal to upstream (`verseNotes`, `multiTranslation`, `tafsir`, `sleepTimer`, `backgroundVideoOverlay`) | OPEN | Values equal upstream; only comments differ. |
| 24 | Remove unread branding fields; duplicate `catalogVersionEndpoint` on `QariahBranding` | PARTIAL | Fields removed 2026-10-12. The duplicate stays (`config/branding.d.ts:462`). |
| 25 | Post one round-up comment upstream | OBSOLETE | #314–#316 merged 10-05 without it. |
| 26 | Per-file index of the ledger | OPEN | The ledger grew from 1,021 to 1,820 lines. |

### C2. `/simplify` divergence review (`planning/simplify-divergence-review-2026-10-12.md`)

| # | Recommendation | Status | Evidence |
|---|---|---|---|
| 1 | §2 reverts (24 format-only files, S14.3 lint cleanup, 3 flags, 4 branding fields, one slug helper) | DONE | Merged in #581 (`2cc50ea6`); 150 files after. Leftover: the second S14.3 commit `f6a52f8a` (section B1). |
| 2 | §3a Observability out of `app/_layout.tsx` | DONE | `qariahSentryOptions.ts`, `QariahRootEffects.tsx` (S45); `services/qariahBoot.ts` hooks (Pass B). `app/_layout.tsx` still +232/−105 in 14 hunks. |
| 3 | §3a Analytics events into `qariahEvents.ts` | DONE | S45. `events.ts` +1, `AnalyticsService.ts` +95/−4. |
| 4 | §3a One Qariah block in `AppInitializer.ts` | DONE | S45 (`qariahInitConfig.ts`). File still +180/−22 in 5 hunks. |
| 5 | §3a `ReciterProfile` watchdog to a hook | DONE | `useReciterProfileSurahsWatchdog`. |
| 6 | §3b Take upstream for `verseAnnotationsStore` and the reflections components | DONE | Both byte-identical now. |
| 7 | §3b Replace `data/rewayatArabic.ts` with upstream i18n | DONE | Pass C (line 1424). |
| 8 | §3b English locale overlay for Qariah copy | DONE | `i18n/overrides/en.json` + `qariah` namespace. |
| 9 | §3c `branding.extraHomeRows` seam | OPEN | `components/RecitersView.tsx` +333/−47. |
| 10 | §3c Hydration-guard helper upstream | IN REVIEW | #380 (call-site form, not a `persistStorage` helper). |
| 11 | §3c Upstream reads RFC-007 flags | OPEN | See C1 #16. |
| 12 | §3c Wire `branding.catalog`; retire `CatalogProvider` | OPEN | No upstream caller of `getCatalogProvider()`. `services/dataService.ts` +163/−23. |
| 13 | §3c Make `AnalyticsService.capture` public | OBSOLETE | Qariah events use `captureDiagnosticEvent`. |
| 14 | §3c Skip the catalog refresh when `catalogVersionEndpoint` is set | OPEN | `refreshRecitersInBackground()` still runs at `dataService.ts:250` and `:267`. |
| 15 | §3c Delete hook on `verseAnnotationService` | OPEN | Not posted. |
| 16 | §3d Shared script libs | DONE | `scripts/lib/triage-common.mjs`, `google-play-auth.mjs`, `sentry-client.mjs`, `posthog-client.mjs`, `app-ids.mjs`. |
| 17 | §3d Diagnostics helpers (`analyticsStore()`, one `consumeDailyBudget`, `captureSignal()`) | OPEN | `memoryWatch.ts:182` keeps its own `consumeDailyBudget` next to `deviceDailyBudget.ts`; no `captureSignal`. |
| 18 | §3d One `SignInPanel` | OPEN | `components/auth/` has no such file. |
| 19 | §3d Stop the native ANR watchdog in the background | OPEN | `diagnostics.ts:394` enables it once; the AppState listener (`:560`) does not turn it off. |
| 20 | §3d Skip the hidden most-played hook | OPEN | `RecitersView.tsx:672` calls `useMostPlayedReciters` while `most-played` is off. |
| 21 | §3d One-line comment rule | OPEN | Not measured. |
| 22 | §3e Hold until the QF sync decision | HELD | TECH_DEBT #245 open; `services/userState/bookmarks.ts`, `collections.ts` still present. |

---

## D. Upstream PR queue (thebayaan/Bayaan) and ping list

Today is 2026-10-24. Rule (CLAUDE.md): re-ping at 7 days or more, in ONE round-up comment.

| PR | Opened | Review state | Last activity | Age since last activity | Ping? |
|---|---|---|---|---|---|
| [#380](https://github.com/thebayaan/Bayaan/pull/380) persist hydration guard (+660/−77, 19 files) | 10-17 | No review, no comment | 10-17 (commit) | 7 days | Yes — first look. |
| [#362](https://github.com/thebayaan/Bayaan/pull/362) `branding.qfBffBase` (base `feature/qf-integration`) | 10-13 | CHANGES_REQUESTED 10-14 → APPROVED 10-16; MERGEABLE | 10-16 | 8 days | Yes — ask whether to merge into the feature branch now. |
| [#363](https://github.com/thebayaan/Bayaan/pull/363) RFC-022 doc | 10-13 | COMMENTED 10-14 → APPROVED 10-16 | 10-16 | 8 days | Yes — ask to merge (doc only). |
| [#317](https://github.com/thebayaan/Bayaan/pull/317) RFC-020 code (23 files) | 07-23 | Never reviewed; CONFLICTING (DIRTY) | 10-06 (no comment or review since July) | 93 days open | Yes — propose to close. Qariah closed its own RFC-020 PR #284 on 10-20 and plans to redo RFC-020 on upstream's new search (#370). |

Overlap with Osman's open PRs: #389 (morphing mini player) touches the same files as Qariah's MiniPlayer/FloatingPlayer
divergence; #354/#355/#357 (QF content sync) sit on the `feature/qf-integration` line that #362 targets.

Draft round-up comment (NOT posted; suggested on #380, the one that needs a first look):

> Hi Osman — one round-up so I don't ping four threads. #380 (persisted stores keep their data after a failed
> storage read) is ready for a first look. #362 and #363 have your approval; tell me if you want me to wait for
> `feature/qf-integration` before #362 merges. I plan to close #317: it conflicts with the new search (#370), and I
> will redo RFC-020 on top of it. No rush on any of these.

---

## E. Trend

Metric: status-M files against the merge base, excluding `planning/`, `docs/`, `scripts/`, `.claude/`, `.maestro/`,
`assets/`, images, `package-lock.json`, `*.pbxproj`, `Podfile.lock`. The same method was re-run at each earlier commit,
so the rows compare directly.

| Point | Base | Files | Lines (+/−) | Total |
|---|---|---|---|---|
| Q4 audit (`1960fc62`, 10-02) | `ad2434fa` | 171 (report said 164) | +9,189 / −1,937 (report: +9,163 / −1,910) | 11,126 |
| Before simplify (`1dde478f`, 10-12) | `ad2434fa` | 172 (188 with scripts; report said 182) | +9,404 / −1,953 | 11,357 |
| After simplify (`2cc50ea6`, 10-12) | `ad2434fa` | **150** (matches the report) | +9,054 / −1,723 | 10,777 |
| Sprint 45 merged (`fac47aa2`, Pass A) | `8504298b` | 159 | +8,421 / −1,765 | 10,186 |
| Sprint 46 merged (`ee9d4fdd`, Pass B) | `fca03eed` | 181 | +8,794 / −1,851 | 10,645 |
| Sprint 47 merged (`79511c29`, Pass C) | `91c63554` | 199 | +9,347 / −1,998 | 11,345 |
| Sprint 48 merged (`6f3c620b`) | `5a813e23` | 205 | +9,769 / −2,031 | 11,800 |
| **Now** (`11f77f38`; = Sprint 50) | `5a813e23` | **211** | **+10,209 / −2,048** | **12,257** |

- Since the simplify low point: +61 files and +1,480 changed lines (+14%). Since the Q4 audit: +40 files, +1,131 lines (+10%).
- The growth came with the absorptions: Pass B +22 files, Pass C +18, Sprint 48 +6, Sprint 50 +6.
- 47 of the 211 files did not exist at `ad2434fa`. They are new upstream surface that Qariah then changed
  (CarPlay, widgets, i18n, adhkar playback, boot): +734/−89.
- 27 of the 211 are test files (+1,165/−66). The largest is `services/audio/__tests__/ExpoAudioService.test.ts`
  (+528/−15, Qariah cases inside an upstream characterization suite).
- With `scripts/` included (the simplify review's scope): 218 files, +11,307/−2,138 (it was 156 after the simplify).
- Qariah-only added files outside docs, planning, scripts and assets: 199 at Q4 → 441 now (additive, no merge cost).
- The ledger itself grew from 1,021 lines (Q4) to 1,820 lines.

Top diverged inherited files now: `ExpoAudioService.test.ts` 543, `config/branding.js` 431, `ExpoAudioService.ts` 411,
`components/mushaf/main.tsx` 411, `VerseActionsSheet.tsx` 407, `RecitersView.tsx` 380, Settings `index.tsx` 359,
`app/_layout.tsx` 337, `playerStore.ts` 319, `config/featureFlags.ts` 289.

## Notes for the adversarial reviewer

- I did not judge each row's "Upstream-able?" verdict; other agents classify the hunks. Rows 75 and 76 still say
  "⚠️ To check" (open since 2026-10-04).
- "OK" means the named files exist and the claim still matches the code. It does not mean the line counts in the row text are current.
- The Q4 count (164) and my re-run at the same commit (171) differ by 7 files. The report's exact exclusions are unknown.
  The simplify figure (150) matches my method exactly.
