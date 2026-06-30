# Sprint 39 — Backlog burndown (issue-closure + cold-start hardening)

**Branch:** `sprint-39-qariah-backlog-burndown` · **Worktree:** `~/claude/qariah-v2-sprint-39` · **Base:** `qariah-main @ 49d4c6bd` (post-#250/Sprint-38 merge).
**Kickoff:** 2026-06-30 (autonomous via `qariah-sprint-run`; GATE 1 approved). **Mode:** internal/beta ceiling only.

## Goal

Drive the 41 open GitHub issues toward closure: ship the one genuine new cold-start fix + two UX/feature gaps, absorb the upstream sync, autonomously close the ~14 triage / already-fixed / not-a-bug issues with evidence, verify the fixed-in-1361 set, and update the triage ledger so the #250-gated and umbrella issues auto-close on the right conditions. Surface the owner-gated master levers (promote a healthy v2 → prod; Samsung device repro).

## The master attribution finding (drives the whole burndown)

Android **production = old v1 Flutter**; Qariah **v2 is beta-only** (with a brief halted v2-prod build, 1251, still installed on some Android 15–16 devices). Therefore: Sentry/PostHog/TestFlight = genuine v2 signal; Play **native crashes = v1** (`libflutter.so`/vc1255 frames impossible in RN); Play **"won't open" reviews = real v2 users on the halted prod 1251**, corroborating the cold-start incident. Latest beta = **3.1.8 (1361)** both channels.

## Disposition matrix — all 41 issues

| Cat | Action | Issues | Closes via |
|---|---|---|---|
| A | Close as **v1 Flutter** | #85, #201, #231 | NOT_PLANNED + frame-lineage evidence |
| B | Close **fixed / not-a-bug / stale** | #55 (PR#62), #110, #115, #174 (artifact), #159, #188, #197, #195, #196, #206, #219 | evidence comment + close |
| C | **Verify on 1361 → close** | #122, #164, #165, #184, #186, #213 | fixes shipped; confirm quiet on 1361 |
| D | **Auto-close on #250 merge** | #71, #109, #112, #218, #221 | `deferNonCriticalBootServices` + doze-drop (now merged) |
| E | **New v2 code (this sprint)** | #223, #104, #234 | S39.1 / S39.2 / S39.3 |
| F | **Owner/Samsung device-gated** | #54, #168, #237 | audio-survival (TECH_DEBT #126) |
| G | **Owner: promote v2 → prod** | #100, #108, #113, #116, #211 | ship cold-start fixes + prod promote |
| H | **Keep umbrella** until members close | #185, #187 | ledger auto-resolve |
| I | **Infra** | #244 (pinned — never close), #247 | #247 = S39.4 upstream sync |
| J | **Owner Play reply** | #120 | repeat-loop exists → discoverability |

## Stories

- **S39.1 (code, #223)** — cold-start catalog-fetch-on-critical-path fix. On a slow/low-RAM device the boot watchdog fired at `boot_step: catalog-fetch-start` despite `bundleFirstCatalog: true`, i.e. the live catalog fetch is still on the splash-blocking critical path for non-first-install boots. Acceptance: bundled catalog seeds the critical boot path so a live/slow fetch never blocks splash; background-upgrade preserved; no behavior change when online/fast.
- **S39.2 (code, #104)** — notification-permission-denied guidance. When POST_NOTIFICATIONS is denied AND playback is active → one-time, dismissible explanation + `Linking.openSettings`. Builds on S33.2 / PR #156 background-playback store + Settings row. Acceptance: prompt shows at most once per the store's bounded-reprompt rules; deep-links to app notification settings; no-op on iOS/where granted.
- **S39.3 (code, #234)** — Mushaf Arabic-only discoverability. The Arabic-only toggle already exists (Settings/Mushaf) and #250 shipped S38.4a discoverability; add a lightweight contextual hint on the Mushaf surface pointing to the toggle when a translation is active. Acceptance: hint appears only with a translation active, dismissible, routes to the toggle; run `upstream-first-refactor-check` (Bayaan RFC candidate).
- **S39.4 (upstream sync, #247)** — absorb `upstream/develop` (~29 commits; only `components/reciter-profile/ReciterProfile.tsx` conflicts). Take-ours on Qariah content-curated/hot files, re-apply the #115 single-tab `useEffect` guard (S24-rule-#4 site), verify by content spot-check (not ahead-count, S29 rule #4), run `scripts/check-url-leaks.sh --dry-run` (S29 rule #2). Resolves #247.
- **S39.5 (triage closure)** — close Cat A (3) + Cat B (11) with evidence comments; verify Cat C (6) on the 1361 beta and close those quiet; update `docs/operations/triage-state.md` so Cat D (5) auto-close on quiet ≥1361 and Cat H (2) umbrellas auto-resolve. Move #164/#165 from Pinned-open → Fixed-in.
- **S39.6 (boot-gate + beta)** — Tier-2 release boot-gate both platforms (Android functional boot-gate on `qariah_pixel_7` emulator if no physical device; iOS release-archive compile proxy). Internal beta both platforms (autonomous ceiling). The beta carries S39.1/2/3 + the upstream absorption → a fresh prod-promote candidate strengthening the "promote v2 → prod" owner lever.

## Divergences planned

- #223 cold-start path — extends Qariah's existing `bundleFirstCatalog` divergence (cross-ref DIVERGENCE_LEDGER).
- #104 notification guidance — extends S33.2 background-playback divergence.
- #234 Mushaf hint — run `upstream-first-refactor-check`; likely a Bayaan RFC candidate (config seam) + Qariah-side hint.
- New DIVERGENCE_LEDGER "2026-06-30 — Sprint 39" section.

## Upstream PRs planned

- Possible goodwill PRs for #104 / #234 if the change is generic (gated on `upstream-first-refactor-check` + the Bayaan PR-queue depth, S29 rule #3 — queue currently ~11, so likely DEFER per pacing).

## Owner-gated (surfaced at GATE 2 — closes ~13 more issues; NOT done autonomously)

1. **Promote a healthy v2 build → prod** — closes Cat G (5 Play "won't open"), voids Cat B release-health, kills the v1 crash-rate driver, clears TECH_DEBT #155/#160.
2. **Samsung A-series device repro** — Cat F (#54/#168/#237) audio-survival (TECH_DEBT #126).
3. **Play Console reply to #120** (point to the repeat button).

## Boot-gate verification plan

Tier-0 per task: `tsc --noEmit` + relevant Jest. Tier-2 at close: branding-conformance + URL-leak + full Jest + Android functional boot-gate (emulator `qariah_pixel_7`) + iOS release-archive compile. If no device/emulator can launch in-session → defer the device boot-gate + beta to owner (Sprint 36 precedent) and report at GATE 2.

## Counters reserved

- DIVERGENCE_LEDGER: "2026-06-30 — Sprint 39" section.
- TECH_DEBT: new rows as needed (next free after #164); cross-ref #126/#151/#155/#160.
- DATA_VERSION: unchanged (9).
