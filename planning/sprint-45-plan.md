# Sprint 45 — Pre-Pass-B foundation

**Kickoff 2026-10-12.** Autonomous run through `qariah-sprint-run`. Branch `sprint-45-qariah-pre-pass-b`,
worktree `.claude/worktrees/loving-chatelet-dbeb8c` (the session worktree), base `qariah-main @ 2cc50ea6`.
Sprint 44 was the exploratory alpha on `qariah/one-player-alpha`, which never merges.

## GATE 1 (owner, 2026-10-12)

- **Scope:** the full carryover from `HANDOFF.md`, except Pass B (#240) and Pass C (#242).
- **Upstream posts:** "run the RFC by me before posting to Bayaan". The sprint applies this to EVERY Bayaan
  post: RFCs, the #237/#235/#218 PRs and the reply on Bayaan #315. The sprint writes drafts only. The owner
  reads them at GATE 2. Nothing goes upstream from this run.
- **TECH_DEBT #245:** adopt Bayaan's sync engine with a Qariah-run BFF, at a Pass D absorption after upstream
  merges `feature/qf-integration`. No sync work in this sprint beyond #244.
- **TECH_DEBT #249:** hold both drafts (`feat/qf-bff-base`, RFC-022). Post `feat/qf-bff-base` when the #245
  work starts. **Superseded the same day:** a parallel session posted both on 2026-10-12, as Bayaan
  [#362](https://github.com/thebayaan/Bayaan/pull/362) (`qfBffBase`) and [#363](https://github.com/thebayaan/Bayaan/pull/363)
  (RFC-022). The #249 row on `qariah-main` says POSTED. This sprint posted nothing.
- **Publish:** internal TestFlight beta + Play internal track. Android 2027 is in Play production at 40%, so
  the internal track no longer carries the soak.

## Goal

Land every change that Pass B (#240) waits for — the ANR v2 port, Pass A, the hot-file extraction and the
player set — together with the QF sign-in fixes and the Phase 4 cleanup, on one verified internal beta.

## Kickoff findings

- No sprint is `Active`. #284 (S43) and #280 are `Closing` and CONFLICTING. No overlap on external state.
- `upstream/develop` is 557 commits ahead. Trial merges on 2026-10-12 into `2cc50ea6`:
  `8504298b` (Pass A) = **33** conflicting files; `fca03eed` (Pass B) = **47**.
- PR #507 conflicts only in `DIVERGENCE_LEDGER.md` and `TECH_DEBT.md`. PR #425 conflicts only in
  `TECH_DEBT.md`. PR #471 is MERGEABLE. PR #424 is CLOSED by owner decision (rewrite it in this sprint).
- Loop queue: #558 only (1 SIGSEGV on 1717, an itel device, no Evidence block) — held.
- Devices: no Pixel attached on 2026-10-12. Android gates run on the `qariah_pixel_7` emulator unless the
  Pixel is attached. iOS: Xcode 26.6, simulators iOS 18.2 / 18.4 / 18.6 / 26.5. Disk: 92 GB free.

## Stories (in dependency order)

### S45.1 — Land PR #507 (ANR v2 port, hard-rule #16) and PR #471
- [x] **Done:** `cde7a184` (#507) + `d4b1b381` (#471). One `boot_splash_flag_resolved` emission. Tier 2: PASS at `c6f9e440` (release boot gate, both platforms).
- Merge `origin/qariah/anr-hotfix-v2-main-port` into the sprint branch with a merge commit. Resolve the
  `DIVERGENCE_LEDGER.md` and `TECH_DEBT.md` conflicts by keeping both sides' rows.
- Merge `origin/qariah/boot-splash-flag-telemetry` (#471). If #507 already emits `boot_splash_flag_resolved`
  as an event, keep one copy only.
- **Acceptance:** tsc 0, Jest green, the #507 test set green. `nonblocking_splash_v2` reads the same flag key
  and the same `$app_build` targeting as the hotfix line. The Tier-2 boot gate at close covers both PRs.

### S45.2 — Pass A: absorb `upstream/develop` up to `8504298b` (TECH_DEBT #226)
- [x] **Done:** merge commit `817bc20b` (34 files conflicted); ledger + TECH_DEBT `214c0933`. `8504298b` is an ancestor of HEAD.
- `git merge 8504298b` (a merge commit, never squash, S41). Resolve the 33 conflicts. Follow
  `planning/upstream-absorption-carplay-widgets-plan.md` §5 and the absorption policy in
  `planning/simplify-divergence-review-2026-10-12.md` §3b: take upstream for format-only hunks,
  `store/verseAnnotationsStore.ts` and the RFC-018 reflections components.
- RFC-018: map Qariah's `AyahReflection` provider onto upstream's `CommunityReflectionsProvider`, wire
  `ayahCommunityReflectionsComponent`, take the `mushafSettingsStore` persist v17 migration, keep ONE toggle.
- Restore `keyboardShouldPersistTaps` in `BrowseReciters.tsx` (Bayaan #298).
- After the merge: grep merged config objects for duplicate keys (S23/S26). Diff each wholesale-taken file
  against the Qariah commit log and re-apply dropped Qariah pieces (S24 rule #4).
- **Acceptance:** tsc 0, Jest green, branding lint green, prettier clean with the pinned binary.
  `git merge-base --is-ancestor 8504298b HEAD`. Ledger rows for RFC-018 + #292/#298 marked "Upstream merged".

### S45.3 — Player set: #227, #424 rewrite, #425, #237
- [x] **Done:** #227 `55405337` + `bcf5200a`; #424 rewrite `0daa40d1`; #425 `70cf5383`; #237 `ef9c53ff`; plus `8c13a7a2`, `4a2f2a9d`. `04-mini-player-close` deleted.
- **#227:** remove the mini-player ✕ and `playerStore.stop()` from `MiniPlayer` + `FloatingPlayer` (port
  `d27aa0b2` + `67741e1f` from PR #284; Pass A may already resolve part of it toward upstream).
- **#424 (rewrite, TECH_DEBT #235):** Settings → Clear cache stops audio first. `cleanup()` pauses the player
  itself; it does not call `playerStore.stop()`.
- **#425:** adopt the early-play-tap wait (TECH_DEBT #218 part 5). Adjust test E3, which calls `stop()`.
- **#237:** `removeFromQueue` clears `trackLoading` and sets `playback.state` after a successful reload;
  the autoplay check does not read `'loading'`. Add a Jest regression test.
- **Acceptance:** no `mini-player-close` testID and no `stop()` caller; Jest regressions for #237, #424 and
  #425 green; the Maestro flow `04-mini-player-close` is retired or rewritten.

### S45.4 — Move Qariah code out of the hot upstream files (TECH_DEBT #243)
- [x] **Done:** `a324f979`, `fba10d0b`, `c7c1b437`, `3c6b217a`. About 2,410 → about 1,028 Qariah lines; event names unchanged. The `appBoot.ts` item moves to #240.
- `app/_layout.tsx` → `services/diagnostics/qariahSentryOptions.ts` + `<QariahRootEffects/>`.
- `services/analytics/{events,AnalyticsService}.ts` → `services/analytics/qariahEvents.ts` through
  `captureDiagnosticEvent`.
- `services/AppInitializer.ts`: upstream `registerService` blocks byte-identical; one Qariah skip-list block.
- `ReciterProfile.tsx` stall watchdog → `hooks/useContentReadyWatchdog.ts`; update the triage matchers for the
  new event name. Keep the "DO NOT DROP" single-tab gate.
- **Acceptance:** `git diff 8504298b -- app/_layout.tsx services/AppInitializer.ts` shrinks; every Sentry,
  PostHog and boot event name is unchanged (or the matchers change with it); tsc 0, Jest green.

### S45.5 — QF sign-in fixes H1, H3, M1, M2, M4 (TECH_DEBT #244)
- [x] **Done:** merge `a4404a3e` (+ `e7bdfa16`, `c8282180`). First `qfOAuth` and `syncQueue` tests. Follow-ups #250, #251, #255, #256.
- H1 single-flight `refreshAccessToken`; H3 reflection without `qfNoteId`; M1 clear tokens only on 400/401;
  M2 a 401 after a refresh does not mark queued writes permanent; M4 sign-out clears the previous account's
  notes, queue and restore flags. Source: `planning/audit-qf-signin-userdata-2026-10-12.md` §5.
- **Acceptance:** first `qfOAuth` and `syncQueue` Jest tests cover each fix; tsc 0.

### S45.6 — Phase 4 cleanup (TECH_DEBT #229, #230, #231, #232, #234, #246)
- [x] **Done:** #229 (already `fef54bf0`), #230 `3a11aac4` (7 of 8 flags), #231 + #232 `75e4c326`, #234 `b15fbae8` + `9e123087`, #246 `0f5729de` + `9de9a3f2`. #233 carries.
- #229 remove `qfAuth`, `qfUserStateSync`, `ayahFollowAlong`. #230 remove each `qariah*Row` flag that does
  nothing (`RecitersView.tsx` stays a small diff). #231 remove `expo-auth-session`. #232 pin
  `react-native-mmkv` to `4.2.0`. #234 one Google Play token helper + a review date per probe.
  #246 scripts use `scripts/lib/triage-common.mjs` + new Sentry / PostHog client helpers.
- #233 carries forward: no `qariah-main` build is in production yet.
- **Acceptance:** tsc 0, Jest green, `node --test` script tests green, `npm ci` clean, the patch applies.

### S45.7 — Upstream drafts (owner reviews at GATE 2; nothing is posted)
- [x] **Done:** `planning/upstream-drafts/sprint-45/` + local branches `upstream-draft/s45-{237,235,218}`. Not pushed.
- Draft Bayaan PRs for #237 (+ the reply on Bayaan #315), #235 (Clear cache) and #218 (boot order). Write each
  PR text to `planning/upstream-drafts/` and prepare the branch locally. Do not push to `thebayaan/Bayaan`.

### S45.8 — Record the GATE 1 decisions
- [x] **Done:** #245 DECIDED; #249 superseded (posted by a parallel session, see GATE 1).
- TECH_DEBT #245: owner decision 2026-10-12 (Bayaan engine + Qariah BFF). #249: hold.

## Loop-drafted PRs to adopt at close (post-sprint Step 0.6)

- [x] **Adopted:** PR #518 merged into the sprint branch by `c1c4e592` (Task 12).

- PR [#518](https://github.com/omar-zarka/qariah-v2/pull/518) (refs #516) — share links open the app.
  Harmless until `qariah.org` serves the `.well-known` files. The iOS archive may need the Associated
  Domains capability on `com.qariah.app.beta` (`-allowProvisioningUpdates` should add it).

## Divergences

- Pass A retires the RFC-018 rows and the #292/#298 rows. S45.4 adds Qariah-only files
  (`qariahSentryOptions.ts`, `QariahRootEffects`, `qariahEvents.ts`) and shrinks the upstream-file edits.
  #227 retires the ✕ divergence. Each change updates `DIVERGENCE_LEDGER.md` in the same commit.

## Boot-gate verification

- Baseline at kickoff: `qariah-boot-gate-verify`, debug, both platforms.
- Close: Tier-2 RELEASE boot gate on both platforms (hard-rule #5). It also covers the merged commits
  `8fe2e440`, `90aac5d9`, `fef54bf0`. Device checks: a reciter profile surah list (`SurahCard`
  `versesCount`), the verse actions Share and Word-by-word screens, Browse → a country and a translation
  filter, Mushaf reflections (RFC-018), the mini player (no ✕), Settings → Clear cache during playback.

### Close results (2026-10-13)

- [x] Tier-2 release boot gate, Android: PASS at `c6f9e440`, version 3.2.2 (2562). Release APK on the emulator
  `qariah_pixel_7` (Android 14; no physical Pixel was attached). Smoke 4/4. Regression suite 7/7.
- [x] Tier-2 release boot gate, iOS: PASS at `c6f9e440`. Release simulator build on iPhone 16 Pro, iOS 18.2.
  Smoke 4/4. Regression suite 2/7 as written; wildcard-selector copies pass 5/5 (TECH_DEBT #259).
- [x] Stage 2: ran locally. BrowserStack still has no minutes.
- [x] Device steps: Listen rows, the #114 reciter profile, the mini player without the ✕, Settings → Clear cache
  during playback, Mushaf and rotation, verse actions, Browse filters, translations download and the theme
  picker (PASS on both platforms).
- [ ] Device step: remove the only queue track, and remove the current track while the next track loads.
  **Not run.** The queue view shows no ✕ on any row (TECH_DEBT #258).
- [ ] QF sign-in and the PostHog / Sentry telemetry. Not verifiable on a simulator or a release build with no
  credentials. The owner checks them on the beta.
- [x] Internal betas: TestFlight 3.2.2 (2562) and Play internal vc2562.

## Reserved counters

- TECH_DEBT from `#250`. Used: `#250`–`#262` (the Tier-2 gate added `#258`–`#262`). DATA_VERSION stays `9`.
  `VERSION_CODE_OFFSET` stays `359`.
