# Sprint 42 — Task Plan

Decomposed from `planning/sprint-42-plan.md`. Worktree `/Users/omarzarka/claude/qariah-v2-sprint-42`, branch `sprint-42-qariah-launch-hardening` (stacks on PR #264). Each task: fresh isolated subagent → Tier-0 verify → two-stage review → check off.

**Recon (done):** the tester's "top play button" (#268/#269) = the **header "Play/Play All" CTA** (`components/reciter-profile/components/ActionButtons/index.tsx:42-48` + `PlaylistHeader`/`LovedHeader`/`ReciterDownloadsHeader`/`SystemPlaylistHeader`), which renders a **hardcoded `<PlayIcon>`** and whose handler calls `updateQueue(tracks, 0)` + `startNewChain(...,0,0,...)` → **restarts from the beginning**. The bottom **mini-player** (`MiniPlayer`/`FloatingPlayer` → `playerStore`) is already a correct reactive toggle. `playerStore` has **no stop/clear action** (`mushafPlayerStore.stop()` at `store/mushafPlayerStore.ts:385` is the reference). All surfaces are **Bayaan-inherited** (upstream fix candidates).

---

### Task 1: #268/#269 — DEFER to the One-Player redesign (owner decision 2026-07-13) — NO CODE

**Story:** S42.1 · **Files:** none (GitHub relabel + `docs/operations/triage-state.md` — folded into Task 5).
**Owner decision (GATE-5):** **DEFER.** The recon proved #268/#269 are symptoms of the dual-control confusion the tester themselves flagged ("having both buttons can be confusing"), i.e. the deferred "One Player, Two Intents" redesign (TECH_DEBT #166). No behavior change to the "Play All" CTA this sprint. → Relabel/comment #268 + #269 as folded into #166 and close/park them as part of the Task 5 triage sweep. No app code.
**Acceptance:** #268/#269 relabeled + attributed to #166 in the sweep; the "Play All"-restart behavior is documented (recon) so a future One-Player pass has the map.
**Fork-discipline flags:** none (no code).

## Execution order + live status
1. **Task 6** — upstream absorption (merge commit) — ✅ **DONE** (`3b7d4765`, 0-behind; retired the BottomSheetModal cosmetic divergence + fixed a duplicate-`orientationKey` merge defect; tsc 0 · jest 172/172).
2. **Task 2** — close/dismiss mini-player (#266) — ✅ **DONE** (impl `4cacd7ac` + fix `96576cc1`). Stage-2 found a HIGH lock-screen ghost-playback + MEDIUM state-clobber; fixed at root (Path 3 — `LockScreenService.clearMainPlayer()` deactivates the media session + resets `lastTrackId`; `ExpoAudioProvider` guards the `'stopped'` state; the main player is a persistent hook instance so it's NOT `remove()`d). tsc 0 · jest 172/172. Owes a DIVERGENCE_LEDGER row + a Bayaan upstream PR. **Tier-2 device step owed:** ✕ stops audio + hides + NO ghost lock-screen control + re-appears on next play.
3. **Task 8** — #270 mini-player content centering/spacing (owner-added mid-sprint, "with /frontend-design") — 🔄 MOCK+APPROVAL. Owner's TestFlight #270 (beta 1562, iPhone 16) circled the mini-player's left/right edges: the content isn't evenly inset (play button reads cramped against the right edge). SAME component as Task 2 (`MiniPlayer/index.tsx` + `FloatingPlayer/index.tsx`), now with the ✕ → the fix must balance `[artwork · text · play · ✕]` insets. Bayaan-inherited (both mini-players IDENTICAL to upstream) → **upstream fix candidate** (Bayaan PR). Mock-first (Sprint-19 rule #1) via `frontend-design` → owner approval → RN fix → upstream. Current styles: `row` paddingH 14, gap 10, paddingTop 8/paddingBottom 20; artwork 36, playButton 36, closeButton 28.
4. **Task 3** — SurahCard scalar selectors (#173) — ✅ **DONE** (`2f03e8ae`, mirrors S41.2 `b1e3b3f2`; tsc 0 · jest 172/172).
4. **Task 7** — adopt RFC-018 seam — ❌ **DROPPED / DEFERRED.** Verified: upstream/develop has NO community-reflections seam and **Bayaan PR #306 (RFC-018 code) is OPEN/unmerged** → there is nothing upstream to adopt. Qariah's `communityReflectionsProvider` + `AyahCommunityReflections.tsx` stays a divergence until Bayaan merges #306 (existing owner carryover, TECH_DEBT #157/#159). Do NOT force-fit a non-existent seam pre-launch. The "upstream maintenance" value was delivered by Task 6's merge to 0-behind.
5. **Task 8** — #270 mini-player spacing — ✅ **DONE** (`96c8c53c`). Owner-approved mock (built via `frontend-design`: [artifact](https://claude.ai/code/artifact/c6a19ee2-e6be-463d-a205-dff9eafecc50)); symmetric 16px insets + 12px rhythm both platforms, 12/12 vertical centring on iOS, close 28→32; Android horizontal-only (vertical already symmetric 7/7). tsc 0 · jest 172/172. Upstream candidate (bundle w/ #266). **Tier-2 device-verify:** iOS vertical centring in the native BottomAccessory.
6. **Task 4** — build-aware Sentry reopen (#172, tooling) — ✅ **DONE** (`cfea69c2`). Pure `shouldReopen()` used by both Sentry+Play lanes; lazy `sentryReleaseVersionCode()`; 25 `node:test` cases (incl. #164 shape); `import.meta.url` main-guard. Two pre-existing concerns flagged for TECH_DEBT (jest doesn't match `.mjs` tests; `sentryIndex()` 90d statsPeriod 400s → recurrence blind past 14d).
7. **Task 5** — triage/closure sweep — ✅ **DONE** (`43a3b04c` + GitHub). Ledger: #261 fixed-in:1625, #164 do-not-reopen retired by #172. GitHub: closed #272/#260 (upstream 0-behind), #268/#269 (folded into One-Player #166 per owner); commented #270 (fix + iOS device-verify, left open). Cold-start cluster #187/#223/#221/#218/#122/#71 + ★1 reviews stay pinned/attributed (resolve on the owner prod-promote).

## ✅ Sprint 42 execute phase COMPLETE — 6 commits (Task 6/2/3/8/4/5) + the fix; Task 7 dropped (blocked upstream), Task 1 deferred to #166. → hand to qariah-post-sprint.

**Owner device-verify queue (Tier-2 / beta):** #266 ✕ stops audio + hides + NO ghost lock-screen control + re-appears on next play; #270 iOS vertical centring in the native accessory (Android covered by the boot-gate).

### Task 2: Close/dismiss affordance for the mini-player (#266)

**Story:** S42.2 · **Files:** modify `services/player/store/playerStore.ts` (add action), `components/player/v2/MiniPlayer/index.tsx` (iOS close button), `components/player/v2/FloatingPlayer/index.tsx` (Android close button).
**Change:** Add a `stopAndDismiss()` (name TBD to match store idiom) action to `playerStore` that stops playback (`expoAudioService.stop/pause` + clear), empties the queue / clears `currentTrack`, sets `playback.state` idle — mirroring `mushafPlayerStore.stop()` (`store/mushafPlayerStore.ts:385`). Add a small close/✕ control to `MiniPlayer` + `FloatingPlayer` (do NOT let it collide with the existing row-tap→expand or the play/pause button) that calls it. The mini-player re-appears on next play (its visibility gate is `!!currentTrack`, so clearing the track hides it).
**Acceptance (Tier 0):** tsc clean + jest green + debug launch reaches Listen + mini-player still renders when playing.
**Functional acceptance:** adb-device-step (Tier-2 queued if not runnable per-task) — play a track → mini-player shows a close control → tap it → audio stops + mini-player disappears → play again → it re-appears.
**Fork-discipline flags:** Bayaan-inherited (both mini-players + store IDENTICAL/near-identical to upstream) → `upstream-first-refactor-check` → Bayaan upstream candidate; new store action + component edits → DIVERGENCE_LEDGER row at close (unless upstreamed as the source of truth).

### Task 3: TECH_DEBT #173 — SurahCard whole-array subscription → scalar selectors

**Story:** S42.3 · **Files:** modify `components/cards/SurahCard.tsx` (lines ~102-104 + the `useMemo`).
**Change:** Replace `const tracks = usePlayerStore(s => s.queue.tracks)` (+ the `isCurrentTrack` `useMemo` over the whole array) with scalar-boolean `usePlayerStore` selectors — identical to the S41.2 `SurahItem.tsx` fix (`b1e3b3f2`). Derive `isCurrentTrack`/`isCurrentlyPlaying` from `currentIndex` + the track id + `playback.state` without subscribing to the array. No behavior change.
**Acceptance (Tier 0):** tsc clean + jest green + debug launch reaches Listen; card renders identically (name/number/ayah-range + current-track highlight).
**Functional acceptance:** jest (if a SurahCard test exists/is-cheap) OR adb-device-step confirming the current-track highlight still lights on the playing surah in a card-mode list.
**Fork-discipline flags:** none (mirrors an existing Qariah fix; perf-only).

### Task 4: TECH_DEBT #172 — build-aware Sentry reopen-on-recurrence

**Story:** S42.4 · **Files:** modify `scripts/triage-lifecycle.mjs`; add/extend `scripts/__tests__/*` test.
**Change:** Teach the Sentry `reopen-on-recurrence` pass to parse the recurrence event's `release`/versionCode and **skip reopen when it is `< fixed-in`** (mirror the newer-build guard that already exists on the Play path). Then a pre-fix straggler event can't mechanically reopen a genuinely-fixed `fixed-in` issue. Add a unit test proving: (a) straggler build < fixed-in → NO reopen; (b) newer build ≥ fixed-in → reopen. Re-close GH #164 (QARIAHV2-G) `COMPLETED` (was NOT_PLANNED work-around).
**Acceptance (Tier 0):** the new/extended test passes (`npx jest scripts/__tests__/...`); a `--dry-run` shows #164 not reopened.
**Functional acceptance:** jest assertion (Bucket A — logic).
**Fork-discipline flags:** none (ops tooling; not app code).

### Task 5: Backlog triage/closure sweep (S42.5)

**Story:** S42.5 · **Files:** modify `docs/operations/triage-state.md`; GitHub issue closes/comments (external state).
**Change:** Close with evidence — **#184** (js-thread-freeze: fixed by S41.2 `b1e3b3f2`; verify no signals on ≥1626), **#261** (network-lost: fixed by S41.6 `ce452fce`), **#260** (upstream-sync 2026-07-06: absorbed by S41.1; will re-confirm after Task 6). Attribute (do NOT code-fix) in `triage-state.md`: cold-start cluster **#187/#223/#221/#218/#122/#71** → pending prod-promote + OEM device-repro (owner levers); ★1 "won't open" reviews **#100/#108/#211/#113/#116** → v1/halted-prod (Sprint 38 finding). Leave #272 for Task 6.
**Acceptance (Tier 0):** n/a code; `triage-digest.mjs --dry-run` reflects the cleanup.
**Functional acceptance:** the digest/ledger shows the closed issues gone from the actionable buckets + the cluster pinned/attributed.
**Fork-discipline flags:** external-state write (GitHub issues) — issue closes are within the autonomous ceiling; be evidence-based, never mass-close without a reason.

### Task 6: Upstream absorption — `git merge upstream/develop` (merge commit) (S42.6a)

**Story:** S42.6 · **Files:** merge-conflict files across the tree (mostly Qariah-diverged take-ours).
**Change:** `git merge upstream/develop` into the sprint branch as a **MERGE COMMIT** (S41 rule #1 — never squash an absorption; preserves the merge-base so the next sync doesn't replay the SDK-56 conflict surface). Delta ≈ 11 commits since S41's last absorption — mostly Qariah's own PRs returning (#308/#310/#312/#313/#305 + RFC-020 docs) + the RFC-018 (#306/#299) seam. Resolve take-ours on Qariah-diverged files; **verify every divergence preserved** (branding, QF auth, catalog, #207 OAuth strip, freeze fix `b1e3b3f2`, RFC-019 timestamp seam, orientation key-remount). Close GH #260 + #272 (upstream-sync bot issues) on completion.
**Acceptance (Tier 0):** `git rev-list --count HEAD..upstream/develop` = 0-behind for genuinely-new content; tsc clean + jest 172/172 (re-run after merge).
**Functional acceptance:** branding-conformance + URL-leak clean; a divergence spot-check (freeze fix + RFC-019 seam + #207 strip present).
**Fork-discipline flags:** external-state (issue closes); DIVERGENCE_LEDGER touched.

### Task 7: Adopt the RFC-018 community-reflections seam — retire the S27 divergence (S42.6b)

**Story:** S42.6 · **Files:** `config/branding.{js,d.ts}`, `components/mushaf/AyahCommunityReflections.tsx` (+ any wiring), if the seam is adoptable.
**Change:** If the upstream RFC-018 `communityReflectionsProvider` + render-slot seam (merged as #306/#299) matches Qariah's Sprint-27 hand-wired provider shape, retire the divergence to the upstream seam (config-only wiring). Verify the shape first; if it materially differs, note it + skip (don't force-fit). This is a divergence-retirement, not a feature change — behavior must stay identical.
**Acceptance (Tier 0):** tsc clean + jest green; community-reflections behavior unchanged (still renders top reflection + "View N more").
**Functional acceptance:** RNTL/manual — the inline reflection + popup still render on a hot ayah; DIVERGENCE_LEDGER row retired.
**Fork-discipline flags:** RETIRES a divergence (net-reduces fork debt); `upstream-first-refactor-check` already satisfied (the seam is upstream).

---

## Deferred / not tasks
- **Dep-hygiene:** `@testing-library/react-native@13.3.3` is used by `BottomSheetModal.test.tsx` but UNDECLARED in package.json (only hoist-resolves in nested worktrees). NOT fixed here to keep the SDK-56 launch-candidate lockfile pristine → **new TECH_DEBT row at close** (declare it + regen lock when not mid-launch).
- **Dual-player "One Player" redesign** (#267 shuffle-confirm + #269b "two buttons is confusing") → TECH_DEBT #166, owner-steered.
- **Cold-start deep-fix** (#187) → OEM device repro (owner). **Memorization** (#271) → product decision.
