# Triage state ledger

**`scripts/triage-lifecycle.mjs` reads this file on every run** so its automatic
close/reopen passes respect deliberate human decisions and don't undo them.

It is the small, human-editable "where everything stands" record the auto-lifecycle
needs. Edit it by hand when a decision changes; the script parses the `#<number>`
references out of the three sections below (everything else here is for humans).

How each section is used:

| Section | Pass that reads it | Effect |
|---|---|---|
| **Pinned open** | `resolve-on-quiet` | never auto-close these, even if the signal goes quiet (they're under active work) |
| **Fixed in build** | `close-on-fix` | close when the signal is quiet on builds ≥ the recorded versionCode |
| **Resolved / duplicate — do not reopen** | `reopen-on-recurrence` | never reopen these (belt-and-suspenders on top of the `NOT_PLANNED` close-reason skip) |

The lifecycle already skips `incident:` umbrellas and any `NOT_PLANNED`-closed issue
automatically; this ledger covers the cases it can't infer (a quiet-but-active issue,
a build-keyed fix, a `COMPLETED`-closed issue we nonetheless don't want reopened).

---

## Pinned open

Issues to keep open even if their signal goes quiet — they're under active
investigation or pending verification. Move an entry to **Fixed in build** (or just
delete it) once its fix lands + verifies.

- #187 — v2 cold-start-hang umbrella. Genuine v2 signal = the Sentry boot-watchdog lane (#71/#221/#122/#218/#223 + PostHog #109/#112). **Sprint 39:** #250 merged — `deferNonCriticalBootServices` defers Uploads + Verse-Annotations off the boot batch and the >30s doze-drop kills the false-stall class. Members #71/#109/#112/#218/#221 (boot-batch stragglers) move to **Fixed-in:`<S39-beta>`** at close (the build carrying #250's defer). #223 is a separate residual (see below — NOT fixed by #250). Keep umbrella open until members close on the S39 beta + #223 is repro'd.
- #71 — QARIAHV2-S `splash-hide-timeout`. Active until the S39 beta (#250 defer) is quiet; then Fixed-in:`<S39-beta>`.
- #221 — QARIAHV2-1M `app-init-service-timeout` (build 1345). Active until the S39 beta (#250 defer) is quiet.
- #122 — QARIAHV2-W `boot-not-completed` (recurred 2026-06-27, builds 1295/1324/1353). Active — verify on the S39 beta (#250 defer + doze-drop).
- #218 — `splash-hide-timeout` (build 1345). Active until the S39 beta (#250 defer) is quiet.
- #223 — v2 cold-start `catalog-fetch-start` stall on slow/low-RAM devices (build 1345). **S39.1 investigation: NOT a blocking-fetch bug.** With `bundleFirstCatalog:true` + `EXPO_PUBLIC_KILLSWITCH_URL` unset, `getAllReciters()` (`services/dataService.ts:200-298`) has no awaited network fetch on any branch (cache-hit / bundled-seed both return immediately + fire-and-forget refresh). `catalog-fetch-start` is just where the JS pointer sat during a slow-CPU JS-thread-starvation freeze (the Redmi/slow-SoC class), not a blocking op — so #250's defer does NOT resolve it. Needs a **device repro** to localize. Stays active/pinned. Fix-when-repro'd: hard-timeout wrapper resolving `getAllReciters()` from the bundled/cached catalog if init hasn't returned within ~Ns (decouples splash-hide from any catalog work) — NOT the `allowStale` change. (TECH_DEBT row added.)
- #109 — PostHog "never completed boot" on 3.1.8. Active until the S39 beta is quiet.
- #112 — PostHog "splash never hidden within 12s" on 3.1.8. Active until the S39 beta is quiet.
- #184 — js-thread-freeze umbrella. S38.1 (Settings touch-eater fix) shipped; QARIAHV2-1C main-thread-stall is a watchdog doze-artifact concentrated on build 1345 (ages out); >30s defense-in-depth added (commit 7fe637a4). Member #165 fixed-in:1361 (below) — close umbrella when #165 closes.
- #365 — QARIAHV2-2A `SurfaceControl.checkNotReleased()` NPE (fatal, 1 event/1 user, OPPO CPH2271 / Android 13, build 1717). **Not "no fix available" — the fix is already merged on `qariah-main` and is simply unshipped.** expo-splash-screen **56.0.0** added a mitigation for this exact AOSP defect ([expo/expo#44584](https://github.com/expo/expo/pull/44584), [issuetracker 242118185](https://issuetracker.google.com/issues/242118185)): it clears the splash exit-animation listener on `onActivityStopped` for API 31-33, which disables the server-side transfer path entirely. Build 1717 was cut from `release/3.2.0-pre-sdk56` (SDK 55, expo-splash-screen 55.0.10) which lacks it; `qariah-main` pins `~56.0.10` via the SDK-56 absorption (PR #257), so the first build cut from main carries it. **No 55.x backport exists and none should be made** — the rollout is live, 1 event is far under any gate, and the author states the mitigation is partial (AOSP itself is still unfixed). Pinned so `triage-lifecycle.mjs` does not auto-close it on quiet before that build ships. Move to Fixed-in:`<first build with expo-splash-screen >=56.0.0>` then. Mechanism is *exit listener fires after activity stop*, so cross-link #357 `incident:oem-activity-kill`; #187 is only the enabling condition (a long splash hold widens the window). NOT OPPO-specific — public reports are Pixel-dominated.
- #351 — iPad onboarding overlap (What's-New "Next" painting over the welcome screen's "Get started"). **Fixed on `qariah-main` by `330c3b68` (PR #360) but in NO shipped build** — Android 1717 and iOS 1718 both predate it, so it ships on the next release cut. Verified by layout derivation only; **iPad device verification still owed** (no iPad attached — the only device here is an Android Pixel 3). Move to Fixed-in:`<next-build>` once a build carrying it ships and an iPad confirms. Residual tracked here rather than separately: the What's-New modal still presents over the welcome screen on first run (root-mounted unconditionally in `app/_layout.tsx`), which is the issue's alternative remedy — an open product decision, not a defect.

## Fixed in build

`#<num> — fixed-in:<versionCode> — <what fixed it>`. The `close-on-fix` pass closes
these once the signal is quiet on builds ≥ that versionCode (and reopens on a newer-build recurrence).

- #475 — fixed-in:2025 — the per-page Mushaf labels are floored to stay on the page: both the phone-landscape and the tablet gutters now hold at least `inset + PAGE_LABEL_BAND` (52), so the surah / juz / page-number offsets can no longer go negative and be clipped by the screen edge, and both page-number formulas moved into `getPageLabelOffsets()` so the regression test covers the `pageLayout: 'book'` default (PR #484); internal beta 3.2.2 (2025) via auto-sprint PR #485 (2026-09-24). **The fix itself is NOT verified by this build's gate.** The clipping only occurs when iOS 26 liquid glass makes `main.tsx` pass 0 for both chrome heights, and the only physical device on the build host is an Android Pixel 3, which cannot reach that path; the iOS gate ran on an 18.2 simulator. The owner opening the Mushaf in landscape on TestFlight 2025 — on an iOS 26 iPhone and an iOS 26 iPad — is the real test. Android and non-glass iOS provably do not move (they pass 60 for both heights, clearing the floor by a fixed margin; asserted in the test). Close when quiet on ≥2025, or at production via prod-close.mjs.
- #458 — fixed-in:2013 — the Skia paragraph dispose is deferred behind an empty `runOnUIAsync` barrier worklet, so a queued UI-thread draw can no longer replay against freed memory (`utils/skiaDeferredDispose.ts`, PR #466); internal beta 3.2.2 (2013) via auto-sprint PR #468 (2026-09-23). **The crash itself is NOT verified by this build's gate** — it is iOS-only on `iPhone16,1` / iOS 26.6.2, never reproduced on demand, and the iOS gate ran on the 18.2 simulator. The owner rotating the Mushaf repeatedly on TestFlight 2013 is the real test. The deferral's own risk (a delayed native free) WAS measured: TECH_DEBT #120 protocol on the Pixel 3, release builds, showed no retained generation in steady state. Close when `QARIAHV2-3X` is quiet on ≥2013, or at production via prod-close.mjs.
- #455 — fixed-in:2013 — the root error boundary now reports to Sentry (fingerprinted by message, flushed) and renders a readable recovery screen with the event reference, instead of a blank screen and a `console.error` that reached nothing (PR #456); internal beta 3.2.2 (2013) via auto-sprint PR #468 (2026-09-23). In-sprint review fixes: the retry budget is per-incident rather than per-process, and `getDerivedStateFromError` clears the previous event id so the screen cannot show a stale reference. **This does not fix the crash the owner hit** — that cause is still unknown and did not reproduce; this is what makes the next occurrence carry a stack. **Sentry ingestion is unproven on a simulator and cannot be proven there** (`beforeSend` drops simulator events). Close only once a real boundary event arrives with a stack, not on quiet.
- #421 — fixed-in:1974 — the iOS 26 mini-player row takes `flex: 1`, so its content centres in the fixed `NativeTabs.BottomAccessory` frame instead of sitting low and clipping the artwork (PR #442); internal beta 3.2.2 (1974) via auto-sprint PR #445 (2026-09-16). Verified on the iOS 26.5 simulator only (the 04-mini-player-close flow is android-only and the gate ran on iOS 18.2). Close when quiet on ≥1974, or at production via prod-close.mjs.
- #407 — fixed-in:1930 — the memory-pressure probe fails closed on the remote `diagnostics_mode` path: only an explicit `memoryProbe: true` starts it, so a stale cached pre-kill payload can no longer turn it on (PR #410); internal beta 3.2.2 (1930) via auto-sprint PR #411 (2026-09-11). Close when quiet on ≥1930, or at production via prod-close.mjs.
- #394 — fixed-in:1922 — the v1 restore counts surah favorites only after their write lands, and reports a lost write as `v1-restore-write-loss` (PR #403); internal beta 3.2.2 (1922) via auto-sprint PR #406 (2026-09-10). Reciter/recitation counts are not covered yet → TECH_DEBT #216. Close when quiet on ≥1922, or at production via prod-close.mjs.
- #398 — fixed-in:1922 — one "device is out of storage" toast per session when a persisted-store write fails on a full device (PR #405); internal beta 3.2.2 (1922) via auto-sprint PR #406 (2026-09-10). Real filled-volume device check still owed (PR #405 checklist). Close when quiet on ≥1922, or at production via prod-close.mjs.
- #400 — fixed-in:1922 — the mini-player's announced label follows the visible subtitle (e.g. "Still loading…") instead of the artist (PR #404); internal beta 3.2.2 (1922) via auto-sprint PR #406 (2026-09-10). Re-check at the #284 merge, whose label is still `${title}, ${artist}`. Close at production via prod-close.mjs.
- #329 — fixed-in:1902 (iOS) / 1901 (Android) — a failed hydrating read no longer lets the next write destroy persisted user data; all 17 persisted stores route through `services/storage/hydrationGuardedStorage.ts` (PR #331); internal beta 3.2.2 via auto-sprint PR #390 (2026-09-09). Close when quiet on ≥1901, or at production via prod-close.mjs.
- #388 — fixed-in:1902 (iOS) / 1901 (Android) — the v1-restore zero-merge alarm counts already-present items, so a benign all-duplicates re-run stops reporting as a failed merge (PR #389, plus an in-sprint review fix counting a repeated surah row as already-present); internal beta 3.2.2 via auto-sprint PR #390 (2026-09-09). Close when quiet on ≥1901, or at production via prod-close.mjs.
- #349 — fixed-in:1769 — Mushaf phone-landscape horizontal safe area (PR #372); internal beta 3.2.2 (1769) via auto-sprint PR #386 (2026-09-07). Close when quiet on ≥1769, or at production via prod-close.mjs.
- #364 — fixed-in:1769 — QCF renderer follows the layout metrics in landscape/iPad (PR #371); internal beta 3.2.2 (1769) via auto-sprint PR #386 (2026-09-07). Close when quiet on ≥1769, or at production via prod-close.mjs.
- #365 — fixed-in:1769 — QARIAHV2-2A SurfaceControl NPE — splash-transfer fix pinned as merged (PR #369); internal beta 3.2.2 (1769) via auto-sprint PR #386 (2026-09-07). Close when quiet on ≥1769, or at production via prod-close.mjs.
- #351 — fixed-in:1769 — iPad onboarding What's-New card overlap (PR #368); internal beta 3.2.2 (1769) via auto-sprint PR #386 (2026-09-07). Close when quiet on ≥1769, or at production via prod-close.mjs.
- #358 — fixed-in:1769 — Mushaf pages 1–2 blank in phone landscape — both renderers after the review fix (PR #363); internal beta 3.2.2 (1769) via auto-sprint PR #386 (2026-09-07). Close when quiet on ≥1769, or at production via prod-close.mjs.
- #217 — fixed-in:1361 — RNS iOS-26 accessory-helper KVO teardown (`NSRangeException` removing the `center` observer); fix `f3f7d573` (PR #235) merged to `qariah-main`, ships in beta 1361. Zero Sentry recurrence since fix; mark `QARIAHV2-1G` Resolved on prod promote.
- #222 — fixed-in:1318 — vc1251 expo-audio runBlocking deadlock (v2 accidental-publish ANR); patched by Sprint 33 `launchOnMain`.
- #164 — fixed-in:1518 — `slow-cold-start` (QARIAHV2-G). S35.1 `lazyOpenFeatureDbs` (1345) reduced but did NOT clear the slow-SoC class — post-1345 stragglers (builds 1353/1508 on one Xiaomi Redmi `220733SI`, Android 12) still tripped the 8s boot watchdog; S38.2 `deferNonCriticalBootServices` (1518) is the complete lever. Zero events on any build ≥1518 (incl. the SDK-56 launch base 1549+/1562). The 2026-07-01/07-04 reopen was a build-blind straggler, NOT a launch-base recurrence. The slow-SoC cold-start residual lives on #223. (Sprint 41.)
- #270 — duplicate of #421 (owner decision 2026-09-16). The Sprint 42 spacing fix (`96c8c53c`) merged with #274 on 2026-09-09; the remaining iOS 26 mini-player clipping is #421 (draft PR #442).
- #267 — Shuffle on iOS plays with no acknowledgement. By design, not a v2 defect. Owner punted it as an upstream candidate on 2026-09-16: TECH_DEBT #220.
- #165 — fixed-in:1361 — `diagnostic-js-stall` Redmi play-time UI freeze; load-bearing fix = gorhom `BottomSheetBackdrop` gated on logical `sheetMode` + `forceDarkAllowed=false` (PR #214/#227), tester-confirmed on the real Redmi. (Sprint 39 — supersedes the stale 1318 pin.)
- #186 — fixed-in:1361 — `deeplink-dropped` cold-start replay; fixed by PR #225. Close umbrella when members quiet on ≥1361. (Sprint 39.)
- #213 — fixed-in:1361 — `playback-killed-in-background` (single event, SM-N975W); S33.2 battery-unrestrict prompt + #156 bounded re-prompt ship in 1361. Reopen only on a multi-user ≥1361 recurrence. (Sprint 39.)
- #261 — fixed-in:1625 — QARIAHV2-1R `fetch failed: The network connection was lost`. A best-effort community-reflections `.catch` was escalating transient iOS -1005 network blips to Sentry; S41.6 `beforeSend` drop (`ce452fce`) stops the over-reporting. Ships in the SDK-56 launch base 1625/1626; resolves on quiet once a build ≥1625 is out. (Sprint 42 triage.)

## Resolved / duplicate — do not reopen

Intentionally closed; the auto-lifecycle must not reopen them. (All are already
`NOT_PLANNED`, so the close-reason skip covers them too — listed here for the record
and as a guard if any were ever re-closed `COMPLETED`.)

- #59 — fixed (`Sentry.init enableNativeFramesTracking:false`, #62).
- #99, #111, #114 — v1 (Flutter) App Store reviews, not v2 bugs (phantoms).
- #166, #171, #172 — duplicate of #165 (one `diagnostic-js-stall` signal).
- #157 — duplicate of #160 (one media3 `OutOfMemoryError` family).
- #169, #175 — duplicate of #164 (one `slow-cold-start` signal).
- #91, #75 — duplicate of #74 (one Play ANR `nativePollOnce` signal).
- #205 — QARIAHV2-19 `AppExitInfo` ANR, 1 event/1 user, Xiaomi 220733SI ~1.92 GB / Android 12, build **1293** (Sprint-32-era, predates the 1300-series). Main-thread stack is idle in the looper (`nativePollOnce`), no app code — low-fidelity OS-kill-as-ANR noise, fixed-forward by 1318. Reopen only if the signature recurs across multiple users on **1345+**.
- #313 — `[Release health] com.qariah.app@3.2.0+1713 below gate`. NOT a real-user regression: the entire deficit is QARIAHV2-1Z, ONE `WatchdogTermination` from a VIRTUALIZED device (`device: iPhone99,7`, `device.model_id: VPHONE300AP`, kernel ARM64_VMAPPLE) dated 2026-08-05, still `count=1 / users=1 / first=last seen` when re-verified 2026-08-12. It defeats both standard attribution filters (reports `simulator: false` AND `environment: production`), so the model id is the only tell. Exclude it and 1713 is clean — its only other issues are level=warning and first-seen 2026-06-10 / 06-27, pre-dating the release. The percentage is *improving* as the denominator grows (98.41% → 99.40% sessions), the signature of one fixed old event diluting. ⚠️ `release-health.mjs` dedups against OPEN issues only, so it MAY re-file this until 1713 crosses the gate arithmetically (needs ≥200 sessions for 99.50%, ≥100 users for 99.00%; it was at ~168 sessions / ~75 users and gaining ~20 iOS users/day, so it should self-clear within ~1–2 days). Re-open the question only if the fatal count on 1713 exceeds 1, or a second distinct user appears on QARIAHV2-1Z.
- #200 — TestFlight screenshot artifact, NOT_A_BUG (prior comment). v1 vc1255 — not v2 RN code.
- #119 — TestFlight screenshot artifact, NOT_A_BUG (prior comment). v1 vc1255 — not v2 RN code.
- #164 — QARIAHV2-G `slow-cold-start`. The 2026-07-01/07-04 reopen was a **pre-1518 straggler** (builds 1353/1508, one Xiaomi Redmi `220733SI`), NOT a launch-base recurrence. **Sprint 42 (TECH_DEBT #172, `cfea69c2`) made the Sentry reopen-on-recurrence pass build-aware** — it now parses the recurrence event's versionCode and skips reopen when `< fixed-in:1518`, so this belt-and-suspenders entry is structurally redundant (the `fixed-in:1518` entry above now suffices). Kept for the record; reopen only if the signature surfaces on a build **≥1518**. Slow-SoC cold-start residual → #223. (Sprint 41 / 42.)
- **Sprint 38 — v1-noise cluster (vc1255/vc35 = v1 Flutter; libflutter.so/ryanheise frames; not v2 RN code). Reopen only if a real v2 versionCode ≥1257 surfaces these crash families.**
  - #183 (memory-oom umbrella) + members: #95, #125, #150, #151, #152, #153, #160, #212, #215, #216, #233, #242, #259
  - #189 (native-sigabrt umbrella) + members: #94, #143, #177, #178, #230
  - #259 note — `java.lang.OutOfMemoryError` on a HandlerThread inside MIUI's own `android.os.perfdebug.MessageMonitor`; 100% Android-OS/`com.miui.base.*` frames, zero app frames; vc1255 (v1), 1 user, 0.00% rate. Xiaomi-framework/system artifact under process memory pressure — not attributable to v2 code. (Sprint 41.)
  - v1 cold-start ANR lane: #74, #98, #154, #161, #179, #180, #181, #209, #220
