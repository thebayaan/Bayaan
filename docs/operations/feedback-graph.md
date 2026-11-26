# Qariah v2 — Feedback graph

The node-and-edge contract for how a piece of feedback becomes a shipped, verified, closed fix. It composes the pieces that already exist (the collectors, the taxonomy, the daily loop, the sprint skills, the publish scripts) and names the pieces added on 2026-09-07 (the promotion edge, the daily auto-sprint, the production close pass, review replies). Visual: [`feedback-graph.html`](./feedback-graph.html), also hosted at <https://claude.ai/code/artifact/a8278080-e15e-48d3-be52-3fe75cba8e5e> (private to the owner; opens without the repo). The older [`system-map.html`](./system-map.html) draws the same spine without the gate depth.

**Owner decisions this graph encodes (2026-09-06/07):**

- Bug fixes ship to internal beta every day without a scope prompt. Only feature requests, design/copy decisions, and fixes without a device repro or crash pointer wait for the owner.
- The daily auto-sprint's PR merges into `qariah-main` by itself when every gate is green.
- Unattended publish ceiling: internal TestFlight (`com.qariah.app.beta`) + Play internal track. Production, public beta, and rollout percentages stay owner actions.
- Store reviews get drafted replies. The owner approves them from the daily card before anything posts.
- An issue closes, and its Sentry issue resolves, when the fix is in production. A beta does not close an issue.
- The loop may push follow-up commits to its own draft PRs after a red CI check.
- Free-form email intake is deferred until the owner provides a mailbox. The contract is kept in §L1.

**Owner decisions added 2026-11-01** (the target, §[Target 2026-11-01]):

- Cadence: an internal beta every day, a public beta every two days, production every week.
- The owner confirms one thing: a public-beta release, by an `owner-reply:` comment that names the build. Production is weekly with no reply (Graph v2, D5 A, owner 2026-11-26): the last public beta with a READY audit and seven clean days starts the ramp, unless the owner replied `hold prod` (`docs/operations/standing-rules/versioning-publishing.md`). An owner `go prod <build>` reply still works. Everything else runs unattended, the rollout ramp included.
- The ramp for a weekly release is three days (1 %, 2 %, 5 %, then 100 %), not Apple's seven. A health gate holds it.
- The device matrix is the Pixel 3, the test iPhone and the Samsung Galaxy A10s. BrowserStack is out.
- Every role verifies its own work on devices. An adversarial Release Auditor stands between the internal beta and every promotion.

**Terms.** *Build number* = the Android versionCode = the iOS build number (for example 1717). *Loop* = the 1pm daily fix loop (`qariah-triage-loop`). *Auto-sprint* = the 3pm daily `qariah-sprint-run` in policy mode. *Owner* = only Omar does it.

