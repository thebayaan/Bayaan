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

### Sprint 42 — Launch-candidate hardening + reliability + upstream maintenance
- **Status:** **Closed 2026-07-14** (autonomous via `qariah-sprint-run`; GATE-1: combined focus [launch hardening + reliability + upstream maintenance] + stack on PR #264; GATE-2 = owner review of the close summary). Branch `sprint-42-qariah-launch-hardening`, worktree `/Users/omarzarka/claude/qariah-v2-sprint-42`, base **`sprint-41-qariah-launch-consolidation @ cf1d9e46`** (= PR [#264](https://github.com/omar-zarka/qariah-v2/pull/264) head — Sprint 42 STACKS on the unmerged #264). Shipped-build SHA `8a85e5f0`. Detail: `planning/sprint-42-plan.md` + `planning/retro-sprint-42.md` + `planning/handoffs/handoff-sprint-42.md`.
- **Story IDs:** S42.1 (player top play/pause fixes — #268/#269a, verify-on-current) · S42.2 (close/dismiss mini-player — #266) · S42.3 (TECH_DEBT #173 SurahCard scalar selectors) · S42.4 (TECH_DEBT #172 build-aware Sentry reopen) · S42.5 (backlog triage/closure sweep — #184/#261/#260 close, cold-start cluster attribution) · S42.6 (upstream absorption + RFC-018 seam adoption).
- **File footprint (claimed):** `components/player/v2/PlayerContent/QuranView/*` + `components/player/**` mini-player (S42.1/S42.2); `components/cards/SurahCard.tsx` (S42.3); `scripts/triage-lifecycle.mjs` (S42.4); `docs/operations/triage-state.md` (S42.5); `config/branding.{js,d.ts}` + `components/mushaf/AyahCommunityReflections.tsx` + upstream merge-conflict files (S42.6); governance docs.
- **External-state-write claims:** GitHub issue closes/comments (#266/#268/#269/#184/#261/#260/#272 + cold-start cluster attribution); possible goodwill Bayaan PRs (player fixes) — pushes to `omar-zarka/Bayaan`; **internal TestFlight (`com.qariah.app.beta`) + Play internal track upload at close — autonomous ceiling, never public-beta/prod.** **No R2 mutation. DATA_VERSION stays 9.**
- **Reserved counters:** DIVERGENCE_LEDGER "2026-07-13 — Sprint 42" section (retires the community-reflections row if RFC-018 adoptable); TECH_DEBT #172/#173 RESOLVED, new **#174+** if surfaced; DATA_VERSION 9 (no bump).
- **Collision check (hard-rule #14):** Sprint 41 is Closed but its PR #264 is unmerged → Sprint 42 branches off its HEAD (file-footprint overlap → branch-off-HEAD, the Sprint-18-off-17 pattern). No external-state collision (S41's beta 1625/1626 already shipped; S42 supersedes with a higher build). No contested R2/upstream surface.
- **Internal beta:** `3.1.8 (1651)` BOTH platforms off `8a85e5f0` — iOS `com.qariah.app.beta` Delivery UUID `73bc0b71-b3b2-46df-8496-aa84be2cfad4` (prelive QF) + Android Play **internal** Edit `09942936936650296257` (owner: "Send for review" may be needed). Pixel-3-device-verified 5/5 Maestro smoke (incl. the NEW `04-mini-player-close` #266 flow). No R2 mutation; DATA_VERSION 9.

---

## Closing

*(none)*

---

## Closed (last 30 days)

### Sprint 41 — SDK-56 launch-base consolidation + freeze-fix landing
- **Status:** Closed 2026-07-12 — PR [#264](https://github.com/omar-zarka/qariah-v2/pull/264) **OPEN (owner-merge-gated)**. Autonomous via `qariah-sprint-run` (GATE-1: SDK-56 base / merge #257 · adopt PRs #208 + #262 · full set). Branch `sprint-41-qariah-launch-consolidation`, worktree `.claude/worktrees/trusting-mcnulty-f6907c`, base `qariah-main @ ffe3f8fb`. Detail: `planning/retro-sprint-41.md` + `planning/handoffs/handoff-sprint-41.md`.
- **Outcome:** `qariah-main` is now the **SDK-56 v2 launch base** (the 2026-07-05 owner launch-hold resolved). **S41.0** PR #257 merged via **merge commit `ffe3f8fb`** (preserves the upstream merge-base + build floor; closes #247) + EAS-preview **TS5112** CI fix. **S41.1** RFC-019 `timestampLocalProvider` adopted (`d5d9ff86`, retires the `'local'` divergence, closes #260) + Follow-Along registry fix (`e2086ce8`). **S41.2** PR #208 freeze fix re-applied (`b1e3b3f2`, QARIAHV2-J/#184; #208 closed). **S41.3** prettier reflow (`e7eaad6a`, #167). **S41.4** Bayaan #306 rebased + chore PR [#313](https://github.com/thebayaan/Bayaan/pull/313). **S41.5** AndroidManifest dedup (`3d644b9a`, #169). **S41.6** PR #262 merged; triage #164/#259 closed, #261 fixed (`ce452fce`).
- **File footprint (actual):** `config/branding.{js,d.ts}` + `services/timestamps/TimestampFetchService.ts` + `store/timestampStore.ts` + `assets/data/timings/index.ts` (S41.1); `components/SurahItem.tsx` + `components/player/v2/PlayerSheet.tsx` (S41.2); `app/_layout.tsx` (S41.6 beforeSend); `android/app/src/main/AndroidManifest.xml` (S41.5); tree-wide prettier (S41.3); governance + 8 merge-conflict files.
- **External-state-write claims (actual):** merged PR #257 + #262 to `qariah-main`; pushed to `omar-zarka/Bayaan` (#306 branch + new `chore/timer-handle-types-rn085` → Bayaan #313); GitHub issue closes/comments (#247, #260, #208, #184, #164, #259, #261); **Android internal beta LIVE** (`com.qariah.app`, Play **internal** track, vc1625, Edit `05486344033550218224`); **iOS internal beta LIVE** (`com.qariah.app.beta` TestFlight, build 1626, Delivery UUID `60502bb7-1280-4c1d-9f1f-7543baa6bc2d`, uploaded 2026-07-12 post owner-agreement-sign). **No R2 mutation. DATA_VERSION unchanged (9).**
- **Counters used:** DIVERGENCE_LEDGER "2026-07-11 — Sprint 41" section (3 rows; net-reduces divergence). TECH_DEBT #93/#167/#169 RESOLVED, #168 REPORTED, **#172** (build-blind Sentry reopen) + **#173** (SurahCard whole-array sub) NEW.
- **Collision check (hard-rule #14):** zero other Active/Closing sprints. No contested external surface.
- **Boot-gate (Tier-2 RELEASE):** **Android PASS** on `qariah_pixel_7` (release APK vc1625; Maestro 4/4 incl. #114; MainActivity foreground; 0 crash; S41.5 device-verified 1+1 filter; 0 audio underruns). **iOS PASS (archive)** — `Qariah-beta-3.1.8-1626.xcarchive` ARCHIVE + EXPORT SUCCEEDED (the compile is the gate; signed IPA at `build/export/Qariah.ipa`).
- **Beta:** **Android internal `3.1.8 (1625)` LIVE** (may need Console "Send for review"). **iOS `3.1.8 (1626)` LIVE** on `com.qariah.app.beta` TestFlight, Delivery UUID `60502bb7-1280-4c1d-9f1f-7543baa6bc2d` (uploaded 2026-07-12 after the owner signed the expired Apple Developer agreement — the earlier altool error-19 was `FORBIDDEN.REQUIRED_AGREEMENTS_MISSING_OR_EXPIRED`, an account-wide ASC block, not a build failure; the same signed IPA re-uploaded clean once it propagated).

### Sprint 40 — Upstream absorption: Expo SDK 55 → 56 + upstream delta (#247)
- **Status:** Closed 2026-07-02 — PR [#257](https://github.com/omar-zarka/qariah-v2/pull/257) **MERGED to `qariah-main` 2026-07-11 (`ffe3f8fb`, merge commit — Sprint 41 S41.0, GATE-1-approved SDK-56 launch base).** *(was: OPEN, owner-merge-gated — a major SDK bump is a GATE-2 decision.)* Autonomous via `qariah-sprint-run` (GATE-1 "SDK 56 absorption (full run)"). Branch `sprint-40-qariah-sdk56-upstream-absorption`, worktree `.claude/worktrees/infallible-swartz-4b33a3`, base `qariah-main @ 0fa69f0e`. Detail: `planning/retro-sprint-40.md` + `planning/handoffs/handoff-sprint-40.md` + `planning/sprint-40-plan.md`.
- **Outcome:** resolved the deferred **#247** as a full Expo **SDK 55→56** upgrade (expo `^55.0.4`→`^56.0.5`, RN `0.83.2`→`0.85.3`, react `19.2.0`→`19.2.3`) + absorbed `download-all-for-reciter` (#307). 29-commit delta, **32-conflict merge**, all Qariah divergences verified preserved. **iOS pbxproj regenerated via `expo prebuild --platform ios`** (plugin-driven config; #207 OAuth strip + App-Group + Sentry + icons verified survived). SDK-56 fixups: dropped obsolete `react-native-screens` patch (RNS 4.25.2), 5 timer→`ReturnType<typeof setTimeout>`, jest `moduleNameMapper` react single-instance pin, iOS deployment target 15.1→16.4.
- **File footprint (actual):** `package.json`/`package-lock.json`; `android/{build.gradle, AndroidManifest.xml, res/values/styles.xml, 11× splash PNG}`; `ios/{Podfile.lock, project.pbxproj, Expo.plist, ShareViewController.swift, Info.plist, PrivacyInfo.xcprivacy}`; `app/(tabs)/(c.collection)/collection/notes.tsx`; `components/reciter-profile/ReciterProfile.tsx`; `components/hero/RecentReadingCarousel.tsx`; 5 timer-type files; `patches/` (screens dropped); `.github/workflows/branding-conformance.yml`. `app.config.js` + `ios/Bayaan/Info.plist` + `ios/ExportOptions.example.plist` kept-deleted.
- **External-state writes:** internal TestFlight (`com.qariah.app.beta`) + Play **internal** track ONLY. **No R2 mutation. DATA_VERSION unchanged (9).** No upstream Bayaan PR pushes.
- **Counters used:** DIVERGENCE_LEDGER "2026-07-01 — Sprint 40" (2 new: jest mapper + adhkar-script allowlist; 1 removed: screens patch); TECH_DEBT **#167** (prettier reflow) + **#168** (jest mapper + timer-type upstream chore) + **#169** (manifest share-intent bloat) added, **#75 RESOLVED-removed**. DATA_VERSION 9.
- **Collision check (hard-rule #14):** zero other Active/Closing sprints. Worktree drift resolved mid-run per owner request (3 orphan branches pruned; `intelligent-meitner-7e04e3` RFC-017 WIP preserved for owner). No contested external surface.
- **Boot-gate: Tier-2 RELEASE PASS both platforms.** Android device-verified on the Pixel 3 (`8BNX1CU9Z`, build **1549** clean install) — 4/4 Maestro smoke (launch/tabs/browse→play→**#114** single-rewaya surah rows/mushaf), MainActivity foreground, zero crashes. iOS build **1551** SDK-56 archive compiled+signed+uploaded clean (native compile = iOS gate for an SDK bump). Recovery: first Android build hung on a stale gradle daemon (killed+relaunched); first iOS archive failed on the 15.1→16.4 target (fixed).
- **Beta:** iOS `3.1.8 (1551)` `com.qariah.app.beta` TestFlight **Delivery UUID `db613978-16eb-4909-b555-eb928fe11bb8`**; Android `3.1.8 (1549)` Play **internal** Edit `08762586593985807637` (live on track — may need manual "Send for review", S29 rule #6). 2-build cross-platform drift (iOS-only fix commits after the Android build; runtime-equivalent; S25 precedent). No public-beta/prod (owner GATE-2).
- **Owner-owed:** merge PR #257; **tree-wide prettier-3.8.1 reflow** (#167, owner decision at merge); Play "Send for review"; upstream chore-PRs (#168); `intelligent-meitner` WIP disposition; S39 carryovers (promote v2→prod, Samsung repro, #120).

### Sprint 39 — Backlog burndown (issue-closure + cold-start hardening)
- **Status:** Closed 2026-06-30 — PR [#251](https://github.com/omar-zarka/qariah-v2/pull/251) **MERGED** (`10506c3e`, squash). Autonomous via `qariah-sprint-run` (GATE-1 approved) + an owner GATE-2 follow-up. Branch `sprint-39-qariah-backlog-burndown` (worktree removed at close), base `qariah-main @ 49d4c6bd` (post-#250). Detail: `planning/retro-sprint-39.md` + `planning/handoffs/handoff-sprint-39.md`.
- **Outcome:** drove the **41 open GitHub issues → 25**. Merged PR #250 first (GATE-1 unblock); closed 14 with evidence + #234 (dropped → FR) + #104 (device-verified); reopened #164 (unintended PR-body-keyword auto-close). **S39.2 #104** notification-permission-denied background-playback guidance. **S39.3 #234 DROPPED** (owner GATE-2; reverted `bdfdaf1a`) → upstream Mushaf↔Listen consistency FR (`fr-mushaf-listen-consistency.md`, TECH_DEBT #166, folds in #56). **Deferred:** #223 (cold-start device-repro, #165), #247 (upstream sync → next sprint).
- **External-state writes:** merged PR #250 + #251 to `qariah-main`; **internal beta `3.1.8 (1521)` both platforms** (iOS `com.qariah.app.beta` UUID `fb9c35e6-0945-4135-acb2-cf22ac6f3782` + Play **internal** Edit `13893017272101006820` — internal channels only, never public-beta/prod). 15 GitHub issue closes + `triage-state.md` updates + comments on #120/#247. **No R2 mutation. DATA_VERSION unchanged (9).**
- **Counters used:** DIVERGENCE_LEDGER "2026-06-30 — Sprint 39" (1 row, #104); TECH_DEBT **#165** (#223 device-repro) + **#166** (Mushaf↔Listen FR).
- **Boot-gate:** `tsc` ×2 + full Jest + branding + URL-leak + two-stage `/code-review` (2 MEDIUM fixed) + **Pixel-3 RELEASE device boot-gate** (regression PASS + #104 all 4 behaviors: negative/positive Alert/OPEN-SETTINGS/once-only).
- **Owner-owed:** **promote v2 → prod** once 1521 soaks (master lever — Play "won't open" #100/#108/#113/#116/#211 + release-health + #155/#160); paste the #120 Play reply (upload SA lacks "Reply to reviews"); Samsung field signal via the beta; **#247 upstream-sync → next sprint**.

### Sprint 38 — Launch-readiness reliability
- **Status:** Closed 2026-06-29 — PR [#250](https://github.com/omar-zarka/qariah-v2/pull/250) **OPEN (owner-merge pending)**. Autonomous via `/qariah-sprint-run` (GATE-1 approved). Branch `sprint-38-qariah-reliability`, worktree `.claude/worktrees/determined-chandrasekhar-2d8a40`, base `qariah-main @ d2c7cb4f`.
- **Story IDs:** S38.1 (Settings `BottomSheetModal` backdrop+Body gate, #184) ✅; S38.2 (`deferNonCriticalBootServices` cold-start lever, QARIAHV2-G/-S) ✅; S38.4a (#234 toggle discoverability) ✅; S38.6 (diagnostics doze-drop, QARIAHV2-1C) ✅; S38.7 (triage-bot frame-lineage classifier) ✅; S38.8 (32-issue backlog triage) ✅. **DROPPED as v1 Flutter:** S38.3 (memory-OOM #183) + S38.5 (native-SIGABRT #189). **NOT_A_BUG:** #200 (#199 retraction), #119 (build-992-stale).
- **⚠️ Version-attribution mandate:** prod = OLD app (Android v1 vc35 / iOS old-v2 1121); WIP v2 = beta-only → below Play's privacy floor → the whole Play crash backlog is v1. vc1255 = v1 (Flutter frames). `classifyAppLineage()` (frame lineage, NOT vc≥500) is the discriminator.
- **File footprint (actual):** `components/BottomSheetModal.tsx` (S38.1); `config/featureFlags.ts` + `services/AppInitializer.ts` + `services/database/VerseAnnotationDatabaseService.ts` (S38.2); `components/MushafSettingsContent.tsx` (S38.4a); `services/diagnostics/diagnostics.ts` (S38.6 — the JS ANR listener, NOT the Kotlin module); `scripts/play-vitals-triage.mjs` + `scripts/__tests__/play-vitals-lineage.test.mjs` (S38.7); `docs/operations/triage-state.md` (S38.8); governance.
- **External-state-write claims (actual):** internal TestFlight (`com.qariah.app.beta`) + Play **internal** track ONLY (autonomous ceiling). **No R2 mutation. DATA_VERSION unchanged (9).** 32 GitHub issue closes/relabels on `omar-zarka/qariah-v2`. No upstream Bayaan PRs (queue draining; S38.1 upstream deferred).
- **Counters used:** TECH_DEBT #149 re-dispositioned High→Low (v1 attribution); #155/#160 updated (promote a v2 build); #80 audit note; new **#162** + **#163**. DIVERGENCE_LEDGER "2026-06-29 — Sprint 38" section.
- **Collision check (hard-rule #14):** zero other Active/Closing sprints. No contested external surface. No collision.
- **Beta:** **Android Play internal `1518` LIVE** (Edit `18022404874760871625`; may need a manual "Send for review" — S29 rule #6). **iOS `3.1.8 (1519)` `com.qariah.app.beta` TestFlight — DELIVERED** (Delivery UUID `ee45c668-201f-475c-96a3-94be6dfc7f19`; the first altool session wedged on a transient "PART 2 checksum" loop → a fresh `altool` from `build/export/Qariah.ipa` succeeded, 139 MB in 1.66 min). **Boot-gate: Tier-2 RELEASE PASS on Pixel 3 (8BNX1CU9Z, build 1518)** — past splash → Listen+catalog → #114 Zaynab Talha single-rewaya surah rows (cold-pressure, not skeleton) → S38.2 cold-start no-stuck-splash + lazy-VerseAnnotation bookmark-write persists → S38.4a #234 toggles → Settings responsive → zero FATAL.

---

### Sprint 37 — Pre-public-launch DevOps / E2E-workflow / QA / cleanup
- **Status:** Closed 2026-06-27 — PR [#236](https://github.com/omar-zarka/qariah-v2/pull/236) MERGED to `qariah-main` (`6cc7c838`). **No app-runtime code → no app binary → no device boot-gate / no beta publish owed (Sprint 31 precedent).** Branch `sprint-37-qariah-devops-launch-prep` (merged), base `qariah-main @ f3f7d573`.
- **Landed:** S37.1 upstream-sync clean-path `gh pr create`→`github.rest.pulls.create` (the failing scheduled runs fixed; conflict path already fixed PR #228/#229). S37.2 `diagnostics-watch` cadence twice-daily→daily. S37.3 NEW `qariah-triage-loop` skill + `qariah-daily-triage-fix-loop` scheduled task (draft-PR-only, never merges, skips offline, no-op until merged). S37.4 pruned 2 worktrees + 13 branches, committed 3 stray planning docs to `qariah-main` (`d4aa4f7f`), TECH_DEBT #122 RESOLVED. S37.5 NEW `publish-reviewer-build.sh` + `REVIEWERS.md`, `--dry-run` validated (real 67-reciter catalog kept, ops/creds stripped, credential gate clean).
- **Close-out follow-ons (owner-greenlit 2026-06-27):** (1) **reviewer build PUBLISHED** → private `Qariah/mobile-app-review@main` (real 67-reciter catalog, 32 ops scripts + strategy docs stripped, 4 gates green, tags v3.1.1–v3.1.8); credential gate first widened on `qariah-main` `ab3b45dd` to allow the **public** v1-restore bucket `pub-df67a0b98f…` (app source, not a secret — #137). (2) **upstream 2026-06-27 sync ABSORBED** into `qariah-main` (`46ddb231`): take-ours resolution, **net file delta zero** (S29 rule #4), `..upstream/develop` **129→0**, **issue #229 CLOSED**; worktree + `chore/upstream-sync-2026-06-27` branch cleaned up.
- **External-state writes:** pushed Sprint-37 docs + the two follow-ons to `qariah-main`; reviewer build force-pushed to private `Qariah/mobile-app-review`. No R2 mutation, no DATA_VERSION bump (9).
- **Counters used:** TECH_DEBT #122 RESOLVED; DIVERGENCE_LEDGER "2026-06-27 — Sprint 37" section. DATA_VERSION unchanged (9).
- **Collision check (hard-rule #14):** zero other Active/Closing sprints. No contested external surface.
- **Owner-owed (remaining):** ~~invite reviewers to `Qariah/mobile-app-review`~~ **SUPERSEDED 2026-06-28 — reviewer build RETIRED; the public mirror `Qariah/mobile-app` was published instead. Now TECH_DEBT #161: flip the mirror PUBLIC (= the actual AGPL discharge) + delete `Qariah/mobile-app-review`.** · `UPSTREAM_SYNC_PAT` (#121, fine-grained PAT Contents+PR RW) · launch blockers #155/#160 (both cleared by promoting 1361→prod). **Owner decided 2026-06-27:** KEEP the `qariah-daily-triage-fix-loop` task (enabled, daily 1:05 PM PT; skill now on `qariah-main` → guard satisfied).

### Non-sprint — Public AGPL mirror published + reviewer build retired
- **Status:** Done 2026-06-28 — PRs [#238](https://github.com/omar-zarka/qariah-v2/pull/238) + [#239](https://github.com/omar-zarka/qariah-v2/pull/239) merged to `qariah-main` (`b5551436` + `d78c0efc`). **No app-runtime code → no boot-gate / no beta owed.**
- **Landed:** First real `publish-to-public.sh` run → `Qariah/mobile-app@main` (PRIVATE, populated + verified, all 4 gates green incl. all-history leak scan). Qariah `README`+`SECURITY` overlay via `scripts/oss-docs/` + strip-list hardening (internal docs/trees/ops-workflows) + README gate. Reviewer build retired (`REVIEWERS.md` + `scripts/publish-reviewer-build.sh` removed; latter added to `STRIP_SCRIPTS_STATIC` so its history tokens are stripped — Gate 4 caught this).
- **External-state writes:** force-pushed the generated mirror to PRIVATE `Qariah/mobile-app` (one-way mirror, not a contended surface). No R2 mutation, no DATA_VERSION bump (9).
- **Owner-owed (TECH_DEBT #161):** flip `Qariah/mobile-app` PUBLIC (AGPL discharge) + delete `Qariah/mobile-app-review`.

### Sprint 36 — Upstream Bayaan PR review-drain + approved-RFC code
- **Status:** Closed 2026-06-25 — Qariah PR [#210](https://github.com/omar-zarka/qariah-v2/pull/210) MERGED to `qariah-main` (`81b5945`). **Boot-gate PASS both platforms (2026-06-19) + internal beta `3.1.8 (1348)` shipped both platforms.** (Boot-gate was briefly mis-deferred on a wrong "no adb device" read — corrected; the Pixel 3 was attached, adb just wasn't on PATH.) Upstream half DONE: all 9 Bayaan PRs fixed+replied + 2 new RFC code PRs ([#305](https://github.com/thebayaan/Bayaan/pull/305) RFC-019, [#306](https://github.com/thebayaan/Bayaan/pull/306) RFC-018); queue 9 → 11. Branch `sprint-36-qariah-upstream-pr-drain`, worktree `.claude/worktrees/goofy-robinson-3cfe0a`, base `qariah-main @ 3f258c02`.
- **Trigger:** Osman (`osmansaeday`) review-swept all 9 open Qariah-authored Bayaan PRs on 2026-06-18 ~20:50Z.
- **Story IDs:** U1–U6 (review-fix code PRs #292/#298/#300/#301/#303/#304), U7–U9 (RFC doc tightenings #291/#299/#302), U10–U11 (RFC-018 + RFC-019 code PRs), Q1–Q2 (Qariah back-ports: #304 privacy real-bug + #303 `as`-cast code-quality; the #303 `undefined@…` bug does NOT manifest in Qariah — appId has a `?? 'com.qariah.app'` fallback).
- **File footprint (Qariah side):** `app/_layout.tsx` (Q2), `store/analyticsConsentStore.ts` + `services/analytics/AnalyticsService.ts` + Settings privacy screen (Q1), `planning/*`, `DIVERGENCE_LEDGER.md`, `TECH_DEBT.md`. (Bayaan side: PR worktrees under `~/claude/bayaan-pr-wt/` + `~/claude/Bayaan-wt-dl-guard`, sharing `~/claude/Bayaan/.git`.)
- **External-state-write claims:** Bayaan fork pushes to existing PR branches + 2 new branches on `omar-zarka/Bayaan`; 2 new upstream PRs on `thebayaan/Bayaan`. Qariah: **internal TestFlight + Play internal track ONLY** (autonomous ceiling). **No R2 mutation. No DATA_VERSION bump (stays 9).**
- **Reserved counters:** DIVERGENCE_LEDGER "2026-06-18 — Sprint 36" section; TECH_DEBT #156+ if needed. DATA_VERSION unchanged (9).
- **Collision check (hard-rule #14):** zero other Active/Closing sprints at kickoff. No contested external surface. No collision.
- **Internal beta `3.1.8 (1348)` shipped both platforms (2026-06-19):** iOS `com.qariah.app.beta` Delivery UUID `a3691343-2c1f-41aa-8d95-77c4de0f0389` (prelive QF); Android Play **internal** track Edit `00495892620464101232`, versionCode 1348 (BUILD_NUMBER override to clear the 1347 public-beta floor). **Boot-gate RELEASE PASS both:** Android device-verified on the Pixel 3 (8BNX1CU9Z) — past splash → Listen/Browse-All catalog renders → A'tii Qah Suhaimi (#114) surah rows render → MainActivity resumed, 0 crashes (1343, then 1348 re-verified on-device); iOS release archive 1348 compiled+signed+uploaded clean. **No R2 mutation, no DATA_VERSION bump (9).** Owner-owed: merge PR #210; Play may need a manual "Send for review". Counters: TECH_DEBT #156 (now: only merge owed) + #157 (absorb RFC-018/019 on upstream merge); DIVERGENCE_LEDGER "2026-06-18 — Sprint 36" section.

### Boot/freeze observability beta (post-S35, not a numbered sprint)
- **Status:** Closed 2026-06-17. PRs [#203](https://github.com/omar-zarka/qariah-v2/pull/203) (`1e5fc5c`) + [#204](https://github.com/omar-zarka/qariah-v2/pull/204) (`eb9670e`) squash-merged to `qariah-main` (HEAD `eb9670e`). Feature branches `qariah/boot-content-observability` + `qariah/android-main-thread-watchdog` deleted on merge. Integration/beta vehicle branch `qariah/boot-freeze-instrumentation-beta` (`6b5f9686`) — safe to prune at next kickoff.
- **Outcome:** report-only instrumentation for the boot/freeze blind spots — post-boot content-stall watchdog on the Mushaf `!dkReady` spinner (the #159 signature), boot furthest-milestone, once-per-process cold-start funnel marker, and an Android-only native main-thread ANR watchdog (`modules/qariah-anr-watchdog`). Both new instruments device-proven in Sentry on build 1329.
- **External-state writes:** **PUBLIC BETA `3.1.8 (1345)` both platforms off `qariah/boot-freeze-instrumentation-beta @ 6b5f9686` (prod QF). Supersedes 1309 (S34) on the Play beta track — forward superset, now the prod-promote candidate.** iOS public-beta `com.qariah.app` (PB icon), TestFlight Delivery UUID `f6195814-8837-41ca-abc2-a54209be8bfb`; Android Play **beta** track, Edit `16884583517022983661`, versionCode 1345 (BUILD_NUMBER override to clear Play floor 1344 = the S35 internal beta). No R2 mutation, no DATA_VERSION bump (stays 9). **Play may need a manual "Send for review."**
- **Counters used:** DIVERGENCE_LEDGER "2026-06-17 — Boot/freeze observability beta" section; TECH_DEBT **#152/#153/#154** added (numbered #152+ to dodge the S35-reserved #149–#151, which live on the still-unmerged `sprint-35-integration` branch). DATA_VERSION unchanged (9).
- **Boot-gate:** Android device-verified PASS on Pixel 3 (past splash → onboarding → #114 reciter profile renders, no crash); iOS archive compiled the new native module + PR1 JS (compile = iOS boot-gate) + the TestFlight build. Merge to `qariah-main` is runtime-equivalent to the verified 1329 build (the only intervening commit, #202, is skills/tests/hooks-only).
- **Collision check:** zero other Active/Closing sprints at close. The S35 PRs (#191–#198) remain OPEN/owner-merge-gated — reserved-counter overlap handled (new rows #152+).
- **Owner owed:** dial `diagnostics_mode` rollout UP (#152) for watchdog field coverage; Play "Send for review"; promote 1345 → prod once it soaks.

### Sprint 35 — Reliability + activation (cold-start, media3 OOM probe, onboarding instrumentation, MMKV guard)
- **Status:** Closed 2026-06-15; **all 5 story PRs MERGED to `qariah-main` 2026-06-17** (owner directive "merge all the remaining PRs") — [#191](https://github.com/omar-zarka/qariah-v2/pull/191) S35.1 (`ffa8fa9`) · [#192](https://github.com/omar-zarka/qariah-v2/pull/192) S35.2 (`5c95571`) · [#198](https://github.com/omar-zarka/qariah-v2/pull/198) S35.3 (`0b7d71f`) · [#194](https://github.com/omar-zarka/qariah-v2/pull/194) S35.4 (`22d2cf9`) · [#193](https://github.com/omar-zarka/qariah-v2/pull/193) S35.5 (`9c28217`). Plus the carried-over [#190](https://github.com/omar-zarka/qariah-v2/pull/190) analytics-hygiene (`9a0f7cc`). Feature branches deleted on merge; integration branch `sprint-35-integration` (`17e9d1f0`) kept as the boot-gate/beta vehicle ref.
- **Outcome:** S35.1 `lazyOpenFeatureDbs` cold-start lever (Δ≈230 ms splash floor on Pixel 3, closes #144); S35.2 report-only memory-pressure field probe (`modules/qariah-memory` + `memoryWatch.ts`; the OOM *fix* is field-data-gated #149); S35.3 onboarding funnel events + first-run reciter nudge (#150 validate post-soak); S35.4 first-ayah/Bismillah = data-correct, not a bug (#151 verify-on-current); S35.5 MMKV App-Group boot-crash guard (#69).
- **External-state writes:** internal verification beta `3.1.8 (1344)` both platforms (iOS `com.qariah.app.beta` UUID `d6f81ce4-c943-485f-8f2a-556c368220d8`; Android Play **internal** track Edit `05397219503725502419`). No prod promote / no public beta (owner-gated + 1318 #36). The later boot/freeze beta `3.1.8 (1345)` is a forward superset.
- **Counters used:** DIVERGENCE_LEDGER "2026-06-15 — Sprint 35" section; TECH_DEBT #144 RESOLVED + #149/#150/#151 added; #148 RESOLVED (#190 merged 2026-06-17). DATA_VERSION unchanged (9).
- **Boot-gate:** RELEASE both platforms PASS on `sprint-35-integration` (build 1344). Post-merge to `qariah-main`: `tsc --noEmit` PASS on the combined tree (runtime-equivalent; the only non-S35/non-instrumentation intervening commit #202 is skills/tests-only). App-runtime PRs ride the next build's device boot-gate.
- **Owner owed:** dial `diagnostics_mode` up for the memory probe field data (#149); validate the onboarding nudge (#150); promote 1309/1345 → prod once soaked.

### Sprint 34 — Old-device & Android-version compatibility + upstream absorption
- **Status:** Closed 2026-06-12. Branch `sprint-34-qariah-old-device-compat`, worktree `~/claude/qariah-v2-sprint-34` (prune at next kickoff). Base `qariah-main @ c267b18`. **8 commits** (`6d6a7ea` kickoff → `847b346` S34.6). Merge to `qariah-main`: see close-out PR.
- **Outcome:** data-first compat sprint. **S34.0** absorbed `upstream/develop` (net-new = rewayat-db hotfix #295). **S34.1** report-only cold-start init-timing probe (`slow_init_service` Sentry tag) — replaced the killed defer-DB-imports lever. **S34.2 low-RAM DEFERRED** (no ≤2 GB cohort). **S34.3** 16 KB readiness PASS (32/32 libs). **S34.4** durable APK archive (#141 RESOLVED). **S34.5** Bayaan PR re-check — nothing owed. **S34.6** #140 no-repro on A35-One-UI-7 → S-class-specific (RTL).
- **External-state writes:** **PUBLIC BETA `3.1.8 (1309)` both platforms off `qariah-main @ bd9aa1b` (2026-06-12, owner-approved) — supersedes 1307; now the prod-promote candidate.** iOS public-beta `com.qariah.app` (PB icon), TestFlight Delivery UUID `03662b88-e799-457b-a07c-22fdd747236a`; Android Play **beta** track, Edit `15221568619470691887`, versionCode 1309. **QF env = PRODUCTION** (fix `bd9aa1b`: `ios-archive.sh --public-beta` now uses prod QF — public-beta testers are real users on the prod bundle id, so sign-in/v1-restore must hit `oauth2.quran.foundation`+`apis.quran.foundation`, not prelive; verified prod client `aed09501` baked into the bundle, prelive `0750761d` absent). Android auto-prod on main needed no script change. **1307 (prelive QF) was the prior super-seded build.** Carries S34 + bg-audio fix + upstream absorption. No R2 mutation, no DATA_VERSION bump. New: `~/qariah-releases/` durable APK archive (S34.4). Build audit in `build/testflight-uploads.ndjson` + `build/last-play-upload.ndjson`.
- **Diagnostic build (2026-06-13):** `3.1.8 (1310)` diagnostic APK/AAB off `qariah-main @ 3633d15` (prod QF + `EXPO_PUBLIC_DIAGNOSTIC_MODE=true` → forced full Sentry sampling + heavy breadcrumbs + masked on-error session replay; verified active on A35 via the loaded `ReplayIntegration`). Uploaded to Play **internal testing** track (Edit `11460745956375957288`, in-place update — preserves tester state to catch upgrade-path bugs) for the 3 reported non-working-build users; sideload APK at `/tmp/qariah-3.1.8-1310-diagnostic.apk` (also `~/qariah-releases/qariah-3.1.8-1310-3633d15.apk`). **vc1310 is now consumed by the diagnostic → next clean build is 1311+.** Owner step: add the 3 testers' emails to the internal-testers list in Play Console.
- **Counters used:** DIVERGENCE_LEDGER "2026-06-12 — Sprint 34" section; TECH_DEBT **#144 + #145** added, **#141 resolved**, #140/#142 reframed; DATA_VERSION unchanged (9).
- **Boot-gate:** tsc + leak-guard + branding clean; **1309 release APK clean-install boot-gate PASS on A35 (One UI 7 / A15)** — past splash → onboarding renders, MainActivity resumed, zero crash; prod QF client baked in (verified); deeper surface (Listen + reciter profile #114) covered at close on byte-identical app content. iOS JS-parity (1309's only delta from 1307 is the baked QF client/env via doc+script commits — no app-runtime change) + the TestFlight build itself. **Play may need a manual "Send for review"** in the Console (standing rule 2026-06-04 #4).

### Sprint 33 — Stability landing + background-audio kill fix + RFC responses + triage
- **Status:** Closed 2026-06-11 — PR [omar-zarka/qariah-v2#155](https://github.com/omar-zarka/qariah-v2/pull/155) squash-merged to `qariah-main` `aec8b02`. Branch `sprint-33-qariah-stability-and-bg-audio` (deleted on merge). Worktree `~/claude/qariah-v2-sprint-33` (prune at next kickoff). Base `qariah-main @ f52f66c`.
- **Landed:** S33.1 (5 PRs #102/#103/#106/#107/#136 → main; baseline public beta `3.1.8 (1300)`); **S33.2 background-audio kill fix — DEVICE-VERIFIED on A35** (playback-killed → battery-unrestrict prompt + `playback-stopped-in-background` telemetry; new `store/backgroundPlaybackStore.ts` + `hooks/useBackgroundPlaybackPrompt.ts`); S33.3 (Bayaan RFC reviews #291/#299/#302 addressed + #292 re-review); S33.4 (#138 closed — fixed-in-baseline); S33.5/6 (#143/#125/#150–#154 `monitoring`; #149 closed-as-artifact; #120 deferred). Detail in `planning/handoffs/handoff-sprint-33.md` + `planning/sprint-33-plan.md`.
- **External-state writes:** TestFlight + Play **beta** uploads only (baseline 1300 + comparison 1301). **No R2 catalog mutation. No DATA_VERSION bump (stays 9).** Upstream: revised existing Bayaan #291/#299/#302; #292 nudge.
- **Betas (soak — compare 1300 baseline vs 1301 fix):** baseline `3.1.8 (1300)` (iOS UUID `fc50833b-2c5f-4713-9bb5-2058610fcb3f`; Play beta Edit `04012956557826872128`); **comparison `3.1.8 (1301)` off `aec8b02`** (iOS UUID `fd763897-13e7-4dd5-8c8c-840b39b02a00`; Android Play beta versionCode 1301).
- **Boot-gate:** tsc ✅ · prettier ✅ · branding-conformance ✅ (comment-only Bayaan refs) · URL-leak ✅ · **Android device-verified on A35** (SM-A356U1, release 1303). iOS = baseline 1300 + comparison 1301 archives clean.
- **Collision check (hard-rule #14):** zero other Active/Closing sprints. No collision.
- **Owner owed:** soak 1300 vs 1301 a few days → promote 1301 → prod if the fix holds. #149 dashboard metric redefinition. #119/#123 visual-review pass. Play beta may need "Send for review".

### Sprint 32 — Settings-page fixes + privacy hardening
- **Status:** Closed 2026-06-07 — PR [omar-zarka/qariah-v2#64](https://github.com/omar-zarka/qariah-v2/pull/64) **squash-merged to `qariah-main` `a42abec`** (2026-06-11, as part of the Sprint-33 kickoff PR-landing). Branch `sprint-32-qariah-settings-fixes` (worktree pruned at S33 kickoff), base `qariah-main @ c70f043`. User-directed scope.
- **Landed:** 7 Settings fixes (About copy/feature-trim · de-Adhkar What's New · Help/Feature-Request mailto-robustness · Write-a-Review `branding.appStoreId` · QuranReflect learn-more · ToS doc) + privacy hardening (analytics opt-out **upstreamed → Bayaan [#304](https://github.com/thebayaan/Bayaan/pull/304)** CI-green · removed unused mic/`RECORD_AUDIO`/photo perms · fixed stale `Info.plist NSPrivacyPolicyURL` qariah.app→qariah.org · privacy-policy rewrite + publish-ready copy). Verified: tsc ✅ · Jest 122 ✅ · branding ✅ · URL-leak ✅.
- **Boot-gate (release):** **Android device-verified PASS on Pixel 3** (`8BNX1CU9Z`) — fresh-install → onboarding → onboarded cold-start; #114 reciter-profile surah rows render; Settings new-About-copy + Feedback rows + Terms/Privacy rows + new Privacy analytics toggle (flips); logcat clean. (Initial `install -r` spinner-hang = stale local state, cleared by clean reinstall — standing rule #1.) iOS = Release archive+upload clean + Android-parity (JS+plist-only delta); no separate sim launch.
- **TestFlight beta:** iOS `3.1.8 (1292)` `com.qariah.app.beta`, Delivery UUID `04d9e16d-2859-4563-89fd-27176981689c`. **Android beta:** `3.1.8 (1292)` Play **beta** track, Edit `04596761556303799447`, versionCode 1292 (>1282 floor). **Play may need manual "Send for review".**
- **External-state writes:** Play beta-track upload + TestFlight upload (build 1292). No R2/DATA_VERSION. Upstream queue → 8 (added #304).
- **Counters used:** DIVERGENCE_LEDGER S32 section; TECH_DEBT #134–#138.
- **Owner owed:** publish privacy page at qariah.org/privacy + set store-console privacy URLs (TECH_DEBT #136); promote 1292 beta → prod after soak.

### Sprint 31 — DevOps: disaster-recovery backup + collaborator onboarding + routine-work automation
- **Status:** Closed 2026-06-06 — same-day-ish kickoff (2026-06-05) + close; PR [omar-zarka/qariah-v2#52](https://github.com/omar-zarka/qariah-v2/pull/52) squash-merged at `69b93a2`. Branch `sprint-31-qariah-devops` (deleted on merge), base `qariah-main @ a4799a3`. Worktree `~/claude/qariah-v2-sprint-31` (prune at next kickoff). Autonomous kickoff, user-redirected from a perf-Phase-2 default to a DevOps thrust.
- **Landed (all 6 story groups; no app-runtime code → binary = shipped `3.1.8 (1271)`):** S31.A media-proxy → **private** GitHub `omar-zarka/qariah-media-proxy` + `scripts/backup-secrets.sh` (run → 6 secrets → user uploaded to 1Password) + `DISASTER_RECOVERY.md`; S31.B `.env.example` reframe + `ONBOARDING.md` shared-vs-owner-only split; S31.C weekly upstream-sync **GitHub Action** (`.github/workflows/upstream-sync.yml`, never auto-merges) + retired dead declarative cron + `automation-inventory.md` (**pivoted scheduled-task → GH Action**, user denied the scheduled-task); S31.D boot-gate reciter-profile step (#114 RESOLVED); S31.E RFC-019 doc-only #302 (#93 REPORTED); S31.F A1 #300 + A2 #301 device-tested on Pixel 3 release build (#120 PARTIAL).
- **External-state writes:** No R2 catalog mutation. No `DATA_VERSION` bump (stays 9). No TestFlight/Play upload (binary unchanged). New external state: private repo `omar-zarka/qariah-media-proxy` (pushed); secrets → user's 1Password (user action); **no Claude scheduled-task** (GH Action instead). Upstream Bayaan PRs: [#300](https://github.com/thebayaan/Bayaan/pull/300)/[#301](https://github.com/thebayaan/Bayaan/pull/301)/[#302](https://github.com/thebayaan/Bayaan/pull/302) → open Qariah queue **7**.
- **Counters consumed:** TECH_DEBT #114 RESOLVED, #93 REPORTED, #120 PARTIAL (A3/A5/A6/A7 open), #105 re-deferred → S32, **#121** (UPSTREAM_SYNC_PAT, owner-deferred) + **#122** (promote-beta-to-prod monitor) new/open. DIVERGENCE_LEDGER "2026-06-06 — Sprint 31" section (no app-runtime divergences). DATA_VERSION unchanged (9).
- **Boot-gate:** no app-runtime code changed → no both-platform launch or publish owed. Static gates: `tsc` ✅ (exit 0), branding-conformance ✅, URL-leak guard ✅ (2 caught bucket-name leaks placeholdered at close).
- **TestFlight beta:** n/a (no binary change).
- **Collision check (hard-rule #14):** zero other Active/Closing sprints; no contested external surface. No collision.

### Sprint 30 — Cold-start + binary-size + Mushaf-memory performance (Track B)
- **Status:** Closed 2026-06-04 — same-day kickoff + close; PR [omar-zarka/qariah-v2#49](https://github.com/omar-zarka/qariah-v2/pull/49) squash-merged at `9dc108a`. Branch `sprint-30-qariah-perf-cold-start-and-memory` (deleted on merge), base `qariah-main @ cae7bb0` (merged `fdc18b8` hotfix at close — 4-file governance conflict resolved).
- **Landed (all flag-guarded, device-validated on Pixel 3 release builds):** B1+B7 defer Mushaf preload (`deferMushafPreload`, measured ~0.6s clean A/B — NOT ~2s; next lever = bundled DB imports), B2 bundle-first catalog (`bundleFirstCatalog`, offline first-launch validated), B3 narrow recentlyPlayedStore subs (11 selectors), B4 sideload ABI trim (APK 294→221.7 MB), #292 download-guard own-state fix.
- **Deferred (user):** F3 (54 MB adhkar audio → upstream A8 seam, #118), B5 splash (#111 RE-OPENED).
- **External-state writes:** No R2 catalog mutation. No DATA_VERSION bump (stays 9). Upstream: PR #292 fixed (`a8c1b4c` + description + ack); no new RFCs (queue pacing).
- **Internal verification betas both platforms, build 1270:** **iOS `3.1.8 (1270)`** on `com.qariah.app.beta` (Delivery UUID `75a1f1d6-8de6-4c20-8c0c-c7e5aaa6cf04`, archive `Qariah-beta-3.1.8-1270.xcarchive`). **Android `3.1.8 (1270)`** Play **beta** track (Edit `16624371730568873511`, auto-sent for review; the worktree's non-adaptive `android-upload-play.sh` failed the commit → re-ran with main's adaptive copy). AAB+APK `/tmp/qariah-3.1.8-1270-s30-beta.{aab,apk}`. Cleared iOS 1257 / Play 1261 floors.
- **Counters consumed:** TECH_DEBT #110 RESOLVED, #111 RE-OPENED, #116/#117/#119 new RESOLVED, #118 deferred, #120 Track-A umbrella. DIVERGENCE_LEDGER "2026-06-04 — Sprint 30" section.
- **Boot-gate:** Android release-validated on Pixel 3 (`8BNX1CU9Z`); iOS Release archive succeeded (no native deps changed → JS-parity with the Android-validated build).
- **Collision check (hard-rule #14):** zero other Active/Closing sprints at kickoff; the `fdc18b8` hotfix landed on main mid-close (doc-only + adaptive Play script) → merged + resolved, no external-state collision.

### Hotfix 2026-06-04 — Android reciter-profile single-tab skeleton hang
- **Status:** Closed 2026-06-04 — bug-fix session (not a numbered sprint). PR [omar-zarka/qariah-v2#48](https://github.com/omar-zarka/qariah-v2/pull/48) squash-merged at `cae7bb0`. No worktree (worked on the origin checkout + a short-lived `fix/…` branch).
- **Fix:** restored the `tabs.length <= 1` skeleton-gate `useEffect` in `components/reciter-profile/ReciterProfile.tsx`, silently dropped in Sprint 24's wholesale upstream-take (Sprint 24 rule #4 recurrence). Android-only; iOS unaffected. Found via user report on a Pixel 3; release-build repro proved it a real shipping bug (not debug slowness).
- **External-state writes:** No R2 catalog mutation. No DATA_VERSION bump (stays 9). No upstream PR (Qariah-only divergence, structurally `userUploads:false`-specific).
- **PUBLIC BETA published both platforms (off `qariah-main @ cae7bb0`, auto-derived build 1261 > prior public-beta 1259):** **iOS `3.1.8 (1261)`** on `com.qariah.app` (PB icon, "Qariah PB", QF prelive), TestFlight, Delivery UUID `2e5032e4-b78b-477d-8b35-20a54645575e`, archive `Qariah-public-beta-3.1.8-1261.xcarchive`. **Android `3.1.8 (1261)`** on Play **beta** track (QF prelive), Edit id `13342056276169551260` (committed + **auto-sent for review** — no manual Console step this time, opposite of S29), AAB+APK `/tmp/qariah-3.1.8-1261-pubbeta.{aab,apk}`. Sideload APK delivered to user for testers. **Boot-gate: reciter profile re-verified on the 1261 release APK on Pixel 3** (`8BNX1CU9Z`) — Bara'a Mahfouz + A'tii Qah Suhaimi surah lists render.
- **Counters consumed:** TECH_DEBT #114 (Android boot-gate must open a reciter profile) + #115 (ReciterProfile.tsx S24-rule-#4 recurrence-site watch) added. DIVERGENCE_LEDGER "2026-06-04 — Hotfix" section. `scripts/android-upload-play.sh` made adaptive on `changesNotSentForReview` (Google flipped the requirement again).
- **Collision check (hard-rule #14):** zero other Active/Closing sprints. No collision.

### Sprint 29 — Upstream maintenance + divergence retirement + Bucket-A sweep
- **Status:** Closed 2026-06-01 — same-day kickoff + close; PR [omar-zarka/qariah-v2#47](https://github.com/omar-zarka/qariah-v2/pull/47) squash-merged at `614f371`. Boot-gate PASS both platforms on the post-merge tree.
- **Branch:** `sprint-29-qariah-upstream-maintenance`. **Worktree:** `~/claude/qariah-v2-sprint-29`. **Kickoff:** 2026-06-01 off `qariah-main @ 1377db7`.
- **Landed:** S29.0 (`git merge upstream/develop` ≈119, merge `3c49f1d`, 17 conflicts; absorbs #284/#285/#286/#288/#290 + rewayat-db hotfix; retires TECH_DEBT #84 + confirms RFC-014/015 + S25-mirror rows; preserves #93 local timestamps), S29.1 (`d57e67c` Bucket-A sweep — #91 no-dupe-keys + #89 shareWatermark removed + #90 generate-icons path), S29.2 (upstream chore PRs #296/#297/#298), S29.3 (doc-only RFC-018 #299).
- **External-state writes:** No R2 catalog mutation. No DATA_VERSION bump (stays 9). Upstream Bayaan PRs opened: #296, #297, #298, #299 (queue now 6 with #291/#292).
- **Beta published both platforms (verification beta for the 119-commit / 17-conflict absorption — internal channels, NOT public/prod):** **iOS `3.1.8 (1257)`** on `com.qariah.app.beta` (internal beta, QF prelive, beta-banded icon + "Qariah Beta"), Delivery UUID `0c6be394-6476-4001-b357-3b60369c50f8`, archive `Qariah-beta-3.1.8-1257.xcarchive`. **Android `3.1.8 (1257)`** on Play **beta** track (QF prelive), Edit `14688289644152702092` (committed live), AAB `/tmp/qariah-3.1.8-1257-s29.aab` (222 MB) + sideload APK `/tmp/qariah-3.1.8-1257-s29.apk` (294 MB). Build 1257 cleared both floors (iOS com.qariah.app.beta last 1250; Play floor 1252) — no override needed.
- **VERSION_CODE_OFFSET bump 120 → 242 (2026-06-04, for the public-beta cut), commit `609ad3b`.** The internal beta's `3.1.8 (1257)` Play upload moved the `com.qariah.app` global floor to 1257, while the post-squash `qariah-main` count had fallen to 1016 → auto-derive 1136 < 1257 would be Play-rejected. Per `docs/operations/version-numbering.md`: new offset = 1257 − 1016 + 1 = 242. Restores auto-derive above the floor on both platforms (no `BUILD_NUMBER` override). Post-commit count 1017 + 242 = build **1259**.
- **PUBLIC BETA published both platforms (2026-06-04, off `qariah-main @ 609ad3b`, marketing stays 3.1.8 — Sprint 29's established version):** **iOS `3.1.8 (1259)`** on `com.qariah.app` (PB icon, "Qariah PB", QF prelive), TestFlight Public Link, Delivery UUID `3b3e1855-8c7e-4ec1-9084-f8281cdbb72d`, archive `Qariah-public-beta-3.1.8-1259.xcarchive`. **Android `3.1.8 (1259)`** on Play **beta** track (QF prelive), Edit `09514154855935520143`, AAB `/tmp/qariah-3.1.8-1259-pubbeta.aab` + APK `/tmp/qariah-3.1.8-1259-pubbeta.apk`. Both auto-derived via offset 242 (1259 clears Play floor 1257 + iOS com.qariah.app/3.1.8 floor 1135). **Boot-gate: release APK launch-verified on Pixel 3** (`8BNX1CU9Z`) — Listen tab past splash, versionCode 1259, no FATAL. **Play-side TODO:** Google now requires `changesNotSentForReview=true` on commit (`android-upload-play.sh` patched) → the beta release is committed but **must be "Sent for review" from the Play Console** before testers receive 1259.
- **Reserved counters consumed:** TECH_DEBT #89/#90/#91 RESOLVED; #84 RESOLVED (absorbed); #87/#81/#98 REPORTED (#297/#298/#299); #93/#105 DEFERRED to Sprint 30; #112 added via PR #43; #113 added (iOS splash negative finding). DIVERGENCE_LEDGER "2026-06-01 — Sprint 29" section. DATA_VERSION unchanged (9).
- **Collision check (hard-rule #14):** zero other Active/Closing sprints. No collision.

### Sprint 28 — Asset access gating (Tier 1: media-proxy Worker + audioStreamProxy seam)
- **Status:** Closed 2026-05-31; **MERGED to `qariah-main` `d6b5de7` (PR #46 squash) 2026-06-01 + PUBLIC BETA published both platforms.** Boot-gate PASS both platforms. Post-close addendum (overnight): media-proxy go-live BETA validation.
- **Branch:** `sprint-28-qariah-asset-access-gating`. **Worktree:** `~/claude/qariah-v2-sprint-28/` (kept intact for the soak + media-native iOS/public-beta follow-ups). **Kickoff:** 2026-05-31.
- **Landed:** S28.1 (`qariah-media-proxy` Worker — deployed + verified at `qariah-media-proxy.qariahapp.workers.dev`), S28.2 (`branding.audioStreamProxy` seam, env-driven, default-off), S28.5 (runbook). Rebased onto `qariah-main` `a4dfea7` URL env-move (S28.2 reconciled to env vars; leak guard ✓).
- **Addendum landed:** `media.qariah-storage.xyz` custom domain + rate-limit (200/10s); default-on media-beta config (`planning/beta-media-config.md`); 4 Wasabi→R2 photo migration (`scripts/migrate-wasabi-photos-to-r2.mjs`); media-native catalog mirror `catalog/media/*` (`scripts/publish-media-catalog.mjs` + refresh + cron-installer); iOS internal beta 1133 + Android media-native validated on Pixel 3.
- **Deferred to go-live (TECH_DEBT #107):** S28.3 (ops-console writer), S28.4 (`scripts/rewrite-catalog-to-proxy.mjs` shared-catalog rewrite — still NOT written; distinct from the beta mirror), move legacy host → Worker, bucket-private. **Public beta HELD** pending user confirmation. **iOS media-native rebuild** owed (one-line flip). **NOT bundled:** upstream absorption (119 commits / 61 conflict files → next dedicated sprint).
- **External-state writes (addendum):** Worker deployed to CF (`b862a6da` account) + custom domain attached. **R2 catalog mutated → v13** (Wasabi→R2 photo migration, 4-key chokepoint + audit) + additive `catalog/media/*` mirror seeded. iOS **TestFlight beta** published. Hard-rule #14 cleared (only active sprint; live state read v13; namespaced mirror write). **No prod / Play publish.**
- **Counters used:** DIVERGENCE_LEDGER "2026-05-31 — Sprint 28" + post-close addendum rows; TECH_DEBT #104–#107 + **#108–#109** new; **DATA_VERSION 8→9** (photo migration); catalog v12→v13.
- **TestFlight beta (internal):** iOS `3.1.8 (1133)` on `com.qariah.app.beta`, Delivery UUID `0bb6f477-f089-4a79-87c7-6fdb3d2bbe13`.
- **PUBLIC BETA published 2026-06-01 (both prelive QF env + media-native catalog):** iOS `3.1.8 (1135)` on `com.qariah.app` (PB icon, "Qariah PB"), TestFlight Public Link, Delivery UUID `db537ca4-1182-4e3c-ad66-c2aee65fdb54`. Android `3.1.8 (1252)` on `com.qariah.app`, Play **beta** track, Edit `07446940320373959138` (`BUILD_NUMBER=1252` override for Play floor 1251, TECH_DEBT #96). AAB `/tmp`→ `android/app/build/outputs/bundle/release/app-release.aab`.
- **Perf investigation (addendum instruction #4) CLOSED 2026-06-01.** Outcome: **Adhkar-skip cold-start opt LANDED on `qariah-main` `0d9bc2d`** (gated on `isFeatureEnabled('adhkar')`; Pixel-3-validated, ships with the next beta). **Mushaf-preload-defer prototyped but PULLED BACK to Sprint 29** (couldn't cleanly prove no splash regression — only on-device run used the media-native env, whose network catalog fetch confounds the number). TECH_DEBT #110 → PARTIAL; new #111 (Android native splash shows no logo — investigate). Instructions + prototyped code in `planning/perf-investigation-pixel3-2026-05-31.md`. **Branch `perf/android-runtime-investigation` discarded; both `~/claude/qariah-v2-{perf,sprint-28}` worktrees removed.** No internal-beta published (perf change reverted). qariah-main is clean for Sprint 29.

### Sprint 27 — Inline community reflections on Mushaf + popup + Public-Beta icon + DL guard
- **Status:** Closed 2026-05-29 — PR [omar-zarka/qariah-v2#45](https://github.com/omar-zarka/qariah-v2/pull/45) squash-merged at `b143041`.
- **Branch:** `sprint-27-qariah-community-reflections-inline` (merged + scheduled for deletion at close-out commit)
- **Worktree:** `~/claude/qariah-v2-sprint-27/`
- **Kickoff:** 2026-05-26
- **Story IDs:** S27.1 (`branding.communityReflectionsProvider` seam), S27.2 (mushaf settings toggle), S27.3 (`listCommunityReflectionsByAyah` service), S27.4 (`<AyahCommunityReflections />` subcomponent), S27.5 (VerseItem wiring), S27.6 (boot-gate + E2E)
- **File footprint (claimed at kickoff):**
  - `config/branding.{js,d.ts}` (S27.1 add `communityReflectionsProvider` field)
  - `store/mushafSettingsStore.ts` (S27.2 add `showCommunityReflections` flag + setter)
  - `components/MushafSettingsContent.tsx` (S27.2 add toggle Switch row)
  - `services/userState/communityReflections.ts` (S27.3 add `listCommunityReflectionsByAyah` + `AyahReflection` interface; update doc header)
  - `components/mushaf/AyahCommunityReflections.tsx` (S27.4 NEW subcomponent)
  - `components/player/v2/PlayerContent/QuranView/VerseItem.tsx` (S27.5 mount subcomponent under Arabic line)
  - Governance: `planning/sprint-27-plan.md`, `planning/handoffs/handoff-sprint-27.md`, `planning/retro-sprint-27.md`, `DIVERGENCE_LEDGER.md`, `CLAUDE.md`, `HANDOFF.md`, `planning/ACTIVE_SPRINTS.md`.
- **External-state-write claims:**
  - **No R2 catalog mutation. No ops-console write.**
  - **No upstream PR this sprint** (RFC for `branding.communityReflectionsProvider` deferred to Sprint 28 after Qariah-side E2E validation, RFC-015 pattern).
  - ~~**No TestFlight upload until E2E validated.**~~ **Superseded 2026-05-27:** user requested a beta to drive E2E walkthrough manually on TestFlight (alternative to autonomous E2E gate, which would have needed the token-injection harness from Sprint 27 retro standing rule #4).
- **Reserved counters:**
  - DIVERGENCE_LEDGER: 2 new rows under "2026-05-26 — Sprint 27" section (branding seam + service function).
  - TECH_DEBT: no new rows planned. (User explicitly directed: do NOT log Features 2/3 deferral, Skia/QCF gap, or bottom-sheet detail view.)
  - DATA_VERSION: no bump.
- **Collision check (hard-rule #14):** zero other Active/Closing sprints. Live R2 settled at v12. TestFlight slot uncontested (no upload planned anyway). Upstream PR queue: only PR #291 (RFC-017) open from this side — doc-only, no file overlap. PR #43 (today's Sentry fixes on `qariah/sentry-postsrestore-422`) zero file overlap with S27. No collision.
- **TestFlight beta (2026-05-27 republish from sprint-27 branch, post-`qariah-main` merge):**
  - **iOS** `3.1.7 (1245)` on `com.qariah.app.beta`, Delivery UUID `d3e11bab-d80b-4e0e-b887-09d2b8093ec3`, archive `Qariah-beta-3.1.7-1245.xcarchive`. Auto-derived via VERSION_CODE_OFFSET (count 1125 + offset 120 = 1245). Above prior beta on same train (995) ✅.
  - **Android** `3.1.7 (1245)` on Play `beta` track, Edit ID `17230385174672392353`, AAB at `/tmp/qariah-3.1.7-1245-beta-s27.aab`. Same auto-derive — first Android beta where iOS and Android build numbers naturally match (VERSION_CODE_OFFSET pattern proven end-to-end). Above prior Play floor (1116) ✅.
  - Sprint-27 branch merged `origin/qariah-main` (commit `fceace8`) to absorb VERSION_CODE_OFFSET + URL switch before archive. Default `showCommunityReflections: true` (commit `35583a4`) so testers see reflections without manually toggling.
  - **KNOWN-STALE:** 1245 carries the user-OAuth feed path → silently 403'd at `/quran-reflect/v1/posts/feed`, no reflections rendered. Diagnosed live on Pixel via QF prelive sign-in; fix landed in commit `560f844` (cc-token feed reads). Superseded by `(1248)` below.
- **TestFlight beta (2026-05-28 republish — top-only + default-off + cc-token fix):**
  - **iOS** `3.1.7 (1248)` on `com.qariah.app.beta`, Delivery UUID `8ccc128b-4e47-4e2e-b551-6b42a6a2c764`, archive `Qariah-beta-3.1.7-1248.xcarchive`. Auto-derived (count 1128 + offset 120 = 1248). Above prior beta `1245` ✅.
  - **Android** `3.1.7 (1248)` on Play `beta` track (edit committed, release live), AAB at `/tmp/qariah-3.1.7-1248-s27.aab` (222 MB), sideload APK at `/tmp/qariah-3.1.7-1248-s27.apk` (294 MB). Same auto-derive — matches iOS exactly. Above prior Play floor (1245) ✅.
  - **Three fixes bundled** (commits `560f844`, `0817143`):
    1. `560f844` — Switched `/quran-reflect/v1/posts/feed` reads from user-OAuth to `client_credentials` token (QF enforces a server-side rule that `post.read` only authorizes the call when the bearer came from `client_credentials`, not from `authorization_code`). New helper `services/auth/qfClientCredentials.ts`. Dropped sign-in gate on read (anonymous browsing now works); sign-in remains required for publish/like/comment.
    2. `0817143` — Render only the single top popular verified reflection inline per ayah; when count > 1, append "View N more on QuranReflect" link that openURL's `https://quranreflect.com/?reference={c}:{v}`. Older cut rendered a wall of cards on hot ayat (9 on An-Nisa:6 in live testing).
    3. `0817143` — Flip `showCommunityReflections` default from `true` → `false`. Mirrors translation/transliteration default-off pattern. Persisted-store users with the key already set keep their last choice.
  - **Verified live on Pixel** before upload: An-Nisa:6 rendered ONE altadabbur card + "View 9 more on QuranReflect" link; tap opened Chrome to quranreflect.com with `?reference=4:6` query param.
  - **New TECH_DEBT #99** (originally #97; renumbered after qariah-main's `62977e0` claimed #97 for the ops-console direct-upload constraint)**:** QR's client-side hydration doesn't auto-apply the `?reference=` filter at page load — user lands on QR home feed with a prefilled search bar instead of the verse-filtered view. User accepted "openURL is fine for now" 2026-05-28 as v1 surface; row tracks follow-up (ask QR to fix, or build in-app detail view).
  - **Pending E2E manual walkthrough by user:** install both betas → enable Community Reflections toggle in Mushaf Settings (default off — explicit opt-in) → navigate to a hot ayah (An-Nisa:4-10) → confirm ONE card + "View N more" → tap link → opens QR. If pass: PR + merge + prod cut.
- **TestFlight beta (2026-05-29 republish — Public-Beta icon variant + Community Reflections action-sheet popup + download-in-progress guard):**
  - **iOS internal beta** `3.1.7 (1250)` on `com.qariah.app.beta`, Delivery UUID `36139116-1e7e-47f6-8717-d364a289c91b`. Auto-derived (count 1130 + offset 120 = 1250). Above prior beta `1248` ✅.
  - **iOS public-beta** `3.1.7 (1250)` on `com.qariah.app` (PROD bundle id), Delivery UUID `161c7c26-1eed-4115-9c24-daf95abcd7a8`, archive `Qariah-public-beta-3.1.7-1250.xcarchive`. NEW variant: keeps prod bundle id so it goes through the existing Public Link group, but visually differentiates via purple `#5645a1` "PUBLIC BETA" banded icon (light/dark/tinted) + "Qariah PB" display name. Solves the user-reported "testers can't tell internal-beta from public-beta apart" pain. QF env: prelive (same as internal beta).
  - **Android** `3.1.7 (1250)` on Play `beta` track (Edit ID `04176416824880220206`, release live), AAB at `/tmp/qariah-3.1.7-1250-s27.aab` (222 MB), sideload APK at `/tmp/qariah-3.1.7-1250-s27.apk` (294 MB). Same auto-derive — matches iOS exactly.
  - **Three features bundled** (commit `7dde1fd`):
    1. **Public-Beta icon variant (iOS)** — `scripts/ios-archive.sh` gains `--public-beta` flag (mutex with `--beta` and `--prod-override`). When set, swaps `AppIcon` to purple-banded variant + patches `CFBundleDisplayName` → "Qariah PB", keeps prod bundle id (`com.qariah.app`), uses prelive QF env. Three new icon PNGs at `assets/branding/ios-{light,dark,tinted}-public-beta.png` generated via ImageMagick recipe documented in `assets/branding/README.md` (steps 9-14). EXIT-trap restores prod identity after archive.
    2. **Community Reflections action-sheet popup** — Long-press an ayah in Mushaf → action sheet → new "Community Reflections" row in EXPLORE group (between Theme and WBW), gated on `branding.communityReflectionsProvider && !isRange`. Opens fullscreen popup `CommunityReflectionsContent.tsx` mirroring the Translation/Tafseer pattern: verse badge + Arabic preview (SkiaVersePreview) + section label "N REFLECTIONS" + scrollable list of reflection cards (author + verified check + body + likes/comments) + footer "View all on QuranReflect" link. Same provider seam as the inline list; no new external call shape.
    3. **Single-concurrent-download guard** — `components/screens/TranslationsContent.tsx` `handleDownload` + `handleDownloadTafseer` now check both `downloadingId` and `tafseerDownloadingId`; if either is set, Alert "Download in progress. Please wait until the current download completes before starting another." Prevents the simultaneous-download race users hit when impatiently tapping multiple rows. Will be mirrored as upstream PR to Bayaan.
  - **APK distribution path:** user can share `/tmp/qariah-3.1.7-1250-s27.apk` directly with testers; sideload via `adb install` or via Android's "unknown sources" install flow.
- **Late fix (commit `ed22fb2`):** `V1RestoreModal` success toast now includes the personal-notes count when QF Notes are restored (was silent). `notesRestore.ts` persists `{at, count}` in the flag (was bare timestamp), exposes `getLastNotesRestoreCount()` helper, gains an in-flight singleton promise so the modal + UserStateContext callers don't race. Pure UX correctness — toast text only.
- **Prod publish (2026-05-29, off `qariah-main` HEAD `b143041` post-PR-#45 squash-merge, marketing-version bumped 3.1.7 → 3.1.8 because both betas already shipped at 1250 and the prod build number `1121` would have been rejected by both stores against the same marketing version):**
  - **iOS TestFlight prod** — `3.1.8 (1121)` on `com.qariah.app` (QF prod env), Delivery UUID `46499fe7-839e-4c7e-92ec-580c122c5019`, archive `Qariah-3.1.8-1121.xcarchive`. Target group: Public Link (user assigns in App Store Connect post-processing). Supersedes prior prod `3.1.6 (988)`. New marketing version v3.1.8 tag pushed to `b143041`.
  - **Android Play prod** — `3.1.8 (1251)` on Play `production` track (Edit ID `01348203433576419432`, release live), AAB at `/tmp/qariah-3.1.8-1251-prod.aab` (210 MB), sideload APK at `/tmp/qariah-3.1.8-1251-prod.apk` (250 MB). `BUILD_NUMBER=1251` override per TECH_DEBT #96 (Android beta + prod share `com.qariah.app` package → versionCode 1250 floor from sprint-27 beta uploads → need `>1250`). Supersedes prior prod `3.1.6 (988)`.
- **Sprint 27 close (2026-05-29) — bundled into prod, no follow-up beta cycle:**
  - 3 features shipped: community reflections (inline + popup) + Public-Beta icon + DL guard
  - 1 late fix shipped: notes-count in V1 restore toast
  - 1 upstream Bayaan PR opened: [thebayaan/Bayaan#292](https://github.com/thebayaan/Bayaan/pull/292) (single-concurrent-download guard mirror)
  - DIVERGENCE_LEDGER + CLAUDE.md + retro/handoff + TECH_DEBT all updated this session
  - Branch `sprint-27-qariah-community-reflections-inline` + worktree `~/claude/qariah-v2-sprint-27/` scheduled for deletion at this close-out commit

### Sprint 26 — Upstream absorption (timestamps R2 mirror) + CI/CD hardening + RFC adoption
- **Status:** Closed 2026-05-25 — PR [omar-zarka/qariah-v2#42](https://github.com/omar-zarka/qariah-v2/pull/42) squash-merged at `cf958b1`.
- **Branch:** `sprint-26-qariah-upstream-absorption` (merged + deleted upstream)
- **Worktree:** `~/claude/qariah-v2-sprint-26/`
- **Kickoff:** 2026-05-24
- **Story IDs:** S26.0 (upstream absorption), S26.2 (TECH_DEBT cleanup), S26.5 (boot-gate), S26.6 (TF beta + AAB); CI-1..5 (branch protection, fastlane supply, release cadence, cron audit, claude-review enhancements); S26.RFC14 + S26.RFC15 (Qariah-side adoption + Bayaan upstream PRs #285 + #286); S26.Audio (5-option analysis planning doc); S26.7 dual-emulator screenshots; mid-sprint Listen-tab rearrangement + "Full Quran" label + dark-logo fix per user direction. Post-close adds: `46cc59c` homeRowConfig duplicate-key fix, `93821ea` bundled-timings restoration, `d219992` My Uploads gate + Publish Reflection auth gate, `bfc2a18` logo refresh from sage-baked master, `32e3955` Full Quran translation-reciter row sort, `6655d0d` auth-loading guard.
- **TestFlight beta:** iOS `3.1.6 (1106)` (KNOWN-STALE — superseded by `1108` and `1113`).
- **TestFlight prod (2026-05-25, post-PR-#42-merge):** iOS `3.1.6 (988)` on `com.qariah.app` (QF prod env), Delivery UUID `75956abc-2b3a-4f89-9fc1-526879d915db`. Target group: External Testing → Public Link (manual route in App Store Connect post-upload). Superseded same-day by iOS `3.1.6 (992)` archive (see `~/Library/Developer/Xcode/Archives/2026-05-25/Qariah-3.1.6-992.xcarchive`).
- **Android prod AAB (2026-05-25):** `3.1.6 (992)` published to Play `beta` track 10:59 via `scripts/android-upload-play.sh` (initial `988` superseded same-day; `992` upload to beta failed commit with "rollout does not allow existing users to upgrade" — Play beta track had higher versionCodes from s26 betas `1106/1108/1113`). **Public beta now live:** `3.1.6 (1115)` (manual versionCode bump to leapfrog above 1113), Edit ID `08225672717410088953`, audit row in `build/last-play-upload.ndjson`. AAB at `/tmp/qariah-3.1.6-1115-beta.aab` (222 MB); sideload APK at `/tmp/qariah-3.1.6-1115-beta.apk` (294 MB). Built from qariah-main HEAD `35ffd9f` with manual `versionCode` override (override discarded post-upload — version is derived from `git rev-list --count HEAD` for normal builds).
- **2026-05-27 republish (post-fix, per `docs/operations/version-numbering.md`):** the s26 betas listed above all carried the duplicate-`homeRowConfig` shadowing bug in `config/branding.js` (fix `46cc59c` landed via PR #42 merge `cf958b1` but no beta was re-cut after merge). Republished both lanes from `qariah-main @ 93b17ce` with fresh marketing version `v3.1.7`:
  - **iOS beta** `3.1.7 (995)` on `com.qariah.app.beta`, Delivery UUID `79520179-9a09-4813-81fa-380edffda132`, archive `Qariah-beta-3.1.7-995.xcarchive`. Auto-derived build number (no override) — fresh `(bundle_id, marketing_version)` train sidesteps Sprint 26's 1106 ceiling on `3.1.6`.
  - **Android beta** `3.1.7 (1116)` to Play `beta` track, Edit ID `00716616825374782425`, AAB at `/tmp/qariah-3.1.7-1116-beta.aab`. Required `BUILD_NUMBER=1116` override because Play tracks `versionCode` globally per package name (regardless of `versionName`) — 1115 floor from above. **Android Play floor is now 1116** for any future archive on `com.qariah.app`. Documented as the sanctioned Android-only override pattern in `docs/operations/version-numbering.md`.

### Sprint 25 — Upstream maintenance + carryover cleanup
- **Status:** Closed 2026-05-24 — autonomous same-day kickoff + close; PR [omar-zarka/qariah-v2#41](https://github.com/omar-zarka/qariah-v2/pull/41) open against `qariah-main`.
- **Branch:** `sprint-25-qariah-upstream-chores-and-cleanup`
- **Worktree:** `~/claude/qariah-v2-sprint-25/`
- **Kickoff:** 2026-05-24
- **Story IDs:** S25.1 (RFC-014 doc PR), S25.2 (`qariahListenTabTopGrid` → `branding.listenTabTopComponent`), S25.3 (verify-version-sync ShareExtension widen), S25.4 (Bayaan RecentReciterCard short-track chore), S25.5 (expo/expo POST_NOTIFICATIONS for background-playback chore), S25.6 (Bayaan expo-media-library dead-plugin cleanup chore), S25.7 (Bayaan top-level const-array → `getX()` refactor chore), S25.8 conditional TF beta + AAB only if S25.2 lands non-trivial app code.
- **File footprint (claimed at kickoff):**
  - `config/branding.{js,d.ts}` (S25.2 add `listenTabTopComponent` lazy require)
  - `config/featureFlags.ts` (S25.2 delete `qariahListenTabTopGrid` flag)
  - `components/RecitersView.tsx` (S25.2 remove flag-gated branch; consume seam at upstream slot)
  - `scripts/verify-version-sync.js` + `ios/ShareExtension/Info.plist` (S25.3 widen + auto-patch)
  - `planning/rfc-014-player-scroll-strategy-seam.md` (S25.1 source for upstream PR — already exists)
  - Governance: `planning/sprint-25-plan.md`, `planning/handoffs/handoff-sprint-25.md`, `planning/retro-sprint-25.md`, `DIVERGENCE_LEDGER.md`, `TECH_DEBT.md`, `CLAUDE.md`, `HANDOFF.md`, `planning/ACTIVE_SPRINTS.md`.
  - Bayaan tree: `docs/rfcs/014-*.md` (S25.1), `components/cards/RecentReciterCard.tsx` (S25.4), `scripts/verify-version-sync.js` + `ios/ShareExtension/Info.plist` (S25.3 mirror), `app.config.ts` + `package.json` + `AndroidManifest.xml` (S25.6), `data/onboardingPages.ts` + `data/systemPlaylists.ts` + `app/(tabs)/(d.settings)/credits.tsx` (S25.7).
  - expo/expo tree: `packages/expo-audio/plugin/src/withAudio.ts` (S25.5).
- **External-state-write claims:**
  - **No R2 catalog mutation. No ops-console write.**
  - **iOS TestFlight beta — ✅ shipped.** `3.1.6 (989)` on `com.qariah.app.beta` (Delivery UUID `7b171383-5b00-47ea-9ab9-4e3429a30607`, archive `Qariah-beta-3.1.6-989.xcarchive`). Build number bumped 988 → 989 after the close-out governance commit `835297e` advanced `git rev-list --count HEAD`; archive ran post-commit.
  - **Android AAB — ✅ built locally.** versionCode 988 at `/tmp/qariah-3.1.6-988-s25.aab` (222 MB) + sideload APK `/tmp/qariah-3.1.6-988-s25.apk` (294 MB). Built before the close-out commit so stays at 988; iOS 989 vs Android 988 is a 1-commit drift, expected. Play upload pending user.
  - Android Play prod track: prod AAB `3.1.6 (986)` from 2026-05-24 prod cut is in user's hands for upload; this sprint's 988 is a sprint-branch beta build.
  - **Upstream PR queue (5 NEW + 2 merged):** S25.1 [#279](https://github.com/thebayaan/Bayaan/pull/279), S25.3 mirror [#280](https://github.com/thebayaan/Bayaan/pull/280), S25.4 [#281](https://github.com/thebayaan/Bayaan/pull/281), S25.6 [#282](https://github.com/thebayaan/Bayaan/pull/282), S25.7 [#283](https://github.com/thebayaan/Bayaan/pull/283). S25.5 (expo/expo POST_NOTIFICATIONS) deferred — see retro + TECH_DEBT #83. Pre-sprint #275 + #277 merged by Osman 2026-05-24.
- **Reserved counters (consumed):**
  - TECH_DEBT: #79 REPORTED (#283), #82 REPORTED (#282), #83 OPEN (S25.5 deferred), #84 REPORTED (#281), #85 RESOLVED (S25.3) + REPORTED upstream (#280), #86 REPORTED (#279). #87 NEW opened (credits.tsx JSX literals follow-up).
  - DIVERGENCE_LEDGER: 4 rows added under "2026-05-24 — Sprint 25" section.
  - DATA_VERSION: no bump. Marketing version stays at 3.1.6.
- **Collision check (hard-rule #14):** zero other Active/Closing sprints. Live R2 untouched. TF + Play slots uncontested. Upstream PRs from this sprint touch different files than the 2 pre-sprint in-flight (#275, #277 — now merged). No collision.
- **Result:** 7 of 8 in-scope stories landed (1 deferred with explicit reasoning). Boot-gate: tsc + branding-conformance + iOS Release archive + Android signed AAB ✅. Sprint 24's full upstream-chore carryover queue cleared. RFC-014 doc-only PR + 2 Qariah-side hot-file divergences retired or resolved.

---

### Sprint 24 — Android backgrounding audio (FB-1) + upstream cleanup + Play unblock
- **Status:** Closed 2026-05-24 — autonomous overnight close; PR open against `qariah-main`.
- **Branch:** `sprint-24-qariah-android-bg-audio-and-upstream-cleanup`
- **Worktree:** `~/claude/qariah-v2-sprint-24/`
- **Kickoff:** 2026-05-23
- **Story IDs:** S24.0 (AD_ID hardening), S24.1 (FB-1 Android bg audio — POST_NOTIFICATIONS), S24.2 (FB-4 Continue Listening 0m → 20s / em-dash), S24.3 (upstream/develop merge — #266/#267/#268/#269/#270/#271/#272/#274/#276), S24.4 (RFC-013 retire to branding.initialPlayerVerseKey, TECH_DEBT #77 closed), S24.5 (delete dead SENTRY_IGNORED_ERROR_SUBSTRINGS, TECH_DEBT #74 closed), S24.6 (TestFlight beta + AAB), S24.7 stretch deferred to Sprint 25.
- **File footprint:**
  - `android/app/src/main/AndroidManifest.xml`, `withRemoveAdIdPermission.js`, `withAndroidNotificationPermission.js`, `app.config.ts`
  - `services/audio/ExpoAudioProvider.tsx`
  - `components/cards/RecentReciterCard.tsx`
  - 28 file-level merge conflicts hand-resolved across `components/`, `app/`, `config/`, `scripts/`
  - `components/player/v2/PlayerContent/QuranView/index.tsx` reverted to upstream verbatim
  - `config/branding.js` (added `initialPlayerVerseKey`, removed duplicate `homeRowConfig` key from auto-merge)
  - `app/_layout.tsx` (Sentry stopgap removed)
  - Governance: `planning/sprint-24-plan.md`, `planning/handoffs/handoff-sprint-24.md`, `planning/retro-sprint-24.md`, `DIVERGENCE_LEDGER.md`, `TECH_DEBT.md`, `CLAUDE.md`, `HANDOFF.md`, `planning/ACTIVE_SPRINTS.md`
- **External-state-write claims:**
  - **iOS TestFlight beta — ✅ shipped.** `3.1.6 (1065)` on `com.qariah.app.beta`, uploaded 2026-05-24T12:08:58Z (Delivery UUID `bad1bebf-452c-44db-980c-c3f31f4dd5c9`, SHA `5aea8cb`). **+follow-on TF `3.1.6 (1068)` on 2026-05-24 for partial-ayah regression fix (commits `56f77de` + `5331148` on the same PR #40).** S24.4's wholesale upstream-take of QuranView (RFC-013) dropped Sprint 23's two-piece scroll-handler workaround; re-applied. RFC-014 drafted (`planning/rfc-014-player-scroll-strategy-seam.md`). TECH_DEBT #86 tracks the seam lifecycle.
  - **Android AAB — built locally, Play upload pending user.** `/tmp/qariah-3.1.6-1065-s24.aab` (223 MB) + sideload APK `/tmp/qariah-3.1.6-1065-s24.apk` (294 MB). versionCode 1065. AAB contains POST_NOTIFICATIONS + lacks AD_ID per pre-flight `strings` check. Requires user to click "No, does not use AD_ID" in Play Console first.
  - **No R2 catalog mutation. No ops-console write.**
  - No new upstream Bayaan PRs (S24.7 stretch deferred).
- **Reserved counters:**
  - DIVERGENCE_LEDGER: new "2026-05-24 — Sprint 24" section (8 rows).
  - TECH_DEBT: #29 + #74 + #77 closed; #83 (expo POST_NOTIFICATIONS upstream chore PR) + #84 (RecentReciterCard upstream chore PR) + #85 (Share Extension version-sync widening) opened.
  - DATA_VERSION: no bump.
- **Collision check (hard-rule #14):** no other Active/Closing sprints; live R2 settled at v12; TestFlight slot uncontested. No collision.
- **Result:** all 7 in-scope stories landed. Boot-gate: tsc + branding-conformance + iOS Release archive + Android signed AAB ✅; real-device launch deferred to Greta's morning TF check against `3.1.6 (1065)`.

### Sprint 23 — Upstream-RFC absorption + cold-start stabilization + post-close addendum
- **Status:** Closed — merged via PR [#38](https://github.com/omar-zarka/qariah-v2/pull/38) on 2026-05-23 after Greta verification ✅ of the partial-ayah seek fix on emulator against beta `3.1.6 (1036)`. Original close 2026-05-22 (autonomous run); **post-close addendum 2026-05-22 evening → 2026-05-23** (Greta partial-ayah fix + fresh-eyes divergence audit + 4-agent batch).
- **Branch:** `sprint-23-qariah-upstream-rfc-absorption`
- **Worktree:** `~/claude/qariah-v2-sprint-23/`
- **Kickoff:** 2026-05-22
- **Story IDs:** S23.1 (upstream sync), S23.2 (postsRestore red-toast fix), S23.3 (RFC-011 flag retirement), S23.4 (TECH_DEBT #72 XJ silhouette), S23.5–S23.9 (upstream PRs #263/#265/#266/#267/#268), S23.10 (partial-ayah seek fix, addendum), S23.11 (RNS iOS 26.5 patch, addendum), S23.12 (auth-trace toast cleanup, addendum), S23.13 (S22.2 PlayerSheet routing fix, addendum)
- **File footprint:** `config/featureFlags.ts`, `config/branding.{js,d.ts}`, `components/hero/*`, `services/userState/postsRestore.ts`, `assets/country-shapes/XJ.ts`, `.github/workflows/branding-conformance.yml`, plus addendum: `components/player/v2/PlayerContent/QuranView/index.tsx`, `patches/react-native-screens+4.23.0.patch`, `services/auth/AuthContext.tsx`, `services/auth/qfOAuth.ts`, `components/browse/BrowseReciters.tsx`, governance docs.
- **External-state-write claims:**
  - iOS TestFlight beta (original) — ✅ shipped `3.1.6 (1027)` on `com.qariah.app.beta`, 2026-05-22 (Delivery UUID `99ca8762-4b8d-40ea-a872-ed82a7f6f4ec`).
  - **iOS TestFlight beta (addendum) — ✅ shipped `3.1.6 (1036)` on `com.qariah.app.beta`, 2026-05-23 (Delivery UUID `ff09dc76-efeb-4b55-b1f0-dc2f7897aeae`, SHA `4aa0dc3`).** Greta tests this build.
  - Android Play internal-testing AAB — built `app-release.aab` (versionCode 1027); addendum bumps to ~1036. All Play uploads blocked on TECH_DEBT #29 Play Console upload-key reset (expected 2026-05-23). Upload newest once unblocked.
  - Upstream PRs (original): #263 (RFC-010, updated → mergeable), #265 (RFC-012 doc, fixed), #266 (RFC-008 code, NEW), #267 (RFC-009 code, NEW), #268 (RFC-012 v1 code, NEW).
  - **Upstream PRs (addendum): #269 (RFC-013, NEW), #270 (brand-string sweep, NEW), #271 (reviewUtils, NEW), #272 (CollectionOptionsSheet await race, NEW), #273 (useMushafFontMgr race, NEW), #274 (BrowseGrid bottomInset, NEW), #275 (ListRenderItemInfo narrowing, NEW), #276 (paletteForKey helper, NEW).** 8 net-new upstream PRs from the addendum. Open Qariah-authored PRs against `thebayaan/Bayaan`: **10** (the above plus the 3 from original close still open).
  - Qariah PR #39 (RFC-012 ledger row correction from audit Agent #2 — clean negative finding).
  - No R2 catalog mutation. No ops-console write.
- **Reserved counters:** TECH_DEBT #40 + #72 closed (original); #73–#77 opened (addendum). DIVERGENCE_LEDGER "2026-05-22 — Sprint 23" section (8 rows) + "2026-05-23 — Sprint 23 post-close addendum" section (7 rows + post-merge cleanup queue). No DATA_VERSION bump.
- **Collision check (hard-rule #14):** no other Active/Closing sprints. Live R2 untouched. TestFlight beta slot — Sprint 23 owned both the original (1027) and addendum (1036) uploads consecutively, no collision. Upstream PR queue — 7 new PRs landed against `thebayaan/Bayaan` from 4 parallel agents, each in its own git worktree per hard-rule #10 (no two agents touched the same Bayaan file).
- **Result:** all 9 original stories + 4 addendum stories landed. Original close boot-gate green; addendum boot-gate: `tsc --noEmit` ✅, branding-conformance ✅, iOS Release archive ✅ (build 1036 uploaded). **Greta sim verification of S23.10 partial-ayah fix ✅ confirmed on emulator 2026-05-23** against beta `3.1.6 (1036)`. See [`planning/retro-sprint-23.md`](./retro-sprint-23.md) + [`planning/handoffs/handoff-sprint-23.md`](./handoffs/handoff-sprint-23.md) for both original + addendum sections.

---

### Sprint 22 — Browse-by-Surah ayah-range + Mushaf navigation
- **Status:** Closed — merged via PR [#37](https://github.com/omar-zarka/qariah-v2/pull/37) on 2026-05-22 (squash-merge `8a06191`). `v3.1.6` tag re-created on the merge commit + pushed. Worktree removed at Sprint 23 kickoff.
- **Branch:** `sprint-22-qariah-ayah-range-and-mushaf-nav`
- **Worktree:** `~/claude/qariah-v2-sprint-22/`
- **Kickoff:** 2026-05-22
- **Story IDs:** S22.1 (ayah-range row), S22.2 (Mushaf nav on recitation tap)
- **File footprint:** `components/browse/BrowseReciters.tsx` (both stories) + governance docs.
- **External-state-write claims:**
  - iOS TestFlight beta — ✅ **shipped** `3.1.6 (982)` on `com.qariah.app.beta` (Delivery UUID `14425a39-d551-40df-be3b-a71bd8c84b19`). Marketing bumped 3.1.5 → 3.1.6 (`v3.1.6` tag) — squash-merge of Sprint 21 dropped `git rev-list --count` below the last beta `3.1.5 (1016)`.
  - Android Play internal-testing AAB — built (`app-release.aab`, versionCode 977); upload blocked on the Play Console upload-key reset (TECH_DEBT #29), expected to clear 2026-05-23.
  - No R2 catalog mutation. No upstream PR.
- **Reserved counters:** no TECH_DEBT rows opened; DIVERGENCE_LEDGER evolves the S21.U1 row; no DATA_VERSION bump.
- **Collision check (hard-rule #14):** no other Active/Closing sprints. Live R2 untouched. No collision.
- **Result:** both stories landed in 1 feature commit. Boot-gate green both platforms; both stories verified on Android. See [`planning/retro-sprint-22.md`](./retro-sprint-22.md) + [`planning/handoffs/handoff-sprint-22.md`](./handoffs/handoff-sprint-22.md).

---

### Sprint 21 — User-feedback round (TF 979) + community notes + maintenance + composable-filter RFC
- **Status:** Closed — merged via PR [#35](https://github.com/omar-zarka/qariah-v2/pull/35) on 2026-05-22. All 8 stories landed.
- **Branch:** `sprint-21-qariah-userfb-and-community-notes`
- **Worktree:** `~/claude/qariah-v2-sprint-21/`
- **Kickoff:** 2026-05-19
- **Story IDs:** S21.U1, S21.U2, S21.U3, S21.U4, S21.U5, S21.5, S21.6, S21.7, S21.8 (conditional)
- **File footprint (claimed at kickoff):**
  - `components/browse/BrowseSurahs.tsx` + `BrowseReciters.tsx` (S21.U1 surah-tap surgical fix)
  - `components/VerseActionsSheet.tsx` + `VerseNoteSheet.tsx` (or new community-reflections sheet) (S21.U2)
  - `services/userState/communityReflections.ts` (NEW — SDK wrapper over `quranReflect.v1.posts`) (S21.U2)
  - `assets/country-shapes/*.ts` (S21.U3 — add PS if mapsicon provides; possibly others)
  - `components/RecitersView.tsx` + `config/branding.js` (S21.U4 — "Explore by" → "Browse by" strings)
  - `planning/rfc-NNN-composable-search-filters.md` (NEW — S21.U5)
  - `TECH_DEBT.md`, `DIVERGENCE_LEDGER.md`, `CLAUDE.md`, `HANDOFF.md`, `planning/handoffs/handoff-sprint-21.md`, `planning/retro-sprint-21.md`
  - `Podfile.lock` or `package.json` scripts (S21.6 — depending on root-cause)
- **External-state-write claims:**
  - TestFlight beta build at close (successor to `3.1.5 (979)` on `com.qariah.app.beta`)
  - Bayaan RFC PR (S21.U5 — new branch, NEW target)
  - Bayaan #251 re-ping conditional (≥7 days since 2026-05-17; fires earliest 2026-05-24)
  - **No R2 catalog mutation planned.**
- **Reserved counters:**
  - TECH_DEBT rows: #47 (close — upstream merged 2026-05-19), #60 (close — country silhouette gap-fill), #72 + #73 reserved for new rows opened this sprint
  - DIVERGENCE_LEDGER: 1–3 new rows under "2026-05-19 — Sprint 21" section
  - DATA_VERSION: no bump
- **TestFlight beta:** pending sprint-PR merge, then beta upload.
- **Collision check (hard-rule #14):** no other Active sprints. Live R2 settled at v12 (no Sprint-21 catalog writes). TestFlight bundle slot free. Upstream PR queue: 1 NEW target opened (S21.U5 RFC = PR [thebayaan/Bayaan#265](https://github.com/thebayaan/Bayaan/pull/265)); 3 prior Qariah-authored PRs absorbed (#244 / #251 / #255). No collision.
- **Result:** all 8 stories landed. 4 TECH_DEBT closed (#39 + #47 + #48 via upstream merges; #60 country silhouette gap-fill). 1 new TECH_DEBT (#72 XJ silhouette bbox-crop). See [`planning/retro-sprint-21.md`](./retro-sprint-21.md) + [`planning/handoffs/handoff-sprint-21.md`](./handoffs/handoff-sprint-21.md).

### Sprint 20 — Ayah-range UI + Android safe-zone fix + onboarding copy
- **Status:** Closed 2026-05-19 — PR [#34](https://github.com/omar-zarka/qariah-v2/pull/34) merged.
- **Branch:** `sprint-20-qariah-ayah-range-and-android-icons` (deleted post-merge)
- **Worktree:** `~/claude/qariah-v2-sprint-20/` (removed at S21 kickoff)
- **Kickoff:** 2026-05-18
- **Story IDs:** S20.1a–d, S20.2a–d
- **File footprint:**
  - `services/dataService.ts` (`getSurahMetadataSync` + `formatAyahRange` helpers; URL builder unchanged after S20.1c probe-then-revert)
  - `components/SurahItem.tsx` + `components/cards/SurahCard.tsx` (ayah-range suffix)
  - `components/player/v2/PlayerContent/TrackInfo.tsx` (now-playing ayah-range subtitle)
  - `assets/branding/{adaptive-icon,splash-icon,splash-icon-dark}.png` (regen 70%→55% / 50%→30%)
  - `assets/branding/README.md` (recipe + safe-zone math comments)
  - `android/app/src/main/res/{mipmap-*,drawable-*}` (via `expo prebuild`)
  - `data/onboardingPages.ts` + `app/onboarding/index.tsx` (S20.2b/c/d copy)
- **External-state-write claims (settled):**
  - **No R2 catalog mutation** (S20.1c URL-builder branch reverted after audit showed 326/326 partials at legacy unsuffixed path)
  - TestFlight beta `3.1.5 (979)` on `com.qariah.app.beta` (uploaded 2026-05-18)
- **Reserved counters (consumed):**
  - TECH_DEBT #69 closed; #70 + #71 opened
  - DIVERGENCE_LEDGER: new "2026-05-18 Sprint 20" section
  - DATA_VERSION: no bump (no catalog write)
- **TestFlight beta:** `3.1.5 (979)` on `com.qariah.app.beta` (Delivery UUID `ebff53bf-bdad-424b-b353-e0f620f37a51`).

### Sprint 19 — Browse-by V1 redesign + Bucket A tech-debt sweep
- **Status:** Closed 2026-05-18 — PR [#26](https://github.com/omar-zarka/qariah-v2/pull/26) merged.
- **Branch:** `sprint-19-listen-tab-top-browse-by`
- **Worktree:** `~/claude/qariah-v2-sprint-19/` (pruneable; user-managed)
- **Kickoff:** 2026-05-17
- **Story IDs:** S19.1–S19.6
- **File footprint:**
  - `components/hero/ListenTabTopGrid.tsx`
  - `components/cards/SurahPill.tsx` (deletion)
  - `scripts/apply-reciter-metadata.ts`
  - `scripts/backfill-catalog-slugs.ts` (new)
  - `assets/data/catalog.json`
  - `services/dataService.ts` (DATA_VERSION 7 → 8)
  - `DIVERGENCE_LEDGER.md`
  - `TECH_DEBT.md`
  - `CLAUDE.md` "Last updated"
- **External-state-write claims:**
  - R2 catalog v7 → v8 (slug backfill, write via `mutateCatalog` chokepoint)
  - Ops-console PR [omar-zarka/qariah-ops-console#1](https://github.com/omar-zarka/qariah-ops-console/pull/1) — slug-emit fallback
  - GH issue [quran/api-js#59](https://github.com/quran/api-js/issues/59)
  - Bayaan PR [#251](https://github.com/thebayaan/Bayaan/pull/251) — Tier 2 grouped ping
- **Reserved counters:**
  - TECH_DEBT rows #58, #62, #67, #68 (close)
  - No new DIVERGENCE_LEDGER rows
  - DATA_VERSION 7 → 8
- **TestFlight beta:** `3.1.4 (975)` on `com.qariah.app.beta` (Delivery UUID `062210bb-151a-4571-8885-2f2436ae9148`)

### Sprint 19 — Off-sprint patch (v1 recitations is_full/range backfill + ops console UI + photo cache-bust)
- **Status:** Closed 2026-05-18 — landed directly on `qariah-main` (no PR; off-sprint exception path).
- **Branch:** `qariah-main` (direct)
- **Kickoff:** 2026-05-18
- **File footprint:** `data/reciterData.ts`, `services/dataService.ts` (DATA_VERSION 7 → 8 — **collision with main S19 sprint, same number reserved**), `assets/data/catalog.json`, 7 new scripts.
- **External-state-write claims:**
  - R2 catalog v9 → v10 (surah_metadata backfill bundle) → v11 (photo cache-bust)
  - Ops-console: photo cache-bust, single-upload modal
- **Collision case study:** between v11 (slug backfill from S19 main) and v12 (off-sprint bundle), R2 live state was inconsistent for ~30 min. Recovered via 3-way merge of catalog JSON, but live R2 had stale slug data during the window. **Root cause:** off-sprint patch pushed its R2 bundle without re-pulling main + checking that S19's pending v8 → v11 chain wasn't in flight. **Standing rule:** before any R2 write, verify `qariah-main` HEAD matches the base your branch was cut from, OR confirm no other active sprint's external-state-write claim overlaps. Codified in `qariah-post-sprint` Step 14 pre-flight.

---

## How to register a new sprint

Run `/qariah-sprint-kickoff`. Step 0 reads this file before any other action. Step 5 appends the new sprint's row to **Active**.

## How to close a sprint

Run `/qariah-post-sprint`. Step 14 (TestFlight publish) runs the external-state HEAD-check against this file first; Step 13 (handoff) moves the sprint's row from **Closing** to **Closed (last 30 days)** after the PR merges. Rows older than 30 days are pruned at the next sprint kickoff to keep the file readable.
