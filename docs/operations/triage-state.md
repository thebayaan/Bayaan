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

## Fixed in build

`#<num> — fixed-in:<versionCode> — <what fixed it>`. The `close-on-fix` pass closes
these once the signal is quiet on builds ≥ that versionCode (and reopens on a newer-build recurrence).

- #217 — fixed-in:1361 — RNS iOS-26 accessory-helper KVO teardown (`NSRangeException` removing the `center` observer); fix `f3f7d573` (PR #235) merged to `qariah-main`, ships in beta 1361. Zero Sentry recurrence since fix; mark `QARIAHV2-1G` Resolved on prod promote.
- #222 — fixed-in:1318 — vc1251 expo-audio runBlocking deadlock (v2 accidental-publish ANR); patched by Sprint 33 `launchOnMain`.
- #164 — fixed-in:1518 — `slow-cold-start` (QARIAHV2-G). S35.1 `lazyOpenFeatureDbs` (1345) reduced but did NOT clear the slow-SoC class — post-1345 stragglers (builds 1353/1508 on one Xiaomi Redmi `220733SI`, Android 12) still tripped the 8s boot watchdog; S38.2 `deferNonCriticalBootServices` (1518) is the complete lever. Zero events on any build ≥1518 (incl. the SDK-56 launch base 1549+/1562). The 2026-07-01/07-04 reopen was a build-blind straggler, NOT a launch-base recurrence. The slow-SoC cold-start residual lives on #223. (Sprint 41.)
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
- #200 — TestFlight screenshot artifact, NOT_A_BUG (prior comment). v1 vc1255 — not v2 RN code.
- #119 — TestFlight screenshot artifact, NOT_A_BUG (prior comment). v1 vc1255 — not v2 RN code.
- #164 — QARIAHV2-G `slow-cold-start`. The 2026-07-01/07-04 reopen was a **pre-1518 straggler** (builds 1353/1508, one Xiaomi Redmi `220733SI`), NOT a launch-base recurrence. **Sprint 42 (TECH_DEBT #172, `cfea69c2`) made the Sentry reopen-on-recurrence pass build-aware** — it now parses the recurrence event's versionCode and skips reopen when `< fixed-in:1518`, so this belt-and-suspenders entry is structurally redundant (the `fixed-in:1518` entry above now suffices). Kept for the record; reopen only if the signature surfaces on a build **≥1518**. Slow-SoC cold-start residual → #223. (Sprint 41 / 42.)
- **Sprint 38 — v1-noise cluster (vc1255/vc35 = v1 Flutter; libflutter.so/ryanheise frames; not v2 RN code). Reopen only if a real v2 versionCode ≥1257 surfaces these crash families.**
  - #183 (memory-oom umbrella) + members: #95, #125, #150, #151, #152, #153, #160, #212, #215, #216, #233, #242, #259
  - #189 (native-sigabrt umbrella) + members: #94, #143, #177, #178, #230
  - #259 note — `java.lang.OutOfMemoryError` on a HandlerThread inside MIUI's own `android.os.perfdebug.MessageMonitor`; 100% Android-OS/`com.miui.base.*` frames, zero app frames; vc1255 (v1), 1 user, 0.00% rate. Xiaomi-framework/system artifact under process memory pressure — not attributable to v2 code. (Sprint 41.)
  - v1 cold-start ANR lane: #74, #98, #154, #161, #179, #180, #181, #209, #220
