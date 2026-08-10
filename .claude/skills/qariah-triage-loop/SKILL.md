---
name: qariah-triage-loop
description: Local DAILY issue-fix loop for Qariah v2 — the loop wrapper over qariah-triage-remediate. Runs once a day on the owner's machine (registered as a scheduled task), sequenced AFTER the daily diagnostics-watch feedback aggregation. Skips cleanly when offline. Enumerates the loop-actionable queue (via the canonical taxonomy), turns each into a reviewed DRAFT PR using the same isolated-subagent + two-stage-review + verification posture as /qariah-sprint-run, refreshes the pinned Daily Triage Digest, and surfaces GitHub Actions health (failing workflows + stalled crons) each run. NEVER merges, NEVER writes external state, NEVER code-fixes reviews / native-OOM / release-health / PostHog-investigate issues, NEVER edits/re-runs CI workflows. Use when the user says "work the whole issue queue", "run the daily fix loop", "drain the open bugs into draft PRs", or runs /qariah-triage-loop (or the scheduled task fires it).
---

# Qariah v2 — Daily Triage-Fix Loop (draft-PRs, never merge)

The automated remediation half of the monitoring pipeline, run as a daily loop:

```
  diagnostics-watch.yml (08:13 UTC) — 6 collectors → triaged issues,
    then 3 cross-source passes (incident-correlate / triage-lifecycle / release-health)
    + the digest job upserts the pinned "📊 Daily Triage Digest".
        │  … later the same day …
        ▼
  qariah-triage-loop (this skill — local, daily, scheduled task)
   ├─ Step 0  connectivity guard → if offline, log "skipped (offline)" + EXIT clean
   ├─ Step 1  cold-start context (CLAUDE.md hard rules + TECH_DEBT + diagnostics doc)
   ├─ Step 2  enumerate the LOOP QUEUE via the canonical taxonomy (scripts/triage-digest.mjs
   │          --json → loopQueue) — already de-duped by incident, already excludes
   │          reviews / native-OOM / release-health / investigations / pinned / fixed
   ├─ Step 3  per issue → isolated worktree subagent drafts the fix (qariah-triage-remediate
   │          Steps 2–6) → a SECOND reviewer subagent adversarially reviews → open ONE
   │          DRAFT PR per surviving fix; close provable non-issues as not-planned
   ├─ Step 4  refresh the digest + report: N drafted / K skipped / F failed-gate. Never merge.
   └─ Step 4b CI-health surface: probe every active workflow/cron → report any
              failing gate or stalled cron (surfaced for a human, never fixed).
```

It does NOT reimplement `qariah-triage-remediate` — it **loops** it over the loop
queue with the same review rigor `/qariah-sprint-run` applies per task. The single
difference from running the single-issue skill by hand: it fans out across the whole
**loop-actionable** queue, each fix gets an independent reviewer pass, and it is
meant to be **unattended on a daily schedule**.

## The autonomy boundary (read first — identical to qariah-triage-remediate)

This loop **drafts and verifies; a human merges.** Restating the load-bearing rails:

