# Hygiene sweep — 2026-10-15

Scheduled task `qariah-biweekly-hygiene-sweep`. Ref: `origin/qariah-main` @ `367a18c1`.
The audit script `scripts/hygiene-sweep-audit.mjs` exited 0. It reported 10 findings.

## Summary

- The CLAUDE.md rotation is compliant: 1 full dated entry, the collapsed history and the consolidated rules exist.
- The two HIGH findings were false positives. This PR changes the script so that they do not recur.
- The other findings are stale branches, one stale PR, and a due upstream re-ping. They need an owner decision.
- The forward-port check passed. No `fix`/`feat`/`perf` commit sits on a release line only.
- Memory: one stale fact was fixed directly (PR #280 merged on 2026-10-05).

## 1. Script change (in this PR)

`scripts/hygiene-sweep-audit.mjs`, check 6 (stale path references):

- Before: every backticked path in the evergreen section that is missing on the ref scored HIGH.
- After: the check skips a path when its line links to another GitHub repository.
  It also skips a path that exists on an `origin/release/*` or `origin/hotfix/*` branch when the line says "branch only" or "on this branch".
  A path that exists only on a release line, without that text, scores LOW.
  A path missing everywhere still scores HIGH.

The two false positives:

| Path | Line in CLAUDE.md | Why it is correct |
|---|---|---|
| `planning/anr-hotfix-v2-plan.md` | 46 | The file is on `origin/hotfix/3.2.0-anr-splash`. The text says "on this branch only". |
| `archive/README.md` | 104 | The file is in the private repo `omar-zarka/bayaan-platform`. The line links to it. |

Verification: the changed script exits 0 on `origin/qariah-main` and reports 8 findings, with no stale-reference finding.

## 2. Findings that need an owner decision

### Stale branches (MEDIUM) — propose, do not delete

| Branch | Last commit | Ahead / behind | Proposal |
|---|---|---|---|
| `qariah/boot-freeze-instrumentation-beta` | 2026-06-17 | 6 / 761 | Delete. The beta shipped in June (PRs #203/#204). |
| `qariah/one-player-alpha` | 2026-07-24 | 25 / 437 | Keep. Memory says that this alpha never merges and is a reference. |
| `sprint-43-qariah-search-filters` | 2026-09-09 | 38 / 318 | Keep while PR #284 is open. |
| `qariah/fix-memory-probe-fail-closed` | 2026-09-12 | 1 / 272 | Check for a PR. Delete if the fix landed in another form. |
| `qariah/clear-cache-stops-playback` | 2026-09-13 | 2 / 240 | Same as above. |
| `qariah/early-play-waits-for-player` | 2026-09-14 | 2 / 233 | Keep. Draft PR #425 uses it (last push 2026-10-05). |

### Stale PR (MEDIUM)

- PR [#284](https://github.com/omar-zarka/qariah-v2/pull/284) (Sprint 43, RFC-020 Search filters) is OPEN and CONFLICTING. It has no change for 34 days.
  Decide: resolve the conflict and merge, or close it and move RFC-020 to a later sprint.

### Upstream queue (LOW)

- 3 Qariah PRs are open at `thebayaan/Bayaan`. The stalest has no change for 9 days. A grouped re-ping is due (threshold: 7 days).

## 3. Memory (applied directly — memory is not the repo)

- `project_sprint_state.md`: PR #280 merged on 2026-10-05. The "In flight" heading and its note still called it open. Fixed.
- PR #583 (Sprint 45) is OPEN and MERGEABLE. Its section stays.
- PR #284 (Sprint 43) is OPEN. Its section stays.
- Every link in `MEMORY.md` resolves. Every memory file has an index line.

## 4. Forward-port debt

`bash ~/.claude/bin/qariah-forward-port-debt.sh` passed for both release lines:

- `origin/hotfix/3.2.0-anr-splash`: no release-only commit in 14 days.
- `origin/release/3.2.0-pre-sdk56`: no release-only commit in 14 days.
- 24 commits are on `qariah-main` only. They are tooling (daily card, triage, Play upload guard, analytics). This is allowed: main is the trunk.

Limits: the script matches subject lines, so an adapted port can still show as debt. A long-running release line always carries real divergence.

## 5. DIVERGENCE_LEDGER (light pass)

The newest ledger entries still say "draft PR", but the PRs merged:

| Ledger entry | Says | Actual |
|---|---|---|
| 2026-09-22 — #458 Skia paragraph dispose | draft PR | PR #466 MERGED |
| 2026-09-18 — #455 root error boundary | draft PR | PR #456 MERGED |
| 2026-09-14 — #421 mini-player row `flex: 1` | draft PR | PR #442 MERGED |
| 2026-09-10 — #401 mini-player a11y | draft PR | not checked |

Recommendation: change "draft PR" to "merged in PR #N" in each entry. Issues #458, #455 and #421 are still open. That is correct if they wait for `prod-close.mjs` (fix at 100% in production).
The deep pass belongs to the quarterly `qariah-quarterly-divergence-audit` task.
