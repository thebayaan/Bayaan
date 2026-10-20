# Sprint 48 task plan

From `planning/sprint-48-plan.md` (`qariah-sprint-execute` Step 1). Work the tasks in order, one implementer at a
time, in the sprint worktree `.claude/worktrees/loving-chatelet-dbeb8c` on `sprint-48-qariah-listen-notifications`.
Exceptions: T20 (another repository) and T19 (docs only) can run beside the app tasks.

**Tier 0 for every task:** `npx tsc --noEmit`; `npx eslint --fix` on the changed files; the targeted Jest suites
(`BAYAAN_OVERLAY_DB_DIR=bundled npx jest <paths>`); a debug launch on the emulator only when the task touches the
boot, render or native path. One focused commit for each task, with a `Co-Authored-By` trailer. No `--no-verify`,
no amend, no force-push.

**Kickoff baseline (2026-10-20, `e6dd18cc`):** debug boot gate PASS on both platforms. iOS: simulator (iOS 18.2),
Listen tab rendered. Android: emulator `qariah_pixel_7`, Listen tab rendered, a single-rewaya profile (Anwar Mansour)
rendered its surah rows (#114). Evidence: `~/claude/.scratch/sprint-48/bootgate/`. Finding: on that profile the long
header title runs under the share icon (record as a TECH_DEBT row).

---

### Task 1: Absorb upstream Bayaan at `5a813e23`

**Story:** S48.0 · **Files:** `.gitignore`, `scripts/ios-archive.sh` (conflicts), `DIVERGENCE_LEDGER.md`
**Change:** `git merge upstream/develop` (a merge commit; never a squash). Resolve `.gitignore` by keeping both
sides (add `.codex/`). Resolve `scripts/ios-archive.sh` by keeping Qariah's version: it already passes
`-allowProvisioningUpdates` on the archive and the export (upstream `e2931a4b` adds the same flag to the export).
Add a short ledger section "2026-10-20 — Sprint 48: upstream absorption at `5a813e23`".
**Acceptance (Tier 0):** tsc 0; the full Jest suite; `bash scripts/check-branding.sh`; `bash scripts/check-url-leaks.sh --dry-run`.
**Functional acceptance:** `git show --remerge-diff --stat HEAD` lists only the two files.
**Test cases:** FLG-01 agent (queued for Tier 2), FLG-02 both (queued for Tier 2).
**Fork-discipline flags:** upstream absorption → ledger section. Close #637 after the merge (controller).

- [x] Task 1 — merge `23dcd1f5`; tsc 0, Jest 358/4,082, branding + URL-leak clean; FLG-01, FLG-02 queued for Tier 2

### Task 2: Stop the Jest expo-sqlite mock from leaking temp folders (TECH_DEBT #317)

**Story:** S48.9 · **Files:** modify `test-utils/mockExpoSqlite.ts`, `test-utils/__tests__/mockExpoSqlite.test.ts`
**Change:** in `resetDatabases()`, close the handles, then `fs.rmSync(previousDir, {recursive: true, force: true})`
before `mkdtempSync`. Remove the last folder in a process `exit` handler (registered once). Add a test: after two
`resetDatabases()` calls, the first folder is gone. Draft the upstream chore PR text in
`planning/upstream-drafts/sprint-48/mock-expo-sqlite-cleanup.md` (not posted).
**Acceptance (Tier 0):** tsc; `npx jest test-utils services/database`; count `$TMPDIR/expo-sqlite-*` before and after one full run: the count does not grow.
**Functional acceptance:** jest.
**Test cases:** none.
**Fork-discipline flags:** upstream file (same as upstream) → ledger row; upstream candidate.

- [x] Task 2 — `a5ea5e1a`; lazy folder + reset removes it (an exit handler never fires in Jest); 4 more files; folder count flat; review: no High/Medium

### Task 3: Remove "Trending This Week"

**Story:** S48.1 · **Files:** `config/branding.js`, `.github/workflows/publish-trending.yml`,
`docs/operations/automation-inventory.md`, `docs/operations/regression-test-plan.md` (QP-03 row order),
`config/__tests__/branding-invariants.test.ts`
**Change:** set `{id: 'trending', enabled: false}`. Remove the `schedule:` trigger of the workflow and keep
`workflow_dispatch`, with a comment that names the owner decision of 2026-10-18. Change the inventory row to
"dispatch only (row off)". Remove "Trending This Week" from the QP-03 row order. Add an invariant test: the
`trending` row is present and disabled.
**Acceptance (Tier 0):** tsc; `npx jest config`; a debug launch on the emulator shows no Trending row.
**Functional acceptance:** jest + adb-device-step (screencap of the Listen tab).
**Test cases:** LST-02 both, LST-03 agent, LST-04 agent, LST-05 agent; FLG-01 agent, FLG-02 both.
**Fork-discipline flags:** none (config seam).

- [x] Task 3 — `2e642a44` + review fix `8e3edb90` (no trending fetch while the row is off; header text); emulator: no Trending row; Jest 19 suites, 112 tests

### Task 4: Make the audit-log append in `catalog-r2-mutate.mjs` safe (TECH_DEBT #302)

**Story:** S48.2 · **Files:** `scripts/catalog-r2-mutate.mjs`, `scripts/__tests__/catalog-r2-mutate.test.mjs`
**Change:** the audit-log read (`:159-166`) keeps the ETag of the object. The append PUT (`:275-279`) sends
`If-Match: <etag>` (the Cloudflare REST API supports it). On HTTP 412, read again, append again, and try up to 3
times with a random wait. A missing log uses `If-None-Match: *`. Extract the append into a function that takes a
`fetch` so a test can drive the 412 path.
**Acceptance (Tier 0):** `node --test scripts/__tests__/catalog-r2-mutate.test.mjs` (or the suite's runner); a test for the 412 retry.
**Functional acceptance:** jest/node test.
**Test cases:** none.
**Fork-discipline flags:** none (Qariah script).

- [x] Task 4 — `09806b40`, `b76f8958`, `26948a23`. Probe 2026-10-20: the REST PUT ignores `If-Match`/`If-None-Match`, so the protection is a pre-PUT ETag re-check (window = the PUT), plus a newline guard, 30 s timeouts, `maybeWritten`, exit code 2. #302 → PARTIAL (full fix: an S3 key for `qariah-backups`); the console side is conditional in qariah-ops-console#20. 672 script tests pass

### Task 5: Add the optional `added_at` field to the catalog type and the contract test

**Story:** S48.2 · **Files:** `data/reciterData.ts` (`SurahMetadata`), `data/__tests__/catalog-contract.test.ts`
**Change:** `added_at?: string` (an ISO date `YYYY-MM-DD`) on `SurahMetadata`, with a doc comment. The contract
test checks: when `added_at` is present, it is a valid ISO date that is not in the future. (Task 7 makes it
required for the bundled catalog.)
**Acceptance (Tier 0):** tsc; `npx jest data`.
**Functional acceptance:** jest (data contract).
**Test cases:** none.
**Fork-discipline flags:** upstream type file → ledger row; upstream candidate (in RFC-023).

- [x] Task 5 — `0735cf26` (optional `added_at` type; contract checks the format when present and that no complete row has a range; no mapper drops the field); controller review: no findings

### Task 6: Write the `added_at` backfill transform

**Story:** S48.2 · **Files:** create `scripts/catalog-added-at.mjs`, `scripts/__tests__/catalog-added-at.test.mjs`
**Change:** a `catalog-r2-mutate.mjs` transform (default export `(reciters) => ({reciters, allowedFields, summary})`).
It reads `catalog-version.json`, then each `catalog/history/v{1..N}.json` from the public origin (read only), with
a local cache in `~/claude/.scratch/sprint-48/catalog/history/`. The key of a recitation is
`reciter.id|rewayah.id|surah|range.from|range.to`. The first version that has the key gives the date (the version's
date from its audit entry or its `LastModified`). A recitation older than the history gets its rewayah
`created_at`. Never change an `added_at` that exists. A complete surah often has no `surah_metadata` row ("no
row means complete"; 139 listed surahs in the bundled catalog have none): add a row `{surah, is_full: true,
added_at}` for each listed surah that has no row (the ops console, PR qariah-ops-console#20, writes the same shape).
Write `added_at` only as `YYYY-MM-DD` (the console's schema rejects other forms). `allowedFields` covers only the
`rewayat` field. The summary
gives the counts (stamped from history, stamped from `created_at`, already present).
**Acceptance (Tier 0):** unit tests with a 3-version fixture history (a new recitation in v2, a range change in v3,
a recitation older than v1); then `node scripts/catalog-r2-mutate.mjs --transform=scripts/catalog-added-at.mjs
--dry-run --out=~/claude/.scratch/sprint-48/catalog/dry-run` against the live catalog. Record the counts.
**Functional acceptance:** jest/node test + a read-only dry run.
**Test cases:** none.
**Fork-discipline flags:** none (Qariah script). The dry run reads R2 and writes nothing.

- [x] Task 6 — `038d2f66` + `a47a0839` (rows first seen in v1 get the rewayah `created_at`); read-only dry run v92 → v93: 1,595 rows dated (82 from versions, 1,513 from `created_at`), 140 rows added for complete surahs, 1 orphan row left; contract test 12/12 on the output; 725 script tests. Review before the write: running

### Task 7: Write the next catalog version and update the bundled catalog (controller)

**Story:** S48.2 · **Files:** `assets/data/catalog.json`, `services/dataService.ts`, `data/__tests__/catalog-contract.test.ts`
**Change (the controller does the external write itself):** read the Task 6 dry-run. Do the hard-rule #14 check
(`ACTIVE_SPRINTS.md` has no other R2 claim; `catalog-version.json` is still the version the dry run read). Run the
transform with `--write`. Read back the new version. Then `node scripts/sync-bundled-catalog.mjs --apply`, `DATA_VERSION` 10 →
11 with a comment, and make `added_at` required on every `surah_metadata` entry in the contract test.
**Acceptance (Tier 0):** tsc; `npx jest data`; `node scripts/sync-bundled-catalog.mjs --check` exits 0.
**Functional acceptance:** data contract + a live read of the new version.
**Test cases:** RCP-02 agent, RCP-03 both, RCP-04 agent, RCP-05 agent; UPG-01–UPG-07 (queued for Tier 2), EDG-01 agent, EDG-02 agent (queued for Tier 2).
**Fork-discipline flags:** external-state write (R2 four keys + audit log) → hard-rule #14. Logs to `~/claude/.scratch/sprint-48/catalog/`.

- [x] Task 7 — live v92 → v93 (2026-10-20 16:22 UTC; equals the reviewed dry run; 1,595/1,595 listed recitations dated); bundled catalog synced, `DATA_VERSION` 11, contract test requires `added_at` (`48083436`); production branches read the new rows the same as before

### Task 8: Add `getNewlyAddedRecitations`

**Story:** S48.3 · **Files:** `data/reciterCollections.ts`, create `data/__tests__/reciterCollections.newlyAdded.test.ts`
**Change:** `getNewlyAddedRecitations({windowDays = 30, minCount = 10, now = new Date()} = {})` returns
`{reciter, rewayah, surah, range?, addedAt}[]`, newest first (ties: reciter name, then surah). Loop over each rewayah's listed surahs (`surah_list`) and look up the
`surah_metadata` row of each: a removed recitation can leave a dated row behind (the ops console keeps rows
when it delists a surah; review of qariah-ops-console#20). It takes the items of
the last `windowDays`; if there are fewer than `minCount`, it fills with the newest items up to `minCount`. It
skips a rewayah or a reciter that the catalog marks archived, if such a flag exists. Keep `getNewlyAddedReciters`.
**Acceptance (Tier 0):** tsc; the new test (window, fill, order, missing `added_at`).
**Functional acceptance:** jest.
**Test cases:** LST-02 both, LST-03 agent, LST-04 agent, LST-05 agent.
**Fork-discipline flags:** upstream file, additive function → ledger row.

- [x] Task 8 — `ec4e0cdf` + review fix `a6c3532e` (loops over `surah_list`; window, fill to 10, stable order; no throw on a huge `windowDays`; 22 tests)

### Task 9: The "Newly Added" row shows recitations

**Story:** S48.3 · **Files:** `config/branding.js`, `config/branding.d.ts` (`HomeRowId`), `components/RecitersView.tsx`
(`DEFAULT_HOME_ROW_CONFIG`, `rowNodes`), a card component (create `components/cards/RecitationCard.tsx` or reuse
`SurahCard`), i18n rows in `planning/pass-c/arabic-review/ui-strings.csv` + generated `i18n/locales/{en,ar}/qariah.json`
**Change:** run `upstream-first-refactor-check` first. Add the row id `newly-added-recitations` after `newly-added`;
enable it and set `newly-added` to `enabled: false`. The row renders `getNewlyAddedRecitations()` as cards: the
surah name (Arabic in Arabic mode), the reciter name (`getReciterDisplayName`), the reciter photo and the ayah range
(`formatAyahRange`). A tap does what `BrowseReciters.handleRecitationPress` does (`createTracksForReciter`,
`updateQueue`, `play`, `startNewChain`, `expandPlayerSheet`); put that sequence in a Qariah helper, and do not
change the upstream file. Cap the row at 20 cards, with at most 3 cards for each reciter (one new reciter with many surahs must not fill
the row; tester #555 asked for mixed reciters); keep the date order otherwise. The row must recompute when the
catalog is filled again: `isInitialized` flips only once, but `populateReciters` (`services/dataService.ts:115-121`)
refills `RECITERS` in place on the cache path, the bundled seed, the background refresh and the version poll. Add a
signal that changes on every fill (for example a counter in `useReciterStore` that `populateReciters` bumps, or a
subscriber list on `markRecitersUpdated` read with `useSyncExternalStore`), and key the `useMemo` on it (review of
`ec4e0cdf`). Prefer the smallest change in upstream files; record it in the ledger.
Row title: `qariah:homeRows.newlyAdded`. New strings go through the review CSV (section P,
with a suggested Arabic) and `node scripts/i18n-qariah-from-review.mjs`.
**Acceptance (Tier 0):** tsc; the branding invariant test (the new id is in the type and the config); a debug launch
on the emulator shows the row with recitations, and a tap on a partial recitation opens the player with the ayah
list at `range.from`.
**Functional acceptance:** RNTL test of the card (the range text, the press handler) + adb-device-step.
**Test cases:** LST-02 both, LST-03 agent, LST-04 agent, LST-05 agent; I18N-01 agent, I18N-02 agent, I18N-05 agent; FLG-01 agent.
**Fork-discipline flags:** divergence in `RecitersView.tsx` (already Qariah-changed) → upstream-first check; new card file → ledger row.

- [x] Task 9 — `83940475` (refill signal) + `64647001` (row, card, tap helper); full Jest 367 suites / 4,141 tests; emulator: the empty row hides; row with data + a partial tap queued until after Task 7. Review fix `dbcce32a` (the cap runs on the full dated list, then the window and the fill to 10); 46 tests. Device (emulator, debug, catalog v93): the row shows Sabaha Salik Al-Baqarah 1–69 and Ramla Hasan surahs; a tap on the partial card opens the player at 2:1 and plays; no FATAL (`~/claude/.scratch/sprint-48/t9-row-data.png`, `t9-tap-player.png`). LST-02 agent part PASS

### Task 10: Fix the Listen rows on the first Arabic launch on iOS (TECH_DEBT #314)

**Story:** S48.3 · **Files:** `components/RecitersView.tsx` (`Section`, `MemoizedFlatList`), maybe `utils/rtl.ts`
**Change:** in right-to-left, scroll each horizontal row to index 0 after its first content-size change
(`scrollToIndex`, the pattern in `components/modals/WhatsNewOnboarding/index.tsx:128-143`; an offset counts from the
end in RTL). Make `getItemLayout` use the real item length (`moderateScale(130)` card width plus the gap), not the
raw 130/140. Find why the country row is empty on the first launch (`removeClippedSubviews` on the row and on the
outer `ScrollView` is the first suspect) and fix it in the same task.
**Acceptance (Tier 0):** tsc; a Release simulator build, fresh install, launched with `-AppleLanguages (ar)`: the
rewayah, Full Quran and country rows start at their first card, and the country row has cards. Then English, and
Android Arabic, on the emulator.
**Functional acceptance:** adb-device-step / simctl screenshots on a FRESH install of a RELEASE build (a used debug
install did not show the bug).
**Test cases:** I18N-02 agent (fresh install), LST-02 both, LST-03 agent.
**Fork-discipline flags:** divergence in `RecitersView.tsx` → upstream candidate (the RTL row start).

- [x] Task 10 — `22e92b83` (`RtlRowFlatList`: on iOS in RTL a row scrolls to its start until the user drags it; exact `getItemLayout`) + the Newly Added row uses it. Fresh Arabic Release install on the simulator: all rows start at the first card, the country row has cards; English unchanged; Android emulator OK. 35 listen tests. Note for the close: in Arabic the country row order differs between iOS (Spain first) and Android (Australia first)

### Task 11: Stop `data/countryCollections.ts` from opening MMKV at import (TECH_DEBT #303)

**Story:** S48.9 · **Files:** `data/countryCollections.ts`
**Change:** replace the top-level import of `getCountryDisplayName` with a lazy `require('@/i18n/qariahCatalog')`
inside the function that uses it (`:57`), with a short comment.
**Acceptance (Tier 0):** tsc; `npx jest data i18n`; a test imports the module with MMKV mocked to throw and passes.
**Functional acceptance:** jest.
**Test cases:** LST-03 agent.
**Fork-discipline flags:** none (Qariah file).

- [x] Task 11 — `7ef8cafa` (lazy `require`; 2 new tests fail on the old code; 248 tests pass)

### Task 12: Render test for the `PlayerContent` queue insets (TECH_DEBT #307)

**Story:** S48.9 · **Files:** create `components/player/v2/PlayerContent/__tests__/PlayerContent.queueInsets.test.tsx`
**Change:** render `PlayerContent` in queue mode with mocked stores; fire `onLayout` on the header and the
controls; assert that `QueueList` gets `contentPaddingTop = insets.top + moderateScale(4) + headerHeight` and
`contentPaddingBottom = CONTROLS_BOTTOM_OFFSET + controlsHeight`.
**Acceptance (Tier 0):** the new test passes; it fails when the prop wiring is removed (check by hand once).
**Functional acceptance:** RNTL.
**Test cases:** none (a test only).
**Fork-discipline flags:** none.

- [x] Task 12 — `ee2bb0a8` (6 tests; 10 mutations of the wiring each fail at least one test; `jest components/player` 183 pass)

### Task 13: Keep lab devices out of the triage bot's `deeplink-dropped` issues (#646, #636)

**Story:** S48.9 · **Files:** `scripts/sentry-triage.mjs`, its test
**Change:** for an allow-listed message issue, read the `device` tag breakdown (already fetched for display). When
every event comes from a lab device (`isLabDevice` from `scripts/lib/lab-exclusion.mjs`), do not file it and do
not label it `user-impacting`. Verify on Sentry that the `device` tag holds "Pixel 3" for the lab phone (issue #646
shows it). The controller closes #646 (lab noise, 71 of 72 events) and #636 (beta 2877, superseded; 3203 is 100%
crash-free) with a comment each.
**Acceptance (Tier 0):** the script's tests; `node scripts/sentry-triage.mjs --dry-run` does not list QARIAHV2-3S as new.
**Functional acceptance:** jest/node test + dry run.
**Test cases:** none.
**Fork-discipline flags:** none (Qariah script).

- [x] Task 13 — `754a007c` (`scripts/lib/triage-lab-gate.mjs`; all-lab message issues skipped, mixed ones get a lab line, crashes unchanged; 700 script tests pass). #646 and #636 closed. Gap: the test iPhone shows as `iPhone16,1` (needs the lab tag at init, TECH_DEBT #222)

### Task 14: The local-notification core (pure logic and preferences)

**Story:** S48.6 · **Files:** create `services/notifications/{types.ts,prefsStore.ts,catalogDiff.ts,scheduler.ts,announcement.ts,index.ts}` and `services/notifications/__tests__/*`
**Change:** no native calls in this task (inject a `notifier` interface). Five types: `followed_recitation`,
`new_recitation`, `kahf_friday`, `continue_listening`, `whats_new`.
- `prefsStore.ts`: a persisted zustand store (key `qariah-notification-prefs`, `version: 1`, `guardedJSONStorage`
  like the other stores): one boolean for each type (default true), `softPromptAnswered`, `lastNotifiedDay`.
- `catalogDiff.ts`: snapshot = the set of recitation keys (Task 6 key). `diffCatalog(prev, next)` returns the new
  keys. No previous snapshot → return nothing and record the snapshot (first-check rule).
- `scheduler.ts`: from the candidates, pick at most one notification for each calendar day, in the order
  `followed_recitation`, `whats_new`, `new_recitation`, `kahf_friday`, `continue_listening`; summary text when more
  than 3 recitations are new; nothing for a type whose toggle is off, for a holdout user, or without permission.
- `announcement.ts`: the S48.8 rule (fresh install → record; foreground → record and cancel pending; background →
  candidate).
**Acceptance (Tier 0):** tsc; `npx jest services/notifications` (first check, diff, cap, order, toggles, holdout, announcement rule).
**Functional acceptance:** jest.
**Test cases:** UPG-01–UPG-07 (persisted store; queued for Tier 2), EDG-01 agent, EDG-02 agent.
**Fork-discipline flags:** new files under `services/` → ledger row.

- [x] Task 14 — `d83b8ea5` (71 tests; failed-read guard; empty snapshot = first check). Decisions for Tasks 15–16: a summary when 2 or more new recitations of one type (not more than 3), so no recitation is lost to the daily limit; the daily limit covers the app-posted types, and the two OS-scheduled types (Al-Kahf, continue) keep their own limits (Phase 1 limit, documented); an unknown holdout arm counts as holdout. Review fix `c28d720b`: `runCatalogCheck` (diff → pick → save → post → `markNotifiedToday`; no post when the save fails; held-back keys stay new), summary at 2+, `coveredKeys`, rehydrate once after a failed read, no re-announce after a downgrade; 128 tests. Ledger rows added

### Task 15: Add `expo-background-task`, the channels and the boot registration (native)

**Story:** S48.6 · **Files:** `package.json`, `package-lock.json` (`npx expo install expo-background-task`; check
that the lock adds only it and `expo-task-manager`), `app.config.ts` (plugin; `UIBackgroundModes` add `processing`
only if the plugin does not; `BGTaskSchedulerPermittedIdentifiers` keeps `${bundleId.ios}.audio`), `ios/`,
`android/` (`expo prebuild --no-clean`; restore the stripped comments with `git checkout -p`, TECH_DEBT #291),
create `services/notifications/backgroundTask.ts`, `entry.ts` (define the task at module scope), `services/qariahBoot.ts`
(`qariahAfterCatalogReady` registers the task with a 12 h minimum interval)
**Change:** `TaskManager.defineTask` at global scope in `entry.ts` (Qariah lines, before the router entry). The
task reads `catalog-version.json`; when the version changed, it fetches the catalog and runs the Task 14 logic, then
posts through `expo-notifications`. Create one Android channel for each type (`setNotificationChannelAsync`).
Register the task only when the user is not in the holdout.
**Acceptance (Tier 0):** tsc; jest; a debug build on both platforms launches; Android: `adb shell dumpsys jobscheduler | grep com.qariah.app` shows the job; iOS: the IPA `Info.plist` has the task identifier.
**Functional acceptance:** boot-gate-lite + adb-device-step (force the job: `adb shell cmd jobscheduler run -f com.qariah.app <id>`).
**Test cases:** STB-03 both, STB-05 agent, STB-06 agent, STB-07 both (queued for Tier 2); PERF-01 agent, PERF-02 agent, PERF-04 agent, PERF-07 agent (queued for Tier 2, release build); UPG-06 both, EDG-04 agent.
**Fork-discipline flags:** native dependency → Tier 2 owed; `entry.ts` (Qariah lines) and `app.config.ts` → ledger rows.

- [x] Task 15 — `68e42668` (expo-background-task + expo-task-manager; Info.plist `processing`/`fetch` + task id; pods), `32aac724` (`expoNotifier.ts`, `catalogTask.ts`, `backgroundTask.ts`, `entry.ts`, `qariahBoot.ts`), `4e7f91d7` (59 tests); full Jest 386 suites / 4,417 tests. Android emulator: job scheduled (~12 h), forced runs `first_check` → `nothing_new` → `version_unchanged`; iOS sim Debug launches, plist OK (BGTask not runnable on a simulator → test iPhone at Tier 2). Found the version-derive bug → fixed in `6496c0a3`. Review: M1, L1, L2 fixed in `0c4df23a` + `3bdc67f5` (live-catalog first snapshot via `services/liveCatalogSignal.ts`; no download without permission; register only when granted; no `fetch` mode; 4,442 tests); M2 (iOS BGTask may never run JS: RN starts only on a scene connect) → field evidence (`notification_background_run` event) + an overnight Tier-2 check on the test iPhone

### Task 16: Wire the five types, the tap routes, the analytics and the holdout

**Story:** S48.6 · **Files:** `services/notifications/*`, `components/QariahRootEffects.tsx` (one hook),
`services/analytics/events.ts`, create `components/notifications/NotificationSoftPrompt.tsx`, i18n rows + generated `qariah.json`
**Change:**
- `followed_recitation` / `new_recitation`: from the background task and from a foreground catalog refresh
  (`qariahAfterCatalogReady`); favorites come from `useFavoriteRecitersStore.getState().favoriteReciterIds`.
- `kahf_friday`: a weekly trigger (Friday 09:00 local), scheduled while the toggle is on.
- `continue_listening`: subscribe to the player store; on each play, cancel and schedule again for 3 days later.
- Taps: `addNotificationResponseReceivedListener` → `router.push` (`/reciter/<slug>/<surah>` for the recitation
  types, Browse by Surah 18 for Al-Kahf, a session restore for "continue", the Listen tab for `whats_new`).
- Holdout: PostHog flag `local_notifications_holdout`, read once and kept in MMKV; the super property `notif_holdout`.
- iOS soft prompt: a card after the first completed play (not on Android), "Allow" → `requestPermissionsAsync`;
  "Not now" sets `softPromptAnswered`.
- Analytics: `notification_permission_prompted`, `notification_permission_result`, `notification_scheduled`,
  `notification_opened` (property `type`).
**Acceptance (Tier 0):** tsc; jest (routing table, prompt rules, analytics calls); a debug launch on the emulator;
an emulator check of each type that can be forced (the job; the clock for Al-Kahf).
**Functional acceptance:** jest + adb-device-step.
**Test cases:** NTF-02–NTF-07, NTF-09 (new; agent parts run, queued for Tier 2 on the release build); LNK-02 agent; STB-07 both.
**Fork-discipline flags:** `QariahRootEffects.tsx` is Qariah's; analytics events → ledger update.

- [x] Task 16 — `e68be3a8` (text rows 340–360), `0e416f70` (holdout arm + Kahf sync), `a363a9af` (continue + switches), `b4c1c447` (whats_new background + foreground dismiss), `31f328a1` (tap routes), `c37c1b95` (iOS soft prompt), `e6245f7e` (analytics in `qariahEvents.ts`), `dddca5b7` (device fix + DEV helpers), `8761e268`; full Jest 398 suites / 4,606 tests; emulator: every type posts with the right text, taps route (cold start once), daily limit holds back and the next run sends, Arabic OK. End the experiment by rolling `notify` to 100% (turning the flag off keeps new users in the holdout). Upstream touch: one call in `ExpoAudioProvider.tsx` on track finish. Queued for Tier 2: iOS soft prompt, taps, Kahf, background whats_new; Android release NTF-02–07, clock checks, PERF-01. Review: no High; M1 (flag never loads → permanent holdout) decided: after 7 days with no variant → `notify`/`unenrolled_timeout`; M2 (continue notice lost at opt-in); L1–L7 incl. decision L7: the continue notice fires in 09:00–21:00 (before 9 → 09:00, from 21 → 20:00) → fixed in `8554e098`, `a1bc92f2`, `c3ea9867`, `6b5000ca` (`services/mushafRestoreSignal.ts`), `dee6e20b`, `8c790d97`, `0f50cdcc`; full Jest 400 suites / 4,642 tests; emulator OK

### Task 17: The Notifications settings page

**Story:** S48.7 · **Files:** create `app/(tabs)/(d.settings)/notifications.tsx`; `app/(tabs)/(d.settings)/_layout.tsx`
(a `Stack.Screen` after the Qariah-only comment); `app/(tabs)/(d.settings)/index.tsx` (a "Notifications" row in the
appData section, handled in `handleSettingPress`); i18n rows + generated `qariah.json`
**Change:** five toggles bound to the prefs store; when the system permission is off, a banner with "Open Settings"
(`Linking.openSettings()`), or the system dialog on iOS when the user was never asked. Hide the row and the page
for a holdout user. RTL layout in Arabic.
**Acceptance (Tier 0):** tsc; an RNTL test (toggles write the store; banner when the permission is off); a debug
launch on the emulator (English and Arabic).
**Functional acceptance:** RNTL + adb-device-step.
**Test cases:** SET-01 agent, SET-02 agent, SET-03 both, SET-04 owner, SET-05 both, SET-06 agent, SET-07 agent; NTF-01 both; I18N-08 agent.
**Fork-discipline flags:** upstream Settings files (already Qariah-changed) → ledger row.

- [x] Task 17 — `79a0b606` (page, row in APP & DATA after Language, `holdout.ts`, `permissionAction.ts`; 369 tests; emulator EN + AR, banner paths, persistence; NTF-01 agent part PASS, SET-01 agent PASS). For Task 16: switches must schedule/cancel; re-read the holdout on focus; the soft prompt checks the permission state; write the holdout arm. Review: no High/Medium; Lows fixed in `3a5ceac9` (Redirect + holdout re-read on focus; switches disabled until the prefs are read; row 339); 168 tests. Decision for Task 16 (2026-10-20): a user with analytics consent OFF is not in the experiment → arm `notify` (they get notifications, unmeasured); consent ON → the PostHog flag value, stored once; unknown → treated as holdout until known

### Task 18: The release content and the "new features" notification

**Story:** S48.8 · **Files:** `data/onboardingPages.ts` (Qariah `updateOnly` pages, `minVersion: '3.3.0'` draft),
`data/changelog.json` (a draft English entry at the top), create `config/qariahAnnouncement.ts`, i18n rows + generated
`qariah.json`, `services/notifications/announcement.ts` wiring, tests
**Change:** two or three update pages (widgets, Arabic, the new Listen rows and notifications) with text in the
`qariah` namespace. A changelog entry "3.3.0" (draft) with the same highlights. `qariahAnnouncement = {id:
'2026-10-sprint48'}` and `announcement.<id>.title/body` text. The foreground rule records the id; the background task
posts the `whats_new` notification; a tap opens the app (Listen tab).
**Acceptance (Tier 0):** tsc; jest: `filterPagesByVersion(getOnboardingPages(), '3.2.1')` returns the new pages for
a 3.3.0 app and none for a fresh install; each announcement id has English and Arabic text; the announcement rule.
On the emulator release build: install the previous build, install this one over it without a launch, force the
job: one notification.
**Functional acceptance:** jest + adb-device-step (queued for Tier 2 on the release build).
**Test cases:** NTF-06 (agent on Android, queued for Tier 2); UPG-01 both, UPG-04 both, UPG-06 both; SET-05 both; I18N-08 agent.
**Fork-discipline flags:** `data/onboardingPages.ts`, `data/changelog.json` (Qariah-owned content) → ledger rows.

- [x] Task 18 — `9d285bd7` (3 update pages in `data/qariahReleasePages.ts`, changelog 3.3.0 draft, announcement `2026-10-sprint48`, i18n rows 330–338) + `1e229871` (foreground record at the first `active` state, from `QariahRootEffects`); 419 tests. GATE 2 owner items: the Arabic rows 313–338 (rows 318, 335 medium confidence), the release version (draft 3.3.0), whether the changelog names notifications (the holdout sees the changelog). For Task 16: write the holdout arm early; remove a delivered `whats_new` notice on the first foreground start; cancel a pending one. Next CSV row: 340. Review: 2 Medium (the holdout text picked before the arm is known; a false "one each day" claim) → decision 2026-10-20: the pages and the changelog do not mention notifications (also keeps the control arm untold); Lows: "most of the app", no pages below the release version, release id sorts after the draft id → fixed in `7bca9799` (page 3 = the Newly Added row only; changelog without notifications; row 336 removed; 649 tests)

### Task 19: Draft upstream RFC-023 (local notifications)

**Story:** S48.5 · **Files:** create `planning/upstream-drafts/sprint-48/rfc-023-local-notifications.md`
**Change:** use the `qariah-rfc-author` skill. Describe the seam that Tasks 14–18 built: the type registry, the
scheduler and its daily limit, the "what is new" source provider (Qariah: the catalog `added_at`), the settings page,
the release announcement, and the optional `added_at` field. Nothing is posted.
**Acceptance (Tier 0):** the skill's leak check; no Qariah URL or bucket name in the draft.
**Functional acceptance:** docs.
**Test cases:** none.
**Fork-discipline flags:** upstream RFC draft; owner sign-off at GATE 2.

- [x] Task 19 — `f7e58933` (`planning/upstream-drafts/sprint-48/rfc-023-local-notifications.md`; leak check CLEAN; not posted). GATE 2 owner questions: propose the catalog `added_at` field or only `addedAt` on the source (RFC-013 rejected `surah_metadata` upstream); post after Task 16; accept the 3 generic-engine changes; the `fetch` background mode that `expo-task-manager` adds; the wireframe. Update the draft after Task 16 lands

### Task 20: The ops console stamps `added_at` and edits the Arabic fields (repository `qariah-ops-console`)

**Story:** S48.4 · **Files (other repository):** `functions/_lib/catalog.ts` (`mutateCatalog`), the upload
endpoints, `shared/` types, the reciter form in `src/`, tests
**Change:** in a worktree of `qariah-ops-console` off `origin/main` (the main checkout is 21 commits behind; do not
touch it), branch `s48/added-at-arabic`. Stamp `added_at` (the server date) on each new `surah_metadata` entry for a
single and a bulk upload; a replacement upload of the same key keeps its date. Add `name_arabic` and `bio_ar` to the
reciter form (`dir="rtl"` inputs) and to the schema (`.passthrough()` stays). Open a PR in that repository. Do not
deploy: the deploy waits for the owner's merge.
**Acceptance (Tier 0):** that repository's typecheck and tests.
**Functional acceptance:** its unit tests (stamp, keep on replace, Arabic fields round trip).
**Test cases:** none in the app catalog.
**Fork-discipline flags:** another repository; external write only at deploy (owner).

- [x] Task 20 — PR omar-zarka/qariah-ops-console#20 (5 commits, incl. `555df17` conditional audit append; 497 tests, typecheck, lint pass). Deploy waits for the owner, after the backfill version is live.

### Task 21: Create the PostHog holdout flag (controller)

**Story:** S48.6 · **Files:** none (PostHog)
**Change:** before the Task 16 device checks, create `local_notifications_holdout` with 15% of persons in the
"holdout" variant, in the production project. Record the flag id in the plan. Check that no flag of that key exists first.
**Acceptance:** a read of the flag shows 15%.
**Functional acceptance:** API read.
**Test cases:** NTF-07 agent.
**Fork-discipline flags:** external-state write (PostHog).

- [x] Task 21 — PostHog flag `local_notifications_holdout` id **976784** created 2026-10-20 (production project; variants `holdout` 15%, `notify` 85%, all persons); read back OK

---

**Notes for the close (TECH_DEBT rows to add):**
- The ops console does not enforce the app's Arabic catalog contract (`name_arabic` on every reciter, `bio_ar` when
  `bio_en` is set; `data/__tests__/catalog-contract.test.ts:108-131`). A reciter saved without them fails the
  contract test at the next bundled-catalog sync (review of qariah-ops-console#20).
- The reciter profile header: a long name runs under the share icon (kickoff baseline, Anwar Mansour).
- `npx tsc --noEmit` ran out of the default heap again on 2026-10-20 (S46 rule); the 8 GB setting is needed.
- qariah-ops-console: `updateManifest()` (`functions/_lib/versions.ts`) creates the manifest with
  `{etagDoesNotMatch: '*'}`; the docs do not say the object form treats `*` as "any object" (PR #20 audit follow-up
  used `new Headers({'If-None-Match': '*'})`). Check it against real R2.
- #302 stays PARTIAL: the script's REST PUT cannot carry a condition; the full fix is an S3 key scoped to
  `qariah-backups` (owner creates it).
