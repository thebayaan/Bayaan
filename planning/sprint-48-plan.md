# Sprint 48 plan — Listen tab: new recitations, and Phase 1 local notifications

- **Scoped:** 2026-10-19 (`qariah-sprint-run`, GATE 1 approved by the owner the same day). **Re-evaluated:**
  2026-10-20, after the Sprint 47 close-out ("Re-evaluation 2026-10-20" below).
- **Start:** 2026-10-20 (owner: "start the sprint"). The marker `.claude/.autonomous-run` is armed.
- **Branch:** `sprint-48-qariah-listen-notifications` (renamed from `claude/sprint-48-scoping-fabbf2`).
- **Base:** `qariah-main @ 2266d0f4`. The app could not merge it: the merge changes two sandbox-protected files
  (`.claude/routines/qariah-daily-triage.md`, `.claude/skills/qariah-triage-loop/SKILL.md`), and the owner must
  first confirm the pinned git origin (Help → Troubleshooting → Review Pinned Git Origins). Commit `2cd4243e` takes
  the other 38 changed files from `origin/qariah-main` as they are. The real merge follows when the origin is
  confirmed, at the latest before the sprint PR opens.
- **Worktree:** this session worktree, `.claude/worktrees/loving-chatelet-dbeb8c` (a session hook can block
  writes outside it, S45).
- **Derive on the start day:** 3.2.2 (3259), above the Play floor 3203.

**Status at close (2026-10-20): COMPLETE.** All stories S48.0–S48.9 landed (S48.4 as qariah-ops-console#20, which
the owner merges and deploys). Tier-2 release gate PASS on both platforms; betas 3.2.2 (3358) on TestFlight and Play
internal. Detail: `planning/retro-sprint-48.md`, `planning/handoffs/handoff-sprint-48.md`.

## Goal

The Listen tab shows the newest recitations, and Phase 1 local notifications bring users back. The sprint starts
from an up-to-date upstream base, and it fixes the Sprint 47 debt that the new work touches.

## GATE 1 decisions (owner, 2026-10-19)

1. **Scope:** S48.0–S48.9 below. The owner added two items: the Notifications settings page as its own story
   (S48.7), and a notification that announces the new features of a new build (S48.8).
2. **"Newly Added" window:** the recitations of the last 30 days. If there are fewer than 10, the row shows the
   newest 10, so it is never empty.
3. **Extra notification types:** both, the Friday Al-Kahf reminder and the "continue listening" nudge.
4. **Start:** scope only on 2026-10-19; the owner started the run on 2026-10-20.
5. **Defaults that the owner did not change:**
   - iOS asks for permission after the first completed play, and from the Notifications page.
   - Android 13+ uses the permission that the app already asks for at first launch.
   - Each type is ON after the user allows notifications.
   - The app sends a maximum of 1 notification each day, for all types together.
   - A holdout of 15% of users gets no notifications (a PostHog flag).

Earlier owner decisions (2026-10-18, `planning/listen-tab-notifications-proposal-2026-10-18.md`): remove
"Trending This Week"; Phase 1 = local notifications only, no push; a separate toggle for each type; upstream RFC
first; measure D1, D7 and D28 retention, the opt-in rate and the open rate; the delay of a background check is
acceptable.

## Re-evaluation 2026-10-20 (after the Sprint 47 close-out)

The Sprint 47 close-out merged PRs #642, #643, #644 and #650 after GATE 1. What changed for this plan:

- **Added (owner, 2026-10-20):** #314 (the Listen tab rows on the first launch of an Arabic iPhone, into S48.3)
  and #317 (the Jest temp-folder leak, into S48.9).
- **Corrected:** S48.8 said that the in-app "What's New" shows after an update. It does not: Qariah does not mount
  `components/modals/WhatsNewModal.tsx`, and `data/changelog.json` has no entry newer than 3.1.3
  (`DIVERGENCE_LEDGER.md`, "Sprint 47 Pass C: hidden upstream surfaces"). S48.8 now also writes the Qariah
  release content: `updateOnly` onboarding pages (the mounted `WhatsNewOnboarding` shows them on a minor
  upgrade) and a changelog entry. Without them, the notification has no content.
- **Done, so removed:** #313 (the Arabic release-build run, resolved 2026-10-20) and #306 (one header row,
  PR #643). The owner kept the "USA" catalog fix.
