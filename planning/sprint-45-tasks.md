# Sprint 45 — task plan

Plan: `planning/sprint-45-plan.md`. Branch `sprint-45-qariah-pre-pass-b`. Sprint worktree
`/Users/omarzarka/claude/qariah-v2/.claude/worktrees/loving-chatelet-dbeb8c`.

Tasks in the sprint worktree run one at a time, in order. Tasks marked **[parallel]** run in their own
worktree (hard-rule #10) and merge back into the sprint branch with a merge commit.

Common rules for every task: no `--no-verify`, no amend, no force-push. One focused commit (or one merge
commit) per task with a `Co-Authored-By` trailer. No brand string outside `config/branding.*`. Hide upstream
code with a flag; do not delete it. A new file under `services/`, `config/`, `assets/` or `auth/` owes a
`DIVERGENCE_LEDGER.md` note. Prettier: `node node_modules/prettier/bin/prettier.cjs` (the pinned 3.8.1).
Tier 0 = `npx tsc --noEmit` + eslint on the changed files + the targeted Jest suites.

---

### Task 1: Land PR #507 (ANR v2 port) and PR #471

**Story:** S45.1 · **Files:** merge `origin/qariah/anr-hotfix-v2-main-port`, then `origin/qariah/boot-splash-flag-telemetry`
**Change:** `git merge --no-ff origin/qariah/anr-hotfix-v2-main-port`. Resolve `DIVERGENCE_LEDGER.md` and
`TECH_DEBT.md` by keeping both sides' content (no row lost; TECH_DEBT ids unchanged). Then
`git merge --no-ff origin/qariah/boot-splash-flag-telemetry` (#471: emits `boot_splash_flag_resolved` as an
event). If #507 already emits that event, resolve so that exactly ONE emission remains, with the same event
name and properties as the hotfix line (`git show origin/hotfix/3.2.0-anr-splash:app/_layout.tsx`).
**Acceptance (Tier 0):** tsc 0; `npx jest services/bootSplash services/analytics` green; full `npx jest` green.
**Functional acceptance:** jest (`bootSplashExperiment`, `wiring`, `AnalyticsService`). The device behaviour
(splash v2 on a boot-risk Android device) is a named Tier-2 step: `boot_splash_flag_resolved` and
`cold_start_began` reach PostHog from the release build.
**Fork-discipline flags:** new files under `services/bootSplash/` — #507 already carries its ledger note.

- [x] Task 1

### Task 2: Remove the mini-player ✕ (TECH_DEBT #227) before Pass A

**Story:** S45.3 · **Files:** port `d27aa0b2` + `67741e1f` from `origin/sprint-43-qariah-search-filters`
**Change:** `git cherry-pick -x d27aa0b2` then `67741e1f`. Resolve against current code: no `testID="mini-player-close"`,
no `playerStore.stop()`, no `LockScreenService.clearMainPlayer()`, no `'stopped'` guard that only `stop()` used;
keep the a11y labels and the `playOpId` load-race guard; rename the test to `playerStore.loadRace.test.ts`;
delete `.maestro/flows/smoke/04-mini-player-close.yaml` and update `.maestro/README.md`. In `67741e1f`, keep
only the `DIVERGENCE_LEDGER.md` and `TECH_DEBT.md` parts that still apply; do not apply its `CLAUDE.md`,
`planning/handoffs/handoff-sprint-43.md` or `planning/retro-sprint-43.md` hunks (those files are S43's). Mark
TECH_DEBT #227 RESOLVED (it moves to the archive at close).
**Acceptance (Tier 0):** tsc 0; `npx jest services/player services/audio components` green;
`grep -rn "mini-player-close\|playerStore.stop\|clearMainPlayer" --include=*.ts* .` returns no app code hit.
**Functional acceptance:** jest (`playerStore.loadRace`). Tier-2 device step: the mini player has no ✕ and
plays/pauses on both platforms.
**Fork-discipline flags:** retires a divergence (ledger note).

- [x] Task 2

### Task 3: Pass A — merge `upstream/develop` at `8504298b` (TECH_DEBT #226)

**Story:** S45.2 · **Files:** the 33 conflicting files (plan §3 of `planning/upstream-absorption-carplay-widgets-plan.md`)
**Change:** `git merge --no-ff 8504298b` (a merge commit; never squash). Resolve each conflict with
`git show :2:<f>` / `:3:<f>` on both sides (S29). Policy (`planning/simplify-divergence-review-2026-10-12.md`
§3b): take upstream for format-only hunks, `store/verseAnnotationsStore.ts` and the RFC-018 reflections
components. RFC-018: map Qariah's `AyahReflection` provider onto upstream's `CommunityReflectionsProvider`,
wire `ayahCommunityReflectionsComponent`, take upstream's `mushafSettingsStore` persist v17 migration, keep ONE
toggle. Player files: after Task 2 the Qariah side should be close to upstream; keep Qariah's `playOpId`
guard. `package.json`/`package-lock.json`: take upstream's changes, keep Qariah's deps; regenerate the lock with
`npm install` (never `--no-package-lock`, S42), then `npm ci` must pass. Restore `keyboardShouldPersistTaps` in
`components/browse/BrowseReciters.tsx` (Bayaan #298). After the merge: grep merged config objects for duplicate
keys; for each file taken wholesale from upstream, check `git log qariah-main -- <f>` for Qariah fixes that
the take dropped and re-apply them (S24 rule #4). Update `DIVERGENCE_LEDGER.md`: RFC-018 rows and #292/#298
rows → "Upstream merged". Mark TECH_DEBT #226 RESOLVED.
**Acceptance (Tier 0):** tsc 0; full `npx jest` green; branding lint (`bash scripts/branding-lint.sh` or the
workflow's command) green; prettier check on the changed files clean; `git merge-base --is-ancestor 8504298b HEAD`.
**Functional acceptance:** jest + data-contract tests. Tier-2 device steps: Mushaf reflections open (RFC-018),
Translations download, verse actions Share + Word-by-word, notes screen, theme picker.
**Fork-discipline flags:** absorption; ledger updates in the same merge or the next commit.

- [x] Task 3

### Task 4: Clear cache pauses the player first (rewrite of closed PR #424)

**Story:** S45.3 · **Files:** `services/player/store/playerStore.ts` (`cleanup()`), `services/player/utils/storage.ts`,
`services/player/utils/__tests__/clearPlayerCache.test.ts`
**Change:** Read closed PR #424 (`origin/qariah/clear-cache-stops-playback`). Re-implement so that
`cleanup()` pauses the native player itself (`expoAudioService.pause()` or the existing pause path) before it
resets state; do not call or re-add `playerStore.stop()`. Port the PR's test, adjusted. Keep the change the
shape Bayaan can take (TECH_DEBT #235): Bayaan's `clearPlayerCache()` is byte-identical.
**Acceptance (Tier 0):** tsc 0; `npx jest services/player` green.
**Functional acceptance:** jest. Tier-2 device step: play, then Settings → Clear cache → audio stops, the mini
player hides, and the next play works.
**Fork-discipline flags:** upstream candidate (#235 draft in Task 13).

- [x] Task 4

### Task 5: Adopt PR #425 — an early play tap waits for the player

**Story:** S45.3 · **Files:** merge `origin/qariah/early-play-waits-for-player`
**Change:** `git merge --no-ff origin/qariah/early-play-waits-for-player`. Resolve `TECH_DEBT.md` and any
conflict from Tasks 2–4. Test E3 calls `stop()`: rewrite it for the code without `stop()` (the same intent:
a superseding op cancels the waiting play). This is NOT the readiness-wait work reverted under TECH_DEBT #207.
**Acceptance (Tier 0):** tsc 0; `npx jest services/audio services/player` green.
**Functional acceptance:** jest (`playerStore.earlyPlay`, `ExpoAudioService`, `ExpoAudioProvider.init`).
Tier-2 device step: cold start, tap play within the first second → audio starts, the button shows Pause.
**Fork-discipline flags:** part 5 of TECH_DEBT #218 (upstream draft in Task 13).

- [x] Task 5

### Task 6: `removeFromQueue` clears the loading state (TECH_DEBT #237)

**Story:** S45.3 · **Files:** `services/player/store/playerStore.ts`, new `services/player/store/__tests__/playerStore.removeFromQueue.test.ts`
**Change:** After a successful reload, `removeFromQueue` sets `loading.trackLoading: false` and `playback.state`
to `'playing'`/`'ready'` (the winning op clears all loading state). Read the autoplay intent BEFORE the reload
starts, so `'loading'` from a superseded op cannot make the replacement load paused. Keep the `playOpId` guard.
Regression test: `skipToNext` in flight, then `removeFromQueue` of the current track → `trackLoading` false,
state not `'loading'`, the replacement autoplays when the queue was playing.
**Acceptance (Tier 0):** tsc 0; `npx jest services/player` green.
**Functional acceptance:** jest.
**Fork-discipline flags:** same bug upstream (Bayaan #315 follow-up); upstream draft in Task 13.

- [x] Task 6

### Task 7: Move Qariah code out of the hot upstream files (TECH_DEBT #243)

**Story:** S45.4 · **Files:** `app/_layout.tsx`, new `services/diagnostics/qariahSentryOptions.ts`, new
`components/QariahRootEffects.tsx` (or the location the review names), `services/analytics/{events,AnalyticsService}.ts`,
new `services/analytics/qariahEvents.ts`, `services/AppInitializer.ts`, `components/reciter-profile/ReciterProfile.tsx`,
`hooks/useContentReadyWatchdog.ts`, triage matchers under `scripts/`
**Change:** Follow `planning/simplify-divergence-review-2026-10-12.md` §3a items (1)–(4). Pure moves: no
behaviour change, no event or Sentry fingerprint rename unless the matching triage matcher changes in the same
commit. Keep the "DO NOT DROP" single-tab gate in `ReciterProfile.tsx`. Measure: `git diff 8504298b --stat --
app/_layout.tsx services/AppInitializer.ts services/analytics/` before and after; the Qariah lines in those files
must drop. Split into up to 4 commits (one per item).
**Acceptance (Tier 0):** tsc 0; full `npx jest` green; `node --test scripts/__tests__/` green; every event
name in `services/analytics/events.ts` before the change still exists after it (script the check).
**Functional acceptance:** jest + the event-name check. Tier-2 device step: Sentry boot breadcrumbs and
`cold_start_began` still fire (release build).
**Fork-discipline flags:** new Qariah-only files → ledger note; shrinks upstream-file edits.

- [x] Task 7

### Task 8: QF sign-in fixes H1, H3, M1, M2, M4 (TECH_DEBT #244) [parallel]

**Story:** S45.5 · **Files:** `services/auth/qfOAuth.ts`, `services/auth/*`, `contexts/AuthContext*`,
`services/userState/*` (notes, sync queue, restore flags), new tests under `services/auth/__tests__/` and
`services/userState/__tests__/`
**Change:** `planning/audit-qf-signin-userdata-2026-10-12.md` §5. H1: single-flight lock on
`refreshAccessToken`. H3: a reflection pulled from posts has no `qfNoteId` — delete and edit must target the
public post, not leave it or create a second one. M1: clear tokens only on 400/401 from the token endpoint;
on 5xx/429 keep them and tell `AuthContext`. M2: a 401 after a refresh does not mark queued writes permanent.
M4: sign-out clears the previous account's notes, queue and restore flags. Hold M3, M5, M6 and the L items (#245).
**Acceptance (Tier 0):** tsc 0; `npx jest services/auth services/userState` green with new tests for each fix.
**Functional acceptance:** jest. Tier-2 device step: QF sign-in, sign-out, sign-in on both platforms.
**Fork-discipline flags:** Qariah-only code (`services/auth/`, `services/userState/`).

- [x] Task 8

### Task 9: Remove three dead flags (TECH_DEBT #229) and the dead `qariah*` flags (TECH_DEBT #230)

**Story:** S45.6 · **Files:** `config/featureFlags.ts`, `components/RecitersView.tsx`, `components/browse/*`,
`components/hero/BrowseAllHero.tsx`, `data/*`
**Change:** Remove `qfAuth`, `qfUserStateSync`, `ayahFollowAlong` (no reader). For the eight flags in #230,
remove only the ones whose value has no effect given `homeRowConfig` (prove each with the reader's code path);
keep the rest and write the reason in the TECH_DEBT row. Keep the `RecitersView.tsx` diff small.
**Acceptance (Tier 0):** tsc 0; full `npx jest` green; branding invariants green.
**Functional acceptance:** jest. Tier-2 device step: the Listen tab rows are the same as before.
**Fork-discipline flags:** Qariah-only flags; ledger note if `RecitersView.tsx` changes.

- [x] Task 9

### Task 10: Remove `expo-auth-session` (TECH_DEBT #231) and pin `react-native-mmkv` 4.2.0 (TECH_DEBT #232)

**Story:** S45.6 · **Files:** `package.json`, `package-lock.json`, `app.config.ts` (if a plugin entry exists)
**Change:** Remove the unused dependency; set `"react-native-mmkv": "4.2.0"`. Regenerate the lock with
`npm install` (never `--no-package-lock`); `npm ci` must pass and `patches/react-native-mmkv+4.2.0.patch` must
apply. `pod install` (UTF-8 locale) and an Android `expo prebuild --no-install` dry check if the plugin list changes.
**Acceptance (Tier 0):** `npm ci` clean; tsc 0; full `npx jest` green.
**Functional acceptance:** native change → Tier 2 owed on both platforms.
**Fork-discipline flags:** none.

- [x] Task 10

### Task 11: One Google Play token helper + probe review dates (TECH_DEBT #234) and shared script helpers (TECH_DEBT #246) [parallel]

**Story:** S45.6 · **Files:** `scripts/lib/*` (new `google-play-auth.mjs`, `sentry-client.mjs`, `posthog-client.mjs`),
the nine Play scripts in #234, `scripts/{sentry,posthog,play-vitals}-triage.mjs`, `config/featureFlags.ts` (probe review dates)
**Change:** #234(a): one helper for the Google service-account token; move the nine callers onto it
(`android-upload-play.sh` and `cloud/setup-triage-env.sh` call it through `node`). #234(b): a review date next
to each report-only probe flag. #246: the three triage scripts use `scripts/lib/triage-common.mjs`
(REST, not GraphQL); new Sentry and PostHog client helpers replace the copies; read app ids from `config/branding.js`.
Do NOT run any script against a live API in write mode. Use dry-run flags only.
**Acceptance (Tier 0):** `node --test scripts/__tests__/` green; each changed script runs `--help` or `--dry-run`
without error; `bash ~/.claude/bin/check-portable-paths.sh` exit 0.
**Functional acceptance:** node tests + dry runs.
**Fork-discipline flags:** Qariah-only scripts.

- [x] Task 11

### Task 12: Adopt loop draft PR #518 (share links open the app)

**Story:** adoption · **Files:** merge `origin/qariah/fix-share-app-links`
**Change:** `git merge --no-ff origin/qariah/fix-share-app-links`. Check that `ios/Qariah/Qariah.entitlements`
and `android/app/src/main/AndroidManifest.xml` still match `npx expo config --type introspect`.
**Acceptance (Tier 0):** tsc 0; `npx jest config` green.
**Functional acceptance:** native config → Tier 2 owed. The iOS beta archive needs the Associated Domains
capability on `com.qariah.app.beta`.
**Fork-discipline flags:** branding field `associatedDomain`.

- [x] Task 12

### Task 13: Upstream drafts for the owner (not posted)

**Story:** S45.7 · **Files:** new `planning/upstream-drafts/sprint-45/{237-remove-from-queue,235-clear-cache,218-boot-order,315-reply}.md`
**Change:** For each fix (Tasks 4, 5, 6), write the Bayaan PR title + body and the exact diff against
`upstream/develop`, and the reply text for Bayaan #315. Prepare local branches off `upstream/develop`
(`upstream-draft/s45-237`, `-235`, `-218`); do NOT push them and do NOT post. Run `scripts/rfc-leak-check.sh`
on each branch.
**Acceptance:** each draft applies cleanly to `upstream/develop`; the leak check passes.
**Functional acceptance:** n/a (docs).
**Fork-discipline flags:** third-party post → owner approval at GATE 2.

- [ ] Task 13

### Task 14: Record the GATE 1 decisions (TECH_DEBT #245, #249)

**Story:** S45.8 · **Files:** `TECH_DEBT.md`
**Change:** #245 → "Owner decision 2026-10-12: adopt Bayaan's sync engine with a Qariah-run BFF at a Pass D
absorption after upstream merges `feature/qf-integration`." Status DECIDED, work waits for the trigger.
#249 → "Owner 2026-10-12: hold both drafts; post `feat/qf-bff-base` when the #245 work starts."
**Acceptance:** the rows read correctly; no other row changes.

- [x] Task 14

---

## Integration notes (controller)

- Helper worktrees are blocked by a session hook; implementers run with Agent `isolation: worktree`. Branches:
  Task 1 → `sprint-45-mainline` (d4b1b381) · Task 2 → `s45-task2-remove-x` (bcf5200a) · Task 3 → `s45-task3-pass-a`
  (214c0933) · Task 8 → `s45-task8-qf-signin` (base 367a18c1) · Task 11 → `s45-task11-scripts` (df560079, base 367a18c1).
- Follow-ups from the Pass A review (below threshold): (a) `services/userState/postsRestore.ts` matches
  `n.verseKey === "S:A"`; split-verse reflections are stored at `"S:A:W"` → compare `hafsVerseOfAnchor()` (fix after
  Task 8 integrates; Task 8 also edits this file). (b) `waitForSettingsHydration()` has no exit when the
  `mushaf-settings` read rejects (QARIAHV2-20) → spinner, no retry view → TECH_DEBT row at close.
- Owner items for GATE 2: Pass A visible changes (reflections toggle position/"Learn more" link, popup without Arabic
  verse/footer, inline card position, bookmark tint teal), new upstream workflow `native-build.yml`; Task 8 H3 edit
  recreates the post (likes/comments lost); sign-out dialog copy.
- Integration fix-ups owed: restore `ios/Podfile.lock` to the base version (Task 10 committed checksum-only churn);
  fix the stale comment `config/branding.js` ~L183 ("flags remain as deprecation telegraphs") and
  `docs/operations/regression-test-plan.md` ~L365 (`qariahTranslationsRow`).
- Task 12 owner prerequisites: qariah.org must serve `/.well-known/apple-app-site-association` and
  `/.well-known/assetlinks.json` (today both return the HTML home page); the beta App ID needs Associated Domains.
