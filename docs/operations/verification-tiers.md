# Qariah v2 — Verification Tiers

Single source of truth for **which checks run when**. Cited by `qariah-sprint-execute` (Tier 0, per task), `qariah-post-sprint` (Tier 1 pre-merge, Tier 2 pre-publish), and any ad-hoc change outside a sprint.

This is the *automated-gate* axis. Its device-validation companion is [`regression-test-plan.md`](./regression-test-plan.md) — the 3-stage pipeline (Stage 1 boot gate → Stage 2 full regression → Stage 3 internal beta) that runs **per build / per publish**. The two map cleanly: Tier 2's boot-gate **is** Stage 1 (the `.maestro/flows/smoke/` suite); the Stage-2 `flows/regression/*` suite is the heavier "full regression" you run on a risky/RC build; Stage 3 is the post-sprint beta + soak. Keep them consistent — a check added to one belongs in the other's mapping.

The goal is two-sided: **cheap feedback often, the full regression only at the gates where it actually buys safety.**
- Never end-load every check to close-out — that is the recurring "caught at close-out / post-close / in the beta" failure class the CLAUDE.md is full of.
- Never run the heavy both-platform release gate on a doc-only change — a binary-identical tree owes no boot-gate.

Three tiers. Each is a superset of the one above on the dimensions they share.

