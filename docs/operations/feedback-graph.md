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

**Terms.** *Build number* = the Android versionCode = the iOS build number (for example 1717). *Loop* = the 1pm daily fix loop (`qariah-triage-loop`). *Auto-sprint* = the 3pm daily `qariah-sprint-run` in policy mode. *Owner* = only Omar does it.

**Legend.** `exists` works today · `new` added 2026-09-07 (PRs #380 phase A, #381 phase B, #383 phase C) · `owner` never automated · `blocked` cannot run today · `deferred` designed, not built.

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
- **Exits that are not fixes:** feature-request → sprint scoping (kickoff GATE 1 for human sprints; HELD for the auto-sprint) · support/how-to → reply · distribution (Play enrollment) → owner Play Console · content judgment → owner (`needs-decision`).
- **Gaps:** `user-feedback` label is orphaned (map to `feedback`). Stage-2 device breadth cannot inform triage while BrowserStack is App Live only.

### L3 — Root cause (the promotion edge)

- **Inputs:** `feedback` + `investigation` bucket issues (cap 4 per run). **Outputs:** a `### Evidence` comment and one of `loop-actionable`, `needs-decision`, `investigating`, or a not-planned close for provable non-issues.
- **Owner:** loop Step 2.5. Read-only: no branch, no PR, no external write.
- **Tooling:** `scripts/debug-id-lookup.mjs <uuid> [--around=<iso>] [--reported-build=N]` (Sentry `debug_id:` query + PostHog `distinct_id` events; prints an Evidence skeleton and a build-mismatch flag) · `scripts/lib/evidence-block.mjs` (`validate()`; CLI exits 0/1) · `scripts/with-device-lock.sh` around any device step · `planning/bug-report-form.md` §C micro-questions.
- **Evidence contract:** `Platform` (android|ios|both) · `Builds` (affected range) · `Bug class` (A logic/data/config → Jest; B render/native/device → Maestro/ADB) · `Signature` (regex for `android-device-smoke.sh --signature`) · one hard pointer: `Sentry: <shortId> (<n> events / <m> users, …)` or `PostHog: distinct_id <uuid> — <event> → <event> (<ts>)` or `Repro: <device> · build <n> · steps: … · observed: … · expected: … · artifact: …`. Prose alone fails.
- **Who may apply `loop-actionable`:** the owner · sprint kickoff · the loop after a valid block. No collector, no template.
- **Guards:** `qariah-triage-remediate` Step 2 re-validates the block; invalid → remove the label, add `investigating`, comment, skip. A device that cannot show an OEM bug writes `Repro: none on Pixel 3 (OEM-specific)` and the Sentry pointer carries the block.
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
- **Stage 2:** the run executes Stage 1 and the agent cases of the mapped areas (`regression-test-plan.md` → "Choose the cases for a change"). When a Stage 2 risk trigger fires, the run does not run the full regression and does not merge. It publishes the internal beta, opens the PR, and holds it for the owner with the Stage 2 case list (`auto-sprint-policy.json` → `verify.stage2`). An agent P0 case with no device also holds the PR. The BrowserStack runner has no minutes (`regression-test-plan.md` § Stage 2).
- **Hard stops (unchanged):** boot-gate FAIL · external-state collision · security/code-review High · Tier-2 red · hook denial · unanticipated divergence. A BLOCKED product decision → `needs-decision`, drop the task, continue.
- **Device:** both platforms must be reachable at 3pm PT; the task boots the `qariah_pixel_7` emulator and an iPhone simulator itself when nothing is attached, and skips when it cannot. Every device command under `scripts/with-device-lock.sh`. **Teardown:** the run shuts down the emulator and simulator it booted (never one the owner had running) and removes its worktree after the merge.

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
- **Stage 3 soak → promote:** tester checklist + telemetry probes (`regression-test-plan.md` 3a–3c) → public beta / production. owner.
- **Reporter notification:** keyed on install source. A TestFlight or internal tester has the fix after L6; a Play-production reporter has nothing until the owner promotes. The store reply and the prod-close comment are the two channels today; email replies are deferred with the lane.
- **Learning:** retro + standing rule (CLAUDE.md), Step 6.5 regression flow, `triage-state.md` ledger.

### Side nodes

- **Graph meta-health:** `scripts/check-ci-health.mjs` (loop Step 4b) — failing workflows and stalled crons, surfaced never fixed.
- **Rollout watch:** loop Step 1.5 over `active-rollout.json`. Report-only. The iOS pause authority is per-rollout and currently retired (2026-09-04).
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
| 6 | `qariah-boot-gate-verify` text: local-first, BrowserStack fallback (flagged in `regression-test-plan.md`) | doc drift |
| 7 | Stage 2 fleet automation when App Automate has minutes | the BrowserStack runner is the only blocked gate; a fired trigger holds a policy-mode PR for the owner |

### Negative constraints

The graph will not: publish beyond internal TestFlight + Play internal · promote or change a production rollout · merge anything except a policy-mode auto-sprint PR with every gate green, no fired Stage 2 trigger and no P0 case `NOT RUN — no device` · draft code from an issue without a valid Evidence block · let a collector or template add `bug`/`crash`/`sentry` · post a review reply without the owner's numbers · close an issue or resolve a Sentry issue before the fix is in production (lifecycle close-on-fix on quiet machine lanes excepted) · use an LLM in the filing path · edit or re-run CI workflows (a new commit on its own draft is the only re-trigger) · automate Stage 2 or Stage 3 sign-off · send email or read a mailbox until the lane is built.

### Open questions

- Mailbox type for the email lane (Google Workspace vs consumer forwarder) — decides the fetch adapter.
- Reply policy for email (per-send permission vs scoped standing authorization).
- Whether a `needs-info` question that expires closes as not planned or stays `investigating`.

---

*Grounded in the live repo, 2026-09-07. Phase PRs: #380 (A), #381 (B), #383 (C), this doc (D).*
