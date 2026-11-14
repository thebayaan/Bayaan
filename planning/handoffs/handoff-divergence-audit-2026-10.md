# Handoff: the divergence audit of 2026-10-24 (closed 2026-11-08)

## Status

1. **Status:** DONE. The audit, waves 1 and 2 upstream, and batches C1–C8 are merged. SEM-S3 (#699) is merged for a test on the next build.
2. **What Omar must do:**
   - #814 — the Play listing: grant the listing permission to the service account, or paste the text. https://github.com/omar-zarka/qariah-v2/issues/814
   - #815 — the ops team runs AUTH-13 on the next build off `qariah-main`. https://github.com/omar-zarka/qariah-v2/issues/815
   - Merge the site privacy PR after you read its preview: https://github.com/Qariah/qariah-landingpage/pull/10 (a merge deploys qariah.org).
3. **Where each thing is:** the plan `planning/divergence-audit-2026-10-24/adversarial.md`; the status `planning/divergence-audit-2026-10-24/README.md` §12; the retro `planning/divergence-audit-2026-10-24/retro.md`; the wave records `planning/upstream-drafts/waves.md`; TECH_DEBT #359 (the deferred items).

## Headline

The audit cut the divergence from 211 files and 12,257 lines to 192 files and 6,961 lines. Two weeks later it is 295 files and 11,565 lines again (retro, "The metric").

## Deferred (the next sprint picks these up)

- **AUTH-13 on the first build that has #699** (owner case; #815). On a fail, add back the scope that the call needs in `services/auth/config.ts`.
- **TECH_DEBT #359:** (b) NAT-S2 the React Compiler (needs PERF-01 and Tier 2); (c) PLY-S10 `key={currentSurah}` after a device probe; (d) PLY-S9 the PlayerSheet lazy mount — unblocked, upstream #389 is in; (e) TL-S6 the Qariah-only CI steps; (g) C9 — unblocked, Bayaan #380 merged as `persistStorage()`: check whether Qariah's own guard (PR #331) can go.
- **Upstream, waiting for Osman:** #497; #363 merge and #381 answer (asked on #363, 2026-11-08); the local-notifications question (same comment; if yes, write the RFC from `planning/upstream-drafts/sprint-48/rfc-023-local-notifications.md` under a new RFC number: 023 is taken). A promised follow-up after #499: move the reciter-by-rewayat loop of `loadFollowAlongRegistry` and `computeAvailableReciters` into `TimestampFetchService`.
- **The divergence growth** (retro): the RFC-023 upstream PRs retire most of the Mushaf lines when they merge.

## New standing rules

Three rules, in `docs/operations/standing-rules/fork-upstream.md`, `versioning-publishing.md` and `oss-mirror.md` (2026-11-08).

## Boot-gate result

No build from this session. The merged batches rode the Sprint 52 Tier-2 gate on 3.2.5 (4406). #699: local CI 7/7 and `expo export` of both bundles; its device gate is the next build's Tier 2.

## Owner test cases

Owner test cases for the next build off `qariah-main`: AUTH-13 (iOS and Android) — about 10 min. Why a person: the sign-in is on Quran Foundation's page, and the consent screen shows only at a new sign-in.

## External writes

- thebayaan/Bayaan: PRs above; the round-up comment on #363 (2026-11-08).
- Play: a listing edit made and deleted (the commit failed, 403); nothing changed.
- Issues closed: #739 (the sync is merged). Owner-queue issues filed: #814, #815. Site PR: Qariah/qariah-landingpage#10.
