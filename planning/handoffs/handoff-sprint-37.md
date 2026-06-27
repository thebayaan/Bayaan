# Handoff — Sprint 37 close (2026-06-27)

**Sprint:** pre-public-launch DevOps / E2E-workflow / QA / cleanup. Autonomous via `qariah-sprint-run` (GATE-1 "owner-actions-first"). Branch `sprint-37-qariah-devops-launch-prep`, worktree `.claude/worktrees/stoic-lamport-9359e5`, PR [#236](https://github.com/omar-zarka/qariah-v2/pull/236). Detail: `planning/retro-sprint-37.md` + `planning/sprint-37-plan.md`.

## State at close

- **PR #236 OPEN** (5 stories; no app-runtime code → no app binary → no device boot-gate / beta owed). Auto `/code-review` runs on the PR. Human merge.
- **No external app-publish.** No R2 mutation, no DATA_VERSION bump (stays 9).
- Sprint branch is current with `qariah-main` (merged forward; #160 + stray-docs absorbed).

## What landed (all in PR #236 unless noted)

| Story | Outcome |
|---|---|
| S37.1 weekly upstream-sync | Clean-path `gh pr create` → `github.rest.pulls.create` (both write paths now `github.token`-based, immune to the persisted-credential failure that was breaking scheduled runs). Conflict path already fixed (PR #228, verified #229). |
| S37.2 daily feedback | `diagnostics-watch.yml` cadence twice-daily → daily; already green + complete. |
| S37.3 local fix-loop | NEW `qariah-triage-loop` skill + `qariah-daily-triage-fix-loop` scheduled task (1pm PT, draft-PR-only, never merges). No-op until the skill merges to `qariah-main`. |
| S37.4 cleanup | 2 worktrees + 13 branches pruned; 3 stray planning docs committed to `qariah-main` (`d4aa4f7f`, pushed); TECH_DEBT #122 → RESOLVED. MEMORY.md already fine; promote workflow already fixed. |
| S37.5 OSS reviewer build | NEW `scripts/publish-reviewer-build.sh` + `REVIEWERS.md`. `--dry-run` validated (real 67-reciter catalog, ops/creds stripped, credential gate clean). **Push surfaced for owner.** |

## Owner-owed (GATE 2)

1. **OSS reviewer push** — decide target repo (recommend a NEW private `Qariah/mobile-app-review`, NOT the public-bound `Qariah/mobile-app`, to avoid CDN URLs in a repo that goes public). Then `./scripts/publish-reviewer-build.sh` (set `DST_REPO`/`DST_BRANCH`); invite reviewers; keep private.
2. `UPSTREAM_SYNC_PAT` repo secret (TECH_DEBT #121) so the weekly PR runs CI.
3. Keep or disable `qariah-daily-triage-fix-loop` (`list_scheduled_tasks`). It activates once #236 merges (the skill lands on `qariah-main`).
4. **Pre-launch blockers (pre-existing):** TECH_DEBT #155 (prod App Store ships broken iOS sign-in until 1347/1361 promoted to prod) + #160 (mark Sentry QARIAHV2-1G resolved on promote). Both owner-gated prod actions a public launch must clear.

## Deferred (not S37 scope)

- **Upstream absorption** — `upstream/develop` is ~20 conflict files ahead (issue #229 open). A dedicated absorption sprint is due (S29 rule #5: verification beta before merge). The weekly job correctly surfaces this; it does not auto-merge.
- Kept (not pruned) branches needing an owner call: `claude/admiring-villani-5c530d`, `claude/affectionate-herschel-cf9f51` (orphan sandboxes), `beta/main-plus-224-20260625` (prune post-1361-promote), `fix/bg-audio-prompt-v2` (active worktree, unmerged).

## Next kickoff

Cold-start: read CLAUDE.md → HANDOFF.md → this file → retro-sprint-37. The big standing item for launch is upstream-absorption + the two prod-promote blockers (#155/#160).
