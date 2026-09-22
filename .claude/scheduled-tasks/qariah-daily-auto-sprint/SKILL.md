---
name: qariah-daily-auto-sprint
description: Daily Qariah v2 bug-fix auto-sprint — adopts the loop's green draft PRs, verifies on both platforms, publishes INTERNAL beta, merges when every gate is green; holds feature/design decisions for the owner
---

Run the Qariah v2 **daily auto-sprint**: `qariah-sprint-run` in **policy mode**.

0. Run `bash ~/.claude/skills/machine-preflight/preflight.sh` first. Read the `GAP` lines. A missing `node`, `gh`, Xcode platform, or attached device is a reason to stop and say so, not a reason to reinterpret the backlog as empty.
1. cd to ~/claude/qariah-v2. Run `git fetch && git checkout qariah-main && git pull --ff-only origin qariah-main`.
2. If offline or `gh api user` fails, exit cleanly with a one-line note naming the cause from the preflight output. Do not write "missing dependency".
3. **Device check before anything builds** — and remember what YOU booted. Record the
   emulator serial / simulator udid the run starts (not ones already running) so the
   teardown step shuts down only those. Both a booted iOS simulator (or bootable: `xcrun simctl boot <iPhone udid>`) and an Android device or emulator (`~/Library/Android/sdk/platform-tools/adb devices`; the `qariah-anr` AVD can be started with `~/Library/Android/sdk/emulator/emulator -avd qariah-anr -no-snapshot-load`) must be reachable. If either cannot be brought up, stop with `auto-sprint skipped: <platform> device unavailable` — the Tier-2 boot gate needs both platforms and a half gate is not a gate (hard-rule #5).
4. **Disk check.** `df -h ~` must show ≥ 12 GB free before the iOS archive; if not, purge `~/Library/Developer/Xcode/DerivedData/Qariah-*` first (the 2026-09-07 run hit ENOSPC mid-build and shipped an unsigned simulator app until it was purged). **`~` is deliberate — do not "simplify" it to `df /`.** On APFS `/` is the sealed read-only system snapshot (`/dev/disk3s1s1`), stuck at ~37% and useless for free space; `~` and `/System/Volumes/Data` (`/dev/disk3s5`) are the real writable volume, which was 96% full with ~20 GiB free on 2026-09-08.

## The run

Invoke the **`qariah-sprint-run`** skill and follow its **"Policy mode — the DAILY AUTO-SPRINT"** section exactly. The scope comes from `docs/operations/auto-sprint-policy.json`; this prompt deliberately names no buckets, caps, or thresholds. If the policy file is missing, stop and report it — do not improvise a scope.

In one paragraph so a fresh session cannot drift: compute the scope (adopt green `remediation-drafted` OR `qariah/fix-*`/`qariah/triage-*` drafts — "green" is decided by `node scripts/local-pr-checks.mjs --pr=<n>`, which until 2026-10-01 runs the billing-blocked gate checks locally, pick up evidence-backed loop-actionable issues, hold feature / decision / no-evidence items) → **stop with `nothing to ship` when empty** → arm `.claude/.autonomous-run` → worktree `../qariah-v2-auto-<date>` on branch `auto/<date>` off `origin/qariah-main` (`scripts/bootstrap-worktree.sh --ios`, then `npm install`, then `LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 pod install`) → adopt (union-merge additive ledger conflicts in DIVERGENCE_LEDGER.md / triage-state.md / TECH_DEBT.md; untrack any `node_modules` a draft committed) → execute pickups → post-sprint (0.6 → Tier 1 → `/code-review`, `/security-review` when flagged; fix every High/Medium or file TECH_DEBT → **version reconciliation**: `node scripts/generate-version.js` must exceed the last uploads in `build/last-play-upload.ndjson` / `build/testflight-uploads.ndjson`, else bump `VERSION_CODE_OFFSET` per docs/operations/version-numbering.md, and the marketing version must not be below the last shipped one → Tier-2 **release boot-gate on BOTH platforms** with `.maestro/flows/smoke/` (Android: `scripts/android-archive.sh --bundle`, install APK on the device, `maestro test`; iOS: `xcodebuild -configuration Release -sdk iphonesimulator` with `SENTRY_DISABLE_AUTO_UPLOAD=true`, `simctl install`, `maestro test`) → Step 6.5 → Step 14 internal beta on both stores (`scripts/ios-archive.sh --upload -y`, `scripts/android-upload-play.sh --track=internal <aab>`) → **Step 14b** `fixed-in:<build>` labels + triage-state lines + `buildsToWatch` + `build/auto-sprint-last.json` → Step 15 manifest → **Step 16 `gh pr merge --merge --delete-branch`** only when every gate is green) → disarm the marker → remove the worktree → print the card.

Guardrails (restated):
- Internal TestFlight (`com.qariah.app.beta`) + Play **internal** track ONLY. Never `--public-beta`, never `--prod`, never a production track, never a rollout change.
- `gh pr merge --merge` ONLY from post-sprint Step 16 with all six conditions true. Never `--squash`. Never force-push, never skip the pre-commit hook, never amend a commit (hard-rules #6/#7/#8).
- A `BLOCKED` product / design / UX decision → label `needs-decision`, drop the task, continue.
- Every other hard-stop in `qariah-sprint-run` stops the run before publish and merge.
- Wrap every device command in `scripts/with-device-lock.sh` (one Pixel; the 1pm loop may still hold it). If Maestro reports "Element not found" for text that is plainly on screen, recover the emulator accessibility bridge first: `adb shell am force-stop dev.mobile.maestro && adb shell pm clear com.qariah.app`, then rerun.
- Do not touch the 1pm loop's open draft PRs except to adopt them.
- Never run iOS xcodebuild and Android Gradle concurrently.

## Teardown (always, even after a skip or a hard stop)

Shut down every device this run booted itself, and only those: `adb -s <serial> emu kill`
for the emulator, `xcrun simctl shutdown <udid>` for the simulator. A device that was
already running when the run began belongs to the owner — leave it. Then
`git -C ~/claude/qariah-v2 worktree remove --force ../qariah-v2-auto-<date>` if the merge
happened (an unmerged sprint keeps its worktree for the owner). Say in the card what was
shut down.

## Report

**GENERATE the card; never hand-write it:**

```bash
~/.claude/bin/qariah-run node scripts/daily-card.mjs
```

Paste it verbatim. Its `SHIPPED` section reads `build/auto-sprint-last.json` (written by Step 14b/16); `HELD` lists `needs-decision` issues; `REPLY DRAFTS` lists store-review replies awaiting the owner's numbers; `CI FOLLOW-UP` lists the loop's drafts with red checks. An empty section prints `none`; a skipped run prints the skip line under `SHIPPED`. If `daily-card.mjs` is missing, say so at the top and stop — do not compose a substitute.