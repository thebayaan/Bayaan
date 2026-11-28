---
name: qariah-sprint-run
description: One-command autonomous sprint runner for Qariah v2. Chains qariah-sprint-kickoff → qariah-sprint-execute → qariah-post-sprint as a single pipeline with only TWO human gates — you approve the sprint scope at the start, and you review the final outcome at the end. Everything in between runs unattended, INCLUDING publishing to internal TestFlight + Play internal/beta (never public-beta, never prod). Use when the user says "run sprint N", "autonomous sprint", "run the whole sprint end to end", "/qariah-sprint-run", or asks to run a sprint without intervening except to approve scope and review the result.
---

# Qariah v2 Autonomous Sprint Runner

> **Standing rules to load first:** read `docs/operations/standing-rules/process-agents.md`, `docs/operations/standing-rules/verification-testing.md` before you start (CLAUDE.md, "Standing rules", says when each file applies).

A thin wrapper that drives the three sprint skills as one pipeline so you intervene at **exactly two points**. It does NOT reimplement them — it invokes each in order and enforces the autonomy guardrails in between.

```
  ⛔ GATE 1 (you approve scope)
   │  qariah-sprint-kickoff Steps 0–4  — context load · parallel-sprint collision detect ·
   │                                     upstream review · divergence ledger · TECH_DEBT bucket ·
   │                                     filed-issue backlog + loop-drafted-PR adoption (triage digest) · SCOPE
   │  → present scope (AskUserQuestion) → you approve or adjust
   ▼  ════════════ autonomous from here ════════════
   ├─ arm marker  .claude/.autonomous-run   (turns on the publish-guard hook ceiling)
   ├─ qariah-sprint-kickoff Steps 5–8       — worktree · ACTIVE_SPRINTS register · baseline boot-gate · memory
   ├─ qariah-sprint-execute                 — task plan → per-task isolated subagent + two-stage review +
   │                                           Tier-0 + functional-acceptance, looped to completion
   ├─ qariah-post-sprint Steps 0.6–13       — adopt loop-drafted fixes (0.6) · land PR · /code-review
   │                                           (+ /security-review if flagged) · fixes · Tier-2 release boot-gate
   │                                           BOTH platforms (Maestro smoke = Stage 1) + the agent cases (Stage 1,
   │                                           the tasks' Test cases, Stage 2 on a risk trigger) · regression-suite
   │                                           update (6.5) · owner case list (6.6) ·
   │                                           retro · CLAUDE.md · memory · divergence ledger · TECH_DEBT · branding ·
   │                                           URL-leak · handoff
   ├─ qariah-post-sprint Step 14 PUBLISH    — ⚠️ INTERNAL/BETA ONLY (sprint branch → TestFlight beta;
   │                                           Play internal track). Never --public-beta, never prod.
   ├─ qariah-post-sprint Step 15            — close the ACTIVE_SPRINTS row
   └─ disarm marker  (remove .claude/.autonomous-run)
   ▼
  ⛔ GATE 2 (you review outcome)            — what shipped, build #s + delivery UUIDs, deferred items.
                                              Promotion to public-beta / prod is your separate call.
```

## The two gates — the only PLANNED stops

