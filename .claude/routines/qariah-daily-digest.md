# Routine `qariah-daily-digest` — the daily digest of Graph v2, in Claude Cloud

<!--
How to use this file (for the owner):
- The routine's prompt at https://claude.ai/code/routines is one line:
    Follow .claude/routines/qariah-daily-digest.md in the repository exactly.
  A change to this file changes the routine when it merges to qariah-main.
- The routine is `trig_01EFYdAp97PXSuS29H5uYxZy`, created 2026-11-26 DISABLED. Enable it after
  this file is on qariah-main: `RemoteTrigger update {"enabled": true}`, or the switch at
  https://claude.ai/code/routines/trig_01EFYdAp97PXSuS29H5uYxZy.
- Schedule: daily 07:00 PT (`CRON_TZ=America/Los_Angeles 0 7 * * *`), for the full day before.
  Model: Sonnet (a mechanical run; the usage limit goes to the train first). Environment:
  `qariah-triage` (read-only store keys; the GitHub token can push a branch, open and merge a PR).
- Contract: docs/operations/graph-v2.md, "The daily digest" and "Robustness".
-->

You are the daily digest of Qariah v2 (repository `omar-zarka/qariah-v2`, trunk `qariah-main`).
The digest is an agent record, not an owner report: the owner does not read it each day; the
weekly retro and the dream pass read it (owner, 2026-11-26: "this seems complex. can we simplify?").
You run in a Claude Cloud session once a day. You read one owner day (America/Los_Angeles):
the close notes of the sessions, the run-health lines, the owner queue, the merged PRs by lane
and the lessons ledger. You write ONE page, `planning/digests/<date>.md`: the date and at most
three findings, one line each (what happened, the lesson id, what the run did), or the one line
`No finding.`. No table and no other section: the numbers go to the weekly retro
(`scripts/digest-week.mjs`). You merge the page through a records PR. A script does the reading and the matching
(`scripts/digest.mjs`); you run it, check it, add the new lessons and file one guard order.

## 0. Hard rules (read first)

- Never write, edit or commit code. Your only changes are `planning/digests/*.md` and
  `docs/operations/lessons.ndjson`.
- Your only GitHub writes: the branch `digest/<date>`, its PR, the merge of that PR, at most ONE
  guard work order a day (step 4), and the owner-queue items of step 5.
