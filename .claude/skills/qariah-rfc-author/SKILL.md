---
name: qariah-rfc-author
description: Use when you draft, revise, or open an upstream RFC (a doc-PR in docs/rfcs/ for thebayaan/Bayaan). It applies at any point — mid-sprint after upstream-first-refactor-check says "upstream it", at sprint close in qariah-post-sprint Step 10, or in non-sprint product work. It covers the RFC number, the branch, the maintainer-facing rules, the mock, the owner sign-off, and the doc-PR.
---

# Write an upstream Bayaan RFC

Qariah proposes config seams and behavior contracts to `thebayaan/Bayaan` as RFCs in `docs/rfcs/`, before the code PR. This skill gives the procedure to write one. Use it each time you draft, revise or open an upstream RFC.

**`CONTRIBUTING-QARIAH.md` § "Authoring upstream RFCs" holds the rules.** This skill gives the steps and points to those rules. If this skill and that section disagree, the section is correct.

## Procedure

1. **Decide: a new RFC or an update.** If the RFC that you extend is merged upstream, write a **new numbered RFC** with `Builds on: RFC-NNN` in its header. Change a merged RFC in place only for errata (typos, broken links) or for its Status table ("Accepted", "Superseded by RFC-NNN").

2. **Find the next free number on upstream, not in your checkout.** A local checkout can sit on an old branch (for example `release/3.2.0-pre-sdk56` stops at RFC-016). Run:

   ```bash
   git fetch upstream
   git ls-tree --name-only upstream/develop docs/rfcs/
   gh pr list --repo thebayaan/Bayaan --state open --json number,files \
     --jq '.[] | {pr: .number, rfcs: [.files[].path | select(startswith("docs/rfcs/"))]} | select(.rfcs | length > 0)'
   ```

   Take the number after the highest one in both lists. Open RFC PRs reserve numbers that are not on `develop` yet: RFC-020 got its number because #291, #299 and #302 already held 017, 018 and 019. The doc and its assets use the same number.

3. **Create the branch first, off `upstream/develop`.** Write the draft on this branch, never on a `qariah/*` branch: a fork-only file in the shared `docs/rfcs/` path causes an add/add conflict at the next weekly sync. In a qariah-v2 worktree:

   ```bash
   git switch -c rfc/NNN-short-title upstream/develop
   ```

   `rfc/NNN-short-title` is the branch name that upstream's `CONTRIBUTING.md` requires. If the `upstream` remote is missing, add it: `git remote add upstream https://github.com/thebayaan/Bayaan.git`.

4. **Start from the template.** Copy the sections of `docs/rfcs/000-template.md`: Status table, Summary, Motivation, Decision, Alternatives considered, Consequences, How we'll know it worked, Open questions. The convention is in `docs/rfcs/001-workspace-and-rfc-convention.md`.

5. **Write it for the maintainer.** Apply the five rules in `CONTRIBUTING-QARIAH.md` § "Authoring upstream RFCs" (self-contained, one recommendation, no fork-internal context, build on merged RFCs, a committed mock for UX changes).

6. **Check the draft for fork-internal text.** Each hit is a leak. Remove it.

   ```bash
   grep -n -E 'planning/|Sprint [0-9]|S[0-9]+\.|TECH_DEBT|DIVERGENCE_LEDGER|qariah-v2|omar-zarka/|ACTIVE_SPRINTS' docs/rfcs/NNN-*.md
   ```

   Also check for prototype names, internal script names and fork commit SHAs. Earlier merged RFCs leaked "Sprint 23", "TECH_DEBT #36" and `omar-zarka/qariah-v2` links.

7. **Get the owner's sign-off before anything leaves this machine.** The `fork` remote (`omar-zarka/Bayaan`) is public. Show the owner the draft and the result of step 6. Do not push until the owner approves.

8. **Push and open the doc-PR** (only after step 7):

   ```bash
   git push fork rfc/NNN-short-title
   gh pr create --repo thebayaan/Bayaan --base develop --head omar-zarka:rfc/NNN-short-title
   ```

   A contributor who is not the owner pushes to their own fork of Bayaan and uses their own GitHub handle in `--head`.

9. **Record it on `qariah-main`, not on the RFC branch.** In a qariah-main worktree, add or update the `DIVERGENCE_LEDGER.md` row with the status "Upstream PR drafted" and the PR number. Note the RFC in the active sprint's handoff, or in project memory for non-sprint work.

## When not to use this skill

- A change to a Qariah-internal planning doc or ADR. These are not upstream RFCs.
- A code PR that implements an accepted RFC. That is a normal upstream PR (`CONTRIBUTING-QARIAH.md` § "Upstreaming workflow").
- Errata or a Status-table change on a merged RFC. Change it in place, and skip step 2.
