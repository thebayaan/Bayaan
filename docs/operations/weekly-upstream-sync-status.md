# Weekly upstream-sync cron — health status

**Audit date:** 2026-05-24 (Sprint 26 CI-4)
**Status:** ✅ RESOLVED 2026-06-06 (Sprint 31, S31.C1) — **Option 1 implemented.**
The dead declarative skill is removed; a real GitHub Action now runs the weekly
sync. See the resolution at the bottom of this file.

## What was checked

1. **Skill manifest** at `.claude/scheduled-tasks/qariah-upstream-sync/SKILL.md`
   - Declared schedule: `0 18 * * 1` (Mondays 18:00 local), `enabled: true`
   - Single file (no runtime artifacts, no log dir).
2. **GitHub PR history** — searched all PRs with `gh pr list --state all`:
   - `--search "Sync upstream"` → 0 results
   - `--search "in:title chore upstream-sync"` → 0 results
   - No commits matching `--grep "upstream-sync|Sync upstream"` in qariah-v2 git log.
3. **Remote branches** — no `chore/upstream-sync-*` branch has ever been
   pushed to `origin`.
4. **macOS scheduler hosts** — `crontab -l` and `~/Library/LaunchAgents/`
   contain nothing related to qariah / upstream-sync / Claude.
5. **Claude Code settings** — `~/.claude/settings.json` has no hook,
   no scheduled-task runner, no agent invocation tied to this skill.

## Diagnosis

The `.claude/scheduled-tasks/qariah-upstream-sync/SKILL.md` file is a
**declarative intent document** with no runtime that picks it up.
Claude Code does not natively execute `scheduled-tasks/`-prefixed
skills on a cron — there's no daemon, no GH Action, no launchd agent
that reads the frontmatter `schedule:` field and triggers the agent.

Last fire date: **never** (since the skill was first introduced).

## Impact

Upstream-sync has been done manually in every sprint close instead:
- Sprint 21: `git merge upstream/develop` absorbed three Qariah-authored PRs.
- Sprint 23: upstream-RFC absorption was a sprint deliverable.
- Sprint 24, 25, 26: each kickoff included a manual upstream-sync step.

So the work is happening, but driven by the sprint kickoff/close
skills, not by a weekly cron. The gap-tracking benefit of "small
weekly merges" is partially lost — the merges are now sprint-paced,
not week-paced.

## Possible fixes (out of scope for CI-4 — surfaced for the user)

Three viable paths, listed in order of operator-effort:

1. **Convert to a GitHub Action** — replace the local skill with
   `.github/workflows/upstream-sync.yml` (cron `0 18 * * 1`) that runs
   `git fetch upstream && git checkout -b chore/upstream-sync-$DATE &&
   git merge upstream/develop && gh pr create …`. Pros: zero local
   infra, GitHub-native, integrates with branch protection. Cons: needs
   a PAT with `repo` scope as a secret, and merge-conflict resolution
   still has to be human (Action can only open the PR, not resolve).

2. **launchd agent** — write a `~/Library/LaunchAgents/com.qariah.upstream-sync.plist`
   that fires `claude --dangerously-skip-permissions /qariah-upstream-sync`
   on schedule. Pros: matches the skill's existing shape. Cons: needs
   `claude` CLI installed on the host that runs the cron + Claude CLI
   must be authenticated; doesn't run if laptop is closed.

3. **Fold into qariah-sprint-kickoff** — accept that sprint-paced
   syncing is the reality and codify it. Add a hard-gate in the kickoff
   skill: "if `git log qariah-main..upstream/develop` is non-empty,
   open + merge the sync PR before scoping the sprint." Pros: zero
   new infra, matches current practice. Cons: lengthens the kickoff
   window during active sprint cadence.

The user will pick a path separately; this audit is read-only per the
CI-4 spec.

---

## Resolution — 2026-06-06 (Sprint 31, S31.C1): Option 1 (GitHub Action)

The user chose the GitHub Action path (reliable server-side cron; GH Actions
billing is healthy again as of Sprint 31's audit). Implemented:

- **NEW** `.github/workflows/upstream-sync.yml` — cron `0 16 * * 1` (Mondays
  ~16:00 UTC) + `workflow_dispatch`. On each run: dedup-guard (skip if a prior
  sync PR/issue is open) → `git merge upstream/develop` on a dated branch →
  **clean** opens a PR into `qariah-main` (never auto-merges — human-in-loop),
  **conflicts** open a tracking issue with the conflict file list, **nothing
  new** is a no-op (judged by the real merge delta, not the cosmetic ahead-count).
- **REMOVED** `.claude/scheduled-tasks/qariah-upstream-sync/SKILL.md` — the
  declarative-only file that never had a runtime.
- Conflict resolution stays human (the Action only opens the PR/issue), and the
  upstream absorption still gets a both-platform boot-gate + verification beta at
  the next sprint kickoff before any merge (S29 rule #5).

**Optional follow-up (user):** set repo secret `UPSTREAM_SYNC_PAT` (fine-grained
PAT, contents + pull-requests write) so the opened PR triggers the normal CI
checks. Without it the PR opens fine but bot-authored events don't trigger the
`pull_request` workflows — run the gates at kickoff or push a commit to the branch.

---

## Every absorption PR updates the lint pin (Sprint 50, TECH_DEBT #236)

The blocking ESLint step of `.github/workflows/qariah-checks.yml` lints only the
Qariah-owned files. A Qariah-owned file is a tracked `.js`, `.ts` or `.tsx` file
that is not in the upstream tree at the pinned commit. The pin is the SHA in
`scripts/lint-qariah-owned.upstream-sha`: the newest `upstream/develop` commit
that `qariah-main` contains.

Each PR that merges upstream into `qariah-main` must update the pin. The
`upstream-sync.yml` workflow does it for a clean weekly merge: it adds a second
commit to the sync PR that moves the pin to the absorbed commit (TECH_DEBT #345).
For a merge that you make by hand (a sprint absorption, a conflict resolution),
run these commands after the merge and commit the pin file in the same PR:

```bash
git fetch upstream develop
node scripts/lint-qariah-owned.mjs --update-pin
```

If you do not update the pin, the files that the merge brought in look
Qariah-owned. A lint error in one of them then blocks the PR. The script warns
about a stale pin when it runs on a full clone.