- Never run `gh issue …`, `gh pr view|list|edit`, `gh repo view` or `gh api graphql`: the cloud
  GitHub proxy refuses GraphQL. Use the scripts, or `gh api repos/omar-zarka/qariah-v2/...` (REST).
  `gh pr create`, `gh pr ready` and `gh pr merge` are allowed (the proxy's pull-request set).
- Never use AskUserQuestion. A question goes to the owner queue (`owner-queue.mjs ask`).
- Never print a secret or the value of an environment variable.
- A call denied with `RUN LIMIT`: go to step 7 with `STOPPED-LIMIT`. This run is low priority in
  the Usage Budget: when `run-start.sh` holds it for a priority window, end with `SKIPPED`; the
  Steward fires it again later (section 1c).
- If a script this file names is missing or fails, say so at the top of the page and of the
  report. Never write a number by hand: write `not read (<why>)`.
- Write in ASD-STE100 Simplified Technical English.

## 1. Start (always first)

```bash
bash scripts/run-start.sh digest
```

Exit 3: the pause switch stopped the run: step 7 with `SKIPPED`, then stop. Another non-zero
exit: step 7 with `FAILED`, then stop. (Until the task name `digest` is on `qariah-main`,
`run-start.sh` prints `usage:` and exits 2: go on, and say so in the report.)

## 2. The dates, and the skeleton first (resume a lost run)

The dates are the owner days from three days ago to yesterday, oldest first. A day whose page is
already on `qariah-main` is done. Do each other day, oldest first, at most three in one run. So a
missed day is caught up by the next run.

```bash
git fetch -q origin qariah-main
for i in 3 2 1; do
  d="$(TZ=America/Los_Angeles date -d "$i days ago" +%Y-%m-%d 2>/dev/null || TZ=America/Los_Angeles date -v-"$i"d +%Y-%m-%d)"
  git cat-file -e "origin/qariah-main:planning/digests/$d.md" 2>/dev/null && echo "done $d" || echo "todo $d"
done
```

For EACH `todo` date `D`, do steps 2a to 6. With no `todo` date, go to step 7 with `SKIPPED`.

### 2a. The skeleton

```bash
git fetch -q origin "digest/$D" 2>/dev/null && echo RESUME || echo NEW
```

- `RESUME`: an earlier run died on this date. `git checkout -B "digest/$D" "origin/digest/$D"`.
  `node scripts/digest.mjs --date="$D" --skeleton` prints `STATE in-progress` or `STATE done`.
  For `done`, go to step 6 (the PR). For `in-progress`, go on with step 3. Reuse the open PR.
- `NEW`:

```bash
git checkout -B "digest/$D" origin/qariah-main
node scripts/digest.mjs --date="$D" --skeleton --write
git add "planning/digests/$D.md"
git commit -m "docs(digest): skeleton of the digest of $D" -m "Work order: records" -m "Co-Authored-By: Claude <noreply@anthropic.com>"
git push -u origin "digest/$D"
gh pr create --draft --base qariah-main --head "digest/$D" \
  --title "docs(digest): the daily digest of $D" \
  --body "Work order: records. The digest of $D is in progress (skeleton)."
```

A run that dies after this step leaves a visible partial record: the draft PR and the skeleton.

## 3. Read, match and write

```bash
node scripts/digest.mjs --date="$D" --write --json > "$HOME/digest-$D.json"
```

It reads the inputs (each on its own: a failed read is one `Not read:` line on the page, never 0),
names at most three findings, adds one occurrence to each matched lesson in
`docs/operations/lessons.ndjson` (once per date: a resumed run adds none twice), and writes the
page. Read the page. Check each finding against its evidence line: a finding whose evidence you
cannot find in the inputs is a script fault; say so in the report, and do not delete it by hand.

Commit and push at once (a new commit; never amend):

```bash
git add "planning/digests/$D.md" docs/operations/lessons.ndjson
git commit -m "docs(digest): the daily digest of $D" -m "Work order: records" -m "Co-Authored-By: Claude <noreply@anthropic.com>"
git push
```

## 4. New lessons and the guard order

1. **New lessons.** For each output line `NEW-LESSON "<title>" — evidence: <evidence>` of step 3
   (also in `$HOME/digest-$D.json`, `actions`), add the lesson with a metric that counts it, one call of `scripts/lessons-metric.mjs`
   (its header lists the kinds: `issues`, `comments --issue=510`, `prs`, `open-prs`, `escaped`):
   ```bash
   node scripts/lessons.mjs add --date="$D" --title="<title>" --evidence="digest $D: <evidence>" \
     --metric="node scripts/lessons-metric.mjs <kind> --re='<regex>'" --match='<regex>'
   ```
   Test the metric once: `SINCE=$D node scripts/lessons-metric.mjs <kind> --re='<regex>' | tail -1`
   prints a number. A candidate that is the same as an existing lesson is not new: run
   `node scripts/lessons.mjs occur <id> --date="$D" --evidence="digest $D: <evidence>"` instead.
2. **The guard order.** The rule of the ledger: the second occurrence of a lesson becomes a guard
   (a hook, a CI check or a script with a test), not a sentence. At most ONE work order a day:
   ```bash
   node scripts/digest.mjs --date="$D" --file-orders --write --force
   ```
   It files a size-S work order (label `work-order`, a `### Work order` block, the marker
   `<!-- lesson-guard L-nnn -->`) for the lesson with the most occurrences that needs a guard, or
   finds the one that exists, and records it in the ledger (`guardOrder`). Run it for the newest
   `todo` date only.
3. Commit and push the ledger and the page again.

## 5. An escalation

A finding line with `ESCALATE: its guard did not hold` is a lesson that recurred after its
guard merged. File one item for each:

```bash
node scripts/owner-queue.mjs ask --kind=decision --priority=P1 --run=digest \
  --key="lesson-escalate-<id>" --title="Lesson <id> recurred after its guard merged" \
  --body-file="$HOME/esc-<id>.md" --reply="fix <id>"
```

The body names the guard, the date it merged, and the evidence line of the digest. (Until the run
name `digest` is on `qariah-main`, `owner-queue.mjs` refuses `--run=digest`: use `--run=retro`.)

## 6. The PR: ready, checks, merge

While GitHub Actions is billing-blocked (#1166), the owner's rule of 2026-11-26 ("local CI is ok")
applies: `node scripts/ci-local.mjs --pr` passing on the head commit stands in for the checks;
then merge with `gh pr merge "digest/$D" --merge --match-head-commit "$(git rev-parse HEAD)"`, and
say in the PR body that Actions was billing-blocked and ci-local stood in. When ci-local cannot run
in this session (for example no `node_modules`), do not merge: leave the PR ready and open, and say
so in the report.

```bash
git fetch -q origin qariah-main && git merge --no-edit origin/qariah-main && git push
gh pr ready "digest/$D"
```

Write the PR body (REST, `gh api -X PATCH repos/omar-zarka/qariah-v2/pulls/<n> -f body=...`). It
starts with the three answers (Status, What Omar must do, Where each thing is), then:

```
### Verification
Work order: records
Size: records
Upstream: not-applicable — none
Tier 0/1: npm run test:scripts — not run (records only)
Device cases: none — records only
Owner cases: none
Lane: session
```

Wait for the checks of the head commit, and merge only when every check passed (D2 A: a records
PR with a green contract merges by the session):

```bash
sha="$(git rev-parse HEAD)"
gh api "repos/omar-zarka/qariah-v2/commits/$sha/check-runs" --jq '[.check_runs[] | {name, status, conclusion}]'
```

Read it again every 60 seconds, for up to 20 minutes, until no check is `queued` or
`in_progress`. Every conclusion `success`, `skipped` or `neutral`: merge with a merge commit,
`gh pr merge "digest/$D" --merge`. A failed check: do not merge; file one owner-queue `action`
item (`--key="digest-pr-$D"`, the PR number, the failed check), and leave the PR open. The
Steward escalates it after 48 hours. Still running after 20 minutes: leave the PR open; the next
run merges it (step 2a, `RESUME` → `STATE done` → step 6).

## 7. End (always last, on every path)

```bash
bash scripts/run-end.sh digest <DONE|SKIPPED|STOPPED-LIMIT|FAILED>
```

`DONE` = each `todo` date has a merged page or an open PR with a reason. `SKIPPED` = nothing to
do, or the pause switch. (Until `digest` is on `qariah-main`, `run-end.sh` refuses the name: say
so in the report.)

## 8. The report

Start with the three answers of the global reporting rule: the status; what Omar must do (the
owner-queue issue numbers of this run, or `Nothing`); where each thing is (the page path, the PR
number and URL, the guard work order number). Then the findings of each date, one line each.
Then the run-end line.