**Legend.** `exists` works today · `new` added 2026-09-07 (PRs #380 phase A, #381 phase B, #383 phase C) · `owner` never automated · `blocked` cannot run today · `deferred` designed, not built · `target` the 2026-11-01 plan, not built.

---

## [Graph Map]

```
L0 SOURCES
  machine  Sentry · PostHog · Play vitals · Sentry release health · GitHub Actions health (side node)
  human    TestFlight feedback · Play reviews · App Store reviews (gated on V2_APPSTORE_LAUNCH_DATE)
           · owner / tester direct (WhatsApp, calls, screenshots → hand-filed issue)
           · [deferred] email inbox (info@qariah.org)
        │
        ▼  L0→L1  raw event / review / submission + source id
L1 INTAKE  →  GitHub Issue hub                                                          exists
  six collector lanes (diagnostics-watch.yml, 08:13 UTC) · dedup marker `<!-- <lane>-id:… -->`
  · lane + platform + severity labels · hand-filed template → `feedback` label          new
        │
        ▼  L1→L2  issue {number, labels, body(marker, device, OS, build, permalink)}
L2 TRIAGE                                                                                exists + new rules
  classify() → bucket · incident-correlate → `incident:<key>` · triage-lifecycle (quiet / fixed-in / recurrence)
  · release-health gate · digest → loopQueue
  new rules: 4a `needs-decision` → bucket decision · 4b `loop-actionable` → actionable · rule 9 + `email`, `feedback`
  state stores: triage-state.md · active-rollout.json · pinned Daily Triage Digest
  exits: feature → sprint scoping · support → reply · distribution → owner Play Console · content → owner
        │
        ▼  L2→L3  bucket feedback|investigation issue (+ incident key, ledger status, attribution)
L3 ROOT CAUSE  (loop Step 2.5, read-only)                                                new
  debug-id-lookup.mjs (Sentry + PostHog by device id) · correlate · reproduce on Pixel 3 release / emulator
  output: `### Evidence` block (evidence-block.mjs) + bug class A|B
  valid → `loop-actionable` · design/copy → `needs-decision` (owner) · nothing → `investigating` + §C questions
        │
        ▼  L3→L4  loopQueue entry + Evidence {platform, builds, class, signature, pointer}
L4 FIX  (loop Step 3 → qariah-triage-remediate Steps 2–6)                                exists + evidence gate
  re-validate Evidence · worktree · minimal fix · upstream-first · two-stage review
  · tsc / eslint / url-leak / branding · Pixel-3 RELEASE smoke → DRAFT PR `remediation-drafted`
  Step 3.5 CI follow-up: red check on own draft → fix → push new commit                  new
        │
        ▼  L4→L5  draft PR {Refs #n, root cause, gate table, device-verification checklist, checks}
L5 VERIFY  (auto-sprint: qariah-sprint-run policy mode)                                  new
  auto-sprint-policy.json = GATE 1 · adopt green drafts (≤8) · pick up evidence-backed issues (≤3)
  · Tier 1 → /code-review (+ /security-review when auth/secrets/external state) → Tier 2 = boot-gate release BOTH
  · bucket-routed checks (A → Jest · B → Maestro/ADB; the agent cases of the mapped areas) · Step 6.5
  · a fired Stage 2 risk trigger → no full regression, no merge: PR held for the owner       new
        │
        ▼  L5→L6  sprint branch @ SHA, Tier-2 PASS evidence, list of fixed issue numbers
L6 PUBLISH  (post-sprint Step 14 → 14b → 15 → 16)                                        exists + new steps
  verify-version-sync · hard-rule #14 HEAD-check · ios-archive.sh --upload (beta) · android-archive.sh --upload=internal
  · publish-guard hook (wired at user level; 4 gaps closed)                              new
  Step 14b: `fixed-in:<build>` ledger + label · buildsToWatch += build · build/auto-sprint-last.json   new
  Step 16: gh pr merge --merge when every merge.requiresAll condition is true             new
  → daily card SHIPPED / HELD / REPLY DRAFTS / CI FOLLOW-UP = GATE 2
        │
        ▼  L6→L7  build number, fixed issues, reporters + install source
L7 CLOSE THE LOOP
  machine lanes: lifecycle close-on-fix when quiet ≥ build                               exists
  prod-close.mjs at production 100%: close fixed-in ≤ prod build, resolve Sentry        new
  review replies: loop drafts → card → owner numbers → post → `replied`                  new (post = owner)
  Stage 3 soak → public beta / production                                                owner
  recurrence → L2 (reopen-on-recurrence) · retro / standing rule · Step 6.5 flow → L5   exists
```

### Edge table

| Edge | Payload the next node needs | State |
|---|---|---|
| L0→L1 | raw event, review, or submission + a stable source id | exists |
| L1→L2 | issue with lane marker, lane + platform + severity labels, device, OS, build, permalink | exists |
| L2→L3 | issue in bucket `feedback` or `investigation`, its `incident:<key>`, ledger status, attribution verdict (v1/v2, environment, simulator, virtualized model) | new |
| L3→L4 | `loop-actionable` + a valid `### Evidence` block: platform, build range, bug class, `--signature`, one hard pointer | new |
| L4→L5 | draft PR: `Refs #n`, root cause, gate table, two-stage verdict, device checklist, green checks, mergeable, `remediation-drafted` label on the PR (or a `qariah/fix-*` branch) | exists + new |
| L5→L6 | sprint branch SHA, Tier-2 PASS on both platforms, review verdicts, list of issue numbers the branch fixes | exists + new |
| L6→L7 | build number, `fixed-in` labels, `buildsToWatch`, audit file, reporters by install source | new |
| L7→L2 | a recurrence of a closed signature on a newer build | exists |

### Cycles that must exist

1. **Recurrence** L7→L2: `triage-lifecycle.mjs` reopens a COMPLETED-closed issue whose signature returns on a newer build. `prod-close.mjs` never adds a do-not-reopen line for this reason.
2. **Rework** L5→L4: a draft that fails confirm-and-adopt is commented, not merged.
3. **CI follow-up** L4→L4: a red check on the loop's own draft gets a new commit, which re-triggers the workflow.
4. **Post-publish watch** L6→L7→L0: the new build joins `buildsToWatch`; release health may file a gate issue.
5. **Harness growth** L7→L5: post-sprint Step 6.5 adds a Maestro flow that every later Tier 2 runs.

### Cycles that must not exist

1. L1 or L2 → L4 for any human-lane issue without a valid Evidence block.
2. L4 → merge or L4 → publish. The loop never merges. Only the auto-sprint merges, from Step 16.
3. A store reply posted before the owner names it.
4. A production promote, or a rollout percentage change, from any automated node.
5. `resolve-on-quiet` on a human-reported issue (a review does not go quiet).
6. The loop applying `loop-actionable` without an Evidence block that `evidence-block.mjs` accepts.

---

## [Target 2026-11-01] — the autonomous pipeline

The owner's target (2026-11-01, in chat): a daily internal beta, a public beta every two days, production every week. Agents with confined duties hand off to each other. Each agent verifies its own work end to end, on devices. Adversarial reviews sit between the stages. The owner confirms exactly two things: a public-beta release and a production release. Everything else runs unattended.

This section is the delta from the graph above. The graph above stays the as-built record of L0–L7.

### What exists, what is off, what is missing (2026-11-01)

| State | Fact |
|---|---|
| exists | L1–L6 as drawn: collectors, triage, the Evidence gate, the draft loop, the policy-mode auto-sprint with its two-stage review per task, the internal publish, the self-merge (Step 16), the publish-guard hook. Clean runs on 2026-09-10 and 2026-09-24. |
| exists | The cloud triage routine runs every day and posts the card. `owner-reply:` comments on the `Daily card` issue (#510) reach the next run. |
| exists | The agent drives the Pixel 3, the Galaxy A10s and the test iPhone. Since the R7 pass (2026-11-01), the Who column gives agents 83 of the 91 former owner cases; 36 of the 83 wait for an account or a first run (`planning/owner-cases-r7-pass-2026-11-01.md`). The Play rollout mirror follows iOS every 6 hours. |
| off | The Mac fix loop (`qariah-daily-triage-fix-loop`) is disabled on the `omarzarka` account. The auto-sprint (`qariah-daily-auto-sprint`) is disabled since the vc2027 soak; its last plan is 2026-09-24. The soak reason is gone: 3.2.3 from `qariah-main` is in production on both stores. |
| broken → fixed | The collectors (`diagnostics-watch.yml`) failed from 2026-10-25 to 2026-10-31: GitHub Actions did not start the job ("recent account payments have failed or your spending limit needs to be increased"), not code. The 2026-11-01 run succeeded and filed 8 issues (#717–#724). The card's `INTAKE starved` line clears with the next card. Follow-up: `check-ci-health.mjs` should read the job annotation and say `billing` instead of `failure`. |
| missing → done | A fix record for builds 3402, 3747 and 3763. Done 2026-11-01: `stamp-fixed-in.mjs` stamps 0 for each (the Sprint 51 issues are recorded at 3718; PR #701 and #711 name TECH_DEBT rows, not issues), so the three builds are in `noFixBuilds` with a reason each (`owner-actions.json`). |
| missing | 3 cases keep a person (AUTH-05 until a second QF test account exists, BGA-04, PLY-12) and 3 CAR cases wait for O1 or O4. AUTH-10 does not run, and EDG-20 runs on an iPad Simulator (owner, 2026-11-01). The production gate needs every P0 and P1. |
| built, not yet run | A release auditor that verifies a candidate build independently of the agent that built it (`qariah-release-auditor`, 2026-11-01). |
| built, not yet run | A promoter that reads the owner's approval and publishes a public beta without a live session (`qariah-promoter`, 2026-11-01). Production is Phase 2. |
| missing | A ramp that fits a weekly production release. |
| missing → done (2026-11-04) | A detector that compares each metric with its own baseline, with no model, and an agent that investigates only when it fires: `scripts/signals/anomaly.mjs` (see "Anomaly detection"). Before it, 128 open `investigate` issues had 85 with no comment, and nothing read the daily card's drop of 2026-11-03 (714 → 321 daily users). |
| missing → defined (2026-11-04) | A rollback and hotfix path (see "Rollback and hotfix"): `play-rollout-mirror.mjs halt` is new; the Watcher's stop authority is Phase 2. |

### Roles

Each role is one scheduled run with one skill. It reads the reports of the roles before it. It writes one report. It never reads another role's transcript. A role that cannot verify its own output stops and says so.

| Role | Where, when | Reads | Writes | Verifies its own work by | State |
|---|---|---|---|---|---|
| **Triage** | cloud routine, daily | the collectors' issues, the replies | buckets, incident keys, the card | `triage-digest.mjs --json` round trip; the run-health line | exists |
| **Fixer** | Mac task 1pm (or a cloud session with no device step) | `loopQueue`, Evidence blocks | one draft PR per fix | Tier 0, the Pixel-3 release smoke with the signature | exists, off |
| **Reviewer** (adversarial) | per draft PR and per sprint task, a fresh subagent | the diff, the Evidence, the tests | a verdict comment; `blocked` on a second red | it runs the tests it names; it does not trust the fixer's gate table | exists |
| **UX Designer** (`qariah-uxd`) | before the code of any sprint task that changes a screen (`qariah-sprint-execute` Step 2.5), and for a brief with "UX mock required: yes" | `docs/design/design-rules.md`, the brief and its owner comments, the catalog (real names) | 2 or 3 mocks in light and dark at the A10s and iPhone widths with an RTL variant, one Artifact with the decision, `planning/ux/<brief>/` (brief, critique, decision) | a fresh critic subagent applies `docs/design/ux-critique-checklist.md` before the owner sees the set; the owner picks with one `ux <issue>: <letter>` reply; the Auditor's Gate 10 compares the build's screenshots with the approved mock | new (2026-11-06) |
| **Integrator** | Mac task 3pm, `qariah-sprint-run` policy mode | green drafts, evidence-backed pickups | the `auto/<date>` PR, the internal beta, the merge | Tier 1, `/code-review`, Tier 2 on the Pixel 3 and the test iPhone, the agent cases of the mapped areas | exists, off |
| **Device Verifier** | inside the Integrator and the Auditor; `qariah-boot-gate-verify` and the case scripts | a build, the case ids | PASS/FAIL per case id, screenshots, logs | the Maestro flows and the iPhone driver assert the screen tree; a FAIL carries the debug id | exists |
| **Release Auditor** (adversarial) | Mac task after the Integrator; every two days for a public-beta candidate, Monday for a production candidate | the candidate build, its evidence directory, the telemetry of the builds in `buildsToWatch` | `READY` or `NOT READY` on the card, with the case verdicts | it installs the candidate fresh on all three devices and runs Stage 1 again; it opens five claimed screenshots and logs at random; it reruns five claimed cases | new |
| **Promoter** | Mac task twice a day, 08:00 and 23:00 PT | `owner-reply:` comments on the card | the public beta, or the production submission; the source mirror; the privacy check; the fixed-in stamps | the store read-back (TestFlight build state, Play track state), the IPA plist check, the APK/AAB font check | new |
| **Retro** | cloud routine `qariah-weekly-retro`, Friday 17:00 PT | the week's `run-health` lines, the audit verdicts, `escaped-defects.mjs`, the owner queue, the auto-sprint plans | `planning/retro-week-<YYYY>-W<WW>.md`; ONE draft PR with at most three changes, each with an evidence line | every number has a source line; a change with no evidence line does not go in; it reads the previous week's proposals and reports which merged | new (2026-11-06, registered disabled) |
| **Upstream Steward** | cloud routine, Monday 18:00 UTC (after `upstream-sync.yml`) | the sync PR or the conflict issue, `DIVERGENCE_LEDGER.md`, the open Qariah PRs on `thebayaan/Bayaan` | the sync PR ready with `upstream-sync` and every conflict file's resolution; `docs/operations/upstream-conflicts.ndjson`; the seam report on the PR; an RFC seed in `planning/rfc-seeds/`; a held sync as an owner decision | tsc, the full Jest suite, the duplicate-key, branding and URL-leak checks on the merged tree; the Integrator's beta on both platforms is the merge gate (`adopt.upstreamSync`) | new (2026-11-06), enabled |
| **Rollout Watcher** | the mirror launch agent every 6 hours, plus triage Step 1.5 | `active-rollout.json`, Sentry release health, Play vitals | the Android fraction; a pause; the ramp completion; `prod-close.mjs` | the store read-back after every write | exists; pause and complete are new authority |
| **Scoper** | cloud routine, Monday (step 2c); the replies every day (step 2b); the metric readings in `signals-snapshot.yml` | the open `feature-request`, `enhancement` and `needs-decision` issues, the feedback themes of the week, `TECH_DEBT.md`, the open upstream RFCs, the Daily card numbers, `docs/product/direction.md`, the owner's `go|later|drop feature <n>` replies (on the card or on the `brief-<n>` queue item) | at most two `brief` issues a week; one owner-queue `decision` item `brief-<n>` (P1) for each, closed when the reply is applied; the labels `brief:approved`, `brief:later`, `brief:met`, `brief:not-met`; the `BRIEFS` section of the card; the 7-day and 28-day readings on a shipped brief | `scripts/scoper.mjs file` refuses an incomplete brief or a third one; a reply applies once (a marker comment); the reading names the snapshot file | new (2026-11-05) |
| **Steward** | cloud routine every 4 hours (`qariah-steward`, Gmail connector for the backup email) | the open `owner-queue` issues, the owner's replies, the failed scheduled workflow runs of the last 24 h (`scripts/workflow-red.mjs`, since 2026-11-18), the Integrate verdict of `pipeline-status.mjs` before a "has an owner" answer, git, the repository, the read-only APIs | an answer and a close; `loop-actionable` with an Evidence block; a small docs PR; an assignment, a phone push (`owner-push.yml`) and, only when the push is not delivered, one email for an owner-only item | it re-reads the live state before an escalation; it validates the Evidence block with `evidence-block.mjs`; its run-health line | new (2026-11-04) |

### The weekly cycle

```
Monday        16:00 UTC upstream-sync.yml (GitHub starts it hours late) → Tuesday 06:00 UTC Upstream Steward: the sync PR ready (`upstream-sync`)
              next Integrator run adopts it ALONE → internal beta (both stores) → merge commit
              a seam conflict, an Expo major or > 60 conflict files: HELD, an owner decision
every day     08:13 UTC collectors → cloud Triage → card
              1pm   Fixer → draft PRs
              3pm   Integrator → auto/<date> → internal beta (both stores) → self-merge
              after Integrator: Release Auditor on the merged qariah-main build
every 2 days  Auditor: READY public beta <build> on the card
              owner reply  `go public-beta <build>`
              Promoter: --public-beta on both stores · mirror · privacy check · stamp
Monday        Scoper (cloud Triage, step 2c): candidates → ≤ 2 brief issues → BRIEFS on the card,
              one owner-queue item each (NEEDS YOU, the Steward's 9am batch)
              owner reply  `go feature <n>` | `later feature <n>` | `drop feature <n>` (once a week)
              Auditor: production gate on the public beta that soaked ≥ 2 days
              READY production <build> on the card (with the owner residual cases)
              owner reply  `go prod <build>`
              Promoter: --prod archive · asc-phased-release.mjs status --require · submit · Play 1%
Tue–Thu       Rollout Watcher: Apple days 1–3 (1 %, 2 %, 5 %); Android mirrors the rung
Friday        Rollout Watcher: health gate green → `asc-phased-release.mjs complete` and Android 100%
              → prod-close.mjs closes the fixed issues, resolves Sentry (a brief too: "shipped")
+7, +28 days  Scoper (signals-snapshot.yml): the brief's metric from the snapshot → a reading comment;
              at 28 days brief:met or brief:not-met
```

### The ramp (replaces the 7-day ramp for a weekly release)

Apple's phased ladder is fixed at seven daily rungs, and a new iOS version ends the previous version's ramp. A weekly release and a 7-day ramp therefore never reach 100 % through the ladder. The ramp for a weekly release is three days:

| Day after approval | iOS | Android (mirror) | Who |
|---|---|---|---|
| 1 | 1 % (Apple) | 1 % | Apple, the mirror |
| 2 | 2 % (Apple) | 2 % | Apple, the mirror |
| 3 | 5 % (Apple) | 5 % | Apple, the mirror |
| 4 | `complete` → 100 % | `complete` → 100 % | Rollout Watcher, when the health gate is green |

**Health gate (every rung, and before `complete`):** crash-free sessions ≥ 99.5 % and crash-free users ≥ 99.0 % on the new build above `minSessionsToTrust`; the Play user-perceived ANR rate of the new versionCode not above the previous production versionCode on the same day window; no new `incident:*` umbrella whose events are only on the new build. A red gate pauses iOS (`asc-phased-release.mjs pause`), which holds Android, and the card says why under `ROLLOUT`. A resume is an owner reply (`resume <build>`). The health gate is a script with a dry run (`scripts/rollout-health-gate.mjs`, phase 2); the Watcher never judges by prose.

`active-rollout.json` gains `ramp: "weekly-3-day"` and the health thresholds; `play-rollout-mirror.mjs` reads the ladder from it; `asc-phased-release.mjs complete` leaves the guard's block list for a run that holds a production approval.

### The approval (why there is one, and what it is)

Today the owner approves a public beta or a production release in a chat message to a live session. The Promoter runs on a schedule with no session open. It must find the approval somewhere. The approval is the channel that already exists: an `owner-reply:` comment on the `Daily card` issue, such as `go prod 3790`. The publish-guard hook then allows `--public-beta` or `--prod` only when:

1. the comment's author is the owner's GitHub account;
2. the comment names the build number that the Promoter is about to publish;
3. the comment is newer than the Auditor's `READY` line for that build;
4. the comment is not older than 7 days.

`scripts/owner-reply.mjs` already lists the comments. The new part is small: a `promotion` command that writes `.claude/.promotion-approval` (build, comment URL, time), and a guard check that reads it. Without that file the guard blocks exactly as today. The guard does not trust the file alone: it reads GitHub again for each publish command, and it requires a `promotion: STARTED` line for that reply, so one reply gives one publish. The whole comment must be the approval, and an edited comment does not count. `owner-reply: cancel <build>` (or stop, or hold) stops an approval that has not started. A cancel counts with more words and after an edit, because a missed cancel is the worse fault.

**A limit that remains.** A session on the Mac uses the owner's `gh` login, so GitHub shows the same author for a session's comment and for the owner's. `owner-reply.mjs post` and the guard refuse the approval text, which stops an accident or an injected instruction. They do not stop an agent that sets out to forge a reply. A separate GitHub login for the agents closes this gap; it is an owner decision. This keeps the hard rule "no production promote from an automated node" true in substance: the node publishes, but only the owner's named build, after the owner's named reply.

### Anomaly detection

The collectors file what a source reports. Nothing compared a number with what it was last week, so a drop of users, a rise of freezes or a build that loses people at loading reached nobody unless a person read the card. The rule: **a script with no model decides whether a number left its baseline; an agent runs only when the script fires; the agent investigates one signal, not one issue per event.**

- **The script:** `scripts/signals/anomaly.mjs`, a step of `signals-snapshot.yml` right after the snapshot (19:30 UTC). It reads one snapshot file: a daily series in it holds 120 days, so it needs no history of files. Checks: each daily series (daily active installs by platform, the five use events, the App Store device count) against the median of the same weekday in the 4 weeks before, with a band of 3 MAD or 20 % of the baseline, whichever is wider, and a floor of 20 (a small series never fires); a slide of 3 days 15 % below the 28-day median; the FREEZES (ANR) verdict WORSE on a platform; the Play ANR score (d7) at 1.5 times its 28-day score; a production build with 50 or more installs whose "past loading" share sits 10 points below the best production build of the same platform. Not in it: the crash-free gate (a level, not a change; `release-health.mjs` files it) and the Play daily user count (Play rounds it to hundreds).
- **The hint:** when most PostHog series fell on the same day and the App Store device count did not, the issue says "check the PostHog ingestion and the event quota first" (2026-10-28: the free event quota ran out, and the card showed a 96 % drop of users for four days). When the App Store count fell too, it says "a real loss of users is likely".
- **The output:** `anomalies/<date>.json` in the signals bucket, `build/signals/anomaly-<date>.json`, exit 2 when a signal fired, and one GitHub issue per fired signal: title `[Anomaly] <signal>`, labels `anomaly` + `investigate` (+ platform), marker `<!-- anomaly:<key> -->`. An open issue for the key gets a comment instead of a new issue, at most one in 3 days.
- **The agent:** the cloud triage routine, Step 2.5, takes an `anomaly` issue with a new reading today first, before the cap. It ends with an `### Evidence` comment and an `incident:<key>` label (a real change, with the build it started on), or a `not planned` close with the cause in one sentence. The Rollout Watcher (Phase 2) reads the same `anomalies/<date>.json`: a `build.*` or `freezes.*` signal on the build in the ramp is a red gate.
- **Tuning:** the thresholds are constants at the top of the script, with tests on synthetic series (`scripts/__tests__/signals-anomaly.test.mjs`). Change one when a week of readings shows it wrong, in a PR that names the readings.

### Rollback and hotfix

A store cannot take a build back from a phone. A rollback is a **stop** plus a **new build**.

**Stop.** Who: the owner at any time; the Rollout Watcher on a red health gate (Phase 2 authority); an agent that confirmed an anomaly on the build in the ramp (it stops, then reports). How:

| Platform | Command | Effect |
|---|---|---|
| iOS | `node scripts/asc-phased-release.mjs pause` | No new user gets the build. The users who have it keep it. The Android mirror holds. |
| Android | `node scripts/play-rollout-mirror.mjs halt --apply` (dry run without `--apply`) | Play serves the completed release to every new install. The users who have it keep it. A halted release cannot resume; a new version code replaces it. |
| Both | the card line `ROLLOUT STOPPED <build>: <reason>`; the `anomaly` or `incident` issue carries the evidence | `prod-close.mjs` does not run; the `fixed-in` stamps of the build stay. |

**Hotfix.** Production is `qariah-main` (since 3.2.3), so a hotfix is the daily path with the queue jumped, not a release line (a `release/*` or `hotfix/*` branch exists only when production is not `qariah-main`; hard rule #16 still applies then):

1. The fix PR carries `Refs #n` and the label `hotfix`. The Integrator takes it before every other pickup; the internal beta of the day carries it.
2. The Auditor runs on demand ("audit the public beta candidate") and writes `READY production <build> (hotfix)` when the Stage-1 cases and the mapped area cases pass on the three devices. The 2-day public-beta soak does not apply to a hotfix.
3. The owner replies `go prod <build>`. The Promoter publishes: iOS as a new version (a new version restarts Apple's ladder at 1 %), Android as a new version code at 1 %. The ramp and the health gate then run as for any release.
4. Target: one day from the stop to `go prod`.

**Resume.** `resume <build>` (an owner reply) resumes a paused iOS phased release when the cause was not the build (an ingestion gap, a holiday). Android has no resume: a halted release stays halted, and the next version code starts at 1 %.

### The Scoper (feature direction stays human)

**Why.** New features started only at a sprint kickoff that the owner ran by hand; the auto-sprint held every `feature-request` and `needs-decision` item (since 2026-11-11 it takes feature work only as `scoped` issues); there was no direction document; #531 waited three weeks for a decision. The owner decided (2026-11-04): feature briefs get one weekly owner reply, and direction stays human.

**What it is.** A weekly step (`.claude/skills/qariah-scoper/SKILL.md`, `scripts/scoper.mjs`, rules in `scripts/lib/scoper.mjs`). Every Monday the cloud triage routine (step 2c) runs `scoper.mjs candidates`: the open `feature-request`, `enhancement` and `needs-decision` issues, the feedback themes of the week (user-voice issues by theme label; the machine lanes are out), the `TECH_DEBT.md` rows whose text names a user-facing thing, the open upstream RFCs by the owner, and the JOURNEY, ACTIVE and USE numbers of the newest Daily card (the snapshot's `card` section; the cloud has no bucket key). The score is a rule: the source weight (feature request 3, decision 2, enhancement 2, theme 2, debt 1, RFC 1), plus 1 at 14 days and 1 at 28 days of age, plus 1 for a theme of the week. The session reads `docs/product/direction.md` first, then writes at most two briefs in the fixed form (Problem with issue numbers and counts; Users; Success metric as a dotted path in the snapshot with a baseline and a target; Smallest scope; Non-goals; Flag plan; Upstream check, RFC or seam; Risk; Cost in sprint days). `scoper.mjs file` refuses a brief that misses a part, a third brief in seven days, and a second brief for one source; it files the issue with the label `brief`, comments on each source issue, and files one owner-queue `decision` item (key `brief-<n>`, P1, run `triage`), because the owner queue is how an unattended run asks the owner (2026-11-04). The item shows under NEEDS YOU on the card, in the daily note and on the Pipeline page, and the Steward escalates it in the 9am PT batch (the label `escalated` sends the phone push of `owner-push.yml`); it never answers or closes it.

**The reply.** The Daily card lists the briefs under `BRIEFS`. The owner answers each one once, on the card or on its `brief-<n>` queue item: `owner-reply: go feature <n>` (label `brief:approved`: sprint scope for the next kickoff Step 3.5; the auto-sprint takes feature work only as `scoped` issues with a `### Scope` block, `scopedPickup` since 2026-11-11, and every eligible scoped bundle in one run since 2026-11-24, #1125), `later feature <n>` (label `brief:later`, held), `drop feature <n>` (closed, not planned). `scoper.mjs replies` applies each reply once (a marker comment) in step 2b every day, and closes the queue item of each decided brief. The phrases are in `owner-actions.json` → `replies` with no effect of their own; `promotion-approval.mjs` does not count `go feature` as a near miss of `go public-beta`.

**The reading.** The fix PR carries `Refs #<brief>`, so `stamp-fixed-in.mjs` stamps the build and `prod-close.mjs` closes the brief at production with the date. From that date, `scoper.mjs read` (a step of `signals-snapshot.yml`, which has the snapshot file and the bucket key) comments the metric at 7 days and at 28 days, and at 28 days labels the brief `brief:met` or `brief:not-met`. A cell that cannot be read (`"<5"`, a missing section) is not met. The baseline is the brief's number, or the value in the snapshot of the production date.

**Where it runs, and why.** The candidates, the briefs and the replies run in the cloud routine: it runs every day, reads the replies already, writes only issues and the card, and needs no device and no Mac. The readings run in the snapshot workflow, because neither the Mac nor the cloud holds the signals bucket key; the workflow already has `issues: write` (the anomaly step).

### Decisions (2026-11-04)

Owner replies in chat, 2026-11-04, on the review of the nine practices (adversarial review, simplify reviews, upstream, test generation, retros, user feedback, scoping, UX, anomalies):

- **Store replies stay with the owner.** Agents draft; the owner names the numbers; no auto-post.
- **Upstream:** an agent may merge an upstream sync into `qariah-main` after a green verification beta on both platforms. Upstream posts to `thebayaan/Bayaan` have no queue limit since 2026-11-24 (owner; it was about 6 open, the S29 rule). The mechanism is the Upstream Steward (item 3 of the plan; built 2026-11-06: `.claude/routines/qariah-upstream-steward.md`, `adopt.upstreamSync` in the policy, `scripts/upstream-seam.mjs`, `scripts/upstream-queue.mjs`; the routine is enabled since 2026-11-06). A sync that conflicts in a Qariah seam file (auth, user-state, branding, flags, catalog), or changes the Expo major is HELD for the owner (the limit of 60 conflict files ended 2026-11-24).
- **Feature direction:** feature briefs get one weekly owner reply; direction stays human. The mechanism is the Scoper (item 7 of the plan; built 2026-11-05, "The Scoper" above; `docs/product/direction.md`, signed off by the owner's delegate on 2026-11-14, PR #758; closed 2026-11-21 and opened again from `qariah-main` on 2026-11-25, owner).
- **UX (item 8):** a screen change gets 2 or 3 mocks before its code, critiqued by a fresh agent, and the owner picks one with one reply from his phone. The mechanism is the UX Designer (`.claude/skills/qariah-uxd/SKILL.md`, with `docs/design/design-rules.md` and `docs/design/ux-critique-checklist.md`; built 2026-11-06, first run on #531).
- **Build order:** anomaly detection and the rollback path (done above), then scoping (7), then the UX agent (8), then test generation and retros (4, 5), then upstream (3), then adversarial review, simplify reviews and feedback (1, 2, 6).
- **Test generation (item 4, built 2026-11-06):** every fix PR carries a test (Jest, a script test, a Maestro flow or a catalog case) or one line `No test: <why>`; `scripts/check-fix-has-test.mjs` applies the rule to a PR, and `scripts/ci-local.mjs --pr` prints it as an advisory line first (a blocking step after a week with no false FAIL). A feature task gets its test plan from a fresh subagent that reads the brief and the design before the code (`planning/test-plans/<task>.md`, the Signals method; `qariah-sprint-execute` Step 3 item 0). Every escaped defect becomes a test or a check (`qariah-post-sprint` Step 6.5).
- **Retros (item 5, built 2026-11-06):** the routine `qariah-weekly-retro` (`.claude/routines/qariah-weekly-retro.md`, Friday 17:00 PT, after the ramp completion) reads the week's `run-health` lines, the audit verdicts, `scripts/escaped-defects.mjs` (the main metric: an issue first reported on a READY build or on production), the owner-queue escalations, the hotfix time and the auto-sprint plans. It writes `planning/retro-week-<YYYY>-W<WW>.md` (the numbers, the three worst things, the three best) and opens ONE draft PR with at most three changes (a CLAUDE.md rule, a test or check, a skill edit), each with its evidence line. It never changes a rollout and never merges. The first page, written by hand: `planning/retro-week-2026-W45.md`.
- **Owner queue (2026-11-04, built 2026-11-05):** an unattended run does not use AskUserQuestion, and never leaves a finding as prose. It puts the question in the owner queue and ends the run: it has nobody to answer it, and a run that waits for an answer is skipped the next day and nobody is told. Each one is an `owner-queue` issue.
- **The Steward:** a cloud routine (every 4 hours) answers, fixes, hands over, or escalates each item. The owner hears only of a decision that is his: a P0 at once, the P1s in one 9am PT batch, 5 a week or fewer.
- **A run ends at `run-end.sh`:** after it a scheduled session is over. A no-op Promoter firing archives its own session.
### Owner queue and the Steward (2026-11-04)

**The fault.** A run posed its questions and its findings in a report that nobody read. In the week of 2026-11-03: the Auditor's NOT READY report said "an agent can fix it" and nobody owned it; its findings F1 (a stale Metro cache put the prelive QF client id into a production APK), F2 and F3 got no issue; the Auditor session stayed open 24 h and merged PR #753 itself; the 2026-11-04 report asked the owner to free 7 GB in a comment he did not read, while the card's `NEEDS YOU` said `none`; the Promoter made 29 no-op sessions in a week. A question (`AskUserQuestion`) or a permission prompt in an unattended run stalls it, and nobody is told.

**The queue.** `scripts/owner-queue.mjs` (`scripts/lib/owner-queue.mjs`) is the one way a run speaks to a person or to the Steward: `ask --kind=decision|action|info` files one GitHub issue with the label `owner-queue`, the kind, an optional `priority:P0|P1`, the marker `<!-- owner-queue:<key> -->` (one open issue for each key), the run, a due date, and the exact reply text. `list --json` prints the open queue; `answer <n> --by=steward|owner` records the answer and closes; `handover <n>` records the Steward's answer, removes the `owner-queue` label and keeps the issue open with `loop-actionable` for the Fixer (an `answer` would close it, and the Fixer reads only open issues); `escalate <n>` assigns the owner and labels `escalated`; `needs-you` prints the card lines. The card's `NEEDS YOU` prints one `Q #<n>` line for each open `decision` or `action`. The `owner-actions.json` items stay, because each is a check against live state; a queue key that equals an item id owns that line.

**The Steward.** `.claude/routines/qariah-steward.md`, a cloud routine every 4 hours with the Gmail connector (the backup email). For each open item: lane a answers from git, the repository or a read-only API and closes with the evidence; lane b writes a valid `### Evidence` block and labels `loop-actionable`, so the Fixer takes it; lane c opens a small draft PR for a docs or data file; lane d escalates an owner-only item (a login, a password, a physical action, a policy decision, a `go`) with an assignment and the label `escalated`. A P0 goes at once; the P1s go in one 9am PT batch.

**Three rules of 2026-11-18.** (1) A bug that a verification run found (the auto-sprint, the Release Auditor, a sync adoption) has a hard pointer with no Sentry or PostHog id: `Verification: <path>:<line> on <branch or commit> · from: <#issue | report file>` (`scripts/lib/evidence-block.mjs`). Before, such an item (#982) waited in lane b with "no hard pointer". (2) "It already has an owner" is lane a only when that owner can act: a fix that is a draft PR that only the auto-sprint lands, while `pipeline-status.mjs` shows Integrate STUCK or the item itself stops the auto-sprint, is lane d (P1): a person must review and merge the PR. The example is #976 and its fix PR #954 (a deadlock: the stuck stage was the only path for its own fix). (3) Red workflows are an input: each run, `scripts/workflow-red.mjs` reads the failed `schedule` and `workflow_run` runs of the last 24 h; a workflow whose last two runs failed, or 3 of its last 8, gets one `info` item (key `workflow-red-<workflow file>`) with the failing step and the error line. A third-party outage (an HTTP 5xx from Apple, Google, Sentry or PostHog) is lane a, unless it failed 3 days in a row.

**The phone push (owner decision 2026-11-17: "push, email backup").** The label `escalated` starts `.github/workflows/owner-push.yml`: `scripts/owner-push.mjs` sends one Web Push to each device that turned notifications on in the ops console (Pipeline page → "Turn on notifications"; the devices are under `push/subscriptions/` in the signals bucket), with the title `#<n> <priority>: <title>`, the exact reply texts, a tap that opens `/pipeline#needs-you`, and the count of open items assigned to the owner as the icon badge. It comments `Pushed to <n> device(s) <ISO time>` or `Push not delivered: <reason> <ISO time>` on the issue. The Steward waits up to 5 minutes for that comment and sends the Gmail email only for the items with no `Pushed to` comment. A test: `gh workflow run owner-push.yml -R omar-zarka/qariah-v2 -f test=true`. Target: 5 escalations a week or fewer. It never asks, never publishes, never merges.

**The hooks.** The committed `.claude/settings.json` wires `Notification` (matcher `agent_needs_input|permission_prompt|elicitation_dialog`), `StopFailure` and `SessionEnd` to `scripts/notify-owner-queue.sh`. In a scheduled run (a run-state file from `run-start.sh`, or the `.autonomous-run` marker) it files `a run waits: <task>`, `a run failed: <task>` or `a run ended with no run-end: <task>` as an `info` item. In an interactive session it does nothing. `run-end.sh` ends the run: the run-limits hook denies a write in that session for 24 h (`RUN OVER`); a queue filing stays allowed.

**The anomaly source.** A confirmed `anomaly` issue (an `incident:<key>` label, see "Anomaly detection") on the build in the ramp is a P0 decision in the queue; any other confirmed anomaly is an `info` item for the Fixer.

**The rules.** The Auditor, the Promoter, the auto-sprint and the fix loop file each finding and each owner item through `ask`; the report's "What Omar must do" lists issue numbers only. A no-op Promoter firing archives its own session (`mcp__ccd_session_mgmt__archive_session`, `self`) when the app gives the tool.

**Not yet verified (2026-11-05).** The routine's first run; the hooks in a real scheduled run (the test suite feeds them crafted inputs); the Gmail send from the routine.

### Devices

The device matrix is the Pixel 3, the test iPhone (iPhone 15 Pro) and the Samsung Galaxy A10s (the owner's low-end phone, 2026-10-18). BrowserStack is out of the graph (owner, 2026-11-01): build item 7 is withdrawn, and a fired Stage 2 risk trigger no longer holds the PR for the owner; the Integrator runs the triggered areas on the three devices. Every device command runs under `scripts/with-device-lock.sh --serial=<serial>`. The A10s is 32-bit (`armeabi-v7a`) only if `getprop ro.product.cpu.abilist` says so; record that on its row in `regression-test-plan.md` on the day it attaches.

### The owner cases

Rule R7 says: try the driver before you mark a case `owner`. The Phase 1 pass (2026-11-01, `planning/owner-cases-r7-pass-2026-11-01.md`) decided all 91 cases. 83 became `agent`, 5 kept a person, and 3 CAR cases wait for O1 or O4. Owner decisions the same day: EDG-20 moves to an agent on a simulator, and AUTH-10 does not run, so 3 keep a person. The target was ten cases or fewer. 25 of the agent cases need a QF test account or a store account on the test phone; the owner creates those accounts. 37 cases did not run in the pass. The residual list is printed under the `READY production` line. The owner's `go prod` reply is the sign-off for the residual cases; the agent never runs them and never blocks on them.

### Phases

| Phase | Outcome | Changes | Owner does |
|---|---|---|---|
| **0** (started 2026-11-01) | Signal and the daily internal beta run again | ~~fix `diagnostics-watch.yml`~~ (a billing block, cleared by itself 2026-11-01); ~~stamp 3402, 3747, 3763~~ (`noFixBuilds`, 2026-11-01); ~~enable both Mac tasks~~ (the fix loop enabled and the auto-sprint registered at 3pm PT, 2026-11-01); the first firings of 2026-11-01 are the supervised run; a week of daily internal betas measured | ~~reply `enable the loops`~~ ("Yes, start Phase 0", 2026-11-01) |
| **1** (started 2026-11-01) | A public beta every two days on an approval reply | ~~the Release Auditor skill and task~~ (`qariah-release-auditor`, `scripts/release-audit.mjs`); ~~`owner-reply.mjs promotion`~~; ~~the guard check~~; ~~the Promoter skill and task (`--public-beta` only)~~ (`qariah-promoter`, `scripts/testflight-public-beta.mjs`, `scripts/play-track.mjs`); the R7 pass over the owner cases; ~~the A10s in the matrix~~; ~~`verify.stage2` → run locally~~. The first run of the Auditor and the Promoter on a real candidate proves them | QF test accounts; store accounts on the test phones; `go public-beta <build>` replies |
| **2** (2 weeks) | Weekly production on an approval reply, with the 3-day ramp | the Promoter `--prod` path (phased-release check, submission, Play 1 %, mirror, privacy, stamps); `rollout-health-gate.mjs`; pause and complete authority in the Watcher; `ramp` in `active-rollout.json`; `prod-close.mjs` after `complete` | `go prod <build>` replies; `resume <build>` after a pause |
| **3** (later) | More throughput | a second runner for the device lanes, or the Auditor on a second Mac; cloud drafting for the Fixer | budget |

**Constraints that stay.** One Mac, one Pixel, one iPhone, one A10s: the device lanes are serial. The production archive comes from a commit after the public beta's commit (the two share the app record `com.qariah.app`); the Auditor checks that the diff between them touches only `planning/`, `docs/` and `.claude/`. A production candidate is a `qariah-main` build (QF production). The Integrator's run limit stays 6 hours; the Auditor gets its own block in `runLimits` (`auditor`, 8 hours, since a production gate runs about 120 P0/P1 agent cases on three devices).

**Negative constraints that change.** "Production, public beta, and rollout percentages stay owner actions" becomes: a public-beta or production publish needs the owner's approval reply for that build; the ramp rungs and the completion are the Watcher's, under the health gate; a pause is the Watcher's; a resume is the owner's.

---

## [Node Execution]

Each node: inputs, outputs, owner, guards, tooling, gaps.

### L0 — Sources

| Source | Reader | Reporter identity | State |
|---|---|---|---|
| Sentry (JS + native crashes, `captureMessage` lanes) | `scripts/sentry-triage.mjs` | `debug_id` tag = device id | exists |
| PostHog (per-user funnels, fault events) | `scripts/posthog-triage.mjs` | `distinct_id` = the same device id | exists |
| Play vitals (ANR + native crash, aggregate) | `scripts/play-vitals-triage.mjs` | none (aggregate) | exists |
| Sentry release health (crash-free ≥ 99.5% sessions / ≥ 99.0% users) | `scripts/release-health.mjs` | none | exists |
| TestFlight tester feedback | `scripts/testflight-feedback-triage.mjs` | tester name in body | exists |
| Play reviews | `scripts/play-reviews-triage.mjs` | review id (reply target) | exists |
| App Store reviews | `scripts/appstore-reviews-triage.mjs`, gated on `V2_APPSTORE_LAUNCH_DATE` | review id (reply target) | exists |
| Owner / tester direct (WhatsApp, calls, screenshots) | hand-filed issue via the repaired template | none in the issue | owner |
| GitHub Actions health | `scripts/check-ci-health.mjs` (loop Step 4b) | — | exists, side node |
| The signals snapshot against its own baseline (daily series, the freeze verdict, the Play ANR score, the journey by build) | `scripts/signals/anomaly.mjs` (in `signals-snapshot.yml`, daily) | none (aggregate) | exists (2026-11-04), see "Anomaly detection" |
| Email inbox `info@qariah.org` (Settings → Help & Support / Feature Requests; body carries the Debug ID block) | none | Gmail thread id | deferred |

Guards: Sentry `beforeSend` drops `environment === 'development'` and simulator events; `classifyAppLineage()` separates v1 Flutter from v2; `MIN_VERSION_CODE` floors the Play lanes.

### L1 — Intake

- **Inputs:** L0 payloads. **Outputs:** one GitHub issue per signal with a dedup marker, lane label, platform label, severity label (machine lanes), category label (TestFlight).
- **Owner:** GitHub Action `diagnostics-watch.yml`, cron 08:13 UTC. Filing is deterministic; no LLM in this path.
- **Tooling:** the six lanes + `scripts/lib/triage-common.mjs` (`existingMarkers()` scopes dedup by the lane's primary label).
- **New:** `.github/ISSUE_TEMPLATE/bug_report.md` applies `feedback`, `feature_request.md` applies `enhancement`. Neither applies `bug`, because `bug` is a fix order (rule 10).
- **Deferred — email lane contract.** Fetch adapter + deterministic filer `scripts/email-feedback-triage.mjs`. Marker `<!-- email-feedback-id:<gmailMessageId> -->` + `<!-- email-feedback-thread:<threadId> -->`; a later message on a known thread comments on the existing issue. Labels `email`, `feedback`, platform, category (lift `categorize()` from the TestFlight lane into `triage-common.mjs`), `feature-request` or `question`, `needs-info` when the 12 required fields of `planning/bug-report-form.md` §B are missing, `legacy-v1` when no debug block. Parsed debug block: `Debug ID`, `App`, `Platform`, `Device` (`services/diagnostics/debugId.ts`). Never the sender's address, name, or hash. Attachments stay in Gmail (name, type, size listed). Praise and spam get Gmail labels, no issue. Reply policy undecided: per-send owner permission vs a narrowly scoped standing authorization for the missing-fields template only. Add `{source:'email', prefix:'email-feedback-id:'}` to `MARKERS` in `scripts/lib/incident-knowledge.mjs` and give the lane its own close rule (never quiet-close). Taxonomy rule 9 already accepts `email`.

### L2 — Triage

- **Inputs:** open issues. **Outputs:** bucket per issue, `incident:<key>` labels + umbrellas, lifecycle closes/reopens, the pinned digest, `loopQueue`.
- **Owner:** the same Action's three post-passes + `digest`; the loop refreshes the digest after drafting.
- **Tooling:** `scripts/lib/triage-taxonomy.mjs` `classify()`, `scripts/incident-correlate.mjs`, `scripts/triage-lifecycle.mjs`, `scripts/release-health.mjs`, `scripts/triage-digest.mjs --json`.
- **Rule order (first match wins):** 1 incident umbrella · **1a `fixed-in:<build>` label or ledger row → awaiting-release (2026-09-27)** · 2 `remediation-drafted` → awaiting-merge · 3 wontfix/invalid/duplicate · 4 release-health · **4a `needs-decision` → decision (new)** · **4b `loop-actionable` → actionable, loopEligible unless pinned or fixed-in (new)** · 5 review · 6 feature-request · 7 native-crash · 8 investigation · 9 `testflight`/`app-store`/`email`/`feedback` → feedback · 10 `sentry`/`bug`/`crash` → actionable · 11 other.
- **State stores:** `docs/operations/triage-state.md` (Pinned open / Fixed in build / Do not reopen; hand-edited, machine-parsed) · `docs/operations/active-rollout.json` (rollout watch, `buildsToWatch`) · the pinned digest issue.
- **Attribution checklist before any escalation:** v1 vs v2 by frame content, `environment`, `device.simulator`, virtualized model ids (`iPhone99,7`, `VPHONE300AP`), the error code and platform (QARIAHV2-20 lesson).
- **Exits that are not fixes:** feature-request → **the Scoper** (Monday: at most two `brief` issues a week from the open `feature-request`, `enhancement` and `needs-decision` issues, the feedback themes, the TECH_DEBT rows with product impact and the open upstream RFCs; the owner replies `go`, `later` or `drop feature <n>` on the Daily card or on the brief's owner-queue item; an approved brief is sprint scope for kickoff Step 3.5; the auto-sprint takes feature work only as `scoped` issues (`scopedPickup`); §[Target 2026-11-01] "The Scoper") · support/how-to → reply · distribution (Play enrollment) → owner Play Console · content judgment → owner (`needs-decision`).
- **Gaps:** `user-feedback` label is orphaned (map to `feedback`). Stage-2 device breadth is the three local devices (BrowserStack is out, 2026-11-01).

### L3 — Root cause (the promotion edge)

- **Inputs:** `feedback` + `investigation` bucket issues (cap 4 per run). **Outputs:** a `### Evidence` comment and one of `loop-actionable`, `needs-decision`, `investigating`, or a not-planned close for provable non-issues.
- **Owner:** loop Step 2.5. Read-only: no branch, no PR, no external write.
- **Tooling:** `scripts/debug-id-lookup.mjs <uuid> [--around=<iso>] [--reported-build=N]` (Sentry `debug_id:` query + PostHog `distinct_id` events; prints an Evidence skeleton and a build-mismatch flag) · `scripts/lib/evidence-block.mjs` (`validate()`; CLI exits 0/1) · `scripts/with-device-lock.sh` around any device step · `planning/bug-report-form.md` §C micro-questions.
- **Evidence contract:** `Platform` (android|ios|both) · `Builds` (affected range) · `Bug class` (A logic/data/config → Jest; B render/native/device → Maestro/ADB) · `Signature` (regex for `android-device-smoke.sh --signature`) · one hard pointer: `Sentry: <shortId> (<n> events / <m> users, …)` or `PostHog: distinct_id <uuid> — <event> → <event> (<ts>)` or `Repro: <device> · build <n> · steps: … · observed: … · expected: … · artifact: …` or, for a bug that a verification run found (2026-11-18), `Verification: <path>:<line> on <branch or commit> · from: <#issue | report file>`. Prose alone fails.
- **Who may apply `loop-actionable`:** the owner · sprint kickoff · the loop after a valid block. No collector, no template.
- **Guards:** `qariah-triage-remediate` Step 2 re-validates the block; invalid → remove the label, add `investigating`, comment, skip. A device that cannot show an OEM bug writes `Repro: none on Pixel 3 (OEM-specific)` and the Sentry pointer carries the block.
- **Anomalies (2026-11-04):** an `anomaly` issue (from `scripts/signals/anomaly.mjs`) with a new reading today is the first candidate of Step 2.5, before the cap. The agent investigates the signal, not the issue list, and ends with an `### Evidence` comment plus an `incident:<key>` label, or a `not planned` close with the cause in one sentence. One issue per signal; a later day adds a comment.
- **Gaps:** `needs-info` expiry is not automated (an unanswered question stays `investigating`). The owner-mediated diagnostic build (`planning/diagnostic-build-tester-message.md`, `EXPO_PUBLIC_DIAGNOSTIC_MODE`) is the escalation for a no-repro.

### L4 — Fix

- **Inputs:** `loopQueue` (cap 8, severity order). **Outputs:** one DRAFT PR per fix, `remediation-drafted` label, comment link.
- **Owner:** loop Step 3 → `qariah-triage-remediate` Steps 2–6, one worktree per issue, implementer + adversarial reviewer subagents.
- **Guards:** cheap rejections (already fixed on a newer build; Pixel 3 cannot verify) · `upstream-first-refactor-check` for anything beyond a guard clause · flags not deletions · no brand strings · `tsc`, `eslint`, `check-url-leaks.sh`, branding grep · Pixel-3 RELEASE APK smoke (`android-device-smoke.sh --signature`) · `Refs #n`, never `Closes`.
- **New:** Step 3.5 CI follow-up. For each own draft with a red check or a conflict (cap 4): read `gh run view --log-failed`, classify our-code / stale-base / infrastructure, fix in the PR worktree, push a new commit. Never edit workflows, never `gh run rerun` a scheduled workflow, never touch a PR that is not `remediation-drafted`. Second red → `blocked`.
- **Target branches:** `qariah-main`. When a `release/*` line is live, hard-rule #16 requires the fix there too (port, do not cherry-pick in bulk).

### L5 — Verify (the daily auto-sprint)

- **Inputs:** green, mergeable loop drafts — a PR carrying `remediation-drafted` **or** on a `qariah/fix-*` / `qariah/triage-*` branch (either key alone; `ops/*` and `qariah/repro-*` are not loop fixes) — plus evidence-backed `actionable` issues without a draft. The 2026-09-07 dry run found the label on the issues only, which is why the branch pattern is a second key and why remediate Step 6 now labels the PR too. **Outputs:** a sprint branch `auto/<date>` with Tier 1, `/code-review`, and Tier 2 evidence.
- **Owner:** scheduled task `qariah-daily-auto-sprint` (3pm PT) → `qariah-sprint-run` policy mode → kickoff Step 3.5 → execute → post-sprint. `docs/operations/auto-sprint-policy.json` is GATE 1.
- **Policy:** adopt ≤ 8 · pick up ≤ 3 · hold `feature-request`, `decision`, `investigation`, `feedback`, `review`, `native-crash`, `release-health`, `incident`, `wontfix`, `other` and labels `needs-decision`, `blocked`, `deferred` · `skipWhenEmpty` → `nothing to ship` before any build.
- **Gates in order:** Tier 1 (`tsc`, `test:ci`, `lint`, branding grep, `check-url-leaks.sh`) → `/code-review` (ultra for native deps or auth) → `/security-review` when `services/auth/`, secrets, signing, external-state writes, `qariah-media-proxy`, or OSS-mirror files change; High = stop → **Tier 2** = `qariah-boot-gate-verify variant: release, platforms: both` (= Stage 1 `.maestro/flows/smoke/`) → bucket-routed checks (A: `data/__tests__/catalog-contract.test.ts`, `config/__tests__/branding-invariants.test.ts`; B: `.maestro/flows/regression/*`, ADB device steps, RNTL) → Step 6.5 regression-suite update.
- **Stage 2:** the run executes Stage 1 and the agent cases of the mapped areas (`regression-test-plan.md` → "Choose the cases for a change"). When a Stage 2 risk trigger fires, the run does not run the full regression and does not merge. It publishes the internal beta, opens the PR, and holds it for the owner with the Stage 2 case list (`auto-sprint-policy.json` → `verify.stage2`). An agent P0 case with no device also holds the PR. **Target (phase 1):** the run executes the triggered areas on the three local devices and does not hold; BrowserStack is out of the graph.
- **Hard stops (unchanged):** boot-gate FAIL · external-state collision · security/code-review High · Tier-2 red · hook denial · unanticipated divergence. A BLOCKED product decision → `needs-decision`, drop the task, continue.
- **Device:** both platforms must be reachable at 3pm PT (target: the Pixel 3, the test iPhone and the A10s, each under `with-device-lock.sh --serial`); the task boots the `qariah_pixel_7` emulator and an iPhone simulator itself when nothing is attached, and skips when it cannot. Every device command under `scripts/with-device-lock.sh`. **Teardown:** the run shuts down the emulator and simulator it booted (never one the owner had running) and removes its worktree after the merge.

### L6 — Publish

- **Inputs:** the verified sprint branch. **Outputs:** internal TestFlight build + Play internal build, `fixed-in` stamps, merged PR, daily card.
- **Owner:** post-sprint Steps 14 → 14b → 15 → 16 inside the auto-sprint; a human sprint stops before 16.
- **Tooling:** `scripts/verify-version-sync.js` · hard-rule #14 HEAD-check against `planning/ACTIVE_SPRINTS.md` · `scripts/ios-archive.sh --upload` (sprint branch → `com.qariah.app.beta`, QF prelive) · `scripts/android-archive.sh --upload=internal` → `scripts/android-upload-play.sh --track=internal` · `.claude/hooks/qariah-publish-guard.sh`.
- **Guard (hook):** always blocks force-push, `--no-verify`, amend. Armed by `.claude/.autonomous-run`: blocks `--public-beta`, `--prod`, `--track=production`, `--upload=production`, `promote-beta-to-prod` (script or `gh workflow run`), `asc-phased-release.mjs complete|resume`, `release-cadence.sh`, and any archive script on `qariah-main`. Wired at the user level in `~/.claude/settings.json` so every worktree gets it.
- **New Step 14b:** collect `Refs #n` from adopted PRs + pickups → `#n — fixed-in:<build> — …` lines in `triage-state.md` → `fixed-in:<build>` label → `engagement.buildsToWatch` += build → `build/auto-sprint-last.json`.
- **New Step 16 (policy mode only):** `gh pr merge --merge --delete-branch` when Tier 1 green, `/code-review` no High, Tier-2 PASS both platforms, both uploads succeeded, no hard stop. Never squash: the build number is `git rev-list --count HEAD` + offset. Unmet → PR stays open, card says why.
- **Gaps:** `ACTIVE_SPRINTS.md` gains one row per day (pruned at 30 days). Build numbers advance daily; TestFlight processing is per build.

### L7 — Close the loop

- **Machine lanes:** `triage-lifecycle.mjs` close-on-fix when the signal is quiet on builds ≥ the `fixed-in` build (label or ledger line). exists.
- **Production close (new):** `scripts/prod-close.mjs --from-rollout` (or `--build=N`) when `active-rollout.json` shows `completedAt` and `active:false`. Closes every open issue with `fixed-in ≤ prod build` as completed, comments build/version/date, resolves the Sentry issue by shortId when `SENTRY_WRITE_TOKEN` is set, appends `build/prod-close.ndjson`. Human-reported issues close the same way. Issues fixed in a newer beta are listed as waiting. Run from loop Step 1.5 or by hand.
- **Review replies (new):** `scripts/review-reply.mjs list` → the loop writes one reply per review (in the review's language, no dates, no links, ≤ 350 chars for Play) → `draft --issue=n` posts a `<!-- reply-draft -->` comment + label → the daily card lists them → the owner says which numbers → `post --issue=n` (Play `reviews:reply` or ASC `customerReviewResponses`) → `replied`, `build/review-replies.ndjson`. Posting never runs on a schedule.
- **Stage 3 soak → promote:** tester checklist + telemetry probes (`regression-test-plan.md` 3a–3c) → public beta / production. owner today; target: the Release Auditor writes `READY`, the owner replies `go public-beta <build>` or `go prod <build>`, the Promoter publishes (§[Target 2026-11-01]).
- **Reporter notification:** keyed on install source. A TestFlight or internal tester has the fix after L6; a Play-production reporter has nothing until the owner promotes. The store reply and the prod-close comment are the two channels today; email replies are deferred with the lane.
- **Learning:** retro + standing rule (CLAUDE.md), Step 6.5 regression flow, `triage-state.md` ledger. Since 2026-11-06: every fix carries a test or a `No test:` line (`scripts/check-fix-has-test.mjs`); every escaped defect (`scripts/escaped-defects.mjs`: first reported on a READY build or on production) becomes a test or a check; the weekly retro routine turns the week's lines into one page and at most three changes in one draft PR (§[Target 2026-11-01] "Decisions (2026-11-04)", items 4 and 5).

### Side nodes

- **Graph meta-health:** `scripts/check-ci-health.mjs` (loop Step 4b) — failing workflows and stalled crons, surfaced never fixed.
- **Anomaly detection:** `scripts/signals/anomaly.mjs`, a step of `signals-snapshot.yml` after the snapshot. No model: each daily series against the median of the same weekday in the 4 weeks before, with a band of 3 MAD or 20 %; a 3-day slide; the WORSE freeze verdict; a Play ANR score at 1.5× its 28-day score; a production build 10 points below its platform's best at "past loading". It writes `anomalies/<date>.json` and one `anomaly` + `investigate` issue per fired signal. Spec: §[Target 2026-11-01] "Anomaly detection".
- **Rollout watch:** loop Step 1.5 over `active-rollout.json`. Report-only today; the iOS pause authority is per-rollout and currently retired (2026-09-04). Target (phase 2): the Rollout Watcher pauses on a red health gate and completes the 3-day ramp on a green one; a resume is the owner's reply.
- **Daily card:** `scripts/daily-card.mjs` — funnel, failures, ANR (v2 only: Play, Sentry, App Store Connect), then `SHIPPED`, `HELD`, `REPLY DRAFTS`, `CI FOLLOW-UP`. The card is GATE 2. Never hand-write it.

---

## [Synthesis]

### Issue state machine (labels)

```
new ──classify()──▶ bucketed
  feedback | investigation ──Step 2.5──▶ investigating (no evidence; §C questions)
                              ├────────▶ needs-decision (design / copy / product)  [owner answers → bucketed again]
                              └────────▶ loop-actionable (valid Evidence)
  sentry | bug | crash ─────────────────▶ actionable (loopQueue)
actionable ──loop Step 3──▶ remediation-drafted (draft PR)  ⇄  CI follow-up (Step 3.5)
remediation-drafted ──auto-sprint Step 0.6──▶ adopted (in sprint branch)
adopted ──Step 14b──▶ fixed-in:<build> (internal beta)  ──lifecycle quiet ≥ build──▶ closed
fixed-in:<build> ──prod-close at production 100%──▶ closed + Sentry resolved
closed ──same signature on a newer build──▶ reopened → actionable
side: blocked · wontfix / not planned · deferred · legacy-v1 · question · replied (reviews)
```

Who performs each transition: `classify()` (machine) · Step 2.5 (loop, read-only) · Step 3 (loop, draft) · Step 0.6/14b/16 (auto-sprint) · lifecycle + prod-close (machine) · `needs-decision` → back (owner) · `post` (owner's numbers).

### Walkthrough — "audio stops mid-ayah" on a Galaxy A52

1. **L0/L1.** A TestFlight tester on 3.2.0 (1717) submits "recitation stops after a minute with the screen off". `testflight-feedback-triage.mjs` files `#N` with `testflight`, `audio`, `android`, marker `testflight-feedback-id:…`.
2. **L2.** `classify()` → `feedback`. `incident-correlate` sees "stops" + "screen off" and labels `incident:bg-audio-kill`. Not in `loopQueue`.
3. **L3.** Loop Step 2.5 picks it up. The body quotes a Debug ID → `debug-id-lookup.mjs <uuid> --around=… --reported-build=1717` returns Sentry `QARIAHV2-C` (ExpoKeepAwake.deactivate, 8 events / 4 users) and PostHog `playback_started → playback_killed_in_background` for that device. Pixel 3 cannot reproduce an OEM kill; the block reads `Repro: none on Pixel 3 (OEM-specific: SM-A525F)` with the Sentry pointer, `Platform: android`, `Builds: 1712-1717`, `Bug class: B`, `Signature: ExpoKeepAwake\.deactivate`. `evidence-block.mjs` → ok → `loop-actionable`.
4. **L4.** Next Step 2 read puts `#N` in `loopQueue`. Remediate Step 2 re-validates the block, Step 5 smokes the release APK with that signature, Step 6 opens `fix: … (refs #N)` with the device checklist naming Samsung One UI. Claude Code Review runs; a lint failure appears; Step 3.5 pushes the fix commit the next day.
5. **L5.** 3pm auto-sprint: the draft is green and mergeable → adopted into `auto/2026-09-08`. Tier 1, `/code-review`, Tier 2 boot gate release both PASS. Step 6.5: background audio is a Stage 3 tester row (matrix H), so no Maestro flow; the retro says so.
6. **L6.** Step 14 publishes 1730 to TestFlight internal and Play internal. Step 14b writes `#N — fixed-in:1730 — …`, labels `fixed-in:1730`, adds 1730 to `buildsToWatch`. Step 16 merges with `--merge`. The card's `SHIPPED` line names build 1730 and `#N`.
7. **L7.** The tester is on TestFlight, so the fix reaches them in the next install. `#N` closes when Sentry is quiet for `QARIAHV2-C` on builds ≥ 1730, or at the latest when the owner promotes a production build ≥ 1730 and `prod-close.mjs` closes it and resolves `QARIAHV2-C`. If the same culprit returns on 1745, lifecycle reopens `#N`.

### Build items (remaining)

| # | Item | Why |
|---|---|---|
| 1 | Supervised first auto-sprint run, then register `qariah-daily-auto-sprint` in the scheduler | phase B lands the task file; the runtime registration waits for one clean run |
| 2 | `needs-info` expiry pass (comment-then-close after N days without an answer) | human channels never go quiet by themselves |
| 3 | Email lane (fetch adapter + deterministic filer + `MARKERS` entry + lane close rule) | owner will provide a mailbox |
| 4 | Reply templates file `docs/operations/feedback-reply-templates.md` | reviewable wording for review replies and, later, email |
| 5 | Digest aging for `awaiting-merge` and `investigating` (days since) | the card should show what is stuck |
| 6 | `qariah-boot-gate-verify` and `regression-test-plan.md` text: three local devices, no BrowserStack fallback | doc drift; owner decision 2026-11-01 |
| ~~7~~ | ~~Stage 2 fleet automation when App Automate has minutes~~ | withdrawn 2026-11-01: BrowserStack is out; the A10s is the breadth device |
| 8 | Phase 0: repair `diagnostics-watch.yml`, stamp 3402 / 3747 / 3763, enable both Mac tasks | the intake is starved and the daily engine is off |
| 9 | Phase 1: Release Auditor, `owner-reply.mjs promotion`, the guard check, the Promoter (`--public-beta`), the R7 pass, the A10s row | a public beta every two days on a reply |
| 10 | Phase 2: the Promoter `--prod` path, `rollout-health-gate.mjs` (it reads `anomalies/<date>.json` for the `build.*` and `freezes.*` signals), Watcher pause, halt and complete, `ramp` in `active-rollout.json` | weekly production on a reply |
| ~~11~~ | ~~Anomaly detection: `scripts/signals/anomaly.mjs`, the `anomaly` issues, Step 2.5 first~~ | done 2026-11-04 |
| 12 | The rest of the plan of 2026-11-04 (see "Decisions"): the Scoper (7), the UX agent (8), test generation and retros (4, 5), the Upstream Steward (3), the adversarial diff review in the Auditor (1), the simplify reviews (2), `needs-info` expiry and feedback themes (6) | each is a PR of its own |
| ~~13~~ | ~~The owner queue and the Steward: `scripts/owner-queue.mjs`, the routine `qariah-steward`, the run hooks, `RUN OVER`~~ | done 2026-11-05 (see "Owner queue and the Steward") |
| 14 | The Scoper: the first Monday run; a path from `brief:approved` to `scoped` issues for the auto-sprint (`scopedPickup`, 2026-11-11). `docs/product/direction.md` was signed off on 2026-11-14 (PR #758) | feature direction stays human, one reply a week |

### Negative constraints

The graph will not: publish beyond internal TestFlight + Play internal without the owner's approval reply for that build (target; today: never) · change a production rollout except a pause, or a rung of the approved ramp under a green health gate (target; today: never) · merge anything except a policy-mode auto-sprint PR with every gate green, no fired Stage 2 trigger and no P0 case `NOT RUN — no device` · draft code from an issue without a valid Evidence block · let a collector or template add `bug`/`crash`/`sentry` · post a review reply without the owner's numbers · close an issue or resolve a Sentry issue before the fix is in production (lifecycle close-on-fix on quiet machine lanes excepted) · use an LLM in the filing path · edit or re-run CI workflows (a new commit on its own draft is the only re-trigger) · automate Stage 3 sign-off beyond the Auditor's `READY` line (the owner's reply is the sign-off) · send email or read a mailbox until the lane is built.

### Open questions

- Mailbox type for the email lane (Google Workspace vs consumer forwarder) — decides the fetch adapter.
- Reply policy for email (per-send permission vs scoped standing authorization).
- Whether a `needs-info` question that expires closes as not planned or stays `investigating`.
- Phase 1: which QF test accounts (prelive, production) and which store accounts go on the test phones. The owner brings them on the weekend of 2026-11-07. The public-beta gates do not need them.
- Phase 2: the exact health-gate thresholds for the A10s-class population (the Play ANR rate sits near its privacy floor).

---

*Grounded in the live repo, 2026-09-07. Phase PRs: #380 (A), #381 (B), #383 (C), this doc (D). Target section added 2026-11-01.*
