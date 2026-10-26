# Handoff — Sprint 48 (Listen tab: new recitations, and Phase 1 local notifications)

## Status

**DONE — closed 2026-10-20; PR [#653](https://github.com/omar-zarka/qariah-v2/pull/653) MERGED 2026-10-20 (`6f3c620b`); qariah-ops-console#20 merged and deployed (`96bab7e`).**
All 21 tasks landed. Tier 1 is green, the whole-branch `/code-review` (high) findings are fixed, `/security-review`
found nothing, and the Tier-2 release gate passed on both platforms at `86cb24f8`, 3.2.2 (3356). The betas were built
from `caac03a9`, which has the same app code (only docs and Maestro flows changed after `86cb24f8`).

**What Omar must do:**
1. **Merge PR [#653](https://github.com/omar-zarka/qariah-v2/pull/653) with a merge commit** (never a squash). It
   closes #637.
2. **Merge and deploy [omar-zarka/qariah-ops-console#20](https://github.com/omar-zarka/qariah-ops-console/pull/20)**
   (`npm run deploy` from a clean `main`, as its README says). Catalog v93 is live, so the deploy can go now. Until
   it deploys, run the `added_at` transform again after each upload (TECH_DEBT #319).
3. **Test the betas** with the owner cases below (about 3 h, plus the STB-02 soak and two nights for NTF-10).
4. **Decide the GATE 2 items** in "Owner decisions" (NTF-06 for the first release, the Arabic text, the release
   version, the RFC-023 draft questions).
5. **Onboard the test iPhone 15 Pro and allow notifications on it** — done 2026-10-20. The read on 2026-10-21 found
   no iOS background run, and one night cannot show one (see "What did not land"). Run NTF-10 again on a TestFlight
   beta, with two nights before the next app launch (TECH_DEBT #324).

**Where:**
- Branch `sprint-48-qariah-listen-notifications`; PR [#653](https://github.com/omar-zarka/qariah-v2/pull/653).
- Plan `planning/sprint-48-plan.md`; tasks `planning/sprint-48-tasks.md`; retro `planning/retro-sprint-48.md`.
- Evidence: kickoff baseline `~/claude/.scratch/sprint-48/bootgate/`; Tier 1 `~/claude/.scratch/sprint-48/tier1/`;
  Tier 2 `~/claude/.scratch/sprint-48/tier2/results.md`; catalog write `~/claude/.scratch/sprint-48/catalog/`
  (`write.log`, `live-v93.json`, the dry runs); publish logs `~/claude/.scratch/sprint-48/publish/`.
- Divergences: `DIVERGENCE_LEDGER.md` → the sections "2026-10-20 — Sprint 48: …".
- Debt: `TECH_DEBT.md` → "Sprint 48 additions (2026-10-20)" (#318–#330).
- RFC draft (not posted): `planning/upstream-drafts/sprint-48/rfc-023-local-notifications.md`.

## Headline

The Listen tab's "Newly Added" row lists the newest recitations from the new catalog field `added_at` (live R2
catalog v93), and Phase 1 local notifications ship with five types, a Settings page, an iOS permission card and a
15% holdout; Trending This Week is off, and #314, #303, #307, #317 are fixed.

## What landed

PR [#653](https://github.com/omar-zarka/qariah-v2/pull/653). Per story, with commits: `planning/retro-sprint-48.md`
→ "What landed". Ops console: [qariah-ops-console#20](https://github.com/omar-zarka/qariah-ops-console/pull/20).

## What did not land

- **The ops console deploy** (owner, item 2 above).
- **#302 full fix:** the Cloudflare REST object PUT ignores `If-Match`/`If-None-Match` (probe 2026-10-20). The
  script now re-checks the ETag before the PUT; the full fix needs an S3 key for `qariah-backups`.
- **The iOS background run is not proven** (TECH_DEBT #324). The read of item 5 on 2026-10-21 found **no iOS
  background run**, and none was possible. `expo-task-manager` saved the task at 21:38:31 PDT on 2026-10-20 (the
  time of `Library/Preferences/com.qariah.app.plist`), so the earliest start was about 09:38 PDT on 2026-10-21. Each
  launch of the app submits the request again with the earliest start 12 h later (`expo-background-task`
  `BackgroundTaskScheduler.swift`, `earliestBeginDate`). The app opened in the foreground at 07:44:25 PDT on
  2026-10-21, which moved the earliest start to about 19:44 PDT. The MMKV keys were not read: MMKV keeps
  `qariah-notifications` at the root of the App Group container, and `devicectl` reads only `Library`, `Documents`
  and `tmp` there. The agent build sends no PostHog event. NTF-10 now asks for a TestFlight beta and two nights.
- **The RFC-023 draft is not updated for Task 16** and not posted (owner questions below).

## Owner decisions (GATE 2)

- **(a) NTF-06 for the first release — DECIDED 2026-10-20 (owner): accept.** The first notification release does not announce itself to a user who updates without opening the app; the update pages cover that user. The receiver option stays in TECH_DEBT #327 (Bucket C).
  Original question: The background task registers only after the app has opened once, so a
  user who updates from 3.2.1 (or any build before Sprint 48) and does not open the app gets no "New in this update"
  notice. From the next build on it works (Tier 2 proved it). My recommendation: accept; the update pages show at
  the next open. Option: an Android `MY_PACKAGE_REPLACED` receiver that posts at once after an update (native work,
  TECH_DEBT #327).
- **(b) The Arabic text.** Review rows 313–360 of `planning/pass-c/arabic-review/ui-strings.csv` (the new card
  labels, the Notifications page, the release pages, the notifications). Medium confidence: rows 318, 335, 344, 350.
  Corrections go into the CSV; an agent then runs `node scripts/i18n-qariah-from-review.mjs`.
- **(c) The release version.** `QARIAH_RELEASE_PAGES_VERSION` (`data/qariahReleasePages.ts`) and the changelog
  entry say `3.3.0` (draft). Set the real version at the release; the announcement id
  (`config/qariahAnnouncement.ts`, `2026-10-sprint48`) must sort after every beta id.
- **(d) RFC-023 questions** (in the draft's "Points for the owner"): propose the catalog `added_at` field upstream or
  only `addedAt` on the source; post after the draft is updated for Task 16; the three generic-engine changes; the
  `fetch` background mode that `expo-task-manager` adds for any adopter; the wireframe.
- **(e) The experiment.** The PostHog flag `local_notifications_holdout` (id 976784) is live: 15% `holdout`, 85%
  `notify`. End it by rolling `notify` to 100% (turning the flag off keeps new users without notices for 7 days;
  TECH_DEBT #329). Measure D1, D7, D28 by the super property `notif_holdout`.
- **Still open from Sprint 47:** #308 (the native-speaker review), and the older Sprint 45/46 items.

## Deferred to Sprint 49

1. **Owner-dependent:** the ops console deploy (#319, #301); #302 S3 key; #324 iOS background measurement; the
   RFC-023 decisions; the NTF-06 option (#327).
2. **Bucket A (an agent can do it):** #318 (console validates the Arabic fields), #320 (long reciter name under the
   share icon), #321 (tsc heap: a `typecheck` script with 8 GB), #322 (console manifest create condition), #323
   (Arabic country order differs by platform), #326 (`fieldProblems` cannot see inside `rewayat`), #330 (Android
   force-stop deletes the pending "continue listening" notice). PERF-01 is +6.9% on the Pixel (3260 → 3356), inside
   the 10% bar; the new cold-path code (`entry.ts` `defineTask`, `expo-task-manager`) is the likely cause — measure
   and trim if a later build adds more.
3. **Bucket B/C:** #325 (changelog in Arabic), #327 (update-receiver, remote announcements), #328 (the daily limit
   does not cover the OS-scheduled types), #329 (experiment end), #315, #316, #300, #305, #309.
4. **Carried:** the owner request's later phases (server push = Phase 2, only if Phase 1 moves retention), #516
   share links, the tester requests #531, #532, #535, #555, #557, #233 (retire the release branch after a
   `qariah-main` production release).
5. **Upstream candidates (nothing posted):** RFC-023; the #317 mock fix (`planning/upstream-drafts/sprint-48/
   mock-expo-sqlite-cleanup.md`); the `generate-version.js` prerelease-tag fix; the RTL row start (#314); the
   Sprint 45–47 candidates.

## New standing rules

Folded into CLAUDE.md "Standing rules" (Sprint 48): upstream tags and the version derive; Metro without `CI=1`; the
R2 REST PUT ignores conditions; a semantic diff before a `rewayat` transform write; a new background task runs only
after the first launch.

## Review results

- Per task: 21 tasks, each with a spec check and a code-quality review; defects found and fixed in 9 tasks.
- `/code-review` (high), whole branch: 4 findings; 3 fixed in `d3841d99`; 1 → TECH_DEBT #319.
- `/security-review`: no findings at confidence 8 or more.

## Boot-gate result

Kickoff baseline (debug, `e6dd18cc`): PASS on both platforms. Tier 2 (release, `86cb24f8`, 3.2.2 (3356)):
`Overall: PASS`. Android: Pixel 3 upgrade 3260 → 3356 kept its data, #114 rows render, 0 underruns, 0 FATAL;
emulator smoke 4/4. iOS: simulator smoke 4/4; test iPhone Release alive, 0 crash logs. Regression 9/9 on both
platforms (Android after one rerun of a flow timing fault). Step 6.5 flows `listen/newly-added` and
`settings/notifications`: PASS on both. BrowserStack: not run (no minutes). Case results:
`planning/retro-sprint-48.md` → "Verification" and `~/claude/.scratch/sprint-48/tier2/results.md`.

## Owner test cases

Owner test cases for 3.2.2 (3358): QP-00 to QP-12 (iPhone: skip QP-00 and QP-02), UPG-02, UPG-03, UPG-04, UPG-06,
FLG-02 (iOS), LST-02, RCP-03, LNK-01, SET-03, SET-04, SET-05, I18N-07, NTF-01 (iOS banner), NTF-02 (iOS), NTF-04
(iOS), NTF-06 (iOS), NTF-08, STB-01, STB-03, STB-07, STB-08, PERF-03, PERF-05, PERF-08 — about 3 h, plus the STB-02
soak (2 h) and two nights for NTF-10. First: NTF-08 (the iOS card after the first completed play), NTF-01 and NTF-04
on the iPhone, LST-02 (the Newly Added row). Run on the RC: UPG-01, UPG-05.

## Builds

- **iOS:** TestFlight `com.qariah.app.beta` 3.2.2 (3358), Delivery UUID `23d3179f-a561-4632-9000-2124a895244b`,
  QF prelive, built from `caac03a9` (archive `~/Library/Developer/Xcode/Archives/2026-10-20/Qariah-beta-3.2.2-3358.xcarchive`).
- **Android:** Play internal versionCode 3358, Edit `18324646389543871430` committed, no "NOT in review" warning, QF prelive, built from `caac03a9`. AAB `~/qariah-releases/qariah-3.2.2-3358-caac03a9.aab` (APK beside it). The Play global versionCode floor is now 3358, so a future `hotfix/3.2.0-anr-splash` build must derive above 3358.

## Follow-up 2026-10-20 (night): the notification card and the row order

The owner asked for three changes after the close (PR [#656](https://github.com/omar-zarka/qariah-v2/pull/656)):

1. The notification card names every type. It now shows "Notifications from Qariah", the five type titles and
   "You choose which ones you get in Settings." The iOS buttons stay "Allow" and "Not now".
2. Android gets the card too. Android 13+ asks for the permission at the first launch, so the Android card asks for
   nothing. "Choose notifications" opens Settings → Notifications (it closes the full player first), and "OK" closes
   the card. It shows only while the notifications are on, not for the holdout, and one time only. New case NTF-11;
   flow `.maestro/flows/regression/settings/notification-card.yaml`.
3. "Newly Added" is the second Listen row, after Continue Listening, and its title is "Newly Added Recitations".

Arabic: review CSV rows 361–364 (new), 359 (removed) and 335 (changed). Rows 335, 361 and 364 are medium confidence:
the owner reviews them with GATE 2 item (b). Owner test cases for 3358 and for the next build: the doc
"Qariah 3.2.2 beta — owner test cases" (https://claude.ai/artifact/4ksayUFnped59jhLva9hGS).

Verification: Tier 1 green (tsc 0; Jest 400 suites, 4,660 tests; branding, i18n check and URL leaks pass). A
`feature-dev:code-reviewer` review found no High or Medium issue; its two small notes are fixed in `e42e6d1b`.
Release builds: Android emulator smoke 4/4, `settings/notifications` PASS, `listen/newly-added` PASS on a rerun (the
first run was a 10 s timing fault: the full player was open in the failure screenshot), `settings/notification-card`
PASS (Android: the card, "Choose notifications" opens the page above a closed full player). iOS simulator (18.2)
smoke 4/4, `listen/newly-added` PASS, `settings/notification-card` PASS (the card, "Not now"). Not run: the Arabic card
on a device. Evidence: `~/claude/.scratch/notif-card/`.

Betas 3.2.2 (3369), built from `e42e6d1b`, QF prelive:
- TestFlight `com.qariah.app.beta`, Delivery UUID `400f9646-74f1-473b-b052-ffb8cd53919a`
  (archive `~/Library/Developer/Xcode/Archives/2026-10-20/Qariah-beta-3.2.2-3369.xcarchive`).
- Play internal versionCode 3369, Edit `03878311983273008476` committed, no "NOT in review" warning. AAB
  `~/qariah-releases/qariah-3.2.2-3369-e42e6d1b.aab` (APK beside it). The Play global versionCode floor is now 3369.

Public beta (owner decision 2026-10-21): 3.2.2 (3371), built from `qariah-main` `58993c58` with
`scripts/ios-archive.sh --upload --public-beta` (bundle id `com.qariah.app`, the "PUBLIC BETA" icon, home-screen name
"Qariah PB", QF production). Delivery UUID `b900c573-d4d1-4819-a5f0-789d6bf741bc`; archive
`~/Library/Developer/Xcode/Archives/2026-10-21/Qariah-public-beta-3.2.2-3371.xcarchive`.
- TestFlight group "Public Beta" (external, public link, 33 testers; before this it served 3.2.0 (1705)): build added,
  Beta App Review submitted 2026-10-21 about 08:00 PDT (`WAITING_FOR_REVIEW`). TestFlight notifies the testers when
  Apple approves it. "What to Test" names the notifications, the Newly Added Recitations row, Arabic and the widgets.
- The internal group "Qariah v2 Pre-prod" (9 testers) gets each build by itself (the API refused a manual add with
  "Cannot add internal group to a build"); the build is `READY_FOR_BETA_TESTING` there.
- Not met: the written public-beta gate (`docs/operations/regression-test-plan.md` 3c: a 3-day internal soak, the
  phone upgrade cases UPG-01 to UPG-05 on iOS). The owner chose to ship it to the public beta now.
- The PostHog flag `playback_health` (id 883663) is on for builds 1941 and above, so the public beta testers send the
  playback-health events. That is about 40 people; lower the flag before a production release from `qariah-main`.
- The worktree had no `ios/ExportOptions.plist` (gitignored; the production and public-beta export options). It was
  copied from the main checkout. `scripts/bootstrap-worktree.sh` copies only the beta file.

## External writes

- Live R2 catalog v92 → v93 (2026-10-20 16:22 UTC): the `added_at` backfill (four keys and the audit line).
- PostHog flag `local_notifications_holdout` id 976784 (created 2026-10-20).
- A throwaway probe key in `qariah-backups` (created and deleted, 2026-10-20).
- Issues: #284 (PR) closed unmerged (owner decision); #646 and #636 closed; a comment on #637.
- TestFlight and Play internal: the builds above.
