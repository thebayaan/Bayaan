# Handoff — Sprint 31 (DevOps: disaster-recovery + onboarding + automation)

**Closed:** 2026-06-06 · **Branch:** `sprint-31-qariah-devops` · **Base:** `qariah-main @ a4799a3`

## Headline

All 6 story groups (A–F) landed. Qariah is now restorable on a clean Mac, onboardable for a collaborator, and the weekly upstream-sync toil is a real GitHub Action. Boot-gate now opens a reciter profile (#114). 3 upstream Bayaan PRs out (A1/A2 device-tested, RFC-019 doc-only). **Zero app-runtime code changed** — no publish owed.

## What landed

6 commits (`8ed3c71` → `17182c0`), +880/−208 across 11 files. All docs/scripts/workflow/skill — no `.ts/.tsx/.js/.jsx` source.

- **S31.A (disaster-recovery)** — `qariah-media-proxy` pushed to **private** GitHub `omar-zarka/qariah-media-proxy`; `scripts/backup-secrets.sh` (staged 6 secrets → user uploaded to 1Password → deleted `/tmp` staging); `DISASTER_RECOVERY.md` (inventory table + clean-Mac restore runbook).
- **S31.B (onboarding)** — `.env.example` reframed into 4 sections with the owner-only publishing surface documented (dropped dead Supabase/Bayaan-API/EAS keys; added the ~25 in-use keys); `ONBOARDING.md` with the explicit shared-vs-owner-only secret split.
- **S31.C (automation)** — `.github/workflows/upstream-sync.yml` (real weekly cron `0 16 * * 1`; dedup-guard → merge on dated branch → clean opens PR / conflict opens issue / never auto-merges); retired the dead declarative `qariah-upstream-sync/SKILL.md`; `docs/operations/automation-inventory.md` (8 GH Actions + scheduled-tasks audited, with PAT-setup note).
- **S31.D (boot-gate, #114)** — `.claude/skills/qariah-boot-gate-verify/SKILL.md` Android step 6: open single-rewayah reciter → assert surah rows render (not skeleton).
- **S31.E (#93)** — RFC-019 doc-only → [thebayaan/Bayaan#302](https://github.com/thebayaan/Bayaan/pull/302).
- **S31.F (#120 A1/A2)** — A1 [thebayaan/Bayaan#300](https://github.com/thebayaan/Bayaan/pull/300) (dispose Skia paragraphs), A2 [thebayaan/Bayaan#301](https://github.com/thebayaan/Bayaan/pull/301) (bound/clear pageLayoutsCache). Both **device-tested on Pixel 3 release build** (24 page-turns + 18 verse-scrolls + layout-mode churn → zero native crash; test-plan tables in PR bodies).

## What didn't land / changed

- **Upstream-sync host pivoted scheduled-task → GitHub Action** mid-sprint (user denied the scheduled-task, chose the Action). The plan file still reads "scheduled-task" (kickoff snapshot); the inventory + `weekly-upstream-sync-status.md` + retro carry the final decision.
- **No beta/prod publish** — DevOps deliverables don't change the binary (still `3.1.8 (1271)`). Skip recorded per post-sprint Step 14.
- **iOS `.p12` export** — `backup-secrets.sh` prints the interactive export command rather than running it (passphrase entry is interactive); user handled the actual export + 1Password upload.

## Deferred to Sprint 32 (pickup list)

1. **Perf Phase 2 — defer the bundled DB-import services.** The real ~3s cold-start lever (Sprint 30's headline finding: removing Mushaf-preload only bought ~0.6s down to the ~1.4s DB-import floor). This was Sprint 31's *original recommended* scope before the DevOps redirect — highest-value app-perf work queued. See `planning/perf-audit-2026-06-04.md` + Sprint 30 retro.
2. **TECH_DEBT #121 — set `UPSTREAM_SYNC_PAT`** (owner action; user deferred). Fine-grained PAT, `omar-zarka/qariah-v2`, Contents + Pull-requests RW → repo secret. Until then the weekly sync PR opens but doesn't auto-run CI. Steps in `docs/operations/automation-inventory.md`.
3. **TECH_DEBT #122 — confirm `promote-beta-to-prod.yml` green** on its next 2-day cron (monitor; fixed in PR #50).
4. **TECH_DEBT #120 A3/A5/A6/A7** — remaining Track-A goodwill PRs (card memo / virtualize profile surah list / ReciterImage cachePolicy / follow-along per-key selector). **Queue is now 7 open** (#291/#292/#298/#299/#300/#301/#302) — over the ~6 soft cap (S29 rule #3); drain before opening more.
5. **Absorb #300/#301/#302 on merge** — A1/A2 via the next `upstream/develop` sync; RFC-019 retires Qariah's `TimestampFetchService` hot-file divergence to the seam (code-PR follows Osman's shape feedback on the `hasSource` probe).
6. **TECH_DEBT #105** — `audioStreamProxy` RFC (still not prod-soaked; re-deferred from S31).
7. **Standing carryovers** — #107 (asset-gating go-live, user-gated), #115 (ReciterProfile.tsx recurrence watch), #118 (adhkar audio upstream A8 seam), #111 (Android splash logo), #71, #80, #94, #112, plus the older bucket B/C rows.

## New standing rules (full text in retro)

1. A fork's release build is a faithful test proxy for an upstream PR when the touched files are byte-identical to `upstream/develop`.
2. For a memory/perf PR, lead with falsifiable safety evidence (crash-test across recompute/unmount cycles), not a PSS A/B you can't isolate.
3. Run the URL-leak guard at close even on doc-only sprints — runbooks + `.env.example` are where bucket names leak.
4. Write down automation status (`automation-inventory.md`) or it rots silently.
5. DevOps sprint → run the static gates that *can* fire, skip the publish, and say so explicitly.

## Boot-gate result

No app-runtime code changed → no fresh both-platform launch or publish owed (binary = shipped `3.1.8 (1271)`). Static gates at close: `tsc --noEmit` ✅ (exit 0), branding-conformance ✅ (no scanned source touched), URL-leak guard ✅ (after fixing 2 caught bucket-name leaks). The S31.D boot-gate addition is dogfooded by its own criteria; exercised on the next real boot-gate.

## TestFlight / Play

**n/a — no publish this sprint** (no binary change). Latest shipped: internal beta `3.1.8 (1271)` (2026-06-05, ambient-off) + public beta `3.1.8 (1261)` (hotfix). VERSION_CODE_OFFSET 242.
