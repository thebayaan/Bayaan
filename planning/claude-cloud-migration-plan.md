# Claude Cloud migration plan — the feedback-to-beta graph

Date: 2026-09-27, revision 2 (after Omar's review). Evidence base: `planning/retro-automation-jobs-2026-09-27.md` (cited as "retro §n").

## 1. Status

**DONE.** This plan moves all triage off the Mac in Phase 1: filing to GitHub-hosted Actions, the judgment steps to one Claude Cloud routine.

"Triage" here means every step that finds, sorts and reports problems. Triage writes no code.

## 2. What Omar must do

1. Answer the four questions in §14, or reply "accept defaults".
2. Fix the GitHub payment method at <https://github.com/settings/billing>. Then set the Actions spending limit above $0 (question 1).
3. Turn on **Keep computer awake**: Claude desktop app → Settings → Desktop app → General. The 3pm ship run stays on the Mac.
4. In Phase 1, create three read-only keys (§8.3). A session gives the exact console steps. Only the account owner can create them.
5. Review and merge the Phase 0 and Phase 1 pull requests (PRs).

## 3. Where each thing is

| Thing | Full path or location |
|---|---|
| This plan | `~/claude/qariah-v2/planning/claude-cloud-migration-plan.md` |
| Retro (evidence) | `~/claude/qariah-v2/planning/retro-automation-jobs-2026-09-27.md` |
| Policy file (gets the new `runLimits` block) | `~/claude/qariah-v2/docs/operations/auto-sprint-policy.json` |
| Triage skill (gets a "Cloud mode" section) | `~/claude/qariah-v2/.claude/skills/qariah-triage-loop/SKILL.md` |
| Publish guard hook | `~/claude/qariah-v2/.claude/hooks/qariah-publish-guard.sh` |
| Guard wiring today (user level, not versioned) | `~/.claude/settings.json` → `hooks.PreToolUse` |
| Guard and limit wiring after Phase 0 (new, committed) | `~/claude/qariah-v2/.claude/settings.json` |
| Run-limits hook (new) | `~/claude/qariah-v2/.claude/hooks/qariah-run-limits.sh` |
| Command bound, run start, run end (new) | `~/claude/qariah-v2/scripts/bounded.sh`, `scripts/run-start.sh`, `scripts/run-end.sh` |
| Watchdog (new) | `~/claude/qariah-v2/.github/workflows/run-health.yml` + `scripts/run-health.mjs` |
| Collectors | `~/claude/qariah-v2/.github/workflows/diagnostics-watch.yml` |
| Local task prompts (versioned copies) | `~/claude/qariah-v2/.claude/scheduled-tasks/qariah-daily-{triage-fix-loop,auto-sprint}/SKILL.md` |
| Cloud routine and environment (new) | <https://claude.ai/code/routines>, routine `qariah-daily-triage`, environment `qariah-triage` |
| Daily card (new pinned GitHub issue) | Issue "Daily card", created in Phase 1 |
| Mac secrets | `~/claude/qariah-v2/.env.local` (loaded by `~/.claude/bin/qariah-run`) |
| Earlier VPS plan (superseded) | `~/claude/qariah-v2/planning/vps-triage-loop-migration-plan.md` |

## 4. Recommendation

**Target end state: the cloud finds and drafts; the Mac verifies and ships.** Triage tells Omar whether the app is healthy, so it must not depend on the Mac. Host faults stopped runs on 09-11, 09-13, 09-14, 09-15, 09-16 and 09-24 (retro §3.1). Most triage work is API work (retro §4, lesson §5.7). Phase 1 splits triage in two:

- **Filing** stays deterministic in `diagnostics-watch.yml` and returns to GitHub-hosted runners. It already holds its secrets and costs about 10 minutes a day.
- **Judgment** moves to one Claude Cloud routine. It replaces the triage steps of the 1pm local loop: rollout watch, prod-close, investigate, review-reply drafts, the daily card, and a new intake line (§8).

The cloud gets **read-only keys only**, so the publish ceiling holds by construction. Phase 2 (optional) moves fix drafting too. Only the 3pm auto-sprint then stays on the Mac.

The cost is honest: a third scheduler (routines) and a fourth place for secrets (§6). Omar accepted this cost to take the Mac out of the health signal.

## 5. Decision table

| Node or job | Decision | Reason (retro section) |
|---|---|---|
| Collectors `diagnostics-watch.yml` (6 lanes + lifecycle, correlate, release health, digest) | **Change**: back to `ubuntu-latest` | Deterministic, secrets in GitHub, no Mac by design (§4). The self-hosted runner put intake on the Mac (§3.4). |
| `branding-conformance.yml`, `publish-trending.yml`, `upstream-sync.yml`, `claude.yml` | **Change**: back to `ubuntu-latest` | Same `TEMP-SELFHOSTED` lines (§1, §3.4). |
| `eas-update-preview.yml` | **Change**: manual dispatch or label `preview` only | 83% of CI minutes (§7). |
| `claude-code-review.yml` | **Change**: on demand only (label `review` or dispatch) | 645 min in 30 days; the auto-sprint runs `/code-review` itself. |
| Self-hosted runner `qariah-mac`; `adopt.localChecksFallback` | **Retire** | Temporary outage work-arounds (§3.4). |
| Loop Step 1.5 rollout watch | **Move** to cloud routine | API-only (§4). Read-only keys suffice. |
| Prod-close (GitHub close + Sentry resolve) | **Move** to cloud routine | Closes the loop; one Sentry key with issue-write scope (§8.3). |
| iOS auto-pause authority (`asc-phased-release.mjs pause`) | **Stay** with Omar | Needs a write role. The authority is retired today. |
| Loop Step 2.5 investigate | **Move** to cloud routine | Read-only API work; feeds the queue (§3.3). |
| Loop Step 4 review-reply drafts | **Move** to cloud routine (draft only) | A draft is a GitHub comment. |
| `review-reply.mjs post` | **Stay** local, owner-triggered | An App Store reply appears to need an Admin key (§8.3). |
| CI health (Step 4b) | **Move** to cloud routine | GitHub API only. |
| Daily card | **Move**: cloud routine posts it to the "Daily card" issue | Reaches Omar by GitHub notification; the watchdog can check it (§3.8). |
| Loop Step 3 draft fixes, Step 3.5 CI follow-up | **Stay** local in Phase 1; **move** in Phase 2 (optional) | Device checks ran twice in two weeks; the 3pm Tier 2 gate checks every adopted draft on both platforms. |
| Auto-sprint (scope, Tier 2, both publishes, merge) | **Stay, permanent** | macOS, Xcode, signing keys, the Pixel (§4, hard-rule #5). |
| `daily-claude-backup`, `qariah-biweekly-hygiene-sweep` | **Stay** | They read this Mac's `~/.claude` (§1). |
| `bi-weekly-claude-self-improvement` | **Change** | The cron is weekly; commit or drop the patch on `ops/audit-partial-audio-429` (§1). |
| `qariah-quarterly-divergence-audit` | **Stay** | Quarterly; no evidence to move it. |
| `bayaan-extraction-poll`, `sentry-quota-recheck` (disabled) | **Retire** (delete) | Fewer entries to read. |

## 6. Simplicity accounting

| Count | Today | After Phase 1 | After Phase 2 |
|---|---|---|---|
| Schedulers | 2 (desktop tasks, Actions cron) | **3** (+ routines) | 3 |
| Places secrets live | 3 (`.env.local`, Actions secrets, 1Password) | **4** (+ cloud environment, read-only keys only) | 4 |
| Places publish-capable keys live | 3 | 3 (no change) | 3 |
| Places the guard hook is wired | 1, unversioned | 1, versioned (serves Mac and cloud) | 1 |
| Machines awake for triage | 1 (Mac, incl. CI since 09-23) | **0** | 0 |
| Machines awake to ship | 1 (Mac) | 1 (Mac) | 1 (Mac) |
| Local daily tasks | 2 (1pm loop, 3pm sprint) | 2 (1pm becomes drafts only) | **1** (3pm sprint) |
| Where Omar reads daily status | 2 cards in 2 desktop sessions | 1 pinned issue (triage card + ship card) | 1 |
| How a dead run is noticed | Omar asks (§3.2) | GitHub notification from the watchdog | same |

## 7. GitHub Actions minutes

Measured over 30 days before the outage (08-10 → 09-09), about 5,800 wall-clock minutes:

| Workflow | Minutes | Share |
|---|---|---|
| EAS Update Preview | 4,789 | 83% |
| Claude Code Review | 645 | 11% |
| Branding Conformance | 149 | 3% |
| Publish Trending | 124 | 2% |
| Diagnostics Watch | 70 | 1% |
| Upstream sync | 5 | <1% |

Diagnostics Watch has 10 jobs at about 1 billable minute each: about 10 min a run, about 310 min a month. That is 5–10% of a 3,000-minute plan. EAS Update Preview uses the minutes, not triage. After the two trigger changes in §5, the repo fits 3,000 minutes with room.

The outage annotation reads "recent account payments have failed or your spending limit needs to be increased". That is a payment fault. After the payment is fixed, set a spending limit above $0, so an overage slows the bill instead of stopping CI.

## 8. The cloud triage routine

### 8.1 What it does

One routine, `qariah-daily-triage`, daily at 13:07 Pacific Time (PT). Its prompt is one line: "Run the `qariah-triage-loop` skill in Cloud mode." The skill is committed, so the cloud loads it ([routines](https://code.claude.com/docs/en/routines)). Cloud mode runs, in order:

1. `bash scripts/run-start.sh triage`.
2. Step 1.5: rollout watch, standing measurements, prod-close when `active-rollout.json` says so.
3. Step 2.5: investigate, read-only against Sentry and PostHog; write Evidence comments and labels.
4. Step 4: review-reply drafts; CI health; the daily card.
5. The intake line: `flowing` (new work entered the queue), `quiet` (collectors ran, nothing new), or `starved` (collectors did not run in 30 h, or all open work is held).
6. Post the card as a comment on the pinned "Daily card" issue.
7. `bash scripts/run-end.sh triage <status>`.

It never writes code, never opens a PR, never merges, never publishes.

### 8.2 Script changes that Phase 1 needs

- **GitHub calls.** The scripts call `gh issue list` and `gh pr list`, which use GraphQL. The cloud GitHub proxy serves only a pinned set of pull-request GraphQL operations; a token of your own gets the same 403 ([cloud environments](https://code.claude.com/docs/en/cloud-environments)). Port `gh()` in `scripts/lib/triage-common.mjs` and the calls in `daily-card.mjs` and `prod-close.mjs` to REST (`gh api repos/{owner}/{repo}/issues`).
- **Card sections.** `daily-card.mjs --sections=triage` omits `SHIPPED`, which reads the local `build/auto-sprint-last.json`. The 3pm sprint posts its own ship card to the same issue.
- **Local ledgers.** In the cloud (`CLAUDE_CODE_REMOTE=true`), `prod-close.mjs` and `review-reply.mjs` skip `build/*.ndjson`. Their GitHub comments are the record.
- **ASC key file.** `asc-phased-release.mjs` reads `~/.appstoreconnect/private_keys/AuthKey_<id>.p8`. The setup script writes that file from an environment variable.

### 8.3 Keys: read-only by construction

| Key | Scope | Stored as | Why this is acceptable |
|---|---|---|---|
| GitHub | Claude GitHub App | Proxy; never in the VM | Push only to the session branch. |
| Sentry | One token: `org:read`, `project:read`, `event:read`, `event:write` | API credential (proxy attaches it) | Sentry has no resolve-only scope. `event:write` changes issue status only. It cannot reach users. One token is simpler than a read token plus a local resolve step, and the proxy sends only one credential per host anyway. |
| PostHog | Personal API key, read scopes only | API credential | Read-only. |
| Google Play service account | "View app information (read-only)" + "View app quality information". No reply, no release. | Environment variable (JSON) | Google signs a JSON Web Token (JWT) first; the proxy documents only static headers. Acceptable **only** because the account cannot release or reply. |
| App Store Connect (ASC) | Narrowest role that reads builds, phased release, reviews and TestFlight feedback. Expected: Developer. Phase 1 tests it. | Environment variable (`.p8`, base64) | Same JWT reason. Acceptable **only** because the role cannot release, change phased release, or reply. |

Review replies stay drafts in the cloud. Play has a separate "Reply to reviews" permission ([Play Console help](https://support.google.com/googleplay/android-developer/answer/9844686)). Apple lists Admin, Account Holder and Customer Support for replies. Developers report that an API key cannot hold Customer Support and that only Admin works ([forum 770673](https://developer.apple.com/forums/thread/770673), [forum 727332](https://developer.apple.com/forums/thread/727332)). Admin can publish, so all posting stays a local owner action. One path for both stores is simpler than a Play-only cloud path.

Environment variables are readable by anyone who uses the environment. API credentials exist on Pro and Max plans only ([cloud environments](https://code.claude.com/docs/en/cloud-environments)). On a Team plan, Sentry and PostHog also become environment variables. That is acceptable for the same reason: no key in the cloud can publish.

### 8.4 Environment `qariah-triage`

- **Network: Custom**, with "Also include default list" checked. Add `sentry.io`, `de.sentry.io`, `us.posthog.com`, `api.appstoreconnect.apple.com`. The default list already has `*.googleapis.com` (covers `oauth2`, `androidpublisher`, `playdeveloperreporting`, `www`), `api.github.com`, `registry.npmjs.org` and `nodejs.org`.
- **Setup script:** install Node 24 (the VM has 20–22; CI uses 24), `npm ci --ignore-scripts`, write the ASC key file. Keep it under 5 minutes so the environment caches.
- **Connectors:** remove all. The routine needs none.
- **Variables:** `BASH_DEFAULT_TIMEOUT_MS=600000`, the two JWT keys, `SENTRY_ORG`, `SENTRY_PROJECT`, `SENTRY_REGION_HOST`, `POSTHOG_PROJECT_ID`, `POSTHOG_HOST`.

## 9. Hard limits

One block holds every value. Every enforcer reads it on the Mac and in the cloud.

```json
"runLimits": {
  "triage":     { "maxToolCalls": 150, "maxWallMinutes": 90 },
  "drafts":     { "maxToolCalls": 200, "maxWallMinutes": 180 },
  "autoSprint": { "maxToolCalls": 350, "maxWallMinutes": 360 },
  "commandMinutes": { "default": 15, "build": 45, "upload": 60 },
  "boundedCommands": "xcodebuild|gradlew|maestro|eslint|jest|npm (run|test)|pod install|expo export",
  "repeatStop": { "sameCallInARow": 3, "sameAgentResultInARow": 3 },
  "diskFloorGB": { "build": 28, "other": 5 },
  "staleMarkerHours": 8
}
```

Location: top level of `docs/operations/auto-sprint-policy.json`. Calibration: no-output loop days used 33–95 tool calls (§3.6). The clean ships on 09-10 and 09-24 used 126–188 main-thread tool calls; the 09-10 ship took about 5 h 10 min.

| Gap (retro §6) | Fix | Mac = cloud? |
|---|---|---|
| No turn limit | The hook sees the `run-start.sh` call and writes `.claude/.run-state/<session_id>.json`. `qariah-run-limits.sh` (PreToolUse, matcher `*`) counts calls. At the cap it allows only `run-end.sh`. | Same committed hook |
| No token budget | **Deferred.** `--max-turns` and `--max-budget-usd` work in print mode only ([CLI reference](https://code.claude.com/docs/en/cli-reference)). The call cap is the proxy. | Same |
| No run wall clock | The same hook compares now with the start time. | Same |
| No command wall clock | `scripts/bounded.sh <min> -- <cmd>` kills at the bound (`timeout` on Linux, a `perl` alarm on macOS). The hook denies a `boundedCommands` match without it. The archive scripts bound themselves, because the publish guard accepts one command shape only. | Same |
| No repetition stop | Three identical tool inputs in a row: deny "REPEAT STOP". Three identical `Agent` results: PostToolUse blocks with a reason. | Same |
| Guard wired only on the Mac | Commit `.claude/settings.json`; add `!.claude/settings.json` to `.gitignore`; remove the user-level block. Cloud sessions with one repository run repo hooks ([cloud environments](https://code.claude.com/docs/en/cloud-environments)). The public mirror strips `.claude/`. | One file |
| No watchdog | §11 | Same |
| Preflight misses host faults | Preflight checks Xcode licence, Xcode major, JDK 17/21 since 09-16. `run-start.sh` stops the run on a needed GAP. Skipped when `CLAUDE_CODE_REMOTE=true`. | Mac only |
| 12 GB disk floor | `run-start.sh autoSprint` needs 28 GB on `~`; it purges `DerivedData/Qariah-*` once, then stops. | Mac only |

The Bash tool timeout does not stop a command. At 2 minutes (default) or 10 minutes (maximum) it moves the command to the background ([tools reference](https://code.claude.com/docs/en/tools-reference)). Only `bounded.sh` kills a hung command.

## 10. Guard

1. **By construction:** no cloud key can release, promote, change a rollout or reply (§8.3). The cloud VM is Ubuntu 24.04 on x86_64, with no Xcode, simulator, device or keystore ([cloud environments](https://code.claude.com/docs/en/cloud-environments)).
2. **By hook:** the committed publish guard runs in cloud and Mac sessions alike. It also protects the cloud contributors in `CONTRIBUTING-CLAUDE-CLOUD.md`.

## 11. Run-health

Measure outputs, never the scheduler status (lesson §5.1). A routine's green status means only "no infrastructure error" ([routines](https://code.claude.com/docs/en/routines)).

1. Every scheduled run, cloud or Mac, ends with `bash scripts/run-end.sh <task> <DONE|SKIPPED|STOPPED-LIMIT|FAILED>`. It removes both markers and posts `run-health task=<t> date=<d> status=<s> build=<n|none> toolCalls=<n> minutes=<n>` on the "Daily card" issue.
2. `run-health.yml` (GitHub-hosted, 23:30 UTC) runs `scripts/run-health.mjs`. It checks for today's triage card by 22:00 UTC and each run-health line. If one is absent or not DONE/SKIPPED, it opens or updates one issue labelled `run-health`, assigned to Omar.
3. At the next start, `run-start.sh` reports and removes a marker older than `staleMarkerHours`.

This catches the 09-14 death and the 09-22 hang the same day.

## 12. Sequence

Exit criteria come from outputs. Each step is a small PR.

**Phase 0 — local fixes (start now).**

| Step | Work | Exit criterion | Rollback |
|---|---|---|---|
| 0.1 | Commit `.claude/settings.json` with the publish guard; remove the user-level block. | `bash .claude/hooks/test-guards.sh` exits 0 (force-push, `--no-verify`, `--prod` with marker: all denied). | Revert; restore the user block from the backup repo. |
| 0.2 | `runLimits`, run-limits hook, `bounded.sh`, `run-start.sh`, `run-end.sh`; both task prompts call them. | `bash scripts/bounded.sh 1 -- sleep 120` exits 124. 3 runs of each task post a run-health line. | Remove the hook entry. |
| 0.3 | 28 GB build floor; stop on a needed GAP. | 5 sprints that build, with 0 ENOSPC. | Lower the floor. |
| 0.4 | New `scripts/stamp-fixed-in.mjs` labels the issues a build fixes (`fixed-in:<build>`, plus `behind-flag:<key>` when the fix ships off behind a flag). Post-sprint Step 14b and every hand-made build call it. The daily card names any recent build that has no labelled issues. `prod-close.mjs` closes a `behind-flag:` issue only when the build is in production AND the flag is fully on. Backfill: the "No focused window" ANR issues get `fixed-in:1975` + `behind-flag:nonblocking_splash`. The boot-slow, slow-IO and audio-service issues stay open, because no fix exists for them yet. | The loop queue stops counting the stamped issues. The card shows them as "waiting for a release". | Remove the labels; revert the PR. |
| 0.5 | A scheduled run always ends with `run-end.sh`; owner follow-up starts a new session. A desktop task skips a firing while its previous run is in progress ([desktop tasks](https://code.claude.com/docs/en/desktop-scheduled-tasks)). | 14 days with no "previous run still in progress" skip. | Revert the prompt text. |

**Phase 1 — triage leaves the Mac (from 2026-10-01).**

1. Omar fixes the payment and sets a spending limit above $0.
2. Revert the 7 `TEMP-SELFHOSTED` workflow files to `ubuntu-latest`; change the EAS Update Preview and Claude Code Review triggers; delete `localChecksFallback`; add `run-health.yml`.
3. Land the §8.2 script changes and the skill's "Cloud mode" section.
4. Omar creates the three read-only keys. Build environment `qariah-triage` and routine `qariah-daily-triage`.
5. Shadow week: 7 days in parallel with the local 1pm loop. The routine posts its card to a scratch issue and writes no label or comment elsewhere.
6. Cutover: the routine writes for real. The local 1pm task drops Steps 1.5, 2.5 and 4 and keeps Steps 3 and 3.5 only.
7. Remove the runner (GitHub → Settings → Actions → Runners; stop the service on the Mac). Update `docs/operations/automation-inventory.md`.

Exit (all from outputs): 3 days of `diagnostics-watch.yml` on `ubuntu-latest` that update the digest the same day; 7 of 7 shadow cards posted by 22:00 UTC with the same population and funnel numbers as the local card; no 403 in the routine transcripts; one test dispatch of `run-health.yml` opens the alert issue. Rollback: pause the routine and restore the local task prompt. The local loop still exists until Phase 2 ends.

**Phase 2 — optional: drafting leaves the Mac (after 14 days of Phase 1 exit criteria).**

Move Step 3 (draft PRs) and Step 3.5 (CI follow-up) into the same routine and environment, without device checks. The draft proves itself with `tsc`, Jest, ESLint and `expo export --platform android`. The 3pm Tier 2 gate checks it on both platforms before any ship (VPS plan Option 1). Prerequisites: add `^claude/fix-` to `adopt.branchPatterns`, because routines push `claude/`-prefixed branches ([routines](https://code.claude.com/docs/en/routines)); test that one run can push more than one draft branch. Exit: 14 days in which cloud drafts pass Tier 2 at the same rate as local drafts. Then retire the local 1pm task. Rollback: remove Cloud-mode Step 3 and re-enable the local task.

## 13. What stays on the Mac, permanently

- Tier 2 boot gate on both platforms (hard-rule #5): iOS simulator on macOS; the Pixel 3 under `scripts/with-device-lock.sh`.
- iOS archive, signing, `altool`; Android signing and Play upload. The keystore, the upload-capable Play account and the Admin ASC key never leave the Mac.
- Merge (post-sprint Step 16): it needs the gates above.
- Review-reply posting and the iOS pause: they need write roles.
- Backup and hygiene sweep: they read `~/.claude`.

## 14. Open questions for Omar

1. **GitHub spending limit.** GitHub stopped CI because a payment failed. With a limit of $0, any overage stops CI again. What monthly limit should GitHub allow above the free minutes? **Default: $10.**
2. **Preview builds.** The automatic preview build on each push used 83% of CI minutes. Should it run only when you ask (a button, or a `preview` label on the PR)? **Default: yes.**
3. **Claude plan.** Is your Claude account on Pro or Max, or on Team? Pro and Max let the cloud use a key that the session cannot read. **Default: Max.**
4. **Run length.** How long may one automatic run last before it stops itself and reports? **Default: health check 90 minutes; fix drafts 3 hours; ship run 6 hours.**

## 15. Risks, and what this plan does not do

Risks:

- The GraphQL port (§8.2) touches the scripts that the collectors also use. Mitigation: the collectors run the same code on hosted runners, so a fault shows the next morning.
- Routines are a research preview; limits can change.
- The two JWT keys sit in readable environment variables. A leaked key reads store data but cannot publish.
- A fault in a committed hook blocks every session in the repo. The run-limits hook does nothing without a `.claude/.run-state/<session_id>.json` for the session.
- `bounded.sh` can kill `altool` mid-upload. Recover per hard-rule #12.

This plan does not move a ship step, a merge or a publish-capable key to the cloud. It does not raise the ceiling above internal tracks. It sets no token budget, starts no VPS, and does not automate BrowserStack Stage 2.

## Appendix — facts marked unverified

1. Whether a routine starts a new run while its previous run is still active.
2. The daily routine run cap for this account.
3. Any per-run duration, turn or cost limit for a routine. None is documented or settable.
4. Whether `CLAUDE_CODE_MAX_TURNS` applies outside print mode.
5. Whether `gh pr merge` works through the GitHub proxy.
6. Whether an API credential can sign a Google or ASC JWT. Only static headers are documented; the plan assumes no.
7. Whether the proxy replaces an `Authorization` header that a script already sends with a placeholder token. If not, Sentry and PostHog keys become environment variables too.
8. Whether a repo PreToolUse deny holds in a routine, which has no permission-mode picker.
9. Which ASC API key role reads builds, phased release, reviews and TestFlight feedback without write power. Developer is expected, not tested.
10. Whether an ASC API key can reply to reviews with any role below Admin (forum reports only).
11. Whether a view-only Play account can read track and rollout status. `asc-phased-release.mjs` reads it through the edits API, which may need an edit permission.
12. Whether `gh issue list` really fails through the proxy. The docs describe a pinned pull-request GraphQL set; the plan ports to REST either way.
13. Whether one routine run can push more than one branch. The proxy allows a push only to "the session's current working branch".
