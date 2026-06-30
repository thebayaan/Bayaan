# Sprint 38 retro — Launch-readiness reliability

**Closed:** 2026-06-29 (autonomous via `qariah-sprint-run`, GATE-1 approved). Branch `sprint-38-qariah-reliability`, worktree `.claude/worktrees/determined-chandrasekhar-2d8a40`. PR pending. Base `qariah-main @ d2c7cb4f`.

## Headline

The most valuable output is what we **didn't build**. The owner explicitly flagged the version question at scope time, and it paid off: the originally-scoped **S38.3 (media3/Glide OOM #183)** and **S38.5 (native-SIGABRT #189)** were version-attributed to **v1 Flutter** (every member stamped vc1255 — a v1 build, not in v2's sequence `…1251,1257,1259…` — emitting `libflutter.so`/`ryanheise` frames impossible in RN) and DROPPED. Building Glide/media3 caps would have fixed a phantom. Production is the OLD app (Android prod = v1 Flutter vc35, Play prod halted → new installs get v1; iOS prod = old-v2 1121); the WIP v2 is **beta-only**, below Play's privacy floor, so the entire Play crash/ANR backlog is v1 and the genuine v2 signal is in Sentry. What shipped: the Settings-tab `BottomSheetModal` freeze fix (S38.1), the `deferNonCriticalBootServices` cold-start lever (S38.2), a diagnostics signal-hygiene drop (S38.6), the triage-bot frame-lineage classifier (S38.7), and a 32-issue attribution-driven backlog triage (S38.8). Internal beta `3.1.8 (1519)` iOS + build `1518` Android Play internal.

## What shipped

- **S38.1 — Settings-tab `BottomSheetModal` freeze fix** (incident #184 instance). On a slow-CPU device the Settings tab went touch-dead while a logically-closed bottom-sheet modal sat on it. Root cause: gorhom's modal has TWO siblings that stay hit-testable until the sheet fully animates closed — the `BottomSheetBackdrop` (`pointerEvents:'auto'`, full-screen, opacity-0) AND the elevated Body. The Redmi play-freeze work (2026-06-20, `c70efb62`) gated the PlayerSheet's Backdrop + Body; the Settings `BottomSheetModal` was a separate, ungated instance (the build-1362 two-sibling lesson). S38.1 gates BOTH on logical `isVisible` (fixes SignOut/Import/V1Restore). The whole-branch `/code-review` caught that the first commit (`09473507`) gated only the backdrop → the Body guard was added (`d27e589a`). `tsc` + unit test clean. The fast Pixel 3 can't reproduce the slow-CPU freeze, so the fix validates via the unit test + the proven (tester-validated) PlayerSheet pattern + the beta soak; on-device it's a no-regression check.

- **S38.2 — `deferNonCriticalBootServices` cold-start lever.** Sentry QARIAHV2-G (`slow-cold-start`, 48 ev/44 u) + QARIAHV2-S (`splash-hide-timeout`, 27 ev/17 u) on real v2 builds 1345/1353, OnePlus 8 Pro/Android 11; S34.1's `slow_init_service` tag named `Uploads Service` + `Verse Annotations` as boot-batch stragglers (S35.1's `lazyOpenFeatureDbs` already covered the feature DBs). New flag (default on) defers both out of `AppInitializer`'s non-critical batch; `VerseAnnotationDatabaseService.ensureReady()` now self-initializes on first call (mirrors TafseerDbService S35.1). Device-verified first-access works (see boot-gate). TECH_DEBT #163.

- **S38.4a — #234 FIXED.** `components/MushafSettingsContent.tsx` removed the conditional (`context!=='mushaf' || viewMode==='list'`) that HID the Translation/Transliteration toggles when the Mushaf settings sheet was opened in page-view. They're now always discoverable. Device-verified.

- **S38.6 — diagnostics doze-artifact drop.** Sentry QARIAHV2-1C `main-thread-stall` had `blocked_ms` of 2–6.7 minutes — far outside any real ANR (the OS kills a foreground ANR at ~5 s). A read-only probe of the captured stacks proved these are doze/`Looper`-suspend artifacts snapshotted at resume (idle `nativePollOnce`), concentrated on build 1345 because it shipped the ANR-watchdog BEFORE the #214 foreground gate (already on this branch). Added `if (e.blockedMs > 30_000) return` in `services/diagnostics/diagnostics.ts` — the **JS** ANR-watchdog listener, not the Kotlin module — as defense-in-depth for the stale-`in_foreground`-tag gap the AppState gate can miss.

- **S38.7 — triage-bot frame-lineage classifier.** `scripts/play-vitals-triage.mjs` `classifyAppLineage()` (`V1_FRAME_PATTERNS` incl. `libflutter.so`/`ryanheise` / `V2_FRAME_PATTERNS` incl. `com.facebook.react`/`libhermes.so`); rate-escalation gated on `lineage==='v2'`. Replaces the broken `vc≥500⇒v2` heuristic that mis-escalated v1 vc1255 as v2-critical. 20 tests. TECH_DEBT #164 (extend to `sentry-triage.mjs`).

