---
name: qariah-post-sprint
description: Closes out a Qariah v2 sprint with fork-discipline. Cold-start safe — reads CLAUDE.md + HANDOFF.md first. Extends the standard post-sprint workflow with divergence-ledger maintenance, TECH_DEBT pruning, branding-conformance verification, carryover-handoff writeup, and a branch-driven beta publish to both TestFlight (iOS) and Google Play internal testing (Android). Use when the user says "close out the sprint", "wrap up the sprint", "post-sprint", "sprint is done", or "/qariah-post-sprint".
---

# Qariah v2 Post-Sprint Workflow

> **Standing rules to load first:** read `docs/operations/standing-rules/versioning-publishing.md`, `docs/operations/standing-rules/ios-build.md`, `docs/operations/standing-rules/android-build.md`, `docs/operations/standing-rules/verification-testing.md`, `docs/operations/standing-rules/oss-mirror.md`, `docs/operations/standing-rules/process-agents.md` before you start (CLAUDE.md, "Standing rules", says when each file applies).
>
> **Agent model:** Dispatch a build, archive, upload, device-run, CI-watch or read-back agent with the `qariah-runner` agent type (Sonnet). Use the default model for root-cause work, code review, design and new code (CLAUDE.md, "Always-on rules").
>
> **Machine limits (2026-11-15).** The Mac has 24 GB of memory. On 2026-11-15 at about 17:28Z the desktop app stopped because the Mac had no free memory: the process tree of the app used about 33 GB, with about 110 child processes (eight agents with Jest, Gradle daemons and simulators at the same time). The app window used less than 1 GB. Obey these limits in each step below:
> - Run a maximum of three agents at the same time.
> - Run Jest with `--maxWorkers=2`.
> - Run one native build at a time: one Gradle build or one xcodebuild, never two.
> - Run `./gradlew --stop` in `android/` after each Gradle build, when no other Gradle build runs (`pgrep -f GradleWrapperMain` finds none). `--stop` stops each daemon of that Gradle version, and the build of another session with it.
> - Shut down each emulator and simulator that no step uses. Do not shut down a device that the owner started.
> - Run `bash scripts/disk-floor.sh build` before the first native build, and `bash scripts/disk-floor.sh build-ios` before the iOS build that follows the Android build (issue #944). Below the build floor it deletes the regenerable output of idle trees (`scripts/disk-purge.mjs`). If it exits 1, stop the build. Step 16b gives the clean-up at close.

Run these steps **in order** to close out a sprint cleanly before the next kickoff. This skill is **cold-start safe**: invoking `/qariah-post-sprint` in a fresh session is sufficient — Step 0 bootstraps context.

The nine core steps (Steps 1–9) are defined **in full below** — a base post-sprint skill was once referenced at `~/.claude/skills/post-sprint/SKILL.md`, but that file is not present in this environment, so nothing is inherited from elsewhere; do not look for an external base file. Six Qariah additions (Step 0 + Steps 10–14 + Step 15) layer fork-discipline + release publishing + parallel-sprint coordination on top.

---

> **Train mode (Graph v2, since 2026-11-26).** The daily auto-sprint is now the release
> train (`qariah-sprint-run` → "Train mode"). Where this skill says **policy mode**, read
> **train mode**: the plan file is `planning/trains/<date>.md`, the branch is `train/<date>`,
> the tree is `../qariah-v2-train-<date>`, Step 0.6 adopts the change sets of
> `node scripts/train-plan.mjs` one at a time (a red change set is undone, and the train goes
> on), and Step 16 merges the train PR only when the train adopted a change set. A green
> train tags the commit it built `train-green/<date>`. A red train bisects and reverts
> (`qariah-sprint-run`, Train mode, step 7). The train writes no stories: the stories of the
> `scoped` and `actionable` buckets go to the scoped workers (Worker mode), which never run
> Steps 14 to 16.

## Step 0 — Cold-start context load

Before doing anything else, read these in full:

1. `~/claude/qariah-v2/CLAUDE.md` — operational doc, hard rules, current sprint summary.
2. `~/claude/qariah-v2/HANDOFF.md` — stable pointer to the per-sprint handoff at `planning/handoffs/handoff-sprint-{N}.md`. Follow the pointer.
3. `planning/sprint-{N}-plan.md` for the closing sprint — the acceptance criteria you're closing against.
4. **`planning/ACTIVE_SPRINTS.md`** — live manifest. Confirm this sprint's row is in `Closing` (you'll move it to `Closed` in Step 15) and note any other sprints still `Active` (informs the external-state HEAD-check in Step 14).

Also surface: `~/.claude/projects/-$(printf %s "${HOME#/}" | tr / -)-claude-qariah-v2/memory/MEMORY.md` (auto-loaded; skim the **Current state** section).

After this step, state in one sentence: which sprint is being closed, what landed vs. what didn't, any known blockers, and whether any other sprints are still in flight (those drive the external-state HEAD-check).

## Step 0.6 — Adopt the daily loop's drafted fixes

The daily triage fix-loop (`qariah-triage-loop`) opens **DRAFT PRs** for small stack-traced bugs — each already twice-reviewed (implementer + adversarial reviewer) and gate-passed (`tsc` · eslint · branding · URL-leak · one Pixel-3 release smoke), but **never merged by design**: they wait on the device/OEM verification a single loop run can't give (hard-rule #5 / #15). **A sprint's Tier-2 boot-gate IS that verification** — so a sprint is the natural place these land. This is the **only sanctioned path to merge the loop's work**; the loop never merges itself.

Convention to find them (all off `qariah-main`): label `remediation-drafted` **or** branch `qariah/fix-<slug>` / `qariah/triage-<slug>`, title `fix: … (refs #N)`. Match on either — the label historically landed on the ISSUE and not the PR, so a label-only query returned nothing (2026-09-07 dry run). Skip `qariah/repro-*` and every `ops/*` branch EXCEPT **`ops/triage-ledger-*`**.

> **Why ledger branches are adopted (owner decision, 2026-09-24).** `^ops/` used to exclude them wholesale, and this step is the ONLY sanctioned path for the loop's work to merge — the loop never merges, by hard rule. So a ledger PR was stranded by construction: four piled up between 09-13 and 09-24 (#419, #441, #454, #483), and #454 drifted into a conflict purely from waiting. They were consolidated into #487 and the exclude is now a negative lookahead. **Guard:** a ledger PR touches `docs/operations/triage-state.md` and nothing else (`adopt.ledgerOnlyPaths`). Check the file list before adopting on this pattern — an `ops/triage-ledger-*` branch carrying anything else is not a ledger PR and is not adopted here. A ledger PR is doc-only, but the required gates (`adopt.requiredWorkflows`) still run on it: `node scripts/local-pr-checks.mjs --pr=<n>` must be green, as for any draft.

```bash
gh pr list -R omar-zarka/qariah-v2 --state open \
  --json number,title,headRefName,url,labels,isDraft,mergeable,statusCheckRollup \
  -q '.[] | select((.labels|map(.name)|index("remediation-drafted")) or (.headRefName|test("^qariah/(fix|triage)-")) or (.headRefName|test("^ops/triage-ledger-")))'
```

- **Offline / none open / `gh` unauthenticated** → note "no loop-drafted PRs to adopt" and skip.
- **Kicked off via `/qariah-sprint-run`** → GATE 1 already surfaced these (kickoff Step 3.5) and the user approved which to adopt; adopt that set. Run standalone → default to adopting every draft that passes the confirm-review below, surfacing any judgment call.

**Precondition (all modes): the draft's checks are green and it is mergeable.** Run `node scripts/local-pr-checks.mjs --pr=<n>`; exit 0 means green and mergeable. It reads `gh pr view <n> --json mergeable,statusCheckRollup`. A failed check of a workflow in `adopt.advisoryWorkflows` (`docs/operations/auto-sprint-policy.json`) does not block. A draft with a failing check or a conflict is NOT adopted — the loop's Step 3.5 (CI follow-up) owns it. In policy mode this is mechanical; standalone, say which drafts were skipped and why.

