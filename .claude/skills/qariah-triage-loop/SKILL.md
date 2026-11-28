---
name: qariah-triage-loop
description: Local DAILY issue-fix loop for Qariah v2 — the loop wrapper over qariah-triage-remediate. Runs once a day on the owner's machine (registered as a scheduled task), sequenced AFTER the daily diagnostics-watch feedback aggregation. Skips cleanly when offline. Enumerates the loop-actionable queue (via the canonical taxonomy), turns each into a reviewed DRAFT PR using the same isolated-subagent + two-stage-review + verification posture as /qariah-sprint-run, refreshes the pinned Daily Triage Digest, and surfaces GitHub Actions health (failing workflows + stalled crons) each run. NEVER merges, NEVER writes external state, NEVER code-fixes reviews / native-OOM / release-health / PostHog-investigate issues, NEVER edits/re-runs CI workflows. Use when the user says "work the whole issue queue", "run the daily fix loop", "drain the open bugs into draft PRs", or runs /qariah-triage-loop (or the scheduled task fires it).
---

# Qariah v2 — Daily Triage-Fix Loop (draft-PRs, never merge)

> **Standing rules to load first:** read `docs/operations/standing-rules/observability.md`, `docs/operations/standing-rules/verification-testing.md`, `docs/operations/standing-rules/process-agents.md` before you start (CLAUDE.md, "Standing rules", says when each file applies).
>
> **Agent model:** Dispatch a build, archive, upload, device-run, CI-watch or read-back agent with the `qariah-runner` agent type (Sonnet). Use the default model for root-cause work, code review, design and new code (CLAUDE.md, "Always-on rules").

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
   ├─ Step 4b CI-health surface: probe every active workflow/cron → report any
   │          failing gate or stalled cron (surfaced for a human, never fixed).
   └─ Step 4c catalog-audio surface: probe both audio keys for every partial row →
              report any row the app cannot play (surfaced for a human, never fixed).
```

It does NOT reimplement `qariah-triage-remediate` — it **loops** it over the loop
queue with the same review rigor `/qariah-sprint-run` applies per task. The single
difference from running the single-issue skill by hand: it fans out across the whole
**loop-actionable** queue, each fix gets an independent reviewer pass, and it is
meant to be **unattended on a daily schedule**.

## The autonomy boundary (read first — identical to qariah-triage-remediate)

This loop **drafts and verifies; a human merges.** Restating the load-bearing rails:

- **DRAFT PRs only.** Never `gh pr merge`, never mark ready-to-merge. The auto-sprint runs
  `/code-review` on each draft it adopts (`claude-code-review.yml` runs only on the
  `claude-review` label); a human merges after the device/OEM check one Pixel 3 can't give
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
| 📦 awaiting-release | `fixed-in:<build>` (label or ledger row) | no | fix already built; `prod-close.mjs` closes it at production — not open work |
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

## Cloud mode (the routine `qariah-daily-triage`) and the cutover switch

**How to tell.** `CLAUDE_CODE_REMOTE=true` means a Claude Cloud session. The routine
prompt `.claude/routines/qariah-daily-triage.md` starts it, with `bash scripts/run-start.sh
triage [--shadow]` and `bash scripts/cloud/setup-triage-env.sh` first. Setup, keys and hosts:
`docs/operations/cloud-triage.md`.

**What runs in the cloud:**

| Step | In the cloud |
|---|---|
| 0 | Replaced by `setup-triage-env.sh` (it checks `gh api repos/...`; `gh api user` can fail through the proxy). It also probes each key once. Copy every `probe FAIL <service>` line into the report; that service gives no data this run, and the run goes on. |
| 1 | Read the files only. The checkout is a fresh clone of `qariah-main`; do not `git pull`. |
| 1.5 | Yes: `asc-phased-release.mjs status`, `release-health.mjs --dry-run`, `rollout-engagement.mjs`, the primary signal, prod-close. Call `node` directly (no `~/.claude/bin/qariah-run`: the variables are already in the environment). There is no `build/prod-close.ndjson`: run `prod-close.mjs --from-rollout --dry-run`, then without `--dry-run` (it is idempotent). **Never pause iOS** — the cloud key is read-only; report the gate to the owner. **The Android fraction in the cloud** comes from the `Android:` line of `asc-phased-release.mjs status`. The cloud Play key is view-only, so it cannot open the edit that reads the track. The line then says `Android: rollout not readable with this key ...` and, when `docs/operations/active-rollout.json` has `active:false`, the production build and state that the file records. Pass that recorded state to the card (for example `--android='complete, vc1717 (from active-rollout.json)'`). When the file has `active:true`, pass `platforms.android.current` instead (for example `--android='vc2027 20% staged since 2026-09-28 (from active-rollout.json)'`). Do item 9 (stop conditions and the ramp decision) in the cloud too. Never ask for more Play permissions. |
| 2 | Yes, read only: `node scripts/triage-digest.mjs --json --dry-run`. |
| 2.5 | Yes, without a device: the `anomaly` issues with a new reading first, then the Debug ID pivot, correlation, the `### Evidence` comment and the routing label. Write `Repro: not run (cloud session, no device)`. Use `node scripts/gh-issue.mjs view|label|comment` (REST), never `gh issue view/edit`. |
| 3, 3.5 | **No.** Drafts and CI follow-up stay on the Mac. |
| 4 | Yes: `review-reply.mjs list` + `draft`; the card with `node scripts/daily-card.mjs --sections=triage --post-issue='<Daily card or Daily card (shadow)>'`; the clinical block. Do not refresh the digest issue (the Diagnostics Watch digest job and the Mac own it). No PushNotification: the card comment is the notification. |
| 4b | Yes: `node scripts/check-ci-health.mjs` (REST). |
| 4c | Yes: `node scripts/audit-partial-audio-paths.mjs` (read only, public CDN). It needs `new.qariah-storage.xyz` on the network allowlist; without it the script exits 2 and the report says `not checked`. |
| — | Mac-only, never in the cloud: device repro and smoke, `review-reply.mjs post`, `asc-phased-release.mjs pause`, `link-scheduled-tasks.sh --check`, anything under `~/.claude`. |