- **S38.8 — attribution-driven backlog triage.** `docs/operations/triage-state.md` + 32 GitHub issues: 30 v1-noise closed NOT_PLANNED (the #183/#189 members + the v1 cold-start ANR lane) + #217 closed fixed-in-1361 + #222 fixed-in-1318; 5 false `severity:critical` removed; the v2 cold-start Sentry thread (#187/#164/#71/#221/#122/#218/#223/#109/#112) pinned open. Backlog 72 → ~40 open.

- **S38.3 / S38.5 DROPPED** (v1, not v2 — see headline). #200 / #119 **NOT_A_BUG** (#200 tester self-retracted on #199; #119 build-992-stale, Sprint-27 download guard present).

## Boot-gate

**Tier-2 RELEASE on Android (Pixel 3 / 8BNX1CU9Z), PASS, build 1518:**
- Launches past splash → onboarding → Listen tab renders with full catalog (Browse-by Rewaya/Country, Full Quran).
- #114 reciter profile (Zaynab Talha, single-rewaya Hafs·Murattal) under cold-pressure (`always_finish_activities 1`): surah rows render immediately (Al-Fatihah/Al-Baqarah/Ali 'Imran with calligraphy), not skeleton.
- S38.2 cold-start: force-stop + cold-launch under pressure → reaches Listen at check ~2, no stuck splash.
- S38.2 first-access: long-press Al-Mulk 67:4 → Bookmark → zero SQLite/VerseAnnotation errors → re-open shows "Remove Bookmark" + Collection "Bookmarks: 1 item" (the deferred DB lazy-opens + writes correctly).
- S38.4a #234: the page-view Mushaf settings sheet now shows the Translation/Transliteration toggles.
- S38.1: Settings renders + navigable (Dark toggle responds). No-regression (the slow-CPU freeze can't repro on the fast Pixel 3; the SignOut modal needs sign-in, anonymous here — modal+slow-CPU validation is beta-deferred).
- Zero native crashes, zero FATAL log lines across the whole session.

**iOS: release archive compiled + signed + uploaded clean** (TestFlight build 1519, `com.qariah.app.beta`). The archive compilation is the iOS native-code gate for an all-JS change set (no new/changed native modules); Android-release parity covers the shared-JS runtime.

## What I learned / standing notes

1. **Classify crash lineage by frame content, not versionCode.** For a Flutter→React-Native migration where version-code ranges overlap (v1's late Flutter builds reached vc1255), `vc≥threshold` is an unreliable v1/v2 discriminator. `libflutter.so`/`ryanheise` frames are impossible in RN regardless of the Play release view. Frame lineage is the primary classifier; versionCode is secondary confirmation only. The bot's wrong heuristic nearly cost two whole stories of phantom fixes.

2. **Play's crash-rate backlog for a halted-production app is almost entirely the previous release.** v2 is beta-only → below Play's ~50-event/day privacy floor → invisible in `crashRateMetricSet`; the dominant versionCodes are v1 (vc35 + vc1255). Use Sentry (release/dist-tagged per build) as the authoritative v2 crash source; treat Play's backlog as v1-only until a v2 build is promoted to production.

3. **gorhom `BottomSheetModal` has TWO touch-eating siblings — the Backdrop AND the elevated Body. Gate BOTH.** The Redmi play-freeze work (CLAUDE.md 2026-06-20, rule #2) taught that fixing only the Backdrop doesn't fix the Body. S38.1 replayed this on the Settings tab. Whenever adding a gorhom `BottomSheet`/`BottomSheetModal`, gate BOTH `renderBackdrop` AND the Body's `pointerEvents` on the logical open/closed state.

4. **Multi-minute `blocked_ms` from the ANR-watchdog is a doze/Looper-suspend artifact, not a freeze.** The `Looper` suspends during deep idle while the daemon keeps counting wall-clock; a 2–6.7 minute `blocked_ms` is a clock discontinuity (a real foreground ANR is OS-killed at ~5 s). Drop `blocked_ms > 30_000` before emitting (30 s = 6× headroom).

5. **Delegated governance prose needs the EXACT per-item outcomes or it hallucinates.** The governance-writeup subagent (sonnet) invented plausible-but-false S38.4 bug narratives, put the diagnostics drop in the Kotlin module, and mis-named the prop (`isOpen`). The fix: give the writer the precise outcomes (or write the load-bearing docs — CLAUDE.md, handoff — directly), and always review delegated docs against ground truth before committing.

## Deferred / owner-owed

- **Promote a v2 build → prod** (TECH_DEBT #155 + #160) — THE durable fix for the v1 crash rate + the ★1 "won't open" reviews. The latest beta 1518/1519 carries S38; owner-gated, after soak.
- **TECH_DEBT #80 (R8/Proguard)** — `minifyEnabled` off, `proguard-rules.pro` = Reanimated+TurboModule keep-rules only. Owner deferred to its own QA sprint.
- **TECH_DEBT #149** — re-dispositioned High→Low (the Samsung/A16 OOM is v1-only); the S35.2 probe stays live for v2; re-evaluate after a v2 prod promote + #152 wider rollout.
- **TECH_DEBT #163** (validate `deferNonCriticalBootServices` post-soak; upstream RFC if confirmed) · **#164** (extend `classifyAppLineage` to `sentry-triage.mjs`).
- **Cold-start splash-gate safety-net (Sprint 39 candidate)** — `/code-review` noted `fontsLoaded`/`isPlayerReady`/`mushafRestoreHandled` can each independently hold the splash; S38.2 only attacked the AppInitializer batch. A watchdog/force-hide recovery is a future lever for #112.
- **Upstream Bayaan PR** for S38.1's `BottomSheetModal` two-sibling gate — **OPENED 2026-06-29 as [thebayaan/Bayaan#310](https://github.com/thebayaan/Bayaan/pull/310)** (owner-requested at close-out; faithful port off `upstream/develop`, sibling of the merged #308). The media3/Glide OOM-cap upstream PR is dropped (not a real fix).
- **TECH_DEBT #161** — flip `Qariah/mobile-app` public (AGPL discharge, one-click). Owner-gated.
