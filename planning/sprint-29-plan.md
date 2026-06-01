# Sprint 29 — Upstream maintenance + divergence retirement + Bucket-A sweep

**Status:** ACTIVE. Branched off `qariah-main @ 1377db7` (after Sprint 28 merged + PRs #43/#44 landed — base fully settled).
**Branch:** `sprint-29-qariah-upstream-maintenance`.
**Worktree:** `~/claude/qariah-v2-sprint-29`.
**Kickoff:** 2026-06-01.

## Goal

Clear the overdue upstream sync, retire the divergences our own merged PRs made redundant, sweep the autonomous-closable tech-debt rows, and open the doable upstream chore + doc-only-RFC PRs.

## Context (re-baseline, 2026-06-01)

- **Sprint 28 (asset access gating) merged + closed** (PR #46, `d6b5de7`); public beta live both platforms. **PRs #43 (Sentry fixes) + #44 (version-numbering docs) merged** this session. `qariah-main` HEAD `1377db7`. ACTIVE_SPRINTS shows no Active/Closing sprints → Step 0.5 clean → branched off `qariah-main` (no overlap).
- **Perf investigation concluded** (no runtime regression — debug-build + fresh-install ART artifact, hard-rule #15). The Adhkar-skip cold-start half **already landed** on main (`0d9bc2d`). The Mushaf-preload-defer half and the Android-splash-logo observation were both **dropped by user decision** (2026-06-01) — see "Dropped from scope" below.
- **Upstream sync overdue:** `upstream/develop` ≈119 commits ahead. Mostly squash-merge artifact (S27.0 content already in main, but S27/S28 squash-merges dropped merge-base linkage). Genuinely-new content: **#284** (pbxproj marketing-version sync), **#285** (RFC-014 `playerMushafScrollBehavior` code), **#286** (RFC-015 `timestampCdnBase` code), **#288** (Expo SDK 56 roadmap doc), **#290** (PR-287 follow-ups), + a `rewayat-db` hotfix. Merge required to absorb new content AND re-establish linkage.
- **Open upstream Qariah-authored PRs:** #291 (RFC-017 server-driven config), #292 (download-guard chore). Tier-2 re-ping not due (< 7 days as of 2026-06-01).

## Stories

### S29.0 — Upstream absorption (`git merge upstream/develop`)
Merge ≈119 commits; hand-resolve preserving Qariah divergences; grep merged config files for duplicate keys (standing rule). Real conflict surface is #284/#285/#286/#288/#290 + rewayat-db hotfix; most files already match.
**Retires on absorption:**
- TECH_DEBT **#88** fully — RFC-015 (#286) now upstream-canonical; drop the `services/timestamps/TimestampFetchService.ts` branding-conformance allowlist entry.
- RFC-014 (#285) — confirm Qariah's `playerMushafScrollBehavior` adoption is a config-only delta.
- TECH_DEBT **#84** (RecentReciterCard, #281) → Resolved.
- Sprint 25 mirror divergence rows (#280–#283) → Resolved.
- Re-apply check (Sprint-24 rule #4): confirm #93 (`'local'` timestamp source) survives any wholesale-take of `TimestampFetchService.ts`.
**Acceptance:** `tsc --noEmit` clean; branding-conformance green; no duplicate config keys; Qariah divergences intact; merge commit on the sprint branch.

### S29.1 — Bucket-A tech-debt sweep
- **#91** — add `'no-dupe-keys': 'error'` to `.eslintrc.cjs`; verify it triggers on a synthetic dup-key object literal; confirm `lint.yml` picks it up.
- **#89** — remove orphaned `branding.shareWatermark` from `config/branding.{js,d.ts}` + `QariahBranding` type; drop the ledger row.
- **#90** — fix or delete `scripts/generate-icons.js` `ios/Bayaan` → `ios/Qariah` path.
**Acceptance:** `tsc --noEmit` clean; lint green with new rule; each row marked RESOLVED.

### S29.2 — Upstreaming: goodwill chore PRs to Bayaan
- **#87** — `credits.tsx` JSX literals chore PR ("Bayaan team" footer + "Bayaan wouldn't be possible…" intro → `branding.appName`/config).
- **#81** — `keyboardShouldPersistTaps` chore PR — pick (a) wire prop through to `LegendList`, or (b) drop from interface (Osman offered both in #274 reply).
- **#91 mirror** — `no-dupe-keys` ESLint rule as a Bayaan chore PR.
**Acceptance:** each PR opened, small/focused/Osman-mergeability shape; TECH_DEBT rows → REPORTED.

### S29.3 — Upstreaming: doc-only RFC(s) (Sprint-15 standing rule)
Bundle 1–3 doc-only RFCs (shape-first; code-PR follows on Osman feedback):
- **#98** — `branding.communityReflectionsProvider` (+ paired `ayahCommunityReflectionsComponent` getter, RFC-008 pattern). Pre-flight grep Bayaan for prior community-content mentions.
- **#93** — `branding.timestampLocalProvider` (bundled timing data seam; retires the recurring `TimestampFetchService.ts` re-apply).
- **#105** — `branding.audioStreamProxy` (Sprint 28's asset-proxy seam; pairs with the catalog-URL env-move already on main).
**Acceptance:** doc-only RFC PR(s) opened; TECH_DEBT rows → REPORTED with PR links.

### S29.4 — Boot-gate + governance close + beta
`qariah-boot-gate-verify` both platforms (debug at kickoff, release before publish). DIVERGENCE_LEDGER "Sprint 29" section; TECH_DEBT pruning (#84/#88/#89/#90/#91 closes); retro + handoff; ACTIVE_SPRINTS close row; TestFlight beta + Play beta. **Note:** the already-landed Adhkar-skip (`0d9bc2d`) ships with this sprint's beta — boot-gate confirms it.

## Dropped from scope (user decision, 2026-06-01)

- **Mushaf-preload cold-start defer** (was the deferred half of TECH_DEBT #110). User: "I don't think we need to do this work at all. Let's just remove it completely. We can come back to it if we need to optimize the boot times." #110 re-dispositioned: Adhkar-skip LANDED (`0d9bc2d`); Mushaf-defer **not pursued** — revisit only if boot-time optimization becomes a priority.
- **Android native splash logo investigation** (TECH_DEBT #111). User: "I'm not sure this is actually an issue. It was only occurring on the performance optimization branch… strike this from the ledger, and we can come back to it if it shows back up." #111 **struck** — only ever observed on the discarded perf branch's instrumented build; treat as a non-signal unless it reproduces on a normal build.

## Out of scope (Bucket C / blocked / trigger-gated)

- **#107 / #108 / #109** — Sprint 28 asset-gating PROD go-live (S28.3 ops-console emit + S28.4 shared-catalog rewrite + media-mirror retire + cron). User-gated, sequenced (hard-rule #14). Separate go-live.
- **#104 / #106** — asset-gating Tier 2 (HMAC) / Tier 3 (attestation). Trigger-gated.
- **#80** R8/Proguard, **#83** expo/expo POST_NOTIFICATIONS (CLA), **#94** Play SA JSON (user/GCP), **#95** shareBaseUrl DNS/AASA, **#97** ops-console CF Pages recreate, **#99** QR deeplink, **#112** withQfCall body capture (trigger-gated), **#71** light/tinted logo source PNG.

## Divergences planned (cross-ref ledger)

- `.eslintrc.cjs` `no-dupe-keys` (S29.1) — ✅ mirror upstream (S29.2).
- `branding.shareWatermark` removal (S29.1) — retires an existing ledger row.
- S29.0 absorption rows — ✅ already upstream.

## Upstream PRs planned

- Goodwill chores: #87 credits literals, #81 keyboardShouldPersistTaps, #91 no-dupe-keys mirror.
- Doc-only RFCs: #98 communityReflectionsProvider, #93 timestampLocalProvider, #105 audioStreamProxy (bundle as bandwidth allows).
- Tier-2 re-ping on #291/#292 only if they cross 7 days during the sprint.

## Reserved counters

- **DIVERGENCE_LEDGER:** new "Sprint 29" section (S29.1 sweep rows).
- **TECH_DEBT:** closes #84/#88/#89/#90/#91; **#111 struck**, **#110 re-dispositioned** (this session); #112 already added (withQfCall, via PR #43); further sweep discoveries → #113+.
- **DATA_VERSION:** no bump (stays at 9 from Sprint 28; S28 go-live catalog rewrite is separate, out of scope).

## Collision check (hard-rule #14 / Step 0.5)

Zero Active/Closing sprints (Sprint 28 merged + closed). Live R2 settled (Sprint 28 left beta media-mirror + DATA_VERSION 9; S29 writes no catalog). TestFlight/Play beta slot uncontested. Upstream PR queue: #291/#292 open, no file overlap with S29's planned chore/RFC PRs. **No collision → branched off `qariah-main`.**

## Boot-gate verification plan

- Kickoff: `qariah-boot-gate-verify` (variant debug, both platforms) against the fresh worktree.
- Pre-publish: `qariah-boot-gate-verify` (variant release) against the publish-target SHA.
