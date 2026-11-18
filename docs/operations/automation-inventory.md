# Automation inventory — Qariah v2

Single source of truth for every scheduled job / GitHub Action / Claude
scheduled-task in the Qariah toolchain, with its trigger, required secrets,
current status, and disposition (**keep / fix / monitor / close**). Audited
Sprint 31 (S31.C2, 2026-06-05); user-voice lanes (Play/App-Store reviews +
TestFlight feedback) added to `diagnostics-watch.yml` 2026-06-10. Update this when an automation is added,
retired, or changes status — it exists so automation status is never ambiguous
(the dead `qariah-upstream-sync` "cron" went unnoticed for months otherwise).

---

## GitHub Actions (`.github/workflows/`)

**Billing/firing state (2026-09-27):** GitHub Actions stopped on 2026-09-14 22:10 UTC
because a payment failed ("recent account payments have failed or your spending limit
needs to be increased"). From 2026-09-23 the workflows ran on the owner's Mac as the
self-hosted runner `qariah-mac` (PR #467). **They run on GitHub-hosted `ubuntu-latest`
runners again** once the payment works. Set the Actions spending limit above $0 (GitHub →
Settings → Billing and plans), so an overage slows the bill instead of stopping CI. A
uniform "The job was not started because recent account payments have failed" on every
check is billing, not code (CLAUDE.md Sprint 26 learning #1).

### Runners

| Runner | Used by | Status |
|---|---|---|
| GitHub-hosted `ubuntu-latest` | every workflow in the table below | ✅ **current** |
| Self-hosted `qariah-mac` (the owner's Mac, `~/actions-runner`, launchd agent `actions.runner.omar-zarka-qariah-v2.qariah-mac`) | none since this change | 🗑️ **retired** — remove it (steps below) |

**Remove the self-hosted runner** (after the first green hosted run of Diagnostics Watch):

```bash
cd ~/actions-runner
./svc.sh stop        # stop the launchd agent
./svc.sh uninstall   # remove ~/Library/LaunchAgents/actions.runner.omar-zarka-qariah-v2.qariah-mac.plist
./config.sh remove --token "$(gh api -X POST repos/omar-zarka/qariah-v2/actions/runners/remove-token --jq .token)"
```

Then open GitHub → the repository → Settings → Actions → Runners and check that
`qariah-mac` is gone (if it is still there, select it → Remove). After that you can delete
`~/actions-runner`.

| Workflow | Trigger | Does | Secrets | Status | Disposition |
|---|---|---|---|---|---|
| `diagnostics-watch.yml` | cron `13 8 * * *` (**once daily** ~08:13 UTC; was twice-daily, changed S37.2) + dispatch | **6 FILE-ONLY lanes → GitHub issues**, deduped + capped: `sentry` · `posthog` · `play-vitals` (ANR/crash) · `play-reviews` · `appstore-reviews` · `testflight-feedback`; **+ 3 cross-source passes** (`incident-correlate` umbrellas · `triage-lifecycle` resolve/reopen · `release-health` gate); **+ a `digest` step** (since 2026-10-20 all ten run as steps of ONE job, because GitHub bills each job as at least one minute: about 250 billable minutes a month saved; each step continues on error and a last step turns the run red) — `scripts/triage-digest.mjs` upserts the pinned "📊 Daily Triage Digest" using the canonical `scripts/lib/triage-taxonomy.mjs`, so the bucketed summary stays current **server-side daily even when the laptop fix-loop never runs**. Root-causing is the local daily fix-loop (`qariah-daily-triage-fix-loop` task → `qariah-triage-loop` skill), sequenced LATER the same day; it consumes the digest's `loopQueue`. Play-vitals filters legacy-v1 (Flutter, versionCode < 500) noise. | `SENTRY_READ_TOKEN`, `POSTHOG_PERSONAL_API_TOKEN`, `POSTHOG_PROJECT_ID`, `GOOGLE_PLAY_SA_JSON` (vitals + reviews), `APP_STORE_CONNECT_API_KEY_ID` / `_ISSUER_ID` / `_API_KEY_P8_B64` (reviews + TestFlight); optional `DIGEST_WEBHOOK_URL` (digest push) | ✅ green | **keep** — primary user-issue intake + daily summary |
| ~~`branding-conformance.yml`~~ | — | Removed 2026-10-25. `scripts/check-branding.sh` is now a blocking step of `lint.yml`: a job of a few seconds cost one billable minute (225 minutes in October 2026) | — | — | **merged into `lint.yml`** (still a hard CI gate) |
| `main-check.yml` | cron `0 15 * * *` (once a day since 2026-11-02; was 3×) + dispatch | Since 2026-10-25 a merge to `qariah-main` does not run Test and Lint again. This workflow calls `test.yml`, `lint.yml` and (since 2026-11-15) `qariah-checks.yml` on the `qariah-main` head, only when the head has a commit that no earlier run checked (`scripts/main-check-decide.mjs`); with no new commit it gives the earlier result. Its Jest run also runs the `*.alldbs` suites, which pull requests skip | none | 🆕 2026-10-25 | **keep** — `scripts/check-ci-health.mjs` reads its newest run as the state of `qariah-main` (`adopt.trunkWorkflow`) |
| `native-build.yml` | PR that touches native files + dispatch (upstream file) | `Gradle assembleDebug`; by hand, a preview APK | none | since 2026-10-25 the PR job runs only in a public repository (TECH_DEBT #252): in October 2026 it used 506 minutes, and its 9 failures were all a full runner disk | **keep** — run it by hand (Actions → Run workflow) |
| `url-leak-guard.yml` | every PR (since 2026-10-21; it has NO `paths-ignore`, because docs and ops state files are where a leak happens; the push to `qariah-main` was removed on 2026-10-25, because every commit there comes from a PR) | runs `scripts/check-url-leaks.sh`: fails when OSS-bound source holds a real storage-origin token, a secret shape (a private key in any form, a PostHog key, a Sentry DSN or token, an AWS, GitHub, Slack, Anthropic or Stripe key), or a storage-provider host that is not a placeholder (TECH_DEBT #181). A `git grep` that errors also fails the gate (exit 2); it never reads as clean. `scripts/publish-to-public.sh` Gate 4 holds the same checks, and a test keeps the two copies equal | none | 🆕 TECH_DEBT #189 (before this, the guard ran only at sprint close and sat red for two days in August) | **keep** |
| `lint.yml` | PR to `qariah-main`, `release/**` and `hotfix/**`, push to `release/**` and `hotfix/**`, and `main-check.yml` (since 2026-10-25; a push to `qariah-main` ran it until then) (since 2026-10-03; `hotfix/**` since 2026-10-06; before that it targeted upstream's `main`/`develop` and never ran here). A push or PR to a release branch uses THAT branch's copy of the file: `release/3.2.0-pre-sdk56` and `hotfix/3.2.0-anr-splash` still target `main`/`develop`, so no typecheck runs there. A release branch cut from `qariah-main` after 2026-10-03 gets the gate. | TypeScript (blocking); Prettier + full ESLint (advisory, `continue-on-error`). Until 2026-11-15 it also ran the duplicate-key, Qariah-owned ESLint and branding steps; they are in `qariah-checks.yml` now (TECH_DEBT #359) | none | 🆕 first runs from 2026-10-03 | **keep** |
| `qariah-checks.yml` | The triggers of `lint.yml` and `test.yml` (PR to `qariah-main` / `release/**` / `hotfix/**`, push to `release/**` / `hotfix/**`, and `main-check.yml`); a draft skips it | Qariah's own blocking steps in one job: the JS duplicate-key check, ESLint on the Qariah-owned files, `scripts/check-branding.sh`, and the `node --test` script tests (issue #906, TECH_DEBT #359: the upstream files carry no Qariah steps). One job: about 2 billable minutes a run | none | 🆕 2026-11-15 | **keep** — a required gate (`adopt.requiredWorkflows`) |
| `test.yml` | PR to `qariah-main` / `release/**` / `hotfix/**`, push to `release/**` / `hotfix/**`, and `main-check.yml` (since 2026-10-25; a PR run skips the `*.alldbs` suites, about half of the Jest time) (each branch uses its own copy; `release/3.2.0-pre-sdk56` lists `release/**` too) | Jest (`npm run test:ci`). The `node --test` script tests moved to `qariah-checks.yml` on 2026-11-15 | none | 🆕 re-enabled 2026-10-03 (it was `disabled_manually` with zero runs, so the earlier ✅ was wrong). `scripts/check-ci-health.mjs` raises an ALERT when a required gate is not active, or when `main-check.yml` has no recent run on `qariah-main`. | **keep** |
| `claude-code-review.yml` | **on demand only:** the `claude-review` label on a PR (since 2026-09-27; it used 645 min in 30 days) | runs `/code-review` on the PR | `CLAUDE_CODE_OAUTH_TOKEN` | ✅ when started by the label | **keep** — the daily auto-sprint runs `/code-review` itself on what it ships |
| `claude.yml` | `@claude` mention on PR comment / review | on-demand Claude assist | `CLAUDE_CODE_OAUTH_TOKEN` | ✅ (on-demand) | **keep** |
| `eas-update-preview.yml` | **manual only:** dispatch (Actions tab → Run workflow → pick the branch) or the `eas-preview` label on a PR (fork PRs also need the author allowlist). No push trigger since 2026-09-27. | EAS OTA preview build | `EXPO_TOKEN` | ✅ when started by hand; a push does not start it (security model in file header) | **keep** — note the author gate is intentional |
| `publish-trending.yml` | dispatch only (the `0 0,12 * * *` cron was removed in Sprint 48) | regenerates `top-reciters.json` in R2 from PostHog | `POSTHOG_PERSONAL_API_TOKEN`, `POSTHOG_PROJECT_ID`, `POSTHOG_HOST`, `CF_ACCT_ID`, `CF_ACCESS_ID`, `CF_SECRET_KEY`, `CF_BUCKET` | last run 2026-10-20 16:34Z (success) | **deleted 2026-10-25** (divergence batch C8, owner decision D1), with `scripts/publish-trending-reciters.mjs`. Production 3.2.1 (both release lines) still reads the frozen `stats/top-reciters.json`: do not delete that R2 file. The release lines keep a copy of the script for a manual run |
| ~~`promote-beta-to-prod.yml`~~ | — | PR #529 **deleted** it on 2026-10-03, with `scripts/release-cadence.sh`. It never ran a job: all 77 push runs (2026-05-25 to 2026-06-06) failed YAML validation, and then the owner set it to `disabled_manually`. It also read `build/release-soak.json`, which `.gitignore` ignores. It would also have set every production release to `completed` (100%) and reported success on a failed `curl`. Production stays an owner action. Android upload: `scripts/android-archive.sh --bundle --prod`, then `scripts/android-upload-play.sh --track=production --status=draft` (or `inProgress` with a fraction). Android ramp, halt or complete of a live release: the Play Console (no script does this). iOS: `scripts/asc-phased-release.mjs`. | — | — | **gone** |
| `upstream-sync.yml` | cron `0 16 * * 1` (Mondays) + dispatch | merges `upstream/develop` on a dated branch → clean opens a PR into `qariah-main`, conflicts open a tracking issue; dedup-guarded; **never auto-merges**. **Since 2026-11-06 the cloud routine `qariah-upstream-steward` (below) takes over two hours later:** it makes the PR ready (or resolves the conflict on its own branch) with the label `upstream-sync`, and the daily auto-sprint merges it after a green internal beta on both platforms (`adopt.upstreamSync`); a seam conflict is held for the owner | `GITHUB_TOKEN` (optional `UPSTREAM_SYNC_PAT` so the PR triggers CI) | ✅ **conflict path verified green** (filed issue #229, 2026-06-23 via `actions/github-script`). **S37.1: clean-path `gh pr create` also migrated to `github.rest.pulls.create`** — both write paths now use `github.token` directly, immune to the checkout-persisted-credential failure. Scheduled "19:27" runs are just GitHub delaying the 16:00 cron. | **keep** — replaces the dead declarative cron below |
| `pipeline-status.yml` | a comment on the "Daily card" (not the routine lines of the Steward and the Promoter), an `owner-queue` issue that opens, closes, reopens or gets `escalated`, cron `0 16 * * *` and `0 1 * * *` (fallback), dispatch. The filter is the job-level `if`, so another event costs no minutes. | `scripts/pipeline-status.mjs` (no model, REST `gh api` only, no `npm ci`): gives each of the 8 stages (Collect, Triage, Fix, Integrate, Audit, Promote, Ramp, Close) a verdict (OK, IDLE, LATE, STUCK, WAITS, BACKLOG; STUCK = two due runs in a row failed or left no line), lists what waits for the owner, the bottlenecks, the 7-day counts and the runs of the last 48 h, and writes `pipeline/status.json` and `pipeline/daily/<LA date>.json` to the signals bucket. Since 2026-11-08 the JSON also has `flow` (the 10 steps of the Pipeline page: the 8 stages plus the Steward and the owner's go, each with its last runs, queue, why, what unblocks it and rule; `scripts/lib/pipeline-flow.mjs`), `rollout` (each platform), `builds` (the internal and public betas in the stores, so a build made by hand shows) and the Needs-you details (the do text, the reply texts, not-before, the steps it blocks, the held items). It reads the stores read only. The ops console's Pipeline page shows it; the Steward reads `node scripts/pipeline-status.mjs --json`. | `GITHUB_TOKEN` (read only), `SIGNALS_R2_*` (4), `APP_STORE_CONNECT_API_KEY_*` (3) and `GOOGLE_PLAY_SA_JSON` (store reads) | 🆕 2026-11-07 | **keep** |
| `owner-push.yml` | an `owner-queue` issue gets the label `escalated` (the Steward's `owner-queue.mjs escalate`), dispatch (`issue=<n>`, or `test=true`; `dry_run=true` sends nothing). The filter is the job-level `if`, so another label costs no minutes. | `scripts/owner-push.mjs` (no model; installs only `web-push@3.6.7`, outside the repository): reads the devices under `push/subscriptions/` in the signals bucket (written by the ops console's Pipeline page, "Turn on notifications"), sends one Web Push to each (title `#<n> <priority>: <title>`, the exact reply texts, `/pipeline#needs-you`, the badge count), deletes a device that answers 404 or 410, and comments `Pushed to <n> device(s)` or `Push not delivered: <reason>` on the issue (a test comments nowhere). The Steward sends its backup email only for an item with no `Pushed to` comment. Owner decision 2026-11-17: "push, email backup". | `GITHUB_TOKEN` (issues: write, for the comment), `SIGNALS_R2_*` (4), `VAPID_PUBLIC_KEY`, `VAPID_PRIVATE_KEY`, `VAPID_SUBJECT` | 🆕 2026-11-17 | **keep** |
| `run-health.yml` | cron `30 23 * * *` (23:30 UTC) + dispatch (`dry_run`) | `scripts/run-health.mjs`: checks the pinned issues "Daily card" / "Daily card (shadow)" for today's triage card (by 22:00 UTC) and one `run-health` line per scheduled run (triage, drafts, autoSprint) with status DONE or SKIPPED; else opens or updates ONE `run-health` issue assigned to the owner | `GITHUB_TOKEN` | 🆕 2026-09-27 (Phase 1) | **keep** — the only check that a scheduled run left its output (plan §11) |
| `signals-asc-reports.yml` | cron `30 18 * * *` (daily) + dispatch | `scripts/signals/asc-reports-copy.mjs`: copies the App Store Connect analytics report segments (App Sessions, App Crashes, installations and deletions, downloads) of the production app into the private signals bucket. Apple keeps each report 35 days; a rerun copies nothing twice. Signals plan Phase 0 (`planning/signals-plan.md`). | `ASC_REPORTS_KEY_ID`, `ASC_REPORTS_KEY_P8_B64`, `ASC_REPORTS_ISSUER_ID` (Sales-role key), `SIGNALS_R2_ACCOUNT_ID`, `SIGNALS_R2_ACCESS_KEY_ID`, `SIGNALS_R2_SECRET_ACCESS_KEY`, `SIGNALS_R2_BUCKET` | 🆕 2026-10-18; LIVE since 2026-10-19 (all 7 secrets set; first manual run green) | **keep** |
| `signals-snapshot.yml` | cron `30 19 * * *` (daily) + dispatch | `scripts/signals/snapshot.mjs`: computes every number of the engagement page and the daily brief (PostHog, Sentry, Play, the App Store reports, GitHub, and the v1 database read-only for the `v1Backend` and `listens` sections), checks the file (schema, no people count of 1 to 4, size) and writes `snapshots/daily/<date>.json` and `snapshots/latest.json` to the signals bucket. Then `scripts/signals/anomaly.mjs` (since 2026-11-04) compares the newest day with its baseline, writes `anomalies/<date>.json`, and files or updates one `anomaly` issue per fired signal (the cloud triage routine investigates it the same day; `feedback-graph.md` "Anomaly detection"). Then `scripts/signals/check.mjs` compares yesterday's file with yesterday's Daily card and records the streak. Signals plan Phase 1 (`planning/signals-phase1-design.md`). | `POSTHOG_PERSONAL_API_TOKEN`, `POSTHOG_PROJECT_ID`, `SENTRY_READ_TOKEN`, `GOOGLE_PLAY_SA_JSON`, `APP_STORE_CONNECT_API_KEY_*` (3), `SIGNALS_R2_*` (4), optional `V1_DB_RO_URL` (read-only login only) | 🆕 2026-10-18 | **keep** |
| `daily-note.yml` | cron `0 13 * * *` and `0 14 * * *` + dispatch. One of the two is 06:00 in Los Angeles (summer and winter time); the other run stops after its first step. | `scripts/signals/daily-note.mjs` (no model): the daily health note to the owner from `metrics@qariah.org`. The subject gives the two lights (Pipeline from `pipeline-status.mjs --upload`, Field from crash-free users, the 7-day Play ANR rate and new critical issues) and what waits. The body has Needs you, DAU and WAU (a fresh `snapshot.mjs --only=active,health`), the ramp (a live `asc-phased-release.mjs status`), the field numbers and the builds. A manual run sends only to `metrics@qariah.org` unless "test" is off. | `SIGNALS_SMTP_PASSWORD`, `BRIEF_RECIPIENTS` (its first address) or the optional `DAILY_NOTE_TO`, `POSTHOG_*` (2), `SENTRY_READ_TOKEN`, `SIGNALS_R2_*` (4), `APP_STORE_CONNECT_API_KEY_*` (3), `GOOGLE_PLAY_SA_JSON` | 🆕 2026-11-10 | **keep** |
| `signals-weekly-email.yml` | cron `15 13 * * 0` (Sunday early morning LA) + dispatch | `scripts/signals/snapshot.mjs --only=active,use,listens,focus` (no upload), then `scripts/signals/email-digest.mjs`: five weeks of the Overview numbers from `metrics@qariah.org` (Google SMTP) to `BRIEF_RECIPIENTS`. A manual run sends only to `metrics@qariah.org` unless "test" is off. | `SIGNALS_SMTP_PASSWORD`, `BRIEF_RECIPIENTS`, `POSTHOG_PERSONAL_API_TOKEN`, `POSTHOG_PROJECT_ID`, `SENTRY_READ_TOKEN`, `GOOGLE_PLAY_SA_JSON`, optional `V1_DB_RO_URL` | 🆕 2026-11-01 | **keep** |

## Claude scheduled-tasks (the `scheduled-tasks` MCP runtime — what actually fires)

Registered tasks live under `~/.claude/scheduled-tasks/<id>/SKILL.md` and are
driven by the real runtime (verify with `list_scheduled_tasks`). This is
distinct from declarative `.claude/scheduled-tasks/*` files committed in the
repo, which have **no runtime** (see the dead-cron note below).

| Task id | Schedule | Does | Status | Disposition |
|---|---|---|---|---|
| `qariah-daily-triage-fix-loop` | daily `0 13 * * *` (1pm PT — local; **after** the 08:13 UTC diagnostics-watch run) | **Since the 2026-10-03 cutover (PR #526, `triageRunsInCloud: true`) this task runs Steps 3 and 3.5 only (draft PRs and their CI follow-up); the cloud routine `qariah-daily-triage` does the rest.** invokes the `qariah-triage-loop` skill: connectivity-guard → enumerate the **loop queue** via `scripts/triage-digest.mjs --json` (canonical taxonomy — de-duped by incident; excludes reviews / native-OOM / release-health / investigations / feedback / pinned / fixed) → per-issue isolated fix + two-stage review + Pixel-3 release smoke → **DRAFT PR each**; closes provable non-issues as not-planned; refreshes the pinned digest; **probes CI health via `scripts/check-ci-health.mjs`** (failing workflows + stalled crons → reported, never fixed — Step 4b); never merges, skips offline, never writes external state. The remediation half of the pipeline. | 🆕 added Sprint 37 (S37.3); **ACTIVE since 2026-06-27** — `qariah-triage-loop` is now on `qariah-main` (#236 merged), so the step-2 guard passes and the loop runs for real on online days. **Taxonomy overhaul 2026-06-29** (`scripts/lib/triage-taxonomy.mjs` + digest). | ✅ **keep (owner-confirmed 2026-06-27)** — enabled, next run daily 1:05 PM PT; disable via `list_scheduled_tasks` + `update_scheduled_task` if ever undesired |
| `qariah-daily-auto-sprint` | daily `0 15 * * *` (3pm PT — two hours **after** the 1pm fix loop) | **DISABLED during the Android 3.2.1 (vc2027) soak** (owner decision 2026-09-27, `docs/operations/active-rollout.json` → `ownerDecision2026_09_27_androidRamp.autoSprint`); only the owner turns it back on. invokes `qariah-sprint-run` in **policy mode** (`docs/operations/auto-sprint-policy.json` replaces GATE 1): adopts the loop's green `remediation-drafted` drafts + evidence-backed loop-actionable pickups → Tier 1 → `/code-review` (+ `/security-review` when flagged) → Tier-2 **release boot-gate both platforms** → **internal** beta on both stores → Step 14b `fixed-in:<build>` ledger + `buildsToWatch` → **Step 16 `gh pr merge --merge`** when every gate is green (a fired Stage 2 risk trigger, or a P0 case `NOT RUN — no device`, holds the PR for the owner instead — owner decision 2026-10-17). Holds feature / `needs-decision` / no-evidence items for the owner (card `HELD`). Skips with `nothing to ship` when the scope is empty; skips when a platform device is unavailable. Never public-beta / prod / rollout changes (hook-enforced). | ✅ **REGISTERED 2026-09-07 15:04 PT** after the supervised first run PASSED: adopted 5 drafts (#372 #371 #369 #368 #363), `/code-review` caught a merge regression (#358 on QCF) and it was fixed in-run, Tier-2 8/8 smoke on iPhone 16 Pro sim + `qariah-anr` emulator, **3.2.2 (1769)** on TestFlight beta (UUID `07f2ae5e-…`) + Play internal, PR #386 merged `9427dac3`. Lessons folded into the task prompt: disk ≥12 GB before the archive, boot the sim/emulator itself, a11y-bridge recovery, version reconciliation against the last uploads. | **keep** — owner decision 2026-09-07: bug fixes ship daily by themselves |
| `qariah-release-auditor` | daily `30 21 * * *` (9:30pm PT, after the auto-sprint) | The adversarial Release Auditor: when a public beta is due (`scripts/release-audit.mjs candidate`, every 2 days and only with an app change), it verifies `qariah-main` on the Pixel 3, the Galaxy A10s and the test iPhone, then posts READY or NOT READY on the Daily card. It never publishes. Limits: `runLimits.auditor` | enabled since 2026-11-01; Bypass mode and no per-run worktree set in the app 2026-11-03 | **keep** |
| `qariah-promoter` | twice a day, `0 8,23 * * *` (08:00 and 23:00 PT) | Publishes a public beta for the build that Omar's `owner-reply: go public-beta <build>` comment names. It does nothing with no reply, posts no `run-health` line then, and archives its own session (2026-11-04). Limits: `runLimits.promoter` | enabled since 2026-11-01; Bypass mode and no per-run worktree set in the app 2026-11-03 | **keep** |
| `daily-claude-backup` | daily | `~/.claude` memory/config backup (disaster recovery) | ✅ enabled | **keep** |
| `bi-weekly-claude-self-improvement` | Wed (`0 23 * * 3`) | reflective self-improvement pass; since 2026-11-06 also the Qariah memory check that the hygiene sweep did (a cloud run cannot read the memory folder) | ✅ enabled | **keep** |
| `qariah-biweekly-hygiene-sweep` | (disabled 2026-11-06) | was the bi-weekly docs/state sweep | ⏸ disabled (owner plan, 2026-11-06) | **retired**: the weekly retro runs `scripts/hygiene-sweep-audit.mjs` and `scripts/forward-port-debt.sh` every second week; the memory check moved to `bi-weekly-claude-self-improvement` |
| `bayaan-extraction-poll` | (disabled) | legacy audio/mushaf extraction poll | ⏸ permanently disabled 2026-05-10 | **keep disabled** (audio/mushaf extraction is paused — `bayaan-platform/archive`) |

### Run safety for scheduled runs (added 2026-09-27, `planning/claude-cloud-migration-plan.md` Phase 0)

| Part | Where | Does |
|---|---|---|
| `runLimits` | `docs/operations/auto-sprint-policy.json` | ONE block with every limit: tool-call cap and wall clock for each task (`triage`, `drafts`, `autoSprint`, `auditor`, `promoter`), minutes for long commands, the repeat stop, the disk floors, the stale-marker age. |
| Run-limits hook | `.claude/hooks/qariah-run-limits.sh` (+ `.cjs`), wired in `.claude/settings.json` (matcher `*`) | In a session that ran `run-start.sh`: counts tool calls, stops the run at the cap or the wall clock, stops the same call 3 times in a row, denies a long command without `bounded.sh`. Does nothing in an interactive session. |
| `scripts/bounded.sh <min> -- <cmd>` | repo | Kills the whole process group of a command at its limit (exit 124). |
| `scripts/run-start.sh <task>` | repo | First action of each scheduled run: prints the limits, removes stale markers, runs preflight, checks the small disk floor (5 GB). |
| Pause switch | `scripts/pipeline-switch.mjs` (+ `scripts/lib/pipeline-switch.mjs`), called by `run-start.sh` step 1b | The label `pipeline-paused` on the Daily card stops every scheduled run; `off:<task>` stops one task. Exit 3: the run posts SKIPPED and ends. A failed read does not stop the run. Added 2026-11-06. |
| Failure budget | `scripts/failure-budget.mjs` (+ `scripts/lib/failure-budget.mjs`), run by the weekly retro | Reads 14 days of `run-health` lines; a task with half or more FAILED or STOPPED-LIMIT lines in both weeks gets `off:<task>` and one owner-queue item (`--apply --task=<t>`). Never the Steward or the retro. Added 2026-11-06. |
| `scripts/disk-floor.sh build` | repo | The auto-sprint runs it before the first build, only when the scope is not empty: 28 GB free on `$HOME`. Below the floor it first removes the held run trees that hold nothing to lose (`scripts/prune-held-trees.mjs`, since 2026-11-11), then deletes the regenerable output of idle trees (`scripts/disk-purge.mjs`, since 2026-11-15: `node_modules`, `ios/Pods` and the build folders of an earlier pushed auto-sprint tree, of a worktree with no change in 3 days and of a scratch folder with no change in 24 h; lab APKs and `DerivedData/Bayaan-*`, `DerivedData/WebDriverAgent-*` older than 2 days, but the newest WebDriverAgent build; never a simulator, a locked worktree or a symlink target; `--dry-run` lists them), then purges the build caches once (it keeps DerivedData while an xcodebuild runs and the Gradle transforms while a Gradle daemon runs), else stop with FAILED. It adds the GB that it freed to `<state dir>/disk-freed.ndjson`. |
| `scripts/run-end.sh <task> <status> [build]` | repo | Last action of each scheduled run: ends the limits, removes `.claude/.autonomous-run` (autoSprint), deletes `android/app/build` and `ios/build` of the auto-sprint's own tree (autoSprint, since 2026-11-15), posts `run-health ... freeGB=<n> purgedGB=<n>` on the pinned **"Daily card"** issue (label `ops`; created on the first run). |
| Owner-queue hooks | `scripts/notify-owner-queue.sh`, wired in `.claude/settings.json` (`Notification` with matcher `agent_needs_input\|permission_prompt\|elicitation_dialog`, `StopFailure`, `SessionEnd`; timeouts 30/30/60 s) | In a scheduled run (a run-state file, or the `.autonomous-run` marker): files an `owner-queue` `info` issue `a run waits: <task>`, `a run failed: <task>` or `a run ended with no run-end: <task>` (`scripts/owner-queue.mjs`). Nothing in an interactive session. Added 2026-11-04. |
| `RUN OVER` rule | `.claude/hooks/qariah-run-limits.cjs` | After `run-end.sh`, a write tool or a repository/GitHub write command in that session is denied for 24 h. A read, the report and `owner-queue.mjs ask\|answer` stay allowed. Added 2026-11-04. |
| Guard tests | `.claude/hooks/test-guards.sh` | Feeds crafted inputs to both hooks and to the owner-queue hook (`notify-owner-queue.test.sh`). Exit 0 = all pass. |

The 1pm loop runs as task `drafts` (it can draft code). The 3pm auto-sprint runs as task `autoSprint`. `triage` is for the Phase 1 cloud routine.

### Cloud routine (Phase 1, added 2026-09-27)

| Routine | Schedule | Does | Status |
|---|---|---|---|
| `qariah-steward` (Claude Cloud, environment `qariah-triage`, Gmail connector) | every 4 hours | `.claude/routines/qariah-steward.md`: reads the open `owner-queue` issues; answers from git, the repository or a read-only API; hands an agent-fixable item to the Fixer (`loop-actionable` + Evidence block); opens a small docs PR; escalates an owner-only item (an assignment and the label `escalated`, which starts the phone push of `owner-push.yml`; P0 at once, P1 in the 9am PT batch); sends one Gmail email only for the items with no `Pushed to` comment after 5 minutes. Never asks, never publishes, never merges. An empty queue: one line, no run-health line. | created 2026-11-05 as `trig_012WMBJR31bgy6XDdGjHxUsb`, **disabled** until this change is on `qariah-main` (the routine reads the prompt file from the trunk). Enable: `RemoteTrigger update {enabled: true}`, or the switch at <https://claude.ai/code/routines/trig_012WMBJR31bgy6XDdGjHxUsb>. Setup: `docs/operations/cloud-triage.md` section 7. |
| `qariah-daily-triage` (Claude Cloud, environment `qariah-triage`) | daily 13:07 PT | `.claude/routines/qariah-daily-triage.md`: the triage loop in Cloud mode (rollout watch, prod-close, investigate, review-reply drafts, CI health, the card with an INTAKE line) → posts the card on the pinned issue. Read-only keys; writes no code. | ✅ live since the 2026-10-03 cutover (PR #526: `SHADOW=0`, `triageRunsInCloud: true`); posts the card on "Daily card". Routine `trig_018UMSSoSwR8W1C3GQLCpKMe`. Setup and rollback: `docs/operations/cloud-triage.md`. |
| `qariah-weekly-retro` (Claude Cloud, environment `qariah-triage`) | Friday 17:00 PT (`CRON_TZ=America/Los_Angeles 0 17 * * 5`), after the Friday ramp completion | `.claude/routines/qariah-weekly-retro.md`: reads the week's `run-health` lines, the `release-audit:` verdicts, `scripts/escaped-defects.mjs --since=<7 days ago>`, the owner-queue items, the hotfix time and the auto-sprint plans; writes `planning/retro-week-<YYYY>-W<WW>.md` (the numbers, the three worst things, the three best) and opens ONE draft PR with at most three changes (a CLAUDE.md rule, a test or check, a skill edit), each with its evidence line. Runs as task `retro` (`runLimits.retro`: 120 calls, 60 minutes). Never changes a rollout, never merges. | 🆕 2026-11-06, registered DISABLED as routine `trig_01GLfaFsK9BBsTiAzNGvtP1s` (the owner reads the prompt, then enables it). The first page was written by hand: `planning/retro-week-2026-W45.md`. |
| `qariah-upstream-steward` (Claude Cloud, environment `qariah-triage`) | Tuesday 06:00 UTC (`CRON_TZ=UTC 0 6 * * 2`; Monday 18:00 until 2026-11-16) | `.claude/routines/qariah-upstream-steward.md`: reads the day's sync PR or conflict issue; on a conflict, merges `upstream/develop` on `chore/upstream-sync-<date>-<sha>` with the fork rules (take-ours on the ledger's lines, absorb the rest, `git show` both sides, no wholesale take of a file with a ledger row), runs tsc, the full Jest suite, the duplicate-key, branding and URL-leak checks and `generate-version.js`, writes `docs/operations/upstream-conflicts.ndjson`, opens the PR ready with `upstream-sync`; posts the seam report (`scripts/upstream-seam.mjs report`) on the PR and writes an RFC seed (`propose`, never posted); lists the open Qariah PRs on `thebayaan/Bayaan` (`scripts/upstream-queue.mjs`), refuses a new post over 6 open, drafts (never posts) the round-up at 7 days. A seam-file conflict, an Expo major change or > 60 conflict files: HELD (`needs-decision`, an owner-queue item when `scripts/owner-queue.mjs` exists). Never merges; never writes to `thebayaan/Bayaan`. Limits: `runLimits.upstreamSteward`. | 🆕 2026-11-06, routine `trig_01PAebkUy7gL3nKBTDwBs9ye`, **ENABLED** by the owner the same day (first firing Monday 2026-11-09 18:00 UTC). The label `upstream-sync` exists in the repository since 2026-11-06. The first sync it would meet (issue #739, upstream at Expo SDK 58, 125 conflict files) is a HELD case: a human sprint absorbs it. |

### Mac launch agents (no model; plain scripts)

| Agent | Schedule | Does | Status |
|---|---|---|---|
| `com.qariah.play-rollout-mirror` (`scripts/play-rollout-mirror-local.sh --install`) | 00:20, 06:20, 12:20, 18:20 local | `node scripts/play-rollout-mirror.mjs mirror --apply` from its own detached worktree at `origin/qariah-main`: the Android production fraction follows the iOS phased release (`active-rollout.json` → `androidMirror`). It runs on the Mac because only the Mac's Play key can change a rollout. Logs: `~/claude/.scratch/android-ramp/logs/`. | ✅ live from 2026-11-01 for 3.2.3 (iOS 3.2.3, Android vc3763). It removes itself when the Android release is completed. |

> Upstream-sync is NOT a scheduled-task — it's the `upstream-sync.yml` GitHub
> Action (above). The scheduled-task option was considered + declined in favor of
> the reliable server-side cron.
> The cloud routine `qariah-upstream-steward` runs AFTER that Action, on its output.

## Dead automation — retired

- **`.claude/scheduled-tasks/qariah-upstream-sync/SKILL.md`** — a *declarative
  intent* file (`schedule: 0 18 * * 1`, `enabled: true`) with **no runtime that
  ever read it**. Audited as NEVER-FIRED in `docs/operations/weekly-upstream-sync-status.md`
  (Sprint 26). **Retired Sprint 31 (S31.C1)** — replaced by the
  `.github/workflows/upstream-sync.yml` GitHub Action above. The repo file is
  removed so it stops implying a cron exists.

---

## Why upstream-sync runs as a GitHub Action, not a Claude scheduled-task

(Decision, Sprint 31.) A Claude scheduled-task was considered first (a full
agent can do a *smarter* merge + conflict summary), but the `scheduled-tasks`
runtime only fires **while the desktop app is open** — too flaky for a weekly
cron. The GitHub Action fires reliably server-side (Actions billing is healthy
again), lives in-repo + visible to collaborators, and integrates with branch
protection. The trade-off — it can only *open* a PR/issue, not resolve conflicts
— is fine: conflict resolution is human at the next sprint kickoff anyway, and
the absorption gets a both-platform boot-gate + verification beta before any
merge (S29 rule #5).

## `UPSTREAM_SYNC_PAT` — optional, makes the weekly sync PR run CI (TECH_DEBT #121)

`upstream-sync.yml` opens its PR with `${{ secrets.UPSTREAM_SYNC_PAT || secrets.GITHUB_TOKEN }}`.
With only the default `GITHUB_TOKEN`, the bot-authored *PR-opened* event does **not**
trigger the `pull_request` workflows (branding-conformance / lint / test /
claude-code-review) — GitHub suppresses workflow-triggering-workflow loops. The PR
still opens fine; the gates just have to be run at the next sprint kickoff or kicked
by pushing any commit to the sync branch.

To make the opened PR run CI automatically, set a **fine-grained PAT** scoped to
`omar-zarka/qariah-v2` with **Contents: Read/Write** + **Pull requests: Read/Write**,
then add it as repo secret `UPSTREAM_SYNC_PAT` (GitHub → Settings → Secrets and
variables → Actions, or `gh secret set UPSTREAM_SYNC_PAT`). Set the value via the UI /
`gh` — never paste the token into a chat or commit it. Deferred by the user 2026-06-06.

## PR review / merge policy

- **Review:** the daily auto-sprint runs `/code-review` on every PR it ships.
  `claude-code-review.yml` runs only when someone adds the `claude-review` label.
- **Merge:** **human-in-loop by default.** Even a fully-green, zero-conflict
  weekly upstream-sync PR awaits a human merge — the upstream-absorption surface
  is exactly where silent regressions hide (S29 rule #5: an upstream sync always
  gets a verification beta before public/prod). **One exception (owner decision
  2026-09-07):** the daily auto-sprint's own PR merges itself in
  `qariah-post-sprint` Step 16, with `--merge` (never squash), only after Tier 1,
  `/code-review` with no High, the Tier-2 release boot-gate on both platforms,
  and both internal uploads succeeded. Everything else — upstream syncs, the
  loop's draft PRs, human sprints — still waits for a person.
- **Publish-guard hook:** wired in the COMMITTED `.claude/settings.json`
  (`PreToolUse` → `Bash`) since 2026-09-27, so every checkout of `qariah-main`
  and every cloud session gets it. Until then it was wired only at the USER level
  in `~/.claude/settings.json` on the Mac. Test: `bash .claude/hooks/test-guards.sh`.
