# Retro: the divergence audit of 2026-10-24 and its follow-ups (closed 2026-11-08)

Not a numbered sprint. One session ran the audit (10 phase-1 reports, one adversarial review), then the owner's follow-ups from 2026-10-24 to 2026-11-08. The plan is `adversarial.md`; the status is `README.md` §12. Handoff: `planning/handoffs/handoff-divergence-audit-2026-10.md`.

## Outcome

- **Upstream (thebayaan/Bayaan), from this audit:** wave 1 #390, #391, #392 merged; #380 merged; wave 2 #483, #484, #485, #486, #496, #498, #499, #500 merged. #497 is open (our reply is the last comment). B5 was not posted: upstream already has react-native-screens 4.30.1. #317 stays open (owner: skip). The RFC-023 set (#481, #487–#491, #493) came from the low-end Android work, not from this audit.
- **Downstream batches:** C1 #685, C2–C5 #686, C7 #687, C6 #688, C8 (D1 + D3) #692 — all merged. D2 retired at the Sprint 52 absorption: it took upstream #389's mini-player spacing (#789 told the resolver, #812 records it). SEM-S3 is #699 (merged on 2026-11-08 for a test on the next build).
- **Owner decisions:** D1, D2, D3, D8 made (2026-10-25). Play listing text: fixed in the repository (#690); the upload failed with a 403 (owner-queue #814). The round-up note to Osman: posted on #363 on 2026-11-08 (#363 merge, #381 answer, the local-notifications question). #317: skip.

## The metric (modified inherited text files against upstream)

| Point | Files | Lines |
|---|---|---|
| Audit start (2026-10-24) | 211 | 12,257 |
| After C1–C7 | 193 | 7,147 |
| After C8 (`6e55e2681` against its base `5a813e23`) | 192 | 6,961 |
| 2026-11-08 (`qariah-main` against `upstream/develop`, 0 behind) | 295 | 11,565 |

**Divergence grew again after the audit, by about 100 files and 4,600 lines in two weeks.** The largest files now: `services/mushaf/DigitalKhattDataService.ts` (711 lines), `components/mushaf/main.tsx` (574), `app/_layout.tsx` (427), `services/audio/ExpoAudioService.ts` (311), `config/branding.js` (290), `services/player/store/playerStore.ts` (288), `services/mushaf/MushafPreloadService.ts` (278). Most of the Mushaf growth is the RFC-023 start-up work, which waits in the open upstream PRs #487–#491 and #493; the player growth is the #748 and #763 fixes; the iPad growth is Sprint 52. Proposal: the weekly retro records this number, so a growth shows in a week, not at the next audit.

## Verification tiers

- Each batch PR: Tier 1. C2–C5 and C7 also had a device gate on the Pixel 3 and the test iPhone.
- Tier 2 for all the merged batches: the Sprint 52 internal betas 3.2.5 (4406), built from `971c500d1`, which has #685–#692.
- #699 (SEM-S3): local CI 7 of 7 at `55935d5a3`; `expo export` of both bundles (JS only, no native diff). Its Tier 2 and the owner case AUTH-13 run on the next build off `qariah-main` (owner-queue #815).
- Regression suite: case AUTH-13 added (owner). No owner case became an automated case: this was not a sprint with a Tier-2 run of its own.
- Privacy impact: the policy claimed bookmark and collection sync, and likes and comments, which the app never did. `planning/legal/` is fixed in #699; the site change is Qariah/qariah-landingpage#10 (the owner merges it).

## What went wrong

- **I reported D2 as "waits for the next sync" one day after Sprint 52 had absorbed it.** I read the merge base from a stale fetch. Rule: fetch, then check `git merge-base --is-ancestor <sha> origin/qariah-main`, before a claim about what `qariah-main` has (now in `docs/operations/standing-rules/fork-upstream.md`).
- **The Play listing upload needed a permission that nobody had checked.** The service account uploads builds but cannot commit a listing edit (403). A read-only edit works, so only the commit shows it (now in `versioning-publishing.md`).
- **The round-up draft of 2026-10-24 was out of date by the time the owner said yes:** five of its six points were done. A draft for the maintainer must be checked against the live PR states before the post.
- **GitHub Actions billing stopped the CI for a week (2026-10-25 on).** The local CI script made the merges possible.
