# Handoff — Sprint 40 (Upstream absorption: Expo SDK 55 → 56 + delta)

**Closed 2026-07-01.** Autonomous via `qariah-sprint-run`. Branch `sprint-40-qariah-sdk56-upstream-absorption`, worktree `.claude/worktrees/infallible-swartz-4b33a3`, base `qariah-main @ 0fa69f0e`. PR [#257](https://github.com/omar-zarka/qariah-v2/pull/257) **OPEN (owner-merge-gated — a major SDK bump is a GATE-2 decision).** Full detail: `planning/retro-sprint-40.md` + `planning/sprint-40-plan.md`.

## Headline

Resolved the deferred #247 upstream-sync as a full **Expo SDK 55 → 56** upgrade (expo `^55.0.4`→`^56.0.5`, RN `0.83.2`→`0.85.3`, react `19.2.0`→`19.2.3`) + absorbed `download-all-for-reciter` (#307). 29-commit `upstream/develop` delta, 32-conflict merge. All Qariah divergences verified preserved. iOS pbxproj regenerated via `expo prebuild` (not hand-merged). Static gates green (tsc / jest 160 / branding / URL-leak); `/code-review` no High findings.

## What landed

- **Merge `ef76c617`** — SDK 55→56 + 32 conflicts resolved (see retro for the per-file resolution policy).
- **`0fb6b0a6`** — SDK-56 install + iOS `expo prebuild` regen + patch/type/jest fixups.
- **`81f62d2a`** — task-tracker.
- Governance: DIVERGENCE_LEDGER "2026-07-01 — Sprint 40" (2 new divergences: jest mapper + adhkar-script allowlist; 1 removed: screens patch); TECH_DEBT #167/#168/#169 added + #75 RESOLVED-removed.

## What didn't land (deferred / owner-gated)

- **PR #257 is owner-merge-gated** — the SDK bump is a GATE-2 owner decision; NOT auto-merged. The internal verification beta ships from the sprint branch.
- **Tree-wide prettier 3.8.1 reflow** (TECH_DEBT #167) — SDK-56's lock pins prettier 3.8.1, reflagging pre-existing Qariah-diverged code tree-wide on `prettier --check .`. NOT reflowed (Sprint 30 rule #3). **Owner decision at/after merge:** one `prettier --write .` commit OR pin `^3.3.x`. (App builds/tests/boots regardless — prettier isn't a build step.)

## Deferred to Sprint 41+ (primary kickoff input)

1. **Prettier 3.8.1 tree-reflow** — TECH_DEBT #167. Resolve at/after merging #257.
2. **Upstream chore-PRs** — TECH_DEBT #168: 3 byte-identical timer-type fixes (`debounce`/`StorageManager`/`downloadStore`) to Bayaan; the jest `moduleNameMapper` when Bayaan adds an RNTL render test on RN 0.85.
3. **AndroidManifest share-intent collapse** — TECH_DEBT #169: pre-existing 3-pair bloat → 1 pair (cleanest via `expo prebuild --platform android`).
4. **RNS 4.25.2 iOS-26.5 sim-Debug re-check** — TECH_DEBT #75: author a fresh screens patch only if the tab-bar crash reproduces on the new RNS.
5. **`intelligent-meitner-7e04e3` worktree WIP** — holds another session's uncommitted `qariah-rfc-author` skill + `docs/rfcs/017-search-filter-experience.md` (RFC-017). Committed work already merged; uncommitted WIP preserved (not deleted). Owner: commit/land or discard.
6. **Carryovers from Sprint 39 (unchanged):** promote a healthy v2 → prod (master lever — Play "won't open" reviews + release-health + #155/#160); Samsung A-series field repro (#54/#168/#237/#223); #120 Play reply.

## New standing rules

(See retro for full text.) 1) SDK-bump merges → regenerate iOS native via `expo prebuild --platform ios` (not pbxproj hand-merge) when iOS config is plugin-driven. 2) RN 0.85 `setTimeout`/`setInterval` return `number` → type handles as `ReturnType<typeof setTimeout>`. 3) RNTL-13/rtr-19/jest-expo-56 "Invalid hook call" → jest `moduleNameMapper` react single-instance pin. 4) CocoaPods needs `LANG/LC_ALL=en_US.UTF-8`. 5) Size an upstream absorption with a throwaway `git merge --no-commit` at kickoff.

## Boot-gate result — Tier-2 RELEASE, both platforms PASS

- **Android (build 1549, Pixel 3 `8BNX1CU9Z`, clean install):** 4/4 Maestro smoke flows (launch/tabs/browse→play→**#114 surah rows**/mushaf); MainActivity foreground; zero crash markers.
- **iOS (build 1551):** SDK-56 release archive compiled + signed + uploaded clean (the native compile is the iOS gate for an SDK bump; no device/sim attached). Deployment target 16.4. First attempt failed on 15.1→16.4; fixed + committed.
- **Note:** the first Android build hung (stale gradle daemon — killed + relaunched, `./gradlew --stop` didn't take, force-killed) and the first iOS archive failed on the deployment target — both recovered; see retro.

## TestFlight / Play beta — internal only (autonomous ceiling)

- **iOS `3.1.8 (1551)`** — `com.qariah.app.beta`, TestFlight (prelive QF), **Delivery UUID `db613978-16eb-4909-b555-eb928fe11bb8`**.
- **Android `3.1.8 (1549)`** — `com.qariah.app`, Play **internal** track (prelive QF). 2-build drift vs iOS (iOS-only fix commits after the Android build; runtime-equivalent). **May need a manual "Send for review" in the Play Console** (S29 rule #6).
- **No public-beta / prod** — owner's separate GATE-2 decision (an SDK bump wants a real soak first).
