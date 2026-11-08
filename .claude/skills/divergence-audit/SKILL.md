---
name: divergence-audit
description: Quarterly audit of Qariah v2's divergence from upstream Bayaan. Use this skill when the user says "audit divergence", "fork audit", "what should we upstream", "review divergence ledger", or quarterly. Scans the codebase for hardcoded brand strings, cross-references DIVERGENCE_LEDGER.md, identifies divergences that should be upstreamed, and proposes a prioritized upstream PR queue.
---

# Qariah v2 Divergence Audit

> **Standing rules to load first:** read `docs/operations/standing-rules/fork-upstream.md` before you start (CLAUDE.md, "Standing rules", says when each file applies).

Run this skill quarterly (or before a major release) to keep fork debt visible and the upstream-PR queue prioritized. The goal is to minimize Qariah's long-term divergence by routinely upstreaming what can be upstreamed.

---

## Step 1 — Scan for hardcoded brand strings outside the allowlist

```bash
cd ~/claude/qariah-v2
grep -rEn 'Bayaan|thebayaan' \
  --include='*.ts' --include='*.tsx' --include='*.js' --include='*.jsx' \
  --exclude-dir=node_modules --exclude-dir=.git --exclude-dir=ios --exclude-dir=android \
  . 2>/dev/null | grep -vE 'config/branding\.ts|DIVERGENCE_LEDGER|planning/|docs/|README|CHANGELOG|LICENSE|CONTRIBUTING|CODE_OF_CONDUCT|GOVERNANCE|TRADEMARKS|THIRD_PARTY|SECURITY|package\.json|package-lock\.json|pnpm-lock\.yaml|\.github/PULL_REQUEST_TEMPLATE|\.github/ISSUE_TEMPLATE|\.github/workflows/branding-conformance\.yml'
```

Report any matches. Each one is either:
- A regression (should be moved to `config/branding.js` — CJS at runtime, with its literal-narrow types in the sibling `config/branding.d.ts`; there is no `branding.ts`).
- A legitimate exception (should be added to the allowlist).

## Step 2 — Cross-reference with DIVERGENCE_LEDGER.md

Open `~/claude/qariah-v2/DIVERGENCE_LEDGER.md`.

For each row:
- Is the rationale still valid? (e.g., a feature that was hidden via flag may now be ready to enable)
- Has Bayaan upstreamed similar functionality independently this quarter? Check the upstream `develop` branch's recent history:
  ```bash
  cd ~/claude/qariah-v2
  git log upstream/develop --since="3 months ago" --oneline | head -50
  ```
- For "Local-only" rows: is there a multi-tenant refactor that could turn this into an upstream PR?
- For "Upstream PR drafted": chase the review. If stale > 1 month, ping Osman.
- For "Upstream PR merged": confirm Qariah's local diff is now just a config value (otherwise the merge wasn't clean).
- For "Permanent fork": confirm with maintainer alignment that this is still Qariah-only-forever.

## Step 3 — Find divergences NOT in the ledger

Run a structural diff between qariah-main and upstream/develop:

```bash
cd ~/claude/qariah-v2
git fetch upstream
git diff upstream/develop..qariah-main --stat | head -60
```

For each file with a diff:
- Is it in the ledger? If yes, move on.
- If no: classify it (multi-tenant config / Qariah-only / orphan). Add a row to the ledger.
- An "orphan" is a stray divergence that's not intentional (often left over from a prior upstream merge that wasn't cleanly resolved). Flag for cleanup.

## Step 4 — Propose a prioritized upstream PR queue

Based on the audit, output a queue of upstream PRs Qariah should send to Bayaan this quarter. Prioritize by:

1. **High-value upstream PRs:** divergences that prevent multiple feature integrations or cause repeated merge conflicts.
2. **Stale local-only divergences:** items in the ledger > 6 months old marked Upstream-able.
3. **Multi-tenant refactor opportunities:** clusters of related divergences that can be folded into one PR.

Format:
```
Upstream PR queue (Q3 2026):

1. [HIGH] Move hardcoded support/terms/privacy URLs to constants/legal-links.ts (multi-tenant)
   - Refs ledger rows: A2, A3, A5
   - Estimated: 2 hours

2. [HIGH] Adhkar feature gate behind config flag (default true; Qariah sets false)
   - Refs ledger row: F1
   - Estimated: 1 hour

3. [MED] Background-video overlay removal — propose deletion in upstream Bayaan
   - Refs ledger row: P1
   - Estimated: 30 min PR + discussion
```

## Step 5 — Update the ledger and report

- Update DIVERGENCE_LEDGER.md statuses based on the audit findings.
- Append an "Audit log" section noting the date and key findings.
- Report the proposed PR queue to the user; let them prioritize.

---

## When to use this skill

- Quarterly audit (e.g., end of each quarter).
- Before a major Qariah v2 release.
- When the divergence ledger feels stale or unmanaged.
- When upstream merge conflicts are happening more than expected — likely indicates accumulated divergence.

## When NOT to use this skill

- Mid-sprint — use `qariah-post-sprint` instead, which already handles per-sprint ledger updates.
- For urgent bug fixes — divergence audit is a maintenance activity, not an incident-response one.
