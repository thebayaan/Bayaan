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

- #165 — `diagnostic-js-stall` (the expo-audio `runBlocking` freeze). Keep open until build **1318** is tester-verified (#36); then record `fixed-in:1318`.
- #164 — `slow-cold-start` (Tafseer DB init). Sprint 35 #144 (lazy-open) + Sprint 38 `deferNonCriticalBootServices` (Uploads + Verse-Annotations) in progress.
- #187 — v2 cold-start-hang umbrella. The genuine v2 signal is the Sentry boot-watchdog lane (#164/#71/#221/#122/#218/#223 + PostHog #109/#112, builds 1345/1353, OnePlus 8 Pro/Android 11). v1 ANR lane split out (Sprint 38).
- #71 — QARIAHV2-S `splash-hide-timeout` (boot_step: splash-gate, lastSeen 2026-06-29). Active v2 cold-start signal.
- #221 — QARIAHV2-1M `app-init-service-timeout` (build 1345). Active v2 cold-start signal.
- #122 — QARIAHV2-W `boot-not-completed` (builds 1295/1324/1353). Active v2 cold-start signal.
- #218 — v2 cold-start signal (build 1345). Active.
- #223 — v2 cold-start signal (build 1345). Active.
- #109 — PostHog "never completed boot" on 3.1.8. Active v2 cold-start signal.
- #112 — PostHog "splash never hidden within 12s" on 3.1.8. Active v2 cold-start signal.
- #184 — js-thread-freeze umbrella. S38.1 (Settings touch-eater fix) shipped; QARIAHV2-1C main-thread-stall is a watchdog doze-artifact concentrated on build 1345 (ages out); >30s defense-in-depth added (commit 7fe637a4).

## Fixed in build

`#<num> — fixed-in:<versionCode> — <what fixed it>`. The `close-on-fix` pass closes
these once the signal is quiet on builds ≥ that versionCode (and reopens on a newer-build recurrence).

- #217 — fixed-in:1361 — RNS iOS-26 accessory-helper KVO teardown (`NSRangeException` removing the `center` observer); fix `f3f7d573` (PR #235) merged to `qariah-main`, ships in beta 1361. Zero Sentry recurrence since fix; mark `QARIAHV2-1G` Resolved on prod promote.
- #222 — fixed-in:1318 — vc1251 expo-audio runBlocking deadlock (v2 accidental-publish ANR); patched by Sprint 33 `launchOnMain`.
- _(template — after 1318 verifies: `#165 — fixed-in:1318 — expo-audio runBlocking main-thread guard`)_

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
- **Sprint 38 — v1-noise cluster (vc1255/vc35 = v1 Flutter; libflutter.so/ryanheise frames; not v2 RN code). Reopen only if a real v2 versionCode ≥1257 surfaces these crash families.**
  - #183 (memory-oom umbrella) + members: #95, #125, #150, #151, #152, #153, #160, #212, #215, #216, #233, #242
  - #189 (native-sigabrt umbrella) + members: #94, #143, #177, #178, #230
  - v1 cold-start ANR lane: #74, #98, #154, #161, #179, #180, #181, #209, #220
