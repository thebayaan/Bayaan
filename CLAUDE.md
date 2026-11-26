# Qariah v2 — Claude Operational Doc

This file is the single source of truth for Claude Code sessions working in `~/claude/qariah-v2`. Read this first on every cold-start session.

---

## What this repo is

Qariah v2 is a **fork-and-rebrand of `thebayaan/Bayaan`**. We inherit Bayaan's full UI/UX/feature surface verbatim and override only at well-defined seams:

1. **Branding** (`config/branding.js` + `config/branding.d.ts`) — app name, links, icons, colors. CJS at runtime so Expo CLI's `@expo/require-utils` can `require()` it from `app.config.js`; sibling `.d.ts` carries literal-narrow types for TS callers.
2. **Feature flags** (`config/featureFlags.ts`) — hide features Qariah doesn't ship
3. **Audio catalog** — Qariah's female-reciter catalog at a different CDN, schema-aligned with Bayaan
4. **Auth** — QF OAuth (`services/auth/`); Bayaan has none
5. **User-state sync** — QF user-data API (`services/userState/`); Bayaan stores locally only

For the full reasoning, see `planning/adr-qariah-0001-fork-and-rebrand.md` and `planning/qariah-v2-rebuild-plan.md`.

## Repo topology

| Path | Purpose | Versioned? |
|---|---|---|
| `planning/` | Sprint plans, ADRs, backend plan | Yes |
| `config/` | Branding (`branding.js`+`.d.ts`) + feature flags (Qariah's override layer) | Yes |
| `services/auth/`, `services/userState/` | Qariah-only divergence — QF OAuth + sync | Yes |
| `assets/data/catalog.json` | Bundled fallback reciter catalog | Yes |
| `data/reciters-fallback.json` | Inherited from Bayaan unchanged: Bayaan's 224 reciters, not Qariah's catalog (Qariah's bundled catalog is `assets/data/catalog.json`) | Yes |
| `DIVERGENCE_LEDGER.md` | Single source of truth for fork debt | Yes |
| `CONTRIBUTING-QARIAH.md` | Fork-specific contribution rules layered on Bayaan's `CONTRIBUTING.md` | Yes |
| `scripts/check-branding.sh` (a blocking step of `.github/workflows/qariah-checks.yml`) | CI lint against hardcoded brand strings | Yes |
| `.claude/skills/` | Project-aware skills (sprint kickoff, post-sprint, upstream-first refactor check, divergence audit) | Yes |
| `.github/workflows/upstream-sync.yml` | Weekly upstream-sync cron (the declarative `.claude/scheduled-tasks/` version was retired in S37) | Yes |
| Everything else | Inherited from Bayaan upstream | Yes (via merges) |

## Branch model

- `qariah-main` — primary working branch. Tracks `origin/qariah-main`. Periodically merges `upstream/develop`.
- `release/{version}` and `hotfix/{version}-{topic}` — cut when a release must ship off a base that is NOT current `qariah-main`.
  **Since 2026-11-24, production on both stores comes from `qariah-main` or from one short hotfix line** (TECH_DEBT #233).
  Read `docs/operations/active-rollout.json` for the live builds before you reason about production:
  - **Android** production: 3.2.3 (vc3763, `cfaa0c8e`, on `qariah-main`), 100%. 3.2.5 (vc4924, `442bcbc05`, on
    `qariah-main`) ramps from 2026-11-21.
  - **iOS** production: 3.2.4 (3774, `14851787a`), phased release COMPLETE. It comes from **`hotfix/3.2.3-ios-hang`**:
    three commits on `7bec559c` (3.2.3 from `qariah-main`) that are not on `qariah-main`. Retire this branch when an
    iOS build from `qariah-main` reaches 100%.
  - **Deleted on 2026-11-26 (owner yes):** `release/3.2.0-pre-sdk56` (iOS 3.2.1 (1718), tag `v3.2.1` = `beb35bb3`)
    and `hotfix/3.2.0-anr-splash` (Android 3.2.1 (vc2027), tag `v3.2.1-android-2027` = `b5b032f9`). No production
    build came from them, and the 2026-11-24 audit found no fix that `qariah-main` still owes (each one is on main, or
    the owner dropped it on 2026-09-13, TECH_DEBT #207). The tags `archive/release-3.2.0-pre-sdk56` and
    `archive/hotfix-3.2.0-anr-splash` keep the last heads. Never carry their `VERSION_CODE_OFFSET` 734 to
    `qariah-main` (359). Their plans are in the tags:
    `git show archive/release-3.2.0-pre-sdk56:planning/release-3.2.0-pre-sdk56-plan.md`,
    `git show archive/hotfix-3.2.0-anr-splash:planning/anr-hotfix-v2-plan.md`.

  Tooling that the daily loop calls must live on `qariah-main` (a script that lived only on a release branch is what
  caused the iOS 20% hold to be missed). The forward-port check `bash scripts/forward-port-debt.sh` (hard-rule #16)
  scans every `release/*` and `hotfix/*` branch on `origin`.
- `chore/upstream-sync-{date}` — created weekly by the `.github/workflows/upstream-sync.yml` cron; reviewed manually before merging.
- `qariah/{feature}` — feature branches off `qariah-main`. PR'd into `qariah-main`.

## Operating principles (hard rules)

1. **Multi-tenant first.** Before adding any divergent change, ask: "can this be a multi-tenant config in Bayaan?" Run the `upstream-first-refactor-check` skill. Default to upstreaming.
2. **Feature flags, not deletions.** Hide upstream features via `config/featureFlags.ts`. Never delete code that exists in Bayaan — deletions cause merge conflicts on every weekly sync.
3. **DIVERGENCE_LEDGER.md** is the single source of truth for fork debt. Update on every divergence in the same PR.
4. **Branding-conformance lint is a hard CI gate.** No hardcoded "Bayaan" or "thebayaan.com" outside `config/branding.{js,d.ts}` (or the CI allowlist).
5. **Boot-gate verification (BOTH platforms, every sprint/publish, no exceptions).** A sprint, PR, or publish is not done until the app builds and launches past splash on **both** iOS and Android. Typecheck-passing is not enough. **Run it on a local attached device/emulator when one is available (preferred — fast, free: `qariah-boot-gate-verify` / `scripts/android-device-smoke.sh` / local `maestro test`); fall back to BrowserStack App Automate when no local device is attached.** (App Automate has had no minutes since 2026-09-07 — see `docs/operations/regression-test-plan.md` Stage 2 — so until somebody buys a plan, this fallback cannot run: escalate to the user when no local device is available.) Either runner satisfies the gate; both platforms are mandatory either way. Fleet-wide / device-specific launch failures (Samsung One UI, Xiaomi MIUI) are caught by the Stage-2 BrowserStack full regression — see `docs/operations/regression-test-plan.md` (the 3-stage device-validation pipeline). **Android boot-gate is NOT optional.** Sprints 12, 13, and 14 each deferred Android with "matches prior sprint pattern" — that excuse is the bug, not the precedent. The phrases "deferred to next-build window", "real-device verification pending", and "matches Sprint N pattern" are BANNED in retros as substitutes for running it. If a transient blocker truly prevents it, escalate to the user before claiming done, not after — and never let it slide two sprints in a row.
6. **No force-push.** Ever.
7. **No `--no-verify`.** Ever.
8. **Never amend commits.** Always new commits — pre-commit hook failures mean the previous commit didn't happen.
9. **30-minute tick budget for the upstream-sync cron.** If exceeded, abort and surface.
10. **One worktree per concurrent agent.** When launching ≥2 agents that touch shared paths (`config/featureFlags.ts`, `components/RecitersView.tsx`, `app/(tabs)/_layout.tsx`, etc.), each gets its own `git worktree` explicitly in the prompt. Agents racing in the same working tree stash-juggle each other's edits into limbo. Confirmed in Sprint 10 — three parallel agents deadlocked until two of them retried in isolated worktrees.
11. **Android emulator + Metro requires `adb reverse`.** `npm run android` defaults the dev-client URL to Expo CLI's host LAN IP, which the emulator's NAT'd network can't reliably reach — the dev client then falls back to a stale cached bundle (symptom: native APK shows correct `versionName` via `pm dump` but the app's Settings → About reads an old version). Fix after install: `adb reverse tcp:8081 tcp:8081` then launch the dev client with the localhost URL: `am start -a android.intent.action.VIEW -d 'exp+qariah://expo-development-client/?url=http%3A%2F%2Flocalhost%3A8081'`.
12. **Don't run broad `pkill -f` patterns while an iOS upload is in flight.** `pkill -f 'expo run:'` during sim teardown can catch `altool` as a child of the `expo run:ios` process tree and silently abort a TestFlight upload mid-asset-transfer. Use targeted PID kills or `xcrun simctl shutdown` / `adb emu kill` instead. Symptom: altool log stops mid-`UPLOAD_COMPLETE`-waiting phase, no `UPLOAD SUCCEEDED` line, IPA still intact. Recovery: re-run `xcrun altool --upload-app` directly from the IPA.
13. **After Xcode auto-updates, purge `~/Library/Developer/Xcode/DerivedData/Qariah-*` before the next `pod install` / `npm run ios`.** `ios/Podfile` opts into prebuilt React-Core (`RCT_USE_PREBUILT_RNCORE=1` + `RCT_USE_RN_DEP=1`) which fetches versioned CDN tarballs on `pod install`. When the fetched binaries ship a new ABI but DerivedData still has the previous toolchain's compiled `RNScreens.framework` cached, an `unowned` ref RNS holds to a React-Core object becomes invalid → on app launch the sim Debug build crashes with `swift_abortRetainUnowned` + `swift_unknownObjectUnownedLoadStrong` inside `RNSTabBarAppearanceCoordinator.updateTabBarItem:` / `RNSImageLoadingHelper.loadImageFromSource:` completion block. Release/TestFlight unaffected (Release optimizer elides the unowned-load path). Confirmed 2026-05-17 after Xcode 26.5 auto-update on 2026-05-14 — wasted ~hour misattributing to a real RNS library bug before the discriminator probe (`rm -rf` DerivedData + `pod install` + clean `xcodebuild`, NO source changes) cleared it. Pairs with the existing post-Xcode-update rule about `xcodebuild -downloadPlatform iOS`. **2026-05-26 corollary** — Sentry "users" count distinct device IDs, not distinct prod humans. The QARIAHV2-5 SIGABRT showed "3 users" but every event was on `device.model_id: simulator` + `environment: development` + `Build Type: simulator`; the three "users" were three sim instances (DerivedData rebuilds + internal devs), not three prod users. Before escalating any iOS native crash, check the Sentry `device.model_id` + `environment` tags first. We now drop `environment === 'development'` events at the `Sentry.init beforeSend` hook in [app/_layout.tsx](app/_layout.tsx) so this class doesn't pollute prod data again.
14. **External-state writes from parallel sprints are NOT git-mergeable.** Before any R2 catalog mutation (live `catalog-v1.json` + versioned `catalog/history/v{N}.json` + `catalog-version.json` + audit log), ops-console catalog write, or TestFlight upload, verify `qariah-main` HEAD matches the base your worktree branched from, OR confirm that no other open work order claims the same external state (the `### External state` section of each `work-order` issue, `node scripts/work-start.mjs --list`; before 2026-11-26, `planning/ACTIVE_SPRINTS.md`). Live R2 was inconsistent for ~30 min on 2026-05-18 between v11 (Sprint 19 slug backfill) and v12 (off-sprint surah_metadata + photo cache-bust bundle) because both branches wrote without this check — recovered via 3-way merge of catalog JSON, but the live blob served stale slugs during the window. Git resolved itself; R2 did not. The `qariah-post-sprint` skill's Step 14 pre-flight encodes this check; the `qariah-sprint-kickoff` skill's Step 0.5 surfaces overlap at scope time so it never gets to write-time.
15. **A debug build is NOT a valid signal for responsiveness — only for "does it launch / render / function."** A debug build runs the dev JS bundle over Metro: JS executes 5–10× slower than release, dev-mode assertions + LogBox + the inspector bridge are live, images/bitmaps aren't optimized, and memory footprint balloons (debug PSS ~1.45 GB vs a few hundred MB in release). On an older, low-RAM physical device this reads as "basically unusable" even when the code is perfectly fine. Confirmed 2026-05-31 on a Pixel 3 (2018, 4 GB RAM, Android 12) running the debug boot-gate APK: `Choreographer: Skipped 86 frames`, GC freeing 66–72 MB of Large-Object-Space every 1–2 s with 150–180 ms pauses, only 11 frames rendered across 6 scroll swipes, `gfxinfo` "Number High input latency: 20" — all artifacts of the build variant + 4 GB device, zero code involvement. **Functional boot-gate (launches past splash, catalog loads) is fine on debug. Any judgment about responsiveness, scroll smoothness, jank, or "is this fast enough" MUST come from a RELEASE build (a release APK via `scripts/android-archive.sh`; `--configuration Release` on iOS) — never from a debug-over-Metro build, and especially not on a low-RAM device.** When leaving a build on a physical device for a user to try, leave a *release* build (standalone, no Metro) unless they're actively iterating on uncommitted JS.
16. **A fix that lands on a release branch (any `release/*` or `hotfix/*` branch) ALWAYS lands on `qariah-main` too.** The rule is one-directional. A release branch is cut only when a release must ship off a base that is not current `qariah-main`, so it is a temporary line — anything left on it alone disappears at the next release cut, and the bug returns in the next version. Land the fix on `qariah-main` in the SAME sprint. The two branches sit on different Expo majors, so port it and re-run the gates rather than cherry-picking in bulk; if it genuinely cannot travel, record why in `DIVERGENCE_LEDGER.md`. **The reverse is not required.** `qariah-main` is the trunk. A fix may sit there alone — not every fix belongs in the release currently shipping, and there is not always a release branch open. Check the current debt with `bash scripts/forward-port-debt.sh` (read-only, 14-day window; on the Mac, `~/.claude/bin/qariah-forward-port-debt.sh` runs the same file); the weekly retro runs it every second week. Read the "on the release branch, NOT on `qariah-main`" half as the violation; the other half is informational. Live example on 2026-09-03: `c1dc51c3 fix(audio): recover a wedged source when no press can reach play()` (TECH_DEBT #204) sat on `release/3.2.0-pre-sdk56` alone.

## The three gates (Graph v2)

Every lane passes three gates at `qariah-main`: an interactive session, a scheduled run, a sprint and a worker (owner, 2026-11-26, D1 A). The contract is `docs/operations/graph-v2.md`. The procedures are in `docs/operations/standing-rules/process-agents.md`.

1. **Gate 1 — the work order.** Before the first edit, run `node scripts/work-start.mjs` in the worktree. It opens or adopts a `work-order` issue and writes `.claude/.work-order`. A records change (docs, records, ledgers) needs no work order. In an interactive session, the hook `.claude/hooks/qariah-work-order.sh` denies an edit that has no work order. The open `work-order` issues are the live registry (`node scripts/work-start.mjs --list`); `planning/ACTIVE_SPRINTS.md` stays as history.
2. **Gate 2 — the PR contract.** Each PR body has the `### Verification` block of `.github/PULL_REQUEST_TEMPLATE.md`. The check `pr-contract` (`scripts/pr-contract.mjs`) reads it. The check is advisory until 2026-11-29, and then it fails a PR.
3. **Gate 3 — the release train.** One daily run builds the head of `qariah-main`, runs the device cases, uploads the internal beta, and adopts the `Lane: train` PRs.

Before a session ends, it writes a close note: `node scripts/work-close.mjs --order=<n> --outcome=DONE|PARTIAL|BLOCKED|FAILED`. A sprint is one lane: `qariah-sprint-kickoff` opens its work order, and `qariah-post-sprint` closes the sprint.

## Inherited tooling and standards (from Bayaan)

- `.eslintrc.cjs`, `.prettierrc.json`, `tsconfig.json` — inherited verbatim, used as-is.
- `.github/workflows/lint.yml`, `test.yml` — inherited.
- `CONTRIBUTING.md` — read alongside `CONTRIBUTING-QARIAH.md`. Bayaan's rules apply (Prettier + ESLint + TS strict, no console.log, AI assistance marked with `// @ai`).
- Versioning: semantic versioning from git tags; build number = commit count (per Bayaan's `scripts/generate-version.js`). Reset for Qariah's independent version line.

## Upstream Bayaan collaboration

Two ongoing tracks of upstream PRs from this side:

1. **Cross-fork seams** (`XF-NNN` track) — multi-tenancy refactors that let Qariah diverge at config layer (branding, feature flags, catalog provider). The `RFC-007 (XF-pilot)` PR ([thebayaan/Bayaan#235](https://github.com/thebayaan/Bayaan/pull/235), merged 2026-05-06) shipped the first three: `config/branding`, `config/featureFlags`, `CatalogProvider`. New XF RFCs open as Qariah-side product needs surface and the `upstream-first-refactor-check` skill flags them as multi-tenant candidates.
2. **Goodwill / chore PRs** — build pipeline fixes, CI rule additions, ESLint helpers, version-sync guards. Authored opportunistically when working in the Bayaan tree surfaces a sharp edge.

**The earlier `@bayaan/audio` and `@bayaan/mushaf` package extraction work is paused** as of 2026-05-10. A late audit found Qariah inherits Bayaan's audio + mushaf code verbatim and never modifies it — the speculative "merge conflicts every week" problem the extraction was solving didn't exist. The merged work from that era (RFCs 001–006) sits on `upstream/develop` as benign infrastructure. See `archive/README.md` in the private GitHub repository [`omar-zarka/bayaan-platform`](https://github.com/omar-zarka/bayaan-platform/blob/master/archive/README.md) for the full context. **Qariah-side planning should not assume the audio/mushaf packages are coming.**

## Maintainer alignment

Osman (@OKKHALIL3, GitHub) is the Bayaan maintainer. He is aligned on Qariah being a sister fork. Communicate before pushing any non-trivial multi-tenant refactor PR upstream — keep the trust budget positive by shipping focused PRs with doc + code together and both-platform build verification.

## Quick reference: where to find things

- Plan / strategy: `planning/qariah-v2-rebuild-plan.md`
- ADRs: `planning/adr-qariah-*.md`
- Backend / data / auth: `planning/qariah-v2-backend-plan.md`
- Tech debt register: `TECH_DEBT.md` (open rows only — governance companion to `DIVERGENCE_LEDGER.md`) + `TECH_DEBT_ARCHIVE.md` (resolved rows, audit trail). IDs are permanent across both; the `Next TECH_DEBT id` marker at the top of `TECH_DEBT.md` is authoritative for the next free number.
- Working memory: `~/.claude/projects/<slug>/memory/`. Derive `<slug>` from `$HOME` each time: `-$(printf %s "${HOME#/}" | tr / -)-claude-qariah-v2` (for example `-Users-omarzarka-claude-qariah-v2`). Never write the slug as a literal: it encodes the macOS user name, and it changed with each account move (2026-08-30, 2026-10-03).
- Skills: `.claude/skills/` (project-aware) + `~/.claude/skills/` (cross-project)
- **Sprint lifecycle (run in order):** `qariah-sprint-run` = autonomous wrapper, two human gates only (approve scope, review outcome) + auto-publishes **internal/beta only** → it chains `qariah-sprint-kickoff` (context + scope) → `qariah-sprint-execute` (per-task isolated-subagent loop + two-stage review + bug-class-routed verification) → `qariah-post-sprint` (**adopt the daily loop's draft PRs (Step 0.6)** + close + `/code-review` + `/security-review` when warranted + Tier-2 boot-gate + **regression-suite update (Step 6.5)** + beta publish). Verification tiers / "full regression: when & when-not": `docs/operations/verification-tiers.md`; the **3-stage device-validation pipeline** (Stage 1 boot gate → Stage 2 full regression on a risk trigger or an RC, local first or BrowserStack → Stage 3 internal beta) and its **case catalog** (every device test case by id, with its stage; release test plans name cases by id): `docs/operations/regression-test-plan.md`. Standing functional tests: `data/__tests__/catalog-contract.test.ts` + `config/__tests__/branding-invariants.test.ts`; device-behavior checks = the **`.maestro/` smoke + regression suites** (portable local↔BrowserStack; `flows/smoke/` = the Stage-1 boot gate, verified on the Pixel 3) run by `qariah-boot-gate-verify`, plus ad-hoc ADB tap/screencap/logcat for what a flow doesn't cover yet. **The daily triage fix-loop drafts PRs but never merges; a sprint adopts + lands them at close** (its Tier-2 gate is the device verification they wait on). Publish-guardrail hook: `.claude/hooks/qariah-publish-guard.sh` (always blocks force-push/`--no-verify`/amend; blocks public-beta/prod during an autonomous run via the `.claude/.autonomous-run` marker, except the exact Promoter commands of an approved public beta (Omar's `go public-beta` reply) or of the weekly production start (D5 A, 2026-11-26: the last clean public beta each week, unless Omar replied `hold prod`; `docs/operations/standing-rules/versioning-publishing.md`); wired through the COMMITTED `.claude/settings.json` since 2026-09-27, together with the run-limits hook `.claude/hooks/qariah-run-limits.sh`; check both with `bash .claude/hooks/test-guards.sh`).
- **Other ops skills:** `qariah-incident` (active prod fire — wraps `engineering:incident-response` + the attribution checks) · `qariah-hygiene-sweep` (proposal-only docs/state audit; the weekly retro runs it every second week since 2026-11-06) · `qariah-triage-remediate` (work the filed-issue backlog) · `qariah-boot-gate-verify` (hard-rule #5) · `divergence-audit` (quarterly).
- **Cloud routines:** prompts in `.claude/routines/`; setup, cutover switch and rollback in `docs/operations/cloud-triage.md`. Since 2026-10-03 the daily triage runs as the cloud routine `qariah-daily-triage` and posts the `Daily card`; the Mac task `qariah-daily-triage-fix-loop` keeps Steps 3 and 3.5 (draft PRs) only (`triageRunsInCloud: true` in `docs/operations/auto-sprint-policy.json`). **That Mac task is DISABLED on the `omarzarka` account** (found 2026-10-06; its last run-health line, `task=drafts`, is from the old account on 2026-10-03). So no draft PRs come from the Mac, and the Mac-only owner checks do not run; the cloud card names them on a `Mac only, not checked` line. The quarterly divergence audit is the cloud routine `trig_01E3Q791sFUjBYWzfc8WjjbL`.
- **System map:** `docs/operations/system-map.html` — visual of how the skills / GitHub Actions / daily loop / sprint pipeline fit together (signals → GitHub Issues → daily fix loop → sprint adopt → verified beta → upstream, with guardrails).
- **Graph v2 (owner decision 2026-11-26, live since 2026-11-26):** `docs/operations/graph-v2.md` is the contract. Every agent passes three gates: a work order at the start, the PR contract check at the merge, and the release train. Four shared services own the disk, the devices, the usage limit and the owner's attention. Where the contract and `docs/operations/feedback-graph.md` disagree, the contract wins.
- **Feedback graph:** `docs/operations/feedback-graph.md` + `.html` — node/edge contracts feedback → triage → root cause → fix → verify → publish → close-loop: the evidence-gated promotion edge (`loop-actionable`), the **daily auto-sprint** (`docs/operations/auto-sprint-policy.json`, 3pm PT, internal beta, auto-merge; disabled during the Android vc2027 soak), `prod-close.mjs`, review replies, and the deferred email lane.
- **Single-device lock:** there is ONE Pixel; `scripts/with-device-lock.sh` is a dependency-free re-entrant cross-process mutex (atomic `mkdir`, no `flock` on macOS) that serializes it so a parallel boot-gate / triage-loop smoke / Maestro run can't collide (worst case: the Maestro instrumentation wedge). `scripts/android-device-smoke.sh` self-locks; `qariah-boot-gate-verify` + the `.maestro/` run blocks wrap their device commands. Details: `.maestro/README.md` "Device contention".

## Standing rules (consolidated 2026-07-19)

Standing rules are the durable operational rules of this repository. Hard rules (above) outrank them. Each theme has its own file in `docs/operations/standing-rules/`. A session does not load these files by default: read the file that matches your task before you start. A skill that does the work names the theme files that it needs. Origins are tagged in each rule (SNN = Sprint N; dates = non-sprint entries). The full narrative of a rule is in the retro and the handoff of its origin: `planning/retro-*` and `planning/handoffs/*`.

New rules land in the right theme FILE at sprint close. A dated entry may narrate a rule. Before you move an entry to `docs/operations/claude-md-history.md`, its rules must exist in a theme file. The theme files and their start text are in `docs/operations/standing-rules/README.md`.

Index. Read the file when the condition is true:

- Before an iOS build, archive, `pod install`, Xcode change, TestFlight upload or an iPhone or simulator test: read `docs/operations/standing-rules/ios-build.md`.
- Before an Android build, Gradle run, emulator or device test, `adb` command or Play upload step: read `docs/operations/standing-rules/android-build.md`.
- Before a version bump, a store upload, a rollout change, a beta or production release, or a release note: read `docs/operations/standing-rules/versioning-publishing.md`.
- Before you touch the catalog, R2, the ops console, or any other external state: read `docs/operations/standing-rules/catalog-r2.md`.
- Before an upstream sync, an absorption, an upstream PR or RFC, or a change in an upstream file: read `docs/operations/standing-rules/fork-upstream.md`.
- Before you write or run a test, a boot gate, a device check, a Maestro flow or CI steps: read `docs/operations/standing-rules/verification-testing.md`.
- Before you change a screen, a list, a sheet, navigation, or other React Native UI code: read `docs/operations/standing-rules/rn-ui.md`.
- Before you change QF sign-in, OAuth, scopes or the QF SDK calls: read `docs/operations/standing-rules/qf-oauth.md`.
- Before you triage a crash, a Sentry, PostHog or Play vitals signal, or you change telemetry: read `docs/operations/standing-rules/observability.md`.
- Before you publish the source mirror, or you change the leak guard, a licence or a privacy text: read `docs/operations/standing-rules/oss-mirror.md`.
- Before a sprint close, an agent or worktree setup, an automation or scheduled-task change, or a doc or memory change: read `docs/operations/standing-rules/process-agents.md`.

### Always-on rules (these apply to each task)

- **Branding has one script for CI and local runs: `bash scripts/check-branding.sh`.** It runs the JS/TS scan and `scripts/check-native-branding.mjs` (user-visible "Bayaan" in Swift, Kotlin, XML, plist, String Catalogs). Override native brand text through an RFC-021 seam (a String Catalog entry, an app resource of the same name), never by an edit of upstream native code (S46).
- **Put Qariah text in the `qariah` i18n namespace, and Qariah wording of an upstream key in `i18n/overrides/<lang>.json`.** Never edit an upstream locale file (`i18n/locales/<lang>/<namespace>.json`): it stays byte-identical to upstream, so a sync does not conflict on it. Generate the Arabic from the review pack in `planning/pass-c/arabic-review/` with the scripts (`scripts/i18n-qariah-from-review.mjs`, `scripts/native-strings-from-review.mjs`, `scripts/catalog-arabic-names.mjs`); do not type Arabic by hand (S47).
- **One label stops the scheduled runs** (owner, 2026-11-06). The label `pipeline-paused` on the Daily card stops every scheduled run at `run-start.sh` (exit 3, the run posts SKIPPED); `off:<task>` stops one task. Remove the label to start again: the next firing runs. A failed label read does not stop a run. The weekly retro adds `off:<task>` when a task failed half or more of its runs two weeks in a row (`scripts/failure-budget.mjs`), and files one owner-queue item with the cause; it never turns the Steward or itself off, and only the owner removes an `off:` label. A day with no `run-health` line is reported, never counted as a failure: an off Mac is no reason to turn a task off.
- **Open every PR as a draft, and run `gh pr ready` when the work is complete** (owner, 2026-11-01). The push checks (`test.yml`, `lint.yml`, `qariah-checks.yml`, `url-leak-guard.yml`) skip a draft, to save GitHub minutes. They run when the PR becomes ready, and on each later push; `gh pr ready --undo` stops that. Run `node scripts/ci-local.mjs --pr` before you mark a PR ready. A skipped check is not a pass: merge only after the checks ran on the head commit. A loop draft has no CI result until it is ready, so CI FOLLOW-UP shows only its conflicts.
- **A session merges its own PR when the PR contract is green (D2 A, owner 2026-11-26).** Merge with a merge commit (`gh pr merge <n> --merge`), and only after `gh pr checks <n>` shows every check on the head commit as pass, `pr-contract` included. A PR with `Lane: train` waits for the train: the train adopts and merges it, never the session. After the merge, write the close note (`node scripts/work-close.mjs`).
- **A scheduled run ends after its report. Owner follow-up starts a NEW session** (2026-09-27). A desktop scheduled task skips a firing while its previous run is still in progress, so a scheduled session that turns into owner work can silently cost the next day's run ([desktop scheduled tasks](https://code.claude.com/docs/en/desktop-scheduled-tasks)). In a scheduled session, answer only short questions; for real work, say "Start a new session for this, so tomorrow's run is not skipped." Every scheduled run starts with `scripts/run-start.sh <task>` and ends with `scripts/run-end.sh <task> <status>`, which posts a `run-health` line on the pinned "Daily card" issue.
- **An unattended run does not use AskUserQuestion, and never leaves a finding as prose: it files an `owner-queue` issue and ends the run (2026-11-04).** An unattended run has nobody to answer it: a run that waits for an answer is skipped the next day and nobody is told. The queue is how the owner gets asked. `node scripts/owner-queue.mjs ask --kind=decision|action|info --title=... --body-file=... --run=<task>` files one issue with the exact reply text; the Steward (the cloud routine `.claude/routines/qariah-steward.md`, every 4 hours) answers it, hands it to the Fixer with an Evidence block, opens a small docs PR, or escalates an owner-only item (an assignment and a phone push from `owner-push.yml`, with one email only when the push is not delivered; P0 at once, P1 in one 9am PT batch, 5 a week or fewer). The report's "What Omar must do" lists issue numbers only. After `run-end.sh` the run is over: the run-limits hook denies a write in that session for 24 h (`RUN OVER`), and a no-op Promoter firing archives its own session. The Mac hooks `Notification`, `StopFailure` and `SessionEnd` (`scripts/notify-owner-queue.sh`) file `a run waits` or `a run failed` for a scheduled run, and nothing for an interactive session. Why: on 2026-11-03 the Auditor's findings got no issue, its session stayed open 24 h and merged PR #753 itself, and a report asked the owner to free 7 GB while the card said `none`.
- **Never point a scheduled task, cron, or any unattended job at a path inside `~/claude/qariah-v2`.** That checkout does not stay on `qariah-main` — it is routinely parked on `release/3.2.0-pre-sdk56`, which carries no `.claude/scheduled-tasks/`. On 2026-09-04 `link-scheduled-tasks.sh` symlinked both live task files into it, a branch switch made the targets vanish, and the daily loop's firing was skipped with no error surfaced — `lastRunAt` stayed on 09-03 and the scheduler advanced to 09-05. A missing task file is a SILENT skip, not a failure anyone gets told about. The tracked copies now live in a DETACHED worktree pinned to `origin/qariah-main` (`$QARIAH_TASKS_TREE`, default `~/claude/.qariah-tasks`); detached on purpose, because a worktree holding the branch would break the loop's own `git checkout qariah-main`. The script now refuses to run when that worktree is absent rather than falling back to the checkout.
- **Gate a commit on a check with `&&`, never `;`** (2026-08-15). A `check.sh; git commit && git push` chain pushed while `check-url-leaks.sh` was exiting 1. The guard is only a guard if the failure stops the chain.
- **The publish guard reads `-f` anywhere in a command that runs `git push` as a force-push.** Keep `rm -f` and `git push` in separate Bash calls (S51).
- **Use the `qariah-runner` agent type (Sonnet) for builds, archives, uploads, device runs, CI watches and read-backs.** Use the default model (Opus) for root-cause work, code review, design and new code. The agent file is `.claude/agents/qariah-runner.md` (2026-11-08).
- **Start a new agent with a short brief for each new task.** Do not resume a finished agent for a different task: a resumed agent sends its whole transcript again on each turn (one build agent reached about 900K tokens on 2026-11-08). End a session when its work is done; start a new session for unrelated work.

## Last updated

2026-11-08 — **Sprint 52: Qariah on iPad (Pass D + the iPad screens + the ayah side panel); PR [#800](https://github.com/omar-zarka/qariah-v2/pull/800) (draft).** GATE 1 path A (owner, 2026-11-07). Retro: `planning/retro-sprint-52.md`. Handoff: `planning/handoffs/handoff-sprint-52.md`.

1. **Pass D:** upstream `64f675a5d` merged (`ced2bf25f`): Expo SDK 58, React Native 0.88.1, Bayaan's iPad layout. 137 conflicts; no lost seam. The screens, worklets and expo-audio 57 patches and (at the base merge) the Skia #777 patch retire.
2. **Qariah iPad screens:** Listen "Browse by" card and shelves, the profile hero details (`TabletReciterHero` `details` slot), Personal Notes and Reflections in the sidebar, the Settings split from one source of sections, the Surahs carousel, prompts as centred cards, the Upload row gated on `userUploads`.
3. **New:** the ayah side panel (360 pt from a 900 pt window, a centred card below; drafts kept across a width change) and the 420 pt spread floor.
4. **Verification:** Tier 1 green; Tier 2 on the Pixel 3, the Galaxy A10s and the test iPhone; the iPad checks on the Android tablet emulator (iOS simulators cannot be driven, #407); ayah-panel test plan 18 PASS, 0 FAIL, 7 BLOCKED. TECH_DEBT #402–#410.

New standing rules (2026-11-08), folded into "Fork discipline", "Verification & testing", "RN / UI component gotchas" and "Process, agents & docs" above.

Older entries, the dated history and the older sprints: `docs/operations/claude-md-history.md` (not loaded in each session).
