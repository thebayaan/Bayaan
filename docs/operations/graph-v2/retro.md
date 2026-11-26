# Graph v2 — W5 Retro: the retro loop and the dream pass

Stream W5 of `docs/operations/graph-v2.md`. Owner decision D7 A (2026-11-26) and the owner's
words "make sure the retro & dreaming are robust".

## The parts

| Part | Where | Runs |
|---|---|---|
| The lessons ledger | `docs/operations/lessons.ndjson`, `scripts/lessons.mjs`, `scripts/lib/lessons.mjs` | read by every part |
| The lesson metrics | `scripts/lessons-metric.mjs`, `scripts/lib/lessons-metric.mjs` | the dream pass (`lessons.mjs check`) |
| The daily digest | `.claude/routines/qariah-daily-digest.md`, `scripts/digest.mjs`, `scripts/lib/digest.mjs`, `scripts/lib/digest-io.mjs` | cloud routine `trig_01EFYdAp97PXSuS29H5uYxZy`, daily 07:00 PT |
| The weekly numbers | `scripts/digest-week.mjs` (`weekNumbers` in `scripts/lib/digest.mjs`), inputs 10–12 of `.claude/routines/qariah-weekly-retro.md` | the weekly retro, Saturday 08:00 PT (moved from Friday 17:00 PT: that is inside the train window) |
| The dream pass | `.claude/scheduled-tasks/claude-dream-pass/SKILL.md` (synced by `scripts/link-scheduled-tasks.sh`) | Mac task `claude-dream-pass`, Sunday 09:00 PT |
| The freshness check | Steward section 1c, `scripts/digest-freshness.mjs`, `scripts/lib/digest-freshness.mjs` | the Steward, every 4 hours |

## Decisions of this stream

- **The dream pass replaces `bi-weekly-claude-self-improvement`.** One weekly task, not two:
  two tasks would edit the same memory folders, and each extra task is one more run that the usage
  limit can kill. The dream pass keeps that task's Step 0 checks, its two run counters, its verify
  rules and its Qariah memory hygiene. Its discovery pass runs in even ISO weeks (the old cadence).
  The old task is disabled (2026-11-26), not deleted, so its file keeps the history.
- **The dream pass commits in its own worktree** (`~/claude/qariah-wt/dream-<date>`, branch
  `dream/<date>`), never in `~/claude/qariah-v2`. It merges its own records PR on green checks (D2 A).
- **The second occurrence becomes a guard.** 20 lessons were seeded. 14 have two or more
  occurrences; 8 of them get their guard from another stream (W1 disk, W2 dispatcher and upstream
  input, W3 PR contract, W4 usage budget, device broker and train), so `guardOrder` names that
  stream. The digest files one size-S guard work order a day for the rest (6 today, L-013 to L-018).
- **A record is a file on `qariah-main`**: `planning/digests/<date>.md`, `planning/retro-week-<week>.md`,
  `planning/dreams/<date>.md`. The freshness check reads `git ls-tree origin/qariah-main`.

## Robustness (contract, "Robustness")

1. **Skeleton first.** The digest, the retro and the dream pass each write a skeleton page with
   `status=in-progress`, commit it, push it and open a draft PR before the long reads. A run that
   dies leaves a visible partial record. The next run resumes from it (`digest.mjs --skeleton`
   prints `STATE in-progress`; the retro and the dream pass check their branch).
2. **Catch-up.** The digest does the missing days of the last three on each run. The Steward
   (section 1c) fires a late cloud routine again with `RemoteTrigger run`; a fire that did not help
   in 24 hours, or a Steward session with no `RemoteTrigger` tool (`--no-fire`), files a P1
   owner-queue item. A late Mac dream pass is an owner-queue item (the cloud cannot fire a Mac task).
3. **No rotting proposals.** Section 1c escalates an owner-queue proposal item that waits 48 hours,
   and files an item for a `retro/`, `digest/` or `dream/` PR that waits 48 hours with none.
4. **Every lane.** The digest reads the close notes (`<!-- close-note v1 -->`, W3 writes them), so
   the interactive sessions reach the retro.
5. **Low priority.** The digest runs on Sonnet; the retro and the dream pass are low priority in
   W4's Usage Budget, and resume from their skeleton.

## Proof (2026-11-26)

- `node --test scripts/__tests__/lessons.test.mjs scripts/__tests__/digest.test.mjs scripts/__tests__/digest-freshness.test.mjs`:
  the lost-run cases (a missed digest is fired; a fire that did not help escalates; a missed Mac
  task is an owner item; a skeleton is resumed, not written twice).
- Dry run of a missed digest:
  `node scripts/digest-freshness.mjs --now=2026-12-02T18:00:00Z --simulate-missing=digest`
  printed `✗ digest newest=2026-11-29 → fire: the routine qariah-daily-digest is 27 h late`.
- Digest on real data: `node scripts/digest.mjs --date=2026-11-25` (2 findings: autoSprint FAILED
  at 14 GB under the 15 GB floor → L-002; 0 of 7 merged PRs with a Verification block → L-001), and
  today, `--date=2026-11-26` (1 finding so far: 3 of 6 merged PRs had no Verification block → L-001).

## The page format (owner, 2026-11-26)

The owner read the first mock and wrote "this seems complex. can we simplify?". So the digest is an
agent record, not an owner report: the date and at most three findings, one line each (what
happened, the lesson id, what the run did), or `No finding.`. No table: the numbers go to the
weekly retro (`scripts/digest-week.mjs`). Defaults with no owner choice: findings only, 07:00 PT
for the day before, one size-S guard work order a day. The mock that shows the decided page:
https://claude.ai/artifact/E6xfXSjX6QbRQ1HDe6QVdD.

## The W47 gaps (checked 2026-11-26)

- `scripts/run-health.mjs` does not check the Auditor: **closed** by PR #1021 (`87a750733`,
  `SCHEDULE.auditor` in `scripts/lib/run-health.mjs`).
- A retro PR had no owner-queue item: **closed** by PR #1019 (step 5c of the weekly retro). The
  W48 retro (2026-11-27) is its first run. Section 1c is the second guard (lesson L-007).

## Open

- A webhook trigger on the Steward's `catch-up fired` comment would let the cloud fire the digest
  without `RemoteTrigger`. The permission check of this session refused to create it; it needs the
  owner's yes.
- The close notes are 0 until W3's `work-close.mjs` merges.
- `rate_limit` stops show as 0 until W4 posts `stop=rate_limit` lines: a run that the limit kills
  posts no line today, so it is a missing run.
