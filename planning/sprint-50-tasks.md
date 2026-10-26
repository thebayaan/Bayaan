# Sprint 50 — task plan

Plan: `planning/sprint-50-plan.md`. Branch `sprint-50-qariah-iphone-driver`.
Tier 0 for each task: `NODE_OPTIONS=--max-old-space-size=8192 npx tsc --noEmit` (once, at the end of the
task), `npx eslint --fix <changed files>`, targeted Jest. Device checks go to the Tier-2 gate at close,
on the test iPhone (S50.1 driver) and the Pixel 3.

Executor: the controller (this session) does the device work (Tasks 1–4, 17–19). Implementation
subagents do the code tasks, at most two at a time, each in its own worktree (`isolation: worktree`;
`node_modules` cloned with `cp -cR`), and never touch a device.

---

### Task 1: Probe the iPhone driver routes and choose one

**Story:** S50.1 · **Files:** create `planning/sprint-50-iphone-driver-probe.md`
**Change:** Probe (a) WebDriverAgent (npm `appium-webdriveragent`, pinned; `xcodebuild build-for-testing`
with the team; `test-without-building` on the test iPhone; USB port forward with `iproxy` from
`libimobiledevice`, or the CoreDevice tunnel) and (b) a minimal XCUITest target, for about 30 minutes
each. Record what works on iOS 27 with Xcode 26.6, and the choice with the reason.
**Acceptance (Tier 0):** the probe file names the route, and a tap by accessibility id worked on the
phone with that route (screenshot evidence in `~/claude/.scratch/sprint-50/probe/`).
**Functional acceptance:** device step on the test iPhone.
**Test cases:** none.
**Fork-discipline flags:** route (b) → `upstream-first-refactor-check` first; Apple developer account
write (a development App ID and profile for the runner) through Xcode automatic signing.

- [x] Task 1 — route (a) WebDriverAgent; `planning/sprint-50-iphone-driver-probe.md`

### Task 2: Build the iPhone driver (setup, command line, device lock)

**Story:** S50.1 · **Files:** create `scripts/iphone/` (setup, driver client, command line), modify
`scripts/with-device-lock.sh` only if the udid needs a change
**Change:** One setup command builds (once, cached by version), signs, installs and starts the runner,
and forwards its port. A command line (`scripts/iphone.sh <verb>`) gives: tap by id or text, type,
swipe, back, home, lock, unlock, alert accept or deny, launch, terminate, assert visible or not
visible, wait until visible, screenshot, screen tree. Paths are derived (`$HOME`,
`git rev-parse --show-toplevel`, `"${TMPDIR:-/tmp}"`); `check-portable-paths.sh` is clean.
**Acceptance (Tier 0):** `bash -n` and `node --check` clean; the portable-paths check exits 0; each
verb ran once on the phone.
**Functional acceptance:** device step on the test iPhone.
**Test cases:** none.
**Fork-discipline flags:** none (tooling).

