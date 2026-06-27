# Handoff — Sprint 37 close (2026-06-27)

**Sprint:** pre-public-launch DevOps / E2E-workflow / QA / cleanup. Autonomous via `qariah-sprint-run` (GATE-1 "owner-actions-first"). Branch `sprint-37-qariah-devops-launch-prep`, worktree `.claude/worktrees/stoic-lamport-9359e5`, PR [#236](https://github.com/omar-zarka/qariah-v2/pull/236). Detail: `planning/retro-sprint-37.md` + `planning/sprint-37-plan.md`.

## Close-out completion (2026-06-27, owner-greenlit at GATE 2)

PR #236 **MERGED** (`6cc7c838`). The owner approved the two GATE-2 follow-ons ("reviewer build — go", "upstream sync — go"); both are now **DONE**:

1. **Reviewer build PUBLISHED** → private **`Qariah/mobile-app-review@main`** (https://github.com/Qariah/mobile-app-review/tree/main). `scripts/publish-reviewer-build.sh` re-confirmed the repo is PRIVATE, kept the real 67-reciter catalog, stripped 32 ops scripts + strategy docs, passed all 4 gates (incl. credential gate), and pushed tags v3.1.1–v3.1.8. The credential gate was first widened on `qariah-main` (`ab3b45dd`) to allow the **public** v1-restore bucket `pub-df67a0b98f…` (it's app source in `services/userState/v1Restore.ts` — a public read-only endpoint, TECH_DEBT #137 — not a secret). **Owner action remaining: invite reviewers (keep the repo PRIVATE).** Reviewer onboarding: `REVIEWERS.md` (anonymous use needs no QF account; sign-in is optional and needs the reviewer's own QF OAuth client).
2. **Upstream 2026-06-27 sync ABSORBED** into `qariah-main` (`46ddb231`). The verified take-ours resolution merged forward; **net file delta zero** (every genuinely-new `upstream/develop` line was already in Qariah's supersets — the cosmetic-count situation, S29 rule #4). `qariah-main..upstream/develop` dropped **129 → 0**; the weekly upstream-sync job will report up-to-date next run. **Issue #229 CLOSED.** Worktree (`qariah-v2-upstream-sync`) + branch `chore/upstream-sync-2026-06-27` (local + remote) cleaned up. Byte-identical binary → no boot-gate/beta owed.

**Owner-owed remaining:** invite reviewers to `Qariah/mobile-app-review` · `UPSTREAM_SYNC_PAT` (#121) · keep/disable the `qariah-daily-triage-fix-loop` task · launch blockers #155/#160.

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
