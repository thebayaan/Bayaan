# Qariah v2 — Divergence Audit (Q2 2026)

**Date:** 2026-05-06 (post-Sprint 6 close-out)
**Auditor:** Claude (per `.claude/skills/divergence-audit/SKILL.md`)
**Inputs:**
- `DIVERGENCE_LEDGER.md` (97 ledger rows, version at commit `c276877`)
- `TECH_DEBT.md` (24 rows, S6.3-authored)
- `~/claude/Bayaan` `develop` @ `ebf37ea` (post-RFC-007 merge)
- `qariah-main` @ `8c934e3` (Sprint 6 close-out)

**Cadence:** First quarterly audit since fork. Six sprints of debt accumulated.

**Constraint:** This document proposes changes — it does NOT modify `DIVERGENCE_LEDGER.md` directly. All status corrections below are recommendations for review.

---

## Summary

| Section | Count |
|---|---|
| Total ledger rows reviewed | 81 (rows 17-97; row numbers are line-based) |
| Rows to drop (obsolete) | 0 |
| Rows ready for upstream PR | 4 candidates |
| Status corrections proposed | 3 |
| Permanent-fork verifications | All ❌-marked rows confirmed valid |
| Quality issues | 2 (one duplicate cluster, one stale phrasing) |

Hardcoded-brand-string scan: clean. All 28 `Bayaan` / `thebayaan` matches outside the allowlist are in source-code comments — covered by S6.2's comment-aware lint filter. No regressions found.

Structural diff (`upstream/develop..qariah-main`): 207 files / +13,960 / -1,130. Every diverging file is accounted for in the ledger or in `packages/bayaan-*` (which are upstream-owned and inherited verbatim via merges).

---

## Section 1 — Rows to drop (obsolete)

**None.** Bayaan upstreamed two pieces of multi-tenancy this quarter (RFC-007 + CatalogProvider seam), but Qariah's ledger already correctly reflects those as **Resolved** (rows 19, 31) or **Partial / awaiting upstream consumer migration** (row 32). No row has been silently obsoleted by upstream.

---

## Section 2 — Rows ready for upstream PR (NEW candidates)

Sprint 6 already filed PRs **#239** (rows 58 + 59), **#240** (row 60), **#241** (row 78). The audit found four additional ✅Yes-marked rows that have been Local-only since their sprint of origin, are small/generic, and have not been PR'd. Each is a clean-cut quick win.

### Candidate A — Row 33 (Sprint 1): `branding-string refactor` consumer call sites

**Status:** Already covered by **PR #237** (open at upstream, awaiting review).
**Action:** No new PR needed. Chase the review on #237. If stale > 1 month from now, ping Osman.
**Note:** Row 83 cross-references this — TECH_DEBT.md row #11 is correctly flagged as "Already aligned with PR #237 (pre-S6 sync)."

### Candidate B — Row 17 (Sprint 0): Multi-tenant `.gitignore` template

**Why upstream:** `.claude/skills/` and `.claude/scheduled-tasks/` distinguish project-versioned tooling from machine-local Claude state (`.claude/settings.local.json`, `scheduled_tasks.lock`). Bayaan's blanket `.claude/` ignore is a defensible default but cuts off a use case that any fork or contributor with Claude Code skills will hit.
**Effort:** ~30 min PR. 6-line change to `.gitignore` + a CONTRIBUTING.md note explaining the convention.
**Risk:** Near-zero. Pure ignore-rule loosening; existing Bayaan contributors are unaffected.
**Cross-ref:** TECH_DEBT.md row #6 ("OPEN — package as a small upstream PR in a future sprint").

### Candidate C — Row 70 (Sprint 5): `migrate-v3-to-r2.ts` pipe → temp-file fix

**Why upstream:** `spawnSync({input})` deadlocks when stdin > 64KB OS pipe buffer — this is a generic Node anti-pattern, not Qariah-specific. Bayaan has no analogous migration script today, but a CONTRIBUTING.md standing-rule callout (or a one-page docs/ note) would prevent future contributors from hitting the same deadlock in any new ffmpeg/sharp/binary-stdin tooling. **Update:** TECH_DEBT.md row #15 already flags this approach (deferred).
**Effort:** ~1 hour. Doc-only PR; no code touched in upstream.
**Risk:** Zero — pure documentation.
**Recommendation:** **Defer to Sprint 8+.** Lower priority than B; the standing rule is already captured in CLAUDE.md and TECH_DEBT.md for Qariah.

### Candidate D — Row 61 (Sprint 4): `verify-catalog-urls.ts` magic-byte sniff augmentation

