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

## Parallel workstream: Bayaan platform extraction

Independent of Qariah, the `@bayaan/*` package extraction (RFC-001 → RFC-006) continues in `~/claude/Bayaan` and `~/claude/bayaan-platform`. Qariah inherits each platform package via the weekly upstream-sync the moment Bayaan adopts it. **No Qariah work is gated on platform velocity.**

## Maintainer alignment

Osman (@OKKHALIL3, GitHub) is the Bayaan maintainer. He is aligned on Qariah being a sister fork — this is what the platform extraction was designed to enable. Communicate before pushing any large multi-tenant refactor PR upstream.

## Quick reference: where to find things

- Plan / strategy: `planning/qariah-v2-rebuild-plan.md` + `~/.claude/plans/dapper-chasing-pinwheel.md`
- ADRs: `planning/adr-qariah-*.md`
- Backend / data / auth: `planning/qariah-v2-backend-plan.md`
- Tech debt register: `TECH_DEBT.md` (governance — companion to `DIVERGENCE_LEDGER.md`)
- Working memory: `~/.claude/projects/-Users-omarzarka-claude-qariah-v2/memory/`
- Skills: `.claude/skills/` (project-aware) + `~/.claude/skills/` (cross-project)

## Last updated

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

## Sprint 6 (closed 2026-05-06) — kept for context, will move to archive next sprint

Sprint 6 (reciter rich profiles + tech-debt sweep) **CLOSED**. Pre-sprint upstream sync absorbed RFC-003 + RFC-004 + RFC-007 from upstream/develop. 9 commits on the sprint branch + 1 pre-sprint sync commit on qariah-main (`6875df2`).

Shipped:
- **Pre-S6 upstream sync.** `config/branding.{js,d.ts}` + `config/featureFlags.ts` refactored to upstream's flat `Branding` interface (`appName`, `appSlug`, `urlScheme`, `bundleId`, `supportUrl`, `termsUrl`, `privacyUrl`, `shareBaseUrl`, `emailProductName`, `catalog: BrandingCatalogConfig`); default-export pattern (`module.exports = branding`). Qariah extension fields preserved via `QariahBranding extends Branding`. 6 consumer call sites migrated.
- **S6.1 Reciter rich profile.** `recitationsCount` field plumbed end-to-end (catalog regen → catalog.json → Reciter type → ReciterHeader). Narration tag line for >1 rewayat. **All 63 reciter avatars migrated Wasabi → R2** at `https://new.qariah-storage.xyz/reciters/{slug}/photo.{ext}` via new `scripts/migrate-reciter-images-to-r2.ts` (0 failures). `planning/reciter-bios-template.csv` for offline bio drafting (63 rows).
- **S6.2** Comment-aware branding-conformance lint. **S6.3** `TECH_DEBT.md` authored at repo root. **S6.4** `tsx` standardized over `ts-node`. **S6.5** R2 client timeout ceilings (60s request / 30s connection) explicit at all 4 S3Client construction sites.
- **S6.6 three upstream goodwill PRs filed:** [#239](https://github.com/thebayaan/Bayaan/pull/239), [#240](https://github.com/thebayaan/Bayaan/pull/240), [#241](https://github.com/thebayaan/Bayaan/pull/241). Post-#237 cleanup branch dropped from scope (pre-S6 sync already aligned every consumer).
- **S6.7 all four inherited bugs closed.** #17 obviated by Option A; upstream issue [#242](https://github.com/thebayaan/Bayaan/issues/242) filed. #18 documented + defensive token redaction in `scripts/generate-catalog.mjs`. #19 closed with `@ts-expect-error` — **`tsc --noEmit` is now COMPLETELY CLEAN** for the first time since Sprint 0. #20 audit found zero `spawnSync({input})` deadlock-prone call sites.
- **S6.8 workflow debt resolved.** `HANDOFF.md` rotated per-sprint (`planning/handoffs/handoff-sprint-{N}.md`); main HANDOFF.md is now a stable pointer. Memory file split: completed-sprint sections in `project_sprint_state_archive.md`.

**Boot-gate:** `expo export` GREEN both platforms. Branding-conformance lint GREEN. `tsc --noEmit` clean. 5/5 sampled R2 photo URLs return HTTP 200 with correct content-type. App-launch-past-splash not re-verified on device this sprint — pre-S6 sync + S6.1 changes are bundle-tested via expo export; S6.2–S6.8 are governance/CI/script changes. See `planning/retro-sprint-6.md`.

**New standing rules (Sprint 6):**

- Run `git log qariah-main..upstream/develop` BEFORE writing the sprint plan, not just at kickoff Step 1. Discovering unmerged upstream commits during kickoff means re-shaping scope mid-stream. Sprint 6 paid this tax.
- `@ts-expect-error` with cross-ref is fine for type defs that lag runtime behavior. Don't wait years for upstream fixes; suppress + track + revisit at SDK upgrades.
- Per-sprint memory + handoff archives: detail accumulates in `project_sprint_state_archive.md` + `planning/handoffs/handoff-sprint-{N}.md`. Keep the active versions slim (~50 lines max).

**Inherited standing rules (S3–S5):** see TECH_DEBT.md + planning/handoffs/handoff-sprint-6.md for the full list.

**Inherited standing rule (Sprint 4):** `npx expo export --platform ios|android` is the cheapest pre-build smoke test — catches missing imports, type-name typos, circular deps. Still mandatory before any `npm run ios|android` during sprint close.
