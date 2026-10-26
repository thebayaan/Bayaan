# Retro — Sprint 47 (Pass C: Expo SDK 57 and the Arabic UI, then the link and reader set)

**Closed 2026-10-19.** Autonomous run through `qariah-sprint-run`. Branch `sprint-47-qariah-pass-c`, worktree
`.claude/worktrees/repo-audit-cleanup-83b6b0`, base `qariah-main @ 863bde79`. The owner approved GATE 1 on
2026-10-18. Detail: `planning/sprint-47-plan.md`, `planning/sprint-47-tasks.md`,
`planning/sprint-47-merge-notes.md`, `planning/sprint-47-merge-audit.md` and
`planning/handoffs/handoff-sprint-47.md`. Sprint PR: [#628](https://github.com/omar-zarka/qariah-v2/pull/628)
(open; the owner merges it with a merge commit, never a squash).

## Headline

Sprint 47 absorbed upstream Bayaan at `91c63554` (Pass C, TECH_DEBT #242) with a merge commit, shipped Qariah's own
Arabic text from the owner-accepted review pack, and fixed the link and reader set. All 14 tasks are done. Tier 1 is
green. The Tier-2 release gate result is: PASS on both platforms at `81c8304d`, 3.2.2 (3203). Android: release APK on the Pixel 3, smoke 4/4, Stage-2 regression 9/9, no FATAL in logcat. iOS: Release build on the iPhone 16 Pro simulator (iOS 18.2), smoke 4/4, Stage-2 regression 9/9; the test iPhone 15 Pro (iOS 27) launches the Release build past splash, with no crash log. BrowserStack: not run (no minutes). The first run at `2dbd1cc8`, 3.2.2 (3191), found two flows that no longer matched the Pass C screens (fixed in `e69be8ef`) and nine Arabic display defects (fixed in `e786ef7c`, `661a49b3`, `02a0c2f5`, `d63d6ae7`, `81c8304d`). Evidence: `~/claude/.scratch/sprint-47/tier2/` and `~/claude/.scratch/sprint-47/tier2b/`.

## What landed

- **Pass C merge** (`5b63e227`; 63 conflicting files, 3 of them modify/delete): Expo SDK 57, React Native 0.86.3,
  upstream's Arabic UI and RTL, and 25 more upstream PRs. The survival audit (`planning/sprint-47-merge-audit.md`,
  76 files, two script passes and a read of the high-risk files) found no lost Qariah piece. The temporary
  `CarTemplateBuilder.swift` fix is retired (upstream's file). Upstream `699dccb5` supersedes the Qariah QCF metrics
  fix, so the upstream PR that TECH_DEBT #207 owed is not necessary.
- **Native** (Task 3): iOS and Android regenerated with `expo prebuild --no-clean` (`bb284977`, `3776977f`). Three
  Android prebuild outputs are now plugin-driven (`845839d4`, #291 partial). The share-intent App Group is added once
  (`1506fea5`, #292). The Android Sentry source-map upload is back on `qariah-main` (#293).
- **Hidden upstream surfaces** (Task 4, Task 10): the adhkar engine starts only with the `adhkar` flag (`1daf3302`);
  the `adhkar-playing` route and the whole adhkar route group leave when the flag is off (`e74ba9de`, `945d548c`).
  Upstream's What's New 2.3 and its 2.3 onboarding pages do not reach Qariah users.
- **Arabic UI** (Tasks 5–7): the `qariah` i18n namespace (183 keys, six Arabic plural forms) and the override seam
  `i18n/qariahOverrides.ts`, generated from `planning/pass-c/arabic-review/` by script; 27 upstream files use keys;
  107 Arabic overrides of upstream keys (feminine forms); the app name "قارئة" in Arabic text; localized sign-in,
  export and import errors; the Arabic home-screen name and 41 widget strings.
- **Catalog Arabic** (Tasks 8–9): `name_arabic` (68) and `bio_ar` (63) in the bundled catalog (`DATA_VERSION` 10)
  and in the live R2 catalog v89 (2026-10-19T05:42Z, four keys and an audit line, hard-rule #14 checked first).
  Samia Mubarak's country "USA" → "United States of America" (one US country card, not two). Arabic country names
  (27 keys); rewayah names through upstream keys.
- **Links** (Task 10): a warm page link turns the open reader (#281, `51ad326a`; a surah link also names its surah,
  `78ad0959`); a reader link hands off with `router.dismissTo`, so there is one reader (#282, `e5359b24`). #283 needed
  no change (upstream #372).
- **Analytics** (Task 11): `rewayah_id` on `playback_completed` (#296, `1a396914`); five verse note, highlight and
  bookmark events at the real write paths (#297, `7d3ea786`, `6d06233d`, `550a3cb2`).
- **Player and widgets** (Tasks 12–13): the widget Play keeps the saved position (#285, `33634c36`, `911c44c9`); the
  queue list clears the full player's top bar and controls (#295, `436745a0`). #284 no longer happens on React
  Native 0.86 (no code change).
- **Housekeeping** (Task 14): GitHub #611 closed; #580 closes with PR #628. The CLAUDE.md
  `data/reciters-fallback.json` row is corrected.
- **Size:** 294 commits in `863bde79..2dbd1cc8`, of which 64 are Sprint 47 commits (the rest come from upstream);
  854 files changed, +64,256 / −12,305 lines (`git diff --shortstat 863bde79..2dbd1cc8`).

## What did not land

- **Ops-console fields** for `name_arabic` and `bio_ar` (separate repository; TECH_DEBT #301).
- **Some Arabic gaps:** five catalog rewayah spellings, "Al-Kisa'i" and the translation rewayat stay English in
  upstream screens (#304); four widget rows, "Paused", "Resume" and the App Shortcut phrases stay English (#305).
- **No upstream post.** The upstream candidates are recorded in the ledger (list in the handoff). No draft file was
  written in `planning/upstream-drafts/sprint-47/`.

## Verification

- **Tier 0:** each task ran tsc, ESLint on the changed files and targeted Jest, then the two-stage review. No task
  review found a High finding.
- **Whole-branch `/code-review` (high)** over `5b63e227..HEAD`: 6 findings, none High. Fixed in `14841fe2`: a re-tap on
  the colour that is already set sent `verse_highlight_set`; the support and feature-request mail subjects are English
  in every language again; a sign-in failure keeps a Sentry breadcrumb; `ErrorBoundary` falls back to English when
  the i18n layer fails. Skipped and recorded: `data/countryCollections.ts` imports the i18n catalog helper (MMKV at
  import, #303); no render test for the `PlayerContent` #295 wiring (#307).
- **`/security-review`:** no High or Medium. Fixed in `2dbd1cc8`: the sign-in breadcrumb sends only
  `classifySignInFailure(...)`, never raw error text; the history snapshot PUT in `scripts/catalog-r2-mutate.mjs` uses
  `IfNoneMatch: '*'`. Open Low: the audit-log append is a read-modify-write with no condition (#302).
- **Tier 1** at `76d54d91` (2026-10-19): `tsc --noEmit` 0 errors; Jest (`BAYAAN_OVERLAY_DB_DIR=bundled`) 353 suites
  and 4,050 tests pass; CI's blocking duplicate-key check, branding, URL-leak, portable-paths and the hook tests pass.
  ESLint: 259 errors and 981 warnings, advisory in CI. None is in a file that only Qariah changed: the rest are
  upstream lines, and 120 are `prettier/prettier`. Logs: `~/claude/.scratch/sprint-47/tier1/`.
- **Baseline:** the kickoff debug boot gate passed on both platforms at `863bde79`. Task 3 ran a debug boot-gate-lite
  on both platforms after the native regeneration (`~/claude/.scratch/sprint-47/task3/`).
- **Tier 2 (release boot gate, both platforms) and the Stage-2 regression:** PASS on both platforms at `81c8304d`, 3.2.2 (3203). Android: release APK on the Pixel 3, smoke 4/4, Stage-2 regression 9/9, no FATAL in logcat. iOS: Release build on the iPhone 16 Pro simulator (iOS 18.2), smoke 4/4, Stage-2 regression 9/9; the test iPhone 15 Pro (iOS 27) launches the Release build past splash, with no crash log. BrowserStack: not run (no minutes). The first run at `2dbd1cc8`, 3.2.2 (3191), found two flows that no longer matched the Pass C screens (fixed in `e69be8ef`) and nine Arabic display defects (fixed in `e786ef7c`, `661a49b3`, `02a0c2f5`, `d63d6ae7`, `81c8304d`). Evidence: `~/claude/.scratch/sprint-47/tier2/` and `~/claude/.scratch/sprint-47/tier2b/`. Evidence:
  `~/claude/.scratch/sprint-47/tier2/`.
- **Case results:** on 3.2.2 (3191), release builds. PASS: QP-05 (both), QP-08 (Android), LNK-02 (both), LNK-04 (both), LNK-05 (Android), LNK-06 (both), I18N-01 (both), I18N-05 (Android), I18N-06 (Android), I18N-08 (Android, partial), I18N-09 (Android). FAIL then fixed: I18N-02 (both), I18N-03 (Android), I18N-04 (Android), I18N-05 (iOS), I18N-08 (iOS) — English reciter names in the players, a cut rewayah label, a cut Shuffle label, digits converted inside handles and licences, and Arabic aligned left on iOS. The fixes were checked on debug builds on both platforms (`~/claude/.scratch/sprint-47/arfix/`); the I18N cases were not run again on the 3203 release build. WID-10: PASS on the emulator release build in Task 12. NOT RUN: I18N-04 screen-reader part, I18N-03 bio toggle (no Arabic bio is longer than 240 characters), I18N-08 sign-out sheet (needs a signed-in account) and tablet sidebar (no tablet).
- **External write:** live R2 catalog v88 → v89 (Task 9), verified by public reads: live = history v89 = bundled; no
  other field changed. Log: `~/claude/.scratch/sprint-47/task9/write.log`.

## Post-close checks (2026-10-19, TECH_DEBT #313)

After PR #628 and PR #638 merged, the Arabic cases ran on release builds, as #313 asked.

- **Android, 3.2.2 (3203) release APK, Pixel 3:** I18N-02, I18N-03, I18N-04, I18N-05 and I18N-08 PASS. The only
  English text was the known #304 and #311 text. PR #638 fixed it, and the 3210 release APK (`qariah-main` app code)
  shows those places in Arabic.
- **iOS, Release simulator build of `c8821263` (iPhone 16 Pro, iOS 18.2), Arabic device:** the same cases PASS,
  with the onboarding in Arabic. One defect: on the first launch after install, the Listen tab rows start one card
  from the right edge, and the country row is empty (#314, 2 of 2 fresh installs).
- **Signed in (2026-10-20, 3260 release APK, Pixel 3, Arabic):** the I18N-08 sign-out sheet PASS
  ("هل تريد تسجيل الخروج من تطبيق قارئة؟"); the v1 restore sheet also names the app correctly. The sheet was cancelled.
- **Not run:** the I18N-03 bio toggle (no catalog bio is longer than 240 characters), the tablet sidebar (no tablet),
  and the Android onboarding in Arabic (iOS covered it).
- **Also found:** #315 (blank reader pages after the device language changed between two launches, seen 1 time) and
  #316 (unlabelled word-by-word checkboxes, upstream code).
- **Lesson:** a debug build on a used install did not show #314. Run the Arabic cases on a release build and on a
  fresh install.

Evidence: `~/claude/.scratch/sprint-47/td313/`.

## Regression suite (Step 6.5)

- **New area I18N** in `docs/operations/regression-test-plan.md`: I18N-01 to I18N-09 (the language switch, RTL
  layout, the Arabic reciter profile, Settings mirroring, the Mushaf in Arabic, Arabic search with Arabic-Indic and
  Persian digits, the Arabic home-screen name and widgets, the app name in sentences, the restored English wording).
  I18N-07 is `owner`; the others are `agent`.
- **New cases:** LNK-04, LNK-05, LNK-06 (the Task 10 link behavior and the adhkar link gate); WID-10 (the #285
  cold-restore race on the emulator release build).
- **Changed cases:** LNK-02, MSH-07, WID-03, WID-04 and ROT-05 now say what passes after the #281–#285 fixes. LNK-02
  says to test cold links on a release build.
- **Path table:** rows for `i18n/`, `i18n/locales/`, `i18n/overrides/`, the native string files
  (`withQariahNativeStrings.js`, `i18n/native/`) and the adhkar route gate; the link row names
  `components/mushaf/ReaderLinkRedirect.tsx` and `hooks/useReaderLinkPage.ts`.
- **No new Maestro flow** at this close-out. Each new `agent` case with "—" in its Maestro column is a flow to write.
- **Owner-case conversion: none.** The owner cases that remain need a physical device, the home screen, a lock
  screen or a real account; I18N-07 needs the home screen of a phone in Arabic.

## What went well

- The trial merge and the per-file notes made a 746-file upstream delta one reviewable merge commit, and the
  two-pass survival script proved that no Qariah piece was lost.
- Nobody typed Arabic. The scripts generate every Arabic string from the review pack, and `--check` modes keep the
  JSON in step with the CSV.
- The hard-rule #14 check ran before the R2 write, and the write went through a script that starts from the live
  catalog (not the bundle, TECH_DEBT #298).
- #284 got a root cause, not a patch: React Native 0.86 changed the Android window size source, which removed the
  defect with no app change.
- The emulator release build reproduced #285 when the Pixel 3 could not.

## What went badly

- **Expo CLI 57 cleans by default.** The first plain `expo prebuild` deleted and made again `ios/`, and it also
  deleted the gitignored `ios/ExportOptions.beta.plist`. The run was reverted; `--no-clean` is now the rule, and
  `scripts/bootstrap-worktree.sh` restores the plist.
- **A debug-build artifact looked like a defect.** Task 4 reported that a reciter link did not navigate. The cause
  was the dev launcher, which takes a cold link on a debug build. Test cold links on a release build.
- **The Pixel 3 is too slow for some races.** It did not open the #285 race in 8 tries.
- **A Jest setup import broke 9 storage suites.** A global setup that imported `@/i18n/qariahAppName` loaded the
  language module, which reads MMKV, before the MMKV mocks of those suites.
- **The disk needed cleanup two times** (the npm and CocoaPods caches, simulator data, the Gradle transforms cache).
- **The run paused once on a usage limit** after Tasks 10–11 (`62b0c13e`).
- **TECH_DEBT #297 named dead code.** `hooks/useVerseActions.ts` has no callers; the events went to the real write
  paths (#309).

## New standing rules (candidates; CLAUDE.md has the folded form)

1. Run `expo prebuild` with `--no-clean` (Expo CLI 57 cleans by default). After a cleaning prebuild, run
   `scripts/bootstrap-worktree.sh` again.
2. Three Android prebuild outputs are plugin-driven now (`recordAudioAndroid: false`,
   `allowDynamicLocaleChangesAndroid: false`, the expo-share-intent patch); still restore the comments and icons
   by hand (#291).
3. Test a cold deep link on a release build.
4. When the Pixel 3 does not show a timing defect, run the emulator release build.
5. Do not import an i18n module from a global Jest setup file.
6. Put Qariah text in the `qariah` namespace and Qariah wording of an upstream key in `i18n/overrides/`; never edit an
   upstream locale file; generate the Arabic by script.
7. Change a live catalog field with `scripts/catalog-r2-mutate.mjs`, never with the bundled copy.
8. The CI ESLint step is advisory; compare its count with the base.
9. React Native 0.86 reads the Android window size from `WindowMetrics`; the release lines still have the #284 strip.

## TECH_DEBT delta

- **Resolved (moved to `TECH_DEBT_ARCHIVE.md`, under their own section headings):** #242, #207 (the QCF metrics row),
  #281, #282, #283, #284, #285, #292, #293, #295, #296, #297.
- **Updated:** #291 (PARTIAL: three outputs are plugin-driven), #294 (apple-targets 5.0.0 is still the latest).
- **New:** #301–#309. Next id: #310. After the close: #313 resolved by the release-build run; new #314–#316; next id #317. #300 (the 3 s wait on a cold widget tap) came from Task 12.