**Why upstream:** Sprint 3 / Sprint 5 lessons (Safa codec mismatches; Sprint 5 found 10 more) demonstrate HEAD-200 + Content-Type alone is insufficient for catalog integrity. Bayaan ships its own `migrate-rewayat-to-r2.ts` and would benefit from a verifier with the same defense-in-depth.
**Effort:** ~2 hours — port the magic-byte sniff into a generic `scripts/verify-catalog-urls.ts` for Bayaan, parameterized for their catalog shape.
**Risk:** Low. New file; no upstream behavior changes.
**Caveat:** Currently marked `❌ No — Qariah-specific` because the script depends on Qariah's catalog.json shape. **Reclassification proposed:** the sniff *technique* is generic, even if the script body isn't — Sprint 4 implementation conflated the two.
**Recommendation:** **Defer to Sprint 8+.** Useful but not a Sprint 7 priority; Sprint 7 should focus on store-launch deliverables (external TestFlight, listing graphics).

### Candidate E — Row 92 (Sprint 6): `tsx` over `ts-node`

**Why upstream:** Generic developer-experience improvement. `tsx` is faster, has zero-config TS support, and is the modern default. Bayaan still uses `ts-node` (or `npx tsx` ad-hoc) — standardizing on `tsx` would be a 1-file `package.json` change + a few script invocations.
**Effort:** ~1 hour. Mechanical.
**Risk:** Low. `tsx` is API-compatible for the use cases Bayaan has.
**Recommendation:** **Sprint 7 candidate.** Smallest, safest of the remaining quick wins.

### Summary of new candidates

| Priority | Candidate | Ledger row | Effort | Notes |
|---|---|---|---|---|
| 1 | E — `tsx` over `ts-node` | 92 | ~1 hr | Mechanical; small `package.json` PR. |
| 2 | B — Multi-tenant `.gitignore` | 17 | ~30 min | Smallest of all. Worth bundling with E. |
| 3 | D — `verify-catalog-urls.ts` sniff | 61 | ~2 hr | Defer to Sprint 8+. |
| 4 | C — pipe → temp-file CONTRIBUTING note | 70 | ~1 hr | Lowest priority; documentation only. |

---

## Section 3 — Status corrections proposed

These are rows whose printed status is technically correct but slightly out-of-date or imprecise post-Sprint 6.

### Correction 1 — Row 83 — Status drift on PR #237 absorption

