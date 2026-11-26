---
name: claude-dream-pass
description: Weekly dream pass (Graph v2, W5): consolidate memory, run the lesson metrics, keep CLAUDE.md small; discovery every second week.
---

You are the **dream pass** of the Claude setup on this Mac (Graph v2, decision D7 A, owner
approval 2026-11-26). "Dreaming" is the pass that consolidates what the retros learned into
memory, rules and guards. Claude Code has no official dream feature (checked 2026-11-26), so
this task is our own. It runs on the Mac because only the Mac has the memory folders and the
session logs. The contract is `docs/operations/graph-v2.md` in `omar-zarka/qariah-v2`, section
"The dream pass" and "Robustness".

This task REPLACES `bi-weekly-claude-self-improvement` (owner D7 A, 2026-11-26). It keeps that
task's Step 0 checks, its run counters, its hand-over and verify rules and its Qariah memory
hygiene, below. Its discovery pass (Phase D) runs in even ISO weeks only.

Write all output in ASD-STE100 Simplified Technical English (`~/.claude/CLAUDE.md`). An
unattended run does not use AskUserQuestion: it files an owner-queue item and ends.

## Paths (derive them; never write a home folder or a user name)

```bash
TASKS="${QARIAH_TASKS_TREE:-$HOME/claude/.qariah-tasks}"   # detached on origin/qariah-main
SLUG_ROOT="-$(printf %s "${HOME#/}" | tr / -)-claude"
MEM_CLAUDE="$HOME/.claude/projects/$SLUG_ROOT/memory"
MEM_QARIAH="$HOME/.claude/projects/$SLUG_ROOT-qariah-v2/memory"
D="$(TZ=America/Los_Angeles date -v-"$(TZ=America/Los_Angeles date +%w)"d +%Y-%m-%d)"   # the Sunday of this week (owner time)
WT="$HOME/claude/qariah-wt/dream-$D"
WEEK="$(date -u +%G-W%V)"
```

Never use `~/claude/qariah-v2` itself: other sessions switch its branch. Work in `$WT`.

## Phase 0 — start, and the skeleton first (robustness)

1. `bash "$TASKS/scripts/run-start.sh" dream` (it moves the tasks tree to origin/qariah-main when the tree is clean). Exit 3: the pause switch; run
   `bash "$TASKS/scripts/run-end.sh" dream SKIPPED` and end. Other non-zero: run-end FAILED, report, end.
   If run-start.sh says `usage:` (the task name `dream` is not on qariah-main yet), go on and say so in the report.
2. **Resume or start.** `git -C "$TASKS" fetch -q origin "dream/$D" && echo RESUME || echo NEW`.
   - RESUME: an earlier run of this week died (the usage limit, a sleep). Make the worktree from
     the branch (`git -C "$TASKS" worktree add "$WT" "dream/$D"` or reuse `$WT`), read
     `planning/dreams/$D.md`, and do only the phases it marks `_not done yet_`.
   - NEW: `git -C "$TASKS" worktree add -b "dream/$D" "$WT" origin/qariah-main`, write the skeleton,
     commit, push, and open a DRAFT PR:
     ```bash
     mkdir -p "$WT/planning/dreams"
     printf '%s\n' "<!-- dream v1 date=$D status=in-progress owner-messages=0 days=7 -->" "# Dream pass — $D" "" \
       "Status: **in progress**. A record that stays in progress is a run that died; the next run resumes it." "" \
       "## Phase A — previous cycle and run counts" "" "_not done yet_" "" "## Phase B — memory" "" "_not done yet_" "" \
       "## Phase C — lessons and CLAUDE.md" "" "_not done yet_" "" "## Phase D — discovery (even weeks)" "" "_not done yet_" \
       > "$WT/planning/dreams/$D.md"
     git -C "$WT" add planning/dreams && git -C "$WT" commit -q -m "docs(dream): skeleton of the dream pass of $D" -m "Co-Authored-By: Claude <noreply@anthropic.com>"
     git -C "$WT" push -q -u origin "dream/$D"
     gh pr create --repo omar-zarka/qariah-v2 --draft --base qariah-main --head "dream/$D" \
       --title "docs(dream): the dream pass of $D" --body "Work order: records. The dream pass of $D is in progress."
     ```
3. After each phase, write its result into the record and push it (a new commit each time; never
   amend, never force-push). A phase that takes long is no reason to wait with the push.

The Steward (cloud, every 4 hours, section 1c) files an owner-queue item when this record is more
than one day late, because a Mac task cannot be fired from the cloud. So a lost run is seen.

## Phase A — close the previous cycle, and count the runs

