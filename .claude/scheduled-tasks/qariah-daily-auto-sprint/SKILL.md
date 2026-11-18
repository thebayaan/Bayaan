---
name: qariah-daily-auto-sprint
description: Daily Qariah v2 bug-fix auto-sprint — adopts the loop's green draft PRs, verifies on both platforms, publishes INTERNAL beta, merges when every gate is green; holds feature/design decisions for the owner
---

> **Standing rules to load first:** read `docs/operations/standing-rules/versioning-publishing.md`, `docs/operations/standing-rules/verification-testing.md`, `docs/operations/standing-rules/process-agents.md` before you start (CLAUDE.md, "Standing rules", says when each file applies).
>
> **Agent model:** Dispatch a build, archive, upload, device-run, CI-watch or read-back agent with the `qariah-runner` agent type (Sonnet). Use the default model for root-cause work, code review, design and new code (CLAUDE.md, "Always-on rules").

Run the Qariah v2 **daily auto-sprint**: `qariah-sprint-run` in **policy mode**.

0. **First action, always:** `bash ~/claude/qariah-v2/scripts/run-start.sh autoSprint`. If it exits 3, the pause switch stopped the run: run `bash ~/claude/qariah-v2/scripts/run-end.sh autoSprint SKIPPED`, then end with its STOP line. It prints the limits of this run, removes stale markers, runs the machine preflight, and checks free disk against the small `runLimits.diskFloorGB.other` floor (a skip day needs no build space). If it exits non-zero, do not start the sprint: run `bash ~/claude/qariah-v2/scripts/run-end.sh autoSprint FAILED`, then write the report with its `FAIL` lines. A missing `node`, `gh`, Xcode platform, or attached device is a reason to stop and say so, not a reason to reinterpret the backlog as empty.
   If `.claude/.autonomous-run` exists in the main checkout and it is younger than `runLimits.staleMarkerHours`, the Auditor or the Promoter holds the Mac: run `bash ~/claude/qariah-v2/scripts/run-end.sh autoSprint SKIPPED`, and stop.
