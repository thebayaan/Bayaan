# Redmi Note 9 Pro — "frozen UI, audio keeps playing" on build 1318 — diagnosis

**Date:** 2026-06-17 · **Device:** Redmi Note 9 Pro (`joyeuse`), Android 12 / MIUI V14.0.5.0, 5.7 GB RAM (NOT low-RAM)
**Build under test:** 3.1.8 (1318) — the expo-audio `runBlocking` patch build (`38716f4b`), the one #36 was gated on verifying.
**Tester repro:** reciter Safa Ghoulem (Qalun); played, left running **10–30 min, then froze**; screen ON *and* OFF, foreground *and* background. (Streaming source — Ar-Rahman, confirmed in the dump.)
**Artifacts:** `~/claude/qariah-v2-feedback/not-addressed/redmi note pro/` (freeze.log 54k lines, 121 MB bugreport, meminfo, media_session, tester note).

---

## TL;DR — root cause NOT established; and we now know WHY the evidence is blind

This is a four-way evidence gap, not a root cause:

1. **The pre-fix (1314) "JS-thread stall" telemetry is contaminated — it's from the *pre-guard* detector and bears the textbook background-suspension false-positive signature.** Cannot be used as proof of a real foreground freeze.
2. **The expo-audio `runBlocking` deadlock that 1318 fixed is a real, code-confirmed bug** (expo/expo#37712) — independent of the noisy telemetry. The patch is present and correct in 1318.
3. **The 6/17 1318 bugreport caught a healthy, idle, recovering app — but the snapshot fired ~35 s after the event, during a screen-off→unlock cycle, so it MISSED the freeze instant.**
4. **The one field instrument that could have caught a 1318 stall — the JS-stall heartbeat — is foreground-guarded, which structurally blinds it to the tester's described scenario (freeze while screen-off / backgrounded).** So 1318's telemetry silence is NOT evidence the fix worked.

**Did 1318 fix the tester's freeze? Genuinely unknown.** The `runBlocking` bug is gone from the dump, but we have no clean before/after evidence it was ever the tester's cause, and the tester still reports freezing.

---

## What IS proven (hard, from the 6/17 capture — agent forensics, line-verified)

From `pid 20695 @ 2026-06-17 16:25:55` thread dump + 1.04 M-line bugreport:

- **No thread deadlock.** `main` idle in the looper; `mqt_v_js` (Hermes) idle in `epoll_pwait`/looper — **not** wedged in `runBlocking`, no held-lock contention anywhere. The expo/expo#37712 signature is **absent**.
- **The app was alive and painting microseconds before the dump:** `RenderThread` Runnable mid-Skia-draw; `MediaCodec_looper` mid decoded-buffer callback; `AudioTrack` feeding. Audio genuinely playing.
- **The famous `Davey! 186s/218s` "3-minute stalls" belong to pid 9810 = Google App (`googlequicksearchbox`), NOT Qariah.** Qariah's own render warnings (`DequeueBuffer time out`) are all 16–108 ms.
- **The system never considered Qariah unresponsive:** zero `ANR in`, `DispatchEnabled:true / DispatchFrozen:false`, no window flagged not-responding.
- **Not an OEM freeze / not a kill:** procState 2 (foreground-service) — MIUI's Greeze/Scout freezer only touches cached (adj 900+) apps; no `am_kill`/`am_proc_died` for 20695; app demonstrably runs GCs + Binder + recents-enumeration *after* the dump.
- **Not memory:** PSS 411 MB, sub-ms GC pauses, no LMK on Qariah. (NOT the #149 OOM class; device is 5.7 GB.)
- **The dump is a SIGQUIT from `adb bugreport` (16:25:55), ~35 s after the last Qariah render (16:25:20) and during a screen-off→unlock focus-bounce.** The capture missed the event by design.

## What is NOT proven — and the two corrections to the prior record

- **Correction to task #35 ("JS-thread hard-lock, Redmi/1314"):** the 3 `diagnostic-js-stall` events it leaned on (this device, 6/13, dist 1314, `overrun_ms` up to **217 706** ≈ 3.6 min) are from the **pre-guard** detector — they carry `app_state=active` and **lack `fg_guarded`**, i.e. they predate `d4035101`. That commit's own message: the old detector produced *"multi-minute 'overruns' on idle/pocketed phones"* as false positives. Three multi-minute overruns inside an 11-minute session is physically consistent with **screen-off timer suspension**, not 3 discrete foreground JS-blocks. → the "JS hard-lock" signal is unreliable; it neither proves nor disproves a real foreground freeze.
- **The foreground-guard is a structural blind spot for THIS tester.** `services/diagnostics/diagnostics.ts`: the heartbeat reports a stall only if no background excursion occurred in the interval AND `AppState.currentState === 'active'`. The tester's freeze is explicitly screen-off / backgrounded — exactly the window the guard suppresses. So even a *real* background-playback stall on 1318 would be invisible.

---

## Recommendation — instrument the gap (no root cause is reachable from current artifacts)

The structural problem: **every freeze instrument we have is foreground-gated or capture-too-late, but the tester's freeze is a background / screen-off + long-playback event.**

1. **(Highest value) Un-blind the JS-stall heartbeat while the audio FGS is alive.** The foreground-guard is correct for *cold* background (timers legitimately suspended) but WRONG when a `mediaPlayback` foreground service is running — the process is supposed to be live then, so a stall is real even if screen-off. Change the gate from `active` to `active OR (backgrounded AND audioPlaybackActive)`. This un-blinds the detector for precisely the tester's scenario. Report-only, behind `enableDiagnostics`.
2. **Get the tester onto 1345+ and into the diagnostics cohort.** 1345's native `qariah-anr-watchdog` (`main-thread-stall`, scope=anr) pings the main Looper from a native Kotlin thread — it does NOT depend on JS foreground state, so it catches a native main-thread freeze during background playback that the JS heartbeat misses. Android-only + cohort-gated → **dial `diagnostics_mode` rollout up** (TECH_DEBT #152).
3. **Replace the manual capture protocol — it cannot catch this class.** `adb bugreport` is ~35 s+ too late and release builds block `kill -3`. The resident detectors above (auto-report AT the stall) are the fix; or ship a diagnostic build that auto-dumps thread state on a detected stall.
4. **Targeted repro (release build, A35/Pixel 3):** Safa Ghoulem (Qalun), **streaming** source, **20–30 min background playback, screen OFF**; watch (a) does audio survive (S33.2 path), (b) does an un-guarded FGS-active heartbeat fire. MIUI-specifics likely don't matter for the JS/audio mechanism (only for the OEM-kill path, already covered by S33.2).

## Status of #36
**Do NOT promote / upstream on the strength of "1318 verified."** It is not verified — the fix addresses a real bug but its tie to the tester's freeze is unproven, and the tester still reports freezing. Recommendation: instrument (above), then re-test on an un-blinded build before closing #36.