**GitHub in the cloud.** The GitHub proxy refuses GraphQL, so `gh issue list|view|edit|comment`,
`gh pr list|view` and `gh repo view` fail. The scripts use REST (`scripts/lib/triage-common.mjs`
→ `ghApi`). By hand, use `gh api repos/omar-zarka/qariah-v2/...` only. Do not use
`gh api --paginate`: it follows `repositories/{id}/...` links, which the proxy refuses. Add
`-f per_page=100 -f page=<n>` and read the pages one at a time. The proxy also refuses every
path that does not start with `repos/` (for example `search/issues` or `user`).

**The shallow clone.** The cloud clone has no git history, so the card's RELEASE WATCH cannot
date builds. It then lists only builds in `engagement.buildsToWatch` that are above the
production build of both platforms (`scripts/lib/release-watch.mjs`). If the rollout file
cannot give both production builds, it lists no builds.

**Shadow mode** (the first week): the routine runs `run-start.sh triage --shadow` and adds
`--dry-run` to every command that can write. It posts only to the issue `Daily card (shadow)`.
The marker `.claude/.shadow-run` makes the REST write helpers refuse everything else.

**The cutover switch** — `triageRunsInCloud` in `docs/operations/auto-sprint-policy.json`:
- `false` (now): the local task `qariah-daily-triage-fix-loop` runs every step, as before.
- `true` (cutover, after the shadow week): the local task skips Part A and Steps 1.5, 2.5 and
  4 (and 4b, 4c). It runs Steps 0–2 to read the queue, then only Steps 3 and 3.5, and reports the
  drafts. The cloud routine posts the card to `Daily card`. `scripts/run-health.mjs` reads the
  same switch to know where the triage lines are.

## Owner actions — NEEDS YOU (every run, Mac and cloud)

The owner's next steps of the cloud migration are in `docs/operations/owner-actions.json`.
Every day, the card runs them (`daily-card.mjs` prints a `NEEDS YOU` section as the last
section of the card, since 2026-10-11). A run that prints no card runs `node scripts/owner-actions.mjs` instead (after the
cutover, the Mac task runs `--only=mac`). Copy each `NEEDS YOU` line to the top of the report,
word for word. Put `WAITING`, `NOT CHECKED` and `MAC ONLY` lines under `OWNER-OWED`. A cloud run
cannot read a Mac-only check; it names those items on one `MAC ONLY` line (card:
`Mac only, not checked:`). The Mac task is off on the owner's account since the 2026-10-03
move, so that line means nobody checked them. An item with `closedOn` is finished and reads
nothing. Each check reads live
state, so a step is done only when its check says so. The loop never marks an owner step done
by hand. Its only edit to `owner-actions.json` is the `noFixBuilds` record of Step 1.6.

**The owner queue (since 2026-11-04).** The card's `NEEDS YOU` section also prints one
`Q #<n>` line for each open `decision` or `action` issue with the label `owner-queue`
(`scripts/owner-queue.mjs needs-you`; `scripts/owner-actions.mjs` prints the same lines). A
queue issue whose key equals an `owner-actions.json` item id owns that line. A question or
a finding of this run goes to the queue (`owner-queue.mjs ask`), never to the report as
prose, and this run never asks a question. The Steward (`.claude/routines/qariah-steward.md`)
works the queue every 4 hours.

When Omar replies with one of these phrases, a session (not the loop) does what the
`replies` table in `owner-actions.json` says, in a small PR:

| Reply | Item | The session |
|---|---|---|
| `play fixed` | `play-vitals-permission` | sets `status: "owner-acted"` + `statusDate` |
| `switch triage to cloud` | `shadow-week` | `SHADOW=0` in the routine, `triageRunsInCloud: true`, `cutoverDate` on `phase2-decision` |
| `billing fixed` | `github-billing` | sets `status: "done"` + `statusDate` |
| `merge 502` | `ci-back-to-hosted` | checks the hosted dry run ended `success`, then merges PR #502 |
| `phase 2 yes` / `phase 2 no` | `phase2-decision` | sets `status: "done"`, `statusDate`, `answer` |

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

If that prints nothing, there is no rollout — but first check whether one just FINISHED:
if the JSON has `completedAt` set, `active:false`, and `build/prod-close.ndjson` has no line
for that build, run the **production close pass** (owner decision 2026-09-07 — an issue is
done when its fix is in production, not in a beta):

```bash
~/.claude/bin/qariah-run node scripts/prod-close.mjs --from-rollout --dry-run   # read it
~/.claude/bin/qariah-run node scripts/prod-close.mjs --from-rollout             # then do it
```

In the same pass, tell the app that the new build is out (Sprint 55, owner decision 1A). The
app shows its "update available" card and posts one notice when its build is lower than the
`recommended` number in `catalog/app-update.json` on R2. Set it only at 100%, from the
`productionBuilds` of the rollout file (a number only goes up). It writes live R2, so hard
rule 14 applies: `--write` refuses unless HEAD is `origin/qariah-main`; read
`planning/ACTIVE_SPRINTS.md` for another external-state claim first. Mac only: the cloud has
no R2 key.