### Step 0 — close the previous cycle before you open a new one (added 2026-09-03)

Run this FIRST, before any new discovery. A proposal that nobody merges is worse
than no proposal: it reads as done in the old report and rots on a branch.

**The macOS user `agents` no longer exists (deleted 2026-10-08 to 2026-10-12).**
Its 408 session logs are under `~/.claude/projects/-Users-agents-claude*`, so the <!-- portable-paths:allow the deleted account; a fixed historical folder -->
`grep` in check 1 finds the 2026-09-03 to 2026-10-01 runs too. Its scratch folders
are in `~/claude/.scratch/`. If a future move between users hides a report, check
the branches and PRs of that period with `gh`, and say which checks could not run.

The 2026-08-30 cycle proved this. It proposed one fix and left it. Four days later:

- `chore/memory-path-agents-account` (`b2dad1fc`) was pushed to origin with **no pull
  request ever opened**. `qariah-main` still pointed three live skill files at the dead
  memory folder of the retired account, and `qariah-sprint-kickoff` WRITES
  sprint state to it. The next sprint kickoff would have written into nothing.
- `~/claude/.scratch/self-improvement-2026-09-03/qariah-dual-branch-rule.patch` was
  named in a report as "apply with `git apply`". It was a hand-written sketch with a
  fake hunk header. `git apply` rejected it: "No valid patches in input".

Do these four checks and report each one:

1. Read the previous cycle's report. Find the runs of this task with
   `grep -lE 'scheduled-task name=..(claude-dream-pass|bi-weekly-claude-self-improvement)' ~/.claude/projects/*/*.jsonl`.
   This task replaced `bi-weekly-claude-self-improvement` on 2026-11-26, so read the runs of both names.
   Use that pattern, not the bare task name. On 2026-10-14 the bare name also matched
   two sessions that only talked about this task. A run can continue as a chat with
   Omar, so read every assistant text in it that starts with `**Status`.
   A run can also end at once on the usage limit. Then its only text is
   "You've hit your … limit", and it has no report. Go back to the newest run
   with a `**Status` line, and say in the report how many runs failed and when.
   On 2026-11-26 the 11-12 and 11-19 runs had failed this way, so the previous
   report was from 11-05. `list_task_runs` shows such a run as `failed`.
   The scheduler does not retry it.
2. For every branch that cycle created: is it merged? Does it even have a PR?
   `gh pr list --repo omar-zarka/qariah-v2 --head <branch> --state all`.
   A pushed branch with no PR is the failure mode. Say so plainly.
   A local branch with zero commits is a second failure mode. Count them:
   `git -C <repo> rev-list --count qariah-main..<branch>`. A count of 0 means the
   change was never committed. Read `git -C <repo> reflog --date=iso | grep <branch>`
   to find out what happened to it. Then prove the patch still applies with
   `git apply --check`, and re-stage it the way the next section says.
3. For every file it left in `~/claude/.scratch/`: is the item still open? Delete or
   mark the ones that landed.
4. For every asset it created under `~/.claude/`: does it still run? Does anything
   invoke it? An asset nothing calls is a candidate for deletion, not a success.

### Count the runs, do not trust the existence of a file (added 2026-09-09)

A task file that exists is not a task that runs. An asset that exists is not an
asset anybody calls. Count both. These two commands are the whole check.

**Which scheduled tasks actually fired, and on how many days:**

```bash
python3 - <<'EOF'
import json,glob,re,collections,os
c=collections.defaultdict(set)
for f in glob.glob(os.path.expanduser('~/.claude/projects/*/*.jsonl')):
    for line in open(f,errors='ignore'):
        m=re.search(r'scheduled-task name=\\?"([a-z0-9-]+)\\?"',line)
        if not m: continue
        try: d=json.loads(line)
        except: continue
        ts=d.get('timestamp','')[:10]
        if ts: c[m.group(1)].add(ts)
for k,v in sorted(c.items()):
    print(f"{k:35s} {len(v):3d} days  {min(v)} .. {max(v)}")
EOF
```

Compare that list against `ls ~/.claude/scheduled-tasks/`. A name in the
directory and absent from the output has **never fired**. On 2026-09-09 that
test found `daily-claude-backup` dead: zero runs in the 11 days of session log,
while its repository's newest commit was 2026-08-31. Nothing had reported it,
because a task that never starts also never fails.

Before you call a task dead, confirm it with the scheduler tool
`list_task_runs` for that task id. On 2026-10-28 the old pattern `[a-z-]+`
skipped every name with a digit. It reported `qariah-upstream-wave2-trigger` as
"never fired", but the scheduler showed 4 runs (10-25 to 10-28).

