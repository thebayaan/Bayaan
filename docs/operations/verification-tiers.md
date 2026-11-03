# Qariah v2 — Verification Tiers

Single source of truth for **which checks run when**. Cited by `qariah-sprint-execute` (Tier 0, per task), `qariah-post-sprint` (Tier 1 pre-merge, Tier 2 pre-publish), and any ad-hoc change outside a sprint.

This is the *automated-gate* axis. Its device-validation companion is [`regression-test-plan.md`](./regression-test-plan.md) — the 3-stage pipeline (Stage 1 boot gate → Stage 2 full regression → Stage 3 internal beta) that runs **per build / per publish**. The two map cleanly: Tier 2's boot-gate **is** Stage 1 (the `.maestro/flows/smoke/` suite); the Stage-2 `flows/regression/*` suite is the heavier "full regression" you run on a risky/RC build; Stage 3 is the post-sprint beta + soak. The **case catalog** in `regression-test-plan.md` holds every device test case, and its `When` column names the stage where the case runs. Keep them consistent — a check added to one belongs in the other's mapping.

The goal is two-sided: **cheap feedback often, the full regression only at the gates where it actually buys safety.**
- Never end-load every check to close-out — that is the recurring "caught at close-out / post-close / in the beta" failure class the CLAUDE.md is full of.
- Never run the heavy both-platform release gate on a doc-only change — a binary-identical tree owes no boot-gate.

Three tiers. Each is a superset of the one above on the dimensions they share.