```bash
~/.claude/bin/qariah-run node scripts/set-recommended-build.mjs --from-rollout           # dry run: read it
~/.claude/bin/qariah-run node scripts/set-recommended-build.mjs --from-rollout --write   # then do it
```

`prod-close.mjs` closes every open issue whose `fixed-in:<build>` (label or `triage-state.md` line) is ≤
the production build, comments the build/version/date, and resolves the matching Sentry
issues when `SENTRY_WRITE_TOKEN` is present (say so in the report when it is not). Issues
fixed in a newer beta stay open and are listed as waiting.

A lower number is not enough (2026-09-28): the commit of the fixed-in build must also be an
ancestor of the production commit (`scripts/lib/build-lines.mjs`). A fix on another line
(for example a `qariah-main` beta while production ships a hotfix line) is listed as `on another
line` and waits. An issue whose line is not certain is `held`, with the reason. Copy the
counts into the report. A shallow clone (Claude Cloud) holds every issue: say so, and do not
close by hand.

**Then DO NOT skip the rest of this step.** Skip only the ladder-specific parts — items 1
and 2 below, and the pause gate — because there is no ladder to report a position on. Items
**3 (engagement)** and **4 (the primary signal)** are STANDING MEASUREMENTS: they measure
builds and user behaviour, not a ramp, and they run whether or not a rollout is in flight.
Go to item 3 now and run it WITHOUT `--fraction` (there is no live fraction; the script
ignores one anyway when `active:false`, and says so).

> ⛔ **This paragraph exists because of a real failure, 2026-09-04 → 09-07.** `active` was
> flipped false when the 3.2.0/3.2.1 rollout completed — correctly — and this step used to
> say "skip the rest". That silently switched off the **v1→v2 restore measurement**, which
> `watch.primary` calls the single most important signal of the entire migration, and the
> daily digest reported it for three days as "not measured … not zero, unmeasured".
> **A completed rollout is exactly when the restore signal matters most:** the population is
> at its largest and the restore/sign-in instrumentation is finally on every build real
> users run. Rollout state gates LADDER REPORTING. It does not gate measurement. The same
> bug was fixed in `scripts/rollout-engagement.mjs` on the same day — it too exited early on
> `active:false` — so do not reintroduce the gate at either level.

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
   The default window is 30 days. When PostHog answers that the query hit its max execution
   time, the script retries once with half the days. Report the window from the
   `window=` field of the first output line, not "30 days".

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

4. **The primary signal — the silent one.** Read `watch.primary` and query **both** of its
   instruments. **PostHog is the real one**: the `v1_restore_checked` / `_merged` /
   `_skipped` events, gated by the `sign_in_*` funnel, carrying the `candidate_total` /
   `*_added` / `skipped_no_*` counts that make a silent loss visible. The Sentry tag
   `scope:v1-restore-merge` is the NARROWEST instrument — it fires only on a THROWN merge
   error — so querying Sentry alone returns near-nothing and reports it as "measured",
   which is the exact trap `instrumentationGap` warns about. **When no rollout is in flight,
   scope the query to `engagement.buildsToWatch` rather than to a rolling release** — there
   is no ramping build, and the signal is not about one. Note that
   `scripts/rollout-engagement.mjs` does NOT cover these events (its funnel and
   `coreValueEvents` do not name them), so this item is the only place restore gets
   measured — it is not redundant with item 3.

   **A clean crash-free number does NOT clear this.** A user whose favorites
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

9. **Stop conditions and the ramp decision** — only when the JSON has `stopConditions` and
   `rampCheck` at the top level. The Android 3.2.1 (2027) ramp completed on 2026-10-19, and its
   A/B (`nonblocking_splash_v2`) ended on 2026-10-30 with treatment at 100%. Its stop
   conditions, ramp check and A/B settings are history: `previousRollout_3_2_1_vc2027` in the
   JSON. The card has no A/B section and no `--ab` option any more (owner, 2026-10-30). For a
   new staged rollout, write its stop conditions and ramp check into the JSON first. Never
   change the rollout.

### The pause gate

**Read the threshold from `pauseGate.atPercent` in the JSON — never from this file.** This
section used to hardcode "20%" in its heading and its notice text, and that number went stale
the moment the gate moved to 50%: a skill that confidently states a threshold the source of
truth disagrees with is worse than one that states none. The same applies to any build number,
ladder rung or date — they live in the JSON, and only there.

If either platform is **at or past `pauseGate.atPercent`**, the run's report must OPEN with an
unmissable notice — before the issue queue, before anything else. Also read `pauseGate.status`
and the newest `ownerDecision*` block first: a gate the owner has already ruled on is a
**deliberate hold**, and must be reported as such rather than as an unanswered question.

> ⛔ **ROLLOUT AT `<atPercent>`% — OWNER DECISION REQUIRED.** Android holds here by itself.
> **iOS does not**: Apple advances one rung per day, so without
> `node scripts/asc-phased-release.mjs pause` it moves to the next rung tomorrow. Pause iOS now
> or confirm you intend to continue.

Two traps this gate has actually fallen into, both worth checking every run:

- **A fresh version resets the ladder.** Shipping a new App Store version ends the previous
  version's phased release and starts a new one at day 1. "iOS is at 1%" can therefore mean a
  *new build's* reach while an older build still sits at 50% — not a rollback. Report both.
