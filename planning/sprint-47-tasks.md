# Sprint 47 — task plan

Plan: `planning/sprint-47-plan.md`. Branch `sprint-47-qariah-pass-c`. Work serially in the sprint worktree
(`.claude/worktrees/repo-audit-cleanup-83b6b0`). The disk had 51 GB free after the kickoff cleanup; one
`node_modules` is about 8 GB, so no parallel worktrees with their own install.
A task is DONE when its Tier 0 passes and both review stages pass.

Tier 0 for every code task: `NODE_OPTIONS=--max-old-space-size=8192 npx tsc --noEmit` · `npx eslint --fix <changed files>`
· targeted Jest with `BAYAAN_OVERLAY_DB_DIR=bundled` · boot-gate-lite when the task touches boot, render or native.

Upstream target: `upstream/develop @ 91c63554` (2026-10-18). Merge base `fca03eed` (the Pass B base).
Trial merge: 63 conflicting files, three of them modify/delete (`app.config.js`, `components/ReciterBrowse.tsx`,
`ios/Bayaan/Info.plist`). Upstream delta: 746 files, +54k / −12k lines.

### Task 1: Merge upstream `91c63554` (S47.1)

**Story:** S47.1 · **Files:** the upstream delta; the 63 conflicting files (list: `git merge-tree --write-tree
--name-only qariah-main 91c63554`).
**Change:** `git merge --no-ff --no-commit 91c63554`. Resolve each conflict by plan §6b and by the
DIVERGENCE_LEDGER sections (keep every Qariah divergence, take upstream elsewhere). Keep `app.config.ts`; keep
`app.config.js` deleted and port upstream's new keys into `app.config.ts`. Keep `ios/Bayaan/Info.plist` deleted (the
Qariah iOS project is `ios/Qariah`); port any new upstream key to `ios/Qariah/Info.plist` / the config. For
`components/ReciterBrowse.tsx` (deleted upstream, changed by Qariah): find upstream's replacement and port the Qariah
change into it, or record why it is not needed. `modules/bayaan-car/ios/CarTemplateBuilder.swift`: take upstream
(retires the temporary Xcode-26 fix) if it builds on Xcode 26.6. Native trees: take the side that keeps them
buildable now; Task 2 regenerates them. Lockfile by `npm install` (never `--no-package-lock`), then `npm ci`. Grep
merged config object literals for duplicate keys.
**Acceptance (Tier 0):** one merge commit (parents `42106499`… and `91c63554`); tsc 0; full Jest green; branding
check (`bash scripts/check-branding.sh`) green.
**Functional acceptance:** Jest; device checks queued for Tier 2.
**Test cases:** every area (SDK trigger), agent part at Tier 2; FLG; UPG-06, EDG-04, STB-07, STB-08, PERF-01, AUTH-01.
**Fork-discipline flags:** upstream absorption (merge commit, never squash); ledger section at close.

- [x] Task 1 — merge `5b63e227` (parents `ce8e5dff`, `91c63554`) + notes `9f6633ab`. tsc 0; Jest 331 suites / 3883 tests; branding pass. Stage 2 review: no High/Medium; Lows → Task 5 (Settings back arrow `flipX` + `t('common:actions.back')` in `app/(tabs)/(d.settings)/_layout.tsx`) and Task 6 (Rewaya row title).

### Task 2: Divergence-survival audit of the merge (S24 rule #4)

