---
name: qariah-sprint-kickoff
description: Kicks off a Qariah v2 sprint with fork-discipline pre-checks. Use this skill when the user says "start sprint N", "begin sprint", "kickoff sprint", "/qariah-sprint-kickoff", or similar. Cold-start safe — reads CLAUDE.md + HANDOFF.md first so a fresh session has full context. Reviews divergence ledger + TECH_DEBT + the filed-issue backlog (GitHub issues via the triage digest), scopes the sprint, presents scope back to user, sets up the worktree, and verifies builds.
---

# Qariah v2 Sprint Kickoff

> **Standing rules to load first:** read `docs/operations/standing-rules/fork-upstream.md`, `docs/operations/standing-rules/process-agents.md` before you start (CLAUDE.md, "Standing rules", says when each file applies).

Run these steps **in order** to start a sprint cleanly. This skill is **cold-start safe**: invoking `/qariah-sprint-kickoff` in a fresh session is sufficient — the early steps bootstrap context before any decisions are made.

The first hour of every sprint is spent on context-load + upstream review + divergence/tech-debt review before any new feature work begins. This prevents merge conflicts compounding and keeps tech-debt from rotting across sprints.

---

## Step 0 — Cold-start context load

Before doing anything else, read these in full:

1. `~/claude/qariah-v2/CLAUDE.md` — operational doc, hard rules, latest sprint summary.
2. `~/claude/qariah-v2/HANDOFF.md` — stable pointer to the most recent per-sprint handoff (under `planning/handoffs/handoff-sprint-{N}.md`). Follow the pointer and read that handoff too — its "Deferred to Sprint N+1" section is the primary input to scope.
3. **The open work orders** — `node scripts/work-start.mjs --list`. Since 2026-11-26 (Graph v2 Gate 1, `docs/operations/graph-v2.md`) the open `work-order` issues are the live registry of the work in flight: sprints, sessions, workers and scheduled runs. Each one names its branch, worktree, files and external state. The collision-detection step (Step 0.5 below) reads from here. `planning/ACTIVE_SPRINTS.md` is history: do not edit it by hand.

Also surface from memory: `~/.claude/projects/-$(printf %s "${HOME#/}" | tr / -)-claude-qariah-v2/memory/MEMORY.md` is auto-loaded; skim the **Current state** section for the latest sprint-state entry.

Run `git worktree list` to corroborate what the registry says — if a worktree appears on disk but no open work order names it (or vice versa), surface the drift to the user before proceeding.

After this step, state in one sentence: which sprint just closed, what the headline carryover items are, what sprint number is being kicked off, and which other work orders (if any) are open.

## Step 0.5 — Parallel-sprint collision detection

If `node scripts/work-start.mjs --list` shows no open work order: skip this step; branch off `qariah-main` as normal in Step 5.

If there are open work orders, **before scoping**, draft the new sprint's expected:
- **File footprint** — list of paths the sprint is likely to heavily touch, inferred from the carryover handoff + TECH_DEBT picks. Best-effort.
- **External-state-write claims** — any R2 catalog mutations, ops-console operations, upstream PR targets, TestFlight bundle uploads the sprint will perform.
- **Reserved counter ranges** — next DIVERGENCE_LEDGER row #s, next TECH_DEBT row #s (read the **`Next TECH_DEBT id`** marker at the top of `TECH_DEBT.md` — ids are permanent across `TECH_DEBT.md` + `TECH_DEBT_ARCHIVE.md`, so the marker is authoritative and you never scan the archive), next `DATA_VERSION` bump.

Then auto-detect overlap with the `files:` line and the `### External state` section of each open work order:

| Overlap type | What it means | Action |
|---|---|---|
| **No overlap** | New sprint touches paths none of the in-flight sprints care about | Branch off `qariah-main` (Step 5). Proceed normally. |
| **File-footprint overlap only** | Shared paths in git-tracked files (e.g., `config/featureFlags.ts`, `DIVERGENCE_LEDGER.md`) | Branch off the overlapping sprint's HEAD instead of `qariah-main` (the Sprint-18-off-Sprint-17 pattern). Rebase or cherry-pick at close. Note this in the sprint plan. |
| **External-state-write overlap** | Both sprints will write the same R2 prefix, ops-console catalog, upstream PR queue, or TestFlight bundle variant | **STOP and surface to the user.** These collisions are NOT git-mergeable — they're last-writer-wins on live state. Two recovery options: (a) sequence — wait for the other sprint to close + verify HEAD before this one starts external writes, or (b) carve scope so the new sprint avoids the contested external surface. User picks. |
| **Reserved-counter overlap** | Both sprints reserve the same DIVERGENCE_LEDGER #, TECH_DEBT #, or DATA_VERSION bump | Shift the new sprint's reservation to the next free range. Mechanical. |