- [x] Task 2 — `scripts/iphone/` (wda.sh, cli.mjs, lib/*), `scripts/iphone.sh`; verbs incl. a11y and record

### Task 3: Run the `.maestro` flows on the iPhone

**Story:** S50.1 (#219, #337) · **Files:** create `scripts/iphone-device-test.sh` and the flow
translator under `scripts/iphone/`; modify `.maestro/flows/` only where a flow fault (not an app
fault) breaks iOS 26 and later
**Change:** A runner that reads a `.maestro` flow (the commands that the flows use: `launchApp` with
`clearState`, `tapOn`, `assertVisible`, `assertNotVisible`, `extendedWaitUntil`, `runFlow` with
`when`, `inputText`, `eraseText`, `hideKeyboard`, `scrollUntilVisible`, `scroll`, `stopApp`,
`waitForAnimationToEnd`, `evalScript`, `runScript`, `copyTextFrom`, `assertTrue`) and runs it on the
iPhone. It writes PASS or FAIL and screenshots to `~/claude/.scratch/<task>/`. A case id maps to its
flow from the case catalog. Unsupported commands fail loudly.
**Acceptance (Tier 0):** unit tests of the translator (Jest or `node --test`); the smoke flows
`00-launch`, `01-tabs`, `02-browse-to-play`, `03-mushaf-open` PASS on the phone.
**Functional acceptance:** device step on the test iPhone.
**Test cases:** QP-01, QP-03, QP-04, QP-09 (agent on iOS, physical).
**Fork-discipline flags:** none.

- [x] Task 3 — `scripts/iphone-device-test.sh` + `scripts/iphone/run.mjs`; smoke 4/4 on the test iPhone; #219 fixed by the flow order (01-tabs); tests `scripts/__tests__/iphone-driver.test.mjs`

### Task 4: QP-05 and NTF-08 on the iPhone; docs for the driver

**Story:** S50.1 · **Files:** add flows or procedures for QP-05 and NTF-08 (iOS); modify
`.claude/skills/qariah-boot-gate-verify/SKILL.md`, `docs/operations/regression-test-plan.md`,
`.maestro/README.md`, `TECH_DEBT.md` (#299, #219, and #337 if PR #662 has merged)
**Change:** QP-05 (tap a surah, pause, play; assert the mini player) and NTF-08 (fresh install, play
Al-Kawthar to its end, the card shows, "Not now", then "Allow" and the system dialog) pass on the
phone. Update the docs; move the Who column of each case that moves.
**Acceptance (Tier 0):** both cases PASS with screenshots; docs updated.
**Functional acceptance:** device step on the test iPhone.
**Test cases:** QP-05 (both), NTF-08 (owner → agent).
**Fork-discipline flags:** none.

- [x] Task 4 — QP-05 flow `regression/player/play-pause.yaml`; NTF-08 flows `notification-card.yaml` + `notification-card-allow.yaml` (ios-only); docs updated (boot-gate skill step 8, regression-test-plan, `.maestro/README.md`)

### Task 5: `typecheck` script with an 8 GB heap

**Story:** S50.3 (#321, #335) · **Files:** modify `package.json` (scripts only), `.github/workflows/test.yml`
or the workflow that runs `tsc`, the skills and docs that tell an agent to run `npx tsc --noEmit`
**Change:** add `"typecheck": "node --max-old-space-size=8192 node_modules/typescript/bin/tsc --noEmit"`
(or the same effect), use it in CI, and point the docs at it.
**Acceptance (Tier 0):** `npm run typecheck` exits 0.
**Functional acceptance:** jest/CI config only.
**Test cases:** none.
**Fork-discipline flags:** `package.json` is upstream: scripts only, a ledger row if a new key is added.

- [x] Task 5 — `npm run typecheck` (`936b2167`)

### Task 6: Ops-script fixes (#174, #175, #189, #181)

**Story:** S50.9 · **Files:** `scripts/triage-lifecycle.mjs` (#174), `jest.config.*` or a `node --test`
runner and `package.json` scripts (#175), `.github/workflows/` (#189: run `scripts/check-url-leaks.sh`
on every push to `qariah-main` and on every PR), `scripts/publish-to-public.sh` (#181)
**Change:** #174 a valid `statsPeriod` and a non-silent error; #175 the `scripts/__tests__/*.mjs`
tests run in CI; #189 the URL-leak guard runs on non-sprint commits; #181 the leak gate fails on any
storage-origin host that is not on an explicit placeholder allow-list.
**Acceptance (Tier 0):** each script's test passes; the `.mjs` tests run with the new command.
**Functional acceptance:** jest / script tests.
**Test cases:** none.
**Fork-discipline flags:** none.

- [x] Task 6 — merged `2d6f1de8`; review: 1 Medium (pre-existing auto-close on an incomplete index) fixed, 5 Low fixed

### Task 7: Catalog-script fixes (#298, #326, #224)

**Story:** S50.9, S50.3, S50.6 · **Files:** `scripts/upload-catalog.mjs` (#298),
`scripts/catalog-r2-mutate.mjs` (#326), `scripts/audit-partial-audio-paths.mjs` (#224), their tests
**Change:** #298 refuse to write the bundled catalog over a live catalog that is newer (or require an
explicit flag); #326 `fieldProblems` compares the nested `rewayat` fields; #224 a `429` or `5xx` is
UNKNOWN, retry with backoff, concurrency about 4, exit non-zero while any row is UNKNOWN. No live
write; a dry run or a read-only probe only.
**Acceptance (Tier 0):** new tests pass.
**Functional acceptance:** jest.
**Test cases:** none.
**Fork-discipline flags:** none (scripts).

- [x] Task 7 — merged `0e3989d4`; review: no High/Medium, 2 Low fixed

### Task 8: Play a partial upload from its suffixed path (#70 (a)(c))

**Story:** S50.6 · **Files:** `data/reciterData.ts`, `services/dataService.ts`,
`data/__tests__/catalog-contract.test.ts`, a new or extended test of `fetchAudioUrl`
**Change:** `SurahMetadata` gets `audio_path?: 'suffixed'`. `fetchAudioUrl` returns
`{server}/{surah-padded}-{from}-{to}.mp3` for an entry with `audio_path: 'suffixed'`, and the current
path for every other entry. The contract test accepts only `'suffixed'` or no value.
**Acceptance (Tier 0):** tsc, Jest.
**Functional acceptance:** jest (URL builder); device: queued for Tier 2 (a partial recitation plays).
**Test cases:** PLY (agent and both cases), LST-06.
**Fork-discipline flags:** `services/dataService.ts` and `data/reciterData.ts` are upstream files →
`upstream-first-refactor-check`; a ledger row.

- [x] Task 8 — merged `11cbe982`; review: no High/Medium, 2 Low fixed

### Task 9: Ops console — #318, #322, #70 (b)

**Story:** S50.5 · **Files:** in `~/claude/qariah-ops-console` (its own worktree and branch
`s50/arabic-contract-manifest-audio-path`)
**Change:** #318 the reciter form and the API refuse a reciter without an Arabic-script
`name_arabic`, and refuse `bio_en` without `bio_ar`; #322 `updateManifest()` creates with a condition
that R2 documents; #70 (b) a partial upload writes `audio_path: 'suffixed'` in its `surah_metadata`
entry. Tests in that repository. One PR to its `main`; no deploy.
**Acceptance (Tier 0):** that repository's typecheck and tests pass.
**Functional acceptance:** its tests.
**Test cases:** none (other repository).
**Fork-discipline flags:** external repository; no deploy.

- [x] Task 9 — qariah-ops-console PR #21 (6 commits incl. the review fixes); not deployed (owner)

### Task 10: Keep the "continue listening" notice across an Android force-stop (#330)

**Story:** S50.3 · **Files:** `services/notifications/notificationScheduling.ts`,
`services/notifications/notificationsSync.ts` (or the boot sync), the notifications MMKV store, tests
**Change:** persist the last play (surah, reciter, time) in the notifications MMKV; at the boot sync,
set the continue notice again when its time is still in the future.
**Acceptance (Tier 0):** tsc, Jest (the boot sync schedules the notice from the persisted play).
**Functional acceptance:** jest; device: queued for Tier 2 (NTF-05 force-stop step, Pixel).
**Test cases:** NTF (agent cases), SET-01; trigger UPG, EDG-01, EDG-02.
**Fork-discipline flags:** new MMKV key in a Qariah-only service; a ledger note if needed.

- [x] Task 10 — merged `c14df391`; review: no High/Medium, 1 Low fixed

### Task 11: Reciter profile — a long name does not run under the share icon (#320)

**Story:** S50.3 · **Files:** `components/reciter-profile/` (the header)
**Change:** limit the title width by the icon row, or wrap it to two lines.
**Acceptance (Tier 0):** tsc, an RNTL test of the header style if practical.
**Functional acceptance:** device: queued for Tier 2 (Anwar Mansour profile on both phones).
**Test cases:** RCP.
**Fork-discipline flags:** upstream file → a ledger row and an upstream-candidate note.

- [x] Task 11 — merged `d7a97b43`; review: no High/Medium, 1 Low fixed

### Task 12: The Arabic country rows sort the same on both platforms (#323)

**Story:** S50.3 · **Files:** `data/countryCollections.ts` (or the row that sorts the countries), a test
**Change:** sort by a fixed key (the English name or the catalog order), not by an Arabic locale compare.
**Acceptance (Tier 0):** Jest (the order does not depend on the locale).
**Functional acceptance:** jest; device: queued for Tier 2 (I18N on both phones).
**Test cases:** LST, I18N-02.
**Fork-discipline flags:** check whether the file is Qariah-only.

- [x] Task 12 — merged `d7a97b43`; iOS Arabic order verified on the test iPhone (Algeria, Australia, Cameroon)

### Task 13: The mini player shows the reciter image (#262)

**Story:** S50.7 · **Files:** the `FloatingPlayer` prop source (`components/player/`), a test
**Change:** pass the reciter image URL the way the full player does.
**Acceptance (Tier 0):** tsc, Jest.
**Functional acceptance:** device: queued for Tier 2 (Zaynab Talha on the iPhone).
**Test cases:** PLY.
**Fork-discipline flags:** upstream file → ledger row, upstream candidate.

- [x] Task 13 — merged `c0af9207`; #262 seen fixed on the test iPhone (the mini player shows the photo)

### Task 14: iOS Mushaf fixes — #261, #316

**Story:** S50.7 · **Files:** the deep-link handler and `components/sheets/` (#261);
`components/sheets/verse-actions/WBWContent.tsx` or the Mushaf settings checkboxes (#316)
**Change:** #261 close the open sheet before a deep link navigates; #316 give each checkbox an
accessibility label from its visible text.
**Acceptance (Tier 0):** tsc, Jest.
**Functional acceptance:** device: queued for Tier 2 (the iPhone driver: a deep link with the sheet
open; the accessibility tree of the checkboxes).
**Test cases:** LNK, MSH.
**Fork-discipline flags:** upstream files → ledger rows, upstream candidates.

- [x] Task 14 — merged `6c2b98f4`; #261 and #316 verified on the test iPhone

### Task 15: Rules-of-hooks fix and the lint pass (#236)

**Story:** S50.8 · **Files:** `app/(tabs)/(c.collection)/collection/notes.tsx`, Qariah-owned files with
ESLint errors, `.github/workflows/lint.yml`
**Change:** move the `verseNotes` guard after the hooks; fix the ESLint errors in Qariah-owned files
only; make ESLint blocking for the Qariah-owned files if a file list can scope it, else record why not.
**Acceptance (Tier 0):** tsc, Jest, ESLint count on Qariah-owned files is 0 (or the recorded residue).
**Functional acceptance:** jest; device: Collection → Notes on Tier 2.
**Test cases:** PLY-09, PLY-11, VRS-02, VRS-03, DLD-04, FLG-01.
**Fork-discipline flags:** Qariah-owned files only.

- [x] Task 15 — merged `f380f299`; review: 1 Medium (pin the upstream SHA) fixed

### Task 16: The beta app gets its own App Group (#289)

**Story:** S50.8 · **Files:** `app.config.ts`, `scripts/ios-archive.sh` (beta swaps), the entitlements of
the app, the share extension and the widget, the App Group readers (MMKV, widgets, share intent), a
one-time data move, tests
**Change:** the beta archive uses `group.com.qariah.app.beta` for every target, and keeps read access
to `group.com.qariah.app` for one release to move its data at the first launch. Register the group with
Xcode automatic signing; if that cannot register it, stop and record an owner portal step.
**Acceptance (Tier 0):** tsc, Jest; `ios-archive.sh --dry-run --beta` checks the ids and the group.
**Functional acceptance:** device: a beta-configured build on the test iPhone keeps its favorites after
the move; widgets read the new group.
**Test cases:** WID, STB, UPG, LNK-02; trigger STB, PERF.
**Fork-discipline flags:** native config; Apple developer account write.

- [x] Task 16 — branch `qariah/289-beta-app-group` (2026-10-23, after the owner's portal step); the data move PASS on the test iPhone (switches and page 50 kept; the move runs once)

### Task 17: iOS Mushaf blank pages after a language change (#315)

**Story:** S50.7 · **Files:** found by the repro
**Change:** reproduce on the test iPhone with the driver (Arabic → English), find the cause, fix it.
**Acceptance (Tier 0):** the repro no longer shows blank pages.
**Functional acceptance:** device step on the test iPhone.
**Test cases:** MSH, ROT, I18N.
**Fork-discipline flags:** upstream file → ledger row.

- [x] Task 17 — #315 reproduced on the test iPhone (2/2) and fixed: the pagers follow the native direction (`components/mushaf/pagerDirection.ts`); after the fix 2/2 PASS

### Task 18: More iOS owner cases move to the agent (S50.2, #269)

**Story:** S50.2 · **Files:** flows or procedures; `docs/operations/regression-test-plan.md`
**Change:** run QP-06, QP-07, QP-08 (iOS), QP-10 (and #269), QP-12, NTF-01 (iOS banner) on the phone.
Move each to `agent` (iOS) with a flow or a procedure, or record why it stays `owner`.
**Acceptance (Tier 0):** each case has a result and evidence.
**Functional acceptance:** device steps on the test iPhone.
**Test cases:** QP-06, QP-07, QP-08, QP-10, QP-12, NTF-01.
**Fork-discipline flags:** none.

- [x] Task 18 — QP-06, QP-07, QP-08 (case scripts in `scripts/iphone/cases.mjs`), QP-10 (#269), QP-12, NTF-01 (banner flow) moved to agent (iOS); evidence `~/claude/.scratch/sprint-50/{qp06,qp10,qp12}/`

### Task 19: Device checks of the code tasks on the iPhone

**Story:** S50.3, S50.6, S50.7 · **Files:** none (evidence only)
**Change:** with the driver, run the device steps that Tasks 8, 11, 12, 13 and 14 queued, on a build
that has all of them.
**Acceptance (Tier 0):** each step PASS with a screenshot, or a fix loop.
**Functional acceptance:** device steps.
**Test cases:** as in each task.
**Fork-discipline flags:** none.

- [x] Task 19 — device steps of Tasks 12, 13, 14 PASS on the test iPhone (see each task line); Task 11 (#320) and Task 8 (#70) checked at Tier 2

### Task 20: Name the icon buttons of the full player (owner request 2026-10-21)

**Story:** S50.7 · **Files:** `components/player/v2/` (the player controls), the `qariah` i18n namespace, tests
**Change:** The test iPhone showed seven icon buttons of the full player with no accessibility label
(skip back and forward 15 s, previous, play/pause, next, options, repeat, sleep timer, the
locate-verse button, the slider). Give each a role, a label (play/pause follows the state) and a
`testID`. Done with Task 13 by one implementer.
**Acceptance (Tier 0):** tsc, eslint, an RNTL test of the labels.
**Functional acceptance:** device: `scripts/iphone.sh a11y` on the full player at Tier 2.
**Test cases:** PLY.
**Fork-discipline flags:** upstream files → ledger rows, upstream candidates.

- [x] Task 20 — merged with Task 13; labels and testIDs seen in the a11y tree of the full player

### Task 21: The bottom sheets expose their content (owner approval 2026-10-21)

**Story:** S50.1, S50.7 · **Files:** `components/BottomSheetModal.tsx`, `components/player/v2/PlayerSheet.tsx`
**Change:** `accessible={false}` on the two gorhom sheets. Before/after on the test iPhone:
`~/claude/.scratch/sprint-50/a11y-sheet/compare-restore-sheet.png`, `compare-full-player.png`.
**Test cases:** PLY, and every sheet; probably #260 (Android) too.

- [x] Task 21 — `b965c25b`; ledger section added

### Task 22: Play after "Clear cache" (QP-08, found by the iPhone driver; owner approval 2026-10-22)

**Story:** S50.1 · **Files:** `patches/react-native-screens+4.29.0.patch` (backport of react-native-screens PR #4862)
**Change:** react-native-screens 4.29.0 drops a user tab selection on iOS 26.1+ when a mount transaction lands
between `shouldSelectTab:` and `didSelectTab:` (the mini-player accessory goes away after the clear). JS then keeps
the old tab focused and the visible tab gets `pointerEvents: 'none'`. Pre-existing on `qariah-main`.
**Test cases:** QP-08 (iOS), and every tab selection; trigger: native dependency → STB, PERF.

- [x] Task 22 — merged `04a08c53`; QP-08 PASS 2/2 on the test iPhone (baseline FAIL)

### Task 23: Play tap in the first seconds after a cold start (QP-07 → PLY-04, found by the iPhone driver)

**Story:** S50.1 · **Files:** the player restore path
**Change:** a tap on the restored mini player about 2 s after a force-quit and launch does not start the audio
(baseline 3/3, Sprint 50 build 2/3). Pre-existing on `qariah-main`.
**Test cases:** QP-07, PLY-04.

- [x] Task 23 — merged `3a0ba0a9`; QP-07 PASS 3/3 on the test iPhone (baseline FAIL)
