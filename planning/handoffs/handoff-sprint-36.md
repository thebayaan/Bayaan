# Handoff — Sprint 36 (Upstream Bayaan PR review-drain + approved-RFC code)

**Status at handoff:** Qariah PR [#210](https://github.com/omar-zarka/qariah-v2/pull/210) OPEN (Q1+Q2 back-ports), boot-gate + beta **owner-deferred**. All upstream Bayaan work pushed + replied. Branch `sprint-36-qariah-upstream-pr-drain`, worktree `.claude/worktrees/goofy-robinson-3cfe0a`.

## Owner-owed (the deferred close steps)
1. **Run `qariah-boot-gate-verify` (release, both platforms)** on PR #210's branch — Pixel 3 for Android (no `adb`/emulator was available in the autonomous session), iOS sim/archive. JS-only change, low risk.
2. **Publish the internal beta** from `sprint-36-qariah-upstream-pr-drain` once boot-gate passes (`ios-archive.sh --upload` → `.beta`; `android-archive.sh --bundle` → Play internal). Autonomous ceiling held = internal only.
3. **Merge PR #210** to `qariah-main` after boot-gate + beta soak. (TECH_DEBT #156.)
4. **Bayaan side:** the 9 review-fix PRs await Osman's re-review (the 3 CHANGES_REQUESTED states clear when he re-reviews — API can't clear them for external contributors; the reply comments notify). The 2 new RFC code PRs (#305 RFC-019, #306 RFC-018) await first review.

## Upstream Bayaan PR queue (11 open, all Qariah-authored)
Review-fixes pushed + replied: #291 #292 #298 #299 #300 #301 #302 #303 #304.
New code PRs: #305 (RFC-019 code), #306 (RFC-018 code).

## When the RFC code PRs merge upstream (TECH_DEBT #157)
- **RFC-018 (#306):** Qariah already ships community reflections (Sprint 27, its own `branding.communityReflectionsProvider` + `AyahCommunityReflections`/`CommunityReflectionsContent`). On merge, absorb the upstream seam and retire Qariah's `VerseItem`/`VerseActionsSheet`/`mushafSettingsStore`/`MushafSettingsContent` divergences to config-only. NOTE: upstream uses `ayahCommunityReflectionsComponent` (render-slot) + `communityReflectionsProvider` (data) — reconcile with Qariah's current single-provider shape on absorption.
- **RFC-019 (#305):** Qariah ships the `'local'` timestamp source for Zaynab Talha. On merge, move to `branding.timestampLocalProvider` + `timestampLocalSurahList` (retires the `TimestampFetchService` divergence — recurring Sprint-24-rule-#4 drop site).
- **RFC-017 (#291):** doc/standard only; reconcile RFC-016's doc-vs-code skew when Osman responds.

## Carryover from prior windows (still open)
- TECH_DEBT #155 — promote public-beta `3.1.8 (1347)` → prod (owner-gated; the iOS OAuth-scheme + boot-freeze-instrumentation prod-promote candidate).
- #152 — dial `diagnostics_mode` rollout UP (the watchdog/memory-probe field-coverage lever).
- #149 (media3 OOM fix, field-data-gated), #150 (validate onboarding nudge), #151 (#115/#110 verify-on-current), #153/#154 (anr-watchdog android-only / Listen-tab content watchdog).
- #140 (S-class Samsung RTL, owner), #145 (TimestampFetchService RFC-015 refinements), #143 (player-sheet visual), #80 (R8).

## Collision note (hard-rule #14)
Zero other Active/Closing sprints. No R2 / TestFlight / Play write this sprint (beta deferred). The Bayaan fork pushes are the only external-state writes; no overlap.

## UPDATE 2026-06-19 — boot-gate + internal beta DONE (items 1-2 above resolved)

Items 1 (boot-gate) + 2 (internal beta) under "Owner-owed" are **done** — they were briefly mis-deferred on a wrong "no adb device" read (the Pixel 3 was attached; `adb` just wasn't on PATH, it's at `~/Library/Android/sdk/platform-tools/adb`).

- **RELEASE boot-gate PASS both platforms.** Android device-verified on the Pixel 3 (past splash → Listen/Browse-All catalog → A'tii Qah Suhaimi #114 surah rows → MainActivity resumed, 0 crashes; build 1343 then the published 1348 re-verified). iOS release archive 1348 clean.
- **Internal beta `3.1.8 (1348)` shipped both:** iOS `com.qariah.app.beta` Delivery UUID `a3691343-2c1f-41aa-8d95-77c4de0f0389`; Android Play **internal** Edit `00495892620464101232`, vc1348.

**Still owner-owed:** (3) merge PR #210 → `qariah-main`; Play may need a manual "Send for review"; (4) Bayaan re-review of the 11 upstream PRs + (#157) absorb RFC-018/019 on merge.
