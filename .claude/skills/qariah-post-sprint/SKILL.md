---
name: qariah-post-sprint
description: Closes out a Qariah v2 sprint with fork-discipline. Extends the original post-sprint workflow with two extra steps for divergence-ledger maintenance and branding-conformance verification. Use this skill when the user says "close out the sprint", "wrap up the sprint", "post-sprint", "sprint is done" in the Qariah v2 context. For Qariah v2 specifically — the original post-sprint skill remains correct for the quran-core project.
---

# Qariah v2 Post-Sprint Workflow

This skill extends the original 9-step post-sprint workflow with two Qariah v2-specific steps. Run all 11 steps in order to close out a sprint cleanly before the next kickoff.

The standard 9 steps are inherited from `~/.claude/skills/post-sprint/SKILL.md`:
1. Land remaining sprint work via PR
2. Cross-PR architectural sweep (optional)
3. Implement review fixes
4. Mark sprint COMPLETE
5. **Boot-gate verification** (iOS + Android both build and launch past splash — non-negotiable)
6. Device acceptance-criteria verification
7. Retrospective
8. Update CLAUDE.md and TECH_DEBT.md
9. Update memory and compact session

The two Qariah v2 additions:

---

## Step 10 — Divergence-ledger update

Open `~/claude/qariah-v2/DIVERGENCE_LEDGER.md`.

For each new divergence introduced this sprint:
- Add a row with: Area, Divergence, Reason, Upstream-able? (✅ / ⚠️ / ❌), Status, Sprint number.
- For "Upstream-able? = ✅" rows: queue the upstream PR. If the multi-tenant refactor is straightforward, draft the PR before closing the sprint.
- For "Upstream-able? = ⚠️ Partial" rows: separate the upstream-able piece from the Qariah-specific piece. PR the upstream piece; document the Qariah-specific piece for future revisit.
- For "Upstream-able? = ❌" rows: confirm with maintainer alignment that the divergence is genuinely Qariah-only-forever.

For divergences *removed* this sprint (because Bayaan upstreamed equivalent functionality, or because the divergence is no longer needed):
- Update the row's status to "Resolved" with a one-line note on what closed it.
- Or remove the row entirely if it's no longer informative.

Cross-reference: any new file in `services/auth/`, `services/userState/`, `assets/data/catalog.json`, `config/branding.ts`, or `config/featureFlags.ts` is by definition a divergence and needs a ledger row.

---

## Step 11 — Branding-conformance pre-flight

Run the branding-conformance check locally before the merge:

```bash
cd ~/claude/qariah-v2
grep -rEn 'Bayaan|thebayaan' \
  --include='*.ts' --include='*.tsx' --include='*.js' --include='*.jsx' \
  --exclude-dir=node_modules --exclude-dir=.git --exclude-dir=ios --exclude-dir=android \
  . 2>/dev/null | grep -vE 'config/branding\.(ts|js|d\.ts)|DIVERGENCE_LEDGER|planning/|docs/|README|CHANGELOG|LICENSE|CONTRIBUTING|CODE_OF_CONDUCT|GOVERNANCE|TRADEMARKS|THIRD_PARTY|SECURITY|package\.json|package-lock\.json|pnpm-lock\.yaml|\.github/PULL_REQUEST_TEMPLATE|\.github/ISSUE_TEMPLATE|\.github/workflows/branding-conformance\.yml' || echo "✓ No hardcoded brand strings"
```

If matches appear:
- Move the string to `config/branding.ts` and read from there at the call site.
- If the call site can't reasonably read from config (e.g., it's an i18n key, a translation, or a comment that's referencing a fact about Bayaan): add the file path to the allowlist in `.github/workflows/branding-conformance.yml` and document the exception in the divergence ledger.

CI will catch this on the PR but running it locally avoids a retry.

---

## When to use this skill

- Closing a sprint in Qariah v2 (not in the quran-core archived project).
- User says "close out", "wrap up", "post-sprint", "sprint is done."

## When NOT to use this skill

- Closing a sprint in `~/claude/quran-core` (the archived RN rewrite). Use the original `post-sprint` skill there.
- Non-sprint cleanup (use Bayaan's CONTRIBUTING.md guidance directly).
