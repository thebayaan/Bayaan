---
name: qariah-upstream-sync
description: Weekly upstream-sync cron for Qariah v2. Fetches thebayaan/Bayaan develop, opens a PR if there's anything to merge.
schedule: "0 18 * * 1"
schedule_human: "Mondays at 6 PM local"
enabled: true
---

# Qariah v2 Weekly Upstream Sync

Fires every Monday at 6 PM local time. Checks if `thebayaan/Bayaan develop` is ahead of `omar-zarka/qariah-v2 qariah-main`. If yes, opens a PR titled "Sync upstream (week of {date})" so the user can review + device-test before merging.

This skill keeps Qariah's fork close to upstream — every week the gap is small and reviewable, never a big-bang merge.

## Cold-start instructions for the cron

Each tick is a fresh Claude Code session. Read this whole file before doing anything.

### Step 1 — Read state

```bash
cd ~/claude/qariah-v2
git fetch upstream 2>&1 | tail -5
git log --oneline qariah-main..upstream/develop | wc -l
```

If the count is 0: nothing to sync, exit with no-op.

If the count > 0:
- Capture the list of incoming commits: `git log --oneline qariah-main..upstream/develop`
- Capture the file-change summary: `git diff qariah-main..upstream/develop --stat | head -30`

### Step 2 — Check for an existing open sync PR

```bash
cd ~/claude/qariah-v2
gh pr list --state open --search "Sync upstream" --json number,title,createdAt
```

If a sync PR is already open and unmerged: don't open a duplicate. Comment on it with the latest upstream commit count instead, so the user knows it's still pending.

### Step 3 — Create the sync branch

```bash
cd ~/claude/qariah-v2
git checkout qariah-main
git pull origin qariah-main
DATE=$(date +%Y-%m-%d)
git checkout -b chore/upstream-sync-$DATE
git merge upstream/develop --no-edit
```

If the merge has conflicts:
- Don't try to resolve them in the cron. Surface to the user.
- Reset: `git merge --abort && git checkout qariah-main && git branch -D chore/upstream-sync-$DATE`
- Open an issue (or update the existing sync PR) titled "Upstream sync conflict (week of {date})" with the conflicting files listed in the body.

If the merge is clean:
- Push: `git push -u origin chore/upstream-sync-$DATE`

### Step 4 — Open the PR

```bash
gh pr create --base qariah-main --head chore/upstream-sync-$DATE \
  --title "Sync upstream (week of $DATE)" \
  --body "$(cat <<EOF
Automated weekly upstream sync from \`thebayaan/Bayaan develop\`.

## Incoming commits

\`\`\`
{paste git log --oneline qariah-main..upstream/develop output here}
\`\`\`

## File changes

\`\`\`
{paste git diff qariah-main..upstream/develop --stat output here}
\`\`\`

## Reviewer checklist

- [ ] Cross-reference \`DIVERGENCE_LEDGER.md\` — any rows resolved by upstream commits?
- [ ] Run branding-conformance lint locally
- [ ] \`npm install\` if dependencies changed
- [ ] Build verify on iOS (\`npm run ios\`) — app launches past splash
- [ ] Build verify on Android (\`npm run android\`) — app launches past splash
- [ ] Spot-check any divergent files that upstream touched

If nothing is broken, merge. If something is broken, the cron will surface the conflict next week.
EOF
)"
```

### Step 5 — Update the divergence ledger (if applicable)

If any incoming upstream commits resolved a Qariah local-only divergence (e.g., Bayaan upstreamed a multi-tenant refactor we'd been carrying):
- Update the relevant rows in `DIVERGENCE_LEDGER.md` from "Local-only" or "Upstream PR drafted" to "Upstream PR merged."
- Commit on the sync branch: `git commit -am "chore: update divergence ledger after upstream sync"`
- Push: `git push`

### Step 6 — Surface to user

The PR opening is the surface. The user reviews when they next look at qariah-v2. Don't notify outside the PR.

## Hard rules

- **No force-push.** Ever.
- **No merging the sync PR autonomously.** Always wait for human review.
- **No conflict resolution in the cron.** Surface and let the user resolve.
- **30-minute tick budget.** If anything stalls, abort and report.