- **Housekeeping added to S48.9:** close #636 (it is for the superseded beta 2877; 3203 is 100% crash-free in 38
  sessions); #646 (`deeplink-dropped`, "user-impacting") is lab noise: 71 of its 72 events come from the lab
  Pixel 3. The S48.6 tap tests will make more of these events, so the triage bot must drop lab devices for it.
- **No change:** upstream is still 6 commits ahead (`5a813e23`). No new loop-drafted PR. No sprint is Active.
- **Not picked:** #315 (seen 1 time, Bucket B), #316 (upstream code), and the new Play ANRs #629–#635 and
  #647–#649 (the production-line builds, Expo 55; incident #187).
- **Not dropped:** each approved story stays. S48.4 (the ops console) is the one to drop if the sprint runs long:
  the S48.2 transform can run again after each upload.

**Owner decisions outside this sprint** (answered 2026-10-20: 3.3.0 is TBD; PR #284 is out of the bundle and closed; the auto-sprint stays off):
1. **The 3.3.0 production release.** The TECH_DEBT #186 hold condition fired: 3.2.x is at 100% on both stores
   (Android vc2027 since 2026-10-19). The next production release comes from `qariah-main` (Pass A, B and C, and
   this sprint). Decide when it ships.
2. **PR #284 (the RFC-020 Search filters).** #186 bundles it with that release. Pass C made its conflicts larger
   (upstream's search overhaul, #370). Recommendation: take it out of the 3.3.0 bundle, close it, and do RFC-020
   again later on upstream's new search.
3. **The daily auto-sprint.** It stays disabled until you turn it on again. Keep it off while Sprint 48 runs: the
   two would both write TestFlight and Play internal (hard-rule #14).

## Collision check (kickoff Step 0.5, 2026-10-19)

- `planning/ACTIVE_SPRINTS.md`: no sprint is `Active`. PR #284 (Sprint 43) is `Closing` and CONFLICTING. This
  sprint does not touch it.
- Other worktrees: `feat/qf-bff-base` (Bayaan #362), `fix/persist-hydration-guard` (Bayaan #380) and
  `rfc/022-local-backup` (Bayaan #363) are upstream-PR branches. The `qariah/signals-*` branches change only
  `scripts/` and `docs/operations/` (Phase 3 is paused). `qariah/one-player-alpha` never merges. The only shared
  path is `docs/operations/automation-inventory.md` (S48.1), and git can merge it. Branch off `qariah-main`.
- External state: no other sprint claims the R2 catalog, the ops console, TestFlight or Play internal.
- Run the check again on the start day. Parallel work can start before then.

## Stories

### S48.0 — Upstream absorption at `5a813e23` (closes #637)

- Merge `upstream/develop` (6 commits: Bayaan #347 lets the archive script refresh the distribution profiles;
  Bayaan #377 ignores `.codex/`). Use a merge commit, never a squash.
- Two conflicts: `.gitignore` (keep both sides) and `scripts/ios-archive.sh`. Qariah's script is a large
  divergence. Keep Qariah's script, and port the profile refresh only if it helps the Sprint 46 App ID failure.
- Issue #637 lists 66 files. That list came from the `qariah-main` tree before Pass C merged. On 2026-10-19,
  `git merge-tree --write-tree` shows only the two files above.
- **Acceptance:** tsc 0, the full Jest suite with `BAYAAN_OVERLAY_DB_DIR=bundled`, `scripts/check-branding.sh`,
  `scripts/check-url-leaks.sh --dry-run`. Close #637.

### S48.1 — Remove "Trending This Week" (proposal item 1; tester #534)

- `config/branding.js` → `homeRowConfig`: `{id: 'trending', enabled: false}`. This is a config seam, so it is not
  a new divergence.
- `.github/workflows/publish-trending.yml`: remove the `schedule:` trigger, and keep `workflow_dispatch`. Update
  `docs/operations/automation-inventory.md`.
- Update the curated-row test and the row order in QP-03 (`docs/operations/regression-test-plan.md`).
- **Acceptance:** the Listen tab shows no Trending row on both platforms. No scheduled run of the trending
  workflow is queued. Reply on #534: the owner chose to remove the row (2026-10-18).

### S48.2 — `added_at` on each recitation in the catalog (data; includes TECH_DEBT #302)

1. **Fix #302 first.** `scripts/catalog-r2-mutate.mjs` appends to the audit log with a read-modify-write and no
   condition. Add an ETag condition (`onlyIf`) and a retry. This story writes the live catalog, so the fix comes
   first.
2. **Schema:** add an optional `added_at` (ISO date) to each `surah_metadata` entry. Add it to the type and to
   `data/__tests__/catalog-contract.test.ts`. The field is optional and extra, so the production apps ignore it.
3. **Backfill transform** (`scripts/catalog-added-at.mjs`, next to `scripts/catalog-arabic-names.mjs`, run through
   `scripts/catalog-r2-mutate.mjs --transform`):
   - Walk the immutable R2 history `catalog/history/v{N}.json` from the oldest version to the newest.
   - Give each recitation (reciter id, rewayah id, surah, `range.from`, `range.to`; `surah_metadata` is
     `{surah, is_full, range?: {from, to}}`) the date of the first version that has it.
   - Give a recitation that is older than the history the `created_at` of its rewayah.
   - Never change an `added_at` that exists. Then the transform can run again with no risk (idempotent).
4. **Write:** first `--dry-run`, and record the count of stamped entries. Then do the hard-rule #14 HEAD check.
   Then do the live write (the next catalog version after v92, which the ops console wrote on 2026-10-20: four keys, with the audit log in `qariah-backups`).
5. **Bundled copy:** refresh `assets/data/catalog.json` from the new live version with `scripts/sync-bundled-catalog.mjs` (never the other way, TECH_DEBT #298), and
   set `DATA_VERSION` 10 → 11 in `services/dataService.ts`.
- **Acceptance:** each `surah_metadata` entry in the new live version and in the bundled catalog has an `added_at`. The contract
  test passes. The dry-run log and the write log are in `~/claude/.scratch/sprint-48/catalog/`.

### S48.3 — "Newly Added" lists recitations, newest first (proposal item 2; tester #533)

- Add `getNewlyAddedRecitations({windowDays: 30, minCount: 10})` to `data/reciterCollections.ts`. It returns
  `{reciter, rewayah, surah, range?, addedAt}` items, newest first. It takes the last 30 days. If that gives
  fewer than 10 items, it fills the list with the newest 10. Keep `getNewlyAddedReciters` (hard rule #2).
- The `newly-added` row renders recitation cards: the surah name, the reciter name and photo, and the range of a
  partial recitation. A tap plays the recitation the same way as the surah-filtered list
  (`BrowseReciters.handleRecitationPress`): the partial file plays from its start, and the player's ayah list
  starts at `range.from`. Add it as a new row id `newly-added-recitations` in `homeRowConfig` and turn the old
  `newly-added` row off (hard rule #2); run `upstream-first-refactor-check` first.
- Arabic: the card uses the Arabic reciter name and surah name in Arabic mode (`getReciterDisplayName`).
- **#314 (added 2026-10-20):** on the first launch after an install, on an iPhone in Arabic, the rewayah row and
  the Full Quran row start one card from the right edge, and "Browse by Country" is empty. The next launch is
  correct, and Android is correct. Find the list that sets its right-to-left start position before iOS knows its
  content size, and scroll it to its start after the first content-size change. Fix the country row in the same
  task. A debug build on a used install does not show it (Sprint 47 lesson).
- **Acceptance:** the row shows recitations, newest first, on both platforms, in English and in Arabic. A tap
  on a partial recitation plays that file, and the ayah list starts at `range.from`. The row is not empty.

### S48.4 — The ops console stamps `added_at` and edits the Arabic fields (TECH_DEBT #301)

- Repository `qariah-ops-console`. `mutateCatalog` stamps `added_at` (the server date) on each new
  `surah_metadata` entry, for a single upload and for a bulk upload. A replacement upload of the same recitation
  keeps its old `added_at`.
- The reciter form edits `name_arabic` and `bio_ar` (#301).
- Open a PR in that repository. Deploy it after the owner merges it.
- **Until it deploys:** run the S48.2 transform again after each upload. The transform is idempotent.
- **Acceptance:** a test upload on a staging copy gets `added_at`. A replacement keeps the date. The Arabic
  fields save and show again on reload.

### S48.5 — Draft of upstream RFC-023: local notifications

- Use the `qariah-rfc-author` skill. Write the draft in `planning/upstream-drafts/sprint-48/rfc-023-local-notifications.md`.
- The seam: a generic scheduler, a notification-type registry, a "what is new" source provider (Qariah:
  the catalog `added_at`; Bayaan: none, or its own), the settings page and the announcement of a new build.
- Nothing goes upstream. The owner reviews the draft at GATE 2.

### S48.6 — The local-notification engine

- New Qariah files in `services/notifications/` (no upstream file changes). The boot hook in `services/qariahBoot.ts`
  registers the background task.
- **Dependency:** `expo-background-task` (BGTaskScheduler on iOS, WorkManager on Android). Configure it through
  `app.config.ts` plugins (`UIBackgroundModes`, `BGTaskSchedulerPermittedIdentifiers`). Run `expo prebuild
  --no-clean`, and restore the comments that it strips (TECH_DEBT #291). Local notifications need no APNs key
  and no new App ID capability.
- **Types (one Android channel for each):**
  1. **A new recitation from a reciter you follow** ("follow" = a favorite reciter). For example: "New from
     Zaynab Talha: Surah Al-Kahf".
  2. **A new recitation** (any reciter). If the same recitation qualifies for type 1, the app sends only type 1.
     When more than 3 recitations are new, the app sends one summary ("5 new recitations").
  3. **The Friday Al-Kahf reminder:** each Friday at 09:00 local time. A tap opens the recitations of surah 18
     (Browse by Surah).
  4. **"Continue listening":** 3 days after the last play, near the time of day of that play. Each play moves it.
     A tap restores the last session.
  5. **New features in this build:** S48.8.
- **The catalog check:** the background task reads `catalog-version.json`. When the version changed, it fetches
  the catalog and compares the recitations with the last snapshot that it saw (MMKV). The first check after an
  install or an upgrade records the snapshot and announces nothing.
- **Limit:** 1 notification each day for all types together. Order: type 1, type 5, type 2, type 3, type 4.
- **Holdout:** PostHog flag `local_notifications_holdout` (15%). A holdout user gets no notification, no
  permission card and no Notifications page. The app reads the flag once, then keeps the value. A super property
  `notif_holdout` marks the arm.
- **Permission (iOS):** after the first completed play, a card asks "Get a notice when a reciter you follow
  adds a recitation", with "Allow" and "Not now". "Allow" shows the system dialog. "Not now" does not ask again
  automatically; the Notifications page can still ask.
- **Analytics:** `notification_permission_prompted`, `notification_permission_result`,
  `notification_scheduled`, `notification_opened` (each with `type`), plus the holdout super property.
- **A tap** opens the screen of its type (`qariah://reciter/<slug>/<surah>` for types 1 and 2).
- Text in the `qariah` namespace, English and Arabic (generate the Arabic from the review pack, never by hand).
- **Acceptance:** unit tests for the comparison, the first-check rule, the limit, the order and the holdout.
  On Android, a forced background run (`adb shell cmd jobscheduler run -f`) on a release build schedules the
  right notification. The cold start is not slower (PERF-01).

### S48.7 — The Notifications settings page

- New route `app/(tabs)/(d.settings)/notifications.tsx`, with its `Stack.Screen` entry (S14 rule). A new
  "Notifications" row in Settings (an upstream file that Qariah already changes; record it in the ledger).
- One toggle for each type: "New from reciters you follow", "New recitations", "Friday Al-Kahf reminder",
  "Continue listening", "New features".
- When the system permission is off: a banner and an "Open Settings" button (`Linking.openSettings()`). On iOS,
  when the user was never asked, the button asks.
- The toggles persist (a new persisted store, version 1).
- English and Arabic text; the right-to-left layout in Arabic.
- **Acceptance:** each toggle survives a force-quit. A toggle that is OFF stops its type. The banner shows
  when the permission is off, and the button opens the system settings.

### S48.8 — The "new features in this build" notification (owner request, GATE 1)

**The problem:** after a store update, the new binary does not run until something starts it. Today Qariah
shows nothing new even when the user opens the app: it does not mount `components/modals/WhatsNewModal.tsx`, and
`data/changelog.json` stops at 3.1.3. So S48.8 has two halves: the What's New content and its in-app display, and
the notification for the user who does not open the app.

**Design:**
- **The in-app half (corrected 2026-10-20 after the recon):** `app/_layout.tsx` mounts
  `components/modals/WhatsNewOnboarding` (not `WhatsNewModal`). On a minor or major upgrade it shows the
  onboarding pages whose `minVersion` is newer than the last seen version (`utils/versionUtils.ts`
  `hasVersionChanged`, `filterPagesByVersion`). Add Qariah `updateOnly` release pages to `data/onboardingPages.ts`
  with `minVersion` set to the release version (a draft "3.3.0"; the owner sets it at the release). Their text is in
  the `qariah` namespace, English and Arabic (new rows in `planning/pass-c/arabic-review/ui-strings.csv`, section
  P, then `scripts/i18n-qariah-from-review.mjs`). The internal betas keep 3.2.2, so the pages first show on the
  real upgrade.
- **The changelog entry:** a draft English entry at the top of `data/changelog.json` (Settings → What's New).
  Changelog entries are English only today (`components/changelog/ChangelogContent.tsx` renders raw strings);
  an Arabic changelog is a follow-up.
- **The announcement:** `config/qariahAnnouncement.ts` exports `{id}` or `null`. The text is in the `qariah`
  namespace at `announcement.<id>.title` and `announcement.<id>.body` (English and Arabic). A build announces
  only when it has an `id`. A unit test fails when an `id` has no English or no Arabic text.
- **Why an id and not the version:** the internal betas all have the version 3.2.2, so a version test cannot
  tell two betas apart. A new `id` in a build announces once.
- **The rule (each start of the new binary, in the foreground or in the background task):**
  1. A fresh install records the `id` and announces nothing. Only an upgrade announces.
  2. If the `id` is not the last announced `id` (MMKV):
     - In the foreground (the user opened the app): the app records the `id` and cancels a pending
       announcement. On a real upgrade, the update pages show by themselves. The user never gets both.
     - In the background task: if the "New features" toggle is ON, the permission is granted, the user is not
       in the holdout and the daily limit allows it, the app posts the notification now. Then it records the `id`.
  3. A tap opens the app. On a real upgrade, the update pages then show. (On a beta, the tap opens the Listen tab.)
- **Android:** WorkManager work continues after an app update, so the first background run of the new binary
  posts it. A Play update often installs at night, so the notice usually arrives the next morning. A
  `MY_PACKAGE_REPLACED` receiver could post it at once; that is native work, so record it as a follow-up.
- **iOS:** the system can drop a pending BGTask request at an update, and it gives few background runs to an app
  that the user does not open. Expect the notice on fewer iOS devices. The update pages cover each user who
  opens the app. Report the result for each platform.
- **Measurement:** `notification_scheduled` and `notification_opened` with `type: 'whats_new'` and the `id`,
  then the app open that follows.
- **Content:** the sprint ships draft update pages, a draft changelog entry and a draft announcement. The owner
  approves the English and the Arabic at GATE 2. The release version and the final text come with the
  next production release.
- **Later (not in this sprint):** a remote `announcements.json` in R2 (read by the same background check) could
  announce without a build. Record it as a follow-up.
- **Acceptance:** on the Android emulator release build, install the previous build, install the new build over
  it without a launch, then force the background run. One notification shows. A tap opens the app. A second
  run sends nothing. A fresh install sends nothing. If the app opens first, no notification follows. Jest
  covers the update-page filter for an upgrade from 3.2.x to the release version. Settings → What's New shows the
  new entry.

### S48.9 — Debt and housekeeping

- **#303:** `data/countryCollections.ts` imports `@/i18n/qariahCatalog`, so an import opens MMKV. Make the
  import lazy.
- **#307:** a render test for the `PlayerContent` wiring of the #295 queue insets.
- **#317 (added 2026-10-20):** `test-utils/mockExpoSqlite.ts` (upstream code) makes a new `$TMPDIR/expo-sqlite-*`
  folder at import and on each `resetDatabases()`, and never removes one. Each full Jest run leaves about 1 GB.
  Remove the previous folder after its handles close, and remove the last one in an `afterAll` or an `exit`
  handler. Record the change in the ledger and draft the upstream fix. This sprint runs the full suite many times,
  so do this task early.
- **#646:** make `scripts/sentry-triage.mjs` drop lab devices (`scripts/lib/lab-exclusion.mjs`) for
  `deeplink-dropped`, then close #646 as lab noise (71 of 72 events from the lab Pixel 3).
- **#636:** close it. It is for the superseded beta 2877; 3203 is 100% crash-free (38 sessions, 2026-10-20).
- **Doc drift (kickoff commit):** `HANDOFF.md` says PR #628 is open. `planning/ACTIVE_SPRINTS.md` says PR #638
  is open and vc2027 is at 80%. Both PRs merged on 2026-10-19, and vc2027 reached 100% the same day.
- **Labels:** #516 and #457 have `remediation-drafted`, but no PR is open for them. Find out why, and fix the label.

## Not in scope

- #300 (widget tap wait, upstream code), #305 (native strings, upstream candidate), #308 (owner
  decision), #309 (dead upstream code). #306 is fixed (PR #643).
- #315 (the Mushaf after a device-language change, seen 1 time, Bucket B) and #316 (the checkbox labels,
  upstream code).
- The new Play ANRs #629–#635 and #647–#649: the production-line builds (Expo 55), incident #187.
- #516 share links: they need files on qariah.org (`Qariah/qariah-landingpage`).
- Tester requests #531, #532, #535, #555, #557 (`needs-decision`).
- The crashes #585, #593, #594, #601: 1–2 users each, on the production-line builds, no in-app frame.
- PR #284 (Sprint 43, CONFLICTING). The owner decides about it ("Owner decisions outside this sprint").
- Server push (Phase 2), the daily ayah notification (the owner removed it on 2026-10-18).
- A marketing version bump. The internal betas stay 3.2.2. The next production version is an owner decision.

## Divergences planned (ledger section "2026-10-2x — Sprint 48")

- S48.0: `.gitignore` and `scripts/ios-archive.sh` resolutions.
- S48.3: the recitation variant of the `newly-added` row (`components/RecitersView.tsx` or the row config seam),
  and the new function in `data/reciterCollections.ts` (additive).
- S48.2: the optional `added_at` type line.
- S48.6–S48.8: new Qariah files only, except the Settings row (`app/(tabs)/(d.settings)/index.tsx`,
  `_layout.tsx`) and the `app.config.ts` plugin entries.
- S48.1: none (config seam).
- S48.8: the new entry in `data/changelog.json` (Qariah owns its 3.1+ entries) and the `updateOnly` release
  pages in `data/onboardingPages.ts` (Qariah already changes this file).
- S48.9: `test-utils/mockExpoSqlite.ts` (#317).

## Upstream PRs planned

- Nothing is posted. The drafts in `planning/upstream-drafts/sprint-48/`: RFC-023 (local notifications, with the
  `added_at` field and the recitation variant of "Newly Added" as parts of it), and the #317 fix to
  `test-utils/mockExpoSqlite.ts` (a chore PR).

## Loop-drafted PRs to adopt at close

- None. No `remediation-drafted` PR is open (2026-10-19). The Mac fix loop is disabled (CLAUDE.md, "Cloud
  routines").

## Reserved counters

- TECH_DEBT: **#318–#333** (the marker in `TECH_DEBT.md` on `qariah-main` says #318 on 2026-10-20).
- RFC number: **023** (RFC-022 is Bayaan #363).
- `DATA_VERSION`: 10 → **11** (S48.2).
- `VERSION_CODE_OFFSET`: unchanged at 359. On 2026-10-19 `qariah-main` derives 3.2.2 (3257), above the Play floor
  3203. Derive it again on the start day.

## External-state writes

- The live R2 catalog, the next version after v92 (`added_at`): four keys and the audit log, after the #302 fix, the dry-run and the
  hard-rule #14 HEAD check.
- The ops console deploy (Cloudflare Pages), after the owner merges the S48.4 PR.
- PostHog: create the flag `local_notifications_holdout` (15%).
- TestFlight `com.qariah.app.beta` and Play internal: one build each, at close. The Play internal track then
  moves off vc3203. TestFlight keeps 3203.
- No production write, no public beta, no upstream post.

## Boot-gate verification plan

- Start day: the baseline debug boot gate on both platforms (`qariah-boot-gate-verify`).
- Each task: Tier 0 (`docs/operations/verification-tiers.md`).
- Close: the Tier-2 release boot gate on both platforms, then the Stage-2 agent cases of the triggered areas,
  locally (BrowserStack has no minutes). Android: the Pixel 3 and the `qariah_pixel_7` emulator (API 34) for the
  background-run cases. iOS: the simulator for the flows, and the test iPhone 15 Pro (iOS 27) for a Release
  install, a launch and the permission dialog.
- Post-sprint Step 6.5: add the NTF area to the case catalog, and change FLG-01, SET-01 and QP-03.

## Test cases

Risk triggers that fire:
- **Upstream Bayaan absorption merge** (S48.0): the two hand-resolved files map to no area. FLG is added.
- **New native dependency** (`expo-background-task`, plugin entries, S48.6): STB and PERF, plus the new NTF area.
- **Persisted-data change** (the notification settings store, the snapshot and announcement MMKV keys, the
  `DATA_VERSION` bump): UPG, EDG-01, EDG-02.

Stage 1 (QP-00 to QP-12) always runs, so it is not listed.

| Story | Areas | Cases (who) |
|---|---|---|
| S48.0 | FLG (trigger) | FLG-01 (agent), FLG-02 (both) |
| S48.1 | LST, FLG | LST-02 (both), LST-03 (agent), LST-04 (agent), LST-05 (agent); FLG-01 (agent), FLG-02 (both) |
| S48.2 | LST, RCP, UPG | LST-02–05 as above; RCP-02 (agent), RCP-03 (both), RCP-04 (agent), RCP-05 (agent); UPG-01–UPG-07, EDG-01 (agent), EDG-02 (agent) |
| S48.3 | LST, I18N | LST-02–05 as above; I18N-01 (agent), I18N-02 (agent, also on a fresh install of the iOS release build for #314), I18N-05 (agent) |
| S48.4 | none (another repository) | its own tests in `qariah-ops-console` |
| S48.5 | none (docs) | — |
| S48.6 | NTF (new), STB, PERF, LNK, UPG | NTF-02–NTF-07, NTF-09 (below); STB-01 (owner), STB-02 (owner), STB-03 (both), STB-05 (agent), STB-06 (agent), STB-07 (both), STB-08 (owner); PERF-01 (agent), PERF-02 (agent), PERF-03 (owner), PERF-04 (agent), PERF-05 (both), PERF-07 (agent), PERF-08 (both); LNK-02 (agent); UPG-06 (both), EDG-04 (agent) |
| S48.7 | SET, NTF, I18N | SET-01 (agent), SET-02 (agent), SET-03 (both), SET-04 (owner), SET-05 (both), SET-06 (agent), SET-07 (agent); NTF-01 (below); I18N-08 (agent) |
| S48.8 | NTF, UPG, SET, I18N | NTF-06 (below); UPG-01 (both), UPG-04 (both), UPG-06 (both); SET-05 (both, What's New page); I18N-08 (agent) |
| S48.9 | LST | LST-03 (agent, #303); #307 and #317 change tests only; #646 changes a script only |

UPG-02 (both), UPG-03 (both), UPG-05 (owner) and UPG-07 (agent) also run (the persisted-data trigger adds every UPG case).

**New NTF cases** (written into the catalog at post-sprint Step 6.5; the ids are final then):
- **NTF-01** (P1, both): the Notifications page. Each toggle survives a force-quit. When the permission is off,
  the banner shows, and "Open Settings" opens the system settings.
- **NTF-02** (P0, agent on Android, owner on iOS): favorite a reciter, then make the catalog check see a new
  recitation of that reciter (a debug build with a fixture catalog; the logic has unit tests). One "New from …"
  notification shows. A tap plays the right range.
- **NTF-03** (P1, agent): the same with no favorite. One "New recitation" notification. With 4 or more new
  recitations, one summary. Never more than 1 a day.
- **NTF-04** (P1, agent on Android, owner on iOS): set the clock to Friday 08:59. At 09:00 the Al-Kahf reminder
  shows. A tap opens the surah 18 recitations.
- **NTF-05** (P2, agent): play, then move the clock forward 3 days. The "Continue listening" notice shows. A tap
  restores the session.
- **NTF-06** (P0, agent on Android, owner on iOS): the S48.8 upgrade path. Install the previous build, install
  the new build over it without a launch, force the background run: one notice, and a tap opens What's New. A
  fresh install: no notice. Open the app first: the What's New modal shows once, and no notice follows.
- **NTF-07** (P1, agent): with the holdout flag forced ON, there is no page, no permission card and nothing
  scheduled.
- **NTF-08** (P1, owner): iOS permission card after the first completed play. "Not now" does not ask again.
- **NTF-09** (P2, agent): each notification text in Arabic.

**Owner cases at GATE 2 (the list comes from post-sprint Step 6.6):** NTF-02, NTF-04, NTF-06 and NTF-08 on a
physical iPhone; the `both` and `owner` cases of LST, RCP, SET, STB, PERF, UPG and FLG above; the announcement
the What's New entry and the announcement, in English and in Arabic.