1. **GATE 1 — scope approval (hard stop).** Run kickoff Steps 0–4, then present the scope with **`AskUserQuestion`** (goal, story list, divergences, upstream-PR targets, TECH_DEBT rows, **filed-issue pickups (feature requests / incident root-causes — with `#ref`s)**, **loop-drafted PR adoptions (the daily fix-loop's draft PRs — `#ref`s + PR links — to land at close)**, branching strategy). **Wait for the user.** This is the one gate the user must answer before the pipeline proceeds. If they adjust scope, re-present.
2. **GATE 2 — outcome review (stop + report).** After the beta publish + manifest close, stop and report: PR link, what landed vs deferred, both build numbers + iOS delivery UUID + Play track, boot-gate + Tier-2 evidence, and any "Send for review" action the user still owes in Play Console. Also report the fired risk triggers, the agent case results, and **the owner case lists from `qariah-post-sprint` Step 6.6** (case ids, the time estimate, and the "Run on the RC" list). Never list the whole catalog. Give the link of the tester-guide Artifact, with the release-notes screenshots for sign-off (`qariah-post-sprint` Step 6.7), and say whether users will see the notes by themselves after the update. Report the privacy-impact result (`qariah-post-sprint` Step 12c) and the open site PR, if any. Do **not** promote to public-beta or prod — that's the user's separate decision. When the user promotes a build, run `qariah-post-sprint` → "After GATE 2 — a public-beta or production release" (publish the source mirror, check the privacy policy).

## Train mode — the DAILY RELEASE TRAIN (Gate 3, Graph v2)

**Owner decision 2026-11-26** (`Graph v2 decisions: D1 A … D7 A`; contract
`docs/operations/graph-v2.md`, "Gate 3 — the release train"). The daily auto-sprint is split
in two. The **train** (this section) builds and ships what is on `qariah-main`. **Scoped
workers** ("Worker mode", below) write the code, one bundle a run, through Gates 1 and 2.
Why: from 2026-11-12 to 2026-11-26 the auto-sprint built on 4 of 14 days. One session of up
to 8 hours wrote the stories, built, tested and uploaded, so a failed build also stopped the
code from landing (PR #975 waited five days).

The scheduled task `qariah-daily-auto-sprint` (task name `autoSprint`, 15:10 PT = 23:10 UTC)
is the train. The policy block is `train` in `docs/operations/auto-sprint-policy.json`.
**The train writes no feature code.** It has no GATE 1 prompt and no AskUserQuestion. The
marker, the publish ceiling and every hard stop of this skill apply unchanged.

1. **Plan.** In the main checkout on `qariah-main`: `node scripts/train-plan.mjs --out=<scratch>/train-plan.json`.
   It finds the last green train (the newest tag `train-green/<date>[-<n>]`, else the newest internal
   upload), lists the first-parent merges since then, the changed paths (`native: true` =
   both builds), the device cases (from `scripts/pr-contract.mjs cases` when Gate 2 has it,
   else Stage 1 and the areas that you map from the changed paths into the plan file), and
   the change sets to adopt: an upstream-sync PR (alone), the green `Lane: train` PRs, the
   green loop drafts, in that order, at most `train.maxChangeSetsPerRun`: the first
   `train.changeSetsPerRun` have `tier: "planned"`, the rest `tier: "if-time"`. Write down
   the run's start time. **Exit 3 = nothing
   new: stop with `nothing to ship`** (no tree, no build). Copy the plan into
   `planning/trains/<date>.md` (`train.planFile`).
2. **Devices.** `node scripts/device-lease.mjs presence --file-owner-queue` (it files one
   owner-queue `action` item at once for a missing device). Take each device with
   `device-lease.mjs acquire --role=train --holder=train-<date> --pid=none` (and `release` at
   the end), or wrap the device command
   in `device-lease.mjs run --role=train …`. The train outranks the Auditor and the workers;
   it waits for a live lease, it never takes one. While `scripts/device-lease.mjs` is not on
   `qariah-main`, use `scripts/with-device-lock.sh --serial=<serial>` as before.
3. **Tree.** First the older train trees: `node scripts/train-tree.mjs stale` prints what each
   one holds and removes it when no commit is missing from origin, its only tracked changes
   are the version stamps, and no process is in it (store builds are saved first). An upload
   that waits in an old tree does not keep it: this train builds and ships again. A tree of
   today's date with a process in it means another run holds the train: stop with `SKIPPED`
   and its line. Then `bash scripts/disk-floor.sh build`, then the worktree `plan.worktree` on
   the branch `plan.branch` from `origin/qariah-main`. The plan names them: the first train of
   a day is `train/<date>` in `../qariah-v2-train-<date>`; a second train on the same day
   (2026-11-27: a test train in the morning) is `train/<date>-2` in `../qariah-v2-train-<date>-2`,
   and it plans only the merges since the first one's green tag. Then
   `scripts/bootstrap-worktree.sh --ios`, `npm ci`, and the bounded `pod install`.
4. **The head first.** Build the head of `qariah-main` (the tree before any adoption) on
   BOTH platforms as release builds, and run Stage 1 (the smoke suite, QP-05 on both
   platforms, QP-08 on Android) and the agent cases of the plan on the attached devices
   (`qariah-post-sprint` Steps 5 and 6.6 hold the procedure; owner cases never block).
   A red head is a **red train**: go to step 7.
5. **Adopt, one change set at a time.** Owner, 2026-11-28: take more than
   `train.changeSetsPerRun` when the disk and the time limit allow. Before EACH change set
   of the plan (the planned ones too), check two things:
   - The run is younger than `train.stopNewChangeSetsAfterMinutes` (`plan.changeSetLimits`).
   - `bash scripts/disk-floor.sh build` exits 0.

   When one check fails, adopt no more change sets and go to step 6. The change sets that
   you did not start wait for the next train: list them on the card as `WAITS (time)` or
   `WAITS (disk)`. The rule is `mayAdoptNext` in `scripts/lib/train.mjs`. Why: the close-out
   (the uploads, the train PR, the tag, the teardown) must fit inside
   `runLimits.autoSprint.maxWallMinutes`. For each change set that you adopt, in order:
   `git merge --no-ff origin/<its head branch>` into the train branch (union-merge the
   additive ledgers as in `qariah-post-sprint` Step 0.6), Tier 1
   (`node scripts/ci-local.mjs`), then the build of each platform its paths touch (both when
   `native`) and Stage 1 plus the cases of the change set itself: `changeSets[i].cases` of the
   plan (its own paths against its merge base, `scripts/pr-contract.mjs cases`), never only
   the range cases of step 1. An agent P0 case of the change set that is `NOT RUN` on a
   platform is not green: treat it as red (2026-11-27: the train 2026-11-27-2 adopted #1143
   with only Stage 1, and its AUTH P0 cases did not run). Green: it stays, and the next change set
   goes on top. Red: undo only that merge in the local train branch (it is not pushed yet:
   `git reset --hard <the sha before the merge>`), comment the failed step and its evidence on
   the PR, and file one owner-queue `info` item (`--key=train-held-<pr>`) for the Steward. A
   red change set never stops the train: the head and the green change sets still ship.
6. **Ship.** From the train tree (never `qariah-main`): `qariah-post-sprint` Step 14 (the
   version reconciliation, then the internal TestFlight and the Play internal uploads) and
   Step 14b. Then:
   - With no adopted change set, the train branch is the head of `qariah-main`: open no PR.
   - With adopted change sets: open the train PR (`train/<date>` → `qariah-main`, a draft,
     `### Verification` with `Lane: train`), run `node scripts/ci-local.mjs --pr`, run
     `gh pr ready`, and merge it with `gh pr merge --merge` (Step 16) only when every check
     on the head commit passes and every gate of `merge.requiresAll` is true.
   - Tag the commit that you built with `plan.greenTag` (`train-green/<date>`, or
     `train-green/<date>-<n>` for a later train of the day): `git tag <plan.greenTag> <sha>` and
     `git push origin <plan.greenTag>`. Only a green train makes a tag: the tag is the
     `--good` end of the next red train's bisect.
7. **A red train.** It finds the merge that broke it, opens a revert PR, and files ONE
   owner-queue item (`train.red`):
   - Name the failed step and its test command: Tier 1 → `node scripts/ci-local.mjs`;
     Android build → `bash scripts/android-archive.sh --lab` in the bisect tree is not
     admitted, so use `bash -c 'cd android && ./gradlew assembleRelease'`; iOS build → the
     bounded `xcodebuild -configuration Release -sdk iphonesimulator`; a device case → the
     build, then the case through `scripts/device-lease.mjs run --role=train`.
   - With one merge since the last green train, that merge is the culprit. With more, make a
     bisect worktree `../qariah-v2-bisect-<date>` (detached at the last green train, then
     `scripts/bootstrap-worktree.sh`), and run, with `run_in_background`:
     `bash scripts/bounded.sh 240 -- node scripts/train-bisect.mjs --good=<plan.since> --bad=<plan.head> --tree=<bisect tree> --verify-good --json -- <test command>`.
     Verdict `culprit`: the merge and its PR. Verdict `environment` (exit 4: the last green
     train fails too): the cause is not a merge; revert nothing, file one owner-queue
     `action` item with the evidence, and stop. Verdict `inconclusive` (exit 5): revert
     nothing; file one `decision` item.
   - The revert: a branch `train/revert-<pr>-<date>` from `origin/qariah-main`,
     `git revert -m 1 <merge sha>` (a NEW commit; never a force-push, never a revert of a
     `train-revert` PR), push, open a DRAFT PR with the label `train-revert`, `Lane: train`
     and `Refs #<pr>`, run `node scripts/ci-local.mjs --pr`, then `gh pr ready`. When the
     time limit allows, adopt it at once as a change set (step 5): a green revert ships in
     this train. Else the next train adopts it first.
   - The one owner-queue item:
     `node scripts/owner-queue.mjs ask --kind=decision --priority=P1 --run=autoSprint --key=red-train-<date> --title="Red train <date>: #<pr> broke <step>; revert #<revert>" --reply="revert <pr>" --body-file=<evidence>`.
     Comment the same evidence on the culprit PR and reopen its work-order issue.
   - The head stays red, so nothing uploads, and no tag is made. Remove the bisect tree.
8. **Teardown and report** as in "Teardown" below; release each device lease. The card's
   `SHIPPED` line names the build, the adopted change sets, and the held ones.

**What the train does not do:** pick up issues, write stories, or run `qariah-sprint-execute`.
The `pickup` and `scopedPickup` blocks of the policy belong to the workers.

## Worker mode — one scoped bundle (Gates 1 and 2)

The scheduled task `qariah-scoped-worker` (task name `worker`; limits `runLimits.worker`)
takes ONE bundle a run (`workers.bundlesPerRun`): the eligible bundle of the `scoped` bucket
with the lowest `order:<n>` label (`scopedPickup`), else one evidence pickup (`pickup`).
The rules of the old policy mode for scope still apply (a valid `### Scope` or
`### Evidence` block, "Start after PR #N merges", `needs-decision` for a product question,
`hold.buckets` and `hold.labels`).

0. **Finish first (2026-11-26).** Before a new bundle, list the open worker PRs:
   `gh pr list -R omar-zarka/qariah-v2 --state open --search "head:worker/" --json number,headRefName,body`.
   For each PR whose `### Verification` block says `Device cases: PENDING`, or has a case
   `NOT RUN` that a device now present can run: take the cases from
   `node scripts/pr-contract.mjs cases --base=origin/qariah-main --head=origin/<its branch> --json`
   (plus Stage 1), run them on leased devices (`--role=worker`), write each result into the
   block, merge `qariah-main` into the branch, run `node scripts/ci-local.mjs --pr`, run
   `gh pr ready`, and merge it as in step 5. A P0 case whose device is absent stays
   `NOT RUN — no device`; the PR waits, and `device-lease.mjs presence --file-owner-queue`
   has filed the device. The worker owns its PRs to the merge: the train never takes a
   `Lane: session` PR. Take a new bundle only when no worker PR can move, and the next
   priority window is more than `workers.stopNewStoryBeforeWindowMinutes` away.
1. `bash scripts/run-start.sh worker` (after a `git pull --ff-only` of the checkout, so that
   the scripts are the trunk's). Exit 5 = the Usage Budget gives this window to the
   train or the Auditor: `bash scripts/run-end.sh worker SKIPPED --stop=budget_window`, and
   end. The line `BUDGET cheaper` = dispatch every step to the `qariah-runner` agent. Use the
   `nextWindowMin` of the `usage-budget:` line: start no new story when the next window
   opens in less than `workers.stopNewStoryBeforeWindowMinutes`.
2. **Gate 1.** `node scripts/work-start.mjs` for the bundle (it adopts the scoped issue as
   the work order). Work in the worktree `workers.worktree` on the branch `workers.branch`.
3. **Build the bundle** with `qariah-sprint-execute`: each issue is a story, its Scope block
   is the task spec. Design, code and review on the default model; builds, device runs, CI
   watches and read-backs on the `qariah-runner` agent.
4. **Gate 2.** One PR for the bundle, a draft, with the `### Verification` block. Run the
   device cases that `scripts/pr-contract.mjs` computes, on devices from
   `device-lease.mjs --role=worker` (a worker waits; it never takes a device from the train
   or the Auditor). Run `node scripts/ci-local.mjs --pr`, merge `qariah-main` into the
   branch, then `gh pr ready`.
5. **Merge (D2 A).** `Lane: session`: merge with `gh pr merge --merge` when the contract
   check is green and every check on the head commit passes. `Lane: train` (it changes a
   train path): leave it ready and green; the train adopts it.
6. A worker never uploads a build, never arms `.claude/.autonomous-run`, and never merges a
   `Lane: train` PR. Close with `node scripts/work-close.mjs --order=<n>`, then
   `bash scripts/run-end.sh worker <status>` (`--stop=rate_limit` when the usage limit
   stopped the work). Run it on every path, also when a PR waits for its device cases: the
   `run-health` line is how the retro, the digest and the failure budget see a worker.

## Teardown (train mode and worker mode)

After the card, shut down every device the run started: `adb -s <serial> emu kill` for an
emulator it booted, `xcrun simctl shutdown <udid>` for a simulator it booted. Record which
ones it booted at the device step, so that it never shuts down a device the owner had
running. Release each device lease. Then remove the run's worktree: the train runs
`node scripts/train-tree.mjs end --tree=../qariah-v2-train-<date>` (and the same for
`../qariah-v2-bisect-<date>`) on every path, green or red. It keeps a tree that holds a
commit missing from origin, or a tracked change that is not a version stamp, and says so;
the next train's `stale` step or the Disk Janitor (`janitor.trainReapHours`, 20 h) takes it
later. A kept 12 GB tree failed the next train's build-ios floor on 2026-11-27 (#1197).

A worker removes its tree on every path, after `work-close.mjs` and when its branch is
pushed: `git -C ~/claude/qariah-v2 worktree remove ../qariah-v2-worker-<bundle>`. Do not add
`--force`: git then keeps a tree with a change or an untracked file, and says so. Name a kept
tree in the report. `node scripts/prune-held-trees.mjs` (a worker tree more than 6 h old,
pushed, with only version-file changes) or the Disk Janitor (its PR merged or closed) takes
it later. `<bundle>` is the name after `bundle:` of the bundle label (`storage`), or
`issue-<n>` for a bundle of one issue: lower-case letters, digits and single hyphens. The
run-limits hook allows this name only beside the main checkout (`WORKER_TREE_NAME` in
`scripts/lib/train.mjs`), and it refuses an `rm -r` of any other worktree or of the main
checkout (#1217). Until 2026-11-27 the hook refused this teardown, and each worker run left
its tree.

Run identity: the train uses branch `train/<YYYY-MM-DD>`, worktree
`../qariah-v2-train-<YYYY-MM-DD>` and the plan `planning/trains/<date>.md`; a worker uses
`workers.branch` and `workers.worktree`. The work-order issues are the live registry
(Gate 1); `planning/ACTIVE_SPRINTS.md` stays as history. The ceiling is unchanged: internal
TestFlight + Play internal only. A public beta goes through the Release Auditor and the
Promoter, on Omar's reply (`qariah-release-auditor`, `qariah-promoter`).

## Autonomous-mode marker + the publish ceiling (hard-enforced)

The moment GATE 1 is approved, **create the marker** `.claude/.autonomous-run` (e.g. `touch "$CLAUDE_PROJECT_DIR/.claude/.autonomous-run"`). It arms the `qariah-publish-guard` PreToolUse hook, which **blocks** `--public-beta`, `--prod`, `promote-beta-to-prod`, `--track production`, and any archive/publish run while on `qariah-main` (where the scripts auto-resolve to prod). **Remove the marker** at GATE 2 and on **any** abort or hard-stop — a lingering marker would block a later human-driven prod publish.

Belt **and** suspenders: the skill must *also* self-enforce the ceiling (publish only from the sprint branch via `ios-archive.sh --upload` → auto-`.beta`, and `android-archive.sh --bundle` → prelive AAB → Play **internal** track). The hook is the backstop, not the only line of defense. Never try to work around a hook denial — it firing means something tried to escalate past beta.

## Hard-stop conditions — UNPLANNED surfaces (always pause and ask)

Even mid-autonomy, **stop and surface to the user** on any of:
- `qariah-boot-gate-verify` returns `Overall: FAIL` (baseline, Tier-2, or any invocation).
- **External-state collision** — the post-sprint Step 14 / hard-rule #14 HEAD-check finds a parallel sprint wrote the overlapping R2 / TestFlight / Play / upstream surface since this branch cut. R2/TestFlight/Play are last-writer-wins; do not clobber.
- A task is `BLOCKED` on a genuine product / design / UX decision (use `AskUserQuestion`; don't guess — the Sprint 27 lesson).
- An **unanticipated divergence** is required that kickoff didn't scope (run `upstream-first-refactor-check`, then surface).
- A **High** finding from `/security-review` or `/code-review` that isn't a trivial self-fix.
- **Tier-2 regression red** (full-Jest, branding, URL-leak, the ADB device checks, or an agent P0 case FAIL from `qariah-post-sprint` Step 5).
- The publish-guard **hook denies** a command.
- You're near a stated token budget for the run.

A hard-stop is not a failure of autonomy — it's the design. Surface it cleanly with the context to decide, and **remove the marker** if you're going to wait on the user for a while.

## Resuming an interrupted run

The pipeline is resumable from durable state — `planning/sprint-{N}-tasks.md` checkboxes (execute progress), `planning/ACTIVE_SPRINTS.md` (phase), and the sprint plan. On resume: read those, check whether `.claude/.autonomous-run` is still present (re-arm if continuing autonomously, clear if handing back to manual), and continue from the first unchecked task or the next post-sprint step. Don't restart from scratch.

## One-time setup (per environment)

Nothing to set up in a checkout of `qariah-main`. Since 2026-09-27 `.claude/settings.json` is **committed**. It wires two `PreToolUse` hooks in every checkout, cloud sessions included:
- `.claude/hooks/qariah-publish-guard.sh` (matcher `Bash`) — hard rules #6/#7/#8 always, and the publish ceiling while `.claude/.autonomous-run` exists.
- `.claude/hooks/qariah-run-limits.sh` (matcher `*`) — the limits of a scheduled run (`runLimits` in `docs/operations/auto-sprint-policy.json`). It does nothing in an interactive session.

Check both with `bash .claude/hooks/test-guards.sh` (exit 0 = all pass). A checkout of a branch that is older than 2026-09-27 (for example `release/3.2.0-pre-sdk56`) has no `.claude/settings.json`, so its sessions get no hook from the repository.

## Optional: schedule the unattended portion

For a hands-off overnight run, the user can approve scope now and have the autonomous portion run later: after GATE 1, the post-approval pipeline can be launched via `/schedule` (a cloud cron agent) or kicked off in a background session. The scope gate stays human; only the unattended middle is scheduled. Don't schedule across the scope gate — approval must precede the marker.

---

## When to use this skill

- The user wants a full sprint run with minimal intervention: "run sprint N", "autonomous sprint", "/qariah-sprint-run".
- The `qariah-daily-auto-sprint` scheduled task fires (train mode — see above), or the `qariah-scoped-worker` task fires (worker mode).
- They've accepted that internal/beta publishing happens without them, and they'll review the outcome + decide on wider promotion.

## When NOT to use this skill

- The user wants to drive the sprint hands-on — invoke `qariah-sprint-kickoff` / `qariah-sprint-execute` / `qariah-post-sprint` directly instead.
- A hotfix or one-off outside the sprint cadence (`qariah-triage-remediate`).
- Any run where the user wants to publish public-beta or prod as part of the flow — that needs direct supervision by design; the wrapper deliberately can't.

---

## Maintenance note

This wrapper is intentionally thin — all real work lives in the three sub-skills + `qariah-boot-gate-verify` + `docs/operations/verification-tiers.md` + `docs/operations/regression-test-plan.md` (the 3-stage device-validation plan the boot-gate + Tier-2 run) + the publish-guard hook. If you find yourself adding sprint logic here, it probably belongs in one of those instead. Keep this file about **orchestration + gates + guardrails** only.

**Sibling skill:** `qariah-contribute` is the contributor-facing counterpart — same engine (`qariah-sprint-execute`) + same `docs/operations/verification-tiers.md`, but its own scope-intake (a contributor's idea, not our sprint sources) and no publish/close. Keep shared rules in the canonical sources so the two can't drift; `qariah-hygiene-sweep` checks for duplication.
