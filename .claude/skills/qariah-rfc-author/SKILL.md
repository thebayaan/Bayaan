---
name: qariah-rfc-author
description: Use when you draft, revise, or open an upstream RFC (a doc-PR in docs/rfcs/ for thebayaan/Bayaan). It applies at any point — mid-sprint after upstream-first-refactor-check says "upstream it", at sprint close in qariah-post-sprint Step 10, or in non-sprint product work. It covers the RFC number, the separate worktree, the rules for the maintainer, the leak check, the owner sign-off, and the doc-PR.
---

# Write an upstream Bayaan RFC

Qariah proposes config seams and behavior contracts to `thebayaan/Bayaan` as RFCs in `docs/rfcs/`, before the code PR. This skill gives the procedure to write one. Use it each time you draft, revise or open an upstream RFC.

**`CONTRIBUTING-QARIAH.md` § "Write upstream RFCs" holds the rules.** This skill gives the steps and points to those rules. If this skill and that section disagree, the section is correct.

Run each command from your qariah-v2 checkout unless a step says otherwise. Write the RFC in a separate worktree (step 3). Never switch your own checkout to an upstream branch: that removes `.claude/` (skills and guard hooks) and `scripts/` from your session.

## Procedure

1. **Decide which case applies.**
   - **A new RFC.** Do steps 2 to 9.
   - **An open RFC PR that needs changes** (for example after maintainer review). Go to its existing worktree, or make one with `git worktree add <path> rfc/NNN-short-title`. Edit, then do steps 6, 7 and the push in step 8. Skip steps 2–4 and `gh pr create`.
   - **A merged RFC.** To extend it, write a new numbered RFC with `Builds on: RFC-NNN` in its header. Change a merged RFC in place only for errata (typos, broken links) or for its Status table ("Accepted", "Superseded by RFC-NNN").

2. **Find the next free number on upstream, not in your checkout.** A local checkout can sit on an old branch; for example, `release/3.2.0-pre-sdk56` stops at RFC-016. If the `upstream` remote is missing, add it first: `git remote add upstream https://github.com/thebayaan/Bayaan.git`. Then run:

   ```bash
   git fetch upstream
   git ls-tree --name-only upstream/develop docs/rfcs/
   gh pr list --repo thebayaan/Bayaan --state open --json number,files \
     --jq '.[] | {pr: .number, rfcs: [.files[].path | select(startswith("docs/rfcs/"))]} | select(.rfcs | length > 0)'
   ```

   Take the number after the highest one in both lists. Open RFC PRs reserve numbers that are not on `develop` yet. For example, RFC-020 got its number because #291, #299 and #302 already held 017, 018 and 019. The doc and its assets use the same number.

3. **Make a separate worktree for the RFC, off `upstream/develop`.** Write the draft only there. A fork-only file in the shared `docs/rfcs/` path on a `qariah/*` branch causes an add/add conflict at the next weekly sync.

   ```bash
   git worktree add -b rfc/NNN-short-title "$(git rev-parse --show-toplevel)/.claude/worktrees/rfc-NNN" upstream/develop
   ```

   Upstream's `CONTRIBUTING.md` requires the branch name `rfc/NNN-short-title`.

4. **Start from the template.** In the RFC worktree, copy the sections of `docs/rfcs/000-template.md`: Status table, Summary, Motivation, Decision, Alternatives considered, Consequences, How we'll know it worked, Open questions. The convention is in `docs/rfcs/001-workspace-and-rfc-convention.md`.

5. **Write it for the maintainer.** Apply the five rules in `CONTRIBUTING-QARIAH.md` § "Write upstream RFCs". Read that file in your qariah-v2 checkout, because the RFC worktree does not have it.

6. **Check the draft and its assets for fork-internal text.** Run this from your qariah-v2 checkout. It reads the storage tokens from `scripts/check-url-leaks.sh`, so it does not keep its own copy of them. Each hit is a leak: remove it.

   ```bash
   RFC_WT="$(git rev-parse --show-toplevel)/.claude/worktrees/rfc-NNN"
   TOKENS="$(sed -n "s/^GATE_TOKENS='\(.*\)'$/\1/p" scripts/check-url-leaks.sh)"
   grep -n -i -E "planning/|sprint[- ]?[0-9]|(^|[^[:alnum:]])S[0-9]{1,3}([^[:alnum:]]|$)|TECH_DEBT|DIVERGENCE_LEDGER|ACTIVE_SPRINTS|qariah-v2|omar-zarka/|${TOKENS}" \
     "$RFC_WT"/docs/rfcs/NNN-* "$RFC_WT"/docs/rfcs/assets/NNN-*
   ```

   Also look for prototype names, internal script names and fork commit SHAs. Earlier merged RFCs leaked "Sprint-23", "TECH_DEBT #36", `omar-zarka/qariah-v2` links and a storage host.

7. **Get the owner's sign-off before anything leaves this machine.** The `fork` remote (`omar-zarka/Bayaan`) is public. Show the owner the draft and the result of step 6. Do not push until the owner approves.

8. **Push and open the doc-PR** (only after step 7), from the RFC worktree:

   ```bash
   git push fork rfc/NNN-short-title
   gh pr create --repo thebayaan/Bayaan --base develop --head omar-zarka:rfc/NNN-short-title \
     --title "RFC-NNN: <short title>" --body-file docs/rfcs/NNN-<short-title>.md
   ```

   `gh` needs `--title` and `--body-file` when no terminal is attached. A contributor who is not the owner pushes to their own fork of Bayaan. That contributor also uses their own GitHub handle in `--head`.

9. **Record it in the fork, not on the RFC branch.** Add or update the `DIVERGENCE_LEDGER.md` row on the sprint branch. For non-sprint work, use a `qariah/*` branch off `qariah-main`. Give the status "Upstream PR drafted" and the PR number. Also note the RFC in the active sprint's handoff, or in project memory for non-sprint work. When the PR merges or closes, remove the RFC worktree with `git worktree remove`.

## When not to use this skill

- A change to a Qariah-internal planning doc or ADR. These are not upstream RFCs.
- A code PR that implements an accepted RFC. That is a normal upstream PR (`CONTRIBUTING-QARIAH.md` § "Upstreaming workflow").
- Errata or a Status-table change on a merged RFC. Change it in place, and skip step 2.
