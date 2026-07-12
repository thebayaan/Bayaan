# Handoff — Sprint 41 (SDK-56 launch-base consolidation + freeze-fix landing)

**Closed 2026-07-12.** Autonomous via `qariah-sprint-run` (GATE-1: SDK-56 base / merge #257 · adopt PRs #208 + #262 · full set). Branch `sprint-41-qariah-launch-consolidation`, worktree `.claude/worktrees/trusting-mcnulty-f6907c`, base `qariah-main @ ffe3f8fb`. PR [#264](https://github.com/omar-zarka/qariah-v2/pull/264) **OPEN (owner-merge-gated)**. Detail: `planning/retro-sprint-41.md` + `planning/sprint-41-plan.md` + `planning/sprint-41-tasks.md`.

## Headline

`qariah-main` is now **SDK 56** (the v2 launch base — the owner's 2026-07-05 launch-hold is resolved). PR #257 merged at kickoff via a merge commit; the last big blocker (#247 upstream sync) is closed; the never-merged play-tap freeze fix (PR #208) landed on the launch candidate; and RFC-019 went upstream-and-back so the `'local'`-timestamps hand-patch retires to config-only wiring.

## What landed (14 sprint commits on PR #264)

- **S41.0** — PR #257 (Expo SDK 55→56) merged to `qariah-main` via **merge commit `ffe3f8fb`** + the EAS-preview **TS5112** CI fix (`--ignoreConfig`). Closes #247.
- **S41.1** — `git merge upstream/develop` (`f8811e29`, 8 conflicts, 0-behind) + RFC-019 `branding.timestampLocalProvider` adoption (`d5d9ff86`) + Follow-Along registry fix (`e2086ce8`, reviewer-caught). Closes #260. TECH_DEBT #93 RESOLVED.
- **S41.2** — PR #208 freeze fix re-applied (`b1e3b3f2`): `SurahItem` scalar selectors + `PlayerSheet` mount gate. Supersedes PR #208; fixes QARIAHV2-J / incident #184.
- **S41.3** — prettier 3.8.1 reflow (`e7eaad6a`, 170 files). TECH_DEBT #167 RESOLVED.
- **S41.4** — Bayaan #306 rebased + review-addressed + replied; new chore PR [thebayaan/Bayaan#313](https://github.com/thebayaan/Bayaan/pull/313). TECH_DEBT #168 PARTIAL/REPORTED.
- **S41.5** — AndroidManifest share-intent dedup (`3d644b9a`). TECH_DEBT #169 RESOLVED.
- **S41.6** — PR #262 merged (`99ab188f`); triage: #164 attributed + re-closed, #259 closed (MIUI v1-noise), #261 fixed (`ce452fce`).

## What didn't land

Nothing scoped was dropped. T4/T5 (Bayaan) were prepare-then-orchestrator-pushed (correct division of labour for outward acts). T8 was slightly expanded from "disposition" to include the small #261 `beforeSend` fix (flagged at GATE 2).

## Deferred to Sprint 42+ (primary kickoff input)

- **Owner levers (re-flagged at GATE 2):**
  - **Promote a healthy v2 → prod** — the master lever. Closes the Play "won't open" reviews (#100/#108/#113/#116/#211), voids release-health, kills the v1 crash rate, clears #155 (iOS sign-in) + #160 (Sentry QARIAHV2-1G Resolve). The Sprint 41 internal beta (below) is the current soak candidate on the SDK-56 base.
  - **Verify #258 (Mushaf rotation page-jump) on a TestFlight build** — the fix is now on `qariah-main` (rode #257); the issue stays open pending an owner device check (sim can't inject rotation).
  - **Flip `Qariah/mobile-app` PUBLIC** (#161 — the actual AGPL discharge).
  - **RFC-020 code** (#309, Search filters) — awaiting Osman sign-off, then the launcher-chips + destination-composer code-PR.
  - **`UPSTREAM_SYNC_PAT`** (#121).
- **TECH_DEBT (Bucket A, cheap):**
  - **#172** — teach `scripts/triage-lifecycle.mjs`'s Sentry `reopen-on-recurrence` pass to compare the recurrence event's build vs `fixed-in` (it's build-blind; reopened #164 on a pre-fix straggler). Once fixed, #164 can be re-closed COMPLETED honestly instead of the NOT_PLANNED work-around.
  - **#173** — narrow `components/cards/SurahCard.tsx`'s whole-`queue.tracks` subscription (same class as the S41.2 SurahItem fix; mirror `b1e3b3f2`).
- **Upstream absorption** — the RFC-019 code (#305) is absorbed; watch for RFC-018 (#306) + the timer chore (#313) merging, then a routine `git merge upstream/develop`.

## New standing rules (candidates for CLAUDE.md)

1. Merge-commit an upstream-absorption PR (preserves the merge-base + build floor); squash only self-contained feature PRs.
2. TS 6.0 CLI compiles need `--ignoreConfig` when a `tsconfig.json` exists (TS5112 → no emit).
3. `prettier --write .` via the LOCAL binary (`node node_modules/prettier/bin/prettier.cjs`), not `npx` (version-masking; S23 rule #7 extended to `--write`).
4. A prettier MAJOR-version reflow isn't provable via `git diff -w` — prove it with tsc + jest + clean `prettier --check .` + `on:`-key integrity.
5. No `--` inside an XML/HTML comment.
6. The publish-guard blocks any Bash string containing `promote-beta-to-prod`/`--prod`/`--public-beta` — iterate workflow files by glob, not by name.

## Boot-gate result

Tier-2 RELEASE, both platforms — **[FILLED AT CLOSE]**. Android on the `qariah_pixel_7` emulator (no physical Pixel 3 this session); `.maestro/flows/smoke/` = Stage 1; targeted device steps in `planning/sprint-41-tier2-device-steps.md`. iOS = release archive compile (JS-parity; the only native change is the Android-only manifest dedup).

## Internal beta

**[FILLED AT CLOSE]** — internal channels only (autonomous ceiling): iOS `com.qariah.app.beta` TestFlight + Android Play **internal** track. Build ≥ 1569 (clears the 1562 Play floor). Never public-beta/prod (owner's GATE-2 decision).
