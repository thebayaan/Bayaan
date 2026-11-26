# Graph v2 — W3 Gates (Gate 1 and Gate 2)

Stream notes for W3 of `docs/operations/graph-v2.md`. The procedures for agents are in
`docs/operations/standing-rules/process-agents.md` → "Graph v2 Gates 1 and 2".

## What W3 built

| Part | File | Test |
|---|---|---|
| The shared rules: the work-order block, the Verification block, the close note, the records rule | `scripts/work-lib.mjs` | `scripts/__tests__/work-gates.test.mjs` |
| Gate 1: open, adopt or link a work order | `scripts/work-start.mjs` | the same |
| The close note | `scripts/work-close.mjs` | the same |
| The edit hook | `.claude/hooks/qariah-work-order.sh` + `.mjs`, wired in `.claude/settings.json` | `bash .claude/hooks/test-guards.sh` → "work-order hook" |
| Gate 2: the PR contract | `scripts/pr-contract.mjs`, `.github/workflows/pr-contract.yml` | `scripts/__tests__/work-gates.test.mjs` |
| The PR template | `.github/PULL_REQUEST_TEMPLATE.md` (top block) | the same (the template block parses) |

## Interfaces that other streams read

- **The close note** (W5 digest, W2 Dispatcher). Read it with `parseCloseNote()` of
  `scripts/work-lib.mjs`. A field with more than one line (`went-wrong`, `owner-interventions`)
  puts each extra line under its key line, indented by two spaces. Find the notes with the
  marker `<!-- close-note v1 -->` in the comments of the `work-order` issues.
- **The registry.** The open issues with the label `work-order`. `parseWorkOrderBlock()` reads
  the block. `node scripts/work-start.mjs --list` prints them.
- **The records rule.** `isRecordsPath()` of `scripts/work-lib.mjs`. The W5 digest PR
  (`planning/digests/<date>.md`) and the lessons ledger (`docs/operations/lessons.ndjson`) are
  records paths.
- **The holder.** `work-start` reads `CLAUDE_CODE_HOST_SESSION_ID` (the `local_…` id of the
  desktop session) when `--holder` is absent. A scheduled run passes `--holder=<task name>`.

## Decisions inside the contract

- **The area map.** `verify.cases` has no map of its own; it points to the case catalog. The map
  is the table "Choose the cases for a change" of `docs/operations/regression-test-plan.md`, and
  `pr-contract` parses that table, so the map has one source. A token in a "(not …)" note
  excludes a path. A token in another note ("(the other files: `index.ts`, …)") is not a path,
  because a bare file name there would match every file of that name. The check requires the
  agent cases with `When` = Stage 2; Stage 1 always runs, and Stage 3 gates production only.
- **Trust.** The workflow runs the `pr-contract.mjs` of the base commit, so a PR cannot weaken
  the check that judges it. Only the PR that adds the script runs its own copy.
- **The template file.** The contract named `.github/pull_request_template.md`. On macOS that is
  the same path as upstream's `.github/PULL_REQUEST_TEMPLATE.md`, and GitHub shows one template.
  The Verification block is at the top of the upstream file (DIVERGENCE_LEDGER row, 2026-11-26).
- **Required.** The repository has no branch protection (HTTP 404 on 2026-11-26), so
  "required" means a red check from `REQUIRED_FROM` (2026-11-29). The D2 A merge rule in
  `CLAUDE.md` and `adopt.requiredWorkflows` ("PR contract") hold the merge.
- **The hook does not see Bash.** A write through `sed -i` or a heredoc passes the hook. Gate 2
  catches the change at the PR.

## Hand-over to the other streams

- **W4 (train, workers, loop drafts).** From 2026-11-29 a loop draft or a worker PR without a
  `### Verification` block fails `pr-contract`, and `local-pr-checks.mjs` then reports it NOT
  GREEN. The triage loop, the scoped workers and the upstream steward must write the block.
  `qariah-post-sprint` Step 15 still closes a row of `planning/ACTIVE_SPRINTS.md`; it should run
  `node scripts/work-close.mjs` instead. `qariah-sprint-run` lines 20, 32 and 107 name the old
  manifest.
- **W5 (digest).** The digest PR is `Work order: records`, `Size: records`, `Lane: session`.
