# Graph v2 — the contract

Owner decision 2026-11-26: `Graph v2 decisions: D1 A · D2 A · D3 A · D4 A · D5 A · D6 A · D7 A`,
and "make sure the retro & dreaming are robust". The proposal, the two-week retro and the
options are on the artifact "Qariah Graph v2" (https://claude.ai/artifact/JsWEeA4Nqo1dWfnpUko8YU).

This file is the contract between the parts of Graph v2. Five work streams build the parts
in parallel. Each stream owns the files that this file gives it. A stream that must change
a contract in this file changes it in its own pull request, and says so in the PR body.

Status: **live since 2026-11-26.** Every part has merged:

| Stream | PRs | Notes |
|---|---|---|
| W1 Disk | #1156 | `docs/operations/graph-v2/disk.md` |
| W2 Inbox | #1157, #1168, #1183 | `docs/operations/graph-v2/inbox.md` |
| W3 Gates | #1165 | the edit hook starts in warn mode; a later PR makes it deny |
| W4 Train | #1172, #1161, #1163, #1160, #1171, #1181 | the guard fix #1172 closed a live bypass |
| W5 Retro | #1170 | `docs/operations/graph-v2/retro.md` |

Where this file and `docs/operations/feedback-graph.md` disagree, this file wins.

## Why

In 2026-11-12 to 2026-11-26, 7 of 95 merged pull requests came through a sprint. The rules of
the sprint (scope, upstream-first, device cases, retro) did not apply to the other 88. The
daily build shipped on 4 of 14 days, mostly because of the disk floor. The owner typed 213
messages, and many of them carried a reply from one agent to another by hand.

Graph v2 moves the rules from one lane to three fixed points that every agent passes, and
gives the shared limits (disk, devices, usage, owner attention) one owner each.

## The decisions

| # | Decision | Answer |
|---|---|---|
| D1 | Shape | A — gates at `qariah-main`; every lane stays and passes the three gates |
| D2 | Who merges | A — the session merges when the PR contract is green; train-lane paths wait for the train |
| D3 | Disk | A — the Disk Janitor, and one audit of the space that has no name; hardware after the audit |
| D4 | Owner front end | A — Claude Duet over the owner queue, a one-week trial; the P0 phone push stays |
| D5 | Production | A — each week the last clean public beta starts the 7-day ramp; `hold prod` stops it |
| D6 | Usage limit | A — priority windows for the train and the Auditor, cheaper models for workers; measure one week |
| D7 | Retro | A — a close note for each session, a daily digest, the weekly numbers; plus the dream pass |

## The three gates

### Gate 1 — the work order

Every unit of work that changes the repository has a work order, except a records change.

- A work order is a GitHub issue with the label `work-order` and a `### Work order` block.
- `node scripts/work-start.mjs` creates it or adopts an existing issue (a `scoped` issue, a
  triage issue, a brief). A session runs it in its first turn of real work.
- The open `work-order` issues are the live registry. They replace the hand edits of
  `planning/ACTIVE_SPRINTS.md`, which stays as history.

The `### Work order` block (one field on each line, `key: value`):

```
size: records | S | M | L
holder: <session id local_…, or the scheduled task name>
branch: <branch>
worktree: <absolute path, or "cloud">
files: <comma-separated globs the work expects to change>
devices: <none | pixel3, a10s, iphone, android-emulator, ios-sim>
upstream: <upstream-first | qariah-only | not-applicable> — <ledger row or RFC, or "none">
scope: <#issue with a Scope block, or one line for size S>
```

- `records`: docs, records and ledgers only. No issue. The PR body says `Work order: records`.
- `S`: one line of scope is enough.
- `M`: a valid Scope block (`scripts/lib/scope-block.mjs`).
- `L`: a Scope block, a proposal artifact, and an owner `go` on the issue.

### Gate 2 — the PR contract

The required check `pr-contract` reads a `### Verification` block in the PR body.

```
Work order: #<n> | records
Size: records | S | M | L
Upstream: <verdict> — <ledger row, RFC, or none>
Tier 0/1: <command> — PASS | FAIL
Device cases: <case id> <device> PASS | FAIL | NOT RUN — <reason>; …
Owner cases: <case ids | none>
Lane: session | train
```

- `scripts/pr-contract.mjs` computes the required device cases from the changed paths (the
  area map of `verify.cases`: the table "Choose the cases for a change" of
  `docs/operations/regression-test-plan.md`, which the script parses). It requires each agent
  Stage 2 case of the mapped areas. A PR cannot list fewer cases than the script computes.
- Under `Lane: session`, each P0 case must PASS on Android and on iOS (rule 7 of the plan). A P0
  case that is NOT RUN on a platform passes only under `Lane: train`: the train runs it before
  the internal beta (the old `verify.cases.notRun` hold; PR #1177).
- `Lane: train` is required when the PR changes a train path: `ios/`, `android/`,
  `package.json` dependencies, `Podfile.lock`, the seam paths of
  `adopt.upstreamSync.seamPaths`, or an upstream sync.
- D2 A: with a green contract and `Lane: session`, the session merges the PR itself, with a
  merge commit, after every check on the head commit passes. A `Lane: train` PR waits for the
  train, which adopts it.
- The check is advisory for three days after it merges, then required: from 2026-11-29
  (`REQUIRED_FROM` in `.github/workflows/pr-contract.yml`) a failed contract is a red check.
  The repository has no branch protection (a private repository on a user plan), so the D2 A
  merge rule and `adopt.requiredWorkflows` (`scripts/local-pr-checks.mjs`) hold the merge.

### Gate 3 — the release train

- Each day one short run builds the head of `qariah-main` on both platforms, runs Stage 1 and
  the agent cases of the changed areas, and uploads the internal beta. It writes no feature
  code. It adopts the `Lane: train` PRs and the loop drafts, one change set at a time.
- A red train finds the merge that broke it (`git bisect` over the day's merges), opens a
  revert PR, and files one owner-queue item.
- Each week the Release Auditor and the Promoter publish the public beta.
- D5 A: each week the last public beta with a READY audit and seven clean days starts the
  7-day production ramp. The owner reply `hold prod` stops it. The ramp percentages and the
  anomaly stop do not change.
- The scoped backlog goes to workers, one bundle each, through Gates 1 and 2.

## The shared services

| Service | Owns | Interface |
|---|---|---|
| Disk Janitor | free space on the Mac | `node scripts/disk-janitor.mjs [--dry-run]`; runs at a low-water mark at any time |
| Device Broker | the phones, the emulators, the simulators | `node scripts/device-lease.mjs acquire\|release\|list\|presence` |
| Usage Budget | the Claude usage limit | `usageBudget` in `docs/operations/auto-sprint-policy.json`; read by `run-start.sh` |
| Owner Inbox | the owner's attention | `owner-queue.mjs ask --session=<id>`; the Dispatcher; the Duet digest |

### Disk Janitor

- It removes a worktree when its PR is merged or closed, the tree is clean, every commit is
  on `origin`, and no build process runs in it. An idle `claude` or shell process does not
  count as a build process.
- It purges regenerable build output (`android/app/build`, `android/build`, `ios/build`,
  DerivedData) of a worktree whose session is idle, and keeps the source.
- It runs when free space falls under the low-water mark, not only at the start of a
  scheduled run.
- It reads the same number as the disk floor. `df` and APFS disagree; the floor names which
  number it reads.
- A delete outside these rules (a simulator runtime, a system folder) is an owner-queue
  `decision` item, never a silent delete.

### Device Broker

- A lease has a holder (a work order or a scheduled task), a device and a time limit.
- Priority: the train, then the Auditor, then workers. A worker waits; it does not take a
  device from the train.
- `presence` runs each morning and before the train. A missing device is an owner-queue
  `action` item at once, not when a run needs the device.
- `scripts/with-device-lock.sh` stays as the low-level lock for one device.

### Usage Budget

- Windows: the train and the Auditor have priority in their windows. A worker that starts in
  a priority window waits, or runs on a cheaper model.
- Workers use the cheaper model for builds, uploads, device runs and read-backs (the
  `qariah-runner` agent). Design and review stay on the default model.
- Every `rate_limit` stop is a run-health line with `stop=rate_limit`, so one week of
  numbers decides D6 again.

### Owner Inbox

- Every agent asks through the owner queue. An interactive session files its question with
  `--session=<local_…>` and gets a phone push for a P0 or P1 item, as a scheduled run does.
- The Dispatcher delivers the owner's answer to the session that asked. When that session is
  gone, it starts a new session with the item, the answer and the session's close note.
- Maintainer comments on Bayaan PRs and RFCs are a Steward input, as red workflows are.
- D4 A: once a day, at the first Dispatcher firing at or after 9:00 PT, the Mac sends one
  digest email from tech@qariah.org that Claude Duet reads (`scripts/dispatcher-digest.mjs`;
  owner choice "Duet digest: A", 2026-11-26). The cloud Steward cannot send: its Gmail
  connector has no send tool. The owner answers in Duet; the reply comes back as an email
  reply in the thread, and the Dispatcher posts each line `#<n> <text>` as `owner-reply: <text>`
  on issue n. The Steward then applies it as any owner reply. A release approval is not
  accepted by email. The P0 phone push does not change. The owner address is
  `QARIAH_OWNER_EMAIL` in `.env.local`, never a committed value. The trial lasts one week; it
  measures the time to an answer (the digest marker on the Daily card to the `duet-reply`
  comment) and the items that the owner did not see (in two digests with no reply).

## The retro loop and the dream pass

### The close note

Each session that holds a work order writes a close note before it ends:
`node scripts/work-close.mjs --order=<n>`. The note is a comment on the work-order issue:

```
<!-- close-note v1 -->
outcome: DONE | PARTIAL | BLOCKED | FAILED
prs: #<n>, …
went-wrong: <at most three lines, or none>
owner-interventions: <count> — <why, one line each>
lesson: <one line, or none>
```

### The daily digest (cloud)

- It reads the close notes, the run-health lines, the owner queue, the merged PRs by lane and
  the lessons ledger. It names at most three findings.
- Each finding either matches a lesson (one more occurrence) or opens a new lesson.
- It writes `planning/digests/<date>.md` and merges it through Gate 2 (`Work order: records`).
- It waits for the checks of its records PR inside `runLimits.digest`, and merges the PR with
  a merge commit at the checked head when every check passed (`scripts/records-pr-merge.mjs`).
  When its time limit ends first, the Steward merges a green digest PR whose files are all under
  `planning/digests/`. These steps never merge a PR with a file outside `planning/digests/` and
  `docs/operations/lessons.ndjson` (2026-11-27: #1206, #1207 and #1209 waited with green checks).

### The weekly numbers (cloud)

The weekly retro (`.claude/routines/qariah-weekly-retro.md`) keeps its numbers and its failure
budget, and adds: PRs by lane and by gate, owner messages per day, owner-queue time to answer,
disk low-water events, device-presence misses, `rate_limit` stops, and the state of each lesson.

### The dream pass (Mac, weekly)

"Dreaming" is the pass that consolidates what the retro learned. Claude Code has no official
dream feature (checked 2026-11-26), so this is our own task. It runs on the Mac, because only
the Mac has the memory folders and the session logs.

- It reads the lessons ledger, the memory folders, `CLAUDE.md`, the standing-rule files and
  the owner's messages of the week.
- It merges duplicate memory, deletes a memory that is wrong or stale, and checks every link.
- It runs each lesson's metric. A lesson with no recurrence for four weeks becomes `proven`.
  A lesson that recurs after its guard merged is escalated.
- It moves proven dated rules out of `CLAUDE.md` into the theme files, and keeps `CLAUDE.md`
  under its size budget.
- It finds every copy of a corrected rule (`feedback_one_source_of_truth`).

### The lessons ledger

`docs/operations/lessons.ndjson`, one JSON object on each line:

```
{"id":"L-001","title":"…","firstSeen":"2026-11-14","occurrences":[{"date":"…","evidence":"#1026"}],
 "status":"sentence|guarded|proven|retired","guard":"<path of the hook, check or script, and its test>",
 "metric":"<a command that counts recurrences>","lastCheck":{"date":"…","count":0}}
```

The rule: **the second occurrence of a lesson becomes a guard** (a hook, a CI check or a
script, with a test), not a sentence. The digest files the guard as a work order of size S.

### Robustness

The retro, the digest and the dream pass must survive a lost run:

1. A run writes its skeleton output and its run-health line first, then the analysis, and
   commits what it has before a long step. A run that dies leaves a partial record.
2. A missed run is caught up. The Steward checks the age of the newest digest, retro and dream
   record each time it runs, and fires the missed run again (a cloud routine) or files an
   owner-queue item (a Mac task that cannot be fired from the cloud).
3. A proposal never rots. Each proposal is a PR through Gate 2, with an owner-queue item when
   the owner must decide. The Steward escalates an item that waits 48 hours.
4. The runs read every lane: the close notes carry the interactive sessions.
5. The runs are low priority in the Usage Budget and resume from their committed skeleton.

## The work streams

| Stream | Builds | Owns these files (others do not edit them) |
|---|---|---|
| W1 Disk | the Disk Janitor, the worktree reaper, the low-water trigger, the disk audit | `scripts/disk-*.{mjs,sh}`, `scripts/disk-janitor.mjs`, `runLimits.diskFloorGB` and `janitor` in the policy file |
| W2 Inbox | session questions and push, the Dispatcher, upstream comments as input, the Duet digest | `scripts/owner-queue.mjs`, `scripts/lib/owner-queue.mjs`, `scripts/notify-owner-queue.sh`, `scripts/dispatcher*`, `scripts/upstream-queue.mjs`, sections 1, 1b, 3 and 5 of `.claude/routines/qariah-steward.md` |
| W3 Gates | `work-start`, `work-close`, the edit hook, `pr-contract`, the PR template | `scripts/work-*.mjs` (with `scripts/work-lib.mjs`), `scripts/pr-contract.mjs`, `.github/workflows/pr-contract.yml`, `.github/PULL_REQUEST_TEMPLATE.md` (the upstream file; `pull_request_template.md` is the same path on macOS), `.claude/hooks/qariah-work-order.*`, `.claude/settings.json` (the new hook only), the merge-policy lines of `CLAUDE.md` |
| W4 Train | the train split, scoped workers, the red-train revert, the Device Broker, D5 weekly production, the Usage Budget | `.claude/skills/qariah-sprint-run/`, `qariah-post-sprint/`, `qariah-promoter/`, `scripts/device-lease.mjs`, `scripts/run-start.sh` (budget gate), the rest of the policy file |
| W5 Retro | the digest, the weekly numbers, the dream pass, the lessons ledger, the Steward freshness check | `.claude/routines/qariah-weekly-retro.md`, `.claude/routines/qariah-daily-digest.md`, `docs/operations/lessons.ndjson`, `scripts/digest*.mjs`, `scripts/lessons*.mjs`, a new section 1c of the Steward routine, the dream task on the Mac |

Each stream works in its own worktree, opens draft PRs, runs `node scripts/ci-local.mjs --pr`,
merges `qariah-main` into its branch before `gh pr ready`, and merges only after every check on
the head commit passes. A stream writes its own notes in `docs/operations/graph-v2/<stream>.md`.
