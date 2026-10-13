# Active Sprints — Live Manifest

Single source of truth for which Qariah-v2 sprint worktrees are currently in flight. **Every kickoff reads this file before scoping** to detect collisions; every close updates it.

This file exists because parallel sprints have historically collided on two distinct axes that need different handling:

- **Git-file footprint overlap** is recoverable — branch off the overlapping sprint's HEAD (the Sprint-18-off-Sprint-17 pattern). Conflicts surface inside a worktree, not at merge time.
- **External-state-write overlap** (R2 catalog mutations, ops-console writes, upstream PR queue, TestFlight bundle) is NOT git-mergeable — it's last-writer-wins on live state. The Sprint-19-main / Sprint-19-off-sprint R2-v11→v12 incident is the case study: live R2 was inconsistent for ~30 min because both branches wrote the catalog without first verifying main HEAD.

Branching strategy choices, in order of preference, are picked automatically by the kickoff skill based on the overlap type:

1. No overlap → branch off `qariah-main`.
2. Git-file footprint overlap only → branch off the overlapping sprint's HEAD; cherry-pick or rebase at close.
3. External-state-write overlap → pause kickoff and surface to the user; either sequence (wait for the other sprint to close + verify HEAD) or carve scope.

---

## Schema

Every active sprint declares the following at kickoff:

- **Status:** `Active` | `Closing` (PR open, awaiting merge) | `Closed` (merged + manifest still showing for cross-reference window)
- **Branch:** sprint branch name on `origin`.
- **Worktree:** absolute path on local disk.
- **Kickoff date.**
- **Story IDs.**
- **File footprint (claimed at kickoff):** paths the sprint expects to heavily touch. Best-effort, not exhaustive — the value is in catching the obvious overlaps (`config/featureFlags.ts`, `assets/data/catalog.json`, `services/dataService.ts`, hot component files, etc.).
- **External-state-write claims:** R2 prefixes, ops-console operations, upstream PR targets, TestFlight bundle variants. **This is the load-bearing field for collision avoidance** — git can resolve file conflicts, it cannot un-write R2.
- **Reserved counter ranges:** `DIVERGENCE_LEDGER` row #s, `TECH_DEBT` row #s, `DATA_VERSION` bumps the sprint plans to use. Reserving up-front avoids numbering races.
- **TestFlight beta:** build number + Delivery UUID once uploaded, or `pending` / `n/a`.

---

## Active

*(none)*

---

## Closing

> Reconstructed 2026-09-01 by the hygiene sweep. Sprints 41–43 each registered themselves only on
> their own branch, so `qariah-main` read `Closing: (none)` while four branches were in flight — the
> exact blind spot hard-rule #14 leans on this file to prevent. **Merge order: #264 and #274 MERGED 2026-09-09 and #280 MERGED 2026-10-05 (all moved to "Closed" below) → #583 (Sprint 45) → #284.** #284 is OPEN and CONFLICTING against `qariah-main` (checked 2026-10-13).

