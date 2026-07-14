# Sprint 42 — Launch-candidate hardening + reliability + upstream maintenance

**Kickoff 2026-07-13.** Autonomous via `qariah-sprint-run` (GATE-1: combined focus — launch hardening + reliability + upstream maintenance; branching — **stack on PR #264**). Branch `sprint-42-qariah-launch-hardening`, worktree `/Users/omarzarka/claude/qariah-v2-sprint-42`, base **`sprint-41-qariah-launch-consolidation @ cf1d9e46`** (= PR [#264](https://github.com/omar-zarka/qariah-v2/pull/264) head, MERGEABLE, owner-merge-gated). Sprint 42 stacks on #264: its PR carries #264's content + S42's; the owner merges both together (merge-commit the absorption per S41 rule #1), or merges #264 first and S42 rebases clean.

## Goal

Harden the SDK-56 launch candidate's most-complained-about UX (the player), close backlog noise, and absorb the pending upstream delta — while the build soaks toward the owner's prod-promote decision. Fully within the autonomous ceiling (internal TestFlight + Play internal only; never public-beta/prod).

## Context (kickoff findings)

- `qariah-main @ 99ab188f` is the SDK-56 base (merged #257 + #262) but is **missing all of Sprint 41's launch consolidation** — that lives in unmerged PR #264 (freeze fix, RFC-019 adoption, 170-file prettier reflow, manifest dedup, #261 fix). Branching off `qariah-main` would conflict massively with #264's reflow → we branch off sprint-41 HEAD.
- Daily triage loop has **drained the fixable-bug queue** (0 to-fix, 0 awaiting-merge). Remaining backlog: fresh TestFlight player-UX feedback + a cold-start reliability cluster (mostly gated on the owner's prod-promote) + 2 cheap Bucket-A tech-debt rows.
- Upstream delta since S41's last absorption = 11 commits, mostly Qariah's own merged PRs returning (S29 rule #4 cosmetic) + the RFC-018/RFC-020 seams.

## Stories

### S42.1 — Player top play/pause control fixes (#268, #269a)
TestFlight feedback (iPhone iOS 26.5): "top play button appears to rewind the audio to its beginning" (#268); "the top player button doesn't change its appearance to indicate whether it's playing or paused" (#269). The "top play button" = the play/pause control in the full-player QuranView; "bottom" = the mini-player.
- **Verify-on-current FIRST** — reports are on old build 992 (Sprint-26 era). Reproduce on the current launch candidate; if already fixed → close-with-evidence (Sprint 39 pattern).
- If genuine: (#269a) make the top play/pause icon reactive to playback state; (#268) top play button toggles play/pause (resume from position), not restart.
- **Scope boundary:** fix genuine bugs only. Do NOT redesign the dual-player — the "two buttons is confusing" (#269b) + shuffle-plays-without-confirm (#267) are the deferred One-Player work (TECH_DEBT #166). Escalate if a "bug" is intended behavior needing a UX call.
- Run `upstream-first-refactor-check` — Bayaan-inherited components, likely upstream fix candidates.
- **Acceptance:** top play/pause reflects state + toggles (not restarts) on the current build; tsc + jest + boot-gate green.

### S42.2 — Close/dismiss the mini-player (#266 feature-request)
"There's no option to remove/close the player on the bottom when done listening."
- Add an affordance to dismiss the mini-player that stops playback + clears now-playing; it re-appears on next play.
- Run `upstream-first-refactor-check` — likely a Bayaan upstream candidate or a `branding`/config seam.
- **Acceptance:** user can dismiss the mini-player when done (stops audio + hides); re-appears on next play; tsc + jest + boot-gate green.

### S42.3 — TECH_DEBT #173: SurahCard whole-array subscription → scalar selectors
`components/cards/SurahCard.tsx:104` subscribes to `usePlayerStore(s => s.queue.tracks)` (the play-path re-render-storm class the S41.2 fix removed from `SurahItem.tsx`). Mirror the S41.2 narrowing (`b1e3b3f2`) — scalar-boolean selectors, no behavior change.
- **Acceptance:** no whole-array subscription in SurahCard; renders identically; tsc + jest green.

### S42.4 — TECH_DEBT #172: build-aware Sentry reopen-on-recurrence
`scripts/triage-lifecycle.mjs` Sentry `reopen-on-recurrence` is build-blind — a pre-fix straggler event reopens a genuinely-fixed `fixed-in` issue (thrashed GH #164). Teach it to parse the recurrence event's `release`/versionCode and skip reopen when `< fixed-in` (mirror the Play path's newer-build guard). Then re-close #164 COMPLETED honestly.
- **Acceptance:** a unit test / dry-run proves a pre-fix straggler doesn't reopen a `fixed-in` issue; #164 re-closed COMPLETED.

### S42.5 — Backlog triage/closure sweep
- **Close now-fixed/stale with evidence:** #184 (js-thread-freeze — fixed by S41.2; verify quiet on the launch candidate), #261 (network-lost — fixed by S41.6 `ce452fce`), #260 (upstream-sync 2026-07-06 — absorbed by S41.1).
- **Attribute (owner-gated, do NOT code-fix):** cold-start cluster #187 + #223/#221/#218/#122/#71 → pending prod-promote + OEM device-repro; ★1 "won't open" reviews #100/#108/#211/#113/#116 → v1/halted-prod (Sprint 38 finding). Record in `docs/operations/triage-state.md`.
- **Acceptance:** fixed stragglers closed with evidence; cluster + reviews correctly attributed in triage-state.md; digest reflects the cleanup.

### S42.6 — Upstream absorption + adopt available seams
- `git merge upstream/develop` into the sprint branch — **MERGE COMMIT, not squash** (S41 rule #1: preserves the merge-base so future syncs don't replay the SDK-56 conflict surface). Small delta (~11 commits, mostly Qariah's own PRs returning). Take-ours on Qariah-diverged files; verify every divergence preserved (branding, QF auth, catalog, #207 OAuth strip, freeze fix, RFC-019).
- Adopt the **RFC-018 community-reflections provider seam** (#306, merged upstream) if the shape matches — retire the Sprint-27 hand-wired `communityReflectionsProvider` divergence to config-only wiring.
- Close #272 (upstream-sync bot issue) on completion.
- **Acceptance:** upstream absorbed (0-behind); all divergences preserved; RFC-018 divergence retired if adoptable; tsc + jest + boot-gate green.

## Divergences planned
- S42.1/S42.2 may add small Qariah divergences OR be upstream fixes (decide per-story via `upstream-first-refactor-check`).
- S42.6 **retires** the Sprint-27 community-reflections divergence if RFC-018 is adoptable.
- Reserved: DIVERGENCE_LEDGER "2026-07-13 — Sprint 42" section.

## Upstream PRs planned
- Mirror the player-control fixes (#268/#269) + close-player (#266) to Bayaan if `upstream-first-refactor-check` confirms they're inherited-component bugs. Goodwill fix/chore PRs.

## TECH_DEBT rows
- Closing: #172, #173 (Bucket A). Reserved new rows #174+ if surfaced.

## Filed-issue pickups
- **Fix:** #266, #268, #269. **Close:** #184, #261, #260, #272. **Attribute:** #187/#223/#221/#218/#122/#71 + reviews #100/#108/#211/#113/#116.
- **Loop-drafted PRs to adopt:** none (0 awaiting-merge).

## Boot-gate plan
- Baseline: debug, both platforms (kickoff Step 6).
- Close: Tier-2 RELEASE, both platforms (`qariah-boot-gate-verify`; `.maestro/flows/smoke/` = Stage 1). Android on device/emulator; iOS = release archive compile (JS-parity for JS-only changes).

## Publish
- Internal TestFlight (`com.qariah.app.beta`) + Play **internal** track ONLY. Build auto-derives above the 1562/1626 floor. Never public-beta/prod (owner GATE-2).

## Reserved counters
- DIVERGENCE_LEDGER: "2026-07-13 — Sprint 42" section (retires community-reflections row; possibly adds player-fix rows).
- TECH_DEBT: #172/#173 RESOLVED; new #174+ if needed.
- DATA_VERSION: no bump planned (no R2 catalog mutation).