- **`pauseGate.atPercent` is a percentage; Apple's ladder is day-indexed.** Convert via the
  `platforms.ios.ladder` array (day N = ladder[N-1]) rather than assuming, and remember there
  is no rung between 20% and 50% — overshooting the gate by one day doubles the exposure.

### AUTO-PAUSE iOS AT THE OWNER'S CURRENT GATE — the one ramp action the loop MAY take

**Owner instruction, 2026-08-15.** This is a deliberate, narrow exception to the
"never change a rollout percentage" hard-never below. Read both together.

**Read the gate from `docs/operations/active-rollout.json` → `pauseGate.atPercent`. Pause at
THAT rung, not at a number hardcoded here.** The gate moves; this file must not pretend
otherwise. As of 2026-08-26 it is **20 percent (day 5)**, lowered from 50 because the owner
ramped Android to 75 and asked for iOS near 25 — and 20 is the nearest rung UNDER that. If
the file is missing or the field is absent, fall back to day ≥ 6 (≈50%).

**When iOS phased release reports `ACTIVE` at or past the gate rung, run the pause yourself,
immediately, before writing the report:**

```bash
node scripts/asc-phased-release.mjs pause
```

Then re-read `status` and confirm it prints `PAUSED`. Report both the action and the
verification. If the pause fails, say so loudly and tell the owner to run it by hand —
do not retry in a loop and do not quietly omit it.

**Why this one action, when the rule says never:** pause is the only ramp command that is
purely *de-escalatory*. It cannot increase anyone's exposure — it freezes the fraction where
it already is, and `resume` undoes it. The hard-never exists to stop the loop from changing
how many users are exposed; here, *not acting* is what changes exposure, because Apple's
ladder advances on its own overnight. Day 7 is 100%, which is the irreversible rung and has
no rung between it and 50%. Pausing preserves the exposure the owner already chose; letting
it ride replaces that choice with a timer.

**This exception does NOT extend to:**

- `resume`, `complete`, or `halt` on iOS — all still owner-only, always.
- Android's `userFraction`, at any value, in either direction. Play holds by itself, so
  there is no runaway to prevent and therefore no justification.
- Pausing *below* the gate because the numbers look bad. That is a stop-the-ramp
  recommendation (see below), not this. Recommend a halt; do not pre-empt it with a pause.

**Why the gate moved to 20 percent (2026-08-26).** Day 6 is 50 percent and there is no rung
between 20 and 50, so a gate set at 50 cannot hold a 20 percent target — by the time it
fires, exposure has already doubled past what the owner chose. A gate must sit AT the rung
being held, never one past it.

**Where the script lives (corrected 2026-08-18).** `scripts/asc-phased-release.mjs` now lives
on `qariah-main`, so run it from the repo root — no `cd`, no worktree, no `git show` fallback:

```bash
cd ~/claude/qariah-v2 && set -a && source .env.local && set +a
node scripts/asc-phased-release.mjs pause && node scripts/asc-phased-release.mjs status
```

