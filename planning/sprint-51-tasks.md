# Sprint 51 — task plan

Plan: `planning/sprint-51-plan.md`. Branch `sprint-51-qariah-release-set`. Each lane runs in its own
worktree (hard rule #10) on a branch `s51/<lane>` from `origin/sprint-51-qariah-release-set`; the
controller merges each lane after its review. At most four implementers run at one time (24 GB RAM;
`npm run typecheck` takes an 8 GB heap).

**Tier 0 for every task:** `npm run typecheck` (once per lane, at the end, is enough), `npx eslint --fix`
on the changed files, the targeted Jest suites (`--maxWorkers=2`), `node scripts/lint-qariah-owned.mjs`,
`bash scripts/check-branding.sh` when UI text or assets change. One focused commit per task, with the
`Co-Authored-By` trailer. No `--no-verify`, no amend, no force-push.

**Device checks.** Only lane W uses devices during the run (the iOS simulator "iPhone 17 Pro" and the
emulator through `scripts/with-device-lock.sh`). Every other device check is queued for the integrated
device pass before the Tier-2 gate (`queued for Tier 2`), so lanes do not fight over Metro and devices.

**Reviews.** Stage 1 (spec and fork discipline) by the controller; Stage 2 by a `feature-dev:code-reviewer`
agent over each lane's commits, commit by commit.

---

## Lane S — scripts and CI

### Task 1: Refuse an App Store submit without phased release (TECH_DEBT #188)
**Story:** S51.1 · **Files:** `scripts/asc-phased-release.mjs`, the submit path it serves (find it: `grep -rn "appStoreVersionSubmissions\|submitForReview" scripts`), `scripts/__tests__/`
**Change:** Before any App Store version submission, read the version's phased-release state; refuse (exit 1, clear message) when it is NOT CONFIGURED, unless `--allow-no-phased-release`. If no script submits a version, add the check as a `status --require` mode and call it from the release docs step.
**Acceptance (Tier 0):** `npm run test:scripts` green with a new test of the refuse rule.
**Functional acceptance:** jest/node test. **Test cases:** none.
- [x] Task 1

### Task 2: Rename the CI ESLint job (TECH_DEBT #344)
**Story:** S51.4 · **Files:** `.github/workflows/lint.yml`, `scripts/configure-branch-protection.sh`, `scripts/ci-local.mjs` (if it prints the job name)
**Change:** The job name says ESLint is advisory; since Sprint 50 it blocks on Qariah-owned files. Rename it in every place in one commit, so no required check name is left behind.
**Acceptance:** `grep -rn "advisory" .github/workflows/lint.yml` shows no stale claim about ESLint; the branch-protection contexts match the new name.
**Functional acceptance:** config read. **Test cases:** none.
- [x] Task 2

### Task 3: The weekly sync updates the lint pin (TECH_DEBT #345)
**Story:** S51.4 · **Files:** `.github/workflows/upstream-sync.yml`, `scripts/lint-qariah-owned.upstream-sha`
**Change:** After the sync merge, the workflow writes the absorbed upstream SHA into `scripts/lint-qariah-owned.upstream-sha` in the same sync PR.
**Acceptance:** YAML parses (`node -e "require('js-yaml')"` or `ruby -ryaml`); `on:` keys intact.
**Functional acceptance:** config read. **Test cases:** none.
- [x] Task 3

### Task 4: `verify-catalog-urls.ts` uses the app's URL builder (TECH_DEBT #346)
**Story:** S51.4 · **Files:** `scripts/verify-catalog-urls.ts`, `services/dataService.ts` (export only, if needed)
**Change:** Build each audio URL with the same rule as `fetchAudioUrl` (honour `audio_path: 'suffixed'`, #70). Extract a pure builder if the app code is not importable from a script.
**Acceptance:** a unit test for a suffixed partial upload and a legacy path.
**Functional acceptance:** jest. **Test cases:** none.
- [x] Task 4

### Task 5: Fix the flaky persisted-queue test (TECH_DEBT #358)
**Story:** S51.4 · **Files:** the `restoreSession.persistedQueue.test.ts` suite
**Change:** Replace the fixed 150 ms wait with a wait for the condition (`waitFor` or fake timers).
**Acceptance:** the suite passes 10 times in a row next to the `*.alldbs` suites (`BAYAAN_OVERLAY_DB_DIR=bundled`).
**Functional acceptance:** jest. **Test cases:** none.
- [x] Task 5

### Task 6: Declare `@testing-library/react-native` (TECH_DEBT #176)
**Story:** S51.4 · **Files:** `package.json`, `package-lock.json`
**Change:** Add it as a devDependency at the version that already resolves (13.3.3) with a lockfile-exact install (`npm install --save-dev --save-exact @testing-library/react-native@13.3.3`, never `--no-package-lock`). Check that the lockfile diff touches only that package.
**Acceptance:** `npm ci` in a clean clone passes; the `BottomSheetModal` RNTL test passes.
**Functional acceptance:** jest. **Test cases:** none.
- [x] Task 6

### Task 7: Stamp the unclaimed builds; correct the card text (S51.8)
**Story:** S51.8 · **Files:** `docs/operations/triage-state.md` and/or `docs/operations/active-rollout.json` (`noFixBuilds`), `scripts/owner-actions.mjs` or `scripts/daily-card.mjs` (the "The Mac loop records it itself" text)
**Change:** Builds 2579, 2877, 2881, 3369, 3371, 3490, 3506: read each build's notes (retros, handoffs) and record either the issues it fixed (`node scripts/stamp-fixed-in.mjs … --apply` only for a real fixed issue) or a `noFixBuilds` entry with a one-line reason. Change the WAITING line so it does not claim that the Mac loop records builds while `qariah-daily-triage-fix-loop` is disabled; say what records them instead (a sprint's Step 14b).
**Acceptance:** `node scripts/owner-actions.mjs` prints no "has no fix record" line; script tests green.
**Functional acceptance:** script run. **Test cases:** none.
- [x] Task 7

## Lane B — Listen and browse

### Task 8: List complete recitations first (GitHub #532)
**Story:** S51.2 · **Files:** the reciter list sort (find it: `components/browse/BrowseReciters.tsx`, the surah-filtered recitation list), a pure sort helper with a test
**Change:** In the reciter lists that a surah filters, reciters with the COMPLETE surah come first, then the partial ones; keep the current order inside each group. Run `upstream-first-refactor-check` first (default: an upstream-shaped sort option; else a small Qariah seam).
**Acceptance:** a Jest test of the sort; tsc.
**Functional acceptance:** jest + `queued for Tier 2` (open Al-Mulk in Browse; complete first). **Test cases:** LST (all, agent part), SRC (all), LST-04.
- [x] Task 8

### Task 9: A curated-category surah opens the reciter list (GitHub #555)
**Story:** S51.2 · **Files:** the curated category screen (find "Evening" in `data/` and its renderer, likely `components/system-playlist/` or `components/listen/`)
**Change:** A tap on a surah in a curated category opens the surah-filtered reciter list (Task 8 order), not one fixed reciter. Keep the category's other actions.
**Acceptance:** a test of the route params; tsc.
**Functional acceptance:** RNTL or jest + `queued for Tier 2` (Evening → Al-Mulk opens the list). **Test cases:** SRC, LST, LST-04.
- [x] Task 9

### Task 10: Stable tie order in translation collections (TECH_DEBT #340)
**Story:** S51.1 · **Files:** `data/translationCollections.ts` and its test
**Change:** Break the tie with a stable, locale-independent key (the id), as the #323 fix did.
**Acceptance:** a Jest test with two equal names in Arabic.
**Functional acceptance:** jest. **Test cases:** LST, I18N-02.
**Result:** no change needed — `c47e685b` (sprint base) removed `data/translationCollections.ts`; archive #340.
- [x] Task 10

## Lane P — player and audio

### Task 11: Play the next surah by the same reciter (GitHub #557)
**Story:** S51.2 · **Files:** `services/player/store/playerStore.ts` (end-of-track path) or the queue code; a pure "next surah" resolver with a test
**Change:** When a surah ends and the queue has no next item, load the next surah number that the same reciter (same rewayah) has; skip surahs the reciter does not have; stop after the reciter's last surah. Run `upstream-first-refactor-check` (upstream has the same behaviour gap; prefer a generic option).
**Acceptance:** Jest for the resolver (gaps, the last surah, a real queue item first); tsc.
**Functional acceptance:** jest + `queued for Tier 2` (play An-Naba's last ayat; the next surah starts). **Test cases:** PLY, BGA.
- [x] Task 11

### Task 12: Clear cache clears the iOS Now Playing entry (TECH_DEBT #350 (1))
**Story:** S51.3 · **Files:** `services/player/utils/storage.ts` (`clearPlayerCache`), `LockScreenService`
**Change:** After the pause and cleanup, clear the Now Playing info (the same call a stop uses).
**Acceptance:** a Jest test that Clear cache calls the clear; tsc.
**Functional acceptance:** jest + `queued for Tier 2` (iPhone: Clear cache while audio plays → Control Center has no Qariah entry). **Test cases:** PLY, BGA.
- [x] Task 12

### Task 13: A remote Play goes through `playerStore.play()` (TECH_DEBT #277)
**Story:** S51.3 · **Files:** the remote-command handlers (lock screen, notification, headset) in `services/audio/` or `services/player/`
**Change:** Route remote Play through `playerStore.play()`, which loads a track that has no source.
**Acceptance:** a Jest test: a remote Play on a player with no source loads the current track.
**Functional acceptance:** jest + `queued for Tier 2`. **Test cases:** PLY, BGA.
- [x] Task 13

### Task 14: A restored queue checks every track URL (TECH_DEBT #276)
**Story:** S51.4 · **Files:** the restore path from the #271 fix (`restoreSession`, `services/player/`)
**Change:** Give each restored track the same file check and URL rebuild as the current track (lazily at load time is fine).
**Acceptance:** a Jest test with a deleted download in the queue.
**Functional acceptance:** jest. **Test cases:** PLY, BGA, DLD-04.
- [x] Task 14

### Task 15: Sentry in the headless Android Auto root (TECH_DEBT #287)
**Story:** S51.4 · **Files:** `entry.ts`, the car root, the Sentry init helper
**Change:** Initialize Sentry (same options as `app/_layout.tsx`, once per process) before `CarRoot` boots.
**Acceptance:** a Jest test that the car entry calls the shared init; tsc.
**Functional acceptance:** jest. **Test cases:** CAR, STB, PERF-01, UPG-06, EDG-04.
- [x] Task 15

## Lane R — reciter profile and iPad UI

### Task 16: iPad surah rows fit the screen (TECH_DEBT #354)
**Story:** S51.1 · **Files:** `components/SurahItem.tsx`, `components/reciter-profile/ReciterProfile.tsx`
**Change:** The row must fit the width of its container in the sidebar layout (find the fixed width or the window-width read; size from the container).
**Acceptance:** tsc; an RNTL test if the width is a prop.
**Functional acceptance:** `queued for Tier 2` (iPad Pro 13-inch simulator: the "More options" button is on screen, English and Arabic). **Test cases:** RCP, DEV-03, UPG-07.
- [x] Task 16

### Task 17: The Arabic sticky title keeps its first letter (TECH_DEBT #351)
**Story:** S51.1 · **Files:** the reciter-profile sticky header
**Change:** Fix the truncation so the start of an RTL name stays (for example `numberOfLines={1}` with `ellipsizeMode="tail"` and the right `writingDirection`/alignment).
**Acceptance:** tsc.
**Functional acceptance:** `queued for Tier 2` (Android, Arabic UI, Anwar Mansour's profile). **Test cases:** RCP, I18N.
- [x] Task 17

### Task 18: The iPad sidebar shows the Qariah mark (TECH_DEBT #355)
**Story:** S51.1 · **Files:** `components/tablet/TabletSidebar.tsx`, `config/branding.js` + `config/branding.d.ts`
**Change:** Read the sidebar logo from a branding seam (an image source from `assets/branding/_source/qariah-logo-short-transparent.png` or an existing branding field); keep Bayaan's `LogoIcon` as the upstream default. Run `upstream-first-refactor-check` (a `branding.sidebarLogo` seam is generic).
**Acceptance:** tsc; `bash scripts/check-branding.sh`; `config/__tests__/branding-invariants.test.ts`.
**Functional acceptance:** `queued for Tier 2` (iPad simulator screenshot). **Test cases:** FLG, DEV-03, ROT-04, ROT-06, UPG-07.
- [x] Task 18

### Task 19: iPad player controls get accessibility labels (TECH_DEBT #339)
**Story:** S51.1 · **Files:** `components/player/v2/TabletPlayer.tsx`, `components/tablet/TabletPlayerReciterColumn.tsx`, `components/tablet/TabletPlayerControlsColumn.tsx`
**Change:** Give each control the same label (and i18n key) as the phone player (Sprint 50 Task 20).
**Acceptance:** an RNTL test that finds each control by label.
**Functional acceptance:** RNTL. **Test cases:** PLY, DEV-03.
- [x] Task 19

### Task 20: The mini player shows the reciter photo (TECH_DEBT #356)
**Story:** S51.1 · **Files:** `components/player/v2/MiniPlayer/index.tsx`, `components/player/v2/FloatingPlayer/index.tsx`
**Change:** Pass the reciter's `imageUrl` to `ReciterImage`, as the full player does.
**Acceptance:** an RNTL test that the image gets the URL.
**Functional acceptance:** RNTL + `queued for Tier 2` (screenshot of the mini player). **Test cases:** PLY.
- [x] Task 20

## Lane M — Mushaf and wording

### Task 21: A clear switch to the Arabic-only Mushaf (GitHub #680)
**Story:** S51.2 · **Files:** the Mushaf reader chrome and settings (`components/mushaf/`, `components/sheets/Mushaf*.tsx`, `store/mushafSettingsStore.ts`)
**Change:** First find what "Arabic only" means in the reader today (the translation/reading-aid toggle, `showTranslation`, the view modes) and where it lives. Then make it reachable in one obvious place from the reader (for example a labelled toggle at the top of the reader settings). If this needs a product or layout choice beyond that, stop and report BLOCKED with two options.
**Acceptance:** tsc; an RNTL test of the toggle if one is added.
**Functional acceptance:** `queued for Tier 2`. **Test cases:** MSH, ROT.
- [x] Task 21

### Task 22: The app says "Qariahs" (GitHub #535)
**Story:** S51.2 · **Files:** `i18n/overrides/en.json`, `i18n/locales/en/qariah.json`; never an upstream locale file
**Change:** Override every English string that says "Reciter"/"Reciters"/"reciter(s)" in the UI with "Qariah"/"Qariahs" (keep case). List each overridden key in the commit body. Do not change the Arabic here: write the list of keys whose Arabic needs the new word into `planning/pass-c/arabic-review/` (Task 23 makes the pack).
**Acceptance:** the i18n tests; a scan that no English UI string still says "reciter" (allow-list the exceptions with a reason).
**Functional acceptance:** jest + `queued for Tier 2` (screenshots of Listen, Search, a profile). **Test cases:** I18N-08, I18N-09, LST, SRC, RCP, PLY.
- [x] Task 22

### Task 23: One Arabic review pack (TECH_DEBT #308)
**Story:** S51.1 · **Files:** `planning/pass-c/arabic-review/sprint-51-pack.*` (follow the format of the existing pack)
**Change:** Collect only the Arabic that no reviewer saw: the #308 items (Samia Mubarak's name and bio, the unreviewed UI strings) and the #535 keys. One file the owner's reviewer can read in one sitting, with the English beside each line.
**Acceptance:** the file exists; each row names its key and file.
**Functional acceptance:** doc. **Test cases:** none.
- [x] Task 23

## Lane N — notifications and links

### Task 24: The beta app gets its own URL scheme (TECH_DEBT #342)
**Story:** S51.4 · **Files:** `app.config.js`, the beta variant of the archive scripts, any code that builds `qariah://` links
**Change:** The beta app (`com.qariah.app.beta`) registers `qariah-beta://` (and `exp+qariah-beta`) instead of `qariah://`; links the app builds use the scheme of the running app. Keep the OAuth rule: the callback scheme is not an iOS URL scheme.
**Acceptance:** `npx expo config --type public` for both variants shows the right schemes; tsc.
**Functional acceptance:** config read + `queued for Tier 2` (`unzip -p … Info.plist` of the beta build). **Test cases:** LNK, AUTH-01.
- [x] Task 24

### Task 25: The notification card opens the notification settings on iOS 26+ (TECH_DEBT #348)
**Story:** S51.4 · **Files:** the notification card and Settings item (`components/notifications/`, `components/settings/notificationsSettingsItem.ts`)
**Change:** On iOS 26 and later, open the notification-settings URL; keep `Linking.openSettings()` elsewhere.
**Acceptance:** a Jest test of the URL choice by OS version.
**Functional acceptance:** jest + `queued for Tier 2` (iPhone, iOS 27). **Test cases:** NTF, SET-01.
- [x] Task 25

### Task 26: One daily notice in total (TECH_DEBT #328)
**Story:** S51.4 · **Files:** `services/notifications/`
**Change:** When the app posts a notice on a day that also has a scheduled one (Friday Al-Kahf, continue listening), move or drop one, so a user gets at most one notice a day.
**Acceptance:** a Jest test for a Friday.
**Functional acceptance:** jest. **Test cases:** NTF, SET-01.
- [x] Task 26

## Lane Q — QF

### Task 27: Edit a pulled reflection in place (TECH_DEBT #256)
**Story:** S51.3 · **Files:** `services/userState/` (the reflection edit path)
**Change:** Read QF's contract for editing a post (the `@quranjs/api` client code and the QF docs, not a generic section). If an edit endpoint exists, edit the post in place and fall back to today's create-then-delete on a 404/405. The live prelive check is an owner case at GATE 2 (no agent token).
**Acceptance:** Jest for both paths; tsc.
**Functional acceptance:** jest; owner case AUTH-07 on the beta. **Test cases:** AUTH, RFL, UPG-05, AUTH-07.
- [x] Task 27

### Task 28: Remove the unused QF OAuth scopes (SEM-S3) — OWN BRANCH, held
**Story:** S51.6 · **Files:** `services/auth/` scope list; branch `s51/sem-s3` from the sprint base, its own draft PR to `qariah-main`
**Change:** Follow `planning/divergence-audit-2026-10-24/seams_qariah_only.md` SEM-S3. Keep every scope a call still needs (grep each API call).
**Acceptance:** tsc; auth tests.
**Functional acceptance:** owner prelive sign-in at GATE 2. **Test cases:** AUTH, UPG-05.
**Result:** draft PR #699 (`d6e1c4fe`, base: the sprint branch), held for the owner check.
- [x] Task 28

## Lane W — widgets (uses devices)

### Task 29: iOS small and medium widgets render (TECH_DEBT #353)
**Story:** S51.1 · **Files:** `targets/widgets/`, `modules/bayaan-widgets/`
**Change:** Find why every small and medium widget renders a grey placeholder (the row says the large sizes render) and fix it. Prove it on the iOS simulator (a Release build, the Home Screen with each widget).
**Acceptance:** a simulator screenshot of each small and medium widget with content.
**Functional acceptance:** device (simulator). **Test cases:** WID, LNK-02, STB, PERF.
- [x] Task 29

### Task 30: Android widgets follow the app language (TECH_DEBT #357)
**Story:** S51.1 · **Files:** `modules/bayaan-widgets/` (Android), `services/widgets/`
**Change:** Find where the widget text and data pick a language; use the app language. Check iOS once #353 renders.
**Acceptance:** emulator screenshot with the app in Arabic on an English device.
**Functional acceptance:** device (emulator, through the device lock). **Test cases:** WID, I18N-07.
- [x] Task 30

## Lane I — field-crash investigations (read first)

### Task 31: Investigate #593, #594, #601, #677/#678 and #603
**Story:** S51.5 · **Files:** read-only first
**Change:** For each issue: read the Sentry event (build, OS, device, stack, breadcrumbs), decide v1 or v2 lineage and whether the build is still served. Fix only a clear root cause in a separate commit with a test; otherwise post the finding on the issue and label it.
**Acceptance:** a finding on each issue.
**Functional acceptance:** per fix. **Test cases:** per fix (MSH, ROT, RCP).
- [x] Task 31

### Task 32: Investigate the pink madd stroke (GitHub #350)
**Story:** S51.5 · **Files:** the Mushaf glyph renderer (read first)
**Change:** Find why the madd mark over ٱلسَّمَآءُ renders in pink and offset (a colour layer, a font feature, a highlight). Fix it if the cause is clear; else post the finding.
**Acceptance:** a finding or a fix with a before/after screenshot.
**Functional acceptance:** `queued for Tier 2` when fixed. **Test cases:** MSH.
- [x] Task 32

## Lane U — upstream drafts, operations, data

### Task 33: Draft the doc-only rotation-stage RFC (D5)
**Story:** S51.7 · **Files:** `planning/upstream-drafts/rfc-rotation-stage.md`
**Change:** Use the `qariah-rfc-author` skill. A short doc-only RFC: the defect Bayaan shares, the stage design, its size, the question "does Bayaan want it?". The small `pageForSpread` fix is named as a separate PR. Nothing is posted.
- [x] Task 33

### Task 34: The final round-up comment and the #294 bug text
**Story:** S51.7 · **Files:** `planning/upstream-drafts/roundup-380.md`, `planning/upstream-drafts/apple-targets-294.md`
**Change:** Round-up: `adversarial.md` §B.0 without item 3 (#317 stays open), plus the local-notifications question; check every PR number against `gh pr list -R thebayaan/Bayaan --author omar-zarka --state all`. #294: a minimal bug report for `@bacons/apple-targets` 5.0.0 with the repro and the patch. Nothing is posted.
- [x] Task 34

### Task 35: Share links open the app (GitHub #516)
**Story:** S51.8 · **Files:** a PR in `Qariah/qariah-landingpage`
**Change:** Get the Play app-signing SHA-256 through the Play Developer API (`generatedapks.list` for a recent versionCode: `certificateSha256Hash`), or report that the API does not give it. Add `/.well-known/apple-app-site-association` (team id from the iOS signing identity; `com.qariah.app` and `com.qariah.app.beta`; the paths the app handles: `/quran`, `/reciter`, `/mushaf`, `/adhkar`) and `/.well-known/assetlinks.json`, served as `application/json` (check the site's host config). Open the PR; the owner merges (a merge deploys qariah.org).
- [x] Task 35

### Task 36: Ops console: delete files after the catalog write (TECH_DEBT #343)
**Story:** S51.8 · **Files:** a PR in `omar-zarka/qariah-ops-console`
**Change:** "Remove from app": write the catalog first, then delete the served files; delete a replaced partial range file after its catalog write. Run the repo's own tests.
- [x] Task 36

### Task 37: Data for GATE 2 (D6, #329) and the token check (#16)
**Story:** S51.8 · **Files:** `planning/sprint-51-data.md`
**Change:** PostHog: how many people published or edited a QuranReflect reflection from the app in the last 90 days (D6); the `local_notifications_holdout` result: retention of `notify` vs `holdout` (#329). Cloudflare: with a read-only call, report whether the `.env.local` token can create API tokens (ops-console #16). No writes.
- [x] Task 37

### Task 38: Record D8 and the Galaxy A10s
**Story:** S51.8 · **Files:** TECH_DEBT #223 and the probe rows (review-by 2027-01-15), `docs/operations/regression-test-plan.md` "Device inventory" (the Galaxy A10s SM-A107F/DS: arriving; release builds only; check `ro.product.cpu.abilist`; cases #126, #127, #157, STB-07)
- [x] Task 38

## Controller tasks

### Task 39: Merge the Sprint 49 records PR #662 (R2 keep)
Merge `qariah-main` into `docs/sprint-49-records` (no force-push), resolve the conflicts, run `node scripts/ci-local.mjs --pr`, merge with `--merge`.
- [x] Task 39

### Task 40: Merge the hygiene PR #592 after a local check
- [x] Task 40

### Task 41: Close the stale crash issues
Read `docs/operations/triage-state.md`; close only the issues its rules allow (for example no event for N days on a build that is no longer served), with a comment each.
- [x] Task 41

### Task 42: Lint candidates and window-size reads (TECH_DEBT #35, #278) — after all lanes merge
Wide footprint, so last. #35: the 13 real-bug candidates (wire, drop or suppress with a reason). #278: the 22 files that read the window size at module load → read it in render (`useWindowDimensions`).
**Test cases:** the areas of the touched screens; `queued for Tier 2`.
**Result:** #278 in 15 files (`4cca7bde`, `1263de54`); #35: no real bug, reasons in TECH_DEBT #35 (the disable-line commit was reverted).
- [x] Task 42

### Task 43: TECH_DEBT archive pass (S51.9)
At close (post-sprint Step 11): archive the rows of inventory §5, plus #139, #140, #151, #22, and every row this sprint closed.
- [ ] Task 43
