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
10. **One worktree per concurrent agent.** When launching ≥2 agents that touch shared paths (`config/featureFlags.ts`, `components/RecitersView.tsx`, `app/(tabs)/_layout.tsx`, etc.), each gets its own `git worktree` explicitly in the prompt. Agents racing in the same working tree stash-juggle each other's edits into limbo. Confirmed in Sprint 10 — three parallel agents deadlocked until two of them retried in isolated worktrees.
11. **Android emulator + Metro requires `adb reverse`.** `npm run android` defaults the dev-client URL to Expo CLI's host LAN IP, which the emulator's NAT'd network can't reliably reach — the dev client then falls back to a stale cached bundle (symptom: native APK shows correct `versionName` via `pm dump` but the app's Settings → About reads an old version). Fix after install: `adb reverse tcp:8081 tcp:8081` then launch the dev client with the localhost URL: `am start -a android.intent.action.VIEW -d 'exp+qariah://expo-development-client/?url=http%3A%2F%2Flocalhost%3A8081'`.
12. **Don't run broad `pkill -f` patterns while an iOS upload is in flight.** `pkill -f 'expo run:'` during sim teardown can catch `altool` as a child of the `expo run:ios` process tree and silently abort a TestFlight upload mid-asset-transfer. Use targeted PID kills or `xcrun simctl shutdown` / `adb emu kill` instead. Symptom: altool log stops mid-`UPLOAD_COMPLETE`-waiting phase, no `UPLOAD SUCCEEDED` line, IPA still intact. Recovery: re-run `xcrun altool --upload-app` directly from the IPA.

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

2026-05-10 — Sprint 10 (production brand artwork rollout + same-day TestFlight) **CLOSED** same-day kickoff + close. **Not kickoff-skill-driven** — opportunistic batch sparked by Sentry dashboard triage; escalated into the full brand-artwork rollout + 3 orthogonal copy/nav improvements driven by parallel agents. ~5 hr foreground. Detail in `planning/retro-sprint-10.md` + `planning/handoffs/handoff-sprint-10.md`.

Headline: **6 PRs landed on `qariah-main` + TestFlight 3.1.0 (872) delivered to App Store Connect.** Delivery UUID `65101aae-5835-48dd-965a-160d07e0d4f5`. First build with production Qariah artwork end-to-end (icons, splash, About-page logo, Android notification icon) — inherited Bayaan placeholders fully retired.

Sprint 10 deliverables:
- **PR #3 — Sentry noise cleanup** (`ebfa964`) — dead `<Stack.Screen name="account">` + 8× `name="settings/*"` declarations removed; `beforeSend` filter for transient SurahNameV4 typeface race (TECH_DEBT #43 documents the real fix).
- **PR #4 — Brand artwork rollout** (`a1ed6ec`) — 8 PNG variants generated from one master logo, recipe baked into `assets/branding/README.md`. iOS asset catalog + Android resources at all densities refreshed. `assets/images/icon.png` (4-screen import) also swapped. Sage/Teal palette locked in `config/branding.js`. DIVERGENCE_LEDGER "placeholder artwork" row flipped to Resolved 10.
- **PR #5 — Home row reorder** (`6a53227`) — top three rows: Continue Listening → Explore by Rewayah → Trending This Week. Follow Along + Exclusives hidden via new `qariahFollowAlongRow` + `qariahExclusivesRow` flags.
- **PR #6 — `female` → `women`** (`df83ce4`) — 5 user-facing copy edits; Quran translation JSON correctly skipped.
- **PR #7 — Tab bar rename** (`4232e1b`) — Home → Listen, Surahs → Mushaf. `HeadphonesIcon` added to `components/Icons.tsx`.
- **PR #8 — Cleaner HeadphonesIcon** (`06a376e`) — third iteration converged on `<Feather name="headphones" />` (matches the dominant icon family across the app). Drops custom-SVG churn.

**Boot-gate:** iOS sim ✅ (iPhone 16 Pro launched past splash with all 4 PR changes visible). Android emulator ✅ (`qariah_pixel_7`, MainActivity topResumed; required `adb reverse` workaround for Metro reach — now a standing rule). TestFlight 872 ✅ uploaded. `tsc --noEmit` ✅ clean on every PR. Branding-conformance ✅ GREEN on all 6 PRs.

**New standing rules (Sprint 10)** — see hard-rules #10–#12 above. Summary:
- **One worktree per concurrent agent.** Three agents deadlocked in the same working tree until two of them retried in isolated worktrees.
- **`adb reverse tcp:8081 tcp:8081`** + localhost dev-client URL on Android. The LAN IP that Expo CLI advertises isn't reliably reachable from the emulator's NAT'd network; symptom is a stale JS bundle while the native APK is correct.
- **Don't `pkill -f 'expo'` while altool is uploading.** Caught altool as a child of the `expo run:ios` process tree during sim teardown — the upload aborted silently mid-asset-transfer. Use targeted PID kills or `xcrun simctl shutdown` instead.

Other lessons (not promoted to hard rules):
- **When a glyph exists in `@expo/vector-icons`, use it.** Two custom-SVG headphones iterations lost to Feather's stock glyph.
- **When replacing a placeholder icon, match the placeholder's visual scale**, not iOS's "fill the icon" guideline. Bayaan asterisk was ~50% of canvas; first Qariah icon was ~85% and looked cramped.
- **Audit ALL `require('@/assets/images/*')` callsites when swapping brand artwork.** Sprint 6 missed `assets/images/icon.png` (a separate copy from `assets/branding/icon.png`); 4 screens kept the Bayaan asterisk for 4 sprints.

**Deferred to Sprint 11:**
- Companion upstream Bayaan PR for the dead `<Stack.Screen>` routes (PR #3 fix exists verbatim upstream).
- TECH_DEBT #43 real fix (SurahNameV4 typeface race — replace `useFonts` fallback with sync `useSyncExternalStore` read of `mushafPreloadService.fontMgr`).
- TECH_DEBT #35 finish (39 remaining lint findings → flip rule to `'error'`).
- TECH_DEBT #36/#37/#38 follow-ups.
- App Store Connect listing UI paste-in — user-paced.

---

## Post-Sprint-10 addendum — 2026-05-13 (mid-Sprint-11)

Three Sprint-10-deferred user-paced items landed via post-close work on `qariah-main`. Detail in `planning/handoffs/handoff-sprint-10.md` → "Post-close addendum" section.

- **PostHog dashboards LIVE.** `scripts/posthog/setup-dashboards.mjs` provisions 3 dashboards × 19 insights at `us.posthog.com/project/410593/` idempotently. Commits `a0d5342` + `8d6f2c4`. Doc corrected: region was EU in spec, project is US.
- **Sentry alerts CONFIGURED** in UI: catch-all errors (covers spec Alerts 1+2) + Alerts 3 (rate threshold) + 4 (P95 perf). Synthetic crash test PASSED. No code changes.
- **Bayaan upstream PR #255 NEW** — `feat(analytics): include reciter_name on playback events` (+32 LOC, 7 files, all tests pass). Unblocks PostHog "Top reciters" tile from breaking down by UUID once merged+synced. Tracked as TECH_DEBT #48.
- **Bayaan upstream PR #251 review ADDRESSED** — all 6 of Osman's `CHANGES_REQUESTED` points resolved across 7 follow-up commits (user had pre-emptively done the fix work; this session added the prettier-fix). Awaiting re-review. TECH_DEBT row #47 added.
- **Bayaan upstream PRs #253/#254 WITHDRAWN by us** — branding theme + tab label overrides; agreed with Osman's critique that the abstractions were half-built (`primary` excluded backwards-by-design; labels-without-icons load-bearing too soon). Scoping lesson, not maintainer rejection.

**Current Bayaan upstream PR queue (4 open, all by us):** #244 (ReciterImage prop-drop, 6d stale), #245 (tsx standardization), #251 (verify-version-sync, re-review pending), #255 (analytics reciter_name, just opened).
- Real-device walkthrough of TestFlight 872.
- Bio CSV ingestion.
- Phone screenshots for stores.
- Move Sprint 8 and Sprint 7 detail sections into archives.

---

## Sprint 9 (closed 2026-05-09) — kept for context, will move to archive next sprint

2026-05-09 — Sprint 9 (upstream sync absorption + lint hardening + tooling polish) **CLOSED** same-day kickoff + close. Worktree at `~/claude/qariah-v2-sprint-9`. ~3 hr foreground. Detail in `planning/retro-sprint-9.md` + `planning/handoffs/handoff-sprint-9.md`.

Headline: **9 of 10 outstanding upstream PRs landed in `thebayaan/Bayaan` between Sprint 8 close and Sprint 9 kickoff.** Sprint 9 was pure debt paydown — absorbed all 9 (20 commits) via single merge `37830ca`, status-flipped 7 ledger rows + 7 TECH_DEBT rows to Resolved/Merged, cleared 197 of 236 ESLint findings (83%), fixed 2 real prop-drop bugs (showFollowAlong on Browse + Circular reciter cards — same class as the Sprint 7 ReciterImage fix that became #244), shipped `verify-version-sync.js --fix` (TECH_DEBT #39 RESOLVED), refreshed Android boot-gate, and filed 2 new upstream PRs (#251 verify-version-sync, #252 showFollowAlong cards).

Sprint 9 deliverables:
- **S9.1 Upstream sync** — 20 commits absorbed. PRs landed upstream: #237, #238, #239, #240, #241, #243, #246, #247, #248. 11 conflict files all resolved without behavior loss.
- **S9.2 Ledger + TECH_DEBT cleanup** — 7 ledger rows flipped to Resolved 9; 7 TECH_DEBT rows flipped to MERGED Sprint 9; bonus call-site cleanup of 3 require()-style branding imports → upstream's import idiom (drops 3 eslint-disable directives).
- **S9.3 ESLint triage (TECH_DEBT #35 partial)** — 236 → 39 findings. 195 cleared via single file-level disable on `components/Icons.tsx` (shared IconProps interface; styling switches not data props — not the bug class the rule guards against). 2 real bugs fixed: `BrowseReciterCard` + `CircularReciterCard` declared `showFollowAlong?: boolean` but never destructured / rendered the badge; only `ReciterItem.tsx` was rendering it.
- **S9.4 Android boot-gate** — `qariah_pixel_7` emulator. `npm run android` build green; install green (after `adb uninstall` workaround for stale debug-keystore install); JS bundle loaded; full Qariah onboarding rendered. Visual evidence captured.
- **S9.5 verify-version-sync.js --fix (TECH_DEBT #39 RESOLVED)** — auto-sed-patches working tree on drift; fork-agnostic Info.plist discovery; wired into `scripts/ios-archive.sh` so archive helper auto-patches instead of failing fast. Closes Sprint 8 S8.6's moving-target failure pattern.
- **S9.6 Upstream PRs** — #251 (verify-version-sync, pairs with merged #241); #252 (showFollowAlong cards, same drop-the-prop pattern as #244).

**5 upstream PRs in flight** at `thebayaan/Bayaan` (snapshot at Sprint 9 close, 2026-05-09): #244, #245, #249, #251, #252. _Current state as of 2026-05-13: #249 + #252 merged; #253/#254 opened then withdrawn; #255 opened. See "Post-Sprint-10 addendum" below for the live queue._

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

## Older sprints

For Sprint 8 and earlier detail, see `planning/retro-sprint-{N}.md` + `planning/handoffs/handoff-sprint-{N}.md`. Standing rules from those sprints carry forward and are tracked in the current handoff (`planning/handoffs/handoff-sprint-10.md`).

Key prior milestones:
- **Sprint 8** (2026-05-07, retro / handoff in `planning/`) — TestFlight 3.1.0 (827) end-to-end CLI. Sentry/PostHog wiring complete. Lint rule `react/no-unused-prop-types` at `'warn'`.
- **Sprint 7** (2026-05-07) — TestFlight 3.1.0 (812) first upload. Android signed AAB built (Play Store deferred). PostHog + Sentry runtime live. Android device boot-gate verified post-close. `scripts/verify-version-sync.js` authored + wired into `scripts/ios-archive.sh`.
- **Sprint 6** (2026-05-04) — Reciter rich profiles + photo R2 migration + governance scaffolding (`TECH_DEBT.md`, comment-aware branding lint, `tsx`/`ts-node` standardization, AWS SDK timeout hardening, `HANDOFF.md` rotation pattern).
- Older — see retros.
