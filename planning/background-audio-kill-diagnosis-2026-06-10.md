# Background-audio kill — root cause + repro matrix (A35, 2026-06-10)

**Trigger:** tester (Samsung Galaxy A55, SM-A556E, One UI 6.1 / Android 14) reports audio stops when the app is moved to the background. Could not be reproduced on a stock A35 by earlier checks. Owner asked to exhaust all theories incl. memory pressure.

**Device under test:** Galaxy A35 (SM-A356U1), One UI 6.1 / Android 14, 5.5 GB RAM, diagnostic build `3.1.8 (1305)` (`diagnostic_build=true`, Sentry session replay on).

---

## TL;DR — ROOT CAUSE FOUND

**Samsung battery restriction is the trigger, not backgrounding per se.** When the app is in the **restricted standby bucket** (Samsung "Sleeping apps" / "Deep sleeping apps", a manual "Restrict" toggle, or the default "Put unused apps to sleep" after idle days), the media foreground service is demoted and the OS then **stops the audio service "due to app idle"** — audio dies. On an **unrestricted** app the same backgrounding survives indefinitely. That asymmetry is exactly why the tester hits it and a clean A35 did not.

Mechanism, measured:

| State | `oom_score_adj` | Outcome |
|---|---|---|
| Foreground, playing | 0 | — |
| **Backgrounded, UNRESTRICTED, playing** | **50** | protected FGS — survives screen-off, 5 min, notifications-denied |
| **Backgrounded, RESTRICTED bucket, playing** | **700** | cached-app tier → `ActivityManager: Stopping service due to app idle` → **audio dies** |

Restriction demotes the media service **14× in kill-priority** (adj 50 → 700). At adj 700 it is both (a) stopped by AM for "app idle" and (b) a prime lmkd target under memory pressure.

---

## Repro matrix

| # | Scenario | Setup | Result |
|---|---|---|---|
| S0 | Setup | onboarding → Shuffle → playing, media3 session `PLAYING(3)` | baseline OK |
| S1 | HOME, screen on, 60s | unrestricted | **SURVIVES** (adj 50, FreecessController `important[fg-service]`) |
| S2 | Screen off, 5 min | unrestricted | **SURVIVES** (`PLAYING(3)`, process + notification intact) |
| S3 | POST_NOTIFICATIONS **denied** + background 90s | `pm revoke`, USER_FIXED | **SURVIVES** — the `foregroundServiceType=mediaPlayback` keeps it `important[fg-service]` even with the notification suppressed. (The Sprint-24 fix works for this path.) |
| **S5** | **Restricted bucket + Doze, bg** | `am set-standby-bucket restricted` + `deviceidle force-idle` | **KILLS** → `W ActivityManager: Stopping service due to app idle: com.qariah.app/expo.modules.audio.service.AudioControlsService`. adj climbed to 700 (took ~12 min idle to settle). |
| S6a | Memory-trim signals @ adj 50 | `am send-trim-memory COMPLETE / RUNNING_CRITICAL` | **SURVIVES** — app does NOT voluntarily release audio on trim; not self-inflicted. |
| S6b | `am kill` (lmkd proxy) @ adj 50 | unrestricted | **SURVIVES** — too protected to kill; confirms lmkd won't touch it unrestricted. |
| S7 | Stock battery-saver (`low_power=1`), bg 90s | — | **SURVIVES** — generic battery-saver alone does not kill it; the *restricted bucket* specifically does. |

**Memory-pressure verdict (owner's theory):** on a normally-running app (adj 50) memory pressure cannot kill it — it's too protected, and it ignores trim signals. Memory pressure becomes lethal **only after** battery-restriction demotes it to adj 700. So memory pressure is a *contributing* factor gated on restriction, not an independent cause.

---

## Two kill paths under restriction (and a telemetry gap)

- **Path A — whole-process death** (lmkd under pressure, OEM task-killer, swipe-from-recents). The **playback sentinel CATCHES this** — verified: a `pm revoke` force-stop while playing produced `playback-killed-in-background` (SM-A356U1, dist 1305, `diagnostic_build=true`) on next launch.
- **Path B — service stopped, process survives** (the S5 `Stopping service due to app idle`). **The sentinel MISSES this.** When the media3 player is released, `ExpoAudioProvider` sees `status.playing → false` and treats it as a graceful stop (`clearPlaybackActive()`, [ExpoAudioProvider.tsx:360](services/audio/ExpoAudioProvider.tsx)). No event. This is likely the *dominant* Samsung symptom, so even the diagnostic build under-reports it.

---

## Fixes (recommended)

1. **Battery-optimization exemption (the real cure).** The app today declares **no** `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` and has no in-app path to fix a restricted state. Add the permission + a one-time prompt (`PowerManager.isIgnoringBatteryOptimizations()` / detect `getAppStandbyBucket()==RESTRICTED`) guiding the user to set the app **Unrestricted** + turn off "Put app to sleep." Standard for audio/podcast apps; an exempted app keeps adj low and is never "app idle"-stopped.
2. **Close the telemetry gap (Path B).** In `ExpoAudioProvider`, when `status.playing` flips false while `AppState !== 'active'` AND no user-initiated `pause()` just occurred, report `playback-stopped-in-background` (Sentry + PostHog) instead of silently clearing. Telemetry-only, no behavior change.
3. (Minor) `interruptionMode: 'doNotMix'` means audio won't auto-resume after a call — by design; out of scope.

---

## Notes
- Audio is **streamed** from CDN (`createAudioPlayer({uri})`, no local cache), so under a long Doze network blackout a buffer-drain stall is a *secondary* possibility, but S5's kill was a service stop, not a buffer stall.
- Device left reset to clean state (active bucket, appops allow, battery reset, low_power off, Doze unforced) after testing.
</content>
</invoke>
