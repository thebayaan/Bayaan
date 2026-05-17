# Qariah v2 — Divergence Audit (Sprint 15)

**Date:** 2026-05-15
**Auditor:** Claude (via `divergence-audit` skill)
**Last audit:** Sprint 8 (implicit; no formal record). This is the first quarterly audit on the books.
**Scope:** post-Sprint-14 fork-health pass; 6+ sprints of accumulated churn.

---

## Macro signal

The fork is healthier than the row-count implies. Concrete numbers:
- `qariah-main` is **132 commits ahead** of `upstream/develop`, **0 behind**.
- Upstream `develop` produced **405 commits in the last 90 days**; weekly upstream-sync cron absorbed all of them with no leftover conflicts.
- DIVERGENCE_LEDGER.md has **195 row-anchors**; 19 rows show Resolved/Merged status (~10% turnover rate per quarter).
- Brand-string scan (Step 1) is **clean** — no hardcoded "Bayaan" / "thebayaan" outside the allowlist or comment-line exemptions.
- RFC-007 (multi-tenant config seam) merged upstream and consumed; 9+ goodwill PRs merged this quarter (#239, #240, #241, #243, #246, #247, #248, #260 just opened).

The picture: weekly-sync discipline + RFC-007 + branding-conformance lint is doing the work it was designed for. The fork's divergence surface is mostly pure-additive (auth, user-state, bundled timings, Qariah catalog, onboarding) — files Bayaan doesn't have and won't conflict on.

## Findings

### F-1. `data/changelog.json` is now Qariah-owned but not in the ledger

**Severity:** medium (housekeeping gap, not a bug).
**Discovery:** Step 3 structural diff.
**Status:** Sprint 15 round-5 (post-Sprint-14 ship) rewrote `data/changelog.json`'s most-recent entry to Qariah-specific copy ("Qariah, rebuilt on Bayaan" — 3.1.3 entry). Bayaan still maintains its own. The file is fully diverged on the v3.1+ entries; older entries remain shared.

**Action:** Add ledger row marking the file as Qariah-owned with disposition "❌ No — fork-rebrand product asset". Allowlist already covers it in the branding-conformance lint.

### F-2. S15.1 ledger row needs status update

**Severity:** low (Sprint 15 closing housekeeping).
**Status:** Pre-Sprint-15 row for `components/RecitersView.tsx` was "Local-only". As of this audit:
- Upstream PR [thebayaan/Bayaan#260](https://github.com/thebayaan/Bayaan/pull/260) opened.
- Qariah-side adoption committed (commit `e4d90cf`).
- Net Qariah divergence on this file drops from ~620 → ~10 lines (title-string override for 'rewayat').

**Action:** Update ledger row status → "Upstream PR #260 open; Qariah adopted seam; Qariah-side diff trivial post-merge".

### F-3. S15.2 RFC doc-PR not yet in ledger

**Severity:** low.
**Status:** PR [thebayaan/Bayaan#261](https://github.com/thebayaan/Bayaan/pull/261) (RFC-008 doc-only) opened during this sprint. No Qariah-side code yet — pending Osman review.

**Action:** Add a forward-looking row for `branding.listenTabTopComponent` with status "Upstream RFC-008 doc-PR #261 open; awaiting maintainer review".

### F-4. The 10 `qariah*Row` feature flags are now removal-telegraphs

**Severity:** low (cleanup, not divergence-creating).
**Status:** Pre-S15.1, these flags gated row visibility in `RecitersView.tsx`. Post-S15.1, the same gating lives in `branding.homeRowConfig`'s `enabled` field. The flags are now dead code in featureFlags.ts.

**Action:** TECH_DEBT row to remove the flags in Sprint 16 (one-sprint observation window per fork-discipline rule #2). Ledger row for `config/featureFlags.ts` updates to note the deprecation arc.

### F-5. `assets/data/timings/index.ts` (43,945 lines) is correctly ledger-tracked

**Severity:** none — informational.
**Status:** 3 mentions in ledger. The bundled Zaynab Talha timings (Sprint 8 S8.6) are accounted for. No action.

### F-6. No orphan divergences detected

**Severity:** none.
**Status:** Step 3 structural diff matched every meaningful file against an existing ledger row. No stray divergences from old upstream merges.

### F-7. Most-resolved-rows-not-yet-pruned: deferred

**Severity:** very low.
**Status:** 19 Resolved/Merged rows in the ledger. Skill instructions say "Prune only if the row is no longer informative." The Resolved rows still carry useful disposition history for quarterly audits — keeping them is the right call. No pruning needed this audit.

---

## Prioritized upstream PR queue (Sprint 15 + Sprint 16)

In priority order:

1. **🔴 HIGH — Land PR #260** (`branding.homeRowConfig`). Already opened Sprint 15 S15.1. Action: Osman ping if no review by Sprint 16 kickoff.

2. **🔴 HIGH — Land PR #261 design review** (RFC-008 listen-tab top slot). Doc-only; needs maintainer decision on the component-slot pattern. Action: Osman ping in same comment as #260.

3. **🟡 MED — RFC-008 code PR** (follow-on once #261 design is approved). ~30-line Bayaan-side change + Qariah adoption. Targets Sprint 16.

4. **🟡 MED — Sprint 14 standing PRs still open** (#245 tsx-over-ts-node, #251 verify-version-sync --fix, #255 analytics reciter_name). Action: Osman ping included in the #260/#261 comment.

5. **🟢 LOW — Sprint 16 cleanup PR:** drop the 10 dead `qariah*Row` flags after one-sprint observation window. Pure-Qariah change; no upstream PR.

## Ledger / TECH_DEBT updates required this sprint

To be applied in the S15.3 commit:

1. New ledger row for `data/changelog.json` (F-1).
2. Updated status on `components/RecitersView.tsx` row (F-2).
3. New ledger row for `branding.listenTabTopComponent` RFC (F-3).
4. New TECH_DEBT row for the dead `qariah*Row` flag cleanup (F-4 → Sprint 16).
5. Audit-log section appended to bottom of DIVERGENCE_LEDGER.md.

## How we'll know it worked

- Sprint 16 kickoff: ledger row count is roughly flat (additions for S15 work balance pruning of one or two truly-resolved rows).
- Sprint 16 kickoff: upstream PR #260 has either merged or has reviewer comments. PR #261 same.
- Sprint 16: `qariah*Row` flags removed in a single commit; no behavior change observable.

---

## Audit-log entry

```
2026-05-15 — Sprint 15 quarterly audit (first formal one).
  Findings: 7 (F-1..F-7).
  Action items: 5 ledger/TECH_DEBT updates (applied in S15.3 commit).
  Brand-string scan: clean.
  Upstream PR queue: 5 items (3 Bayaan PRs awaiting review, 1 RFC code-PR queued, 1 Qariah-side cleanup).
  Macro health: GOOD — 132 ahead / 0 behind upstream; 9+ goodwill PRs merged this quarter;
  multi-tenant seam pattern (RFC-007 → PR #260 → RFC-008) is retiring shared-file divergences as designed.
```