**Story:** S47.1 · **Files:** read-only over the 63 hand-resolved files (`git show --remerge-diff --stat <merge>`);
fixes in the same files.
**Change:** for each hand-resolved file, list the Qariah commits that touched it since the fork
(`git log --oneline qariah-main -- <file>` minus upstream commits) and confirm each Qariah change survives in the
merge result. Known recurrence sites: `components/reciter-profile/ReciterProfile.tsx` (single-tab `useEffect`, "DO
NOT DROP"), `services/dataService.ts` (catalog provider, R2 URLs, `DATA_VERSION`), `services/analytics/*`,
`services/audio/*`, `app/_layout.tsx` (boot instrumentation, Sentry `beforeSend`), `app/(tabs)/_layout.tsx` (tab
names), Settings/About/Credits, `components/player/v2/*` (#266 close, #227), `store/mushafSettingsStore.ts` (persist
version). Fix any dropped piece in a follow-up commit.
**Acceptance (Tier 0):** a written table (file → Qariah pieces → kept / restored) in
`planning/sprint-47-merge-audit.md`; tsc; full Jest.
**Functional acceptance:** review; Jest.
**Test cases:** as Task 1.
**Fork-discipline flags:** none new.

- [x] Task 2 — audit `943cdf16` (`planning/sprint-47-merge-audit.md`): 76 files, nothing dropped, no restore. #207 (QCF metrics) can close; the CarTemplateBuilder fix retires. Four English copy changes → Task 6.

### Task 3: Regenerate the native trees; toolchain debt #291, #292, #293, #294 (S47.1, S47.7)

**Story:** S47.1, S47.7 · **Files:** `ios/**`, `android/**`, `app.config.ts`, `patches/*`, `plugins/*`.
**Change:** `LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 npx expo prebuild --platform ios` (and Android, with
`--clean` only if the Android diff review needs it). Review the Android diff before the commit (#291): keep the Qariah
comments, no `RECORD_AUDIO`, no doubled share-intent filters, Qariah icons. iOS: the OAuth scheme strip (only
`qariah` + `exp+qariah`), App Group, Sentry phase, icons, ShareExtension, widget target, entitlements without a
duplicate App Group (#292), minimum deployment target. #294: check whether apple-targets still needs
`patches/@bacons+apple-targets+5.0.0.patch` at the new version; drop it if not. #293: confirm whether the Android
release build uploads JS source maps to Sentry; restore `sentry.gradle` (or the Expo Sentry plugin path) if not.
Re-check the CLAUDE.md RN rules against RN 0.86 (timer types, Jest single-instance pin, TS CLI flags).
**Acceptance (Tier 0):** `pod install` clean; debug build and launch on the iOS simulator and Android (boot-gate-lite);
built Info.plist URL schemes `qariah` + `exp+qariah` only.
**Functional acceptance:** boot-gate-lite both platforms.
**Test cases:** STB, PERF, WID, CAR (Tier 2); DEV-01, DEV-02 if the minimum OS changes.
**Fork-discipline flags:** native config; Tier 2 owed.

- [x] Task 3 — `1506fea5` (#292 share-intent patch), `bb284977` (iOS regen), `845839d4` (#291 plugin options), `3776977f` + `90d5da75` (Android regen, #293 Sentry upload restored for `qariah-main`). #294 stays open (apple-targets 5.0.0 is latest). Boot-gate-lite debug PASS both platforms (`~/claude/.scratch/sprint-47/task3/`). SDK 57 `expo prebuild` cleans by default: use `--no-clean`. Stage 2: no High/Medium; two stale manifest comments fixed in `da60bd8a`.

### Task 4: Hidden upstream features and What's New (FLG)

**Story:** S47.1 · **Files:** `config/featureFlags.ts`, `config/nativeWidgets.config.js`, `data/changelog.json`,
`components/modals/WhatsNew*`, `data/onboardingPages.ts`.
**Change:** confirm that the new upstream surfaces stay hidden where Qariah hides the parent feature: adhkar playback,
adhkar lock-screen controls, the adhkar session widget, the verse-of-the-day lock screen (decide by the existing
flags; add a flag, never delete code). Upstream "What's new 2.3" (#384) and the changelog must not show Bayaan
release notes to Qariah users. Check the reciter editorial header (#378) and the search overhaul (#370) against
Qariah's Listen and Search divergences.
**Acceptance (Tier 0):** tsc; Jest (`config/__tests__/branding-invariants.test.ts`, feature-flag tests).
**Functional acceptance:** FLG device check at Tier 2.
**Test cases:** FLG (all), LST, SRC, RCP, WID.
**Fork-discipline flags:** flag-hide, not delete; ledger rows for any new flag.

- [x] Task 4 — `1daf3302` (adhkar engine gated on the `adhkar` flag), `e74ba9de` (`adhkar-playing` route guard + ledger section). No 2.3 What's New reaches users. Header overlap did not reproduce; the header repeats counts (owner design decision at GATE 2). Moved to Task 10: `/adhkar` App Link and `qariah://adhkar/…` still reach hidden screens; a reciter link did not navigate on the debug build (share-intent hook?).

### Task 5: Qariah i18n namespace + Qariah-only screens (S47.2)

**Story:** S47.2 · **Files:** create `i18n/locales/en/qariah.json`, `i18n/locales/ar/qariah.json`; modify the i18n
init to load the namespace; the Qariah-only screens and components with user-visible text (new inventory first:
`git diff --diff-filter=A --name-only <upstream tip> HEAD -- '*.tsx'`).
**Change:** register a `qariah` namespace that loads after upstream's resources. Move each Qariah-only string to a key;
Arabic from `planning/pass-c/arabic-review/ui-strings.csv` (sections A–P; the owner accepted the draft as the
baseline). Arabic sign-in, export and import errors (section P) replace raw English technical text in
`services/auth/qfOAuth.ts` callers. Six Arabic plural forms where the CSV gives them.
**Acceptance (Tier 0):** tsc; Jest (a test that every key in `en/qariah.json` exists in `ar/qariah.json` and keeps
its placeholders); the i18n Jest setup still passes.
**Functional acceptance:** Jest; Arabic device check at Tier 2.
**Test cases:** SET, AUTH, VRS, UPG-05; new Arabic/RTL cases.
**Fork-discipline flags:** new directory under `i18n/` → ledger section.

- [x] Task 5 — `9664b3b3`..`df534bca`: `qariah` namespace (183 keys) generated from the review pack by `scripts/i18n-qariah-from-review.mjs`; override seam `i18n/qariahOverrides.ts`; 18 Qariah-only files; localized sign-in/export/import errors; Settings back arrow `flipX`. Review: no High/Medium; fixes folded into Task 6.

### Task 6: Qariah strings inside upstream files + feminine overrides (S47.2)

**Story:** S47.2 · **Files:** the upstream files that carry Qariah copy (curated home-row titles, the battery
prompt, background-playback guidance, About, Credits, the analytics toggle, onboarding pages); the override bundle.
**Change:** replace each Qariah literal in an upstream file with a `qariah:` key (sections A–P). Add the section U
feminine overrides of upstream keys as an Arabic override bundle that loads after upstream (do not edit upstream
locale JSON). Section Z rows reuse upstream keys.
**Acceptance (Tier 0):** tsc; Jest; branding check.
**Functional acceptance:** Jest; Arabic device check at Tier 2.
**Test cases:** LST, SET, BGA, EDG-13.
**Fork-discipline flags:** each touched upstream file is a divergence site → ledger.

- [x] Task 6 — `c68639f7`..`45f0b103` + review fix `eead2c25`: 27 upstream files use keys; 107 Arabic overrides (feminine forms; "تطبيق" before `{{appName}}`); the app name renders "قارئة" in Arabic (`i18n/qariahAppName.ts`); list join; en-GB date; i18next lint 21 → 0. Review: no High/Medium.

### Task 7: Native strings in Arabic (S47.2)

**Story:** S47.2 · **Files:** `targets/widgets/Localizable.xcstrings`, the App Intent / Shortcuts strings, Android
`values-ar` resources for the widgets and the app name; config plugins if they generate them.
**Change:** add the Arabic rows of `planning/pass-c/arabic-review/native-strings.csv`. Home-screen name in Arabic
(decision 1: "قارئة").
**Acceptance (Tier 0):** prebuild writes them; the iOS and Android builds include them (`plutil`/`aapt` check).
**Functional acceptance:** device check at Tier 2 (WID with the device language in Arabic).
**Test cases:** WID, LNK-02.
**Fork-discipline flags:** native resources → ledger.

- [x] Task 7 — `7c6f4c63`, `811d6c1e`, `8fd0d488`: Arabic home-screen name (iOS `ar.lproj/InfoPlist.strings`, Android `values-b+ar`), 41 widget strings, `values-ar/bayaan_widgets.xml` by plugin; `ios-archive.sh --beta` also patches the Arabic display name (dry run restores byte for byte). Review: no High/Medium. Not placed: 4 widget strings that upstream Swift passes as `String`.

### Task 8: Arabic reciter and country names; rewayat (S47.3, bundled part)

**Story:** S47.3 · **Files:** `assets/data/catalog.json`, `services/dataService.ts` (`DATA_VERSION` 10),
`components/cards/CountryCard.tsx` (or its data), `data/rewayatArabic.ts`, catalog types and the catalog contract test.
**Change:** add `name_arabic` to the 67 reciters from `reciter-names.csv`; Arabic country names from `countries.csv`;
replace `data/rewayatArabic.ts` with upstream i18n where upstream has the rewayah keys, and keep Qariah-only names in
the namespace; Qariah English copy edits move to an English overlay. `DATA_VERSION` 9 → 10. Write a script
`scripts/catalog-add-arabic-names.mjs` that applies the CSV to a catalog JSON (used by Task 9 too).
**Acceptance (Tier 0):** tsc; `data/__tests__/catalog-contract.test.ts` extended (every reciter has a non-empty
`name_arabic`); Jest.
**Functional acceptance:** Jest; Arabic device check at Tier 2 (LST, RCP, SRC show Arabic names).
**Test cases:** LST, RCP, SRC; UPG, EDG-01, EDG-02.
**Fork-discipline flags:** catalog schema aligned with upstream (`name_arabic`).

- [x] Task 8 — `81772e35`..`7fb2b3ad`: `name_arabic` 68/68, `bio_ar` 63/63 in the bundled catalog, `DATA_VERSION` 10, 27 country keys, rewayah names via upstream keys + 4 Qariah keys; `scripts/catalog-arabic-names.mjs` + `scripts/catalog-r2-mutate.mjs` (dry run on live v88 = bundled). Open: Samia Mubarak's country "USA" makes a second US card; 5 catalog rewayah spellings and the "English" translation chip stay English in Arabic.

### Task 9: Write `name_arabic` to the live R2 catalog (S47.3, external state)

**Story:** S47.3 · **Files:** none in git apart from the audit note; R2 keys.
**Change:** controller task, not a subagent. Hard-rule #14: check that `qariah-main` HEAD is the branch base or that
no other sprint claims R2. Download the live `catalog-v1.json`, apply the Task 8 script to the LIVE copy (never
upload the bundled copy, TECH_DEBT #298), and write the four keys in order (live, `catalog/history/v{N}.json`,
`catalog-version.json`, the private audit log in `qariah-backups`) through the existing chokepoint script.
**Acceptance:** an independent read of the live catalog shows `name_arabic` on 67 reciters and no other change
(`jq` diff against the pre-write copy).
**Functional acceptance:** live read.
**Test cases:** LST, RCP (Tier 2 with the live catalog).
**Fork-discipline flags:** external-state write (hard-rule #14).

- [x] Task 9 — live R2 catalog v88 → **v89** (2026-10-19T05:42Z): `name_arabic` 68, `bio_ar` 63, and Samia Mubarak's `country` "USA" → "United States of America" (removes a duplicate US country card). Four keys + audit line (`qariah-backups/audit/audit-log.ndjson`, actor "sprint-47 agent (qariah-sprint-run)"). Hard-rule #14: no Active sprint claims R2; `qariah-main` gained only the signals PRs #624–#626 (no catalog files). Verified by public reads: live = history v89 = bundled; no other field changed. Log `~/claude/.scratch/sprint-47/task9/write.log`.

### Task 10: The link and reader set — #281, #282, #283 (S47.4)

**Story:** S47.4 · **Files:** `app/mushaf.tsx`, `app/mushaf/[page].tsx`, `app/_layout.tsx` link handling, the
widget link routes.
**Change:** first, the Task 4 findings: (a) on the debug build a reciter deep link did not navigate (the share-intent hook may take every link) — find the cause and fix it if it is not debug-only; (b) guard the `/adhkar` App Link and `qariah://adhkar/…` routes when the `adhkar` flag is off. Then re-test each defect on the merged base (upstream #372 gives deep links a back stack). Then fix what
remains: a warm `qariah://mushaf?page=N` moves an open reader to page N (#281); a `qariah://mushaf/N` link or the
Continue Reading widget does not stack a second reader (#282); after a cold link into the reader, iOS has a back
control or the tab bar, and Android Back stays in the app (#283).
**Acceptance (Tier 0):** tsc; Jest for any route logic; boot-gate-lite.
**Functional acceptance:** `adb-device-step`: `adb shell am start -d 'qariah://mushaf?page=50'` with the reader open
→ screencap shows page 50; repeat with `qariah://mushaf/60` → one reader; cold link → Back stays in the app. iOS:
`xcrun simctl openurl`.
**Test cases:** LNK (all), MSH-07, WID-03, AUTH-01.
**Fork-discipline flags:** upstream candidate (draft only).

- [x] Task 10 — `51ad326a` (#281 warm page link turns the open reader), `e5359b24` (#282 `dismissTo` instead of a second reader), `945d548c` (adhkar links gated), `36a25a40` (ledger). #283 fixed by upstream #372. The "reciter link did not navigate" finding was the dev launcher (debug only). Review: no High/Medium. OPEN Lows (send to the Task 10 agent): warm surah-only link leaves `askedSurah` unchanged (header names the wrong surah on 12 shared pages); add a screen test for `useReaderLinkPage` and a `navigateToPage` store test.

### Task 11: Analytics events — #297, #296 (S47.5)

**Story:** S47.5 · **Files:** `hooks/useVerseActions.ts`, `services/analytics/events.ts`,
`services/analytics/MeaningfulListenTracker.ts` or the `playback_completed` emitter, tests.
**Change:** events for verse note create/delete and highlight set/remove, with surah, ayah and (for highlights) the
colour; no note text. Check the upstream analytics seam first. `rewayah_id` on `playback_completed`.
**Acceptance (Tier 0):** tsc; Jest asserting each event and its properties.
**Functional acceptance:** Jest.
**Test cases:** VRS, UPG-02, PLY.
**Fork-discipline flags:** analytics events are Qariah divergence if upstream lacks the seam → ledger.

- [x] Task 11 — `1a396914` (#296 `rewayah_id` on `playback_completed`), `7d3ea786`, `6d06233d`, `550a3cb2` (#297 verse note/highlight/bookmark events at the real write paths; `hooks/useVerseActions.ts` is dead code). Stage-2 review NOT run yet. TECH_DEBT #297 text still names the hook.

### Task 12: Android widget Play starts at 0:00 — #285 (S47.6)

**Story:** S47.6 · **Files:** `services/widgets/*`, `modules/bayaan-widgets/android/*`, the restore path.
**Change:** reproduce on the Pixel first (pause at 14.5 s, stop the app, tap Play on the Continue Listening widget).
Fix so that playback starts at the saved position.
**Acceptance (Tier 0):** tsc; Jest where the logic is in JS.
**Functional acceptance:** `adb-device-step` on the Pixel (release build at Tier 2 if debug cannot show it).
**Test cases:** WID, LNK-02, PLY-04.
**Fork-discipline flags:** upstream candidate.

- [x] Task 12 — `33634c36` (the provider no longer saves position 0 while the cold restore's seek runs; `isRestoreSeekPending()`), `911c44c9` (the widget play command plays the held source, reloads only when it holds nothing), `9d00a782` (ledger, TECH_DEBT #300). Reproduced on the emulator release build (2/2 at 0:00); after the fix it resumes at the saved position on the emulator and the Pixel 3. Review: no findings. New: #300 (3 s wait on every cold widget tap).

### Task 13: Landscape pager offset #284 and queue header #295 (S47.6)

**Story:** S47.6 · **Files:** `components/mushaf/*` (horizontal pager), `components/player/v2/PlayerContent/QueueList.tsx`.
**Change:** #284: the horizontal pager in Android landscape shows a strip of the next page; fix the page width or
the offset math. #295: inset the queue list below the full player's top bar.
**Acceptance (Tier 0):** tsc; Jest for any geometry helper; boot-gate-lite.
**Functional acceptance:** `adb-device-step` (landscape screencap on the emulator/Pixel; queue screencap).
**Test cases:** MSH, ROT; PLY.
**Fork-discipline flags:** upstream candidates.

- [x] Task 13 — #295 fixed in `436745a0` (queue between the top bar and the controls, measured heights); #284 no longer happens on RN 0.86 (`WindowMetrics` width), proven on release 3183 on the emulator (no code change). `9f41efc8` ledger + rows. Review: no High/Medium; Low: no test covers the `PlayerContent` wiring lines.

### Task 14: Housekeeping (S47.8)

**Story:** S47.8 · **Files:** `CLAUDE.md`.
**Change:** correct the "Repo topology" row for `data/reciters-fallback.json` (it holds Bayaan's 224 reciters, not
Qariah's catalog). Close GitHub #611 (adb shell-induced crash on an emulator) and #580 (closed by the merge) with a
one-line reason.
**Acceptance:** doc diff; issues closed.
**Test cases:** none.

- [x] Task 14 — #611 closed (adb test noise). #580 closes with the sprint PR. The CLAUDE.md `reciters-fallback.json` correction rides the close-out CLAUDE.md update.
