---
name: qariah-triage-loop
description: Local DAILY issue-fix loop for Qariah v2 — the loop wrapper over qariah-triage-remediate. Runs once a day on the owner's machine (registered as a scheduled task), sequenced AFTER the daily diagnostics-watch feedback aggregation. Skips cleanly when offline. Enumerates ALL actionable auto-filed diagnostics issues and turns each into a reviewed DRAFT PR using the same isolated-subagent + two-stage-review + verification posture as /qariah-sprint-run. NEVER merges, NEVER writes external state, NEVER code-fixes PostHog `investigate` issues. Use when the user says "work the whole issue queue", "run the daily fix loop", "drain the open bugs into draft PRs", or runs /qariah-triage-loop (or the scheduled task fires it).
---

# Qariah v2 — Daily Triage-Fix Loop (draft-PRs, never merge)

The automated remediation half of the monitoring pipeline, run as a daily loop:

```
  diagnostics-watch.yml (08:13 UTC, files triaged issues)
        │  … later the same day …
        ▼
  qariah-triage-loop (this skill — local, daily, scheduled task)
   ├─ Step 0  connectivity guard → if offline, log "skipped (offline)" + EXIT clean
   ├─ Step 1  cold-start context (CLAUDE.md hard rules + TECH_DEBT + diagnostics doc)
   ├─ Step 2  enumerate ALL actionable open issues (skip non-actionable, with a reason)
   ├─ Step 3  per issue → isolated worktree subagent drafts the fix (qariah-triage-remediate
   │          Steps 2–5) → a SECOND reviewer subagent adversarially reviews (the /qariah-sprint-run
   │          two-stage gate) → open ONE DRAFT PR per surviving fix
   └─ Step 4  STOP. Report: N drafted / K skipped (+why) / F failed-gate. Never merge.
```

It does NOT reimplement `qariah-triage-remediate` — it **loops** it over the whole
actionable queue with the same review rigor `/qariah-sprint-run` applies per task.
This is the only difference from running the single-issue skill by hand: it fans
out across every actionable issue, each fix gets an independent reviewer pass, and
it is meant to be **unattended on a daily schedule**.

## The autonomy boundary (read first — identical to qariah-triage-remediate)

This loop **drafts and verifies; a human merges.** Restating the load-bearing rails:

- **DRAFT PRs only.** Never `gh pr merge`, never mark ready-to-merge. `claude-code-review.yml`
  auto-reviews each draft; a human merges after the device/OEM check one Pixel 3 can't give
  (hard-rule #5 / #15 — a green tsc + one-device smoke is necessary, not sufficient).
- **Never** force-push, `--no-verify`, `git commit --amend`, or any external-state write
  (R2 / TestFlight / Play). Hard rules #6–#8, #12, #14. Remediation is source-only.
- **Never** code-fix a `posthog` + `investigate` issue (no stack trace — a human/device
  investigation). Comment that it was reviewed + why, then skip.
- **Bounded per run.** Cap at the day's actionable queue; if it is unusually large
  (> 8), process the highest-severity 8 and `log()` how many were left for the next day —
  never silently truncate (no-silent-caps rule).

## Step 0 — Connectivity guard (skip cleanly when offline)

The owner's machine may be offline when the task fires. Do NOT error — skip the day.

```bash
if ! gh auth status >/dev/null 2>&1 || ! git ls-remote https://github.com/omar-zarka/qariah-v2 -h >/dev/null 2>&1; then
  echo "qariah-triage-loop: offline or gh unauthenticated — skipping today."; exit 0
fi
```

(`gh auth status` + a lightweight `git ls-remote` both succeeding = online + authed.
Either failing = skip the day with a clean exit, no PR, no error.)

## Step 1 — Cold-start context

Read `CLAUDE.md` (hard rules + current state), `TECH_DEBT.md`, and
`docs/operations/diagnostics-and-release-health.md`. Confirm the repo is
`~/claude/qariah-v2`, `git status` clean, and `qariah-main` is up to date
(`git fetch && git pull --ff-only origin qariah-main`).

## Step 2 — Enumerate the ACTIONABLE queue (all of it)

```bash
gh issue list -R omar-zarka/qariah-v2 --state open \
  --json number,title,labels,createdAt \
  --jq 'sort_by(.createdAt)'
```

Partition every open issue:

- **Actionable** (→ Step 3): labelled `sentry` or `bug`, has a crash signature / stack /
  reproducible shape, and is NOT already labelled `remediation-drafted`, `investigating`,
  `blocked`, or `wontfix`.
- **Skip — human investigation:** `posthog` + `investigate` (no stack trace). Comment once
  noting it was reviewed and why it's a human call; do NOT code-fix.
- **Skip — non-prod:** Sentry breakdown shows `environment: development` or device is a
  `simulator` (hard-rule #13 corollary). Comment + skip.
- **Skip — already drafted / superseded:** has `remediation-drafted`, or its build is older
  than `qariah-main` and plausibly already fixed (comment the suspected fixing commit).

Order the actionable set by severity (`critical` → `high` → `medium`), oldest-first within
a tier. Cap at 8 per run (log the remainder).

## Step 3 — Per-issue: isolated draft + two-stage review (the /qariah-sprint-run gate)

For EACH actionable issue, in its OWN git worktree (hard-rule #10 — these are independent
fixes on separate branches; isolated worktrees prevent the stash-juggling deadlock):

1. **Implementer subagent** runs `qariah-triage-remediate` Steps 2–6 for that one issue:
   pre-flight cheap-reject → branch `qariah/fix-<slug>` off `qariah-main` → minimal
   root-cause fix (fork discipline: `upstream-first-refactor-check` for non-trivial fixes,
   feature-flags-not-deletions, no hardcoded brand strings, re-check any touched divergence
   survived) → automated gates (`tsc --noEmit` BLOCKING · eslint changed files · branding-
   conformance grep · `./scripts/check-url-leaks.sh`) → Pixel-3 RELEASE smoke
   (`android-archive.sh --apk` arm64-only fast path + `android-device-smoke.sh` with the
   Sentry culprit `--signature`; a debug build is NOT a valid signal). Returns the diff +
   gate table + the device-coverage caveat.
2. **Reviewer subagent** (the second stage — what /qariah-sprint-run adds over a bare
   remediate) adversarially reviews that diff: is the root cause right or is it papering a
   symptom? Is it the *minimal* fix? Any regression risk, divergence drop (Sprint 24 rule
   #4), or hard-rule violation? Returns SHIP / REWORK / REJECT + findings.
   - REWORK → the implementer addresses findings, re-runs gates, one more review pass.
   - REJECT → do NOT open a PR; comment on the issue why it needs a human, label
     `investigating`, move on.
3. On SHIP, open ONE **DRAFT** PR (`gh pr create --draft … --base qariah-main`,
   title `fix: <concise> (refs #<n>)`, `Refs #<n>` not `Closes`). Body MUST carry: root
   cause · the fix · the gate table · the two-stage review verdict · the **⚠️ Device
   verification still needed** checklist naming the actual platform/OEM the bug is on. Then
   label the issue `remediation-drafted` + comment-link the PR (do NOT close it).

Run issues concurrently only with isolated worktrees; a sensible concurrency is 2–4 to bound
local build contention (release APK builds are heavy — don't run many `android-archive.sh` at
once; serialize the device smoke, there is one Pixel 3).

## Step 4 — Stop. Report. Never merge.

Emit a summary: issues drafted (with PR links), issues skipped (with the one-line reason
each), issues that failed the gate/review (left for a human, labelled `investigating`), and
how many actionable issues were deferred past the per-run cap. Do NOT merge anything; do NOT
publish; do NOT write external state. The daily diagnostics-watch + this loop together turn
"raw telemetry" into "reviewed draft PRs waiting on a human device-check + merge."

## Hard nevers (restating the rails)

- Never `gh pr merge` / ready-and-merge. Draft PRs only.
- Never code-fix a `posthog` + `investigate` issue.
- Never force-push, `--no-verify`, `git commit --amend`.
- Never write external state (R2 / TestFlight / Play).
- Never claim "verified" off a debug build or a single-OEM smoke.
- Never error-out on a transient (offline / rate-limit) — skip the day cleanly.

## Scheduling (how this runs daily, locally)

Registered as a Claude **scheduled task** (`docs/operations/automation-inventory.md`),
firing once daily AFTER `diagnostics-watch.yml` (08:13 UTC) so it works the issues that run
just filed. Scheduled tasks fire only while the desktop app is open + online, which IS the
"run locally when connected, else skip the day" behavior the owner asked for; the Step 0
guard handles app-open-but-offline. To pause it: disable the task (`list_scheduled_tasks` →
disable), or delete it. It invokes this skill on `qariah-main`, so it is only effective once
this skill is merged to `qariah-main`.

## When to use
- The scheduled task fires it (primary path).
- The user says "work the whole issue queue", "drain the open bugs into draft PRs",
  "run the daily fix loop".

## When NOT to use
- A single targeted bug → `qariah-triage-remediate` (one issue, no loop overhead).
- Anything needing a merge decision or an external-state write — those stay with the user.
- A `posthog` investigation — surface it; never code-fix blind.