For **each** open draft PR, a fast **confirm-and-adopt** pass (NOT a re-review from scratch — the loop already did root-cause + adversarial review):
- Does the fix still apply to current `qariah-main`, and is it **not superseded** by this sprint's own changes? (A sprint that touched the same file may have already fixed or conflicted with it.)
- Does the diff still look like a minimal, correct root-cause fix on a fresh read? Any hard-rule / divergence-drop concern the loop missed?

Then split:
- **Sound** → **merge its `qariah/fix-<slug>` branch into the sprint branch** (`git merge origin/qariah/fix-<slug>` — clean, both branched off `qariah-main`). It now rides the sprint's Tier-1 (Step 1), `/code-review` (Step 2), **Tier-2 release boot-gate (Step 5)**, and beta (Step 14). Note the adoption in the sprint plan + retro (`adopted #N via loop draft PR`).
- **Stale / superseded / wrong-on-closer-look** → do **not** merge. Comment on the draft PR why, and either leave it for a later sprint or close it as `not planned` if provably moot (mirror the loop's non-issue path + a `docs/operations/triage-state.md` ledger line). Never silently drop.

**Close-out (defer the mechanics to Steps 13–15):** the adopted commits land on `qariah-main` when the sprint PR merges. Add `Closes #N` for each adopted issue to the **sprint PR body** so the issues auto-close on merge, then close the now-redundant draft PRs referencing the sprint PR. If two adopted fixes or a fix + a sprint story overlap, resolve at merge like any conflict.

**Skip adoption entirely for a doc-only / RFC-only / ops-only sprint** — those owe no Tier-2 boot-gate, so they can't give the draft PRs the device verification that is the whole point. Leave the drafts for a sprint that runs the gate.

### Step 0.6b — Adopt the weekly upstream-sync PR (owner decision 2026-11-04)

The Upstream Steward (`.claude/routines/qariah-upstream-steward.md`, a cloud routine, Tuesday 06:00 UTC) makes the weekly sync PR ready: label `upstream-sync`, branch `chore/upstream-sync-<date>-<sha>`, a body with every conflict file and its resolution, the static gates green (`docs/operations/auto-sprint-policy.json` → `adopt.upstreamSync`). **An absorption merges only after a green verification beta on both platforms** — this step is that beta. Adopt it like a loop draft, with three differences:

1. **Alone.** A run that adopts a sync PR adopts no loop draft and picks up no issue (`adopt.upstreamSync.adoptAlone`). A red gate then names the absorption, not a mix. The loop drafts wait one day.
2. **Never when `needs-decision`.** A held sync (a conflict in a Qariah seam file — auth, user-state, branding, flags, catalog —, an Expo major change, or more than `maxConflictFiles` conflict files when that is a number; it is `null` since 2026-11-24) waits for the owner: the Steward filed the owner-queue item or the card line. Skip it and say so.
3. **A merge commit, never a squash** (`merge.method`): a squash severs the `upstream/develop` merge base and drops the build number. Step 16 already merges with `--merge`; this line is here so that nobody "fixes" it for a sync PR.
4. **Never when an open sprint PR already carries it** (2026-11-21, #1016). When the head commit of the sync PR is already in an open `auto/*` sprint PR (`git merge-base --is-ancestor <sync head> origin/<auto branch>`), the sync is riding that sprint PR, which waits for the owner (for example a P0 case with no device). Do not adopt it again: treat it as not adoptable, and go on with the loop drafts and the next scoped bundle as if no sync PR were open. Say so in the report (`sync #<n> rides #<sprint PR>, held`). Why: from 2026-11-17 to 2026-11-20 each run adopted #972 alone, held on ROT-04 in the same way, and shipped nothing else (#983, #990, #1016).

```bash
gh pr list -R omar-zarka/qariah-v2 --state open --label upstream-sync \
  --json number,title,headRefName,labels,isDraft,mergeable -q '.[] | select(.isDraft|not) | select((.labels|map(.name)|index("needs-decision"))|not)'
node scripts/local-pr-checks.mjs --pr=<n>
# rule 4: is the sync head already in an open auto/* sprint PR?
gh api 'repos/omar-zarka/qariah-v2/pulls?state=open&per_page=100' --jq '.[] | select(.head.ref|startswith("auto/")) | .head.ref' |
  while read b; do git fetch -q origin "$b" && git merge-base --is-ancestor <sync head sha> "origin/$b" && echo "rides $b"; done
```

Merge its branch into the sprint branch (`git merge --no-ff origin/chore/upstream-sync-<date>-<sha>`). It then rides Tier 1, `/code-review` (**ultra** for an absorption: Step 2), the Tier-2 release boot gate on both platforms, the agent cases of the mapped areas, and the internal beta. After the merge, run `node scripts/generate-version.js` and check the marketing version (an upstream tag can lower it), and grep for duplicate keys in the config object literals (a duplicate `homeRowConfig` key shipped a broken Listen tab once). The Release Auditor's "App commits since" table then shows the absorption. Record the adoption in the plan and the retro (`adopted upstream-sync <date> via #<n>`), and close the sync PR with a comment that names the sprint PR.

## Steps 1–9 — Core post-sprint workflow

These nine steps are the spine of every close-out, defined in full here (no external base skill is inherited — see the note above):

1. **Land remaining sprint work.** Confirm every task in `planning/sprint-{N}-tasks.md` is checked and committed (if the sprint ran through `qariah-sprint-execute`). Open the sprint PR (sprint branch → `qariah-main`) if not already open. Run **Tier 1 verification** (`docs/operations/verification-tiers.md`) before requesting review: full `npm run typecheck` (tsc with an 8 GB heap), `npm run test:ci`, `npm run lint`, the Step 12 branding grep, and `./scripts/check-url-leaks.sh` (Step 12b).
2. **Whole-branch code review.** Run **`/code-review`** on the branch diff. Use the **`ultra`** cloud variant for a large or risky sprint — an upstream absorption, a native-dep change, or anything touching auth / payments / external state (R2 / TestFlight / Play / QF). For a small focused sprint, `/code-review` at default effort (or a `feature-dev:code-reviewer` agent over the diff) is enough. This is the whole-branch sweep; per-task review already happened inside `qariah-sprint-execute` Step 3.
   - **Security pass (conditional).** If the branch touches `services/auth/`, secrets/tokens, signing/keystore config, external-state writes (R2 / TestFlight / Play / QF), the `qariah-media-proxy` Worker, or anything that lands in the public OSS mirror, ALSO run **`/security-review`** on the pending changes and treat its High findings as merge-blockers. Qariah handles QF OAuth (Hydra), R2 credentials, and signing keys with no other security gate — this conditional step *is* that gate.
3. **Implement review fixes.** Address every High/Medium finding from Step 2 (or justify a deliberate skip in the retro). Re-run the relevant Tier-0/Tier-1 checks after fixing. **Do not merge with an unaddressed High finding.**
4. **Mark sprint COMPLETE.** Tick the acceptance criteria in `planning/sprint-{N}-plan.md`; move this sprint's row to `Closing` in `planning/ACTIVE_SPRINTS.md`.
5. **Boot-gate verification — invoke `qariah-boot-gate-verify`** (the single source of truth for hard-rule #5). Pass `variant: debug` for the in-development check; pass **`variant: release, platforms: both`** again before publish — that release/both-platform run is the **Tier 2** gate in `docs/operations/verification-tiers.md`. The skill runs the `.maestro/flows/smoke/` suite (= regression-plan **Stage 1**) as its codified pass. Do NOT inline your own boot-gate procedure here. An `Overall: FAIL` from the sub-skill is a stop condition — fix the failure before any subsequent step. After the release/both run passes, run the other agent cases on the release build. The case steps are in `docs/operations/regression-test-plan.md` → "Case catalog".

   **The case source** (Step 6.6 uses the same one): the `**Test cases:**` lines in `planning/sprint-{N}-tasks.md`, and the Test cases section of `planning/sprint-{N}-plan.md` (it holds the adopted drafts). In policy mode, the source is the Test cases section of `planning/auto-sprints/<date>-plan.md`, plus the tasks file of the run when one exists.

   **Commands.** Android: get the serial from `adb devices`, then run `scripts/with-device-lock.sh --serial=<serial> --label="<what>" -- maestro test <flow or dir>`. iOS on the test iPhone (preferred when attached, Sprint 50): `scripts/iphone-device-test.sh --app <Qariah.app> <flow | dir | CASE-ID>…` (the device lock and WebDriverAgent are inside; a case id runs its flows or a device case script). iOS simulator: get the udid from `xcrun simctl list devices booted`, then run `maestro --device <udid> test <flow or dir>`. A case with no flow runs by its steps (`adb`, `scripts/iphone.sh`, `simctl`).
   - **Stage 1 agent cases that the smoke suite does not automate:** QP-05 on both platforms, and QP-08 on Android. Android QP-05: read `adb shell dumpsys media_session`. Android QP-08: run `regression/player/clear-cache-stops.yaml` and `regression/player/clear-cache-replay.yaml`, and read `dumpsys` after each (case catalog QP-08). iOS QP-05: `regression/player/play-pause.yaml` on the test iPhone (`scripts/iphone-device-test.sh QP-05`) or the simulator. On the test iPhone also run the iOS device cases QP-06, QP-07 and QP-08 (`scripts/iphone-device-test.sh QP-06 QP-07 QP-08`).
   - **The mapped agent cases:** each `agent` or `both` id in the case source that says `queued for Tier 2`, or that has no PASS on the release build yet. For `both`, run the agent part.
   - **Stage 2, when a risk trigger fires:** read the fired triggers in the plan's Test cases section. Check them again against the diff (`docs/operations/verification-tiers.md` → "When to run the full regression (Stage 2)"). Interactive sprint: run the `agent` cases, and the agent part of the `both` cases, of each area that a fired trigger adds. Start with the regression suite (`maestro test --include-tags=regression .maestro/`, both platforms; add `--exclude-tags=ios-only` on Android and `--exclude-tags=android-only` on iOS), then run the cases with no flow by their steps. **Policy mode runs this too** (`verify.stage2`), on the Pixel 3, the Galaxy A10s and the test iPhone. When the run cannot finish these cases inside its limits, write the rest as `NOT RUN — run limit`; the PR is held (Step 16). BrowserStack is out (owner, 2026-11-01).

   Write each result (id, platform, PASS, FAIL, `KNOWN` or `NOT RUN — <reason>`) into the retro (Step 7).
   **Policy mode: keep the evidence for the Release Auditor.** Append one JSON line for each result to `~/qariah-releases/evidence/auto-<date>/results.ndjson`: `{case, device, build, result, artifact}`. `artifact` is the path of a screenshot or a log in that directory. The Auditor samples these at random, and a PASS with no artifact is a failed claim. On each Android device, after you install the APK and before the flows run, record the installed build: `bash scripts/android-evidence-install.sh --serial=<serial> --device=<pixel3|a10s> --dir=<evidence dir>`. It writes `android-<device>-install.txt` (the `dumpsys package com.qariah.app` versionCode and versionName). Name the artifacts of that device `android-<device>-…`. Without the install file, a stale install can look like a PASS (#832). A non-zero exit means that the app is not installed: stop the device step.
   - A known flow fault (#219, #259; catalog rule R6) is `KNOWN`, not a FAIL. Then run the case by its steps, and record that result.
   - An agent P0 FAIL is a stop condition, like `Overall: FAIL`.
   - An agent P0 case whose device is absent (for example the Pixel 3 for PERF-01) is `NOT RUN — no device`. Name it in GATE 2. In policy mode, it also holds the PR (Step 16).
   - A case that changes a device setting does not run in a daily sprint: report `NOT RUN — weekly only` (catalog rule R8). It does not hold the PR.
   - For an agent P1 or P2 FAIL, add a TECH_DEBT row (Step 11) and name it in GATE 2. It does not block the beta.
6. **Device acceptance-criteria verification.** **Use a RELEASE build for any responsiveness / UX / "does this feel good" check on a physical device (hard-rule #15)** — a debug-over-Metro build runs 5–10× slower + thrashes memory and reads as "unusable" on older low-RAM devices even when the code is fine, so it is only a valid signal for *functional* acceptance (the thing works), never for performance. If you leave a build on a real device for the user to try, leave a release build (standalone, no Metro) unless they're actively iterating on uncommitted JS.
7. **Retrospective** at `planning/retro-sprint-{N}.md`. **Record which verification tier ran** (and the skip rationale if Tier 2 was skipped) per `docs/operations/verification-tiers.md`, with the case results from Step 5. **Also record whether the regression suite was extended** (Step 6.5) — which flows/catalog cases/probes were added or updated, or an explicit "no regression-suite change owed." Also record which owner case became an automated case, or why none could. **Also record the tests (2026-11-06):** the escaped defects of the sprint window (`scripts/escaped-defects.mjs`, Step 6.5) and the test or check each one got; each fix task's test or its `No test:` reason; and each feature task's test plan (`planning/test-plans/<task>.md`) with its PASS/FAIL counts. A sprint retro is per sprint; the weekly retro (`.claude/routines/qariah-weekly-retro.md`, `planning/retro-week-<YYYY>-W<WW>.md`) covers the pipeline itself.

### Step 6.5 — Regression-suite maintenance (keep the harness in step with the app)

The regression harness (`.maestro/flows/` + the case catalog in `docs/operations/regression-test-plan.md`) only stays a real safety net if it grows with the app. **After each sprint, ask: did this sprint add, change, or remove a user-facing feature / screen / flow, or flip a feature-flag that exposes a surface?**

- **Added / changed a surface** → add or update its **catalog case** in the area table (steps, pass result, Pri, Who, Maestro, When). Use the next free id of the area; never reuse a dropped id. Then add or update the matching Maestro flow when an agent can run the case. A **core happy-path** (launch/tab/browse/play/mushaf class) belongs in `flows/smoke/` and a `Stage 1` case (it runs every build); a **deeper or feature-specific** path belongs in a `flows/regression/*` suite and a `Stage 2` case. If the feature warrants field observability, add a **telemetry probe** too (the instrument-don't-gate posture: a watchdog/analytics event over a brittle gate) and a `Stage 3` case or a 3c exit criterion that reads it. If a new path does not match a row of the catalog's path table, add a row. **Verify the new/updated flow green now**, on the release build that Step 5 installed: `scripts/with-device-lock.sh --serial=<serial> --label="step-6.5" -- maestro test <flow>` on Android, and `maestro --device <udid> test <flow>` on iOS.
- **Removed / disabled a feature** → prune or move its flow + catalog case to the "out of scope (disabled flags)" section, so a red flow for a gone feature never blocks a build.
- **testID debt** → if a new flow had to fall back to point-taps / text selectors (see `.maestro/README.md`), file/append the `testID` follow-up so the flow can be made deterministic.
- **Shrink the owner time — every interactive sprint.** Skip this item in policy mode (the daily auto-sprint). Convert at least one `owner` case to an automated case when one can be converted. Pick a case whose steps need no physical touch, audio, lock screen or real account. Most often it is a check that an agent can drive with Maestro on the emulator, a simulator, or the test iPhone through the iPhone driver (Sprint 50: taps, system alerts, lock, Control Center, screen frames; `scripts/iphone/cases.mjs` holds the cases that YAML cannot express). Write the flow and run it green as in the first item. Then change the case's Who to `agent` (or `both`), and fill its Maestro column. Record the case id and the flow path in the retro. When no owner case can be converted, write the reason in the retro.
- **No user-facing surface changed** (infra / upstream-absorption / doc / ops-only sprint) → state "no regression-suite change owed" in the retro. Don't invent flows for a binary-identical tree. The owner-case conversion above still applies when an interactive sprint runs Tier 2.
- **Every escaped defect becomes a test or a check (2026-11-06).** Run `node scripts/escaped-defects.mjs --since=<the last sprint close date>`. Each issue it lists was first reported on a build that an audit had marked READY, or on a production build: a gate let it through. For each one, name the test or the check that would have caught it (a Jest assertion, a catalog case, a Maestro flow, a script check in `scripts/ci-local.mjs`, or an Auditor gate), add it in this sprint when the fix is in, and write the issue number next to it in the retro. When no test can catch it (a device-only or OEM-only fault), write why, and which telemetry probe reports it. The weekly retro (`.claude/routines/qariah-weekly-retro.md`) reads the same list, so an escape that is still open with no test shows up there.
- **Every adopted fix carries a test.** For each draft that Step 0.6 adopted, run `node scripts/check-fix-has-test.mjs --pr=<n>`. A draft that exits 1 (a fix with no test file and no `No test:` line) gets its test in this sprint, before the sprint PR becomes ready (`docs/operations/standing-rules/verification-testing.md`, 2026-11-06).

This is what makes the suite cover "all features over time" without anyone re-auditing the whole app each sprint — coverage accretes one sprint at a time at the moment the feature ships.

### Step 6.6 — The owner case list (GATE 2)

The owner runs the owner cases on the published beta. Give the owner only the cases for this sprint's changes — never the whole catalog. Make the list after Step 6.5, so that it uses the updated catalog:

1. Collect the case ids from the case source (Step 5).
2. Add the Stage 1 path, QP-00 to QP-12: about 25 min on the Android test phone, plus about 15 min on the iPhone (about 40 min in all). On the iPhone, skip QP-00 and QP-02: the iOS beta (`com.qariah.app.beta`) is a separate app, so it installs fresh.
3. For each risk trigger that fired (Step 5), add the `owner` and `both` cases of the areas it adds.
4. Keep only the cases whose Who is `owner`, `both`, or a split value with an owner part. Remove duplicates.
5. Find the build's QF environment. A build that is not from `qariah-main` uses QF prelive, and it is not the production candidate. For such a build, move each **RC only** case to a deferred list, "Run on the RC". Also move each case that the release test plan marks RC only. Do not put these cases in this build's owner list or in its time estimate, so the owner does not run them twice.
6. (Retired 2026-11-01: a fired trigger no longer gives a held list. Its agent cases run in Step 5.)
7. **Run every case that an agent can run, before the owner sees the list (owner rule, 2026-10-29).** Use the attached devices: the test iPhone (`scripts/iphone-device-test.sh`, `scripts/iphone.sh`), the Pixel (`adb`, Maestro), the simulators and emulators, and read-only API checks (for example STB-01 and STB-08 read Sentry, PostHog and Play vitals). A case marked `owner` in the catalog is still the agent's job when no part of it needs a person. Record each result (id, platform, PASS / FAIL / NOT RUN — reason) in the retro. Keep for the owner only the cases that need one of these:
   - a password or a real account (a QF sign-in, a v1 restore, a reflection published from the user's account);
   - a physical action on the owner's own device (an upgrade from the App Store app, a TestFlight install, a second phone);
   - a device that is not attached (for example a real iPad, an OEM phone);
   - a person's ears or eyes for a quality judgment (a stutter, a crackle, the look of the lock screen);
   - an agent tool limit that the case says (for example an iPad simulator in landscape: Maestro cannot drive it).
   Say beside each owner case why an agent cannot run it.
8. Estimate the owner time with the catalog rule ("Owner time estimate").

**Publish the owner list as a tester-guide Artifact, every time there are owner cases** (owner rule, 2026-10-29; a beta, a public beta or a release candidate). Model it on the 3718 guide (https://claude.ai/artifact/D6RraGszNEND76629VEDuZ): the build and how to install it, the set-up (accounts, headphones), one card per owner check with its steps and "Pass when", Pass / Fail / Skip and a note per device, saved for the team (the `db` and `user` capabilities), a "Copy results" fallback, the known issues each with its label (fix in the next build, fix later), and a list of what the agents already ran on our devices with the results. Give the link in GATE 2 and in the handoff.

Write the lists into the handoff (Step 13, "Owner test cases") in this form: `Owner test cases for <build>: QP-00 to QP-12, AUTH-01 (iOS), … — about <N> min. Run on the RC: UPG-05, …`. In policy mode, also write the ids to `ownerCases` in `build/auto-sprint-last.json` (Step 14b, item 5). Owner cases never block the beta upload. A production promotion needs them, and the "Run on the RC" lists too (`regression-test-plan.md` → "Production promotion gate").

### Step 6.7 — The release notes and their screenshot (owner sign-off, every sprint)

Every sprint writes release notes, and the owner signs off the screen that users see (owner rule, 2026-10-30). The model is the TestFlight "What to Test" screen of 3.2.2 (3747): a short list of what changed for the user, then one line that says how to send feedback.

1. **Write the notes.** Write 3 to 6 lines in the user's words. Do not use TECH_DEBT ids, issue numbers or code names. Use the same text in each place below:
   - **In the app:** a new entry at the top of `data/changelog.json` (`version`, `releaseDate`, `title`, `highlights`, `fullChangelog`; `data/__tests__/changelog.test.ts` checks the shape). Make the last highlight the feedback pointer: the title "Tell us what you think", and the text "Send feedback in Settings › Feedback › Help & Support." Use the labels that the Settings screen shows.
   - **TestFlight "What to Test"** (every beta): end with "Please send feedback from TestFlight (take a screenshot, then tap Share Beta Feedback) and say what you did and what you saw."
   - **App Store "What's New" and Play "What's new"** (a production release): end with the Settings feedback line.
2. **Take the screenshots on the release build** that Step 5 installed. On the test iPhone and on the Pixel, open the release-notes screen as a user meets it after the update (the What's New sheet, the update pages when the build has them), and also Settings › What's New. Use `scripts/iphone.sh screenshot` and `adb exec-out screencap -p`. Check each screen in English and in Arabic.
3. **Put them in the tester-guide Artifact** (Step 6.6) as its first card, "Release notes: sign off": the screenshots, the TestFlight text and the store text, with Approve / Change and a note. When there are no owner cases, publish the Artifact with this card only. Give the link in GATE 2.
4. **The gate.** An internal beta does not wait for the sign-off. A public beta or a production upload waits for "Approve". When the owner asks for a change, change the text, take the screenshots again and update the Artifact.
5. **Say what users will see.** The What's New sheet opens by itself only after a minor or major version change, and only for an entry at or below the app version (TECH_DEBT #390). Read the version that the build gets (`node scripts/generate-version.js`). When the sheet will not open by itself, say so in GATE 2: users then see the notes only in Settings › What's New.
8. **Update CLAUDE.md — rotation discipline (2026-07-19; changed 2026-11-08).** Prepend the new dated entry under `## Last updated`, then:
   - Fold the sprint's new standing rules into the right theme FILE in `docs/operations/standing-rules/` (the index is in "Standing rules" of CLAUDE.md) — dedupe against what's already there (extend an existing rule rather than adding a near-duplicate). The theme file is the canonical home; the dated entry may still narrate them. A rule that every session needs on every task goes in the "Always-on rules" list of CLAUDE.md instead (keep that list to about 12 rules).
   - Keep only the **newest** dated entry in full in CLAUDE.md: move the now-older entry, verbatim, to `docs/operations/claude-md-history.md` ("Last updated: older entries"), after verifying its rules made it into a theme file. When that file holds more than 3 older entries, collapse the oldest into a one-liner under **"Dated history (collapsed)"** (date — title + PR — outcome clause — pointer to retro/handoff).
   CLAUDE.md loads into every session and every subagent — narrative belongs in `planning/retro-*` + `planning/handoffs/*`, not here.
9. **Update memory + compact session — single-home rule (2026-07-19).** Memory (`~/.claude/projects/-$(printf %s "${HOME#/}" | tr / -)-claude-qariah-v2/memory/` — derive the folder from `$HOME`, never write it as a literal) holds a sprint's close record ONLY while its PR is unmerged: ONE line in `MEMORY.md` "Current state" + the verbatim record in `project_sprint_state.md`. When any sprint PR merges to `qariah-main`, DELETE its memory section + index line (CLAUDE.md's entry takes over) — prune any previously-merged sprints you notice while here. Never mirror CLAUDE.md-owned content (hard rules, fork/branding discipline, upstream posture, strategy) into memory.

---

## Step 10 — Divergence-ledger update

Open `~/claude/qariah-v2/DIVERGENCE_LEDGER.md`.

For each new divergence introduced this sprint:
- Add a row with: Area, Divergence, Reason, Upstream-able? (✅ / ⚠️ / ❌), Status, Sprint number.
- For "Upstream-able? = ✅" rows: queue the upstream PR. If the multi-tenant refactor is straightforward, draft the PR before closing the sprint.
- For "Upstream-able? = ⚠️ Partial" rows: separate the upstream-able piece from the Qariah-specific piece. PR the upstream piece; document the Qariah-specific piece for future revisit.
- For "Upstream-able? = ❌" rows: confirm with maintainer alignment that the divergence is genuinely Qariah-only-forever.

**When an upstream PR is an RFC PR**, use the `qariah-rfc-author` skill to write it. The rules are in `CONTRIBUTING-QARIAH.md` § "Write upstream RFCs".

For divergences *removed* this sprint (because Bayaan upstreamed equivalent functionality, or because the divergence is no longer needed):
- Update the row's status to "Resolved" with a one-line note on what closed it.
- Or remove the row entirely if it's no longer informative.

Cross-reference: any new file in `services/auth/`, `services/userState/`, `assets/data/catalog.json`, `config/branding.{js,d.ts}`, or `config/featureFlags.ts` is by definition a divergence and needs a ledger row.

## Step 11 — TECH_DEBT pruning + new-row capture

`TECH_DEBT.md` holds only OPEN / PLANNED / IN PROGRESS / REPORTED / PARTIAL rows; resolved rows live in `TECH_DEBT_ARCHIVE.md` (same section headings, permanent ids). Two passes:

**Pass A — Close out rows this sprint resolved.**
- For each row referenced in the sprint plan or retro as "RESOLVED" / "CLOSED": stamp its `RESOLVED Sprint N (SX.Y)` disposition (commit SHA, PR #, or sprint #), then **MOVE the whole row from `TECH_DEBT.md` to `TECH_DEBT_ARCHIVE.md`** under its same section heading (create the section in the archive if it's the first close there). Don't delete it — the archive is the audit trail. Only move genuinely-resolved / merged / formally-accepted rows; leave `REPORTED` / `PARTIAL` / `IN PROGRESS` in `TECH_DEBT.md`.
- Spot-check by scanning the sprint's commit messages + retro for `TECH_DEBT #N` mentions — historically a few get closed in passing without being scoped.

**Pass B — Capture new rows discovered mid-sprint.**
- Walk the sprint's retro "Deferred / new debt" notes.
- Walk the sprint plan's "Deferred to Sprint N+1" list.
- For each new finding: add a row with #N, Title, Why-it-matters (1 sentence), Fix path (rough), Owner-input-required? (Y/N), Bucket (per kickoff skill's A/B/C framework — A=autonomous, B=lifecycle, C=defer).

The Bucket field is what the next sprint's kickoff Step 3 reads to triage. Keeping it accurate here is what makes the kickoff loop tight.

## Step 12 — Branding-conformance pre-flight

Run the branding-conformance check locally before the merge:

```bash
# Run it in the sprint worktree. CI runs the same script (Sprint 46).
bash scripts/check-branding.sh
```

It runs two checks: the JS/TS brand-string scan, and the native check
(`scripts/check-native-branding.mjs`) for user-visible "Bayaan" text in
Swift, Kotlin, XML and String Catalogs under `modules/` and `targets/`.

If matches appear:
- Move the string to `config/branding.{js,d.ts}` and read from there at the call site.
- If the call site can't reasonably read from config (e.g., it's an i18n key, a translation, or a comment referencing a fact about Bayaan): add the file path (or the path and the line pattern) to the allowlist in `scripts/check-branding.sh` and document the exception in the divergence ledger.
- For a native hit: read the name at runtime, override the text through an RFC-021 seam (a String Catalog entry, an app resource of the same name), or add a documented runtime fallback to `scripts/check-native-branding.mjs`.

CI catches this on the PR but running it locally avoids a retry.

### Step 12b — Storage-origin URL-leak check

The public mirror (`Qariah/mobile-app`) must ship **zero** real storage-origin URLs — runtime catalog/CDN/migration URLs come from `EXPO_PUBLIC_*` env vars (`.env.local` real, `.env.example` placeholder), never source. `scripts/publish-to-public.sh` enforces this, but its final redaction pass is a **silent safety net**: a hardcoded R2 URL that crept into app source during the sprint gets quietly rewritten to `cdn.example.com` at publish, **not flagged**. That hides the mistake instead of fixing it — the next sprint inherits a source file that disagrees with the env-var contract.

Run the dedicated guard to surface any such leak at close-out, while it's still a one-line fix:

```bash
cd ~/claude/qariah-v2
./scripts/check-url-leaks.sh
```

It scans exactly the files that **survive** `publish-to-public.sh` (all tracked + untracked source minus `planning/` + `.claude/` + workspace `.md` + the real catalog/fallback/timestamp data + any `scripts/` file that touches a storage/infra token) for the storage-origin tokens (`qariah-storage`, `qariah-audio`, `*.r2.dev`, the CF account-id + public-bucket fragments). Exit 0 = clean; exit 1 = leak, with the offending lines printed.

If it flags a line:
- **App/runtime source** (`config/`, `services/`, `components/`, `app/`, `hooks/`, `store/`, `utils/`, etc.): move the URL to an `EXPO_PUBLIC_*` env var — add the real value to `.env.local` and a `cdn.example.com` / `your-*-bucket` placeholder to `.env.example`, then read `process.env.EXPO_PUBLIC_*` at the call site.
- **Doc/example text** (`docs/`, RFCs, READMEs that survive publish): replace the real host with a `cdn.example.com` / `your-*-bucket` placeholder in place.
- **Genuinely-internal tooling that should never ship**: if it's an ops script, make sure it actually carries a `SCRIPT_OPS_TOKENS` marker so `publish-to-public.sh` strips it (and `check-url-leaks.sh` excludes it) — otherwise move it under `planning/` or `scripts/oss-placeholders/`.

`check-url-leaks.sh` is fast and local-only (no clone/push). The **authoritative all-history gate** is still `scripts/publish-to-public.sh --dry-run`, which clones the pushed `qariah-main`, strips + redacts, and aborts if any token survives across the entire rewritten history. Run the dry-run after this sprint's commits are pushed (and always before an actual publish) — `check-url-leaks.sh` is the cheap pre-flight that keeps the dry-run from being the first place you learn about a leak. The token sets + strip lists in the two scripts are intentionally mirrored; if you change one, change the other.

### Step 12c — Privacy impact check (every sprint)

The privacy policy must say what the app does. The policy is `planning/legal/privacy-policy-PUBLISH.md` (the annotated copy is `privacy-policy.md`). It is live at qariah.org/privacy, and its source is the private repo `Qariah/qariah-landingpage` → `client/src/pages/privacy.tsx`. The "Last updated" line is in `client/src/locales/{en,ar,fr,id}.ts`. Sprint 48 added notifications without a policy change (found 2026-10-21; fixed in Qariah/qariah-landingpage#5).

Read the sprint plan, then the diff of the files that change data or permissions:

```bash
git diff --stat qariah-main...HEAD -- app.config.js package.json ios/*/Info.plist ios/*/PrivacyInfo.xcprivacy \
  android/app/src/main/AndroidManifest.xml services/analytics/ config/featureFlags.ts
```

There is a privacy impact when the sprint adds any of these:
- a permission, or a new use of a permission that the app already has (a usage string, a `uses-permission` line, a new runtime request);
- a new kind of data that leaves the device, a new analytics event family, or an experiment that puts users in groups;
- a new third-party service or SDK, a background job, or data shared outside the app (an App Group, a widget, an extension);
- a new place where user content becomes public.

When there is an impact:
1. Update both files in `planning/legal/` in the sprint PR. Keep the style of the policy: plain words, short paragraphs.
2. Open a PR in `Qariah/qariah-landingpage` with the same text and the new "Last updated" date in all four locales. Follow that repo's `CLAUDE.md`: `npm run build` must pass, and never push to `main`. Do not merge it: a merge deploys qariah.org. The owner reads it on the Cloudflare preview URL and merges it.
3. Put the site PR in the GATE 2 owner list. It must be live before the change reaches a public beta or production.
4. A new SDK or a new required-reason API also needs `ios/Qariah/PrivacyInfo.xcprivacy`. A new kind of data that leaves the device also needs the App Store privacy label (App Store Connect → App Privacy) and the Play Data safety form. Both are owner items.

Change the terms of service (`planning/legal/terms-of-service.md`, qariah.org/terms) only when the sprint changes what users may do or what Qariah provides: accounts, payments, or user content. Write the result in the retro, one line: "Privacy impact: none" or "Privacy impact: <what>, site PR <link>".

## Step 13 — Carryover handoff writeup

Write the per-sprint handoff at `~/claude/qariah-v2/planning/handoffs/handoff-sprint-{N}.md`. This is what the next sprint's kickoff Step 0 reads first — it must be self-sufficient for a cold-start session.

Required sections:
- **Headline** — one sentence: what closed, what didn't.
- **What landed** — PR links, commit count, file-diff stats.
- **What didn't land** — partial scope + why (blocker, deferred, deprioritized).
- **Deferred to Sprint N+1** — the explicit pickup list. Bullet per item with enough context to act cold. **This is the primary input to the next kickoff.** Cross-ref TECH_DEBT row #s + the rationale.
- **New standing rules** — anything worth promoting into CLAUDE.md hard-rules.
- **Boot-gate result** — iOS + Android verification record, with the Step 5 case results.
- **Owner test cases** — the Step 6.6 lists: the owner case ids with the time estimate, the "Run on the RC" list, and (policy mode) each case that Step 5 wrote as `NOT RUN`.
- **TestFlight build** — if applicable, build number + delivery UUID + bundle ID variant (prod vs `.beta`).

Then update `HANDOFF.md` to point at the new per-sprint file (one-line edit).

## Step 14 — Beta publish: TestFlight (iOS) + Play internal testing (Android)

Both platform archive scripts pick their variant from the **current git branch** — sprint branch → beta, `qariah-main` → prod. The standard sprint-close cadence publishes a **beta on both platforms** from the sprint branch.

### iOS — `scripts/ios-archive.sh --upload`

- On `qariah-main` → **prod** (bundle id `com.qariah.app`, QF production env). Ships to App Store reviewers + the prod TestFlight tester groups.
- On any other branch / detached HEAD → **beta** (bundle id `com.qariah.app.beta`, QF prelive env). Ships side-by-side with the App Store production app via the beta tester group.
- `--beta` / `--prod` override the auto-detection; `-y` skips the confirmation prompt (use sparingly).
- **Auto-uploads** to TestFlight via `altool`.

### Android — `scripts/android-archive.sh --upload=internal`

- On `qariah-main` → **QF production** env. On any other branch → **QF prelive**.
- applicationId is **always `com.qariah.app`** — there is no `.beta` bundle-id variant on Android. Google Play's **internal testing track** is the beta channel (same app listing, separate track), not a separate app.
- `--prod` / `--prelive` override the auto-detection.
- Produces a signed AAB at `android/app/build/outputs/bundle/release/app-release.aab` (signed with the upload keystore) plus the APK.
- **Upload is automated.** `--upload=<internal|alpha|beta>` implies `--bundle` and hands the AAB to `scripts/android-upload-play.sh --track=<track>` (Play Developer API v3: edit → upload → track → commit, with the `changesNotSentForReview` retry). It needs the service-account JSON at `GOOGLE_PLAY_SERVICE_ACCOUNT_JSON` (default `~/.android/play-service-account.json`, Release-manager role). The script appends `build/last-play-upload.ndjson`. An `alpha`/`beta`/`production` release goes out only after Play review; a draft goes out only when a person rolls it out. On any track, internal included, a non-draft API commit can land without a review submission (handoffs S38–S42). The script then prints a red "NOT in review" warning, and the owner must click "Send for review" in the Console (S29 rule #6). *(This paragraph replaced the stale "upload is manual" note on 2026-09-07 — the API path had existed since #50.)*

### The cadence runs Step 14 in two moments

1. **Before merging the sprint PR — beta on both platforms.** Sprint branch is checked out. `ios-archive.sh --upload` ships an iOS beta to TestFlight; `android-archive.sh --bundle` builds the AAB → upload to Play internal testing. The beta is what shakes out P0 issues the boot-gate + emulator pass missed.
2. **Sometime after the sprint PR merges — prod publish.** Follow `docs/operations/regression-test-plan.md` → "Production promotion gate" for the test steps: Stage 1 and the Stage 2 P0/P1 cases on the candidate, the RC-only cases, the "Run on the RC" lists of the sprint handoffs, the soak, then the Stage 3 exit criteria. The promotion is the owner's decision. When the previous sprint's beta has been tester-validated (typically the next sprint's close, timing at user discretion), checkout `qariah-main` and run both scripts again — `ios-archive.sh --upload` (prod TestFlight) and `android-archive.sh --bundle` (QF-prod AAB for the Play production track). The two builds usually share the same SHA (Qariah's 1-day sprint cadence means main HEAD = beta SHA at most promote moments); if main has advanced since the beta shipped, prod will include commits that did not go through a beta cycle — call that out before confirming.

Pre-checks (apply to both beta and prod runs, both platforms):
- Step 5 boot-gate (iOS + Android) is GREEN — confirm by re-invoking `qariah-boot-gate-verify` with `variant: release` against the publish-target SHA. **Do not proceed if `Overall: FAIL`.**
- `scripts/verify-version-sync.js` is clean (both scripts run `--fix` themselves; verify the working tree afterward).
- **versionCode / build-number monotonicity.** TestFlight rejects an iOS build whose build number ≤ a prior upload for the same marketing version; Play rejects an Android AAB whose `versionCode` ≤ any prior upload. Both derive from `git rev-list --count HEAD`. After a squash-merge the count can drop — bump the marketing version (iOS) or confirm the Play versionCode is still above the last Play upload before uploading.
- `xcodebuild -downloadPlatform iOS` has been run if Xcode was recently auto-updated (avoids "platform not installed" mid-archive — Sprint 13 retro).
- **A sprint that changes row config, layout, labels or section visibility installs the release build and compares a screenshot of each changed screen with the pre-sprint screenshot of that screen** (TECH_DEBT #92).
- ~10 GB free disk for the iOS archive + IPA + symbols.
- `.env.local` exists with the credentials the chosen variant needs: `EXPO_PUBLIC_QF_*` for beta, `QF_PROD_CLIENT_ID` + `QF_PROD_SECRET` for prod (both scripts hard-fail on prod runs without them); `QARIAH_UPLOAD_STORE_PASSWORD` / `_KEY_PASSWORD` for Android signing.
- `ios/ExportOptions.plist` (prod) or `ios/ExportOptions.beta.plist` (beta) exists at repo root.
- **External-state HEAD-check (parallel-sprint coordination).** Read `planning/ACTIVE_SPRINTS.md`. If any other sprint is `Active` or `Closing` with overlapping external-state-write claims (TestFlight / Play bundle variant, R2 catalog prefixes, ops-console operations, upstream PR targets):
  - Fetch + verify `qariah-main` HEAD matches the base this branch was cut from (or has only advanced with non-overlapping changes).
  - If a parallel sprint pushed to the overlapping external state since this sprint branched, **abort and surface to the user.** R2 / TestFlight / Play writes are last-writer-wins; pushing now will clobber the parallel sprint's state. Recovery: rebase on the parallel sprint's HEAD, re-verify boot-gate, then retry.
  - This rule exists because Sprint 19 main and the Sprint 19 off-sprint patch both pushed to the live R2 catalog within a ~30-min window, leaving R2 inconsistent until the next 3-way merge. Git was clean; R2 was not.

Publish:

```bash
cd ~/claude/qariah-v2
./scripts/ios-archive.sh --upload              # iOS → TestFlight (auto-upload; beta variant off a sprint branch)
./scripts/android-archive.sh --upload=internal # Android → signed AAB → Play internal track (via android-upload-play.sh)
```

`ios-archive.sh` prints the resolved variant + bundle id + branch + reason, then prompts for confirmation before uploading. **Do NOT run broad `pkill -f 'expo'` patterns while the iOS upload is in flight** (CLAUDE.md hard-rule #12 — `altool` is a child of the expo process tree on some configurations and broad kills can silently abort the upload mid-`UPLOAD_COMPLETE`-wait).

**The archive-commit check (after both uploads, before the merge).** A commit after the archive can change the app, and then the beta does not contain the sprint PR (TECH_DEBT #92: the Sprint 26 build was 9 minutes older than its close-out commit). Run this from the sprint checkout, after both uploads and before Step 16:

```bash
HEAD_SHA="$(git rev-parse HEAD)"
MAIN="$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")"
last_row() { tail -n 1 "$1" 2>/dev/null | node -e 'try { const r = JSON.parse(require("fs").readFileSync(0, "utf8")); console.log(r.sha, r.build || r.versionCode) } catch { console.log("none none") }'; }
for ROW in "$MAIN/build/testflight-uploads.ndjson" "$(git rev-parse --show-toplevel)/build/last-play-upload.ndjson"; do
  read -r SHA BUILD <<<"$(last_row "$ROW")"
  if [ "$SHA" = "$HEAD_SHA" ]; then echo "OK      build $BUILD is HEAD ($ROW)"
  elif ! git cat-file -e "$SHA^{commit}" 2>/dev/null; then echo "REBUILD build $BUILD: '$SHA' is not a commit ($ROW)"
  elif git diff --name-only "$SHA" HEAD | grep -Ev '^(planning|docs)/|\.md$'; then echo "REBUILD build $BUILD: the files above changed after $SHA ($ROW)"
  else echo "OK      build $BUILD: only planning/, docs/ and *.md changed after $SHA ($ROW)"
  fi
done
```

- `ios-archive.sh` writes its row in the `build/` directory of the main checkout. `android-upload-play.sh` writes its row in the `build/` directory of the checkout that ran it. The two paths above follow that.
- Each row must be the row of this run. Compare `BUILD` with the build number and the versionCode that you recorded for Step 13. Another run on the Mac can add a later row.
- `OK` on both lines: go on to Step 14b.
- A `REBUILD` line: archive and upload again on that platform from HEAD, then run the check again. When `git diff --name-only <sha> HEAD` names a file outside `planning/`, `docs/` and `*.md`, the build does not contain HEAD. A missing or unreadable row also gives `REBUILD`.

After publishing, record in Step 13's handoff (per platform):
- Build number / versionCode (`git rev-list --count HEAD` at archive time)
- Marketing version (from the git tag via `generate-version.js`)
- iOS: Delivery UUID (from altool output, format `XXXXXXXX-XXXX-XXXX-XXXX-XXXXXXXXXXXX`) + bundle id (`com.qariah.app.beta` / `com.qariah.app`)
- Android: AAB path + the Play track it was uploaded to (internal testing / production)
- SHA archived from (for prod runs, note whether main HEAD matched the validated beta's SHA or advanced past it)

`ios-archive.sh` writes `build/last-beta-build.json` or `build/last-prod-build.json` and appends to `build/testflight-uploads.ndjson` — audit trail (gitignored, lives in main repo's `build/`).

**Skip this step if:**
- The sprint was doc-only / RFC-only / ops-console only (no app-side changes).
- Boot-gate failed (fix that first; a beta publish without boot-gate is banned).
- The user has explicitly deferred the publish for this sprint (record the deferral in the handoff's publish section).
- For the prod-from-main case: the previous sprint's beta hasn't soaked long enough OR has known issues that shouldn't graduate. Record the reason.

If skipped, note in the handoff so the next sprint's kickoff knows whether to pick up the publish.

## Step 14b — Stamp what this build fixed (closes the feedback loop)

Run right after both uploads succeed, using the build number from Step 14. Without this step
nothing downstream knows which build carries which fix: `triage-lifecycle.mjs` cannot
`close-on-fix`, `prod-close.mjs` cannot close issues at production, and the rollout watch
measures the wrong build (the 1718 omission on 2026-08-16).

1. **Stamp the issues.** One command reads every `Refs #n` / `Fixes #n` / `Closes #n` in
   the adopted draft PRs (Step 0.6) and the sprint PR, bodies and commit messages. It adds
   `fixed-in:<build>` (the lower build wins when one exists), creates the label when absent,
   and posts one comment per issue. Add each pickup story's `#ref` with `--issues`. An
   incident group issue (for example #187) expands to its open members; `--match=<regex>`
   narrows them. Add `--flag=<posthog-key>` when the fix ships off behind a flag.
   ```bash
   node scripts/stamp-fixed-in.mjs --build=<build> --pr=<sprint-pr> --pr=<draft-n>... --issues=<refs>        # dry run first
   node scripts/stamp-fixed-in.mjs --build=<build> --pr=<sprint-pr> --pr=<draft-n>... --issues=<refs> --apply
   ```
   `prod-close.mjs` keys on the label at production time.

   **Policy mode: run the dry run only.** Do not run `--apply` here. Write the exact `--apply`
   command to `stampCommand` in `build/auto-sprint-last.json` (item 5). Step 16 runs it after the
   merge. Reason: Step 16 can hold the PR, and a stamped issue leaves the loop's open work while
   `qariah-main` does not have the fix yet.
2. **Ledger.** Append one line per issue under `## Fixed in build` in
   `docs/operations/triage-state.md`: `` - #n — fixed-in:<build> — <one-line what> (PR #<sprint-pr>) ``.
   The lifecycle pass closes the issue once its signal is quiet on builds ≥ that number
   (not a `behind-flag:` issue — only `prod-close.mjs` closes those).
3. **Check.** `node scripts/daily-card.mjs --release-watch` must not name this build as
   "no issue says it fixes anything". In policy mode, run this check after Step 16 applies the
   stamp; a held PR has no stamp yet, so the check names the build until the merge. When the build truly fixes nothing, say so in the handoff.
4. **Rollout watch.** Add `<build>` to `engagement.buildsToWatch` in
   `docs/operations/active-rollout.json` (a JSON edit; keep the array sorted). Standing rule:
   a new build joins `buildsToWatch` the day it ships.
5. **Audit.** Write `build/auto-sprint-last.json` (gitignored):
   `{date, branch, sprintPr, builds:{ios,android}, deliveryUuid, playTrack, fixed:[n…], adopted:[pr…], held:[{n,question}], ownerCases:{owner:[id…], runOnRc:[id…], notRun:[id…]}, stampCommand, merged:false, mergeBlockedBy}`.
   The daily card's `SHIPPED` section reads it; Step 16 flips `merged` or sets `mergeBlockedBy`. `ownerCases` holds the Step 6.6 lists. `scripts/daily-card.mjs` does not print them yet, so the run prints them under the card (`qariah-sprint-run`, policy mode).
6. Commit the ledger + rollout JSON on the sprint branch (they ride the sprint PR).

## Step 15 — Close the sprint in `ACTIVE_SPRINTS.md`

Move this sprint's row from `Closing` to `Closed (last 30 days)` in `planning/ACTIVE_SPRINTS.md`. Fill in the final TestFlight beta build number + Delivery UUID (from Step 14) or note the skip reason.

Prune any `Closed` rows older than 30 days at the bottom of the file — they're useful for cross-reference during nearby sprints, but stale beyond that.

Commit the manifest update as part of the close-out PR or as a follow-on commit to `qariah-main`. The next kickoff reads this file as part of its Step 0; an out-of-date manifest defeats the whole coordination loop.

## Step 16 — Merge the sprint PR (POLICY MODE ONLY)

Only when `qariah-sprint-run` is in policy mode (the daily auto-sprint). Standalone sprints
keep the human merge. `docs/operations/auto-sprint-policy.json` → `merge.requiresAll` is the
checklist; every item must be true, in this order, before the merge:

1. Tier 1 green (Step 1) · 2. `/code-review` with no High (Step 2–3) · 3. Tier-2 release
boot-gate `Overall: PASS` on both platforms (Step 5) · 4. iOS upload succeeded · 5. Android
upload succeeded (Step 14) · 6. no hard-stop fired during the run · 7. every agent case of a
fired Stage 2 risk trigger ran (Step 5) · 8. no agent P0 case is `NOT RUN — no device` (Step 5).

Items 7 and 8 hold the PR for the owner; they are not failures. Set `mergeBlockedBy` in
`build/auto-sprint-last.json` to `Stage 2 not finished (<triggers>)` or `P0 not run — no device
(<ids>)`, so the card's `SHIPPED` line names the reason. The Step 6.6 lists go to the owner.

```bash
gh pr merge <sprint-pr> -R omar-zarka/qariah-v2 --merge --delete-branch   # NEVER --squash: the build number is the commit count
git -C ~/claude/qariah-v2 worktree remove ../qariah-v2-auto-<date>
```

Then run the Step 14b stamp: the `stampCommand` from `build/auto-sprint-last.json` (it ends in
`--apply`). A second run is safe: the script keeps the lower build, and it finds its comment
marker and posts nothing. Then set `merged: true` in `build/auto-sprint-last.json`, remove
`.claude/.autonomous-run`, and print the card. **Any unmet item → do not merge.** Leave the PR open, keep the marker off,
and write the unmet item into the card's `SHIPPED` section (`merged: no — <reason>`). Do not
run `stampCommand`: print it under the card, so the owner runs it after a hand merge. The
owner merges by hand or the next day's run re-adopts nothing (the sprint PR is not a draft, so
it is not re-adopted) — say so.

## Step 16b — Clean up the build output (every sprint, merged or held)

The sessions on this Mac share one disk. The daily auto-sprint held at its disk floor on 2026-11-10, 11-11, 11-13 and 11-14 (PR #943: 21 GB free after the purge), so 0 of the 26 scoped backlog issues closed. The space was build output that a build or an install makes again: `node_modules` (9.5 GB), `android/app/build` (4.4 GB) and `ios/Pods` (1.4 GB) of a held tree, the installs of idle worktrees and agent folders, and lab APKs. Do these steps at close:

1. Delete the build output of the sprint tree. The store builds stay: `android-archive.sh` keeps the APK and `qariah-ios-archive.sh` keeps the IPA in `~/qariah-releases`, and Step 5 keeps the evidence in `~/qariah-releases/evidence/`. Run `node scripts/disk-purge.mjs --own-build-output=<sprint tree> --dry-run` and read the list. Then run the same command without `--dry-run`. It moves each file with no copy that a build cannot make again the same (the AAB, the R8 mapping, the native debug symbols) to `~/qariah-releases/saved-builds/<tree>/` before the delete. In policy mode, `run-end.sh autoSprint` does this step.
2. Make sure that each agent of the sprint deleted its own installs and build output when it finished (`qariah-sprint-execute` Step 3 tells it to). Remove a merged agent worktree at once: `git worktree remove <path>`.
3. Run `./gradlew --stop` in `android/` after the last Gradle build, when no other Gradle build runs (`pgrep -f GradleWrapperMain` finds none).
4. Shut down each emulator and simulator that the sprint started.
5. Write the free GB (`df -h "$HOME"`) in the retro (Step 7) and in the handoff (Step 13).

Do not delete a tree or a folder of another session by hand. `scripts/disk-floor.sh build` runs `scripts/disk-purge.mjs` below the floor: it deletes only the regenerable output of idle trees, with the rules in its header. `node scripts/disk-purge.mjs --dry-run` shows what it would delete.

---

## After GATE 2 — a public-beta or production release (owner-triggered, never in a sprint run)

**A public beta on the autonomous path needs no session.** The Release Auditor posts READY, Omar replies on the Daily card, and the Promoter does steps 1 to 5 (`qariah-release-auditor`, `qariah-promoter`). **Production is weekly with no session (Graph v2, D5 A, 2026-11-26):** the Promoter starts the ramp of the last public beta with a READY audit and seven clean days, unless Omar replied `hold prod` (`qariah-promoter`, "Weekly production"). The steps below stay the procedure for a release that a person runs.

A sprint ends at the internal betas. When the owner promotes a build to the public beta (`scripts/ios-archive.sh --upload --public-beta`, the TestFlight group "Public Beta") or to production, do these steps for that release. The `qariah-publish-guard` hook blocks `--public-beta` and `--prod` in an autonomous run.

1. **Publish the AGPL source mirror.** The build goes to people outside the team, so its source must be public. Run `scripts/publish-to-public.sh --dry-run`. Gate 4 (the all-history leak scan) must print its ✓; an incomplete dry run is not a pass. Then run `scripts/publish-to-public.sh` (no flag) to push to the public repo `Qariah/mobile-app`. With no flag, the script publishes `qariah-main` to the mirror branch `main`. Choose the line from the commit that the build came from:
   - **A build from `qariah-main`:** use no flag.
   - **A build from a `release/*` or `hotfix/*` branch:** publish that line to the mirror branch of the same name, at the exact commit of the build. Example: `scripts/publish-to-public.sh --branch=hotfix/3.2.0-anr-splash --ref=b5b032f9 --note="Production Android 3.2.1 (vc2027)." --dry-run`, then the same command without `--dry-run`.

   Each publish adds one snapshot commit on top of the mirror branch, as a fast-forward (hard rule #6). The snapshot message names the source line and the commit. Write the mirror commit in the handoff. Production lines on the mirror (2026-10-21): `release/3.2.0-pre-sdk56` at `beb35bb3` (iOS 3.2.1 (1718)) and `hotfix/3.2.0-anr-splash` at `b5b032f9` (Android 3.2.1 (vc2027)).
2. **Check the privacy policy.** qariah.org/privacy must cover each sprint since the last release (Step 12c). Every site PR from Step 12c must be merged. The page is a single-page app, so `curl` gets the same shell for every path: compare the text in the site's built JavaScript, or open the page in a browser.
3. **The release notes for this release:** follow Step 6.7. The App Store and Play text ends with the Settings feedback line, and the owner approves the screenshots before the upload.
4. **The owner cases for this release:** follow Step 6.6. Run every case that an agent can run on the attached devices first (on a QF production build, the reflection reads RFL-02 and RFL-03 need no sign-in), then publish the tester-guide Artifact with only the cases that need the owner.
5. Write the release in the newest handoff and in `CLAUDE.md` (the build, the mirror commit, the policy date, the Artifact link), and add the build to `engagement.buildsToWatch`.

## When to use this skill

- Closing a sprint in Qariah v2 (not in the quran-core archived project).
- User says "close out", "wrap up", "post-sprint", "sprint is done", or types `/qariah-post-sprint`.

## When NOT to use this skill

- Closing a sprint in `~/claude/quran-core` (the archived RN rewrite). Use the original `post-sprint` skill there.
- Non-sprint cleanup (use Bayaan's CONTRIBUTING.md guidance directly).

---

## Maintenance note — skill upstreaming check

When editing this skill, ask: **is this change Qariah-specific, or is it generic sprint hygiene?**

- Qariah-specific (keep here): divergence-ledger step, branding-conformance grep, the Step 12b URL-leak check (OSS-mirror publish discipline — couples to `publish-to-public.sh` + the `EXPO_PUBLIC_*` storage-URL contract), TestFlight `--beta` flag specifics, R2 external-state HEAD-check, `ACTIVE_SPRINTS.md` references, references to `qariah-main` / Bayaan / QF.
- Generic (no shared base skill is present to hold these today — the once-referenced `~/.claude/skills/post-sprint/` does not exist in this environment; extract a shared base or contribute upstream if you want them reused elsewhere): cold-start read pattern (Step 0), TECH_DEBT pruning framework (Step 11), carryover-handoff structure (Step 13), the boot-gate-non-negotiable framing, the active-sprints-manifest pattern itself (Step 15) — most projects with parallel work would benefit from this.

If a change qualifies as generic AND a shared base skill exists (none does today — which is exactly why Steps 1–9 are self-contained above rather than pointers to an external file), port the relevant section there and leave a one-line "see base skill" pointer in the Qariah version. Until such a base exists, keep generic hygiene inline here rather than referencing a phantom file. This keeps the fork-discipline principle (multi-tenant first) consistent across tooling, not just app code.