| Tier | Name | What runs | Cost | Run it… |
|---|---|---|---|---|
| **0** | Per-task smoke (lite) | `npx tsc --noEmit` over the changed scope · `eslint --fix` on the changed files · targeted Jest (`npx jest <suites touching changed files>`) · **boot-gate-lite** *only if* the task touched the boot / render / native path (one debug launch on the already-running platform — see note) | seconds–~1 min | every task in `qariah-sprint-execute`; any mid-sprint iteration |
| **1** | Pre-merge | full `npx tsc --noEmit` · full Jest (`npm run test:ci`) · `npm run lint` · branding-conformance grep (post-sprint Step 12) · `./scripts/check-url-leaks.sh` · `/code-review` of the branch diff | ~few min | before opening / merging the sprint PR to `qariah-main` |
| **2** | **Full regression (pre-publish)** | everything in Tier 1 **+ `qariah-boot-gate-verify` `variant: release, platforms: both`** (the hard-rule #5 gate = regression-plan **Stage 1**; runs the `.maestro/flows/smoke/` suite + the Android reciter-profile render check) · **ADB-driven device-behavior checks on the release build** (the boot-gate's reciter→surah→play tap-through: `adb shell input tap` + `screencap` asserts + `logcat` — Bucket B) · **for a risky/RC build, the regression-plan Stage-2 `flows/regression/*` suite** (local device or the BrowserStack fleet matrix) · `node scripts/verify-version-sync.js` · versionCode / build-number monotonicity check | 20–40+ min | before ANY beta or prod publish; after a native-dep change; after an upstream-absorption merge; merging app-runtime changes to `qariah-main` |

## boot-gate-lite (Tier 0) is NOT the boot gate

It is a fast "did I obviously break launch" smoke during execution — a single **debug** launch on whichever platform is already booted, run **only** when the task touched app-runtime / render / native code. It deliberately does **not** call `qariah-boot-gate-verify` (that skill correctly refuses single-platform runs without a recovery reason, and a debug launch is not a release signal per hard-rule #15).

A green Tier-0 lite **never** lets you skip the Tier-2 gate at close. `qariah-boot-gate-verify` `variant: release, platforms: both` remains the single source of truth for hard-rule #5. Tier 0 buys early feedback; Tier 2 buys the ship decision.

## When to run the full regression (Tier 2)

Run it if **ANY** of these is true:

- **You're about to publish a beta or prod build** (post-sprint Step 14). Non-negotiable — a publish without a green Tier 2 is banned.
- **The change touched a native dependency**, Expo config plugin, `Podfile`, `*.gradle`, `AndroidManifest.xml`, or `Info.plist`. ABI / permission / native-init changes are invisible to `tsc` and Jest.
- **The sprint absorbed an `upstream/develop` merge.** The conflict-resolution surface is exactly where silent regressions hide — S29 standing rule #5: an absorption sprint always cuts a verification beta, which means a Tier-2 run.
- **You're merging app-runtime changes to `qariah-main`.** Tier 1 is the floor; go Tier 2 if the diff touches `app/`, `components/`, `services/`, `store/`, `hooks/`, `config/`, `assets/`, or any native dir.

## When to SKIP the full regression (Tier 2)

Skip it only if **ALL** of these hold:

- `git diff --name-only <base>..HEAD` touches **only** `planning/`, `docs/`, `.claude/`, workspace `*.md`, or other non-bundled prose/data — **no app-runtime source, no assets, no native config.** CLAUDE.md precedent: no app-runtime code changed → the binary is identical to the shipped build → no boot-gate / publish owed.
- **No publish** is happening this close-out.
- Still run Tier 0/1 for anything compilable that was touched — a `scripts/*.ts` edit still gets `tsc`; a pure-prose commit gets nothing.

## Record the tier you ran

Write it into the sprint handoff / retro the same way boot-gate evidence is recorded — including the skip rationale when you skip Tier 2.

- ✅ Auditable: *"Tier 2 — release boot-gate both platforms PASS @ `<sha>`, screenshots at `planning/boot-gate-evidence/<id>/…`"* (a committed path; a scratch path such as `"${TMPDIR:-/tmp}"/…` does not survive a reboot, so it is not auditable)
- ✅ Auditable skip: *"Skipped Tier 2 — doc-only; diff touches `planning/` + `docs/` only; no publish this close-out."*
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
- **Bucket B — RN render / native / device behavior.** Two layers: (1) the **`.maestro/flows/` suites** — portable YAML that runs the launch / tab / browse→render / Mushaf assertions identically on a local device and on BrowserStack (`flows/smoke/` = Stage 1, `flows/regression/*` = Stage 2); (2) **ad-hoc ADB device checks** for behavior a flow doesn't cover yet — the same mechanism `qariah-boot-gate-verify` uses (`adb shell input tap`, `adb exec-out screencap`, assert rendered state, `adb logcat`) — plus an RNTL component test where the behavior is assertable off-device. Runs in Tier 2. **When a sprint adds/changes a user-facing feature, add or update its Maestro flow at close** (`qariah-post-sprint` Step 6.5 + the `regression-test-plan.md` coverage matrix) so the suite keeps pace with the app — a flow the change makes stale is a regression-coverage gap, not a passing suite.

The rule: a change's functionality is proven by the layer that catches its bug class — never assumed because the boot-gate was green.

---

## Command reference

| Check | Command |
|---|---|
| Typecheck | `npx tsc --noEmit` |
| Jest (full, CI) | `npm run test:ci` |
| Jest (targeted) | `npx jest <path-or-pattern>` |
| Lint | `npm run lint` |
| Branding-conformance | the grep in `qariah-post-sprint` Step 12 |
| URL-leak guard | `./scripts/check-url-leaks.sh` (authoritative all-history gate: `scripts/publish-to-public.sh --dry-run`) |
| Version sync | `node scripts/verify-version-sync.js` |
| Boot-gate (lite, per-task) | one debug launch on the booted platform — NOT the skill |
| Boot-gate (full) | invoke `qariah-boot-gate-verify` `variant: release, platforms: both` |
| Maestro smoke (Stage 1) | `maestro test .maestro/flows/smoke/` (local) · `scripts/browserstack/run-maestro.sh --set=smoke` (BS fallback) |
| Maestro regression (Stage 2) | `maestro test .maestro/flows/regression/` (local) · `scripts/browserstack/run-maestro.sh --set=regression` (BS matrix) |