1. cd to ~/claude/qariah-v2. Run `git fetch && git checkout qariah-main && git pull --ff-only origin qariah-main`.
2. If offline or `gh api user` fails, exit cleanly with a one-line note naming the cause from the preflight output. Do not write "missing dependency".
3. **Device check before anything builds** — and remember what YOU booted. Record the
   emulator serial / simulator udid the run starts (not ones already running) so the
   teardown step shuts down only those. Both a booted iOS simulator (or bootable: `xcrun simctl boot <iPhone udid>`) and an Android device or emulator (`~/Library/Android/sdk/platform-tools/adb devices`; the `qariah_pixel_7` AVD (the only AVD on this Mac) can be started with `~/Library/Android/sdk/emulator/emulator -avd qariah_pixel_7 -no-snapshot-load`) must be reachable. If either cannot be brought up, stop with `auto-sprint skipped: <platform> device unavailable` — the Tier-2 boot gate needs both platforms and a half gate is not a gate (hard-rule #5).
4. **Disk check — only when the scope is not empty.** Before the first build, run `bash ~/claude/qariah-v2/scripts/disk-floor.sh build`. It checks free disk against `runLimits.diskFloorGB.build` in `docs/operations/auto-sprint-policy.json` (a both-platform gate uses 25–28 GB; ENOSPC stopped the runs of 09-10, 09-14 and 09-24). Below the floor it removes the held run trees that hold nothing to lose (`scripts/prune-held-trees.mjs`), then deletes the regenerable output of idle trees (`scripts/disk-purge.mjs`: `node_modules`, `ios/Pods` and the build folders; old lab APKs; old Bayaan and WebDriverAgent DerivedData, but the newest WebDriverAgent build; never a simulator), then purges the build caches once. The run held at this floor on 11-10, 11-11, 11-13 and 11-14 before `disk-purge.mjs`. If it exits non-zero, do not build: run `bash ~/claude/qariah-v2/scripts/run-end.sh autoSprint FAILED` and report the `FAIL` line. Before the iOS build, after the Android half, run `bash ~/claude/qariah-v2/scripts/disk-floor.sh build-ios`: it checks the smaller `runLimits.diskFloorGB.buildIos` floor (the iOS half only). A second `build` check there needed about 40 GB at the start and held the run before iOS on 11-10, 11-11 and 11-14 (issue #944). A skip day never runs it. **`~` is deliberate — do not "simplify" it to `df /`.** On APFS `/` is the sealed read-only system snapshot; `~` (`/System/Volumes/Data`) is the real writable volume.

## Limits

This run has hard limits: `runLimits.autoSprint` in `docs/operations/auto-sprint-policy.json`. The run-limits hook (`.claude/hooks/qariah-run-limits.sh`) enforces them. This prompt names no values; the policy owns them.
- A call denied with `RUN LIMIT` means the tool-call cap or the wall clock is reached. Run `bash ~/claude/qariah-v2/scripts/run-end.sh autoSprint STOPPED-LIMIT`, then write the report.
- A call denied with `REPEAT STOP` means the same call ran three times in a row. Change the approach, or end the run.
- Wrap each long command in `bash scripts/bounded.sh <m> -- <command>`. `<m>` comes from `runLimits.commandMinutes`: `build` for xcodebuild, Gradle, `pod install`, `expo export` and Maestro; `upload` for the archive scripts; `default` for the rest. The hook denies an unwrapped long command and names the form to use.

## The run

Invoke the **`qariah-sprint-run`** skill and follow its **"Policy mode — the DAILY AUTO-SPRINT"** section exactly. The scope comes from `docs/operations/auto-sprint-policy.json`; this prompt deliberately names no buckets, caps, or thresholds. If the policy file is missing, stop and report it — do not improvise a scope.

In one paragraph so a fresh session cannot drift: compute the scope (adopt green `remediation-drafted` OR `qariah/fix-*`/`qariah/triage-*` drafts — "green" is decided by `node scripts/local-pr-checks.mjs --pr=<n>`, pick up evidence-backed loop-actionable issues, hold feature / decision / no-evidence items) → **stop with `nothing to ship` when empty** → arm `.claude/.autonomous-run` (`( set -o noclobber; : > .claude/.autonomous-run )`; a failure means that the Auditor or the Promoter started: run-end SKIPPED) → worktree `../qariah-v2-auto-<date>` on branch `auto/<date>` off `origin/qariah-main` (`scripts/bootstrap-worktree.sh --ios`, then `npm install`, then `LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 bash scripts/bounded.sh <m> -- pod install`) → adopt (union-merge additive ledger conflicts in DIVERGENCE_LEDGER.md / triage-state.md / TECH_DEBT.md; untrack any `node_modules` a draft committed) → execute pickups → post-sprint (0.6 → Tier 1 → `/code-review`, `/security-review` when flagged; fix every High/Medium or file TECH_DEBT → **version reconciliation**: `node scripts/generate-version.js` must exceed the last uploads in `build/last-play-upload.ndjson` / `build/testflight-uploads.ndjson`, else bump `VERSION_CODE_OFFSET` per docs/operations/version-numbering.md, and the marketing version must not be below the last shipped one → Tier-2 **release boot-gate on BOTH platforms** with `.maestro/flows/smoke/` (Android: `bash scripts/bounded.sh <m> -- bash scripts/android-archive.sh --bundle`, install APK on the device, record the installed build with `bash scripts/android-evidence-install.sh --serial=<serial> --device=<pixel3|a10s> --dir="$HOME/qariah-releases/evidence/auto-<date>"` (writes `android-<device>-install.txt`, #832), `bash scripts/bounded.sh <m> -- scripts/with-device-lock.sh --serial=<serial> -- maestro test ...`; iOS: `bash scripts/bounded.sh <m> -- xcodebuild -configuration Release -sdk iphonesimulator` with `SENTRY_DISABLE_AUTO_UPLOAD=true`, `simctl install`, the same bounded `maestro test`) → Step 5 agent cases (QP-05 on both platforms, QP-08 on Android, then the agent cases of the mapped areas in the plan's Test cases section; a P0 case with no device is `NOT RUN — no device`; a fired Stage 2 risk trigger adds the agent cases of its areas, on the attached devices; write each result and its artifact to `~/qariah-releases/evidence/auto-<date>/`) → Step 6.5 (no owner-case conversion in policy mode) → Step 6.6 owner case lists (owner cases never block) → Step 14 internal beta on both stores (`bash scripts/bounded.sh <m> -- bash scripts/ios-archive.sh --upload -y`, `bash scripts/bounded.sh <m> -- bash scripts/android-upload-play.sh --track=internal <aab>`) → **Step 14b** `fixed-in:<build>` stamp as a dry run only (Step 16 runs `--apply` after the merge) + triage-state lines + `buildsToWatch` + `build/auto-sprint-last.json` → Step 15 manifest → **Step 16 `gh pr merge --merge --delete-branch`** only when every gate is green, the agent cases of each fired Stage 2 trigger ran and no P0 case is `NOT RUN — no device`; otherwise hold the PR for the owner with `mergeBlockedBy`) → disarm the marker → remove the worktree → print the card → `run-end.sh`.

Guardrails (restated):
- Internal TestFlight (`com.qariah.app.beta`) + Play **internal** track ONLY. Never `--public-beta`, never `--prod`, never a production track, never a rollout change.
- `gh pr merge --merge` ONLY from post-sprint Step 16, with every condition of `merge.requiresAll` true. Never `--squash`. Never force-push, never skip the pre-commit hook, never amend a commit (hard-rules #6/#7/#8).
- A `BLOCKED` product / design / UX decision → label `needs-decision`, file it in the owner queue (`owner-queue.mjs ask --kind=decision --key=<issue>`; see below), drop the task, continue.
- Every other hard-stop in `qariah-sprint-run` stops the run before publish and merge.
- Wrap every device command in `scripts/with-device-lock.sh` (one Pixel; the 1pm loop may still hold it). If Maestro reports "Element not found" for text that is plainly on screen, recover the emulator accessibility bridge first: `adb shell am force-stop dev.mobile.maestro && adb shell pm clear com.qariah.app`, then rerun.
- Do not touch the 1pm loop's open draft PRs except to adopt them.
- Never run iOS xcodebuild and Android Gradle concurrently.


## Owner queue (every run, owner decision 2026-11-04)

A question, a finding or an owner item never stays as prose in the report. Do not use AskUserQuestion. Put the question in the owner queue (`owner-queue.mjs ask`) and end the run. An unattended run has nobody to answer it: a run that waits for an answer is skipped the next day and nobody is told. The queue is how the owner gets asked. File each one:

```bash
node scripts/owner-queue.mjs ask --kind=decision|action|info --title="<text>" --body-file=<path> --run=autoSprint [--reply="<the exact reply text>"] [--priority=P0|P1] [--due=<ISO>]
```

`decision` = only Omar can decide (a `go`, a policy). `action` = only Omar can do it (a login, a password, a physical action, a console click). `info` = a finding an agent can answer or fix: the Steward (`.claude/routines/qariah-steward.md`, every 4 hours) answers it, hands it to the Fixer with an Evidence block, or opens a small PR. The report's "What Omar must do" lists the `owner-queue` issue numbers only, each with its reply text, or `Nothing`. `run-end.sh` ends the run: no follow-up work in this session (the run-limits hook denies a write after it).

## Teardown (always, even after a skip or a hard stop)

Shut down every device this run booted itself, and only those: `adb -s <serial> emu kill`
for the emulator, `xcrun simctl shutdown <udid>` for the simulator. A device that was
already running when the run began belongs to the owner — leave it. Stop the Gradle daemon
of the run when no other Gradle build runs (`pgrep -f GradleWrapperMain` finds none):
`bash scripts/bounded.sh <m> -- android/gradlew -p android --stop` in the run's tree (an idle
daemon keeps its memory for three hours; the Mac has 24 GB). Then
`git -C ~/claude/qariah-v2 worktree remove --force ../qariah-v2-auto-<date>` if the merge
happened. An unmerged sprint keeps its worktree, and pushes its branch first: the next
build run's `scripts/disk-floor.sh build` removes a held tree from an earlier day when it
is safe (`scripts/prune-held-trees.mjs`: pushed, only version-file changes, no process in
it), so a held tree cannot block the next day's disk floor (2026-11-10 and 11-11). Held or
not, `run-end.sh autoSprint` deletes `android/app/build` and `ios/build` of the run's tree
(`scripts/disk-purge.mjs --own-build-output`). The APK, the IPA and the evidence stay in
`~/qariah-releases`; an AAB, the R8 mapping and the native debug symbols with no copy
there move to `~/qariah-releases/saved-builds/`.
Say in the card what was shut down, and the path and branch of a kept tree.

## Report

**GENERATE the card; never hand-write it:**

```bash
~/.claude/bin/qariah-run node scripts/daily-card.mjs
```

Then, as the LAST action before the report, on every path (nothing to ship, shipped, hard stop, limit, failure), run:

```bash
bash ~/claude/qariah-v2/scripts/run-end.sh autoSprint <DONE|SKIPPED|STOPPED-LIMIT|FAILED> [build]
```

`DONE` = the sprint shipped (give the build number). `SKIPPED` = nothing to ship, or a clean skip. `STOPPED-LIMIT` = a `RUN LIMIT` denial. `FAILED` = any hard stop or failure. It ends the limits, removes `.claude/.autonomous-run`, and posts one `run-health` line on the pinned "Daily card" issue. Put its output line under the card. If it exits non-zero, say so at the top of the report.

Paste the card verbatim. Its `SHIPPED` section reads `build/auto-sprint-last.json` (written by Step 14b/16); `HELD` lists `needs-decision` issues; `REPLY DRAFTS` lists store-review replies awaiting the owner's numbers; `CI FOLLOW-UP` lists the loop's drafts with red checks. An empty section prints `none`; a skipped run prints the skip line under `SHIPPED`. If `daily-card.mjs` is missing, say so at the top and stop — do not compose a substitute. When the run shipped a build, put the `OWNER CASES` line under the card: the owner list and the "Run on the RC" list (post-sprint Step 6.6; `ownerCases` in `build/auto-sprint-last.json`). The card does not print them. A held PR shows its reason on the card's `SHIPPED` line (`mergeBlockedBy`).

## After the report

The run ends after the report. If Omar replies in this session, answer only short questions. For real work, say: "Start a new session for this, so tomorrow's run is not skipped." A desktop scheduled task skips a firing while its previous run is still in progress ([desktop scheduled tasks](https://code.claude.com/docs/en/desktop-scheduled-tasks)).
