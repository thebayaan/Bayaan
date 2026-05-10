# Qariah v2 — Claude Operational Doc

This file is the single source of truth for Claude Code sessions working in `~/claude/qariah-v2`. Read this first on every cold-start session.

---

## What this repo is

Qariah v2 is a **fork-and-rebrand of `thebayaan/Bayaan`**. We inherit Bayaan's full UI/UX/feature surface verbatim and override only at well-defined seams:

1. **Branding** (`config/branding.js` + `config/branding.d.ts`) — app name, links, icons, colors. CJS at runtime so Expo CLI's `@expo/require-utils` can `require()` it from `app.config.ts`; sibling `.d.ts` carries literal-narrow types for TS callers.
2. **Feature flags** (`config/featureFlags.ts`) — hide features Qariah doesn't ship
3. **Audio catalog** — Qariah's female-reciter catalog at a different CDN, schema-aligned with Bayaan
4. **Auth** — QF OAuth (`services/auth/`); Bayaan has none
5. **User-state sync** — QF user-data API (`services/userState/`); Bayaan stores locally only

For the full reasoning, see `planning/adr-qariah-0001-fork-and-rebrand.md` and `~/.claude/plans/dapper-chasing-pinwheel.md`.

## Repo topology

| Path | Purpose | Versioned? |
|---|---|---|
| `planning/` | Sprint plans, ADRs, backend plan | Yes |
| `config/` | Branding (`branding.js`+`.d.ts`) + feature flags (Qariah's override layer) | Yes |
| `services/auth/`, `services/userState/` | Qariah-only divergence — QF OAuth + sync | Yes |
| `assets/data/catalog.json` | Bundled fallback reciter catalog | Yes |
| `data/reciters-fallback.json` | Replaced with Qariah's catalog (Bayaan schema preserved) | Yes |
| `DIVERGENCE_LEDGER.md` | Single source of truth for fork debt | Yes |
| `CONTRIBUTING-QARIAH.md` | Fork-specific contribution rules layered on Bayaan's `CONTRIBUTING.md` | Yes |
| `.github/workflows/branding-conformance.yml` | CI lint against hardcoded brand strings | Yes |
| `.claude/skills/` | Project-aware skills (sprint kickoff, post-sprint, upstream-first refactor check, divergence audit) | Yes |
| `.claude/scheduled-tasks/qariah-upstream-sync/` | Weekly upstream-sync cron | Yes |
| Everything else | Inherited from Bayaan upstream | Yes (via merges) |

## Branch model

- `qariah-main` — primary working branch. Tracks `origin/qariah-main`. Periodically merges `upstream/develop`.
- `chore/upstream-sync-{date}` — created weekly by the `qariah-upstream-sync` cron; reviewed manually before merging.
- `qariah/{feature}` — feature branches off `qariah-main`. PR'd into `qariah-main`.

## Operating principles (hard rules)

1. **Multi-tenant first.** Before adding any divergent change, ask: "can this be a multi-tenant config in Bayaan?" Run the `upstream-first-refactor-check` skill. Default to upstreaming.
2. **Feature flags, not deletions.** Hide upstream features via `config/featureFlags.ts`. Never delete code that exists in Bayaan — deletions cause merge conflicts on every weekly sync.
3. **DIVERGENCE_LEDGER.md** is the single source of truth for fork debt. Update on every divergence in the same PR.
4. **Branding-conformance lint is a hard CI gate.** No hardcoded "Bayaan" or "thebayaan.com" outside `config/branding.{js,d.ts}` (or the CI allowlist).
5. **Boot-gate verification.** A sprint or PR is not done until both `npm run ios` and `npm run android` build and launch past splash. Typecheck-passing is not enough.
6. **No force-push.** Ever.
7. **No `--no-verify`.** Ever.
8. **Never amend commits.** Always new commits — pre-commit hook failures mean the previous commit didn't happen.
9. **30-minute tick budget for the upstream-sync cron.** If exceeded, abort and surface.

## Sprint cadence

Sprints run in worktrees. Each sprint:

1. **Kickoff:** Run `qariah-sprint-kickoff` skill. Reviews divergence ledger + pending upstream merges. Sets up worktree.
2. **Work:** In worktree branch. Use `upstream-first-refactor-check` before any divergence.
3. **Close:** Run `qariah-post-sprint` skill. Boot-gate verify, retro, update divergence ledger, branding-conformance lint.

## Inherited tooling and standards (from Bayaan)

- `.eslintrc.cjs`, `.prettierrc.json`, `tsconfig.json` — inherited verbatim, used as-is.
- `.github/workflows/lint.yml`, `test.yml` — inherited.
- `CONTRIBUTING.md` — read alongside `CONTRIBUTING-QARIAH.md`. Bayaan's rules apply (Prettier + ESLint + TS strict, no console.log, AI assistance marked with `// @ai`).
- Versioning: semantic versioning from git tags; build number = commit count (per Bayaan's `scripts/generate-version.js`). Reset for Qariah's independent version line.

## Upstream Bayaan collaboration

Two ongoing tracks of upstream PRs from this side:

1. **Cross-fork seams** (`XF-NNN` track) — multi-tenancy refactors that let Qariah diverge at config layer (branding, feature flags, catalog provider). The `RFC-007 (XF-pilot)` PR ([thebayaan/Bayaan#235](https://github.com/thebayaan/Bayaan/pull/235), merged 2026-05-06) shipped the first three: `config/branding`, `config/featureFlags`, `CatalogProvider`. New XF RFCs open as Qariah-side product needs surface and the `upstream-first-refactor-check` skill flags them as multi-tenant candidates.
2. **Goodwill / chore PRs** — build pipeline fixes, CI rule additions, ESLint helpers, version-sync guards. Authored opportunistically when working in the Bayaan tree surfaces a sharp edge.

**The earlier `@bayaan/audio` and `@bayaan/mushaf` package extraction work is paused** as of 2026-05-10. A late audit found Qariah inherits Bayaan's audio + mushaf code verbatim and never modifies it — the speculative "merge conflicts every week" problem the extraction was solving didn't exist. The merged work from that era (RFCs 001–006) sits on `upstream/develop` as benign infrastructure. See `~/claude/bayaan-platform/archive/README.md` for the full context. **Qariah-side planning should not assume the audio/mushaf packages are coming.**

## Maintainer alignment

Osman (@OKKHALIL3, GitHub) is the Bayaan maintainer. He is aligned on Qariah being a sister fork. Communicate before pushing any non-trivial multi-tenant refactor PR upstream — keep the trust budget positive by shipping focused PRs with doc + code together and both-platform build verification.

## Quick reference: where to find things

- Plan / strategy: `planning/qariah-v2-rebuild-plan.md` + `~/.claude/plans/dapper-chasing-pinwheel.md`
- ADRs: `planning/adr-qariah-*.md`
- Backend / data / auth: `planning/qariah-v2-backend-plan.md`
- Tech debt register: `TECH_DEBT.md` (governance — companion to `DIVERGENCE_LEDGER.md`)
- Working memory: `~/.claude/projects/-Users-omarzarka-claude-qariah-v2/memory/`
- Skills: `.claude/skills/` (project-aware) + `~/.claude/skills/` (cross-project)

## Last updated

2026-05-09 — Sprint 9 (upstream sync absorption + lint hardening + tooling polish) **CLOSED** same-day kickoff + close. Worktree at `~/claude/qariah-v2-sprint-9`. ~3 hr foreground. Detail in `planning/retro-sprint-9.md` + `planning/handoffs/handoff-sprint-9.md`.

Headline: **9 of 10 outstanding upstream PRs landed in `thebayaan/Bayaan` between Sprint 8 close and Sprint 9 kickoff.** Sprint 9 was pure debt paydown — absorbed all 9 (20 commits) via single merge `37830ca`, status-flipped 7 ledger rows + 7 TECH_DEBT rows to Resolved/Merged, cleared 197 of 236 ESLint findings (83%), fixed 2 real prop-drop bugs (showFollowAlong on Browse + Circular reciter cards — same class as the Sprint 7 ReciterImage fix that became #244), shipped `verify-version-sync.js --fix` (TECH_DEBT #39 RESOLVED), refreshed Android boot-gate, and filed 2 new upstream PRs (#251 verify-version-sync, #252 showFollowAlong cards).

Sprint 9 deliverables:
- **S9.1 Upstream sync** — 20 commits absorbed. PRs landed upstream: #237, #238, #239, #240, #241, #243, #246, #247, #248. 11 conflict files all resolved without behavior loss.
- **S9.2 Ledger + TECH_DEBT cleanup** — 7 ledger rows flipped to Resolved 9; 7 TECH_DEBT rows flipped to MERGED Sprint 9; bonus call-site cleanup of 3 require()-style branding imports → upstream's import idiom (drops 3 eslint-disable directives).
- **S9.3 ESLint triage (TECH_DEBT #35 partial)** — 236 → 39 findings. 195 cleared via single file-level disable on `components/Icons.tsx` (shared IconProps interface; styling switches not data props — not the bug class the rule guards against). 2 real bugs fixed: `BrowseReciterCard` + `CircularReciterCard` declared `showFollowAlong?: boolean` but never destructured / rendered the badge; only `ReciterItem.tsx` was rendering it.
- **S9.4 Android boot-gate** — `qariah_pixel_7` emulator. `npm run android` build green; install green (after `adb uninstall` workaround for stale debug-keystore install); JS bundle loaded; full Qariah onboarding rendered. Visual evidence captured.
- **S9.5 verify-version-sync.js --fix (TECH_DEBT #39 RESOLVED)** — auto-sed-patches working tree on drift; fork-agnostic Info.plist discovery; wired into `scripts/ios-archive.sh` so archive helper auto-patches instead of failing fast. Closes Sprint 8 S8.6's moving-target failure pattern.
- **S9.6 Upstream PRs** — #251 (verify-version-sync, pairs with merged #241); #252 (showFollowAlong cards, same drop-the-prop pattern as #244).

**5 upstream PRs in flight** at `thebayaan/Bayaan` post-S9: #244, #245, #249, #251, #252.

Deferred to Sprint 10:
- TECH_DEBT #35 finish — remaining 39 findings (~26 RN renderItem false positives + ~13 real-bug candidates). Goal: flip rule from `'warn'` → `'error'`.
- TECH_DEBT #36/#37/#38 follow-ups (user S8.6 work).
- PostHog dashboards UI build-out.
- Sentry alerts UI (3 rules).
- App Store Connect listing UI paste-in.
- Real-device walkthrough of TestFlight 827 (user-paced, in progress).
- F path / v1 keystore handoff.
- Phone screenshots for stores.
- Bio CSV ingestion.
- Re-prebuild iOS before next archive (Sprint 5's prebuild output drifting; `--fix` flag now handles).

**Boot-gate:** iOS `expo export` ✅; `tsc --noEmit` ✅ COMPLETELY CLEAN. Android device launch ✅ refreshed on emulator (Sprint 7 post-close was 2 sprints ago — done within standing rule's 2-sprint cap). Branding-conformance lint ✅ GREEN.

**New standing rules (Sprint 9):**
- For stacked Edits to a single file, **serialize** the tool calls — multi-Edit batches in one tool block can silently no-op.
- Cold emulator with stale debug install: **`adb uninstall com.qariah.app` first** before `npm run android` to skip the install-fail cycle.
- **Direct `am start -n <pkg>/.MainActivity`** > `monkey` for Android boot-gate launch — more reliable.
- **Survey-then-attack** on inherited lint surfaces — bucket findings by prop / file frequency before per-case triage. Cleared 195 in one stroke after the survey told us where to aim.
- **Data-prop drops are bugs; styling-switch drops are convention.** Use this lens to disposition `react/no-unused-prop-types` findings. The bug class the rule guards against is a caller's data being silently dropped.

---

## Sprint 8 (closed 2026-05-07) — kept for context, will move to archive next sprint

2026-05-07 — Sprint 8 (post-launch validation + observability + lint hardening) **CLOSED** same-day kickoff + close. Small/focused sprint on `qariah-main` (Sprint 7 precedent). ~4 hr foreground + parallel background agents. Detail in `planning/retro-sprint-8.md` + `planning/handoffs/handoff-sprint-8.md`.

Headline: **TestFlight 3.1.0 (827) UPLOADED end-to-end via the new CLI flow** — first qariah-v2 build to validate Sprint 7 post-close infrastructure (TECH_DEBT #32 + #33 API-key auth + Xcode-standard archive path) without GUI fallback. Delivery UUID `138857c6-e6fe-4fad-b38e-ab1641c20872`. Build 827 carries: ReciterImage prop-drop fix, synthetic Sentry crash button (Settings → About 5-tap on version), user's parallel S8.6 home rows + 'local' timing source feature (1096 LOC), and Sprint 8 governance.

Sprint 8 deliverables:
- **S8.5 ESLint rule** `react/no-unused-prop-types` at `'warn'` — 236 inherited findings (TECH_DEBT #35 triage). Bayaan has same count exactly (PR #248).
- **S8.4 Q2 audit follow-ups** — 3 status corrections + 3 upstream PRs filed (#245 tsx standardization, #246 Claude Code tooling docs, #247 catalog URL verifier). Candidate C dropped (covered by existing #243).
- **S8.3 synthetic crash button** — production-safe 5-tap-on-version gesture. Pending user trigger after build 827 install.
- **S8.6 (mine) — iOS rebuild via new CLI flow** — succeeded; validates S7 post-close infra.
- **User parallel "S8.6"** — home browse-by-region/translation rows + 'local' timing + most-played-reciters + 8 ledger rows + 3 TECH_DEBT (#36/#37/#38). Independent of plan's S8.6.

**10 upstream PRs in flight** at `thebayaan/Bayaan`: #237, #239, #240, #241, #243, #244, #245, #246, #247, #248.

Deferred to Sprint 9:
- S8.1 real-device install of build 827 + walkthrough (USER, ~30 min).
- S8.2 PostHog dashboards build-out (USER UI, ~2-3 hr; spec at `planning/posthog-dashboards.md`).
- S8.3 Sentry alerts UI + synthetic crash trigger (USER UI; ~30 min).
- TECH_DEBT #35 triage (236 lint findings).
- TECH_DEBT #36/#37/#38 follow-ups (user's parallel work).
- App Store Connect listing UI paste-in.
- Android device boot-gate refresh (1 sprint stale).
- F path decision (v1 keystore handoff).

**Boot-gate:** iOS TestFlight 827 ✅ end-to-end CLI. `expo export` ✅ both. `tsc --noEmit` ✅ COMPLETELY CLEAN. Branding-conformance lint ✅. Android device launch: 1 sprint stale, refresh in S9.

**New standing rules (Sprint 8):**

- **Don't run PostHog/Sentry wizards on inherited SDK wiring.** They're greenfield-setup tools; will overwrite Bayaan's conventions. Bayaan ships `@sentry/react-native/expo` plugin + `posthog-react-native` already wired.
- **A prop declared but never destructured is a silent bug class** — `react/no-unused-prop-types` rule landed at `'warn'`. Triage 236 inherited findings before flipping to `'error'`.
- **Working-tree-first version sync.** Sed-patch Info.plist + build.gradle, archive, THEN commit. Committing the sync first bumps git-rev-list count by 1, leaving native files 1 behind the source-of-truth.
- **Story labels are advisory; commit content is authoritative.** When parallel sessions land on the same label, distinguish by content + commit hashes in retros + ledgers.

---

## Sprint 7 (closed 2026-05-07) — kept for context, will move to archive next sprint

2026-05-07 — Sprint 7 (launch push: TestFlight + analytics + Play Store prep) **CLOSED**. Single-commit sprint on qariah-main (`1eb2db9`); session-driven rather than kickoff-skill driven (irregular). Plus runtime artifacts (TestFlight upload, signed AAB) and gitignored secrets (Sentry token, Android upload keystore).

Shipped:
- **iOS TestFlight 3.1.0 (812) UPLOADED** to App Store Connect. `UPLOAD SUCCEEDED with no errors / Delivery UUID: 0b229646-529e-4307-867b-7b05f93adb8d`. Build includes Sprint 6 reciter rich profile + R2 photos + working PostHog + Sentry runtime.
- **Three upload-blocking bugs fixed along the way:** (1) `xcodebuild -allowProvisioningUpdates` missing in `scripts/ios-archive.sh`; (2) `S4W5Q2L53W` placeholder team ID hardcoded in 5 sites of `pbxproj` (real team is `9FX2C39549`); (3) committed `Info.plist` + `build.gradle` had stale Sprint 5 version `2.2.0/757` despite app.config.ts being bumped to `3.1.0/812`. Sed-patched all three.
- **Android signed AAB built** (221 MB at `android/app/build/outputs/bundle/release/app-release.aab`). Signed by new upload keystore (`~/.android/keystores/qariah-upload-key.jks`, RSA 2048, 25-year validity, SHA-1 `52:13:B5:AD:89:C8:55:CA:82:3D:20:86:0A:83:96:12:C7:86:C5:1A`). Gradle wired via `BAYAAN_UPLOAD_*` env (kept inherited Bayaan env-var names — zero divergence).
- **PostHog + Sentry runtime live** in build 812. `EXPO_PUBLIC_POSTHOG_API_KEY` + `EXPO_PUBLIC_SENTRY_DSN` in `.env.local`. `SENTRY_AUTH_TOKEN`/`SENTRY_ORG`/`SENTRY_PROJECT` (`org:ci` scope) added later in session — verified with `sentry-cli info`. Source-map upload fires automatically on next archive.
- **Store graphics (placeholder).** `scripts/generate-store-graphics.mjs` (~140 LOC, sharp + satori) generates Play Store icon (512×512) + feature graphic (1024×500) from brand assets. Phone screenshots NOT generated (need running app capture).
- **Store listing copy updated.** `planning/app-store-listing.md` "What's New" rewritten to reflect Sprint 6's catalog backfill (63 reciters / 1,301 recitations / 9 riwāyāt).
- **Q2 quarterly divergence audit** (planning/divergence-audit-2026-Q2.md) and **upstream PR #243** (spawnSync doc note) — both completed via parallel background agents.
- **Documentation:** `planning/posthog-dashboards.md` (3 dashboards × 16 insights), `planning/sentry-setup.md` (alert rules + source-map setup), `planning/play-console-upload-key-reset.md` (step-by-step reset request guide), `planning/retro-sprint-7.md`.

Sprint 7 **post-close addendum** (2026-05-07, ~3 hr after first close):
- ✅ **Android device boot-gate verified** on `qariah_pixel_7` emulator — TECH_DEBT #26 RESOLVED. (User pushed back on the deferral; ran it.)
- ✅ **`components/ReciterImage.tsx` prop-drop bug** discovered + fixed (commit `830150f`). Component declared `imageUrl?: string` but never destructured / used it; every reciter card silently fell through to bundled-headshot lookup or `ProfileIcon`. Sprint 6's R2 photo migration was effectively invisible until this fix. Bug exists verbatim upstream → upstream PR **[thebayaan/Bayaan#244](https://github.com/thebayaan/Bayaan/pull/244)**.
- ✅ **`scripts/verify-version-sync.js` authored + wired** into `scripts/ios-archive.sh` first step (commit `f28bbcc`) — TECH_DEBT #25 RESOLVED. Asserts `app.config.ts` (via `generate-version.js`) + `Info.plist` + `build.gradle` agree.
- ✅ **iOS rebuild as 3.1.0 (815) UPLOADED** to App Store Connect via Xcode Organizer GUI. CLI export path blocked on cert-rotation (Distribution cert that signed 812 had been removed; new cert generated but old provisioning profile bound to revoked cert; `-allowProvisioningUpdates` couldn't regenerate without Xcode account session). Surfaced TECH_DEBT #32 (cert-keychain rotation), #33 (archive-location vs Organizer), #34 (RN dSYM gap — Apple "Upload Symbols Failed" warnings for `React.framework`/`ReactNativeDependencies.framework`/`hermesvm.framework`).

Deferred (with rationale, post-addendum):
- **Play Store internal track upload** — preserves v1 Flutter patch capability. AAB ready when prioritized.
- **App Store Connect listing UI paste-in** — user pace.
- **PostHog dashboard creation in UI** — user pace.
- **Phone screenshots for store listings** — separate session.

**Boot-gate:** iOS TestFlight 812 SUCCEEDED + 816 rebuild in flight. `expo export` GREEN both platforms. `tsc --noEmit` COMPLETELY CLEAN. Branding-conformance lint GREEN. Android device launch ✅ verified post-close on emulator. See `planning/retro-sprint-7.md`.

**New standing rules (Sprint 7 + post-close):**

- **Re-prebuild after `app.config.ts` version bumps** OR run `scripts/verify-version-sync.js` (now wired into `scripts/ios-archive.sh` pre-flight). Sprint 7 hit a 3-way version drift that took an extra archive cycle to surface.
- **`xcodebuild -allowProvisioningUpdates`** is required on every archive for automatic signing on cold checkouts. Now in `scripts/ios-archive.sh`.
- **Boot-gate gaps compound across sprints.** ≤2 consecutive sprints of skipped device verification; the next sprint must run it. Same applies to any platform's device-launch verification.
- **For Sentry source-map upload via plugin: Sentry organization tokens with `org:ci` scope** are sufficient.
- **Mid-stream "let's do X, Y, Z" sessions get a 10-line scope summary up front** before execution.
- **"Defer for this sprint" is not a unilateral call.** Surface the option to skip during close-out, ask, then act.
- **Visual verification > all other proofs.** TestFlight upload SUCCEEDED + `expo export` GREEN + `tsc --noEmit` clean were all true while the R2 photo path was broken. Always run the app on a device/emulator and look at affected screens.
- **A prop declared but never destructured is a silent bug class.** TS doesn't catch it; default ESLint may not. Investigate `eslint-plugin-react`'s `no-unused-prop-types`.

---

## Older sprints

For Sprint 6 and earlier detail, see `planning/retro-sprint-{N}.md` + `planning/handoffs/handoff-sprint-{N}.md` archives. Standing rules from those sprints carry forward and are tracked in `planning/handoffs/handoff-sprint-9.md` (current handoff) under "Standing rules."