Document the detection result + chosen branching strategy in the sprint plan (Step 4).

## Step 1 — Review upstream Bayaan changes

```bash
cd ~/claude/qariah-v2
git fetch upstream
git log --oneline qariah-main..upstream/develop | head -30
```

If `upstream/develop` is ahead:
- Are there commits that affect files Qariah has diverged from? Cross-reference with `DIVERGENCE_LEDGER.md`.
- Did the weekly upstream-sync cron already merge them? Check open PRs:
  ```bash
  gh pr list --state open --search "Sync upstream"
  ```
- If the sync cron hasn't run yet (or has a pending PR awaiting review), **resolve that first** before starting sprint work. Otherwise the sprint will accumulate conflicts.

## Step 2 — Review the divergence ledger

Open `~/claude/qariah-v2/DIVERGENCE_LEDGER.md`. For each row:

- Has Bayaan upstreamed similar functionality independently this week? If yes, the row may be obsolete — drop the diff and mark Resolved.
- Are any rows blocking the new sprint's scope? Address before scoping.
- Are any open upstream RFC PRs (XF-NNN) close to merging? If yes, the matching Qariah-side adoption is a natural sprint candidate.

## Step 3 — Review TECH_DEBT.md

Open `~/claude/qariah-v2/TECH_DEBT.md` — it now holds only OPEN / PLANNED / IN PROGRESS / REPORTED / PARTIAL rows (resolved rows are archived in `TECH_DEBT_ARCHIVE.md`, which you don't need to load for triage). Walk every open row and bucket each into one of three buckets:

**Bucket A — Autonomous-closable (fold into sprint scope as explicit stories):**
A row qualifies for Bucket A when ALL of:
- Scope is bounded and well-understood (no external dependency, no design decision pending).
- Fix path is named in the row body or trivially derivable from the codebase.
- No user input, external coordination, or product judgment required.
- Touches files Claude can verify with `tsc --noEmit` + boot-gate.

Examples that have qualified historically: comment-aware lint fixes, dead feature-flag removal, single-script ffmpeg transcodes, regex-fragility hardenings, ESLint rule flips, version-sync helpers. Examples that have NOT qualified: anything blocked on QF (#53 public OAuth client), anything requiring catalog data the user hasn't curated, anything needing UX decisions.

**Bucket B — Lifecycle-recommended (recommend; let scope decision land in step 4):**
Read the latest sprint's retro + handoff to infer where the app is in its lifecycle (e.g., post-TestFlight stabilization, pre-launch polish, mid-feature-build, infra-hardening) and recommend 1–3 TECH_DEBT rows that match. For instance:
- Post-TestFlight cycle → prioritize sync/stability/observability rows.
- User-feedback sprint → prioritize UX-polish rows.
- Pre-launch → prioritize release-checklist and boot-gate-reliability rows.
- Quiet/infra sprint → prioritize upstream-PR debt (chore PRs, RFC follow-ups).

**Bucket C — Defer (do not surface):**
Blocked rows, rows owned externally, rows whose context has changed and need re-triage. Do nothing for these in kickoff.

Output of this step is a draft list:
- Bucket A: rows numbered + one-line fix description each (will become explicit stories in the sprint plan).
- Bucket B: rows numbered + one-line lifecycle rationale (the user will accept/reject in step 4).

## Step 3.5 — Review the filed-issue backlog (GitHub issues)

`TECH_DEBT.md` (Step 3) is internal debt. It does **not** include the user-facing backlog
in the GitHub issue tracker — the auto-filed diagnostics issues (Sentry/Play/PostHog
crashes), user-voice issues (store reviews, TestFlight feedback), **feature requests**, and
incident umbrellas. The daily triage **fix-loop** drains the small, stack-traced, single-PR
bugs (the "loop queue") into draft PRs on its own — but it **deliberately never touches**
feature requests, incident root-causes, or cross-cutting work. **Those fall through the
crack unless a sprint picks them up.** And separately: the draft PRs the loop *does* open it
**never merges** (they await the Tier-2 device/OEM gate a sprint provides). So a sprint does
two things with the loop's output — it **picks up** what the loop won't touch, and it
**adopts + lands** what the loop already drafted. This step is where kickoff sees both.

Pull the bucketed partition from the canonical digest (read-only; writes nothing):

```bash
cd ~/claude/qariah-v2
node scripts/triage-digest.mjs --json --dry-run 2>/dev/null > "$TMPDIR/kickoff-issue-backlog.json"
```

- **Offline / `gh` unauthenticated** (`gh api user` fails) → note "filed-issue backlog not
  consulted (offline)" and skip the step; do not error.
- **Script missing** (older checkout before the digest landed) → fall back to
  `gh issue list -R omar-zarka/qariah-v2 --state open --label enhancement --label feature-request`
  and `--label incident`, or just read the pinned **📊 Daily Triage Digest** issue by hand.

Triage the buckets for **sprint** relevance (the inverse of the loop's remit — pull in what
the loop won't or can't finish; never re-scope what it already drafted):

| Bucket (from `.buckets` / `.loopQueue`) | Sprint action |
|---|---|
| 📐 **`brief:approved`** (a `brief` issue the owner approved with `go feature <n>`; `gh issue list -R omar-zarka/qariah-v2 --state open --label brief:approved`) | **First.** The Scoper (`qariah-scoper`) wrote the brief and the owner approved it, so its scope, flag plan, upstream check and metric are decided. Take it as a story as written; the fix PR carries `Refs #<brief>` so the build is stamped and the Scoper reads the metric. An open `brief` without the label waits for the owner's reply: do not scope it. |
| 🌟 **feature-request** | **Strong candidate.** The loop never fixes these — a sprint is the *only* path to ship them. Surface each (#ref) as a product-story candidate for Step 4. Since 2026-11-05 a feature request reaches a sprint through a brief (the row above), and since 2026-11-11 also as a `scoped` issue with a `### Scope` block that the auto-sprint takes (`scopedPickup` in `docs/operations/auto-sprint-policy.json`; every eligible scoped bundle in one run since 2026-11-24, #1125); scope one directly only when the owner asks for it in this session. |
| 🚨 **incident** (umbrellas, esp. high member-count) | **Strong candidate** for a root-cause story. The loop drafts at most one symptom-level fix per incident and skips pinned ones; a deep fix (e.g. `cold-start-hang`, `memory-oom`) is sprint-sized. |
| 🐛 **actionable** that is **pinned-open** or too big for one loop PR | Candidate. Pinned = under active work that a sprint may be the right home to finish; cross-cutting bugs exceed the loop's one-PR remit. |
| 💥 **native-crash** at `critical`, recurring | Candidate for a hardening/investigation story (device/OEM work the loop can't do from a stack alone). |
| 📦 **awaiting-release** (`fixed-in:<build>`) | **Not stories.** A build already carries the fix; `prod-close.mjs` closes these at production. Re-scope one only when it recurs on a build ≥ its `fixed-in`. |
| 📝 feedback · ⭐ reviews · 📉 release-health | **Not stories** — signals. Fold into *prioritization rationale* (e.g. a ★1 "won't open" cluster argues for prioritizing the cold-start incident), and flag release-health/owner-action items to the user. |
| 📋 **awaiting-merge** (`remediation-drafted`) | **Adopt — do NOT re-implement.** The loop already opened a twice-reviewed, gate-passed draft PR; re-scoping it as a story double-works it. Instead surface each (**#ref + PR link**) as an **adoption candidate** — `post-sprint` Step 0.6 merges the sound ones into the sprint branch so they ride the sprint's Tier-2 boot-gate (the device gate they're waiting on) + beta. List them so GATE 1 can confirm which to adopt. |

Output of this step: (1) a draft list of **issue-derived candidate stories** (each with its
`#ref`) for Step 4, and (2) a list of **loop-drafted PRs to adopt** — each with its `#ref` +
PR link — which are *landed at close* (`post-sprint` Step 0.6), not re-implemented as stories.
Both go into the GATE 1 scope presentation so the user approves the story set AND which draft
PRs to adopt in one pass.

**Policy mode (daily auto-sprint, `qariah-sprint-run` invoked by `qariah-daily-auto-sprint`).**
Read `docs/operations/auto-sprint-policy.json` and compute the scope mechanically:

```bash
node scripts/triage-digest.mjs --json --dry-run > "$TMPDIR/digest.json"
gh pr list -R omar-zarka/qariah-v2 --state open \
  --json number,title,headRefName,url,mergeable,statusCheckRollup,labels,isDraft > "$TMPDIR/prs.json"
```

- A PR is a **loop draft** when it carries the `remediation-drafted` label **or** its
  `headRefName` matches one of `adopt.branchPatterns` (`qariah/fix-*`, `qariah/triage-*`,
  `ops/triage-ledger-*`), and does not match `adopt.excludeBranchPatterns`
  (`ops/` other than `ops/triage-ledger-*`, and `qariah/repro-*`). `ops/triage-ledger-*`
  was added 2026-09-24 on owner decision — the blanket `^ops/` exclude left ledger PRs with
  no route to merge at all, and four accumulated. A ledger PR touches
  `docs/operations/triage-state.md` and nothing else; check the file list. Either
  signal alone is enough — the 2026-09-07 dry run found the label on the issues but not
  on the PRs, which made every draft invisible to a label-only query.
- **Adopt** every loop draft that `node scripts/local-pr-checks.mjs --pr=<n>` reports
  GREEN (mergeable, no failed check, and a run of each required gate), up to `adopt.max`. A draft with a red check is left for the loop's Step 3.5
  (CI follow-up), not adopted.
- **Adopt the weekly upstream-sync PR** (label `upstream-sync`, not a draft, not `needs-decision`) the same way, ALONE (`adopt.upstreamSync`; post-sprint Step 0.6b): a run with a green sync PR takes no loop draft and no pickup.
- **Pick up** `loopQueue` entries (bucket `actionable`, not pinned, not an incident umbrella)
  that have **no** open draft PR and whose body + comments pass
  `node scripts/lib/evidence-block.mjs`, up to `pickup.max`. Each becomes one story.
- **Pick up scoped work** (`scopedPickup`, owner 2026-11-11): issues of the bucket `scoped`
  (label `scoped`, not pinned, no open PR) whose body passes `node scripts/lib/scope-block.mjs`,
  every eligible bundle a run (owner, 2026-11-24; it was one bundle a run since 2026-11-12):
  bundle by bundle, the bundle of the lowest `order:<n>` label first (else the oldest), each
  bundle (every eligible issue with the same `bundle:<type>` label) in `order:<n>` order, with
  no count limit while `scopedPickup.max` is null; an issue with no `bundle:` label is a
  bundle of one. An issue whose block waits for an open PR ("Start after PR #N merges") is not
  eligible. Each becomes one story, and its Scope block is the task spec (Files, Acceptance,
  Test). Write down the run's start time. Start no new scoped story when the run is
  `scopedPickup.stopNewStoriesAfterMinutes` old: the close-out must fit inside
  `runLimits.autoSprint.maxWallMinutes`. A story that the run did not start or did not finish
  stays open, and the next run takes it first. A run that adopts the upstream-sync PR takes none.
- **Hold** everything in `hold.buckets` / `hold.labels`. List them for the card's `HELD`
  section; do not scope them.
- Write the result to `planning/auto-sprints/<YYYY-MM-DD>-plan.md` (goal: "daily bug-fix
  sprint <date>", the adoption list, the pickup stories with their Evidence pointers, the held
  list, and the **Test cases** section of Step 4 for each adopted draft and pickup). **Do not present it with `AskUserQuestion`** — the policy file is the approval.
- **Empty adopt + empty pickup → stop the whole run** with the one line `nothing to ship`
  (`skipWhenEmpty`). No worktree, no boot-gate, no beta.

## Step 4 — Scope the sprint + verify scope with user

Use the rebuild plan (`~/claude/qariah-v2/planning/qariah-v2-rebuild-plan.md`) as the source of truth for sprint sequence (Sprint 0–5). For sprints beyond 5 (v2.x backlog), reference the deferred-features register and the last handoff's "Deferred to Sprint N+1" section.

For each candidate sprint story, ask:
- Does this story require a divergence from upstream Bayaan? If yes, run the `upstream-first-refactor-check` skill before scoping it.
- Can the story be implemented as a multi-tenant refactor PR'd upstream first, then a Qariah config change? Default to yes.
- Are there any blocking divergences in the ledger that need to land first?

Combine the carryover stories (from handoff) + Bucket A picks (from step 3) + selected Bucket B picks + selected **filed-issue stories (from step 3.5 — feature requests / incident root-causes / cross-cutting bugs)** into a sprint plan. Write it to `~/claude/qariah-v2/planning/sprint-{N}-plan.md`. **The plan file lives inside the sprint worktree once created (hard-rule from Sprint 17 retro), so create it after step 5 if cleaner — but stage the contents now.** Include:
- Goal (one sentence)
- Stories (with acceptance criteria) — clearly mark TECH_DEBT pickups with their row numbers and filed-issue pickups with their GitHub `#ref`s
- Divergences planned (cross-ref ledger)
- Upstream PRs planned (with target PR titles)
- **Loop-drafted PRs to adopt at close** (from Step 3.5) — each `#ref` + PR link. These are *landed* via `post-sprint` Step 0.6, not re-implemented as stories; list them separately so they're not confused with new build work.
- Boot-gate verification plan (iOS + Android, both)
- **Test cases** — map each story (and each adopted draft PR) to the device test cases it touches. Follow `docs/operations/regression-test-plan.md` → "Case catalog" → "Choose the cases for a change":
  1. List the files the story will change (from the story, the TECH_DEBT row or the issue; for an adopted draft, `gh pr diff <n> --name-only`).
  2. Find each path in the catalog's path table. Under the story, write the areas of its row and **every** case id of those areas, at any stage, plus the row's extra cases. Mark each id `agent`, `owner` or `both` from its Who column. A split value such as "agent (Android), owner (iOS)" counts as `both`. Do not list QP-00 to QP-12: Stage 1 always runs.
  3. Check the risk triggers in `docs/operations/verification-tiers.md` → "When to run the full regression (Stage 2)". Write each trigger that the scope fires, with the areas it adds. Write "none" when no trigger fires. In policy mode, a fired trigger holds the PR for the owner (`auto-sprint-policy.json` → `verify.stage2`).

  `qariah-sprint-execute` Step 1 copies these ids onto each task's `**Test cases:**` line. In policy mode, write the same section into `planning/auto-sprints/<date>-plan.md`.

**Verify scope back to the user** (skip in policy mode — the policy file is the approval; log the scope into the plan file instead). Present the scope as a short summary — goal, story list (max 1-line each), divergences, upstream-PR targets, TECH_DEBT rows being bundled, **the loop-drafted PRs to adopt (with #refs)**, and the fired risk triggers (from the Test cases section). **Proceed unless the user objects in the same turn.** This is a soft gate, not a hard one — for a cold-start `/qariah-sprint-kickoff` the goal is to move into worktree setup without a second prompt unless the user pushes back.

## Step 5 — Set up the sprint worktree + open the work order

Branch off the base chosen in Step 0.5 (default `qariah-main`; the overlapping sprint's HEAD if file-footprint overlap was detected):

```bash
cd ~/claude/qariah-v2
# BASE is qariah-main by default, or e.g. sprint-{M}-qariah-{descriptor} if branching off an active sprint
BASE=qariah-main
git worktree add ../qariah-v2-sprint-{N} -b sprint-{N}-qariah-{descriptor} ${BASE}
cd ../qariah-v2-sprint-{N}
npm install
```

The worktree pattern keeps sprint work isolated from the main `qariah-v2` checkout, so the main tree stays available for upstream-sync reviews and emergency fixes.

If sprint-plan.md wasn't yet written in step 4, write it now under the new worktree's `planning/`.

**Open the sprint's work order (Gate 1)** in the new worktree, before the first edit. Do not edit `planning/ACTIVE_SPRINTS.md`: the open `work-order` issues replace it.

1. File one sprint issue with a `### Scope` block (`scripts/lib/scope-block.mjs`): `Kind: bundle`, the stories in `Change`, the file footprint from Step 0.5 in `Files`, `Size: M`. Check it: `gh issue view <n> --json body -q .body | node scripts/lib/scope-block.mjs`.
2. Adopt it as the work order, with the external-state claims from Step 0.5:

```bash
node scripts/work-start.mjs --adopt=<n> --size=M \
  --upstream="<upstream-first | qariah-only | not-applicable> — <ledger row, RFC, or none>" \
  --devices=pixel3,a10s,iphone \
  --external="<R2 prefix, ops-console catalog, TestFlight bundle, upstream PR target, or none>"
```

3. A sprint that the Scope block refuses (risk high, or bigger than half a day for each story) is size L. Use `--size=L --proposal=<artifact URL>`. The owner's scope approval is the comment `go` on the issue; until then `work-start` exits 3 and the sprint waits. In policy mode, the policy file is the approval: an auto-sprint is size M and never L.

The work order holds the reserved counter ranges too: write them in the issue body under `### Reserved` (DIVERGENCE_LEDGER rows, TECH_DEBT ids, `DATA_VERSION`). Push the kickoff commit at once (`process-agents.md`), so the next kickoff sees the branch.

## Step 6 — Verify the worktree builds

First, bootstrap the fresh worktree's environment: run `scripts/bootstrap-worktree.sh` from the new worktree (add `--ios` when the boot-gate will build iOS). It idempotently copies the gitignored files a build/publish needs from the main checkout (`.env.local`, `ios/ExportOptions.beta.plist`) and surfaces the `adb`-PATH / Metro-from-worktree caveats. Run it BEFORE the boot-gate so it can never fail on a missing gitignored file — this closes the papercuts Sprints 17/28/36/39/40 each re-hit (esp. `ios/ExportOptions.beta.plist`, without which `ios-archive.sh --upload` hard-aborts pre-flight). Safe to re-run; a no-op once the files are present.

Then, before writing any code, invoke `qariah-boot-gate-verify` against the new worktree branch (`variant: debug`, `platforms: both`). The sub-skill encodes every pre-flight check (DerivedData purge after Xcode update, `adb reverse`, pod-install drift detection, etc.) and returns a structured pass/fail.

If `Overall: FAIL`, surface to the user immediately. Sprint scope can't proceed if the baseline is red — fix the inherited-Bayaan-side issue first, or escalate.

Do NOT inline `npm run ios` / `npm run android` here. The single-source-of-truth invariant is what makes hard-rule #5 enforceable across sprints (Sprints 12/13/14 each skipped boot-gate by inlining a custom shortened procedure; the sub-skill exists so future kickoffs can't repeat that).

## Step 7 — Update memory

Add or update the sprint-state entry in `~/.claude/projects/-$(printf %s "${HOME#/}" | tr / -)-claude-qariah-v2/memory/project_sprint_state.md` (derive the folder name from `$HOME`; never write it as a literal):
- Sprint N goal
- Stories scoped (including TECH_DEBT rows bundled)
- Worktree path
- Date kicked off

This makes the sprint resumable across Claude Code sessions.

## Step 8 — Hand off to the execution loop

Kickoff ends here: the worktree exists, the plan is staged, the baseline boot-gate is green, the sprint is registered `Active`. **Do not start building in this skill.** Invoke **`qariah-sprint-execute`** — it decomposes `planning/sprint-{N}-plan.md` into a task plan and works it task-by-task with isolated subagents, two-stage review, and per-task (Tier-0) verification (`docs/operations/verification-tiers.md`), then hands off to `qariah-post-sprint` to close. Keeping the build phase in its own skill is what stops verification from being end-loaded to close-out.

---

## When to use this skill

- Starting a new sprint in Qariah v2.
- User says "start sprint", "begin sprint", "kickoff sprint", "next sprint", or types `/qariah-sprint-kickoff`.
- After a sprint closes (post-sprint skill done) and the next is queued.

## When NOT to use this skill

- Mid-sprint scope changes — those are story-level adjustments, not kickoffs.
- One-off feature work outside a sprint context.
- Work in upstream Bayaan or `~/claude/quran-core` (the archived RN rewrite). This skill is qariah-v2-specific.

---

## Maintenance note — skill upstreaming check

When editing this skill, ask: **is this change Qariah-specific, or is it generic sprint hygiene?**

- Qariah-specific (keep here): divergence-ledger review, TECH_DEBT bucket criteria tied to QF/Bayaan dynamics, references to `qariah-main` / `DIVERGENCE_LEDGER.md` / `upstream-first-refactor-check`, R2 external-state-write semantics in Step 0.5, the Step 3.5 filed-issue-backlog review (it consumes Qariah's `scripts/triage-digest.mjs` + taxonomy + the triage-loop division of labour).
- Generic (consider porting to `~/.claude/skills/sprint-planning/` or the team's base kickoff skill if one exists): cold-start read pattern (CLAUDE.md + HANDOFF.md), TECH_DEBT bucket A/B/C framework itself, scope-verification gate, worktree-isolation pattern, the active-sprints-manifest + collision-detection framework (Step 0.5 + Step 5 manifest registration), and the *pattern* behind Step 3.5 (consult the issue tracker — not just internal debt — for scope, and don't re-scope what an automated fix-loop already drafted) — most projects with parallel work would benefit from these.

If a change qualifies as generic, port the relevant section back to the base skill and leave a one-line "see also" pointer in the Qariah version. This keeps the fork-discipline principle (multi-tenant first) consistent across our own tooling, not just app code.