It previously existed only on the release-line branches, so a bare invocation from the repo
root failed with `MODULE_NOT_FOUND` — which is part of why the intended 20% hold was missed on
2026-08-14. If it is ever missing again, that is a REGRESSION: say the lever is unavailable and
escalate loudly. Never treat a missing script as "nothing to do", and never silently fall back
to older behaviour (TECH_DEBT #190).

### Stop-the-ramp conditions

If any of these hold, lead the report with a recommendation to **halt** (and say plainly
that halting is the owner's call — the loop must not do it):

- crash-free sessions or users below the JSON thresholds on a trustworthy sample size
- a new crash class, first seen on the rolling release, affecting multiple distinct users
- restore/migration errors materially above the baseline
- a Play-vitals ANR or crash rate for this versionCode meaningfully above trend

Halt actions, for the owner to take — never the loop:
Android: Play Console → Release → Production → Halt rollout (no script can halt a live
release; `android-upload-play.sh` only uploads a new build) ·
iOS: `node scripts/asc-phased-release.mjs pause`

## Step 1.6 — Record what each shipped build fixes (Mac loop only; never ask Omar)

`owner-actions.mjs` prints `WAITING · Build <N> has no fix record yet` for a shipped build
that no issue claims. This is the loop's job, not Omar's. On 2026-09-27 the loop asked Omar
about build 1726, and he could not answer it — the answer was in git. The cloud routine
skips this step (its clone is shallow); the Mac loop does it:

1. Find the build's commit: the `sha` recorded for it in `docs/operations/active-rollout.json`
   (search the file for the build number), or `build/*.ndjson`. If neither names it, derive it
   from `node scripts/generate-version.js` math on the branch that shipped it.
2. List the commits since the previous shipped build on the same branch, and read their
   `Refs|Fixes|Closes #n` lines (`git log --format=%B <prev>..<sha>`).
3. If they name issues: `node scripts/stamp-fixed-in.mjs --build=<N> --issues=<a>,<b>`,
   check the dry run, then run it again with `--apply`.
4. If they name none: add `"<N>"` to `noFixBuilds` and a one-line reason to `noFixNotes` on
   the `unclaimed-builds` item in `docs/operations/owner-actions.json`, in the loop's ledger PR
   (`ops/triage-ledger-*`, which the auto-sprint adopts).
5. Only if the commit cannot be found at all: put one plain line under `OWNER-OWED` that
   names the build and says what is missing. Do not ask Omar to supply issue numbers.

## Step 2 — Enumerate the LOOP QUEUE (the taxonomy decides, not you)

```bash
node scripts/triage-digest.mjs --json --dry-run 2>/dev/null > "$TMPDIR/triage-partition.json"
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

## Step 2.5 — INVESTIGATE the human lanes (read-only; the promotion edge)

The taxonomy keeps `feedback` (TestFlight, store reviews, hand-filed, email) and
`investigation` (PostHog, `investigate`) OUT of the loop queue because a report is a claim,
not evidence. This step is how a claim becomes evidence. It **opens no branch and no PR**;
its only outputs are comments and labels. Cap: **4 issues per run**, newest first, skipping
any issue that already carries `loop-actionable`, `needs-decision`, `investigate`,
`remediation-drafted`, or a `### Evidence` comment less than 7 days old.

**An `anomaly` issue with a new reading today goes first, before the cap** (since
2026-11-04). `scripts/signals/anomaly.mjs` files it from the signals snapshot with no model,
one open issue per signal (a daily series that left its own baseline, a WORSE freeze
verdict, a Play ANR rise, a production build that loses users at loading), and comments on
it when the signal stays fired. Investigate the signal: read the hint in the issue (an
ingestion gap looks like a product drop: 2026-10-28), then the card, the newest build and
Sentry. End with a `### Evidence` comment and an `incident:<key>` label (a real change,
with the build it started on), or a close as `not planned` with the cause in one sentence.
`docs/operations/feedback-graph.md`, "Anomaly detection".

**One issue for each incident (since 2026-11-28).** When an issue belongs to an incident that
has a main issue (`[incident] <key>`), post the `### Evidence` comment on the main issue. Then
post `Folded into #<main>: <one sentence>` on the copy and close the copy as `not planned`.
Keep a copy open when it has `fixed-in:*`, `remediation-drafted` or an open linked PR. The
lanes fold new signals into the main issue themselves (`scripts/lib/incident-fold.mjs`).

For each candidate (from `.buckets.feedback` + `.buckets.investigation` in the Step 2 JSON):

1. **Pivot on the Debug ID** when the body carries one (`Debug ID: <uuid>` — the app prints
   it in every Help & Support mail and the TestFlight lane often quotes it):
   ```bash
   ~/.claude/bin/qariah-run node scripts/debug-id-lookup.mjs <uuid> --around=<when the reporter said> --reported-build=<build they typed>
   ```
   It prints the Sentry issues and PostHog fault events for that device plus an Evidence
   skeleton. A `BUILD MISMATCH` line means the reporter is on an old build — comment the
   "please update to <build> and retry" reply draft and stop for this issue.
2. **Correlate.** Does the report match an open Sentry issue or an `incident:<key>` family
   (audio stops → `bg-audio-kill` / `oem-activity-kill`; won't open → `cold-start-hang`)?
   `incident-correlate` may already have labelled it — read the label.
3. **Reproduce when a device can.** Under `scripts/with-device-lock.sh`, on the Pixel 3
   RELEASE build (hard-rule #15) or the emulator: follow the reporter's steps once. Record
   device · build · steps · observed · expected · a screencap path under
   `planning/boot-gate-evidence/`. An OEM-specific report the Pixel cannot show is written
   as `Repro: none on Pixel 3 (OEM-specific: <model>)` — the Sentry pointer must carry it.
4. **Write the `### Evidence` block as a comment** (shape in `scripts/lib/evidence-block.mjs`
   header) and validate it:
   ```bash
   node scripts/gh-issue.mjs view <n> | node scripts/lib/evidence-block.mjs
   ```
   (`gh-issue.mjs` uses REST, so the same line works on the Mac and in the cloud. Post the
   block with `node scripts/gh-issue.mjs comment <n> --body-file=<file>`.)
5. **Route by the result:**
   - **valid** → `node scripts/gh-issue.mjs label <n> loop-actionable`. It enters the queue on the
     next Step 2 read (this run if you re-read; otherwise tomorrow). The remediate step
     re-validates the block before it drafts — the label alone is never enough.
   - **the fix needs a design / copy / product call** (a UX complaint, a wording change, a
     content judgment like #110/#115) → label `needs-decision` + a ONE-LINE question
     for the owner as a comment. The daily card lists it under `HELD`. Never draft.
   - **no evidence and no repro** → label `investigate` + the matching micro-questions
     from `planning/bug-report-form.md` §C as a comment (the reporter, or the owner relaying
     to the reporter, answers on the issue). Never close.
   - **provable non-issue** (v1 Flutter, simulator, already fixed in a merged build) → the
     existing not-planned path with a `triage-state.md` line.

> **The label is `investigate`, not `investigating`.** That is the name that exists in
> the repo; adding `investigating` fails (`gh-issue.mjs label` exits 1 with a 422) and the
> edit is silently lost unless you read the exit line. This file said
> `investigating` in five places until 2026-09-09.

Never add `bug`, `crash`, or `sentry` to a human-lane issue — those are fix orders and the
block is the only sanctioned one.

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
     - **Genuinely needs a human** (real but not safely auto-fixable): label `investigate`,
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

## Step 3.5 — CI FOLLOW-UP on the loop's own drafts (push a fix, never re-run by hand)

The daily auto-sprint adopts only drafts whose checks are green, so a red check parks a fix
indefinitely. Owner decision 2026-09-07: the loop may fix its own PRs.

Select the same drafts that post-sprint Step 0.6 adopts: the `remediation-drafted` label
OR a branch that matches `adopt.branchPatterns`. The label sits on the issue, not always on
the PR, so the label alone misses drafts.

```bash
gh pr list -R omar-zarka/qariah-v2 --state open --draft \
  --json number,headRefName,labels,statusCheckRollup,mergeable \
  -q '.[] | select((.labels|map(.name)|index("remediation-drafted")) or (.headRefName|test("^qariah/(fix|triage)-")) or (.headRefName|test("^ops/triage-ledger-"))) | select(.headRefName as $b | (($b|test("^ops/")) and ($b|test("^ops/triage-ledger-")|not)) or ($b|test("^qariah/repro-")) | not)'
```

For an `ops/triage-ledger-*` branch, also check the guard in `adopt.ledgerOnlyPaths`: it
must touch `docs/operations/triage-state.md` and nothing else, or post-sprint does not adopt
it, so do not push to it.

First run `node scripts/check-ci-health.mjs --json`. If a required gate is `gate-disabled`,
a missing run of that gate on a draft is **infrastructure**, not the draft's problem: do not
push to the drafts for it, and report it under `CI`.

For each draft with a `FAILURE`/`ERROR` check, `mergeable: CONFLICTING`, or **no check run
for a required gate** (`adopt.requiredWorkflows` in `docs/operations/auto-sprint-policy.json`;
`node scripts/local-pr-checks.mjs --pr=<n>` names it) (cap 4 per run):
1. For a failed check, read `gh run view <run-id> --log-failed` (the run id is in
   `statusCheckRollup[].detailsUrl`). A gate that never ran has no run: classify it from the
   `local-pr-checks.mjs` output and skip the log. Classify: **our code** (lint, tsc, a Jest assertion, branding grep, URL-leak) · **stale
   base** (conflict with `qariah-main`) · **infrastructure** (org billing "job was not
   started", runner outage — the S26 class) · **gate never ran** (the draft's last push came
   before the gate existed, for example a draft from before 2026-10-04).
2. **our code** → check out the PR's own worktree, fix, run the same gate locally, commit,
   `git push` (a NEW commit — never amend). The push re-triggers the workflow; that is the
   only sanctioned way to get a new run. **stale base** → `git merge origin/qariah-main`
   in the PR worktree, resolve, push. **gate never ran** → the same `git merge
   origin/qariah-main` and push; the new push starts the gate. If the merge says "Already
   up to date", push an empty commit instead (`git commit --allow-empty -m "ci: start the
   required gates"`), because a push with no new commit starts nothing. **infrastructure** → do
   nothing; report it under `CI`.
3. Comment on the PR what changed. If the second attempt is still red, label `blocked`,
   comment, and leave it for the owner — do not loop.

Never edit `.github/workflows/*`, never `gh run rerun` a scheduled workflow, never touch a PR
outside the selection above (a sprint PR or a human's PR is not yours).

## Step 4 — Refresh the digest. Report. Never merge.

Refresh the pinned summary so it reflects the day's drafts (the issues you labelled
`remediation-drafted` now move to the "awaiting-merge" bucket), and push the headline:

```bash
node scripts/triage-digest.mjs          # upsert the pinned "📊 Daily Triage Digest"
                                        # (+ webhook if DIGEST_WEBHOOK_URL is set)
```

**Draft store-review replies (owner decision 2026-09-07 — replying drives engagement).**
For each open `user-review` issue without a `reply-draft` label:

```bash
node scripts/review-reply.mjs list --json          # who still needs a draft (id, platform, rating, text)
```

Write ONE reply per review — plain, warm, specific to what they wrote, in the review's
language, no dates promised, no links, under 350 characters for Play (Google's limit) and
under 1000 for the App Store. Thank praise; for a complaint name the concrete thing being
done (or ask for the build number + device via the bug-report form fields). Then:

```bash
node scripts/review-reply.mjs draft --issue=<n> --text-file=<file>   # posts a `reply-draft` comment + label
```

**Never `post`.** Posting needs the owner's numbers from the card (`REPLY DRAFTS` section) —
`node scripts/review-reply.mjs post --issue=<n>` runs only in a session where the owner
said which ones. The owner may edit the draft comment first; `post` reads the latest
`reply-draft` comment.

Then emit a summary to the user (and, locally, a one-line `PushNotification` with the
HEADLINE the generator printed + the digest link — on a headless VPS that PushNotification
is replaced by the generator's `DIGEST_WEBHOOK_URL` POST, so this skill stays delivery-
agnostic): issues drafted (PR links), issues closed-as-not-planned (with the reason),
issues left for a human (labelled `investigate`), how many loop-queue issues were deferred
past the cap, AND a one-line tally of the surfaced-not-fixed buckets (native crashes /
investigations / reviews / release-health / feature requests) so the owner sees the whole
picture. Do NOT merge / publish / write external state.

**When a rollout is active (Step 1.5), THE CARD IS THE REPORT, and it comes FIRST** — ahead
of the draft list, in both the summary and the push notification. A ramp anomaly buried under
six draft PRs is a missed ramp anomaly.

**Generate it. Do not hand-write it.** The one-screen card is produced by a script, and the
whole point is that it cannot drift from the data:

```bash
node scripts/daily-card.mjs \
  --ios='<phase from asc-phased-release status>' \
  --android='<userFraction from the same>'
```

Paste its output verbatim as the first thing in the report. It renders the since-launch
population, the per-user journey (opened → past loading → logged in → started →
really used; installs on their own line), and any real failure lines, with lab/simulator traffic already excluded.

> ⚠️ **This step is the one that has actually failed, twice, in the same way.** The card was
> written on 2026-08-15 and this section was not updated to call it, so for days the loop kept
> emitting the older prose format while the owner believed the new one was in use — and it
> surfaced only because the owner asked, twice. The lesson is not "remember the card": it is
> that **a report format lives in a script, and this file's job is to invoke it.** If you find
> yourself hand-composing the headline, stop — you are reintroducing the bug.

**If a script this skill names is missing, FAIL LOUDLY — never fall back.** A silent
degradation to superseded behaviour is worse than a crash, because a report that looks fine
is never investigated (TECH_DEBT #190, and the identical #187 for `asc-phased-release.mjs`).
Check before reporting:

```bash
for s in daily-card.mjs asc-phased-release.mjs release-health.mjs \
         rollout-engagement.mjs play-vitals.mjs triage-digest.mjs; do
  [ -f "scripts/$s" ] || echo "MISSING SCRIPT: scripts/$s — REPORT THIS, do not work around it"
done
```

A missing script is a REGRESSION to report at the top of the run, not a workaround to
improvise from a branch or a worktree.

**Also verify the scheduled-task files have not drifted out of version control** (on the
Mac only, in both modes; the scheduled task runs it in its "End of the run" section):

```bash
bash scripts/link-scheduled-tasks.sh --check   # exits 1 if a live task file differs from the task tree's commit
```

Copy its last line (`tasks-check: ok ...` or `tasks-check: DRIFT in <tasks> ...`) into the
report: under `OWNER-OWED` with the clinical block, else after the draft list. Do not repair
it in the run. Since 2026-11-15, `run-start.sh` moves the task tree to `origin/qariah-main`
and syncs the live files at the start of each Mac run (`tasks=` in the `run-health` line), so
a drift here means that sync failed, and the next run tries again.

The scheduled task carries its OWN copy of the report format. When that copy lived outside git
it silently won over the corrected skill for a full day (2026-08-18). The repo copy under
`.claude/scheduled-tasks/` (in the detached tasks worktree pinned to `origin/qariah-main`) is
the source of truth and the live file is a **real file copy** of it — not a symlink, because
the desktop app cannot read a routine through a link (changed 2026-09-06). A copy CAN drift,
and this check is what catches that. The `tasks-check:` line is the report of it.

Beneath the card, emit the CLINICAL BLOCK below. **No prose. No narrative paragraphs. No
restating a number in a sentence after you have already put it in a field.** Every line is
`label  value`. Completeness is not traded away for brevity — every section appears every day,
and a section with nothing in it prints an explicit zero or `none`, never nothing at all.

```
ROLLOUT
  builds         <iOS release (build)> · <Android release (build)>
  ladder         iOS day <n>/7 ≈<pct>% <STATE> · Android <pct>% (holds by itself)
  action due     <none | the exact command, and the date it is due>
  crash-free     <build> <sess%>/<user%> n=<n> · … (one per live build)
  baseline       <baseline release> <sess%> n=<n>
  new classes    <none | ISSUE-ID level count/users first-seen>
  verdict        HEALTHY | WATCH | HALT

PRIMARY SIGNAL — v1→v2 restore   (silent-failure class; a clean crash rate does NOT clear it)
  checked        <n> (<organic|lab> split) · not-found <n> · already-done <n> · candidate <n>
  merged         <n> organic, all-time        ← the outstanding milestone
  sign-in        <platform/build> <started> → <succeeded> (<pct>%) · abandoned <n>

SECONDARY
  <signal>       <value>                       (one line each, from watch.secondary)

QUEUE
  loop-queue     <n> actionable · <n> drafted · <n> closed not-planned · <n> to human · <n> deferred
  drafts         <PR links, or "none">
  skip reason    <why the queue was empty/capped — one clause>
  surfaced       native <n> · investigations <n> · reviews <n> · feedback <n> · release-health <n> · awaiting-merge <n>
  digest         <url>

CI
  <status>       <n> gate-fail · <n> gate-disabled · <n> gate-silent · <n> cron-stalled · <n> ok
  <detail line per failure: workflow — cause — run url>

OWNER-OWED
  1. <action> — <deadline or trigger>
  <each WAITING / NOT CHECKED line from the owner actions, word for word>
```

Rules for the block:

- **A field with no data prints `0` or `none`**, never an omitted line. A missing line reads as
  "not checked" and is indistinguishable from "checked, nothing found".
- **Never report a percentage without its denominator.** `crash-free 100%` off n=3 is noise;
  `100% n=259` is a measurement.
- **Never report an uninstrumented signal as zero.** Print `not instrumented` — the distinction
  is the whole point of the Step 1.5 markers.
- **Attribution before alarm** — lab/simulator/virtualized traffic and v1 frame lineage are
  excluded BEFORE a number reaches the block, not explained away in a footnote after it.
- Anything that does not fit a field — a judgement call, a caveat that changes how a number
  should be read — goes in **at most two sentences** under `OWNER-OWED`, not woven through
  the block.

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
WARN, not an ALERT. A required gate (`adopt.requiredWorkflows`: `Lint & Typecheck`, `Test`; the branding
check is a step of Lint) gets its own query of push runs on each release line. The trunk
gate (`adopt.trunkWorkflow`: `Main check`) runs both on the `qariah-main` head once
a day. It is an ALERT when a gate is disabled or not found (`gate-disabled`), when
Main check has no completed run on `qariah-main` or its newest run is more than 36 h
older than the newest `qariah-main` commit (`gate-silent`), or when the newest Main check
run, or the newest push run of a gate on a release line in use, failed. A gate whose runs could not be read is "not checked", and the headline then never
says healthy. Other disabled workflows are listed, not flagged.

Fold the one-line 🩺 verdict into the Step 4 report. For any **ALERT** — a hard
gate like Main check failing, or a cron that stopped — name the workflow
+ run URL prominently so the owner sees it the same day.

**Surface, never fix.** A broken workflow is like a native crash or a store review:
it is NOT in the loop queue. Never edit `.github/workflows/*`, re-run a run, or
disable/enable a workflow from the loop — CI repair is a human/sprint action. The
loop only reports it (a lone transient advisory failure is just noted, not escalated).

## Step 4c — catalog-audio surface (the bytes the app plays)

An ops-console upload can land at a key the app does not read. The catalog row
appears, the reciter appears, and the surah plays no sound. Nothing files an
issue about it, because no crash and no log line happens. The owner or the ops
team finds it, and that took two reports in two days:

- 2026-09-23 — PR #469 published two partial uploads at the unsuffixed key.
- 2026-09-24 — Sabaha Salik 2 (1-48) and Samia Mubarak 2 (1-16) needed an R2
  copy after the owner reported that Baqarah played no sound.

Run the deterministic probe every loop day:

```bash
node scripts/audit-partial-audio-paths.mjs          # human summary
node scripts/audit-partial-audio-paths.mjs --json   # machine-readable, for the report
```

It probes both keys for every partial row in the live catalog and puts each row
in one bucket:

| Bucket | Meaning | Report as |
|---|---|---|
| `neither` | The file is missing at both keys. | **ALERT** — name each row |
| `suffixedOnly` | A net-new ops-console upload the app cannot read. | **ALERT** — name each row |
| `unknown` | A probe got no clear answer after the retries (429, 5xx, a network error, or another status that does not show whether the file exists). | report `🔊 catalog audio: incomplete (N unknown)`. Never report it as clean, and never as broken |
| `bothExist` / `unsuffixedOnly` | The app plays it. | the count only |
| `notOffered` | A stray catalog row: its surah is not in `surah_list`, so the app never asks for it. Not probed. | one line naming each row, never an alert |

The script exits 1 when one row or more is broken (`neither`). It exits 3 when no
row is broken but one row or more is `unknown`: the audit is **incomplete**, so
it does not show that the catalog is clean (TECH_DEBT #224). Re-run the audit to
resolve an `unknown` row; the JSON has `complete: false` and the last HTTP status
of each probe. A `notOffered` row does not change the exit code: it needs a
catalog fix in the ops console, not an R2 copy.

The script exits 2 when it cannot read the catalog. Report
`🔊 catalog audio: not checked (<the error line>)`. Never report that as clean.
In the cloud, the usual cause is that `new.qariah-storage.xyz` is not on the
environment's network allowlist (`docs/operations/cloud-triage.md` §1).

Fold a one-line 🔊 verdict into the Step 4 report. Name the reciter, the rewaya
and the surah for each ALERT row.

**Surface, never fix.** The repair is an R2 copy, which is an external-state
write. Hard rule #6-#8 forbid it here. Report the rows and let the owner run the
copy.

**A limit to state.** The audit covers partial rows only (`is_full === false`
with a `range`). A full-surah upload at a wrong key is not covered.

## Hard nevers (restating the rails)

- Never `gh pr merge` / ready-and-merge. Draft PRs only. (The **daily auto-sprint** —
  `qariah-daily-auto-sprint` → `qariah-sprint-run` policy mode — is the one thing that
  merges, from post-sprint Step 16, after the Tier-2 gate. This loop never does.)
- Never code-fix anything outside the `loopQueue`. Human-lane issues (reviews / feedback /
  investigations) enter the queue ONLY via Step 2.5's validated `### Evidence` block +
  `loop-actionable`; native-OOM / release-health stay surfaced, never drafted.
- Never edit / enable / disable a GitHub Actions workflow, and never `gh run rerun` a
  scheduled workflow. The loop MAY push a new commit to its OWN `remediation-drafted` draft
  to fix a red check (Step 3.5) — the push is what re-triggers CI. CI health of the
  workflows themselves is surfaced for a human (Step 4b).
- Never run an R2 copy or any other repair for a Step 4c catalog-audio row. Report it.
- Never `post` a store-review reply. Draft (Step 4) yes; posting waits for the owner's
  numbers from the card.
- Never close an issue because a beta carries its fix. Closing on fix happens at
  production (`prod-close.mjs`, Step 1.5) or through the lifecycle pass; the loop's only
  direct closes are provable non-issues.
- Never force-push, `--no-verify`, `git commit --amend`.
- Never write external state (R2 / TestFlight / Play).
- Never claim "verified" off a debug build or a single-OEM smoke.
- Never error-out on a transient (offline / rate-limit) — skip the day cleanly.
- Closing is allowed ONLY for provable non-issues (dev/sim / v1-phantom / already-fixed),
  as `not planned`, with a `triage-state.md` ledger entry. Ambiguous → `investigate`, leave open.
- **Never advance, halt or otherwise change a rollout percentage** on either store.
  The rollout watch (Step 1.5) is report-only; changing the ramp is an owner action, always,
  including when the stop-the-ramp conditions are met — recommend, never execute.
  **ONE EXCEPTION, per rollout, when `active-rollout.json` → `pauseGate` grants it: pausing
  iOS at or past `pauseGate.atPercent`** — see "AUTO-PAUSE iOS" in Step 1.5. Pause only, iOS
  only, at the gate or beyond only. It is allowed precisely because it cannot raise anyone's
  exposure and because Apple's ladder would otherwise advance unattended to the irreversible
  100%. **Currently RETIRED** (`pauseGate.status`, 2026-09-04 — the 3.2.x rollout completed);
  a new version starts a new ladder and needs a fresh grant in the JSON. `resume` /
  `complete` / `halt`, and Android's `userFraction` in either direction, remain owner-only
  with no exception.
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
