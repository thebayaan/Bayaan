---
name: qariah-rfc-author
description: Use when you draft, revise, or open an upstream RFC (an RFC PR that adds or changes a file in docs/rfcs/ of thebayaan/Bayaan). It applies at any point — mid-sprint after upstream-first-refactor-check says "upstream it", at sprint close in qariah-post-sprint Step 10, or in non-sprint product work. It covers the RFC number, the RFC worktree, the rules for the maintainer, the leak check, the owner sign-off, and the RFC PR.
---

# Write an upstream Bayaan RFC

> **Standing rules to load first:** read `docs/operations/standing-rules/fork-upstream.md` before you start (CLAUDE.md, "Standing rules", says when each file applies).

Qariah proposes config seams and behavior contracts to `thebayaan/Bayaan` as RFCs in `docs/rfcs/`, before the code PR. This skill gives the procedure to write one. Use it each time you draft, revise or open an upstream RFC.

**`CONTRIBUTING-QARIAH.md` § "Write upstream RFCs" holds the rules.** This skill gives the steps and points to those rules. If this skill and that section disagree, the section is correct.

Run each command from your qariah-v2 checkout. Write the RFC only in the RFC worktree. Never switch your own checkout to an upstream branch: that removes `.claude/` (skills and guard hooks) and `scripts/` from your session.

**Start each command block with these lines.** Each Bash call is a new shell, so a variable from an earlier call is empty. Set `BRANCH` for the case in step 1.

```bash
MAIN="$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")"
BRANCH=rfc/NNN-short-title
RFC_WT="$MAIN/.claude/worktrees/${BRANCH//\//-}"
PR_TEXT="$RFC_WT.pr.md"
```

`RFC_WT` is a fixed path under the main checkout, so each session finds it, and no session cleanup removes it. `PR_TEXT` holds the PR title and body; it is outside the worktree, so it never goes into a commit.

## Procedure

1. **Decide which case applies.**
   - **A new RFC.** `BRANCH=rfc/NNN-short-title`. Do steps 2 to 10.
   - **An RFC PR that is open and needs changes** (for example after maintainer review). `BRANCH` is the PR's branch. The maintainer can push to it, so start from the PR branch:

     ```bash
     git fetch --multiple fork upstream
     # If the RFC worktree does not exist yet and the local branch does:
     git worktree add "$RFC_WT" "$BRANCH"
     # If neither exists:
     git worktree add --track -b "$BRANCH" "$RFC_WT" "fork/$BRANCH"
     # Then, in every case:
     git -C "$RFC_WT" merge --ff-only "fork/$BRANCH"
     ```

     Put the live PR title and body into `$PR_TEXT` first: `gh pr view <n> --repo thebayaan/Bayaan --json title,body --jq '.title, .body' > "$PR_TEXT"`. Then edit, and do steps 6 to 9. In step 9, replace `gh pr create` with `gh pr edit <n> --repo thebayaan/Bayaan --title "$(head -1 "$PR_TEXT")" --body "$(tail -n +2 "$PR_TEXT")"`.
   - **Errata or a Status-table change on a merged RFC** ("Accepted", "Superseded by RFC-NNN"). Keep the number. `BRANCH=docs/rfc-NNN-errata`. Run `git fetch upstream`, then `git worktree add --no-track -b "$BRANCH" "$RFC_WT" upstream/develop`. Edit, and do steps 6 to 9. Do not add a ledger row.
   - **An extension of a merged RFC.** Write a new numbered RFC with `Builds on: RFC-NNN` in its header. Do steps 2 to 10.

2. **Find the next free number on upstream, not in your checkout.** A local checkout can sit on an old branch; for example, `release/3.2.0-pre-sdk56` stops at RFC-016. If you do not have the `upstream` remote, add it: `git remote add upstream https://github.com/thebayaan/Bayaan.git`. Then run:

   ```bash
   git fetch upstream
   git ls-tree --name-only upstream/develop docs/rfcs/
   gh pr list --repo thebayaan/Bayaan --state open --limit 200 --json number,files \
     --jq '.[] | {pr: .number, rfcs: [.files[].path | select(startswith("docs/rfcs/"))]} | select(.rfcs | length > 0)'
   ```

   Take the number after the highest one in both lists. Open RFC PRs reserve numbers that are not on `develop` yet. For example, RFC-020 got its number because #291, #299 and #302 already held 017, 018 and 019. The doc and its assets use the same number.

3. **Make the RFC worktree, off `upstream/develop`.** A fork-only file in the shared `docs/rfcs/` path on a `qariah/*` branch causes an add/add conflict at the next weekly sync. Upstream's `CONTRIBUTING.md` requires the branch name `rfc/NNN-short-title`.

   ```bash
   git worktree add --no-track -b "$BRANCH" "$RFC_WT" upstream/develop
   ```

4. **Start from the template.** In the RFC worktree, copy the sections of `docs/rfcs/000-template.md`: Status table, Summary, Motivation, Decision, Alternatives considered, Consequences, How we'll know it worked, Open questions. The convention is in `docs/rfcs/001-workspace-and-rfc-convention.md`.

5. **Write it for the maintainer.** Apply the five rules in `CONTRIBUTING-QARIAH.md` § "Write upstream RFCs". Read that file in your qariah-v2 checkout, because the RFC worktree does not have it.

