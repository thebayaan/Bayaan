# Sprint 35 Plan — Reliability + Activation

**Kicked off:** 2026-06-14 · **Branch:** `sprint-35-qariah-reliability-and-activation` · **Worktree:** `~/claude/qariah-v2/.claude/worktrees/recursing-meninsky-5eeced` · **Base:** `qariah-main @ 6941b11`

**Source:** PRODUCT-engineering follow-ons from the 2026-06-14 five-expert observability review (`planning/observability-triage-expert-review-2026-06-14.md`, Part A Set 2). User-confirmed scope: **all 5 stories committed.**

---

## Goal

Ship the evidence-backed cold-start lever (Tafseer DB lazy-open), root-cause + fix the #1 invisible Android crash (media3 OOM, 7.07% on prod vc1255), instrument the missing onboarding/activation funnel (the D7=5% headline gap), and fix two real user-facing bugs (first-ayah/Bismillah content defect; MMKV App-Group iOS fatal).

---

## Concurrency / lane boundaries (READ FIRST)

A **separate agent** is concurrently working `chore/triage-bot-improvements` (worktree `~/claude/qariah-v2-triage-bot`) on the observability **TOOLING** + GitHub backlog cleanup (Part A Set 1). Hard lane split — **do NOT touch:**

- `scripts/*-triage.mjs`, `scripts/sentry-hygiene.mjs`, `scripts/play-vitals*.mjs`, `scripts/{incident-correlate,triage-lifecycle,release-health}.mjs`, `scripts/posthog*`, `.github/workflows/diagnostics-watch.yml`.
- That agent's TWO app changes: a PostHog dev/sim ingestion guard in `services/analytics/AnalyticsService.ts`, and a `search_performed` debounce. **Do NOT duplicate these.**
- Issue labels: it relabels/closes GH issues. It will LABEL `incident:ios-first-ayah` on #115/#110 and may `reopen-on-recurrence` #69, but it will NOT close #115/#110/#69 (those are ours to fix+close). Coordinate — close via our fix-PR; don't fight its labels.

**My analytics work (S35.3) only APPENDS to `services/analytics/events.ts`** — never edits the `capture()`/`init` dev-guard lines (those are the bot's). `play-vitals.mjs` is read-only reference for me (model the API calls, don't edit).

---

## Collision detection (Step 0.5)

- `ACTIVE_SPRINTS.md`: zero registered Active/Closing sprints.
- On disk: `chore/triage-bot-improvements` (concurrent agent — lane-carved above) + `fix/bg-audio-prompt-v2` (**stale drift**, base `aec8b02`, content already on main via `c5ddce2` — flag for prune, not mine).
- **Overlap type:** file-footprint only, in the analytics subsystem, cleanly lane-carved at file granularity (`events.ts` mine, `AnalyticsService.ts` + triage scripts theirs → no git conflict). **No external-state-write overlap** (bot labels issues / I publish a beta / neither touches R2). **No reserved-counter overlap.**
- **Branching strategy:** branch off `qariah-main` (NOT off the triage-bot HEAD — its one committed change is orthogonal triage scripts I must not carry into a product PR).

---

## Stories

### S35.1 (P0) — TECH_DEBT #144: lazy-OPEN the off-Listen-path feature DBs

**Evidence (gate satisfied):** the S34.1 `slow_init_service` Sentry tag has matured and names **Tafseer DB** as the dominant stalling init service on builds 1307→1318 (`boot_step=catalog-ready` 95–97%; Uploads + Verse Annotations secondary). Cold-start hang is the #1 user-impacting reliability problem (~57 user-hits, concentrated OnePlus 8 Pro / Android 11).