**Current text:** `Local-only (Sprint 6); becomes "merged" once #237 merges`
**Reality:** PR #237 is **OPEN** at upstream as of 2026-05-06, awaiting review. Status text is accurate but the audit confirms #237 has not progressed since it was filed (2026-05-06T12:27:08Z — Sprint 6 close).
**Proposed action:** Add a "last verified" date and a "ping cadence" note:
> Status: Local-only (Sprint 6); awaiting upstream review on **[#237 OPEN](https://github.com/thebayaan/Bayaan/pull/237)** (filed 2026-05-06). Last audit: 2026-05-06. **Ping Osman if still open by 2026-06-06.**

### Correction 2 — Rows 58 + 60 + 78 — Surface PR numbers in status

**Current text (row 58):** `Local-only (Sprint 4)`
**Current text (row 60):** `Local-only (Sprint 4)`
**Current text (row 78):** `Local-only (Sprint 5 S5.6)`

**Reality:** Sprint 6 (S6.6) bundled rows 58+59 into PR #239, row 60 into #240, row 78 into #241. The ledger row 94 documents the PR filings but rows 58, 60, 78 themselves still say "Local-only" with no PR cross-link.
**Proposed action:** Append `(folded into PR #239 / #240 / #241 — Sprint 6 S6.6, awaiting upstream review)` to each.

### Correction 3 — Row 32 — Tighten "blocked on upstream consumer migration"

**Current text:** `Trigger: a future Bayaan-side PR (likely surfaces during the @bayaan/audio extraction series or as a follow-on to RFC-006).`
**Reality:** RFC-006 doesn't exist yet at upstream — RFC-001 through RFC-005 are merged or in flight (PR #238 OPEN for RFC-005). The row's reference to "follow-on to RFC-006" is forward-looking; no harm but should be aligned with the actual RFC numbering once Bayaan's roadmap surfaces it.
**Proposed action:** Soft edit — change `as a follow-on to RFC-006` to `as a follow-on to a future RFC after RFC-005` or leave a `// TODO: re-verify RFC number when Bayaan publishes the roadmap`.

---

## Section 4 — Permanent-fork verifications

All `❌ No — fork-only forever` rows were spot-checked against upstream `develop`. **All remain valid.** Highlights:

- Rows 22, 25, 26 (native `ios/Qariah*`, `android/com/qariah/app/`, R2 catalog + audio): confirmed Qariah-only by definition.
- Rows 41-47 (`services/auth/`, onboarding stack, `data/onboardingPages.ts`, OAuth deps): upstream has no auth surface; row 79 correctly reflects "idle but provisioned."
- Rows 54-57 (`services/userState/`): upstream has no user-state sync; ADR-0003 + Option A pivot (rows 75-76) correctly mark this as "deferred infra."
- Rows 81-89 (Sprint 6 R2 / catalog tooling): all ❌ No, all upstream-irrelevant by file path.
- Rows 24, 35-39, 91, 96-97 (governance docs, planning artifacts, Qariah skills, TECH_DEBT.md, HANDOFF.md rotation): all ❌ No by definition.

**No multi-tenancy openings missed.** Bayaan did not surface a "user-state sync seam," "auth provider abstraction," or analogous extension point this quarter that would re-classify Qariah's ❌ rows.

---

## Section 5 — Quality issues

### QI-1 — Duplicate cluster on `branding-conformance.yml`

Three rows describe the same file at three sprints:
- Row 38 (Sprint 0): `CI lint against hardcoded brand strings`
- Row 34 (Sprint 1): `branding-conformance.yml allowlist` — extended allowlist
- Row 90 (Sprint 6): `branding-conformance.yml — comment-aware filter + ...`

These aren't duplicates — they document evolution. But row 38 is now subsumed by row 90 (the comment-aware lint replaces what row 38 documents at a higher level). Row 34 is also fully described by row 90's later text.

**Proposed action:** Add a "see also" cross-reference to rows 34 and 38 pointing to row 90 as the current authoritative description, or fold all three into a single row with sprint-evolution bullets. The cleaner option is to leave them and add an audit note. **Recommendation:** Leave as-is for ledger-archaeology value; add a one-line cross-ref `(superseded by row 90)` to rows 34 and 38.

### QI-2 — Row 19's status text is overlong + technical

Row 19 (`config/branding.{js,d.ts}`) has the longest status cell in the ledger — 8 lines of dense text mixing ✅ resolution + the rationale for `.js` over `.ts`. Consider:
- Splitting the technical (`.js` runtime + `.d.ts` types) reasoning into a comment-only doc (it's already in `feedback_expo_app_config_imports.md` memory).
- Trimming the status to: `**Resolved (2026-05-06 upstream sync, merge 6875df2):** Schema harmonized with upstream Branding interface. Qariah extension fields preserved via QariahBranding extends Branding.`

**Recommendation:** Cosmetic; defer.

---

## Section 6 — Audit log entry (proposed for ledger)

The skill (Step 5) calls for an "Audit log" section in the ledger noting the date and key findings. Proposed text to **append at the bottom** of `DIVERGENCE_LEDGER.md`:

```markdown
## Audit log

### 2026-05-06 — Q2 2026 (post-Sprint 6 close-out)

- 81 ledger rows reviewed. 0 obsolete; 4 new upstream-PR candidates (rows 17, 61, 70, 92).
- 3 status corrections proposed (rows 58, 60, 78, 83 surface their PR numbers; row 32 RFC-numbering soft edit; row 83 last-audit-date stamp).
- 2 quality issues — duplicate cluster on branding-conformance.yml (rows 34, 38, 90); row 19 status text overlong. Both cosmetic.
- Hardcoded-brand-string scan: clean. S6.2 comment-aware lint holding up.
- Permanent-fork rows: all confirmed valid against upstream develop @ ebf37ea.
- Top action: chase PR #237 + #239/240/241 reviews; queue rows 17 + 92 for a Sprint 7-or-later upstream-goodwill mini-PR.
- See: planning/divergence-audit-2026-Q2.md
```

(If accepted, this gets added in a follow-up commit alongside the row-level corrections from Section 3.)

---

## Top 3 actionable next steps

1. **Chase upstream PR reviews.** PRs #237 / #239 / #240 / #241 are all open. If still open by 2026-06-06, ping Osman per the maintainer-alignment principle in CLAUDE.md.
2. **Queue rows 17 + 92 as Sprint 7-or-later goodwill PRs.** Both are <1 hour mechanical changes. Could bundle into a single chore PR if the diff stays tiny.
3. **Apply Section 3 status corrections to DIVERGENCE_LEDGER.md** in a docs commit when convenient (e.g., next sprint's pre-kickoff sync). Surface the open PR numbers on rows 58/60/78/83 so future audits don't re-discover them.

---

## Process feedback

The skill itself worked well. One refinement: Step 1's brand-string scan command excludes `ios` and `android` directories blanket-style — that's correct for native-asset paths like `ios/Bayaan/Images.xcassets/...` (legitimate upstream artifact paths), but means we'd miss any Java/Swift source-code regressions if those existed. Not a defect today; flag for Sprint 7+ if Qariah ever ships custom native code.