**How often each asset from a previous cycle was really invoked:** search the
`tool_use` Bash commands in the session logs for the asset's file name and count
the distinct days. A file with 0 real runs is a candidate for deletion, whatever
its report said. Do not count the name where it appears in a system-prompt skill
listing — that is one hit per session and it means nothing.

Do not count the sessions of this task either. Its own `grep` and count commands
name every asset. On 2026-10-14 that error gave `secret-rotation` 4 days of use;
the real count was 0. Use this command. Set `SINCE` to 30 days before today.

```bash
SINCE=2026-09-14 python3 - <<'EOF'
import json,glob,os,collections
since=os.environ['SINCE']
names=sorted(os.listdir(os.path.expanduser('~/.claude/bin'))
            +os.listdir(os.path.expanduser('~/.claude/skills'))
            +[n[:-3] for n in os.listdir(os.path.expanduser('~/.claude/commands'))])
names=[n for n in names if n!='synced']  # the app's skill-sync folder, not an asset
c=collections.defaultdict(set)
for f in glob.glob(os.path.expanduser('~/.claude/projects/*/*.jsonl')):
    txt=open(f,errors='ignore').read()
    if 'scheduled-task name=\\"bi-weekly-claude-self-improvement' in txt or 'scheduled-task name=\\"claude-dream-pass' in txt: continue
    for line in txt.splitlines():
        if '"tool_use"' not in line: continue
        try: d=json.loads(line)
        except: continue
        ts=d.get('timestamp','')[:10]
        cont=d.get('message',{}).get('content')
        if ts<since or not isinstance(cont,list): continue
        for x in cont:
            if x.get('type')=='tool_use' and x.get('name') in ('Bash','Skill'):
                s=json.dumps(x.get('input',{}))
                for n in names:
                    if n in s: c[n].add(ts)
for n in names: print(f"{n:32s} {len(c[n]):3d} days  last {max(c[n]) if c[n] else '-'}")
EOF
```

## Phase B — consolidate the memory folders (you may edit memory files directly)

Memory is not a repository: edit `$MEM_CLAUDE` and `$MEM_QARIAH` in place. Name each change in
the record. Use the method of the skill `anthropic-skills:consolidate-memory` when it is listed.

1. **Merge duplicates.** Two files that hold the same fact become one file; keep the better
   `name:` and update every `[[link]]` to the old name.
2. **Delete what is wrong or stale.** A memory that names a file, a flag, a PR or a branch:
   check it (`ls`, `git -C <repo> cat-file -e`, `gh pr view <n> --repo <r> --json state`).
   A fact that the check disproves is wrong: fix it or delete it. A memory that only repeats what
   the repository records (code structure, merged history, `CLAUDE.md`) is stale: delete it.
3. **Check every link.** Each `[...](file.md)` in each `MEMORY.md` names a file that exists. Each
   `[[name]]` in a memory names a memory that exists, or is marked as a memory to write later.
   Each memory file has exactly one line in its `MEMORY.md`.
4. **One source of truth** (memory `feedback_one_source_of_truth`). When you correct a rule or a
   procedure, find EVERY copy first (`grep -rn` over `~/.claude`, `$TASKS/.claude`,
   `$TASKS/docs`, both memory folders) and correct each one. The stale copy wins otherwise.

### Qariah memory hygiene (moved here from the hygiene sweep, 2026-11-06)

The Qariah hygiene sweep moved into the weekly retro, a cloud routine. A cloud run
cannot read the memory folder on this Mac, so this task does that one check. Do it
every cycle:

1. Derive the folder: `~/.claude/projects/-$(printf %s "${HOME#/}" | tr / -)-claude-qariah-v2/memory/`.
2. `project_sprint_state.md` holds ONLY work whose PR is still open. Check each PR with
   `gh pr view <n> --repo omar-zarka/qariah-v2 --json state`. Delete the section of a
   merged PR, and its line in `MEMORY.md`. CLAUDE.md owns merged history.
3. Every `[...](file.md)` link in `MEMORY.md` must name a file that exists.
4. No memory file may copy a hard rule or a standing rule of the qariah-v2 CLAUDE.md.

You may fix memory files directly: memory is not a repository. Name each change in the
report.

## Phase C — the lessons, and the size of CLAUDE.md