- **DRAFT PRs only.** Never `gh pr merge`, never mark ready-to-merge. `claude-code-review.yml`
  auto-reviews each draft; a human merges after the device/OEM check one Pixel 3 can't give
  (hard-rule #5 / #15 — a green tsc + one-device smoke is necessary, not sufficient). **The
  sanctioned merge path is a sprint's `qariah-post-sprint` Step 0.6 adoption** — kickoff Step 3.5
  surfaces these `remediation-drafted` drafts, and post-sprint merges the sound ones into the
  sprint branch so the sprint's Tier-2 both-platform boot-gate *is* that device/OEM check. The
  loop only drafts; a sprint lands.
- **Never** force-push, `--no-verify`, `git commit --amend`, or any external-state write
  (R2 / TestFlight / Play). Hard rules #6–#8, #12, #14. Remediation is source-only.
- **Only the loop queue is fixed.** The taxonomy (below) decides what is loop-actionable;
  everything else is surfaced in the digest for a human, never code-fixed blind.
- **Bounded per run.** Cap at the highest-severity **8** of the loop queue; `log()` how many
  were left for the next day — never silently truncate (no-silent-caps rule).

## What is "loop-actionable" — the canonical taxonomy (do NOT hand-categorize)

The old "anything labelled `bug` or `sentry`" filter was wrong in BOTH directions: it
would draft fixes for 1-star store reviews + release-health promote gates (no stack —
wasted drafts), while ignoring the most severe class (native Play crashes, which carry
`crash`/`anr` but not `bug`). **The single source of truth is now
`scripts/lib/triage-taxonomy.mjs` (`classify()`), consumed via `scripts/triage-digest.mjs`.**
Do not re-derive categories by eye — run the generator and take its `loopQueue`.

`classify()` puts every open issue in exactly one bucket; **only `actionable` (and only
when not pinned / not already-fixed) is loop-eligible.** The rest are surfaced, never drafted:

| Bucket | Example | Loop drafts? | Why |
|---|---|---|---|
| 🐛 **actionable** | `[Sentry QARIAHV2-J] diagnostic-js-stall` | **YES** | real stack / reproducible shape |
| 🚨 incident umbrella | `[incident] cold-start-hang` | no | grouping thread, not a fix target |
| 📋 awaiting-merge | `remediation-drafted` | no | draft PR already open |
| 💥 native-crash | `[Play Crash] … OutOfMemoryError` | no | no JS stack → human/device investigation |
| 🔍 investigation | `[PostHog] funnel dropped`, any `investigate` | no | no stack — human call (real vs noise) |
| 📝 feedback | `[TestFlight screenshot] …` | no | screenshot + comment → content/UX judgment |
| ⭐ review | `[Play ★1] won't open` | no | a star review, no stack |
| 🌟 feature-request | `enhancement` / a ★5 feature ask | no | not a defect |
| 📉 release-health | `[Release health] below gate` | no | promote gate (crash-free rate), not a code bug |
| 🗑️ wontfix | ledgered non-bug / dev-sim / v1 phantom | no | not a real bug |

De-dup is baked in: `loopQueue` collapses to **at most one draft per `incident:<key>`**
(the 24-issue `cold-start-hang` umbrella never becomes 24 drafts), and skips an **entire
incident** if any member is pinned-open in `triage-state.md` (under active human work).

## Step 0 — Connectivity guard (skip cleanly when offline)

The owner's machine may be offline when the task fires. Do NOT error — skip the day.

```bash
# `gh api user` is one HTTPS+token round-trip that tests network egress AND auth.
# (Prefer it over `gh auth status`, which can read the keyring non-deterministically
# under redirection and false-negative even when online.)
if ! gh api user -q .login >/dev/null 2>&1; then
  echo "qariah-triage-loop: offline or gh unauthenticated — skipping today."; exit 0
fi
```

## Step 1 — Cold-start context

Read `CLAUDE.md` (hard rules + current state), `TECH_DEBT.md`, and
`docs/operations/diagnostics-and-release-health.md`. Confirm the repo is
`~/claude/qariah-v2`, `git status` clean, and `qariah-main` is up to date
(`git fetch && git pull --ff-only origin qariah-main`).

## Step 1.5 — ROLLOUT WATCH (runs FIRST when a staged rollout is in flight)

```bash
test -f docs/operations/active-rollout.json && node -e 'const r=require("./docs/operations/active-rollout.json"); process.exit(r.active?0:1)' && echo ROLLOUT_ACTIVE
```

If that prints nothing, there is no rollout — **skip this whole step** and go to Step 2.

If it prints `ROLLOUT_ACTIVE`, read the file. It declares the release, the ladder, the
pause gate, the baseline to compare against, and — importantly — which reports are
**expected** rather than regressions. Everything below is **report-only**: the rollout watch
NEVER opens a fix PR and never changes a rollout percentage. It observes and escalates.

**Why this outranks the issue queue:** during a ramp, the queue is a lagging indicator.
A bad rollout shows up in telemetry hours before anyone files an issue, and the worst
failure here (the v1→v2 data migration) never files an issue at all.

1. **Where are we on the ladder?**
   ```bash
   node scripts/asc-phased-release.mjs status
   ```
   Record the iOS phase/day and the Android `userFraction`.

2. **Release health for the rolling build vs the declared baseline.**
   ```bash
   node scripts/release-health.mjs --dry-run --window=14d
   ```
   Compare the rollout's `sentryRelease` against `baseline.sentryRelease` from the JSON —
   NOT against whatever release happens to be noisiest. Apply the JSON's thresholds, and
   ignore any release under `minSessionsToTrust` (an early ramp has a tiny denominator, so
   a single crash can read as a catastrophic percentage — say "too few sessions to judge"
   rather than raising a false alarm).

3. **Did anyone actually USE it?** — the denominator behind every number above.
   ```bash
   node scripts/rollout-engagement.mjs --fraction=<the Android fraction step 1 just printed>
   ```
   Run this BEFORE the signal hunt, because it is what makes step 2 interpretable. On
   2026-08-08 the ramp read "100% crash-free" — off 24 people, 6 of whom ever reached a
   listen, with a 12-user day-cohort that had ZERO playback of any kind. A percentage
   without a denominator, and without knowing whether the app did its job, flatters a bad
   rollout. Read from its output, in order:

   - **verdict + volume.** `ALERT` / `WARN` / `OK`, and actual-vs-expected users
     (`fraction × expectedVolume.estimate`). A gross shortfall means distribution or
     telemetry is broken, not that it was a quiet day. Pass `--fraction` from step 1 —
     omitted, the volume check is skipped rather than guessed.
   - **the funnel**, per-USER reach (never event-count ratios — the #149 artifact class).
     `past_splash` is doing double duty: a cohort that launches and never reaches it IS the
     cold-start hang, showing up as population data instead of one Sentry warning.
   - **the three core-value events IN PARALLEL** — `meaningful_listen` (audio intent),
     `mushaf_page_read` (reading intent), `playback_completed` (strictest). Never average
     them into one "engagement %": they measure different intents at very different base
     rates, and collapsing them hides the thing this check exists to see. A zero on
     `playback_completed` alone is normal and is NOT an alarm — the alert bar is all three
     zero across a cohort.
   - **cohorts, judged per DAY.** The highest-value output, and the two design corrections
     that make it work are load-bearing: cohorts are alerted at the day level because
     splitting by OS version fragmented the 2026-08-05 cluster into 3- and 9-user slices
     that both slipped under the threshold; and each cohort is scored against the OTHER
     cohorts (leave-one-out), because a bad cohort large enough to matter also drags the
     build average down toward itself and would otherwise excuse itself.
   - **the ⚠ NOT INSTRUMENTED markers.** Never report an event as zero without them. On
     1712/1713 the `sign_in_*` and `v1_restore_*` events do not exist in the binary at all
     (they landed after the cut and ride 1715/1716), so their absence is "unobserved", not
     "nobody did it". The script draws this distinction; do not collapse it in the writeup.

   Fold the verdict into the report line. Engagement is interpretation-heavy — a zero-value
   cohort has more than one honest explanation (a device farm and a real fault look alike
   at this sample size) — so **surface it and name the candidates; never open a fix PR off
   an engagement dip, and never let one halt a ramp by itself.**

4. **The primary signal — the silent one.** Query Sentry for the `watch.primary` scopes on
   this release. **A clean crash-free number does NOT clear this.** A user whose favorites
   fail to restore is not a crash, does not move crash-free-sessions, and may never file
   anything. If restore errors are non-zero on the new release and ~zero on the baseline,
   say so loudly even if every other number is green. Cross-check step 3's instrumentation
   markers FIRST — on the current builds this path emits nothing at all, so a zero here is
   evidence of nothing.

5. **Secondary signals** — each `watch.secondary` entry on this release only.

6. **New issue classes.** List Sentry issues whose *first seen* is on the rolling release.
   Anything that did not exist on the baseline is the highest-value finding of the run.

7. **Attribution before alarm.** Apply `attribution` from the JSON: frame lineage decides
   v1 vs v2 (`libflutter.so` / `ryanheise` ⇒ v1, impossible in RN), and drop
   `environment: development` / simulator events. Do not attribute v1 noise to the ramp.
   **A `simulator:false` + `environment:production` event is still not automatically a real
   user** — check `device.model_id` before escalating. On 2026-08-05 the ONLY thing dragging
   iOS 1713 under the gate was `VPHONE300AP` / `iPhone99,7` / kernel `ARM64_VMAPPLE`: a
   virtualized device that appeared once, emitted one fatal, and never returned. It defeats
   both standard filters, and the tell is the model id plus a user with no other events.

8. **Expected-not-regression filter.** Check `expectedNotRegressions` before flagging
   anything or drafting any fix. A report matching one of those entries is a KNOWN
   omission of this release line — note it and move on. Conversely, an entry listed there
   as *fixed* recurring IS a real regression: escalate it.

### The 20% pause gate

If either platform is **at or past `pauseGate.atPercent`**, the run's report must OPEN with
an unmissable notice — before the issue queue, before anything else:

> ⛔ **ROLLOUT AT 20% — OWNER DECISION REQUIRED.** Android holds here by itself. **iOS does
> not**: Apple advances one rung per day, so without `node scripts/asc-phased-release.mjs pause`
> it moves to 50% tomorrow. Pause iOS now or confirm you intend to continue.

### Stop-the-ramp conditions

If any of these hold, lead the report with a recommendation to **halt** (and say plainly
that halting is the owner's call — the loop must not do it):

- crash-free sessions or users below the JSON thresholds on a trustworthy sample size
- a new crash class, first seen on the rolling release, affecting multiple distinct users
- restore/migration errors materially above the baseline
- a Play-vitals ANR or crash rate for this versionCode meaningfully above trend

Halt commands, for the owner to run — never the loop:
`scripts/android-upload-play.sh --track=production --status=halted …` ·
`node scripts/asc-phased-release.mjs pause`

## Step 2 — Enumerate the LOOP QUEUE (the taxonomy decides, not you)

```bash
node scripts/triage-digest.mjs --json --dry-run 2>/dev/null > /tmp/triage-partition.json
```

`.loopQueue` is the loop-actionable set, **already** de-duped by incident and **already**
filtered of reviews / native-OOM / release-health / investigations / feedback / pinned /
already-fixed (per the taxonomy table above). Take it verbatim — do not add issues back
in by hand. Each entry is `{number, title, severity, incident, pinned}`, severity-ordered.

Cap at the highest-severity **8**; `log()` the remainder for tomorrow. (`--dry-run` here
so Step 2 only READS — Step 4 does the real digest upsert after drafting.)

For the record, also note from `.buckets` what is being surfaced-but-not-fixed (native
crashes, investigations, reviews, release-health, feature requests) so the Step 4 report
is honest about everything the day's telemetry produced, not just the drafts.

## Step 3 — Per-issue: isolated draft + two-stage review (the /qariah-sprint-run gate)

For EACH loop-queue issue, in its OWN git worktree (hard-rule #10 — independent fixes on
separate branches; isolated worktrees prevent the stash-juggling deadlock):

1. **Implementer subagent** runs `qariah-triage-remediate` Steps 2–6 for that one issue:
   pre-flight cheap-reject → branch `qariah/fix-<slug>` off `qariah-main` → minimal
   root-cause fix (fork discipline: `upstream-first-refactor-check` for non-trivial fixes,
   feature-flags-not-deletions, no hardcoded brand strings, re-check any touched divergence
   survived — Sprint 24 rule #4) → automated gates (`tsc --noEmit` BLOCKING · eslint changed
   files · branding-conformance grep · `./scripts/check-url-leaks.sh`) → Pixel-3 RELEASE
   smoke (`android-archive.sh --apk` arm64-only + `android-device-smoke.sh` with the Sentry
   culprit `--signature`; a debug build is NOT a valid signal). Returns the diff + gate
   table + the device-coverage caveat.
2. **Reviewer subagent** (the second stage — what /qariah-sprint-run adds over a bare
   remediate) adversarially reviews that diff: is the root cause right or is it papering a
   symptom? Is it the *minimal* fix? Any regression risk, divergence drop, or hard-rule
   violation? Returns SHIP / REWORK / REJECT + findings.
   - REWORK → the implementer addresses findings, re-runs gates, one more review pass.
   - REJECT → do NOT open a PR. Then split on WHY:
     - **Provable non-issue** (Sentry `environment: development` / simulator only, a v1
       Flutter phantom, or already-fixed in a merged build per `triage-state.md`): **close
       it as not-planned** with a one-line reason, and add a bullet to
       `docs/operations/triage-state.md` under "Resolved / duplicate — do not reopen" (or
       "Fixed in build") so the lifecycle pass + the digest stop surfacing it. This is the
       sanctioned "won't-fix the non-issues" path.
       `gh issue close <n> -R omar-zarka/qariah-v2 --reason "not planned" --comment "<why>"`
     - **Genuinely needs a human** (real but not safely auto-fixable): label `investigating`,
       comment why, leave open. Do not close.
3. On SHIP, open ONE **DRAFT** PR (`gh pr create --draft … --base qariah-main`,
   title `fix: <concise> (refs #<n>)`, `Refs #<n>` not `Closes`). Body MUST carry: root
   cause · the fix · the gate table · the two-stage review verdict · the **⚠️ Device
   verification still needed** checklist naming the actual platform/OEM the bug is on. Then
   label the issue `remediation-drafted` + comment-link the PR (do NOT close it).

Run issues concurrently only with isolated worktrees; a sensible concurrency is 2–4 to bound
local build contention (release APK builds are heavy — don't run many `android-archive.sh` at
once). **The device smoke self-serializes:** `android-device-smoke.sh` re-execs under
`scripts/with-device-lock.sh`, so concurrent per-issue smokes queue on the single Pixel instead
of colliding (which otherwise wedges the Maestro instrumentation — `.maestro/README.md` gotcha
#7). Concurrency thus only needs to bound CPU (the APK builds), not the device.

## Step 4 — Refresh the digest. Report. Never merge.

Refresh the pinned summary so it reflects the day's drafts (the issues you labelled
`remediation-drafted` now move to the "awaiting-merge" bucket), and push the headline:

```bash
node scripts/triage-digest.mjs          # upsert the pinned "📊 Daily Triage Digest"
                                        # (+ webhook if DIGEST_WEBHOOK_URL is set)
```

Then emit a summary to the user (and, locally, a one-line `PushNotification` with the
HEADLINE the generator printed + the digest link — on a headless VPS that PushNotification
is replaced by the generator's `DIGEST_WEBHOOK_URL` POST, so this skill stays delivery-
agnostic): issues drafted (PR links), issues closed-as-not-planned (with the reason),
issues left for a human (labelled `investigating`), how many loop-queue issues were deferred
past the cap, AND a one-line tally of the surfaced-not-fixed buckets (native crashes /
investigations / reviews / release-health / feature requests) so the owner sees the whole
picture. Do NOT merge / publish / write external state.

**When a rollout is active (Step 1.5), the ROLLOUT LINE COMES FIRST** — ahead of the draft
list, in both the summary and the push notification. A ramp anomaly buried under six draft
PRs is a missed ramp anomaly. Format:

```
🚦 3.2.0 (1712) — Android 15% · iOS WAITING_FOR_REVIEW · crash-free 100% (n=58 vs baseline 1508 100%/n=679)
   👥 38 users (~24 expected) · 47% got value · 1 cohort LOW VALUE ⚠ · restore: NOT INSTRUMENTED in this build
   new issue classes: none on Android · verdict: HEALTHY — continue
```

The engagement clause is not optional garnish: a crash-free percentage with no denominator
is the number that made a 24-person ramp look like a healthy one. Lead with people, not
percentages.

and when it is not healthy, or at the pause gate, that line becomes the ⛔ notice from
Step 1.5 instead. If the rollout has reached 100% and settled, say so and remind the owner
to flip `active: false` in `docs/operations/active-rollout.json` — otherwise this section
keeps reporting on a finished release and becomes noise the loop learns to ignore.

## Step 4b — CI-health surface (the workflows, not the issue queue)

The loop also watches the pipeline that *feeds* it. A GitHub Actions workflow can
fail — or a cron can silently STOP firing — with nobody noticing, because nothing
files an issue about a dead Action (the exact failure mode Sprint 31's dead
upstream-sync cron and Sprint 37's failing scheduled sync each cost a sprint to
catch). Run the deterministic probe every loop day, independent of the issue queue:

```bash
node scripts/check-ci-health.mjs          # human summary (headline + per-problem detail)
node scripts/check-ci-health.mjs --json   # machine-readable partition, for the report
```

It reads every ACTIVE workflow's latest *meaningful* run (ignoring
`skipped`/`cancelled`, which are event-gating, not health) and classifies it —
`ok` / `failing` / `cron-stalled` (a scheduled cron past its cadence-adaptive
grace) / `idle` (event-gated, e.g. the `@claude` workflow) — separating **gate
failures + stalled crons (ALERT)** from **advisory failures (WARN)**. The advisory
set (`Claude Code Review`, `EAS Update Preview`) can error transiently (a
review-agent usage-limit / oversized diff) without CI being broken, so those are a
WARN, not an ALERT. Disabled workflows (`Promote beta → prod`, `Test`) are listed
as expected, never flagged.

Fold the one-line 🩺 verdict into the Step 4 report. For any **ALERT** — a hard
gate like Branding Conformance failing, or a cron that stopped — name the workflow
+ run URL prominently so the owner sees it the same day.

**Surface, never fix.** A broken workflow is like a native crash or a store review:
it is NOT in the loop queue. Never edit `.github/workflows/*`, re-run a run, or
disable/enable a workflow from the loop — CI repair is a human/sprint action. The
loop only reports it (a lone transient advisory failure is just noted, not escalated).

## Hard nevers (restating the rails)

- Never `gh pr merge` / ready-and-merge. Draft PRs only.
- Never code-fix anything outside the `loopQueue` (reviews / native-OOM / release-health /
  investigations / feedback are surfaced, not drafted).
- Never edit / re-run / enable / disable a GitHub Actions workflow from the loop — CI
  health is surfaced for a human, never fixed by the loop (Step 4b).
- Never force-push, `--no-verify`, `git commit --amend`.
- Never write external state (R2 / TestFlight / Play).
- Never claim "verified" off a debug build or a single-OEM smoke.
- Never error-out on a transient (offline / rate-limit) — skip the day cleanly.
- Closing is allowed ONLY for provable non-issues (dev/sim / v1-phantom / already-fixed),
  as `not planned`, with a `triage-state.md` ledger entry. Ambiguous → `investigating`, leave open.
- **Never advance, pause, halt or otherwise change a rollout percentage** on either store.
  The rollout watch (Step 1.5) is report-only; changing the ramp is an owner action, always,
  including when the stop-the-ramp conditions are met — recommend, never execute.
- **Never open a fix PR out of the rollout watch.** If a ramp anomaly is genuinely
  loop-actionable it will arrive as a filed issue and enter the queue through Step 2 like
  anything else. Do not shortcut telemetry straight into a code change during a ramp.
- **Never treat an `expectedNotRegressions` entry as a regression** — those are known,
  deliberate omissions of the shipping release line.

## Scheduling (how this runs daily, locally)

Registered as a Claude **scheduled task** (`docs/operations/automation-inventory.md`),
firing once daily AFTER `diagnostics-watch.yml` (08:13 UTC) so it works the issues that run
just filed. Scheduled tasks fire only while the desktop app is open + online, which IS the
"run locally when connected, else skip the day" behavior the owner asked for; the Step 0
guard handles app-open-but-offline. To pause it: disable the task (`list_scheduled_tasks` →
disable), or delete it. It invokes this skill on `qariah-main`, so it is only effective once
this skill is merged to `qariah-main`.

**The digest is independent of this loop.** `diagnostics-watch.yml`'s own `digest` job
upserts the pinned summary server-side every day regardless of the laptop, so the owner's
"where does everything stand" view stays current even on days the loop never runs. The loop
just *refreshes* it after drafting. (This is also the seam the VPS migration uses — see
`planning/vps-triage-loop-migration-plan.md`.)

## When to use
- The scheduled task fires it (primary path).
- The user says "work the whole issue queue", "drain the open bugs into draft PRs",
  "run the daily fix loop".

## When NOT to use
- A single targeted bug → `qariah-triage-remediate` (one issue, no loop overhead).
- Anything needing a merge decision or an external-state write — those stay with the user.
- A native crash / PostHog investigation / store review — surface it; never code-fix blind.
