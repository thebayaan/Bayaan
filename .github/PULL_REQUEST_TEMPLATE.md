<!-- Qariah: the PR contract (Graph v2, Gate 2, docs/operations/graph-v2.md). The check
     `pr-contract` reads this block. Keep each line; write `none` for an empty value.
     Work order: #<n> from `node scripts/work-start.mjs`, or `records` for docs/records/ledgers only.
     Upstream: upstream-first | qariah-only | not-applicable — <ledger row, RFC, or none>.
     Device cases: each agent Stage 2 case that the changed paths map to
       (`node scripts/pr-contract.mjs --pr=<n>` prints the list), as
       `<case id> <device> PASS | FAIL | NOT RUN — <reason>`, separated by `;`.
     Lane: train when the PR changes ios/, android/, package.json dependencies, a Podfile.lock,
       a seam path, or is an upstream sync. A train PR waits for the train (D2 A). -->
### Verification

Work order: #
Size: S
Upstream: qariah-only — none
Tier 0/1: node scripts/ci-local.mjs --pr — PASS
Device cases: none
Owner cases: none
Lane: session

## What does this PR do?



Closes #

## Type of change

- Bug fix
- New feature
- Refactor / cleanup
- Documentation
- Chore (dependencies, tooling)

## Testing



- Tested on iOS
- Tested on Android
- UI change? Tested on iPad (portrait and landscape) and ran the [UI review checklist](../docs/design/ipad-review-checklist.md)

## Checklist

- Ran `npx prettier --write` on all changed files
- Ran `npx tsc --noEmit` — no new type errors
- Branch targets `develop` (not `main`)
- No `console.log` debug statements left in
- AI assistance used? If yes, all AI-generated blocks are marked with `// @ai`

## Screenshots / recordings