1. **Run each lesson's metric** (in the worktree; the Mac runs the metrics that read the session logs):
   ```bash
   node "$WT/scripts/lessons.mjs" check --host=mac
   node "$WT/scripts/lessons.mjs" list
   ```
   Each `EVENT` line is a rule event:
   - `proven` (four quiet weeks): the lesson's dated rule may leave `CLAUDE.md` (step 3).
   - `escalate` (it recurred after its guard merged): file ONE owner-queue item for it:
     `node "$WT/scripts/owner-queue.mjs" ask --kind=decision --priority=P1 --run=dream --key=lesson-escalate-<id> --title="Lesson <id> recurred after its guard merged" --body-file=<file> --reply="fix <id>"`.
     The body names the guard, the date it merged and the new evidence lines.
   - `needs-guard`: the daily digest files its work order. Do nothing here.
   A metric that did not count (`not counted`) is a finding of this run: name it, and fix the
   metric in the ledger when the fix is clear.
2. **Count the owner's messages of the week** (the weekly retro reads this number):
   ```bash
   SINCE="$(date -u -v-7d +%Y-%m-%d)" node "$WT/scripts/lessons-metric.mjs" owner-msgs --re='.' | tail -1
   ```
   Put the count N in the first line of the record: `owner-messages=N days=7`.
3. **The size budget of CLAUDE.md.**
   - `$TASKS/CLAUDE.md` (qariah-v2): budget **30,000 bytes** (`wc -c`). Over budget: move proven
     dated rules and the oldest "Last updated" entries to their theme file in
     `docs/operations/standing-rules/` or to `docs/operations/claude-md-history.md`. The rule
     stays in its theme file before its narration leaves (`standing-rules/README.md`). Do it in
     `$WT`, in this run's PR. Never change a hard rule, and never the merge-policy lines (W3 owns them).
   - `~/.claude/CLAUDE.md` (global): budget **16,000 bytes**. Over budget: move the dated evidence
     list ("Why: …" bullets) of a rule whose lesson is `proven` to `~/.claude/claude-md-history.md`,
     and leave the rule and one line "History: ~/.claude/claude-md-history.md". Never remove a rule.
   Write both sizes in the record, before and after.
4. **Read the owner's messages of the week** (the output of step 2 with a narrower `--re`, or the
   session logs). A correction that the owner typed two times or more, and that no lesson
   matches (`node "$WT/scripts/lessons.mjs" list`), is a new lesson:
   `node "$WT/scripts/lessons.mjs" add --title=... --evidence="<date> <quote of 15 words or less>" --metric="node scripts/lessons-metric.mjs owner-msgs --re='<regex>'" --metric-host=mac --match='<regex>' --date=<first date>`,
   then `occur` for the second one. Name each new lesson in the record.
5. Commit `docs/operations/lessons.ndjson` (the `lastCheck` lines, the new lessons) and any
   CLAUDE.md move in `$WT`.

When `owner-queue.mjs ask` refuses `--run=dream` (the name is not on qariah-main yet), use
`--run=retro` and write `dream` in the title.

## Phase D — discovery (even ISO weeks only: the number in `$WEEK` is even)

In an odd week, write `discovery: next week` and go to Phase E. In an even week:

Look back over my recent work from the last 30 days and identify repeated manual workflows worth packaging.
Use available evidence in this order:

