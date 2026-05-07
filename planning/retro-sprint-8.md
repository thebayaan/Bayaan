# Sprint 8 Retro — Post-launch validation + observability + lint hardening

**Worktree:** `~/claude/qariah-v2` (no separate sprint branch — followed Sprint 7 precedent for small/focused governance+config sprints)
**Branch:** `qariah-main`
**Closed:** 2026-05-07 (same-day kickoff + close — small sprint)
**Plan:** `planning/sprint-8-plan.md`

---

## What this sprint was

A small post-launch sprint to flip TestFlight 3.1.0 (815) from "shipped" to "monitored." Ran 6 stories (S8.1 – S8.6) in roughly 4 hours of foreground work + 2 background agents in parallel. Mostly governance follow-ups + observability infrastructure + one lint config change + one synthetic-crash code addition + one validating iOS rebuild.

User parallel work landed concurrently: `S8.6: home rows + 'local' timing source` (their numbering — collided with my plan's S8.6 which was iOS re-archive). Both completed; no merge conflict.

---

## What we shipped

### S8.1 — Real-device validation of build 815 ⏳ HANDOFF TO USER

Awaits user TestFlight install + walkthrough. Build 827 supersedes 815 with the ReciterImage prop-drop fix already validated on Android emulator (Sprint 7 post-close); iOS validation moves to build 827.

### S8.2 — PostHog dashboards build-out ⏳ HANDOFF TO USER

PostHog dashboards UI work; instructions posted in handoff. 3 dashboards × 16 insights from `planning/posthog-dashboards.md`. ~2-3 hr UI clicking.

### S8.3 — Sentry alerts + synthetic crash test ⚠️ PARTIAL

- **Synthetic crash button:** ✅ committed `a920c65`. 5-tap-on-version-line gesture in Settings → About sends `Sentry.captureException`. Production-safe (no UI affordance). Ships in build 827.
- **Sentry alerts:** ⏳ HANDOFF TO USER. Sentry UI work; instructions posted in handoff.
- **Trigger + verify:** ⏳ HANDOFF TO USER. Once 827 is installed, 5-tap version, verify symbolicated stack frame in Sentry UI.

### S8.4 — Q2 divergence audit follow-ups ✅

Background agent completed in 11 min. Output:
- 3 status corrections to `DIVERGENCE_LEDGER.md` (commit `8293c53`).
- 3 upstream PRs filed against `thebayaan/Bayaan` (target = 4 in plan; candidate C was redundant with existing PR #243):
  - **[#245](https://github.com/thebayaan/Bayaan/pull/245)** — `chore: standardize on tsx for TypeScript script execution`
  - **[#246](https://github.com/thebayaan/Bayaan/pull/246)** — `chore: document fork-friendly Claude Code tooling convention`
  - **[#247](https://github.com/thebayaan/Bayaan/pull/247)** — `chore: add catalog URL verifier with magic-byte sniff`
- TECH_DEBT.md cross-refs added (commit `e23a59d`).

### S8.5 — `react/no-unused-prop-types` ESLint rule ✅

Rule landed at `'warn'` in commit `aad79dd`. Surfaced **236 inherited findings** in qariah-v2 — full triage tracked as TECH_DEBT row #35 for a future sprint. Same rule shipped upstream as **[thebayaan/Bayaan#248](https://github.com/thebayaan/Bayaan/pull/248)**; Bayaan has the **exact same 236 findings**, confirming the fork is in lockstep on this surface. Rule's TS-interface coverage is partial but works for FC<Props> patterns — most findings are real over-typing or silent-bug candidates.

### S8.6 (mine) — iOS re-archive end-to-end via new CLI flow ✅

**TestFlight 3.1.0 (827) UPLOADED.** Delivery UUID `138857c6-e6fe-4fad-b38e-ab1641c20872`. 134 MB transferred in 2.8s. **Validates Sprint 7 post-close infrastructure end-to-end** — TECH_DEBT #32 (API-key auth) + #33 (Xcode-standard archive path) both proven without GUI fallback. First CLI-only iOS upload of qariah-v2's lifecycle.

Build 827 carries:
- ReciterImage prop-drop fix (`830150f`)
- Synthetic Sentry crash button (`a920c65`)
- User's S8.6 home rows + 'local' timing source (`c554642` + `4268fc8`)
- Sprint 8 governance changes
- All from current `qariah-main` HEAD at archive time

### User's parallel "S8.6" — home rows + local timing ✅

Independent of my plan's S8.6. Commits `c554642` (1096 LOC of feature work) + `4268fc8` (8 ledger rows + 3 TECH_DEBT rows for #36/#37/#38). Closes user-feedback gaps on (1) empty Playback Settings reciter dropdown, (2) home browse-by-region/translation rows, (3) most-played-reciters row.

---

## What went well

1. **Sprint plan held shape with parallel execution.** 5 of 6 stories started concurrently — agents for S8.4 + S8.5 PR ran in background while S8.5 rule + S8.3 button + S8.6 archive ran foreground. Total wall-clock under 4 hours.
2. **Sprint 7 post-close infrastructure paid off immediately.** S8.6 was the first iOS CLI archive+upload that just *worked* — no cert wrangling, no GUI fallback. The 6-commit post-close addendum (cert, archive path, version sync, ReciterImage, etc.) was Sprint 8's foundation.
3. **`verify-version-sync.js` caught its own moving-target edge.** The fail-fast design surfaced the working-tree-first-then-commit pattern as a discoverable workflow, not a hidden footgun. Captured as TECH_DEBT #39 with a clear rule.
4. **236-findings count matched between Qariah and Bayaan.** Confirmed the fork inherits the silent-bug surface 1:1 — useful proof that the lint rule is genuinely upstream-able, not a Qariah-specific concern.
5. **User's parallel feature work didn't collide with plan-level numbering.** Both "S8.6" labels coexisted; ledger + TECH_DEBT rows distinguish them by content. Worth documenting that "story labels are advisory; commit content is authoritative."
6. **9 → 10 upstream PRs in flight.** Real momentum on the multi-tenant refactor + goodwill PR queue. Once any merge, weekly sync absorbs.

## What was hard

1. **Working-tree-first vs commit-first version-sync confusion** (~10 min lost to first failed archive). New standing rule (TECH_DEBT #39) prevents recurrence.
2. **The "WIP-or-real-bug?" classification** during S8.5/S8.6 timing. The country/translation card files were briefly indistinguishable from broken in-flight work; the user's parallel session committed cleanly while I was triaging — resolved itself but momentarily blocked S8.6.
3. **PostHog + Sentry wizards are designed for greenfield setup.** Bayaan's inherited wiring is more featureful than the wizards expect — the "Installation complete" / "Waiting for first error" indicators are misleading for established projects. Posted explicit "don't run the wizards" guidance to user.

## Surprises

1. **Bayaan and Qariah have the EXACT same 236 lint findings** for `react/no-unused-prop-types`. Suggests very little fork-specific code touches the prop-type surface — most components are inherited verbatim.
2. **Build count moved 4 times in one sprint** (815 → 826 → 827; commits `aad79dd`, `a920c65`, `b545fe5`, version-sync chasing). Reinforces the standing rule: don't intersperse archive runs with feature commits.

## Lessons that became standing rules

1. **Sync version metadata in the working tree, archive, THEN commit.** TECH_DEBT #39. Committing the sync first creates a moving target.
2. **PostHog/Sentry wizards are for greenfield setup only** — DO NOT run on a project with existing inherited SDK wiring (Bayaan's @sentry/react-native/expo plugin + posthog-react-native already wire DSN, source maps, env vars, capture).
3. **"Defer for this sprint" is a user-co-decision** (Sprint 7 post-close lesson, validated again here). User pushed back on the original "Android boot-gate to Sprint 8" deferral, which surfaced TECH_DEBT #31 in real time. Sprint 8 proactively asked about WIP triage instead of guessing.

## Sprint 9 preview

Per HANDOFF (when authored at Step 5 of close-out):

1. **Real-device install of build 827 + walkthrough** (S8.1 carry-over) — first PostHog events from the new build; flips Sentry's "Waiting for first error."
2. **PostHog dashboards build-out** (S8.2 carry-over) — UI work in PostHog console.
3. **Sentry alerts UI** (S8.3 carry-over) — 3 alert rules + trigger crash button to validate symbolication path.
4. **Triage TECH_DEBT #35** — 236 lint findings to dedupe + fix. ~5-10 hr.
5. **Triage TECH_DEBT #36/#37/#38** — country values fill, translations route decision, MP3Quran/QDC submission for empty-dropdown long-term fix.
6. **App Store Connect listing UI paste-in.** Copy ready at `planning/app-store-listing.md`.
7. **Decide F path** (v1 keystore handoff). Sprint 7 deferral still pending.
8. **Bio CSV ingestion** if filled CSV comes back from offline drafting.
9. **Watch upstream PR review queue.** 10 PRs open: #237, #239, #240, #241, #243, #244, #245, #246, #247, #248. When any merges, weekly upstream-sync absorbs.

## Boot-gate evidence

- iOS: ✅ TestFlight upload of 3.1.0 (827) **SUCCEEDED end-to-end via CLI** — Apple distribution validation passed, no GUI fallback needed. Delivery UUID `138857c6-e6fe-4fad-b38e-ab1641c20872`.
- iOS: ✅ Archive embeds the ReciterImage fix + crash button + user's S8.6 home rows.
- Android: device-launch verified Sprint 7 post-close (1 sprint stale; S9 should re-run).
- Typecheck: ✅ `tsc --noEmit` COMPLETELY CLEAN throughout the sprint.
- Branding-conformance lint: ✅ GREEN.
- ESLint: warnings (236 inherited from rule introduction + ~363 baseline); CI non-blocking by design.

## Capacity

**Estimated:** 1.5–2 work-days. **Actual:** ~4 hours of foreground work + 2 parallel background agents. Came in under estimate because parallel agent dispatch (S8.4 + S8.5 upstream PR) bought back 1+ hour each.
