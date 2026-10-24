# Adversarial review of the divergence audit (2026-10-24)

1. **Status: DONE.** This file gives one deduplicated plan: 18 upstream bundles in send order, 9 downstream
   batches, 9 attacked Qariah features, a QF path, 19 corrections and a divergence target.

2. **What Omar must decide** (agents can do everything else):
   - Post one round-up comment upstream on thebayaan/Bayaan#380. The draft is in section B.0.
   - Close thebayaan/Bayaan#317 (RFC-020 code, no review in 93 days, conflicting).
   - Approve wave 1: three new upstream PRs (B1, B2, B3). Later waves go out only as earlier PRs merge.
   - Delete the four disabled Listen rows and their code (`translations`, `newly-added` reciters, `trending`,
     `most-played`), or keep them (D1).
   - Accept upstream's look for two cosmetic items: the mini-player spacing (#270/#421) and the bold Settings
     back arrow (D2, D3).
   - The Mushaf rotation stage: let an agent try to move it out of `components/mushaf/main.tsx`; if that
     fails, keep it or drop it (D5).
   - Set kill dates: the Android boot-splash experiment (TECH_DEBT #223) and the three report-only probes
     (review-by 2027-01-15) (D8).
   - Before Pass D (no date): keep or drop QuranReflect "Reflections" publish (D6). Agents move the code out
     first either way, so the decision can wait for usage numbers.

3. **Where things are.**
   - Inputs: `planning/divergence-audit-2026-10-24/BRIEF.md`
     and the ten reports in
     `planning/divergence-audit-2026-10-24/`
     (`player_audio.md`, `mushaf.md`, `shell_boot_obs.md`, `listen_ui.md`, `sheets_settings_data.md`,
     `native_build.md`, `seams_qariah_only.md`, `tooling.md`, `fix_archaeology.md`, `ledger_reconcile.md`).
   - This file: `planning/divergence-audit-2026-10-24/adversarial.md`.
   - Prepared upstream branches: `origin/upstream-pr/{audio-load-path, branding-name-sweep, consume-feature-flags,
     mushaf-layout-fixes, skia-deferred-dispose, small-fixes-bundle, startup-timeouts, store-selector-freeze-r3,
     timestamp-has-source}` and three LOCAL-only branches that no phase-1 report mapped to origin:
     `upstream-draft/s45-218`, `upstream-draft/s45-235`, `upstream-draft/s45-237` (PR text in
     `planning/upstream-drafts/sprint-45/`).
   - Repo: worktree `/Users/omarzarka/claude/qariah-v2/.claude/worktrees/repo-audit-cleanup-83b6b0`, HEAD `11f77f38`.

Nothing was edited, committed, pushed or posted. All `git merge-tree` probes ran read-only.

---

## A. Recommendation

Line count is the wrong target; churn is the cost. Three inherited files carry 1,155 Qariah lines in files that
upstream changed 60 times since July (`VerseActionsSheet.tsx` 407 × 21 commits, `components/mushaf/main.tsx`
411 × 19, `app/_layout.tsx` 337 × 20), and `MushafSettingsContent.tsx` adds 183 lines (160 of them re-indent)
in a file with 14 upstream commits. In contrast, `ExpoAudioService.ts` (411 lines) had 1 upstream commit since
July, so its size costs little at merge time. 31% of all added lines (3,147 of 10,209) are comments. This
quarter, do four things in this order. **(1) Cut downstream first**: about 2,500 lines and 20 files go with no
upstream dependency, most of it Tier 1 only (reverts, dead code, moves into Qariah files, a comment diet).
**(2) Run a small, steady upstream queue of VERIFIED fixes that Osman asked for or will obviously want**:
three new PRs now, then one new PR for each merge, smallest and most-asked first. Osman merged 66 of 75 Qariah
PRs, including about a dozen seams with no Bayaan benefit; he declines half-built seams without an RFC,
product changes he does not want, and anything big (#317, +3,070 lines, 93 days with no review). Small
one-file fixes merged in 7–16 days. **(3) Pre-shape for the two big absorptions that come next**: Osman's
#389/#387/#371 (player, tabs, TV) and `feature/qf-integration`. Move Qariah code out of the files those
branches rewrite before they land. **(4) For QF, delete the dead Qariah sync code now, freeze the rest, and ask
Osman for a merge date.** Do not write new seam RFCs this quarter except where upstream already merged the RFC
(RFC-007 flags and catalog, after Osman answers issue #381; RFC-011 code). Do not upstream large Qariah designs
this quarter (the rotation stage, the event-driven audio wait, RFC-023 notifications).

**Evidence: diverged lines × upstream commits since 2026-07-01** (`git rev-list --count --since=2026-07-01 upstream/develop -- <file>`):

| File | Qariah lines | Upstream commits | Product | Main Qariah cause | Fix in this plan |
|---|---|---|---|---|---|
| `components/sheets/VerseActionsSheet.tsx` | 407 | 21 | 8,547 | Notes/Reflections + QF (~296), flag gates (~92) | C4 move-out; B11 flags |
| `components/mushaf/main.tsx` | 411 | 19 | 7,809 | Rotation-stage wrapper re-indent (~206), layout fixes | D5; B7 |
| `app/_layout.tsx` | 337 | 20 | 6,740 | Provider-tree re-indent (~140), boot bounds | later slot RFC (H); C2 |
| `components/MushafSettingsContent.tsx` | 183 | 14 | 2,562 | #234 gate removal (160 re-indent) | C2 two-line form |
| `components/RecitersView.tsx` | 380 | 6 | 2,280 | 9 Qariah rows (~285) | D1; C1 |
| `app/(tabs)/(d.settings)/index.tsx` | 359 | 5 | 1,795 | Account, debug id, support (~280) | C3 move-out |
| `components/sheets/VerseNoteSheet.tsx` | 201 | 8 | 1,608 | QF publish (~200) | C4 |
| `services/player/store/playerStore.ts` | 319 | 4 | 1,276 | Player fixes | B1, B4, B16 |

---

## B. Upstream PR queue

### B.0 PR budget and the round-up comment

Open Qariah PRs upstream: #380, #362, #363, #317 (4). Close #317 → 3. Wave 1 adds 3 → 6, the limit. Ask Osman
to merge the approved #362 and #363: each merge frees one slot. Issue #381 (Qariah's 2026-10-17 question on
flag and catalog wiring, 0 comments) also waits on him; no phase-1 report found it.

Draft round-up comment (owner posts it on #380; not posted):

> Hi Osman, one round-up so I don't ping several threads.
> 1. #380 (persisted stores keep their data after a failed storage read) is ready for a first look. It stops
>    data loss on full devices.
> 2. #362 and #363 have your approval. Can you merge them? For #362, tell me if you prefer to wait for
>    `feature/qf-integration`.
> 3. I'm closing #317. It conflicts with the new search; I'll redo RFC-020 on top of it later.
> 4. #381: a yes or no on the flag wiring and the catalog wiring is enough. If yes, I'll send two PRs, not six.
> 5. `feature/qf-integration`: do you have a rough date for merging it into `develop`? We plan to adopt it.
> 6. Two small items you may prefer to do yourself: `react-native-screens` 4.30.0 fixes a dropped tab tap on
>    iOS 26.1+ (software-mansion/react-native-screens#4862), and `app.config.js` still asks for the
>    microphone (`NSMicrophoneUsageDescription`, `RECORD_AUDIO`) though nothing records. I can send PRs.
>
> Next from us: the `removeFromQueue` loading-state fix you asked for on #315, the Skia dispose crash fix,
> and the SurahItem selectors.

### B.1 Branch verdicts (the nine prepared branches + three local drafts)

All nine `upstream-pr/*` branches sit on `6cce2ddf` (2026-09-20), 744 commits behind. `qariah-main` already
holds every one of these changes merged onto current `upstream/develop` (0 behind), so the cheapest "rebase" is
often a new branch off `upstream/develop` that takes the hunks from `git diff upstream/develop qariah-main`,
plus the old branch's tests and PR text.

| Branch | `merge-tree` vs `upstream/develop` | Verdict | Why |
|---|---|---|---|
| `upstream-draft/s45-237` (local) | clean | **Rebase as is** → B1 | Osman's own #315 follow-up ask. |
| `upstream-pr/skia-deferred-dispose` | 2 conflicts (`SkiaVerseText.tsx`, `WBWVerseView.tsx`; upstream `b8fa1a8c`, `429c9416`, i18n commits) | **Rebase, resolve** → B2 | Small; helper is 77 lines here vs 145 on `qariah-main`. Use this trimmed helper. |
| `upstream-pr/store-selector-freeze-r3` | 1 modify/delete (`components/ReciterBrowse.tsx`, deleted upstream in Pass C) | **Rebase and trim** → B3 | Drop the `ReciterBrowse` hunk; add the 9th site (`RecitersView.tsx:448`). |
| `upstream-draft/s45-235` (local) | 1 conflict (`LockScreenService.ts`, 6 adhkar commits) | **Rebase** → B4 | |
| `upstream-pr/mushaf-layout-fixes` | 1 conflict (`QCFPage.tsx`) | **Rebase and trim** → B7 | Drop `4db57334` and `96f1cd65`, `qcfFontSizing.ts`, `qcfLayoutCache.test.ts`: upstream `699dccb5` fixed #364. Cut the ~150 comment lines. |
| `upstream-pr/timestamp-has-source` | 1 conflict (`store/timestampStore.ts`, 5 upstream commits 2026-10-07/08) | **Rebase** → B9 | 6 code lines. |
| `upstream-pr/branding-name-sweep` | 2 conflicts (`WhatsNewModal.tsx`, `TabletSidebar.tsx`) | **Rebase and trim** → B9 | Drop `84c61767`: upstream already reads `branding.appName` in both files. Keep `appStoreId` + `githubUrl`. |
| `upstream-pr/small-fixes-bundle` | 6 conflicts | **Rewrite** → B14 (+ H) | Drop `054dfc31` and its revert `ace38acc` (net zero); drop `8b956bb6`/`f48d32fb` (Qariah default-reciter UX). Keep What's New iPad, dead `Stack.Screen`s. |
| `upstream-pr/startup-timeouts` | **clean** | **Rebase as is** → B18 (wave 3) | It fails a timed-out step through the existing error paths, which answers the contract worry in SHL E2. |
| `upstream-pr/consume-feature-flags` | 8 conflicts | **Rewrite, split in 2** → B11 | Wait for #381. Build from `qariah-main`'s gates. Player half waits for #389. |
| `upstream-pr/audio-load-path` | 2 conflicts | **Drop most** | Its core is the event-driven load wait (PLY-U9/FIX-U6): not a proven fix, and it caused QP-07. Keep only `a5c57179` (restore owns the player) for B16. |
| `upstream-draft/s45-218` (local) | clean | **Keep for B16** | Early play tap waits for the player (PLY-U11 part 5). |

### B.2 Queue in send order

Score = Bayaan benefit (1–5) × merge likelihood (0–1) × lines Qariah retires ÷ effort (S=1, M=2, L=4).
"Lines retired" counts only the ledger metric (inherited text files); A files and scripts come on top.

| # | Wave | Bundle | Canonical items (source ids) | Branch → action | Files | Bayaan impact | Lines retired | Effort | Likelihood | Score | Verified | Conflicts with open upstream PRs |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| B1 | **1 (now)** | fix(player): settle the loading state a superseded op leaves | removeFromQueue (PLY-U2, FIX-U4); restore wait after a car takeover (PLY-U4) | `upstream-draft/s45-237` as is + 3-line commit | `playerStore.ts`, `restoreSession.ts` + tests | Remove-from-queue during a skip no longer kills the player controls; widget Play no longer hangs after a car cold start | ~78 | S | 0.95 (he asked) | 296 | **VERIFIED**: `removeFromQueue` resets only `queueLoading`; `restoreSession.ts:242` returns before the `try`, so `settle()` never runs | none |
| B2 | **1 (now)** | fix(skia): dispose paragraphs after queued UI draws | MSH-U1 = PLY-U5 = FIX-U9 | `upstream-pr/skia-deferred-dispose`, resolve 2 conflicts | `utils/skiaDeferredDispose.ts` (new), `SkiaLine.tsx`, `SkiaVerseText.tsx`, `WBWVerseView.tsx` | Fatal iOS abort on Mushaf rotation | ~36; 3 files identical | S | 0.9 (his #300 added the disposes) | 162 | **VERIFIED**: sync `dispose()` at `SkiaLine.tsx:270,324-325`, `SkiaVerseText.tsx:275-276`, `WBWVerseView.tsx:251,600-601`; remount on `orientationKey` (`main.tsx:1186`). Fix owner-verified on build 2025 | none |
| B3 | **1 (now)** | perf: narrow SurahItem and recently-played subscriptions | LSN-U1, LSN-U2, SHT-U5, SHL-U14, PLY-U20, FIX-U7 (not the PlayerSheet gate) | `upstream-pr/store-selector-freeze-r3`, trim + add `RecitersView` | `SurahItem.tsx` + test, 9 one-line sites | Play-tap freeze on long reciter lists; re-renders on every progress tick | ~86; 5 files identical | S | 0.95 (he asked, TECH_DEBT #238; #316 precedent) | 327 | **VERIFIED**: `SurahItem.tsx:97-99` subscribe to `tracks`/`currentIndex`/`playback.state`; 9 whole-store `useRecentlyPlayedStore()` sites | none |
| B4 | 2 | fix(player): Clear cache pauses, keeps the player, clears the lock screen | PLY-U1, FIX-U3 | `upstream-draft/s45-235`, rebase | `ExpoAudioService.ts`, `playerStore.ts`, `LockScreenService.ts` + 2 tests | After Clear cache, audio plays with no UI and later plays fail | ~45 | M | 0.85 | 57 | **VERIFIED**: `cleanup()` sets `this.player = null` (`ExpoAudioService.ts:465`); provider calls `setPlayer` once (`ExpoAudioProvider.tsx:180`) | none |
| B5 | 2 (ask first) | chore(deps): react-native-screens 4.30.0 | NAT-U1, FIX-U8 | none; ask in round-up | `package.json`, lockfile | Dropped tab taps on iOS 26.1+ | 25 (`patches/README.md`) + 84-line patch + test (A) | S | 0.8 | 60 | **VERIFIED** pin: `~4.29.0`, lockfile 4.29.0, `expo.install.exclude`. Bug in 4.29: UNVERIFIED by me (NAT read the tags) | none |
| B6 | 2 | fix: report a root render crash and let the user retry | SHL-U1, FIX-U12 | new branch; keys `home:errorBoundary.*` with `{{appName}}` | `components/ErrorBoundary.tsx` + test | A root crash reaches Sentry; the user can recover without a force quit | ~185; file identical once Qariah wording moves to `i18n/overrides` | M | 0.7 | 259 | **VERIFIED**: 43-line file; `componentDidCatch` only `console.error` | none |
| B7 | 2 | fix(mushaf): phone landscape — cutout, pages 1–2, page labels | MSH-U2, MSH-U3, MSH-U4 | `upstream-pr/mushaf-layout-fixes`, rebase and trim | `constants.ts`, `main.tsx`, `SkiaPage.tsx`, small `QCFPage.tsx` hunk, `mushafLayout.test.ts` | Notch covers line ends; pages 1–2 look blank; labels clipped | ~210 | M | 0.7 | 220 | **VERIFIED**: phone-landscape branch returns `pageWidth: width, pageOffsetX: 0`; `insets.left/right` appear only in the memo key; labels at `paddingTop - 30` with glass chrome 0 (`main.tsx:647-648`) | #354 edits another `main.tsx` hunk (MSH-U7, not in B7) |
| B8 | 2 | chore(dev): version derive, sqlite mock leak, tsc heap, issue templates | TL-U1, TL-U2, SEM-U2 = SHT-U4 = TL-U3, NAT-U6, TL-U4 | new branch; reuse `planning/upstream-drafts/sprint-48/mock-expo-sqlite-cleanup.md` | `scripts/generate-version.js`, `verify-version-sync.js`, `test-utils/mockExpoSqlite.ts` + 4 tests, `tsconfig.json`, `android/.gitignore`, 2 templates | Builds from `develop` get version `2.3.0-1809-test`; 1 GB temp per Jest run; tsc out of heap | ~117 + ~50 script lines; 5 files identical | S | 0.9 | 211 | **VERIFIED**: `git describe … upstream/develop` → `v2.3.0-1809-test` (tag on the tip); `mkdtempSync` at import (line 6) and reset (28), no `rmSync`; `tsconfig` excludes only `node_modules`; template has no closing `---` | none |
| B9 | 2 | chore: finish two accepted seams | `timestampStore` uses `hasSource()` (PLY-U14, FIX-U23); `appStoreId` + `githubUrl` (SEM-U3, LSN-U16, SHT-U17); ShareContent tests (SHT-U10) | `timestamp-has-source` + `branding-name-sweep` (trimmed) | `store/timestampStore.ts`, `utils/reviewUtils.ts`, Settings `index.tsx` (1 line), `branding.d.ts` | Forks' rate prompt and source link stop pointing at Bayaan | ~23; 2 files identical | S | 0.9 | 21 | **VERIFIED**: `timestampStore.ts:173` reads `has_timestamps`; `APP_STORE_ID = '6648769980'`; GitHub URL at Settings `:312` | none |
| B10 | 2 (ask first) | chore(config): drop the microphone permission; fix two prebuild drifts | NAT-U2, NAT-U3, NAT-U4 | new branch on `app.config.js` | `app.config.js` (+ prebuild outputs) | Store pages show an unused mic permission with a wrong purpose string | ~3 (Qariah's config is an A file) | S | 0.9 | 8 | **VERIFIED**: `app.config.js:52-53`, Info.plist `:88`, manifest `RECORD_AUDIO`; no recording API | none |
| B14 | 2 | fix: What's New card on iPad; dead route entries; small fixes | SHT-U1; LSN-U10 = SHT-U9; SHT-U7, SHT-U8, SHT-U12 | rewrite from `small-fixes-bundle` | `WhatsNewOnboarding/*`, `(a.home)/_layout.tsx`, `(d.settings)/_layout.tsx`, `credits.tsx`, `notes.tsx` (1 line), `default-reciter.tsx` (1 line) | iPad users see the 2.3 popup button outside the card; a range note opens with a one-verse title | ~150; 4 files identical | M | 0.85 | 187 | **VERIFIED** code: module-scope `Dimensions.get('window')`, `react-native-size-matters`; visual not checked on a Bayaan build | #371 (TV) edits `(a.home)/_layout.tsx`, `(d.settings)/_layout.tsx`, `credits.tsx` |
| B11 | 3 (after #381 yes; player half after #389) | RFC-007 follow-on: Bayaan reads its own flags (2 PRs) | SEM-U1, SHT-U2, PLY-U13, LSN-U13, FIX-U27, SHL-U13, SHL-U19(a), PLY-U16 | rewrite of `consume-feature-flags` | ~16 files | None for Bayaan (defaults true); every fork stops editing Bayaan files | ~250 + test pins | L | 0.6 | 38 (high churn weight: `VerseActionsSheet`, adhkar routes that #371 edits) | **VERIFIED**: only `CarSnapshotService.ts` calls `isFeatureEnabled` | #389 (PlayerSheet, TabletPlayer), #371 (adhkar routes) |
| B12 | 3 (before QF lands) | RFC-011 code: Continue Reading history size | MSH-U19, LSN-U17, SEM-U7 | new branch | `MushafSessionStore.ts`, `ContinueReadingHero.tsx`, 2 new files, `branding.d.ts` | Optional carousel; default 1 keeps Bayaan | ~89 | M | 0.7 | 31 | UNVERIFIED likelihood; doc merged (#264) | removes 2 of Qariah's QF-branch conflicts |
| B13 | 3 (after #381 yes) | RFC-007 follow-on: `branding.catalog` source | SHL-U8, SEM-U10 | new branch | `services/dataService.ts`, `branding.d.ts` | None for Bayaan | ~110 | M-L | 0.5 | 18 | **VERIFIED**: 0 readers of `catalog.source`/`fallbackPath`, 0 callers of `getCatalogProvider` | none |
| B15 | 3 (after #389) | a11y: player controls, sheets, Browse, Mushaf settings | PLY-U6, PLY-U10, LSN-U4, LSN-U5, MSH-U11, FIX-U10 | new branch; keys into `player:a11y`/`reader` | ~10 files | Screen-reader users reach the full player | ~250 | L | 0.7 | 233 | UNVERIFIED by me | #389 rewrites PlayerSheet/MiniPlayer: ask on #389 for `accessible={false}` |
| B16 | 3 | fix(player): load path — restore persisted queue, restore seek, boot order, failed load ≠ ready | PLY-U3, PLY-U8, PLY-U11, error check of PLY-U9 | `s45-218` + `a5c57179` + new | `restoreSession.ts`, `playerStore.ts`, `ExpoAudioService.ts`, `ExpoAudioProvider.tsx`, `handleWidgetCommand.ts` | Wrong session after restore; Play shows Pause with no audio | ~600 (2–3 PRs) | L | 0.5 | 300 | UNVERIFIED by me | none; send after B1/B4 merge |
| B17 | 3 | seam: release content (changelog, onboarding pages) | LSN-U14 | new branch | `data/changelog.json`, `data/onboardingPages.ts`, 3 readers | None for Bayaan; a sure conflict at each Bayaan release ends | ~350 | M | 0.7 | 122 | n/a (seam) | none |
| B18 | 3 | fix(startup): bound init steps; open feature DBs on first use | SHL-U2 (no force-reveal), SHT-U11, MSH-U14, FIX-U15 | `upstream-pr/startup-timeouts` **clean** | `AppInitializer.ts`, `initTimeout.ts`, `QulDataService.ts`, `WBWDataService.ts` + tests | No endless splash on slow OEM phones | ~100 | S | 0.5 | 150 | **VERIFIED**: `AppInitializer.ts:114,130` await with no deadline | #357 edits `AppInitializer.ts` |

**Hold until `feature/qf-integration` lands:** anything in `VerseActionsSheet.tsx`, `VerseNoteSheet.tsx`,
`NoteContent.tsx`, `notes.tsx`, `bookmarks.tsx`, Settings `index.tsx` (except B9's one line), annotation write
events (SHT-U18: hook it on upstream's `runInScope`), the Settings slot seam (SHT-U16).

**Hold until #389 merges:** B15, B11 part 2, any mini-player item (PLY-U10 mini part, PLY-U21, testIDs).

---

## C. Downstream simplification batches (one Qariah PR each, low risk first)

| Batch | Items (source ids) | Files | Inherited lines retired | Qariah-only lines deleted | Risk | Gate |
|---|---|---|---|---|---|---|
| **C1 — zero-risk reverts and moves** | Comment restores (PLY-S3, FIX-S3, MSH-S2); S14.3 type residue + comment drift (LSN-S4, SHT-U15 as REVERT, ledger B1); lint-only (FIX-S4, SHL-S5, NAT-S8, SHT-S15); dead heroes (LSN-S1, LSN-S2); `reciterCollections` block to a Qariah file + dead functions (SHT-S1, SHT-S2); dead branding fields + restored upstream doc lines (SEM-S4, SEM-S5); **NEW: move the Qariah-only flags and their 214 comment lines out of `config/featureFlags.ts`** (keep only the 6 value lines; Qariah perf/telemetry flags go to a Qariah module with its own reader; includes SEM-S6, SEM-S7); PLY-S2, PLY-S11, LSN-S5, LSN-S6, LSN-S7; tab labels through `i18n/overrides` (LSN-S3 = FIX-S8, **before #387 lands**); SHT-S8, SHT-S9, SHT-S10, SHT-S14, SHT-S11; `BottomSheetModal` copy into `components/auth/` (SHT-S18); SHL-S3, SHL-S4; teach `check-branding.sh` to skip JSX comments then revert the reflows (MSH-S3) | ~45 files | ~1,160; ~17 files identical | ~50 | None at run time | Tier 1 (tsc, Jest, branding, prettier) |
| **C2 — low risk, device check** | QCF: adopt upstream `699dccb5` (MSH-S1 = FIX-S1); manifest/gradle dead lines (NAT-S4, NAT-S5, NAT-S6, NAT-S11; check `aapt2 dump permissions`); Info.plist tab indent so git sees a rename (NAT-S9); screen titles inside Qariah screens (SHT-S12); `onboarding` `Stack.Screen` (SHL-S6); drop PlayerSheet lazy mount (PLY-S9, **before #389**); probe then drop `key={currentSurah}` (PLY-S10 = MSH-S5); `TrackItem` artwork fallback (LSN C, after a check); **NEW: MushafSettings #234 in a two-line form** — keep upstream's gate JSX and change only its condition (`const showTextControls = true` or similar), which keeps the behavior and drops the 160-line re-indent; `LSApplicationQueriesSchemes` (NAT-S7) | ~14 files | ~380; ~3 files identical | ~220 (`qcfFontSizing.ts`, its test) | Low | Tier 1 + boot gate both platforms (hard rule #5); QCF in landscape and iPad |
| **C3 — QF dead code and pre-shape** | Write-only QF cache, dead pull, dead bookmark/collection paths (SEM-S1); dead QuranReflect wrappers (SEM-S2); dead exports (SEM-S8); helper dedupe (SEM-S9); store sync side effects into `services/userState` subscriptions (PLY-S8); Settings Account / debug id / support / background row into Qariah components (SHT-S6); unused OAuth scopes (SEM-S3, last, separate commit) | ~12 files | ~350 | ~1,000 | Low; SEM-S3 changes the consent screen | Tier 1 + one prelive sign-in for SEM-S3 (an interactive login: owner) |
| **C4 — verse-notes move-out** | Personal Note / Reflection logic into a Qariah hook + components (SHT-S3, SHT-S4, SHT-S5) | `VerseActionsSheet.tsx`, `VerseNoteSheet.tsx`, `NoteContent.tsx`, `notes.tsx`, collection `index.tsx` | ~485 (575 → ~90) | 0 (moves) | Medium: note flows | Tier 1 + device check of add/edit/publish/delete note; do before the next absorption that touches `VerseActionsSheet` |
| **C5 — telemetry out of player files** | Playback-kill sentinel and notification-denial bookkeeping into a Qariah observer module (PLY-S6); remove the closed Redmi `play:*` breadcrumbs (PLY-S5); drop the audio-init `POST_NOTIFICATIONS` request (media notifications are exempt; the notifications feature owns the permission) | `ExpoAudioProvider.tsx`, `playerStore.ts`, `PlayerContent/index.tsx` | ~185 | 0 | Medium-low | Tier 1 + boot gate; regression flows PLY-* |
| **C6 — comment diet** | Cut narrative comments in inherited files to one line (sprint/TECH_DEBT history goes to commit messages and the ledger). Keep each "DO NOT DROP" marker as one line. 3,147 added comment lines today | all M files, by area | ~1,000 (estimate) | — | None | Tier 1; run it after C1–C5 so it does not conflict with them |
| **C7 — build and tooling config** | `app.config.ts` → `app.config.js` (NAT-S1; **before the QF branch lands**, which modifies `app.config.js` → today a modify/delete conflict); React Compiler (NAT-S2) only after PERF-01 + Tier 2; `.env.example` append-only (NAT-S13); `.gitignore` append-only (NAT-S17); `ios-archive.sh` wrapper (TL-S5); CI steps into one Qariah workflow (TL-S6); offset history comment out (TL-S2); dead scripts (TL-S9…S14, S21) | config, scripts, workflows | metric about neutral (NAT-S1 turns a hidden D/A pair into one honest M file); real merge cost drops a lot | ~2,500 script lines | Medium (release scripts) | Tier 1 + `ios-archive.sh --dry-run` + one beta archive on each platform |
| **C8 — owner-decision deletes** | D1, D2, D3 below (disabled rows, mini-player spacing, back arrow) | `RecitersView.tsx`, `reciter/browse.tsx`, `BrowseReciters.tsx`, `LocalAggregationStore.ts`, mini players, settings `_layout.tsx` | ~210; 1 file identical | ~650 (rows, cards, hooks, trending script + workflow) | Low | Owner decision; Tier 1 + boot gate |
| **C9 — after #380 merges** | Adopt upstream `createGuardedJSONStorage` in 17 stores; keep a thin Qariah wrapper for the stored-wins replay until SHL-U5 goes up (PLY-S1, SHL-S1, SHT-S7, MSH-U16, FIX-S5) | 17 stores | ~100; ~10 files identical | ~300 | Medium: semantics differ in 3 places (SHL E5) | Tier 1 + `hydration-failure-destructive.test.ts` + boot gate |

Simplifications the phase-1 agents missed: the `featureFlags.ts` move (C1), the MushafSettings two-line form
(C2), the comment diet as a measured lever (C6), moving Qariah test cases out of upstream suites
(`ExpoAudioService.test.ts` +528, `AnalyticsService.test.ts` +182, `restoreSession.loadRace.test.ts` +92) into
`*.qariah.test.ts` files (~800 lines; add to C1, Tier 1), and the dead QF favourites/reading-session pull (E).

Not a simplification now: reverting the event-driven audio wait (PLY-U9). It would retire ~300 lines, but
`ExpoAudioService.ts` had one upstream commit since July, and the revert touches the production play path.
Revisit only if upstream rewrites that file.

---

## D. Accept upstream behavior / drop Qariah features

| # | Qariah feature | Product effect if dropped | Divergence retired | Verdict |
|---|---|---|---|---|
| D1 | Four disabled Listen rows (`translations`, `newly-added` reciters, `trending`, `most-played`) + translation browse path, `TranslationCard`, `translationCollections`, `useTrendingReciters`, `useMostPlayedReciters`, `publish-trending` script + workflow | None today: all rows are `enabled: false`. `useMostPlayedReciters` still reads MMKV on every Listen render. Git keeps the code if a row returns | ~110 in `RecitersView`/browse + 44 in `LocalAggregationStore.ts` (identical after) + ~650 Qariah-only | **Delete** (owner decision) |
| D2 | Mini-player spacing #270 and its #421 `flex: 1` follow-up | iOS 26 accessory content sits ~3 pt low, as in Bayaan; no clipping (see F3) | ~30 in 2 files that #389 rewrites | **Accept upstream** (owner decision) |
| D3 | Bold Settings back arrow (26 lines, + its RTL fix `eda2bb4f`) | Upstream default back control | 26 | **Accept upstream** (owner decision) |
| D4 | MushafSettings text controls in page view (#234) | None if C2's two-line form is used | 160 re-indent → ~3 lines | **Keep the behavior, in two lines** (agent; no decision needed) |
| D5 | iOS rotation stage (~2,700 lines incl. tests; 206-line re-indent in `main.tsx`) | Dropping it brings back ~300 ms of cropped/neighbour/blank frames on each iOS rotation | Up to ~265 lines in the second-most-churned file | First let an agent try to wrap at a higher level (e.g. around `MushafViewer` in `app/mushaf.tsx`) so `main.tsx` keeps upstream's indent (UNVERIFIED that the native snapshot still works there; device gate). If that fails: owner chooses keep or drop. Do not send it upstream this quarter |
| D6 | QuranReflect "Reflections" publish + the Personal/Reflection split | Users lose public posting from the app; private notes stay (upstream syncs them) | After C4: ~90 inherited lines + `communityReflections*`, `postsRestore`, `qfPostId` (~1,000 Qariah-only); also removes the need for a reflections RFC and a BFF publish endpoint | Owner decides before Pass D with PostHog usage of publish. C4 moves the code out first, so either answer is cheap |
| D7 | Ambient sounds, word-by-word transliteration, 5-colour highlights hidden by flags (scope, not brand) | Users would see three more Bayaan features | ~30 lines of gates today; 0 if B11 merges | **Keep hidden only if B11 merges.** If Osman says no on #381, ask the owner to show them instead of carrying the gates |
| D8 | Boot-splash experiment (`modules/qariah-boot-splash`, `withNonBlockingSplash.js`, PostHog harness) and the 3 report-only probes | None for users | Native + plugin + harness (~1,500 Qariah-only); a few prebuild-output lines | Set kill dates: the RCA found no 2027-vs-1717 difference (p = 0.80). Delete if the field arm shows nothing by the date |
| D9 | Small product keeps: SurahsView notes shortcut (43), RewayatCard redesign (68), `forceBrowseAll` (30), queue subtitle B2 (~30) | Small UX changes | ~170 in low-churn files (3 upstream commits each since July) | **Keep.** Low churn means low merge cost; do not spend owner attention |

Attacks on the "keep" verdicts of the reports that FAILED (keep stands): `adhkar` and `userUploads` hidden (brand
and stated risk; cost goes to 0 with B11); Credits "Built on Bayaan" (AGPL good faith); `debug_id` (support
flow); onboarding redirect (~15 lines); `ReciterHeader` bio/chips (196 lines but 3 upstream commits since July);
`reciterStore` complete-Quran default (Qariah has partial reciters); renames `ios/Bayaan` → `ios/Qariah` (Expo
derives them from `name`).

Attacks that SUCCEEDED, with the move: `useTrendingReciters` + `stats.topRecitersUrl` (dormant → D1);
`runtimeVersion` in 3 native files (check the EAS Update preview workflow; last run 2026-10-04; drop if unused —
C7); `config/iosAppGroup.js` `MOVE_DATA_FROM_PRODUCTION_GROUP = true` ("for ONE beta release"; public beta 3506
shipped it → remove after the next beta); `__mocks__/react-native-mmkv.js` (upstream setup already mocks it;
try removal in C1); `qariah-anr-watchdog` iOS stub (never builds, NAT-S10 → C1); v17 migration guard (delete
after the first production release from `qariah-main`).

---

## E. The QF path

**Facts.** `upstream/feature/qf-integration` is 110 commits ahead of `develop`, **254 behind**, last commit
2026-10-12, +45,028/−1,457 in 171 files. It conflicts with `develop` in 12 files on its own (`git merge-tree
upstream/develop upstream/feature/qf-integration`), so its merge is real work for Osman, and no date exists.
Against `qariah-main` it conflicts in 26 files; 14 of those are Qariah-caused (`lint.yml`, `test.yml`,
`notes.tsx`, `NoteContent.tsx`, `selectionAnnotations.ts`, `branding.d.ts`, `appBoot.ts`,
`VerseAnnotationDatabaseService.ts`, `upgrade.golden.test.ts`, `MushafSessionStore.ts`,
`TafseerDbService.characterization.test.ts`, `VerseAnnotationService.ts`, `tafseerStore.ts`,
`types/verse-annotations.ts`), plus the `app.config.js` modify/delete. The owner decided (TECH_DEBT #245,
2026-10-12) to adopt it with a Qariah-run BFF at a Pass D absorption.

New finding: **favourites never come back from QF.** `pullQfStateIntoCache()` (`UserStateContext.tsx:306`)
reads `qariah:favoriteReciterIds` and the reading session into cache tables that nothing reads
(`getCachedPreference`, `getCachedReadingSession`, `getCachedBookmarks` have only their definitions). A user
who reinstalls gets no favourites back from QF. TECH_DEBT #245 (d) assumes a working favourites sync; there is
none to lose.

| Action | What | When | Who |
|---|---|---|---|
| **Delete now** | SEM-S1 (cache tables, the pull, `bookmarks.ts`, `collections.ts`, `enqueuePreferenceSync`, unused pref keys), SEM-S2, SEM-S8. This removes 5 QF calls per sign-in and ~900 lines. It is deletion, not new sync work, so it fits the #245 freeze | C3 | Agent (Tier 1) |
| **Keep pushing** | Favourites push and reading-session push: the data on QF serves a later restore through the BFF | — | — |
| **Freeze** | Notes sync/restore, posts restore, account check (#244), v1 restore, `services/auth`. Bug fixes only | until Pass D | — |
| **Pre-shape** | C4 (notes out of the sheets), C3's Settings move-out (one line to swap for upstream's `QfAccountCard`), PLY-S8 (sync side effects out of the stores), C7's `app.config.js` revert, B12 (RFC-011 code upstream removes the `MushafSessionStore`/`ContinueReadingHero` conflicts), a written `qf_note_id → remote_id` migration plan (upstream's `PreservedSchema` keeps fork columns, per SHT) | this quarter | Agents |
| **Ask Osman** (round-up) | A rough merge date for `feature/qf-integration`; merge #362 into it now; later: does settings sync take a fork-defined preference (favourite reciters)? | now | Owner posts |
| **Do not** | Build the BFF, write the reflections RFC, or port anything onto the feature branch before it reaches `develop` | — | — |

At Pass D: ~4,300 Qariah-only lines go (`services/auth` ~1,140, `services/userState` sync ~3,200), plus the
remaining inherited QF hooks (~250 lines after C3/C4). If D6 drops Reflections, ~1,000 more Qariah-only lines go.

---

## F. Corrections to the phase-1 reports

| # | Report | Claim | Correction and evidence |
|---|---|---|---|
| F1 | MSH-U9 | Upstream `<Redirect>` is "a push" | It is `router.replace` (`node_modules/expo-router/build/link/Redirect.js:37`). FIX-U11 is right. The effect (a second reader in the stack) still holds, because the `[page]` route itself was pushed. |
| F2 | FIX-U9, MSH-U1 | The #458 fix is unverified in the field | The owner verified it on build 2025, same device and OS as the crash (issue #458 comment, 2026-09-24). Only the Sentry "quiet on ≥2013" close rule remains. |
| F3 | FIX-U19 | Upstream's mini-player row clips the artwork on iOS 26 | No. Clipping came from Qariah's #270 padding 12/12 (row 60 pt in a ~46 pt frame, `4d77e494` message). With upstream's 8/20 the artwork spans 8–44 pt of 46: ~3 pt low, not clipped. PLY-S4 is right. Drop FIX-U19. |
| F4 | LSN-U2 | 8 whole-store `useRecentlyPlayedStore()` sites | 9 (`git grep` on `upstream/develop`, incl. `useReciterSelection.ts`). SHT-U5 and FIX-U7 are right. |
| F5 | SEM header | "Six more branches" | Seven. And three more drafts (`upstream-draft/s45-*`) exist as local branches only. |
| F6 | All | Flag and catalog wiring are "never posted" | Qariah asked first in issue thebayaan/Bayaan#381 (2026-10-17, 0 comments); TECH_DEBT #248 records it. The PRs wait for that answer. |
| F7 | PLY-U22, FIX-U21 | Upstream should request `POST_NOTIFICATIONS` for playback | Android 13 exempts media-session notifications; evidence is one tester. Drop. NAT-S4 is right that the manifest line is redundant (`node_modules/expo-notifications/android/src/main/AndroidManifest.xml:3`). |
| F8 | SHT-U6, FIX-S9 | Send the `BottomSheetModal` fix upstream | Upstream never imports the file. A fix to dead code invites deletion and then a modify/delete conflict. Use SHT-S18 (copy into `components/auth/`). |
| F9 | PLY-U9, FIX-U6 | Upstream the event-driven load wait | It is not a proven freeze fix (`planning/redmi-play-freeze-investigation.md:3`) and it caused QP-07. Upstream only the "failed load is not ready" check (in B16). |
| F10 | SHL E2 | Bounded init changes upstream's contract | `upstream-pr/startup-timeouts` fails a timed-out step through the existing error paths and merges with no conflict into current `develop`. |
| F11 | LSN E, SEM E, MSH E | "Osman may decline seams" | Calibration: 66 of 75 Qariah PRs merged, incl. RFC-008…019 seams with no Bayaan benefit. The 4 declines: two half-built seams without an RFC (#253, #254), two superseded PRs (#273, #279). The real risks are size and bandwidth: #314–#316 waited 10–11 weeks; #317 has none in 93 days. |
| F12 | Ledger E, all | 211 files measures the divergence | It omits D/A pairs: `app.config.js` (D) → `app.config.ts` (A, +341/−221 against upstream's JS) and `ios/Bayaan/Info.plist` (D) → `ios/Qariah/Info.plist`. Real divergence is larger; C7's NAT-S1 makes it visible and cheaper. |
| F13 | MSH-U18 | Classed GENERIC-FIX | A product choice (MSH agrees), and its 160-line cost is avoidable (C2 two-line form). |
| F14 | small-fixes branch (not in reports) | Ready to post | It contains `054dfc31` and its revert `ace38acc` (net zero) and two Qariah-only default-reciter UX commits. |
| F15 | SHT-U11, MSH-U14, SHL-U2 | Separate candidates | One item: `upstream-pr/startup-timeouts` already holds the lazy DB open for `QulDataService`/`WBWDataService`. |
| F16 | TECH_DEBT #245 (d) | Upstream lacks favourite sync, which Qariah has | Qariah's favourites are push-only (E). |
| F17 | MSH-S1 / FIX-S1 | — | Agree; also remove `upstream-pr/mushaf-layout-fixes` commit `4db57334` (same #364 code). |
| F18 | SEM-S5 | "~42 in-place lines leave the upstream region" | Moving fields into `QariahBranding` inside `branding.d.ts` cuts conflicts but not the line metric; only the 17 restored doc lines count. |
| F19 | FIX "PR-H" | Send the RNS patch upstream | Ask for the 4.30.0 bump instead (one line). If Osman does not bump this quarter, bump in Qariah and delete the 84-line patch (NAT-S3): a 1-line `package.json` divergence beats a patch plus a 25-line README section. |

---

## G. Divergence target

Metric: the ledger's (status-M text files against `upstream/develop`, excluding `planning/`, `docs/`,
`scripts/`, `.claude/`, `.maestro/`, `assets/`, lockfiles, `*.pbxproj`). All numbers after "now" are
**estimates** from the phase-1 hunk counts (±15%).

| Point | Files | Changed lines | Arithmetic |
|---|---|---|---|
| **Now** (`11f77f38`) | **211** | **12,257** (+10,209 / −2,048) | measured |
| After C1–C5 (agent-only batches) | ~191 | ~9,700 | 12,257 − (C1 1,160 + C2 380 + C3 350 + C4 485 + C5 185 = 2,560); files 211 − 17 (C1) − 3 (C2) |
| + C6 comment diet + C8 owner deletes | ~190 | ~8,490 | 9,697 − (C6 1,000 + C8 210); C8 makes `LocalAggregationStore.ts` identical |
| + upstream waves 1–2 merged and absorbed (B1–B10, B14) + C9 (#380) | ~159 | ~7,430 | 8,487 − (B1 78 + B2 36 + B3 86 + B4 45 + B5 25 + B6 185 + B7 210 + B8 117 + B9 23 + B10 3 + B14 150 + C9 100 = 1,058); files −3 (B2) −5 (B3) −1 (B5) −1 (B6) −5 (B8) −2 (B9) −4 (B14) −10 (C9) = −31 |
| + wave 3 merged (B11–B13, B15–B18) | ~145 | ~5,680 | 7,429 − (B11 250 + B12 89 + B13 110 + B15 250 + B16 600 + B17 350 + B18 100 = 1,749); files ~−14 |
| + QF adoption (Pass D) | ~140 | ~5,430 | inherited QF hooks −250 (Reflections kept; −340 if D6 drops them); Qariah-only −4,300 (−5,300 with D6) outside the metric |
| C7 effect | +1 | +~150 | NAT-S1 turns the hidden `app.config` D/A pair into one honest M file |

Realistic end of this quarter: C1–C6 done, waves 1–2 merged, wave 3 partly out → **~165 files and
~7,500–8,000 lines**. Two forces push the other way: each absorption added 6–22 files of new divergence
(Pass B +22, Pass C +18), and #389, #387, #371 (TV, +49,838 lines) and the QF branch are next. B11 (flags) and
the pre-shape work in C3/C4/C7 are what keep those absorptions from adding back what the batches remove.

---

## H. What I rejected

| Candidate | Reason |
|---|---|
| PLY-U9 / FIX-U6 event-driven load wait | Not a proven fix; caused QP-07; low upstream churn makes keeping it cheap |
| PLY-U22 / FIX-U21 `POST_NOTIFICATIONS` for playback | Media notifications are exempt; one tester report |
| FIX-U19 #421 `flex: 1` | Upstream does not clip (F3); #389 rewrites the mini player |
| `upstream-pr/audio-load-path` (most of it) | Same as PLY-U9; keep only `a5c57179` for B16 |
| MSH-U17 / NAT-U8 rotation stage upstream | ~2,700 lines for a 300 ms cosmetic issue; too big for Osman's bandwidth (D5 instead) |
| MSH-U18 #234 upstream | Product choice; Qariah's own branch reverted it (`ace38acc`) |
| MSH-U13 QCF header memo | Not reproduced |
| MSH-U15 preload timeout | Needs #380 first |
| MSH-U20 / PLY-U17 QuranView memo dependency | Matters only for a fork whose `initialPlayerVerseKey` reads an async catalog |
| PLY-U15, NAT-U7, SEM-U4 iOS `AppleLanguages` + RTL sliders | Needs a native module in Bayaan; not seen on a Bayaan build; next quarter |
| PLY-U18 car snapshot defer, SHL-U20 car try/catch | Not measured / no field event |
| PLY-U19 = SHL-U15 `rewayah_id` on completion | 4 lines of analytics; #387 edits `events.ts` |
| PLY-U21 artwork URL in mini players | Bayaan's catalog has `image_url: null`; #389 rewrites the files |
| PLY-U23 state URL seam | Serves only Qariah telemetry |
| SHL-U4 `enableNativeFramesTracking` | Not proven on the current SDK |
| SHL-U6 root slots, SHL-U7 boot hooks | Need an RFC; wait until #389/#387/#371 settle `app/_layout.tsx` (next quarter) |
| SHL-U9 first-launch catalog | Depends on B13 |
| SHL-U10 / NAT-U9 boot splash | Unproven (p = 0.80); D8 |
| SHL-U11 = SHT-U3 close sheets before a link | Upstream plans its own `+native-intent.ts`; coordinate later |
| SHL-U16 PostHog URL scrub | Preventive; upstream has no OAuth redirect yet; revisit with QF |
| SHL-U17 drop dev events, SHL-U18 analytics fork API, SHL-U21 battery prompt | Policy / Qariah-only today |
| LSN-U6 Arabic text fit, LSN-U7 sticky title, LSN-U22 | Cosmetic; a later RTL-polish PR at most |
| LSN-U8 `search_performed` once | Changes analytics semantics; low value |
| LSN-U9 `getItemLayout` | Small user effect |
| LSN-U12 row registry | Owner skipped it (TECH_DEBT #248) |
| LSN-U15 system playlists transform | 2 upstream commits since July; low merge cost |
| LSN-U18 = SEM-U9 style filter | Overlaps RFC-020 redo |
| LSN-U19 #317 | Close it |
| LSN-U20 tab icon slot | Osman wants a coherent label + icon RFC (#254); labels already go through overrides (C1) |
| LSN-U21 header slots, LSN-U23 listener | Low churn / one consumer |
| SHT-U6 `BottomSheetModal` upstream | Dead upstream (F8) |
| SHT-U13 `openExternalUrl`, SHT-U14 saving guard, SHT-U19, SHT-U20 | Low impact or no report |
| SHT-U16 Settings slot, SHT-U18 annotation events | After the QF branch lands |
| SEM-U5 Arabic name for id-only reciters | Not checked against Bayaan data |
| SEM-U6 cold deep-link replay | Later, with SHL-U11 |
| SEM-U8 i18n overlay | Already asked on #359; wait |
| SEM-U11 `supportEmail` | Low value |
| NAT-U5 mmkv App Group | Library first; trigger may be Qariah provisioning |
| NAT-U10 `app.config` reads branding | Good seam, but do C7's NAT-S1 first; next quarter |
| NAT-U11 widget App Group key, NAT-U12, NAT-U15, NAT-U17 | Forks only / low |
| NAT-U13 `forceDarkAllowed`, NAT-U14 debug signing | Not isolated as a cause / no user impact |
| NAT-U16 library patches | Library repos, not Bayaan |
| TL-U5, TL-U6 `ios-archive.sh` | Do with C7's TL-S5 next quarter |
| TL-U7, TL-U8, TL-U9, TL-U10, TL-U11 | Low value |
| RFC-023 local-notifications draft (`planning/upstream-drafts/sprint-48/`) | Large; spends Osman's bandwidth with no inherited lines retired; not this quarter |
