# Sprint 50 — an agent drives the physical test iPhone; audio for partial uploads; Bucket A sweep

**Kickoff:** 2026-10-21, through `qariah-sprint-run` (autonomous after GATE 1).
**Branch:** `sprint-50-qariah-iphone-driver`, from `qariah-main @ f835f9a7`.
**Worktree:** `.claude/worktrees/physical-iphone-testing-00c9fd` (the session worktree).
**Number:** the owner asked for "Sprint 49". Sprint 49 is the beta-only "Follow my recitation" run
(branch `sprint-49-qariah-follow-along-beta`, records PR #662, unmerged), so this run is Sprint 50.

## Goal

An agent tests on the physical test iPhone with no person, the same way that it tests on the Pixel:
install, tap, type, swipe, assert, screenshot, and run the test flows. The sprint also fixes the
silent audio of partial uploads (#70) and closes the approved Bucket A, release-readiness and
script rows.

## GATE 1 (owner, 2026-10-21)

The owner approved S50.1–S50.4, added #318 and #322, and then added all four extra groups:
the audio partials (#70, #224), the iOS bugs on the iPhone, release readiness (#289, #236) and
the ops-script fixes.

## Context at kickoff

- Upstream `develop` is 0 commits ahead of `qariah-main`.
- `ACTIVE_SPRINTS.md`: no `Active` or `Closing` sprint. Branches in flight elsewhere
  (`feat/qf-bff-base`, `fix/persist-hydration-guard`, `qariah/signals-phase3-build`,
  `rfc/022-local-backup`) do not touch the files below, except `fix/persist-hydration-guard`
  (player stores; S50.3 #330 does not touch them).
- Loop-drafted PRs to adopt: none. The two `remediation-drafted` issues have merged PRs
  (#459 for #457, #518 for #516).
- TECH_DEBT: PR #662 (unmerged) adds #331–#337. This sprint reserves **#338–#360**.
- Devices: the test iPhone (iPhone 15 Pro, iOS 27.0, udid `00008130-001675D43E98001C`) and the
  Pixel 3 (`8BNX1CU9Z`) are attached. Xcode 26.6.
- Disk: 16 GB free after a purge of DerivedData. Keep 15 GB or more before a release build.
- Build number: the derive is 3.2.2 (3375). TestFlight `com.qariah.app.beta` already has
  3.2.2 (3402) (#336), and the Play floor is 3369.

## Stories

### S50.1 — an agent drives the test iPhone (TECH_DEBT #299; also #219, #337)

Brief: `planning/prompts/physical-iphone-testing.md`.

1. Probe each route for about 30 minutes, then choose one:
   (a) WebDriverAgent (the XCUITest runner of Appium), driven over HTTP through a USB port forward;
   (b) a `QariahUITests` XCUITest target, added by a config plugin;
   (c) another route that works with iOS 27 on a physical device.
   Choose the route that needs no owner action beyond the existing Xcode sign-in, that reuses the
   `.maestro` flows or translates them mechanically, and that changes no upstream Bayaan file.
2. Build the chosen route:
   - one setup command that builds, signs, installs and starts the runner, and forwards its port;
   - an `adb`-style command line: tap by accessibility id and by text, type text, swipe, back, home,
     lock and unlock, accept or deny a system alert, launch and terminate the app, check that an
     element or a text is on screen, screenshot, and the screen tree;
   - a runner (`scripts/iphone-device-test.sh <flow or case>`) that runs the `.maestro` flows on the
     iPhone, and writes PASS or FAIL and screenshots to `~/claude/.scratch/<task>/`;
   - the device lock (`scripts/with-device-lock.sh --serial=<udid>`).
3. Make the flows that fail on iOS 26 and later pass (#219 `01-tabs`, #337), when the cause is the
   flow, not the app.

**Acceptance:** QP-01, QP-03, QP-04, QP-05, QP-09 and NTF-08 pass on the test iPhone with evidence.
`qariah-boot-gate-verify` ("iOS — physical test iPhone"), `docs/operations/regression-test-plan.md`
(each case that moves from owner to agent), `.maestro/README.md` and TECH_DEBT #299 are updated.

### S50.2 — more iOS owner cases move to the agent

Run each case on the test iPhone with the S50.1 driver: QP-06 (lock screen controls), QP-07,
QP-08 (iOS lock-screen card), QP-10 (rotation; also #269 on a physical iPhone), QP-12 (Warsh),
NTF-01 (the iOS permission banner). For each case: it moves to `agent` (iOS) with a flow or a
documented procedure, or the catalog records why it stays `owner`.

### S50.3 — Bucket A in this repository

- **#320** — a long reciter name runs under the share icon on the reciter profile. Limit the title
  width by the icon row, or wrap it to two lines.
- **#321 and #335** — `npx tsc --noEmit` runs out of the default heap. Add a `typecheck` npm script
  with `--max-old-space-size=8192`, and use it in CI and in the skills.
- **#323** — the Arabic country rows sort differently on iOS and Android. Sort by a fixed key.
- **#326** — `scripts/catalog-r2-mutate.mjs` `fieldProblems` cannot see inside `rewayat`. Add a
  check of the nested fields.
- **#330** — an Android force-stop loses the "continue listening" notice. Persist the last play in
  the notifications MMKV, and set the notice again in the boot sync when its time is in the future.

### S50.4 — the beta build floor (#336)

The next `com.qariah.app.beta` build must derive above 3402. Raise `VERSION_CODE_OFFSET` on this
branch at close so that the beta derives above 3402 and stays 3.2.2. Record the new offset in
`ACTIVE_SPRINTS.md`.

### S50.5 — ops console (other repository: `qariah-ops-console`)

- **#318** — the console enforces the app's Arabic catalog contract (`name_arabic` in Arabic script
  on every reciter; `bio_ar` when `bio_en` is set).
- **#322** — `updateManifest()` creates the manifest with a condition that R2 documents.
- **#70 (b)** — the partial-upload writer emits `audio_path: 'suffixed'`.

One PR in `qariah-ops-console`. The production deploy of the console is an owner action at GATE 2.

### S50.6 — audio for partial uploads (#70 (a)(c), #224)

- `data/reciterData.ts`: `SurahMetadata` gets `audio_path?: 'suffixed'`.
- `services/dataService.ts` `fetchAudioUrl`: a `suffixed` entry plays
  `{server}/{surah-padded}-{from}-{to}.mp3`; every other entry keeps the current path.
- `scripts/audit-partial-audio-paths.mjs` (#224): a `429` or `5xx` is UNKNOWN, not absent; retry
  with backoff; concurrency about 4; exit non-zero while a row stays UNKNOWN.
- The contract test accepts the new field. No live catalog write in this sprint.

### S50.7 — iOS bugs, each proven on the test iPhone

- **#262** — the mini player shows a placeholder image for some reciters (for example Zaynab Talha).
- **#261** — a deep link that arrives while the Mushaf settings sheet is open navigates under it.
- **#315** — the iOS Mushaf shows blank pages after the device language changes from Arabic to
  English.
- **#316** — the word-by-word checkboxes in Mushaf Settings have no accessibility label.
- **#269** — the rotation fix on a physical iPhone (with S50.2 QP-10).

A fix that changes an upstream file goes in `DIVERGENCE_LEDGER.md` and gets an upstream-candidate
note.

### S50.8 — release readiness for 3.3.0

- **#289** — the beta app gets its own App Group `group.com.qariah.app.beta` for every beta target
  (app, share extension, widget). The beta keeps read access to the old group for one release and
  moves its data at the first launch. Register the group with Xcode automatic signing; if that
  cannot register it, it is an owner portal step at GATE 2.
- **#236** — fix the rules-of-hooks defect in `app/(tabs)/(c.collection)/collection/notes.tsx`, and
  do the lint pass on Qariah-owned files only.

### S50.9 — ops-script fixes

- **#174** — `triage-lifecycle.mjs` `sentryIndex()` uses an invalid `90d` `statsPeriod`.
- **#175** — Jest does not run `scripts/__tests__/*.mjs`.
- **#298** — `scripts/upload-catalog.mjs` can overwrite the live catalog with the bundled copy.
- **#189** — `check-url-leaks.sh` does not run on commits outside a sprint (add a CI job).
- **#181** — the `publish-to-public.sh` leak gate is an allow-list; make it self-enforcing.

## Divergences planned

- S50.1 route (a): none (tooling, scripts and docs only). Route (b): a config plugin and a UI-test
  target. Run `upstream-first-refactor-check` first, and add a ledger row.
- S50.3 #320 (`components/reciter-profile/`, upstream file): a ledger row and an upstream candidate.
- S50.7 #262, #261, #315, #316: a row for each upstream file that changes.
- S50.8 #289: the beta App Group is Qariah-only (`app.config.ts`, the archive script).

## Upstream PRs planned

None posted. Upstream candidates go to `planning/upstream-drafts/sprint-50/`.

## External-state writes

- TestFlight `com.qariah.app.beta`: one build. Play internal track: one build.
- Apple developer account (through Xcode automatic signing with the owner's Xcode sign-in): a
  development App ID and profile for the iPhone test runner; the App Group
  `group.com.qariah.app.beta` and its use by the beta App IDs.
- `qariah-ops-console`: one PR. No deploy (owner).
- No R2 write. No upstream post. No production write.

## Reserved counters

- TECH_DEBT: #338–#360 (PR #662 owns #331–#337).
- `DATA_VERSION`: stays 11 (no bundled catalog change).
- `VERSION_CODE_OFFSET`: 359 → a value that derives above 3402 (S50.4).

## Boot-gate verification plan

- Baseline at kickoff: `qariah-boot-gate-verify`, debug, both platforms (the test iPhone and the
  Pixel 3).
- Tier 2 at close: release builds on both platforms. iOS on the test iPhone, with the S50.1 driver
  for the Stage 1 agent cases. Android on the Pixel 3 (never uninstall its app without the owner).

## Test cases

Stage 1 (QP-00 to QP-12) always runs. Per story:

- **S50.1, S50.4, S50.9, the S50.6 audit script, S50.3 #321 and #326:** scripts, tests, CI and
  docs map to no case. S50.1 is proven by its own acceptance cases on the iPhone (QP-01, QP-03,
  QP-04, QP-05, QP-09, NTF-08).
- **S50.2:** QP-06 (owner → agent?), QP-07 (owner → agent?), QP-08 (both), QP-10 (owner → agent?),
  QP-12 (owner → agent?), NTF-01 (both).
- **S50.3 #320** (`components/reciter-profile/`): RCP — every RCP case (agent, owner or both from
  the catalog).
- **S50.3 #323** (the Arabic country row): LST, I18N-02.
- **S50.3 #330** (`services/notifications/`, a new MMKV key): NTF, SET-01; trigger "persisted data"
  adds UPG, EDG-01, EDG-02.
- **S50.6 #70** (`services/dataService.ts`, `data/reciterData.ts`: the audio URL of a recitation):
  PLY, LST-06 (a partial recitation card plays).
- **S50.7 #262** (`components/player/`): PLY. **#261** (links and the Mushaf sheet): LNK, MSH.
  **#315** (`components/mushaf/`): MSH, ROT, I18N. **#316** (`components/sheets/Mushaf*.tsx`): MSH.
- **S50.8 #289** (entitlements, `app.config.ts`, the archive script, the App Group migration):
  WID, STB, UPG, LNK-02; trigger "native module or config plugin" adds STB and PERF.
- **S50.8 #236** (`app/(tabs)/(c.collection)/`): PLY-09, PLY-11, VRS-02, VRS-03, DLD-04, FLG-01.

**Risk triggers fired:** "persisted data" (#330 MMKV key; #289 App Group move) → UPG, EDG-01,
EDG-02. "Native module or config plugin" (#289; S50.1 if route (b)) → STB, PERF, WID.
