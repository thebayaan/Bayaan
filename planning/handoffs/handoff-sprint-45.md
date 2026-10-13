# Handoff — Sprint 45 (Pre-Pass-B foundation)

**Closed 2026-10-13.** Branch `sprint-45-qariah-pre-pass-b` (worktree
`.claude/worktrees/loving-chatelet-dbeb8c` under the main checkout), base `qariah-main @ 2cc50ea6`, with
`367a18c1` (PR #582) merged in. Sprint PR [#583](https://github.com/omar-zarka/qariah-v2/pull/583) is open.
Companion docs: `planning/retro-sprint-45.md`, `planning/sprint-45-plan.md`, `planning/sprint-45-tasks.md`.

## Status

1. **Status:** PARTIAL. All 14 tasks and the whole-branch review fixes are on the branch. The Tier-2 release
   boot gate and the internal betas are TBD (controller fills after the run).
2. **What Omar must do** (GATE 2):
   - Merge PR [#583](https://github.com/omar-zarka/qariah-v2/pull/583) with a merge commit (never squash),
     after the Tier-2 result below says PASS.
   - Decide the four items in "Owner decisions" below: (i), (j), (g) and (c).
   - Read the upstream drafts in `planning/upstream-drafts/sprint-45/` and say which to post. Decide the order
     of drafts A and B (merge order, or a stacked branch).
   - Get qariah.org to serve `/.well-known/apple-app-site-association` and `/.well-known/assetlinks.json`
     (site repo `Qariah/qariah-landingpage`; issue [#516](https://github.com/omar-zarka/qariah-v2/issues/516)).
     An agent can write the two files; reply "go".
3. **Where each thing is:**
   - Sprint PR: [#583](https://github.com/omar-zarka/qariah-v2/pull/583), branch `sprint-45-qariah-pre-pass-b`.
   - Upstream drafts: `planning/upstream-drafts/sprint-45/` and the local branches
     `upstream-draft/s45-237`, `upstream-draft/s45-235`, `upstream-draft/s45-218` (not pushed).
   - Kickoff boot-gate evidence: `~/claude/.scratch/sprint-45-kickoff-bootgate/`.
   - Tier-2 evidence and beta numbers: TBD (controller fills after the run).

## Headline

Sprint 45 landed every change that Pass B (TECH_DEBT #240) waits for. Pass B and Pass C (#242) were out of scope
by the GATE 1 decision. Nothing went upstream from this run: every Bayaan post is a draft for the owner.

## What landed

- **ANR v2 port (hard-rule #16):** PR #507 (`cde7a184`) and PR #471 (`d4b1b381`). `modules/qariah-boot-splash/`
  is byte-identical to `hotfix/3.2.0-anr-splash`. `services/bootSplash/index.ts` differs in one import since
  T7 (`qariahAnalytics` in place of `analyticsService`).
- **Pass A (#226):** merge commit `817bc20b` of upstream `8504298b`; 34 files conflicted. RFC-018 is on
  upstream's provider seam; the v17 migration keeps a saved reflections opt-in.
- **Player:** #227 ✕ removed (`55405337`); #235 Clear cache pauses first (`0daa40d1`); #218 part 5, PR #425
  (`70cf5383`); #237 `removeFromQueue` (`ef9c53ff`); `pauseForEmptyQueue()` and the lock-screen clear
  (`8c13a7a2`, `4a2f2a9d`).
- **#243 hot-file extraction:** Qariah lines in the hot upstream files about 2,410 → about 1,028;
  `services/analytics/events.ts` is byte-identical to upstream.
- **#244 QF sign-in:** H1, M1, M2, H3, M4, and notes paging with `limit` + `cursor`. New
  `services/userState/accountCleanup.ts` and `services/userState/accountKeys.ts`.
- **Phase 4:** #229 (already fixed by `fef54bf0`), #230 (7 of 8 flags removed), #231, #232, #234, #246.
- **Adopted loop draft PR [#518](https://github.com/omar-zarka/qariah-v2/pull/518)** (`c1c4e592`, refs #516).
- **Whole-branch review fixes** (merge `d559a228`): `e68eeec7`, `f2ebfc6a`, `3885b659`, `c8282180`.
- **Size:** 50 Qariah commits and 14 merge commits on top of `qariah-main`. `git diff 367a18c1..HEAD`: 535
  files, +255,657 / −96,842 lines (most of it is the upstream content from Pass A).

## What did not land

- **Pass B (#240) and Pass C (#242):** out of scope by the GATE 1 decision.
- **#233 (retire `release/3.2.0-pre-sdk56`):** the trigger has not fired. No `qariah-main` build is in
  production on either store.
- **Upstream posts:** drafts only, by the GATE 1 decision.
- **3 of the 7 whole-branch review findings:** recorded as TECH_DEBT #250, #251 and #252.

## Owner decisions (GATE 2)

- **(i) Pass A visible changes.** The policy took upstream's RFC-018 components. The owner checks these on the
  beta:
  - The reflections toggle moved in the Mushaf settings, and it lost the "Learn more about QuranReflect" link.
  - The reflections popup has no Arabic verse and no "View all" footer.
  - The inline card sits under the Arabic line.
  - The bookmark tint is upstream's teal (it was yellow).
- **(j) Sign-out dialog copy.** It does not say that synced notes leave the device when a different account
  signs in (M4 cleanup). The owner writes the copy, or says "keep".
- **(g) H3 trade-off (TECH_DEBT #256).** An edit of a pulled reflection makes a new post, so its likes and
  comments go with it. QF has `PATCH /v1/posts/{id}` (`postsControllerEdit`) with a body that the docs do not
  give. Decide: accept, or let an agent probe the endpoint.
- **(c) Upstream workflow `.github/workflows/native-build.yml` (TECH_DEBT #252).** Pass A brought it in. It runs
  `Gradle assembleDebug` on Java 17 on every Qariah PR that touches `package.json`, `android/`, `plugins/` or
  `patches/`. Its first run on PR #583 was in progress on 2026-10-13. Decide: keep it, guard it to the upstream
  repository, or disable it.

## Deferred to Sprint 46

1. **Pass B (TECH_DEBT #240)** — merge exactly `fca03eed` (CarPlay, Android Auto, widgets, RFC-021 seams). Plan:
   `planning/upstream-absorption-carplay-widgets-plan.md` §6. PR #583 must merge first. Owner items first
   (plan §4):
   - O1: the Apple CarPlay audio entitlement (requested 2026-10-12). Until Apple grants it, set
     `carPlayAudioEntitlement: false`.
   - O2: Siri on the App ID: enable it, or set `siri: false`.
   - O3: App IDs `com.qariah.app.widget` and `com.qariah.app.beta.widget` with the App Group
     `group.com.qariah.app`.
   - O4: no Android Auto Play Console opt-in during Pass B.
   - O5: which widgets Qariah ships (`config/nativeWidgets.config.js`).
   - O6: the Qariah mark as a single-colour vector.
   - The #243 item that moves to #240: hook the Qariah `prepare()` extras onto upstream's
     `services/appBoot.ts`.
   - TECH_DEBT #253: replace the skipped `AppInitializer` characterization test with a Qariah one.
2. **Pass C (TECH_DEBT #242)** — Expo SDK 57 + Arabic UI, after Pass B and its beta. Owner decision 2026-10-13:
   ship the Arabic UI (plan §6b).
3. **#233** — carry. Retire `release/3.2.0-pre-sdk56` only after a `qariah-main` build is in production on both
   stores.
4. **Upstream drafts (owner first)** — `planning/upstream-drafts/sprint-45/`:
   - Draft A `237-remove-from-queue.md`, draft B `235-clear-cache.md`, draft C `218-early-play.md`, and
     `315-reply.md`.
   - Draft B depends on draft A. Without A, B clears the lock screen while the audio plays.
   - Rename each branch to a `fix/` name before the push (upstream `CONTRIBUTING.md`).
   - Draft C does not have the `loadTrackAtIndex` part of the review fix `3885b659`. Add it before the post.
   - TECH_DEBT #218, #235, #238 and #257 track these posts.
5. **#516 share links** — qariah.org must serve the two `.well-known` files. The beta App ID
   `com.qariah.app.beta` needs the Associated Domains capability (`-allowProvisioningUpdates` can add it at the
   archive).
6. **New TECH_DEBT rows:** #250 (Bucket A), #251 (C, with #245), #252 (B, owner), #253 (B, at Pass B), #254 (A),
   #255 (B, device check), #256 (B, owner), #257 (B, upstream).
7. **Still open from earlier sprints:** #245 waits for upstream `feature/qf-integration`; #247 (Bucket B);
   #248 (hydration-guard draft and the RFC-007 questions wait for the owner); #249 (answer reviews on Bayaan
   [#362](https://github.com/thebayaan/Bayaan/pull/362) and [#363](https://github.com/thebayaan/Bayaan/pull/363)).

## New standing rules

Folded into `CLAUDE.md` "Standing rules" (Process; QF; Verification):

1. Parallel implementers use the Agent tool's `isolation: worktree`, not a hand-made `git worktree add` path.
2. Check a third-party API parameter contract against the vendor's own client code for that endpoint.
3. After each integration merge, run tsc and the full Jest suite, and read each seam that the newer base moved.
4. After a rate-limit stop, check each agent's worktree, then resume it with SendMessage.
5. Run Jest with `BAYAAN_OVERLAY_DB_DIR=bundled` to match CI.
6. Local `tsc` needs `NODE_OPTIONS=--max-old-space-size=8192` while `ios/Pods` exists (TECH_DEBT #254).

## Boot-gate result

- **Kickoff baseline (debug), 2026-10-12: PASS.** iOS 18.2 simulator: 4/4 Maestro smoke. Android emulator
  `qariah_pixel_7`: 5/5 plus the #114 reciter-profile check. iOS 26.5 `01-tabs` fails (known, TECH_DEBT
  #219). It covered `8fe2e440`, `90aac5d9` and `fef54bf0` in debug.
- **Environment notes:** `com.qariah.app.alpha` also claims `exp+qariah://` on the emulator, so start the app
  with `am start -p com.qariah.app`. The new simulator `iPhone 16 Pro (iOS 18.2) boot-gate` stays.
- **Tier-2 release boot gate, both platforms:** TBD (controller fills after the run). The device steps to run
  are in `planning/retro-sprint-45.md` "Regression suite".

## TestFlight build

- **Version 3.2.2, build:** TBD (controller fills after the run). The build number derives from the commit
  count plus `VERSION_CODE_OFFSET` 359 (`node scripts/generate-version.js`).
- **iOS:** `com.qariah.app.beta` TestFlight — build TBD, Delivery UUID TBD.
- **Android:** Play internal track — versionCode TBD, Edit ID TBD.
- No R2 write. `DATA_VERSION` stays 9. `VERSION_CODE_OFFSET` stays 359.