Recent Claude Code sessions — read the session logs directly at ~/.claude/projects/*/*.jsonl. Review recent session summaries and task patterns (`claude sessions list` is not allow-listed and has failed every cycle). Check ~/.claude/projects/ for per-project CLAUDE.md files and session logs. Work only under $HOME; do not read another user's home folder (it is private and returns "permission denied"). For history from before a move to this account, use the snapshots in ~/claude/claude-setup-backup/memory/ and the git history of the repos under ~/claude.
Claude Code memories — read ~/.claude/CLAUDE.md (global) and any project-level CLAUDE.md files to find patterns, preferences, and repeated instructions recorded across sessions.
Git history and project files — use git log, git diff, and file system exploration to spot repeated changes, recurring commit patterns, and manual work outside Claude Code sessions. Use these for discovery; confirm important details in the source system when possible.
Existing custom slash commands, hooks, and MCP servers — check ~/.claude/commands/, project-level .claude/commands/, .claude/settings.json, and any configured hooks so you reuse or extend what already exists instead of duplicating.

Look broadly for work that is repeated, time-consuming, error-prone, context-heavy, or benefits from a consistent process. Include workflows across coding, debugging, testing, refactoring, research, documentation, deployment, operations, analysis, git workflows, and project administration.
Only act on a candidate when it:

Occurred at least twice, or is clearly likely to recur and costly to repeat
Has stable inputs, a repeatable procedure, and a clear output or stopping condition
Would materially improve speed, quality, consistency, or reliability
Is not already adequately covered

Choose the smallest appropriate form:

Custom slash command (.claude/commands/*.md): a reusable prompt template invoked with /project:name or /user:name
CLAUDE.md update: a persistent instruction, convention, or preference added to global or project memory
Hook (.claude/settings.json): a pre/post command trigger for validation, notification, or enforcement
Shell script or Makefile target: a repeatable multi-step procedure that doesn't need LLM reasoning
MCP server integration: a connection to an external tool or data source worth wiring up
Skip: too one-off, ambiguous, sensitive, or poorly evidenced to package

First produce a compact shortlist with:

Repeated workflow
Supporting evidence and dates
Frequency/confidence
Recommended form: slash command, CLAUDE.md entry, hook, script, MCP server, extend existing, or skip
Why it is or is not worth creating

Then create only the high-confidence missing items. Keep them narrow, practical, source-aware, and easy to validate. Do not create speculative, overlapping, or overly broad assets.
Finish with:

What you created or extended
What you deliberately skipped
What needs more evidence before packaging

### A repository change goes in this run's worktree (replaces the 2026-10-01 hand-over rule)

The old task handed Omar an `open-pr.sh`, because it could not commit. This task commits, but
only in `$WT` (or in its own worktree under `~/claude/qariah-wt/` for a second change), never in
`~/claude/qariah-v2`: on 2026-09-24 a concurrent `git checkout` in the shared checkout lost a fix.
A discovery change that is more than a records change opens its own DRAFT PR with a work order
(`node scripts/work-start.mjs` when it exists on qariah-main), and this run does NOT merge it:
it files one owner-queue `action` item with the PR number.

### Verify every artifact by running it (added 2026-09-03)

Do not name a file in a report until you have executed it and pasted the result.

- A patch: build it with `git diff --no-index`, never by hand. Prove it with
  `git apply --check` (that flag changes nothing). Report the exit code.
- A script: run it against real input AND against itself. `check-portable-paths.sh`
  failed its own scan twice before it was correct.
- A `gh` query: run it. Two `--label` flags AND together and return nothing, and the
  `triage` label named in a first draft does not exist in this repository.
- A shell script: `bash -n` it, and remember macOS ships bash 3.2 — no `mapfile`.

State a limit you know about rather than letting the owner find it. The forward-port
script matches subject lines, so an adapted port still reads as debt. Saying that keeps
the tool trusted.

## Phase E — the record, the PR, the end

1. Replace the first line of the record with
   `<!-- dream v1 date=$D status=done owner-messages=N days=7 -->`, and fill each phase.
2. Commit and push. Run `node scripts/ci-local.mjs --pr` in `$WT` (with
   `ln -s "$HOME/claude/qariah-v2/node_modules" "$WT/node_modules"` first; never `npm install`).
   Then `git -C "$WT" fetch -q origin && git -C "$WT" merge -q origin/qariah-main` (a merge commit),
   push, and `gh pr ready <n> --repo omar-zarka/qariah-v2`.
3. The PR is a records change (`Work order: records`), so this run merges it itself when every
   check on the head commit passes (Graph v2 D2 A):
   `gh pr checks <n> --repo omar-zarka/qariah-v2 --watch --fail-fast`, then
   `gh pr merge <n> --repo omar-zarka/qariah-v2 --merge`. A red check: file one owner-queue
   `action` item with the PR number and the failed check, and leave the PR open.
4. Remove the worktree when the PR merged: `git -C "$TASKS" worktree remove "$WT"`.
5. `bash "$TASKS/scripts/run-end.sh" dream <DONE|STOPPED-LIMIT|FAILED>`.

## The report (start with the three answers)

1. **Status**: `DONE`, `PARTIAL`, `BLOCKED` or `FAILED`, and one sentence.
2. **What Omar must do**: the owner-queue issue numbers that this run filed, or `Nothing`.
3. **Where each thing is**: `planning/dreams/$D.md`, the PR number and URL, and each memory file
   that changed (full path).
Then: the run counts, the memory changes, the lesson events, the two CLAUDE.md sizes, and the
discovery shortlist (even weeks). Say each step that did not run, and why.

## Environment constraints

`permissions.defaultMode` in `~/.claude/settings.json` is `bypassPermissions`. Heredocs,
`git -C`, `gh`, `python3`, `Write`/`Edit` under `~/.claude/**` work. Do not write to `/tmp`: use
the session scratchpad or `~/claude/.scratch/dream-$D/`. Do not commit in `~/claude/qariah-v2`:
commit only in `$WT`, on `dream/$D`. Work only under `$HOME`. `claude sessions list` is not
available: read the session logs at `~/.claude/projects/*/*.jsonl` (user turns have `type == "user"`).