| Tier | Name | What runs | Cost | Run it… |
|---|---|---|---|---|
| **0** | Per-task smoke (lite) | `npm run typecheck` (tsc with an 8 GB heap) over the changed scope · `eslint --fix` on the changed files · targeted Jest (`npx jest <suites touching changed files>`) · **boot-gate-lite** *only if* the task touched the boot / render / native path (one debug launch on the already-running platform — see note) | seconds–~1 min | every task in `qariah-sprint-execute`; any mid-sprint iteration |
| **1** | Pre-merge | full `npm run typecheck` (tsc with an 8 GB heap) · full Jest (`npm run test:ci`) · script tests (`npm run test:scripts`) · `npm run lint` · branding-conformance grep (post-sprint Step 12) · `./scripts/check-url-leaks.sh` · `/code-review` of the branch diff | ~few min | before opening / merging the sprint PR to `qariah-main` |
| **2** | **Full regression (pre-publish)** | everything in Tier 1 **+ `qariah-boot-gate-verify` `variant: release, platforms: both`** (the hard-rule #5 gate = regression-plan **Stage 1**; runs the `.maestro/flows/smoke/` suite + the Android reciter-profile render check) · the other **Stage 1 agent cases** of the case catalog (QP-05, QP-08) · **ADB-driven device-behavior checks on the release build** (the boot-gate's reciter→surah→play tap-through: `adb shell input tap` + `screencap` asserts + `logcat` — Bucket B) · **the agent cases of the areas that the changed paths map to** (the `**Test cases:**` lines) · **when a risk trigger fires, the agent cases of the areas it adds** ([below](#when-to-run-the-full-regression-stage-2); `flows/regression/*` on a local device, or the BrowserStack fleet matrix) · `node scripts/verify-version-sync.js` · versionCode / build-number monotonicity check | 20–40+ min | before ANY beta or prod publish; after a native-dep change; after an upstream-absorption merge; merging app-runtime changes to `qariah-main` |

## boot-gate-lite (Tier 0) is NOT the boot gate

It is a fast "did I obviously break launch" smoke during execution — a single **debug** launch on whichever platform is already booted, run **only** when the task touched app-runtime / render / native code. It deliberately does **not** call `qariah-boot-gate-verify` (that skill correctly refuses single-platform runs without a recovery reason, and a debug launch is not a release signal per hard-rule #15).

A green Tier-0 lite **never** lets you skip the Tier-2 gate at close. `qariah-boot-gate-verify` `variant: release, platforms: both` remains the single source of truth for hard-rule #5. Tier 0 buys early feedback; Tier 2 buys the ship decision.

## When to run Tier 2

Run it if **ANY** of these is true:

- **You're about to publish a beta or prod build** (post-sprint Step 14). Non-negotiable — a publish without a green Tier 2 is banned.
- **The change touched a native dependency**, Expo config plugin, `Podfile`, `*.gradle`, `AndroidManifest.xml`, or `Info.plist`. ABI / permission / native-init changes are invisible to `tsc` and Jest.
- **The sprint absorbed an `upstream/develop` merge.** The conflict-resolution surface is exactly where silent regressions hide — S29 standing rule #5: an absorption sprint always cuts a verification beta, which means a Tier-2 run.
- **You're merging app-runtime changes to `qariah-main`.** Tier 1 is the floor; go Tier 2 if the diff touches `app/`, `components/`, `services/`, `store/`, `hooks/`, `config/`, `assets/`, or any native dir.

## When to run the full regression (Stage 2)

Tier 2 always runs the Stage 1 agent cases on both platforms. It also runs the agent cases of the areas that the changed paths map to ([`regression-test-plan.md`](./regression-test-plan.md) → "Choose the cases for a change"). A **risk trigger** below adds whole areas to that list: that is the full regression. Run the agent cases of all these areas before the beta upload. An agent P0 FAIL is a Tier-2 hard stop.

Find the triggers in `git diff --name-only <base>..HEAD` and `git log --merges --oneline <base>..HEAD`. Some triggers need the content of the diff, not only the file name. Read `git diff <base>..HEAD -- <file>` for `package.json` (the major version), a store (`version`, `migrate`), a SQLite schema and an MMKV key. For an upstream merge, list the hand-resolved files with `git show --remerge-diff --stat <merge-sha>`. (`git diff --remerge-diff` takes two endpoints and prints the plain diff, so it does not give this list.)

| Risk trigger | How to find it | Catalog areas it adds |
|---|---|---|
| **Expo or React Native SDK upgrade** | the content diff of `package.json` changes the major version of `expo` or `react-native` | Every area. Run UPG, PLY, BGA, MSH, ROT, PERF and STB first. DEV-01 and DEV-02 when the minimum OS changes. |
| **Upstream Bayaan absorption merge** | a merge commit of `upstream/develop` | The areas of each hand-resolved file (the path table), plus FLG (a leak of a hidden upstream feature). |
| **New or changed native module** | `modules/`, `ios/`, `android/`, `Podfile`, `*.gradle`, an Expo config plugin, or a native dependency in the content diff of `package.json` | STB, PERF, and the area of the module (`modules/rotation-stage` → ROT, EDG-20; `modules/qariah-boot-splash` → STB-07, PERF-01; `modules/qariah-anr-watchdog` → STB-07, STB-08; `modules/bayaan-widgets` → WID; `modules/bayaan-car` → CAR). |
| **Persisted-data or schema migration** | the content diff shows a `persist` `version` or `migrate` change, a SQLite schema change or an MMKV key change; or `services/storage/` changes; or a bundled DB has a new name | UPG, EDG-01, EDG-02 |
| **Auth or sync change** | `services/auth/`, `services/userState/` | AUTH, UPG-05, EDG-06, EDG-08, EDG-10 |
| **Production candidate build** | a `qariah-main` build for a production promotion | Every Stage 2 case with P0 or P1 (the production promotion gate in `regression-test-plan.md`) |

**Policy mode.** The daily auto-sprint runs the agent cases of the areas that a fired trigger adds, on the attached devices (the Pixel 3, the Galaxy A10s, the test iPhone). It holds the PR for the owner only when it cannot finish them inside its limits (`auto-sprint-policy.json` → `verify.stage2`). BrowserStack is out (owner, 2026-11-01).

**Owner cases.** Tier 2 runs agent cases only. An owner case never blocks a beta upload, because the owner runs it on the published beta. `qariah-post-sprint` Step 6.6 lists the owner cases of the mapped and triggered areas in the GATE 2 report. A production promotion needs them.

## When to SKIP Tier 2

Skip it only if **ALL** of these hold:

- `git diff --name-only <base>..HEAD` touches **only** `planning/`, `docs/`, `.claude/`, workspace `*.md`, or other non-bundled prose/data — **no app-runtime source, no assets, no native config.** CLAUDE.md precedent: no app-runtime code changed → the binary is identical to the shipped build → no boot-gate / publish owed.
- **No publish** is happening this close-out.
- Still run Tier 0/1 for anything compilable that was touched — a `scripts/*.ts` edit still gets `tsc`; a pure-prose commit gets nothing.

## Record the tier you ran

Write it into the sprint handoff / retro the same way boot-gate evidence is recorded — including the skip rationale when you skip Tier 2.

- ✅ Auditable: *"Tier 2 — release boot-gate both platforms PASS @ `<sha>`, screenshots at `planning/boot-gate-evidence/<id>/…`"* (a committed path; a scratch path such as `"${TMPDIR:-/tmp}"/…` does not survive a reboot, so it is not auditable)
- ✅ Auditable skip: *"Skipped Tier 2 — doc-only; diff touches `planning/` + `docs/` only; no publish this close-out."*
- ✅ Auditable cases: *"Stage 1 agent cases PASS both platforms. `services/auth/` → AUTH (all owner cases) + UPG-05. Trigger: auth change → also EDG-06, EDG-08, EDG-10. Agent: EDG-08 PASS. Owner list: QP-00 to QP-12, AUTH-01 to AUTH-12 (not the RC-only ones), EDG-06, EDG-10. Run on the RC: AUTH-07, AUTH-10, UPG-05."*
- ❌ Banned (hard-rule #5 / `qariah-boot-gate-verify` "When NOT to use"): *"deferred to next-build window"*, *"real-device verification pending"*, *"matches Sprint N pattern."* These are the bug, not the precedent.

---

## Contributor (cloud) profile — no Mac, no local device

A **Claude Cloud contributor** (`CONTRIBUTING-CLAUDE-CLOUD.md`) runs the same tiers with one difference: no macOS + no local device, so the **device gate is EAS + BrowserStack**, not local `qariah-boot-gate-verify` + `adb`. It runs the **same** `.maestro/flows/` YAML as the owner ([`regression-test-plan.md`](./regression-test-plan.md)) — just on the BrowserStack Android fleet instead of a local Pixel. The `qariah-contribute` skill cites this profile.

| Tier | Owner (local) | Contributor (cloud) — same intent, different surface |
|---|---|---|
| **0** per-task | `tsc` · `eslint` · targeted Jest · debug boot-gate-lite | **identical** — `tsc` · `eslint` · targeted Jest in the cloud env (no device step; there's no local emulator) |
| **1** pre-PR | full `tsc` · Jest · lint · branding · url-leak · `/code-review` | **identical** — all cloud-runnable |
| **2** device / functional | `qariah-boot-gate-verify` `release, both` (= regression-plan **Stage 1**, the `.maestro/flows/smoke/` suite) + ADB tap-through, on a local device | **EAS `preview` APK → `scripts/browserstack/run-maestro.sh --set=smoke`** — the identical Stage-1 smoke suite on the BrowserStack Android fleet (the contributor's device gate). For the feature area touched, run/add the relevant `flows/regression/*` flow (Stage 2 subset). JS-only quick loop: `eas update` + BrowserStack App Live for a manual peek (function only); responsiveness/jank needs the `preview` build (hard-rule #15). |

**The boundary that stays owner-only:** the contributor's BrowserStack Stage-1 pass is the **functional proof for the PR**, not the ship gate. The authoritative Tier-2 **release, both-platforms** boot-gate + the **Stage-2 full-fleet** regression + the **Stage-3 internal beta** are the **maintainer's** at publish (the contributor never publishes). iOS is the maintainer's via TestFlight; the contributor validates Android on BrowserStack.

---

## Functional verification (bug-class routing)

The tiers above answer *which checks run when*. This answers *what kind of check catches what* — because compile + boot ≠ behavior, and the boot-gate is a smoke test, not a behavioral one. `qariah-sprint-execute` routes every task by bug class:

- **Bucket A — logic / data-contract / config.** Jest assertions. Two standing suites run inside every full-Jest pass (Tier 1+): **`data/__tests__/catalog-contract.test.ts`** (non-empty + unique slugs, https audio origins, valid partial ayah ranges) and **`config/__tests__/branding-invariants.test.ts`** (appName, App-Store id, no shadowed `homeRowConfig`). Each assertion maps to a real shipped bug; extend them when a task adds an invariant.
- **Bucket B — RN render / native / device behavior.** Two layers: (1) the **`.maestro/flows/` suites** — portable YAML that runs the launch / tab / browse→render / Mushaf assertions identically on a local device and on BrowserStack (`flows/smoke/` = Stage 1, `flows/regression/*` = Stage 2); (2) **ad-hoc ADB device checks** for behavior a flow doesn't cover yet — the same mechanism `qariah-boot-gate-verify` uses (`adb shell input tap`, `adb exec-out screencap`, assert rendered state, `adb logcat`) — plus an RNTL component test where the behavior is assertable off-device. Runs in Tier 2. The catalog case ids on a task's `**Test cases:**` line (`qariah-sprint-execute` Step 1) name the agent cases to run for that task. **When a sprint adds/changes a user-facing feature, add or update its catalog case and its Maestro flow at close** (`qariah-post-sprint` Step 6.5 + the `regression-test-plan.md` case catalog) so the suite keeps pace with the app — a flow the change makes stale is a regression-coverage gap, not a passing suite.

The rule: a change's functionality is proven by the layer that catches its bug class — never assumed because the boot-gate was green.

---

## Command reference

| Check | Command |
|---|---|
| Typecheck | `npm run typecheck` (tsc with an 8 GB heap) |
| Jest (full, CI) | `npm run test:ci` |
| Jest (targeted) | `npx jest <path-or-pattern>` |
| Script tests (`scripts/__tests__/*.test.mjs`, `node --test`; Jest does not collect them) | `npm run test:scripts` |
| Lint | `npm run lint` |
| Branding-conformance | the grep in `qariah-post-sprint` Step 12 |
| URL-leak guard | `./scripts/check-url-leaks.sh` (fails on a storage-origin token, a secret shape such as a private key or a PostHog key, and a storage-provider host that is not a placeholder; also runs in CI on every PR and every push to `qariah-main`: `url-leak-guard.yml`; authoritative all-history gate: `scripts/publish-to-public.sh --dry-run`) |
| Version sync | `node scripts/verify-version-sync.js` |
| Boot-gate (lite, per-task) | one debug launch on the booted platform — NOT the skill |
| Boot-gate (full) | invoke `qariah-boot-gate-verify` `variant: release, platforms: both` |
| Maestro smoke (Stage 1) | `maestro test .maestro/flows/smoke/` (local) · `scripts/browserstack/run-maestro.sh --set=smoke` (BS fallback) |
| Maestro regression (Stage 2) | `maestro test --include-tags=regression .maestro/` (local) · `scripts/browserstack/run-maestro.sh --set=regression` (BS matrix) |
| Choose the cases for a change | `regression-test-plan.md` → "Case catalog" → "Choose the cases for a change" (manual: path table + risk triggers) |