6. **Commit the draft, and write the PR text.** Commit in the RFC worktree. Write each commit message for the maintainer too: upstream merges with merge commits, so the messages stay in `develop`. Then write the PR title on the first line of `$PR_TEXT` and the body below it. In the body, link the RFC with a full URL (`https://github.com/omar-zarka/Bayaan/blob/<branch>/docs/rfcs/NNN-<short-title>.md`). A relative link from the RFC does not work in a PR description.

7. **Run the leak check** with the RFC worktree on `$BRANCH` (the check scans the worktree's HEAD, and step 9 pushes `$BRANCH`):

   ```bash
   bash scripts/rfc-leak-check.sh "$RFC_WT" upstream/develop "$PR_TEXT"
   ```

   It scans each commit on the branch (its added lines, file names and message), the net change of the branch, the uncommitted and untracked files, and the PR text. A push sends every commit, so a leak that a later non-merge commit removes still counts. (The procedure makes no merge commit on the branch.)
   - **Exit 0:** clean.
   - **Exit 1:** it prints each leak. Use the label of each hit to choose the fix:
     - **In `$PR_TEXT` or an uncommitted file:** edit the text, and run the check again.
     - **In the branch name:** before the first push, rename the branch. Move the worktree and the PR text with it, because both paths come from `BRANCH`. Then set `BRANCH` to the new name in the definition lines. After a push, ask the owner.

       ```bash
       NEW=rfc/NNN-new-title
       git -C "$RFC_WT" branch -m "$BRANCH" "$NEW" &&
       git worktree move "$RFC_WT" "$MAIN/.claude/worktrees/${NEW//\//-}" &&
       mv "$PR_TEXT" "$MAIN/.claude/worktrees/${NEW//\//-}.pr.md"
       ```

     - **In the net change of the branch:** the text is still in the files at HEAD. Fix it with the same rule as a hit in a commit (below).
     - **In a commit, before the first push of the branch:** rebuild the branch as one clean commit. Fix the files first. Then run this block, with a clean message. It rebuilds only when the fork does not have the branch. Reset to the merge base, not to `upstream/develop`: that ref can move, and the rebuilt commit would then revert upstream work. Then run step 7 again.

       ```bash
       # ls-remote exits 2 when the fork does not have the branch; only then rebuild.
       if git -C "$RFC_WT" ls-remote --exit-code --heads fork "$BRANCH" >/dev/null; [ $? -eq 2 ]; then
         git -C "$RFC_WT" reset --soft "$(git -C "$RFC_WT" merge-base HEAD upstream/develop)" &&
         git -C "$RFC_WT" add -A &&
         git -C "$RFC_WT" commit -m "<clean message>"
       else
         echo "The fork has the branch (or ls-remote failed): do not rebuild."
       fi
       ```

     - **In a commit that the fork already has:** never rewrite the branch (hard rules #6 and #8). Fix the text in a new commit. Then ask the owner whether to accept the old commit. For an accepted commit, set `RFC_LEAK_ALLOW_COMMITS="<sha>"` (7 or more characters) when you run the check again.
   - **Exit 2:** the check could not run. That is NOT clean. Fix the cause (for example `git fetch upstream`), and run it again.

   Also look for prototype names, internal script names and fork commit SHAs, which no pattern can catch. Earlier merged RFCs leaked "Sprint-23", "TECH_DEBT #36", `omar-zarka/qariah-v2` links and a storage host.

8. **Get the owner's sign-off before anything leaves this machine.** The `fork` remote (`omar-zarka/Bayaan`) is public. Show the owner the draft, the PR text, the output of step 7, the commit messages (`git -C "$RFC_WT" log --format=%B upstream/develop..HEAD`), and the list of changed files (`git -C "$RFC_WT" diff --stat upstream/develop...HEAD`). Do not push until the owner approves. After any change that the owner asks for, go back to step 7.

9. **Push, and open the RFC PR** (only after step 8). The push runs only when a fresh leak check passes, so a change made after the sign-off cannot go out unscanned:

   ```bash
   bash scripts/rfc-leak-check.sh "$RFC_WT" upstream/develop "$PR_TEXT" &&
   git -C "$RFC_WT" push -u fork "$BRANCH" &&
   gh pr create --repo thebayaan/Bayaan --base develop --head "omar-zarka:$BRANCH" \
     --title "$(head -1 "$PR_TEXT")" --body "$(tail -n +2 "$PR_TEXT")"
   ```

   `gh` needs `--title` and `--body` when it runs with no terminal. A contributor who is not the owner pushes to their own fork of Bayaan. That contributor also uses their own GitHub handle in `--head` and in the URL.

10. **Record it in the fork, not on the RFC branch.** Add or update the `DIVERGENCE_LEDGER.md` row on the sprint branch. For non-sprint work, use a `qariah/*` branch off `qariah-main`. Give the status "Upstream PR drafted" and the PR number. Also note the RFC in the active sprint's handoff, or in project memory for non-sprint work. When the RFC PR merges or closes, remove the RFC worktree and the PR text: `git worktree remove "$RFC_WT" && rm -f "$PR_TEXT"`.

## When not to use this skill

- A change to a Qariah-internal planning doc or ADR. These are not upstream RFCs.
- A code PR that implements an accepted RFC. That is a normal upstream PR (`CONTRIBUTING-QARIAH.md` § "Upstreaming workflow"). Run the same leak check before its push.
