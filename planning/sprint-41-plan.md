# Sprint 41 — SDK-56 launch-base consolidation + freeze-fix landing

**Kickoff:** 2026-07-11, autonomous via `qariah-sprint-run` (GATE-1 approved: base = SDK 56 / merge #257 · adopt PRs #208 + #262 · full story set "Approve all").
**Branch:** `sprint-41-qariah-launch-consolidation`, base `qariah-main @ ffe3f8fb` (post-#257 merge).
**Worktree:** `.claude/worktrees/trusting-mcnulty-f6907c`

## Goal

Consolidate the SDK-56 launch base (PR #257 merged at kickoff + absorb the remaining `upstream/develop` delta incl. the RFC-019 code), land the never-merged js-thread-freeze fix (PR #208), clear the merge-gated Bucket-A debt (#167/#168/#169), and ship a fresh internal beta (build > 1562) as the launch candidate.

## Stories

### S41.0 — Land the launch base (✅ DONE at kickoff, pre-branch)
PR [#257](https://github.com/omar-zarka/qariah-v2/pull/257) updated (qariah-main's 1 new commit merged in; the red **EAS Update Preview** check root-caused to **TS5112** — TypeScript 6.0 hard-errors with no emit when files are passed on the CLI while `tsconfig.json` exists — fixed with `--ignoreConfig` in `.github/workflows/eas-update-preview.yml` + `scripts/eas-cloud.sh`, reproduced + verified locally, CI green end-to-end incl. the 4m34s bundle publish) and **MERGED to `qariah-main` via MERGE COMMIT `ffe3f8fb`**. Closes #247.

**Merge-commit (not squash) rationale — candidate standing rule:** squash-merging an *upstream-absorption* PR re-severs the `upstream/develop` merge-base, so every future sync replays the whole SDK-56 conflict surface (the S29-rule-#4 cosmetic-count pathology, but at 32-conflict scale); it would also have dropped the commit count to 1263 → build 1518 < the 1562 Play floor, forcing `VERSION_CODE_OFFSET` surgery. The merge commit preserves the merge-base (S41.1 sees only the 25 genuinely-new commits) and keeps builds monotonic (count 1314 → build 1569).

### S41.1 — Absorb the remaining upstream delta (RFC-019 adoption)
`git merge upstream/develop` (the 2026-07-06 batch: 11 Qariah-authored PRs round-tripping home + the gorhom pin — take-ours/no-op — with **net-new = RFC-019 code [#305](https://github.com/thebayaan/Bayaan/pull/305)**: `branding.timestampLocalProvider` + coverage-list seam in Bayaan core). Adopt the seam so the Zaynab-Talha bundled-timings `'local'` source becomes config-only wiring, retiring the hand-patched `TimestampFetchService.ts` divergence (dropped twice before by wholesale takes — S24 rule #4 site).
**Acceptance:** merge clean · `tsc` + Jest green · Zaynab Talha resolves a timestamp source (unit-level now, device check at close) · DIVERGENCE_LEDGER row retired · TECH_DEBT #93 → RESOLVED · issue #260 closed.

### S41.2 — Land PR #208 (js-thread-freeze fix, incident #184) *(GATE-1 approved adoption)*
Re-apply [#208](https://github.com/omar-zarka/qariah-v2/pull/208)'s fix onto the sprint branch (169 behind main; content re-applied, not rebased): narrow `components/SurahItem.tsx`'s `queue.tracks`/`currentIndex`/`playback.state` subscriptions to per-row boolean selectors (verified still-broad on main at lines 88–90), + gate PlayerSheet's heavy QuranView mount on `sheetMode === 'full'`. Two-stage review; device verification at close (play-tap responsiveness on a large-catalog reciter; no regression on profile list / mini-player / full player expand).
**Acceptance:** fix on the sprint branch + reviewed · Pixel-3 release check green · #208 closed as superseded-by-sprint-PR with a comment · #184 commented with fix-in-build for lifecycle auto-close.

### S41.3 — Prettier 3.8.1 tree-wide reflow (TECH_DEBT #167)
One isolated `npx prettier --write .` commit (no logic changes; kept separate for blame).
**Acceptance:** `prettier --check .` green · `tsc` + Jest still green · TECH_DEBT #167 → RESOLVED.

### S41.4 — Upstream maintenance (Bayaan #306 + #168 chore PRs)
Rebase [thebayaan/Bayaan#306](https://github.com/thebayaan/Bayaan/pull/306) (RFC-018 code — CHANGES_REQUESTED + CONFLICTING after develop moved) onto `upstream/develop`, address Osman's review, push + point-by-point reply. Open the timer-type chore PR(s) from TECH_DEBT #168 (3 byte-identical `ReturnType<typeof setTimeout>` fixes Bayaan needs on RN 0.85).
**Acceptance:** #306 MERGEABLE + replied · chore PR open · TECH_DEBT #168 → REPORTED.

### S41.5 — AndroidManifest share-intent collapse (TECH_DEBT #169)
Collapse the tripled SEND/SEND_MULTIPLE intent-filter pairs (6 → 2) — cleanest via `expo prebuild --platform android`, preserving Qariah's manifest annotations (POST_NOTIFICATIONS / AD_ID-strip cross-reference comments).
**Acceptance:** 1 pair of share filters · annotations intact · Android boot-gate green at close · TECH_DEBT #169 → RESOLVED.

### S41.6 — Triage pass
(a) Attribute the 2026-07-04 **QARIAHV2-G recurrence** (#164 reopened) by build/cohort — old 1345/1347 public-beta vs SDK-56 internal builds; update `docs/operations/triage-state.md` + the issue. (b) **#259** MIUI Play-crash: frame-lineage check (`classifyAppLineage` discipline — v1 Flutter vs v2 RN vs MIUI-system noise). (c) **#261** iOS "network connection lost": disposition (likely benign network noise → filter/fingerprint or close). (d) Review + **merge PR [#262](https://github.com/omar-zarka/qariah-v2/pull/262)** (worktree env bootstrap, ops-only) *(GATE-1 approved adoption)*.
**Acceptance:** each item has a comment/label/ledger disposition; code changes only if trivially safe.

### Close — standard `qariah-post-sprint`
Tier-2 RELEASE boot-gate BOTH platforms (Android: Pixel-3 `.maestro` smoke — launch/tabs/browse→play/**#114 surah rows**/mushaf — + S41.2 play-tap + S41.1 timestamps checks; iOS: release archive + upload) · full Jest + branding-conformance + URL-leak · retro + handoff + CLAUDE.md + DIVERGENCE_LEDGER + TECH_DEBT · **INTERNAL-only beta both platforms** (iOS `com.qariah.app.beta`, Play internal track; build ≥ 1569) · ACTIVE_SPRINTS close · **GATE 2 report**.

## Divergences planned
Net **−1**: RFC-019 adoption retires the `'local'`-timestamps divergence. No new divergences anticipated.

## Upstream PRs planned
Fix-push to existing #306; NEW timer-type chore PR (#168). No new RFCs (RFC-020 [#309](https://github.com/thebayaan/Bayaan/pull/309) awaits Osman's re-review — not scoped).

## Loop-drafted PRs to adopt (post-sprint Step 0.6)
None — digest `awaiting-merge` bucket = 0. Non-loop adoptions approved at GATE 1: **#208** (S41.2), **#262** (S41.6d).

## Boot-gate verification plan
- **Baseline (kickoff):** `npm install` ✓ (SDK-56 lockfile) + `tsc --noEmit` + Jest — static-proportionate per the Sprint-40 precedent: the merged tree is byte-equivalent to the device-verified 1549/1551 builds + the 6-day-soaked 1562 internal beta, so a kickoff device launch would re-verify already-device-verified content. Full RELEASE device gate at close.
- **Close (Tier-2):** RELEASE both platforms as described in Close above.

## Collision check (kickoff Step 0.5)
Zero `Active`/`Closing` sprints in the manifest → branch off `qariah-main`. **External-state-write claims:** `qariah-main` merges (#257 done at kickoff; #262; the sprint PR itself is owner-gated at GATE 2), pushes to `omar-zarka/Bayaan` PR branches (#306 + new chore), GitHub issue closes/comments (#247 done, #260, #208, #164, #259, #261, #184), internal TestFlight + Play **internal** upload at close. **No R2 mutation; DATA_VERSION stays 9.** Reserved counters: DIVERGENCE_LEDGER "2026-07-11 — Sprint 41" section; TECH_DEBT **#170+**.

## Out of scope (owner levers, re-flagged at GATE 2)
Prod promote (#155/#160 — the master lever for the five Play "won't open" reviews) · mirror flip-public (#161) · #258 rotation device verify (fix now on main via #257; issue stays open pending owner's TestFlight check) · RFC-020 code (#309 sign-off pending) · `UPSTREAM_SYNC_PAT` (#121) · privacy page (#136) · diagnostics rollout dial (#152).
