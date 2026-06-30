# Sprint 38 — Launch-readiness reliability

**Kickoff:** 2026-06-29 · **Branch:** `sprint-38-qariah-reliability` · **Worktree:** `.claude/worktrees/determined-chandrasekhar-2d8a40` · **Base:** `qariah-main @ d2c7cb4f`
**Run mode:** autonomous via `/qariah-sprint-run` (GATE-1 approved 2026-06-29). Publish ceiling = internal TestFlight + Play **internal** track ONLY.

---

## Goal

Eliminate the Settings-tab touch-freeze and make a meaningful, **version-attributed** dent in the open reliability backlog — cold-start-hang, memory-OOM, native SIGABRT, and three standalone feedback bugs — fixing v2 code only where signals are genuinely v2-attributed, and routing v1-prod noise to "promote v2 → prod" (owner-gated).

## ⚠️ Load-bearing constraint — VERSION ATTRIBUTION (read first, every story)

**Production is NOT the app we're working on.**
- **Android production = the OLD v1 app** (Flutter 2022, `versionCode 35`). The Play prod release is halted → new installs get v1. **The ★1 "app won't open" Play reviews (#100/#211/#113/#116) and most Play-store crashes/ANRs are very likely v1, not v2 code.**
- **iOS production = old v2 `3.1.8 (1121)`** (broken sign-in #155). Also not the current build.
- **The v2 under development lives ONLY on beta channels** (TestFlight + Play internal/beta; current beta = build 1361).

**Therefore, before attributing ANY Sentry / PostHog / Play-vitals / store-review signal to v2 code:**
1. Split by `versionCode` (`scripts/play-vitals.mjs` + Sentry `release`/`dist` + PostHog version filters). `vc35` = v1 (not ours). `vc1xxx` = v2.
2. **TestFlight feedback (#234/#200/#119) and the release-health gates (vc1277/1293/1322/992) ARE v2** → actionable.
3. v1-attributed "won't open" noise → disposition = "v1, resolved by promoting v2 to prod" (owner-gated), NOT a v2 code change. Close/relabel, don't code.

This is the `qariah-incident` attribution discipline (CLAUDE.md: "Sentry 'users' count device IDs"; "the Android-16 crash-rate rise is v1 vc35, not v2"). Do not skip it.

**AppStore-reviews caution (owner directive):** the bad reviews are largely the old prod app; do not over-index on them, and do not ship changes that risk a NEW regression that generates fresh bad reviews. Beta soak is the validation gate.

---

## Stories

### S38.1 — Settings-tab freeze fix  *(headline; consideration #2; incident #184 `js-thread-freeze` instance)*
- **Root cause (recon-confirmed):** `components/BottomSheetModal.tsx:88` — `renderBackdrop` returns `<BottomSheetBackdrop>` unconditionally (empty deps, no `isVisible` gate). This is the exact unpatched H3 touch-eater pattern the PlayerSheet fix (`c70efb62`) already solved. On slow CPUs the gorhom `animatedIndex` settle races, leaving a full-screen, opacity-0, hit-testable backdrop that eats touches. Settings-specific because the Settings subtree mounts the un-patched `SignOutConfirmModal` + `ImportConfirmModal` (+ `V1RestoreModal` via Sign-in); the global PlayerSheet is already patched.
- **Fix:** gate `renderBackdrop` on logical `isVisible` (return `null` when `!isVisible`; add `isVisible` to deps) — one change fixes all consumers. Audit **every** `BottomSheetModal` consumer to confirm correctness.
- **Acceptance:** `tsc` clean; backdrop returns `null` when closed; all consumers audited; **release device-verify on Pixel 3** — open Settings → Sign out sheet → cancel → immediately tap Settings rows → responsive (and repeat for Your Data → Import); slow-device repro best-effort.
- **Divergence:** ledger row (Qariah-side fix of inherited Bayaan pattern). **Upstream:** PR the footgun-fix to Bayaan (`BottomSheetModal` wrapper).

### S38.2 — cold-start-hang  *(#187, 24 signals — the "won't open" cluster; biggest impact, BOUNDED)*
- **Step 1 (mandatory): version attribution.** Split #187's signals by versionCode. Quantify v1 (vc35) vs v2 (vc1xxx). The ★1 Play reviews are presumed v1 until proven otherwise.
- **Step 2 (v2 only):** mine the already-shipped instrumentation — `hooks/useContentReadyWatchdog.ts` (content-stall), `services/bootSentinel.ts` furthest-step + `boot-not-completed`, the `slow_init_service` tag (S34.1), `cold_start_began` funnel, PostHog #112 "splash never hidden within 12s". Identify the dominant v2 stall point.
- **Step 3 — ship the single clearest mitigation.** Candidates (pick by what the data shows): a boot-watchdog splash safety-net (force-dismiss past threshold so the app never sticks on the logo — directly targets #112/#159), the lazy-DB-open lever extended beyond S35.1's `lazyOpenFeatureDbs`, or the restoreSession content-spinner (#159 Mushaf DigitalKhatt) fix.
- **Step 4 — triage the rest:** close/relabel v1-attributed symptoms; mark v2 ones with the shipped lever; update `docs/operations/triage-state.md`.
- **Acceptance:** attribution table written; one concrete v2 lever shipped (tsc/jest); release device boot-gate confirms no boot regression; symptom issues triaged. **NOT "eliminate all 24" — ship the best lever + triage** (historically multi-sprint, partly OEM/low-RAM).

### S38.3 — memory-OOM  *(#183, 12 signals; TECH_DEBT #149)*
- **Attribution:** confirm v2 (media3/Glide OOM = vc1xxx). Use the S35.2 probe data (QARIAHV2-17 trim / QARIAHV2-18 poll-art-effective) + the crash leaf frames (#233 media3 Loader, #160 ExoPlayer shouldContinueLoading, #215/#216/#242 OOM).
- **Fix:** cap the two unbounded bitmap/audio buffers — Glide memory-cache as a heap fraction + media3 `LoadControl` buffer bounds (and/or `DefaultAllocator` / target buffer size). The S35.1 finding (bitmaps register against ART's graphics ceiling) frames the budget.
- **Acceptance:** caps applied; `tsc`/`jest`; **release device boot-gate + audio playback verified** (caps must not break playback — play a surah, scroll the mushaf, confirm no stutter/failure); TECH_DEBT #149 → RESOLVED or PARTIAL with rationale. **Upstream candidate** (Bayaan shares media3/Glide).

### S38.4 — standalone feedback bugs  *(#234 / #200 / #119 — TestFlight = v2, no stack traces → loop won't take them)*
- **#234** "how do I switch to only-Arabic mushaf" — discoverability/UX of the mushaf display-mode setting. Fix discoverability or the toggle if broken.
- **#200** "wrong last page of reading" — Continue Reading last-read-page tracking (`MushafSessionStore` recent-page FIFO). Root-cause + fix.
- **#119** "tried to download 3 tafsirs" — tafsir download flow (`TranslationsContent` / download manager). Root-cause + fix or document.
- **Acceptance:** each root-caused; fix or documented-not-a-bug (with evidence, S35.4 pattern); `tsc`/`jest`; device-verify where applicable.

### S38.5 — native-SIGABRT  *(#189, 5 signals — BOUNDED, investigation-heavy)*
- **Attribution FIRST:** split by versionCode; libc `abort`/SIGABRT frames are native/obfuscated — note the **R8-mapping limitation** (deferred this sprint) up front.
- **#217 NSRangeException (`RNSBottomAccessoryHelper` KVO, iOS, QARIAHV2-1G):** already fixed by **#224 (merged to `qariah-main` `f3f7d573`, ships in build 1361)** → **verify-fixed-in-1361 + close**, not new code.
- **Other v2-attributed SIGABRT:** investigate (likely RNS/Skia/Hermes native); fix what's clearly actionable; **document + triage** the rest with disposition ("needs R8 mapping → R8 sprint" / "v1" / "monitoring").
- **Acceptance:** attribution table; #217 closed as fixed-in-1361; actionable items fixed or documented; remainder triaged with explicit disposition. **Expectation = triage + fix-what's-clear, not eliminate-all.**

---

## Sequencing (high-confidence first, data-gated investigations after)
1. S38.1 Settings freeze (concrete, root-caused) →
2. S38.3 memory-OOM cap (concrete, known direction) →
3. S38.4 feedback bugs (concrete, bounded) →
4. S38.2 cold-start-hang (attribution + investigate + ship lever) →
5. S38.5 native-SIGABRT (attribution + triage + #217 close).

Each story (per `qariah-sprint-execute`): isolated subagent → two-stage review → Tier-0 verification.

## Divergences planned (cross-ref DIVERGENCE_LEDGER)
- S38.1 `components/BottomSheetModal.tsx` backdrop gate (inherited-pattern fix → ledger row + Bayaan PR).
- S38.2 boot mitigation (new Qariah hook/service or flag → ledger row; upstream candidate if generic).
- S38.3 Glide/media3 caps (build/native config → ledger row; upstream candidate).
- S38.4 fixes likely in Qariah-only or inherited screens (assess each).

## Upstream PRs planned (Bayaan)
- `BottomSheetModal` backdrop-gate footgun fix (S38.1).
- media3/Glide memory caps (S38.3, if validated).
- Any S38.2 boot lever that's tenant-neutral.

## Reserved counters
- **TECH_DEBT:** #149 worked (S38.3); new rows from **#162**. #80 (R8) stays OPEN with kickoff findings appended (R8 deferred to its own QA sprint).
- **DIVERGENCE_LEDGER:** new "2026-06-29 — Sprint 38" section.
- **DATA_VERSION:** no bump (no catalog mutation).

## Boot-gate / verification plan
- **Tier-2 RELEASE both platforms** at close + **Pixel-3 device golden-path** (`adb` at `~/Library/Android/sdk/platform-tools/adb`): past splash → Listen/catalog → reciter profile #114 surah rows → **Settings: open Sign-out sheet, cancel, tap rows = responsive** → audio playback (OOM-cap regression check) → pause/resume.
- iOS: release archive compile = native boot-gate; shared-JS parity for JS-only stories.
- `tsc` · `jest` · branding-conformance · URL-leak guard at close.

## Publish
- Internal TestFlight (`com.qariah.app.beta`) + Play **internal** track. **Never public-beta / prod** (autonomous ceiling — and prod is a different app). Build auto-derives (~1507+, clears the 1361 floor).

## Collision check (hard-rule #14)
Zero other Active/Closing sprints at kickoff. No contested external surface (no R2 write, no DATA_VERSION bump, beta-only publish). No collision.