**Pre-build confirm (do first):** pull the live `slow_init_service` tag from Sentry myself (creds in `.env.local`; query in the review's SRE section / `scripts/sentry-coldstart` probe) to re-confirm Tafseer DB is still the culprit; reconcile with `planning/v1-v2-fleet-compatibility-analysis-2026-06-12.md`.

**CRITICAL distinction:** this is lazy-**OPEN** (don't open the SQLite connection / `.initialize()` at boot; open on first off-Listen access) — DISTINCT from the S34-killed "defer the bundled IMPORT" lever. `importBundledIbnKathir` is first-install-only → deferring it was a no-op for the update cohort that actually slow-boots. The recurring cost is `tafseerDbService.initialize()` (DB open) + `loadDownloadedMeta()`, which run **every** cold start.

**Target services** (all non-critical, priority 10, parallel batch in `services/AppInitializer.ts`, pure off-Listen mushaf-sheet surfaces):
- **Tafseer DB** (named culprit) — `tafseerDbService.initialize()` + `loadDownloadedMeta()` deferred; keep `importBundledIbnKathir` wherever it lands (first-install-only, harmless).
- **Translation DB** — `translations.db`, only on the translation surface.
- **QUL Data** — ayah-themes/matching-ayah/mutashabihat, only in similar-verses mushaf sheets.
- **WBW Data** — `wbw-en.db`, only word-by-word.
- Secondary (trace consumers BEFORE deferring — only if provably off the Listen/landing path): **Verse Annotations** (priority 7, `warmBookmarkCache`), **Uploads Service** (priority 6, `loadRecitations`/`loadCustomReciters`; Qariah ships `userUploads:false` so its surface is hidden — likely safe but verify the store isn't read on Listen).

**Implementation:** flag-guard `lazyOpenFeatureDbs` (Qariah default on) for a clean same-build A/B (S30 rule #1). When on, skip these services' registration in `AppInitializer`; each service's public methods call an idempotent `ensureInitialized()` guard so the DB opens on first surface access. Verify the Listen landing tab + critical batch never transitively touch them.

**Acceptance:**
- Slowest off-Listen DBs no longer in the splash-blocking non-critical batch.
- Cold-start delta measured on **A35 + Pixel 3 RELEASE builds**, same commit, flag-flip A/B (S30 rule #1). Report the measured delta **honestly** (S30 rule #2 — removing the named-slowest only buys down to the next bottleneck; don't promise one service's full cost).
- Mushaf / Tafseer / Translation / WBW / similar-verses all still work on first access (functional device verify).
- Boot-gate both platforms. Closes TECH_DEBT #144.

### S35.2 (P0/P1) — media3 OOM root-cause + fix (prod vc1255 = 7.07% crash, ~6.5× Google's bar)

**Evidence:** prod build vc1255 user-perceived crash rate 7.07%; driver is a single `java.lang.OutOfMemoryError` family in the media3 playback path (`ExoPlayerImplInternal.shouldContinueLoading` u≈52, `MediaCodec.getBuffer`, `Pair.create`, `CircularIntArray`, `HashMap$Values`). **NOT a low-RAM story** — inverse RAM correlation (3-4 GB = 1.14% vs 6-8 GB = 5.42%), concentrates on Samsung/Android-16. `largeHeap` is already on (`withLargeHeap.js`) and doesn't help. **SEPARATE from the runBlocking freeze** (fixed build 1318, tester-verify #36 — do NOT re-litigate). Off the JS bridge → Sentry never sees it; Play vitals is the only source.

**Pre-build confirm (do first):** pull `crashRateMetricSet` per versionCode myself (Play SA `~/.android/play-service-account.json`; model on `scripts/play-vitals.mjs` — **read it, don't edit it**) to re-confirm the live rate + the OOM family.

**Investigation surface:** media3/ExoPlayer `LoadControl` + allocator buffer caps (`DefaultLoadControl` target buffer sizes — the prime suspect: a long (~60 min) recitation streamed without a back/forward-buffer cap balloons the allocator; `shouldContinueLoading` is the buffer-growth decision point); image/Skia bitmap retention (reciter art via expo-image memory cache + Mushaf Skia paragraph retention); the audio queue for unbounded retention. The player is `ExpoAudioProvider` (expo-audio) → the LoadControl is likely native; the fix may be a `patch-package` patch to expo-audio (precedent: the runBlocking `patches/expo-audio+55.0.8.patch`) or a JS config if exposed.

**Acceptance:**
- A credible documented root cause + a fix (e.g. bounded `LoadControl`, released bitmaps).
- **RELEASE-build** on-device memory validation (hard-rule #15) — long-surah playback + reciter-art scroll on the A35 release build, watch PSS/heap; never a debug build.
- Boot-gate both platforms. Play vitals confirms post-ship.
- If root-cause runs deep, surface a "fix lands next sprint" call rather than balloon — document findings either way.

### S35.3 (P1) — onboarding + activation instrumentation + first-run discovery

**Evidence:** D7 = 5%, D1 = 19%; **49% of installers never tap a single reciter**; post-reciter conversion is healthy (~41% activation at `meaningful_listen`). There is **no onboarding instrumentation**. Bottleneck = top-of-funnel discovery, not audio.

**Work:**
- Add to `services/analytics/events.ts` (APPEND only): `onboarding_started`, `onboarding_step` (step id/index), `onboarding_completed`, `onboarding_skipped`, and an explicit activation marker (e.g. `first_reciter_reached`) complementing the existing `reciter_selected` / `meaningful_listen`.
- Wire the events into the onboarding flow components.
- **First-run discovery** (the lever for the 49% leak): land first-run users on a reciter/surface (e.g. onboarding completion routes to a featured reciter, or a first-run nudge). Keep modest + reversible — flag-guard any behavioral change.

**Acceptance:** onboarding funnel events emit (verify in dev log / PostHog); `tsc` + boot-gate both platforms. Rely on the bot's PostHog dev/sim guard (don't duplicate). Coordinate: don't edit `AnalyticsService.ts` capture/init.

### S35.4 (P2) — first-ayah / Bismillah content defect (GH #115 + #110)

**Symptom:** the first ayah of a surah plays/renders missing the Bismillah + missing vowels (2 TestFlight testers, build 992 — verify it still repros on a current build first). Public-launch ★1 risk (re-ranked medium→high by the iOS expert).

**Investigate:** catalog data (audio path for the first/partial ayah) **and** the verse renderer (Bismillah logic — Al-Fatiha vs other surahs vs At-Tawbah-has-none; "missing vowels" smells like a font / text-source issue on verse 1).

**Acceptance:** root cause identified; fix if bounded (catalog data correction and/or renderer fix); content correctness verified on device. May require a `DATA_VERSION` bump if a catalog fix. Close #115/#110 via the fix-PR.

### S35.5 (P2) — QARIAHV2-P MMKV App-Group iOS fatal (GH #69)

**Symptom:** `MMKVPlatformContext.getAppGroupDirectory` throws at init on iPhone 16 Pro / build 1293 — the share-extension App Group container (`group.com.qariah.*`) is unavailable when MMKV resolves it at init. Closed as #69, silently recurred (the reopen-gap the bot is adding lifecycle for).

**Fix:** guard / lazy the App-Group MMKV resolution — wrap the app-group MMKV instantiation in a try/catch that falls back to the default (non-app-group) instance, or lazy-init so it can't throw at module load. Find where MMKV is created with an app-group id.

**Acceptance:** MMKV init no longer throws when the app-group container is unavailable; iOS boot-gate (device repro needs an iPhone 16 Pro we don't own → validate the guard logic + that boot still works on available iOS sim/device). Close #69 via fix-PR (expect the bot's lifecycle may reopen if the signal recurs on old builds — that's fine).

---

## Divergences planned (cross-ref DIVERGENCE_LEDGER)

- S35.1 `lazyOpenFeatureDbs` flag + `AppInitializer.ts` registration changes + per-service lazy `ensureInitialized()` guards (AppInitializer is already a Qariah-heavy file: #53 boot-hardening + S30 defer + S34.1 probe).
- S35.2 likely a `patch-package` patch to expo-audio (media3 LoadControl) — divergence + upstream-to-expo candidate.
- S35.3 onboarding events in `events.ts` + first-run discovery change (Bayaan ships onboarding too → generic).
- S35.4 catalog data and/or renderer fix. S35.5 MMKV guard.

## Upstream PRs planned (multi-tenant-first; PACE against the open queue = 9, in Osman's court — S29 rule #3)

Run `upstream-first-refactor-check` before each divergence. Candidates (defer non-trivial RFCs while the queue is deep):
- S35.1 lazy-open off-Listen DBs → Bayaan perf PR (Bayaan ships the same DBs) — RFC/doc-first if structural.
- S35.2 media3 `LoadControl` bound → expo/expo (if patch) + Bayaan.
- S35.3 generic onboarding events → Bayaan.
- S35.4/S35.5 → Bayaan if the code is shared.

## Boot-gate verification plan (hard-rule #5 + #15)

- **Functional** (launch past splash, Listen renders, reciter profile #114, catalog loads): debug acceptable, both platforms.
- **Responsiveness / cold-start / memory** (S35.1 A/B, S35.2 memory): **RELEASE builds only** (#15). Android = A35 (One UI 7 / A15, `192.168.4.68:5555`) + Pixel 3 (A12 / 4 GB, `8BNX1CU9Z`). iOS = sim/device. Android + Metro needs `adb reverse tcp:8081 tcp:8081` (#11).
- Static gates at close: `tsc --noEmit`, branding-conformance, URL-leak guard, `npx jest` if a new transitive native import lands in a tested path (S32 rule #1).

## Reserved counters

- DIVERGENCE_LEDGER: new "2026-06-14 — Sprint 35" section.
- TECH_DEBT: **#144 → RESOLVED** (S35.1). New rows from **#146** onward (last used #145).
- DATA_VERSION: currently 9 — bump only if S35.4 requires a catalog data fix.
- versionCode = `git rev-list --count HEAD` + offset (verify via `node scripts/generate-version.js`; the +246 in the handoff vs +242 from S29 — confirm at build time).

## Close-out

`/qariah-post-sprint` — boot-gate both platforms, DIVERGENCE_LEDGER + TECH_DEBT, handoff, beta publish per cadence, update `ACTIVE_SPRINTS.md`. **Do NOT promote to prod** — gated on the user + the 1318 tester-verify (#36).
