---
name: qariah-rfc-author
description: Use when you draft, revise, or open an upstream RFC (an RFC PR that adds or changes a file in docs/rfcs/ of thebayaan/Bayaan). It applies at any point — mid-sprint after upstream-first-refactor-check says "upstream it", at sprint close in qariah-post-sprint Step 10, or in non-sprint product work. It covers the RFC number, the RFC worktree, the rules for the maintainer, the leak check, the owner sign-off, and the RFC PR.
---

# Write an upstream Bayaan RFC

Qariah proposes config seams and behavior contracts to `thebayaan/Bayaan` as RFCs in `docs/rfcs/`, before the code PR. This skill gives the procedure to write one. Use it each time you draft, revise or open an upstream RFC.

**`CONTRIBUTING-QARIAH.md` § "Write upstream RFCs" holds the rules.** This skill gives the steps and points to those rules. If this skill and that section disagree, the section is correct.

Run each command from your qariah-v2 checkout. Write the RFC only in the RFC worktree. Never switch your own checkout to an upstream branch: that removes `.claude/` (skills and guard hooks) and `scripts/` from your session.

The RFC worktree has a fixed path under the main checkout, so every step and every session finds it:

```bash
MAIN="$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")"
RFC_WT="$MAIN/.claude/worktrees/rfc-NNN"
```

## Procedure

1. **Decide which case applies.**
   - **A new RFC.** Do steps 2 to 10.
   - **An RFC PR that is open and needs changes** (for example after maintainer review). The maintainer can push to the PR branch, so start from the PR branch:

     ```bash
     git fetch fork
     # If the RFC worktree does not exist yet:
     git worktree add --track -b rfc/NNN-short-title "$RFC_WT" fork/rfc/NNN-short-title
     # If it exists:
     git -C "$RFC_WT" merge --ff-only fork/rfc/NNN-short-title
     ```

     Then edit, and do steps 6 to 9. Skip `gh pr create` in step 9.
   - **Errata or a Status-table change on a merged RFC** ("Accepted", "Superseded by RFC-NNN"). Keep the number. Make the worktree with a `docs/` branch: `git worktree add --no-track -b docs/rfc-NNN-errata "$RFC_WT" upstream/develop`. Then do steps 6 to 9. Do not add a ledger row.
   - **An extension of a merged RFC.** Write a new numbered RFC with `Builds on: RFC-NNN` in its header. Do steps 2 to 10.

2. **Find the next free number on upstream, not in your checkout.** A local checkout can sit on an old branch; for example, `release/3.2.0-pre-sdk56` stops at RFC-016. If you do not have the `upstream` remote, add it: `git remote add upstream https://github.com/thebayaan/Bayaan.git`. Then run:

   ```bash
   git fetch upstream
   git ls-tree --name-only upstream/develop docs/rfcs/
   gh pr list --repo thebayaan/Bayaan --state open --json number,files \
     --jq '.[] | {pr: .number, rfcs: [.files[].path | select(startswith("docs/rfcs/"))]} | select(.rfcs | length > 0)'
   ```

   Take the number after the highest one in both lists. Open RFC PRs reserve numbers that are not on `develop` yet. For example, RFC-020 got its number because #291, #299 and #302 already held 017, 018 and 019. The doc and its assets use the same number.

3. **Make the RFC worktree, off `upstream/develop`.** A fork-only file in the shared `docs/rfcs/` path on a `qariah/*` branch causes an add/add conflict at the next weekly sync.

   ```bash
   git worktree add --no-track -b rfc/NNN-short-title "$RFC_WT" upstream/develop
   ```

   Upstream's `CONTRIBUTING.md` requires the branch name `rfc/NNN-short-title`.

4. **Start from the template.** In the RFC worktree, copy the sections of `docs/rfcs/000-template.md`: Status table, Summary, Motivation, Decision, Alternatives considered, Consequences, How we'll know it worked, Open questions. The convention is in `docs/rfcs/001-workspace-and-rfc-convention.md`.

5. **Write it for the maintainer.** Apply the five rules in `CONTRIBUTING-QARIAH.md` § "Write upstream RFCs". Read that file in your qariah-v2 checkout, because the RFC worktree does not have it.

6. **Commit the draft in the RFC worktree.** Write the commit message for the maintainer too: no sprint label, TECH_DEBT id or fork reference. Upstream merges with merge commits, so the messages stay in `develop`.

7. **Run the leak check:**

   ```bash
   bash scripts/rfc-leak-check.sh "$RFC_WT"
   ```

   It scans the lines that the branch adds, the untracked files (for example an SVG) and the commit messages. It reads the storage tokens from `scripts/check-url-leaks.sh`.
   - Exit 0: clean.
   - Exit 1: it prints each leak. Remove each one, commit, and run the check again. To fix a commit message, make a new commit that does not repeat the text, then ask the owner how to handle the old message. Never amend and never force-push (hard rules #6 and #8).
   - Exit 2: the check could not run. That is NOT clean. Fix the cause (for example `git fetch upstream`) and run it again.

   Also look for prototype names, internal script names and fork commit SHAs. Earlier merged RFCs leaked "Sprint-23", "TECH_DEBT #36", `omar-zarka/qariah-v2` links and a storage host.

8. **Get the owner's sign-off before anything leaves this machine.** The `fork` remote (`omar-zarka/Bayaan`) is public. Show the owner the draft, the output of step 7, and the commit messages (`git -C "$RFC_WT" log --format=%B upstream/develop..HEAD`). Do not push until the owner approves.

9. **Push, and open the RFC PR** (only after step 8):

   ```bash
   git -C "$RFC_WT" push -u fork rfc/NNN-short-title
   gh pr create --repo thebayaan/Bayaan --base develop --head omar-zarka:rfc/NNN-short-title \
     --title "RFC-NNN: <short title>" \
     --body "RFC-NNN proposes <one sentence>. Full text: https://github.com/omar-zarka/Bayaan/blob/rfc/NNN-short-title/docs/rfcs/NNN-<short-title>.md"
   ```

   `gh` needs `--title` and `--body` when no terminal is attached. Use a full URL in the body: a relative link from the RFC file does not work in a PR description. A contributor who is not the owner pushes to their own fork of Bayaan. That contributor also uses their own GitHub handle in `--head` and in the URL.

10. **Record it in the fork, not on the RFC branch.** Add or update the `DIVERGENCE_LEDGER.md` row on the sprint branch. For non-sprint work, use a `qariah/*` branch off `qariah-main`. Give the status "Upstream PR drafted" and the PR number. Also note the RFC in the active sprint's handoff, or in project memory for non-sprint work. When the RFC PR merges or closes, remove the RFC worktree: `git worktree remove "$RFC_WT"`.

## When not to use this skill

- A change to a Qariah-internal planning doc or ADR. These are not upstream RFCs.
- A code PR that implements an accepted RFC. That is a normal upstream PR (`CONTRIBUTING-QARIAH.md` § "Upstreaming workflow").
