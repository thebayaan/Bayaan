---
name: qariah-rfc-author
description: Use when drafting, revising, or opening an upstream RFC / doc-PR for thebayaan/Bayaan — anything in docs/rfcs/ headed upstream. Triggers from anywhere in the lifecycle (mid-sprint after upstream-first-refactor-check says "upstream it", at sprint close in qariah-post-sprint Step 10, or non-sprint product work). Covers RFC numbering, the maintainer-facing authoring rules, the embedded mock, and the doc-PR off `upstream/develop` + owner sign-off flow.
---

# Authoring an upstream Bayaan RFC

Qariah's upstream collaboration runs on RFCs (`docs/rfcs/`) — config seams and behavior contracts proposed to `thebayaan/Bayaan` before the code PR. This skill is the procedure for writing one well. It fires whenever you're about to draft, revise, or open an upstream RFC, regardless of where you are in the sprint lifecycle.

**The authoring rules are owned by `CONTRIBUTING-QARIAH.md` § "Authoring upstream RFCs" — that is the single source of truth.** This skill executes the procedure and carries the rules only as a terse checklist; if the two ever disagree, the doc wins.

## Procedure

1. **New RFC vs revise-in-place.** If the RFC you're extending is already merged upstream, write a **new numbered RFC** with `Builds on: RFC-NNN` in the header — do not rewrite the merged one. Revise a merged RFC in place only for errata (typos, broken links).
2. **Pick the next free number — check OPEN RFC PRs, not just merged `develop`.** `ls docs/rfcs/*.md` gives the *merged* numbers, but in-flight RFC PRs reserve numbers that aren't on `develop` yet. Also run `gh pr list --repo thebayaan/Bayaan --state open --search "RFC"` and skip any number an open PR claims. (RFC-017 shipped as #309, then had to renumber to 020 mid-review because #291/#302 already owned 017 on branches — invisible on `develop`.) The doc and its asset(s) share the number.
3. **Start from the template.** Mirror the section skeleton in `docs/rfcs/000-template.md` (Status table · Summary · Motivation · Decision · Alternatives considered · Consequences · How we'll know it worked · Open questions). Convention reference: `docs/rfcs/001-workspace-and-rfc-convention.md`.
4. **Write it for the maintainer** (rules + rationale in CONTRIBUTING-QARIAH § Authoring upstream RFCs):
   - **Self-contained** — no links to fork-only docs, prototypes, sprint labels, or internal scripts; reference only the shared `docs/rfcs/` tree and real shared code paths (`file.ts:line`).
   - **Recommend, don't menu** — pick the shape; rejected designs go under "Alternatives considered."
   - **Strip fork-internal context** — data-prerequisites, rollout gating, fork-only component work, and the exploration history that produced the decision stay in fork planning.
   - **Include a committed mock** for any UX-touching RFC — a self-contained, **tenant-neutral** wireframe at `docs/rfcs/assets/NNN-*.svg` (not a Qariah-branded screenshot), embedded with a relative path.
5. **Self-review against the rules before opening anything.** Cheapest catch: grep the draft for `planning/`, sprint labels (`S\d`), prototype names, and internal script names — any hit is fork-internal leakage.
6. **Open the doc-PR from a branch off `upstream/develop`, then surface for owner sign-off.** Per CONTRIBUTING § Upstreaming workflow: branch off `upstream/develop` in a qariah-v2 worktree → push to the `fork` remote (`omar-zarka/Bayaan`) → PR to `thebayaan/Bayaan develop`. Opening the PR is outward-facing — surface it for the owner first; never auto-open.
7. **Record it.** Add/Update the `DIVERGENCE_LEDGER.md` row (status "Upstream PR drafted"), and note it in the active sprint's handoff or the project memory if the work is non-sprint.

## When NOT to use

- Editing a Qariah-internal planning doc or ADR — those aren't upstream RFCs; the maintainer-facing rules don't apply.
- A code PR that follows an already-accepted RFC — that's a normal upstream PR (CONTRIBUTING § Upstreaming workflow), not an RFC draft.
- Pure errata on a merged RFC — fix in place; skip the new-number step.