### Sprint 45 — Pre-Pass-B foundation
- **Status:** Closing (2026-10-13) — PR [#583](https://github.com/omar-zarka/qariah-v2/pull/583) OPEN; the owner merges it with a merge commit. Kickoff 2026-10-12, autonomous run through `qariah-sprint-run`.
- **Branch:** `sprint-45-qariah-pre-pass-b`, base `qariah-main @ 2cc50ea6` (with `367a18c1`, PR #582, merged in).
- **Worktree:** `.claude/worktrees/loving-chatelet-dbeb8c` under the main checkout.
- **Outcome:** all 14 tasks done. S45.1 (#507 + #471) · S45.2 Pass A (#226, merge `817bc20b`) · S45.3 player set (#227, #235, #218 part 5 via PR #425, #237) · S45.4 (#243) · S45.5 (#244) · S45.6 Phase 4 (#229–#232, #234, #246) · S45.7 upstream drafts (not posted) · S45.8 GATE 1 decisions (#245 DECIDED; #249 posted by a parallel session as Bayaan #362 / #363) · adopted PR #518. Detail: `planning/retro-sprint-45.md` + `planning/handoffs/handoff-sprint-45.md`.
- **File footprint:** the Pass A files, `app/_layout.tsx`, `services/AppInitializer.ts`, `services/analytics/*`, `services/auth/*`,
  `services/userState/*`, `services/player/*`, `services/audio/*`, `app/mushaf.tsx`, `services/mushaf/MushafPreloadService.ts`,
  `components/RecitersView.tsx`, `config/featureFlags.ts`, `config/branding.{js,d.ts}`, `package.json`, `package-lock.json`,
  `ios/Qariah/Qariah.entitlements`, `android/app/src/main/AndroidManifest.xml`, `scripts/lib/*`, `DIVERGENCE_LEDGER.md`, `TECH_DEBT.md`.
- **External-state-write claims:** TestFlight `com.qariah.app.beta` + Play internal track (one build each).
  No R2. No upstream post (the drafts wait for the owner). No production write.
- **Reserved counters (used):** TECH_DEBT #250–#257 (next id #258). DATA_VERSION stays 9. VERSION_CODE_OFFSET stays 359.
- **Tier-2 release boot gate:** TBD (controller fills after the run).
- **TestFlight beta:** 3.2.2 (TBD) · Delivery UUID TBD · Play internal vc TBD (controller fills after the run).

### ANR hotfix v2 port — PR #507 (2026-09-27)
- **ANR hotfix v2 (2026-09-27) — short owner-approved sprint.** Status: **Closing** (draft PRs). Hotfix-line branch `qariah/anr-hotfix-v2` (worktree `~/claude/qariah-v2-anr-hotfix-v2`, PR #506 → `hotfix/3.2.0-anr-splash`, stacked on #472); port branch `qariah/anr-hotfix-v2-main-port` (worktree `~/claude/qariah-v2-anr-hotfix-v2-main`, draft PR → `qariah-main`). **File footprint:** `modules/qariah-boot-splash/**`, `services/bootSplash/**` (new), `app/_layout.tsx`, `services/analytics/{events,AnalyticsService}.ts`, `config/featureFlags.ts` (comment), TECH_DEBT #223, DIVERGENCE_LEDGER. **External-state writes (done):** Play **internal** 3.2.1 (**2027**) from `b5b032f9`, `VERSION_CODE_OFFSET` **734** on the hotfix branch ONLY (2026-09-28T00:36Z, edit 14897805292048127324); PostHog flag `nonblocking_splash_v2` id **914347** created (a temporary copy flag 914348 was created and deleted for the shrink probe). ⚠️ The next auto-sprint Play internal upload from `qariah-main` (derive ≥ 2051) replaces 2027 on the internal track — owner decision. Flags 900922 / 914264 and every rollout percentage untouched. ⛔ **Port NOT done (hard-rule #5):** its Android + iOS release boot gates are OWED — not run on 2026-09-27 (disk 3.3 GB free after the Expo 56 Gradle deps grew `~/.gradle` 5 → 9.3 GB; the Android release build was stopped by an external `gradle --stop`, not by the watchdog). **2026-10-12:** Sprint 45 (S45.1) merged the port branch (PR #507) and PR #471; the owed boot gates run at the Sprint 45 close. **2026-10-13:** the port rides Sprint 45 PR [#583](https://github.com/omar-zarka/qariah-v2/pull/583) (Closing above). Close #507 and #471 when #583 merges.

### Sprint 43 — RFC-020 composable Search filters + mini-player a11y + signals triage
- **Status:** Closed 2026-07-20 — PR [#284](https://github.com/omar-zarka/qariah-v2/pull/284) **OPEN, CONFLICTING** (2026-10-04). Its base is now `qariah-main`; it was stacked on `sprint-42-qariah-launch-hardening` until #274 merged. Branch `sprint-43-qariah-search-filters` (`f4b383f9`). As of 2026-09-01: **125 ahead / 44 behind**.
- **Outcome:** RFC-020 composer + launcher chips + Search-tab disclosure; mini-player a11y (#179); signals triage; ops hardening (#174–#178). Detail: `planning/retro-sprint-43.md` + `planning/handoffs/handoff-sprint-43.md`.
- **External-state writes:** internal beta both platforms; upstream Bayaan PRs #315/#316/#317. No R2. DATA_VERSION 9.

---

## Not a sprint — in flight

### `qariah/one-player-alpha`
- **Status:** exploratory ALPHA, **never merges, zero external writes** (deliberate — avoids the S43 collision). Branch `qariah/one-player-alpha` (`2fb249c0`), last commit 2026-07-24; **113 ahead / 44 behind**.
- **Why it is listed here:** it is a live branch touching player internals, so a sprint claiming those paths should know it exists. Context: TECH_DEBT #166 + `memory/project_one_player_proposal.md`.

### `hotfix/3.2.0-anr-splash` — Android ANR hotfix 3.2.1 (vc2027)
- **Status (2026-10-04; ramp updated 2026-10-13):** the **Android production line**. vc2027 (3.2.1, commit `b5b032f9`) is in Play **production**, `inProgress` at **40% since 2026-10-11** (20% from 2026-09-28T03:05Z); Google's review approved it on 2026-10-04. vc1717 (3.2.0) is `completed` underneath and serves the other users. 100% needs the owner (`docs/operations/active-rollout.json` → `rampCheck`). Branch cut from the production commit `beb35bb3` (vc1717, Expo 55) — NOT from `release/3.2.0-pre-sdk56` HEAD. PRs #472 and #506 merged into this branch on 2026-09-28. Never merges forward: PR #507 and PR #471 carry the port to `qariah-main`; Sprint 45 merged both into PR #583 (boot gates at the Sprint 45 close). Android only.
- **What it carries:** the non-blocking boot splash v2 (TECH_DEBT #223) as a 50/50 A/B on boot-risk devices. PostHog flag `nonblocking_splash_v2` (id **914347**) is LIVE for `$app_build` = 2027. The older flag `nonblocking_splash` (900922) targets builds 1975, 1981, 1982, 2019 and 2026; never add 2027 or a production build to it. Earlier builds of this line: 1975 (Play internal, 2026-09-21, flag OFF).
- **External-state writes:** Play production (staged) + Play internal. **VERSION_CODE_OFFSET is 734 on that branch and 359 on `qariah-main`.** Its versionCodes must stay BELOW `qariah-main`'s next derive (3.2.2 (2086) on 2026-10-04), or `qariah-main`'s next internal upload is rejected by Play's global floor. Do not carry 734 onto `qariah-main`.
- **Auto-sprint:** the daily auto-sprint stays DISABLED until this soak ends (owner decision 2026-09-27); only the owner re-enables it.

### `release/3.2.0-pre-sdk56`
- **Status (2026-10-04):** **the iOS production line** — 3.2.1 (1718), built from `beb35bb3`, phased release COMPLETE (100%) since 2026-09-04. Android vc1717 (3.2.0) came from the same commit and is now the `completed` release under vc2027. The branch HEAD also carries the beta 1767 work. Cut from a pre-SDK-56 base, so it is on Expo `^55.0.4` while `qariah-main` is `^56.0.5`. VERSION_CODE_OFFSET is 441 on this branch.
- **External-state writes:** App Store **production** (and Play production for vc1717). Live state: `docs/operations/active-rollout.json`. **Any sprint planning a store write must reconcile against the production line for that store (this branch for iOS, `hotfix/3.2.0-anr-splash` for Android), not `qariah-main`.**

---

## Closed (last 30 days)

- **Docs — CLAUDE.md rotation + simplify analysis** · Status: **MERGED 2026-10-05** — PR [#280](https://github.com/omar-zarka/qariah-v2/pull/280) · Docs only, no app runtime (moved here at the Sprint 45 close; it had stayed under "Closing").
- **auto/2026-09-23** — daily auto-sprint (policy mode) · Status: **Closed 2026-09-23** (close commit `a88770e1`) · Branch `auto/2026-09-23` · Stories: adopt #456 (refs #455), #463, #466 (refs #458) · External-state-write claims: TestFlight `com.qariah.app.beta` + Play internal track (one build each), both on QF prelive · Tier 1 GREEN (tsc 0 · jest 444/444 · eslint 0 errors · prettier · branding · URL-leak) · `/code-review`: 3 findings, none High, all fixed in-sprint · `/security-review` not warranted · Tier 2 release boot-gate: **Android 5/5** (vc2013 via dumpsys, Pixel 3), **iOS 4/4** (Release, iPhone 16 Pro iOS 18.2) · Stage 2 (BrowserStack) skipped · TestFlight beta 3.2.2 (2013) · Delivery UUID 7e5622a9-64d2-42be-8d5e-b868d4c950f7 · Play internal vc2013 (Edit 08209263682014983324, independent re-read `status=completed`) · sprint PR [#468](https://github.com/omar-zarka/qariah-v2/pull/468) (merged 2026-09-23)
- **Sprint 42** — Launch-candidate hardening (mini-player close, spacing, selectors, triage reopen) · Status: **Closed 2026-07-14, MERGED 2026-09-09** — PR [#274](https://github.com/omar-zarka/qariah-v2/pull/274) (`c9993d2c`) · Branch `sprint-42-qariah-launch-hardening` · Outcome: #266 mini-player ✕ + three ghost-playback variants (monotonic `playOpId` guard); #270 spacing; #173 SurahCard scalar selectors; #172 build-aware Sentry reopen; carries the #276 Mushaf bookmark-highlight hotfix (beta 1657) · External-state writes: internal beta `3.1.8 (1651)` then `(1657)` both platforms — iOS `com.qariah.app.beta` Delivery UUID `73bc0b71-b3b2-46df-8496-aa84be2cfad4`, Android Play internal Edit `09942936936650296257`. No R2. DATA_VERSION 9 · Detail: `planning/retro-sprint-42.md` + `planning/handoffs/handoff-sprint-42.md`
- **Sprint 41** — SDK-56 launch-base consolidation + freeze-fix landing · Status: **Closed 2026-07-12, MERGED 2026-09-09** — PR [#264](https://github.com/omar-zarka/qariah-v2/pull/264) (`c4a55689`) · Branch `sprint-41-qariah-launch-consolidation` · Outcome: RFC-019 `timestampLocalProvider` adopted; PR #208 play-tap freeze fix re-applied; prettier 3.8.1 reflow (#167); AndroidManifest share-intent dedup (#169) · External-state writes: internal TestFlight + Play internal ONLY (Android vc1625 / iOS 1626). No R2. DATA_VERSION 9 · Detail: `planning/retro-sprint-41.md` + `planning/handoffs/handoff-sprint-41.md`
- **auto/2026-09-24** — daily auto-sprint (policy mode) · Status: **Closed 2026-09-24** · Branch `auto/2026-09-24` · Worktree `~/claude/qariah-v2-auto-2026-09-24` · Kickoff 2026-09-24 15:10 PDT · Stories: adopt #484 (refs #475); 0 pickups (digest `loopQueue` empty; all six `actionable` issues are `incident:cold-start-hang`, the held ANR/splash investigation) · File footprint: `components/mushaf/{constants.ts,main.tsx,__tests__/mushafLayout.test.ts}`, `DIVERGENCE_LEDGER.md`, `docs/operations/{triage-state.md,active-rollout.json}` · External-state-write claims: TestFlight `com.qariah.app.beta` + Play internal track (one build each) · VERSION_CODE_OFFSET unchanged · Tier 1 GREEN (tsc 0 · jest 449/449 · eslint baseline-identical · prettier · branding · URL-leak · portable-paths) · `/code-review` high: no findings (one candidate raised and withdrawn on verification) · `/security-review` not warranted · Tier 2 release boot-gate: **Android 5/5** (vc2025 via dumpsys, Pixel 3), **iOS 5/5** (Release arm64, iPhone 16 Pro iOS 18.2) · TestFlight beta 3.2.2 (2025) · Delivery UUID 728d00b4-f7a5-4c95-b5a7-0b337a4da1c1 · Play internal vc2025 (Edit 16475863642664554161, confirmed by an independent track read: `status=completed`) · **#475 itself is NOT covered by this gate** — it needs iOS 26 liquid glass; owner verification owed on an iOS 26 iPhone + iPad · sprint PR [#485](https://github.com/omar-zarka/qariah-v2/pull/485)
- **auto/2026-09-16** — daily auto-sprint (policy mode) · Status: **Closed 2026-09-16** (hard stop on Xcode 27.0 cleared after the owner replaced it with Xcode 26.6) · Branch `auto/2026-09-16` · Worktree `~/claude/qariah-v2-auto-2026-09-16` · Kickoff 2026-09-16 15:04 PDT · Stories: adopt #442 #423 (refs #421); 0 pickups · File footprint: `components/player/v2/MiniPlayer/index.tsx`, `scripts/lib/evidence-block.mjs`, `DIVERGENCE_LEDGER.md` · External-state-write claims: TestFlight `com.qariah.app.beta` + Play internal track (one build each) · VERSION_CODE_OFFSET unchanged · Tier 1 GREEN (tsc 0 · jest 410/410 · evidence-block 15/15 · branding · URL-leak) · `/code-review` medium: no findings · Tier 2 release boot-gate: **Android 5/5** (vc1973, Pixel 3), **iOS 4/4** (Xcode 26.6, iPhone 16 Pro iOS 18.2) · TestFlight beta 3.2.2 (1974) · Delivery UUID f2549e92-9166-4136-b80b-c1d7efa6a155 · Play internal vc1974 (Edit 18341446527680082151) · sprint PR [#445](https://github.com/omar-zarka/qariah-v2/pull/445)
- **auto/2026-09-10** — daily auto-sprint (policy mode) · Status: **Closed 2026-09-10** · Branch `auto/2026-09-10` · Worktree `~/claude/qariah-v2-auto-2026-09-10` · Kickoff 2026-09-10 15:04 PDT · Stories: adopt #399 #403 #404 #405 (refs #329 #394 #400/#401 #398); 0 pickups · File footprint: `app/_layout.tsx`, `services/diagnostics/*`, `services/storage/*`, `services/userState/v1Restore.ts`, `components/auth/V1RestoreModal.tsx`, `components/player/v2/{MiniPlayer,FloatingPlayer}/*`, `.maestro/*` · External-state-write claims: TestFlight `com.qariah.app.beta` + Play internal track (one build each) · VERSION_CODE_OFFSET unchanged at 359 · Tier 1 GREEN (tsc 0 · jest 362/362 + 2 · branding · URL-leak) · `/code-review`: 2 Medium (1 fixed `b10fbd9f`, 1 → TECH_DEBT #216) · `/security-review`: 0 High/Medium · Tier 2 release boot-gate: **iOS 4/4, Android 5/5** (Android on rerun; first run's `01-tabs` hit a host-disk-full SQLite init error) · #401 id-selector probe PASS on both platforms · TestFlight beta 3.2.2 (1922) · Delivery UUID c2b6ce00-1f91-471f-b08f-6d80a0ce7d3a · Play internal vc1922 · sprint PR [#406](https://github.com/omar-zarka/qariah-v2/pull/406)
- **auto/2026-09-08** — daily auto-sprint (policy mode) · Status: **Closed 2026-09-09** · Branch `auto/2026-09-08` · Worktree `~/claude/qariah-v2-auto-2026-09-08` · Kickoff 2026-09-08 15:04 PDT, completed 2026-09-09 (the 09-08 attempt hard-stopped on the publish guard, [#391](https://github.com/omar-zarka/qariah-v2/issues/391), since fixed on `qariah-main`) · Stories: adopt #331 #389 (refs #329 #388); 0 pickups (loop-actionable queue empty) · File footprint: `services/storage/*`, `services/player/store/*`, `store/*`, `hooks/useSettings.ts`, `services/userState/v1Restore.ts`, `components/auth/V1RestoreModal.tsx`, `services/analytics/events.ts`, `.maestro/*` · External-state-write claims: TestFlight `com.qariah.app.beta` + Play internal track (one build each) · VERSION_CODE_OFFSET unchanged at 359 · Tier 1 GREEN (tsc 0 · jest 310/310 · branding · URL-leak) · `/code-review` high: 1 Medium fixed `7545a9b3` · Tier 2 release boot-gate: **Android 5/5, iOS 4/4** (`04-mini-player-close` is android-only — [#401](https://github.com/omar-zarka/qariah-v2/issues/401)) · TestFlight beta 3.2.2 (1902) · Delivery UUID 5e36c065-db1f-41fd-b631-9cc64896acee · Play internal vc1901 · sprint PR [#390](https://github.com/omar-zarka/qariah-v2/pull/390)
- **auto/2026-09-07** — daily auto-sprint (policy mode, first supervised run) · Status: Closed 2026-09-07 · Branch `auto/2026-09-07` · Worktree `~/claude/qariah-v2-auto-2026-09-07` · Kickoff 2026-09-07 13:40 PDT · Stories: adopt #372 #371 #369 #368 #363 (refs #349 #364 #365 #351 #358) · File footprint: `components/mushaf/*`, `app/(tabs)/*`, `DIVERGENCE_LEDGER.md`, `docs/operations/triage-state.md` · External-state-write claims: TestFlight `com.qariah.app.beta` + Play internal track (one build each) · Reserved counters: **VERSION_CODE_OFFSET 255 → 359** (Play/TestFlight floor 1767 from the release branch; qariah-main derived 1663) · TestFlight beta: 3.2.2 (1769) · com.qariah.app.beta · Delivery UUID 07f2ae5e-7e1b-4b39-ac9c-24938ebf8070 · Play internal vc1769 · sprint PR #386

Older rows: `planning/active-sprints-archive.md`. Per-sprint detail always lives in
`planning/retro-sprint-N.md` + `planning/handoffs/handoff-sprint-N.md`.
