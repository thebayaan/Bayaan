# Playback UI-freeze ("shuffle plays, can't pause") — discrete investigation

**Date:** 2026-06-11
**Trigger:** owner review of the tester's original videos found his report had TWO issues; only one (the background-audio kill, S33.2) was ever investigated discretely. The second — recitation starts (via Shuffle), the app freezes, pause/anything is unresponsive — had been subsumed into the backgrounding work.

## Evidence from the original videos (`/tmp/not-addressed`, WhatsApp exports)

**May 22 video (65.8s)** — audio-activity map (ffmpeg silencedetect) correlated with 0.5fps frames:
- 27.6s: recitation starts (Zaynab Talha profile).
- 27–50s: profile screen near-static across ~20s of frames; no player sheet ever opens; three ~2.8s audio gaps (track transitions or buffering).
- ~50s: tester goes to the home screen → audio dies at 52.5s and never returns (the OEM kill, fixed + device-verified in S33.2).
- 56–62s: back in app, then pulls the notification shade — consistent with trying to pause from the media notification because in-app controls weren't responding.
- **Both reported issues are in this one video.**

**May 30 10:18 video (52.7s)** — fresh Play-Store install → onboarding → browse (responsive, screens change ~1/s through 38s) → Shuffle toast → audio starts at 42.3s → mini-player appears; final ~10s near-static (ambiguous: frozen vs. just listening).

**Build vintage:** both videos predate Sprint 30 (2026-06-04). May 22 ≈ 3.1.6-era sideload; May 30 ≈ 1250/1251. Neither has B3.

## Prime suspect (historical): Sprint 30 B3

`ee896dd` narrowed **11 whole-store `recentlyPlayedStore` subscriptions to selectors**, killing the playback-tick re-render of the Listen tab + heroes. Pre-B3, every playback progress tick re-rendered the Listen tab tree — on a mid-range device during a fresh-install cold cache (67 reciter photos loading, catalog work), that presents exactly as "audio plays, UI frozen, taps dropped." Both tester videos are pre-B3. Sprint 28's Adhkar-skip and Sprint 30 B1/B2 further cut the same-window main-thread load.

## Current-build repro attempt — NO REPRO (A35, release 1303, 2026-06-11)

Fresh `pm clear` → onboarding walked → Listen tab → Shuffle, on SM-A356U1 (same One UI family as the tester's A55):

| Probe | Result |
|---|---|
| Shuffle tap → media3 `PLAYING(3)` | **2.3s** |
| Mini-player pause tap → `PAUSED(2)` | **~180ms** |
| Resume tap → `PLAYING(3)` | **~190ms** |
| 5 rapid pause/play taps (400ms apart) | every tap registered (odd count → PAUSED) |
| Scroll during playback | responsive |
| logcat `Choreographer Skipped` / `ANR in` / input-timeout | **zero lines** for the whole sequence |

Sentry corroboration: zero events from `device.model:SM-A556E` (his builds predate instrumentation) and zero ANR-class issues project-wide in 14d.

## Verdict

The freeze was real on his pre-June-4 builds, is best explained by the pre-B3 playback-tick re-render storm (compounded by pre-Sprint-28/30 cold-start load on a fresh install), and **does not reproduce on the current build**. No code change owed now. Closure is empirical, not code-trace-certain: we couldn't rebuild his exact vintage for an A/B (no pre-B3 APK survives), so the attribution to B3 is best-fit, and the definitive confirmation is the tester retesting on a ≥1301 build.

## Follow-ups

1. **Ask the tester to retest pause-during-playback on the current public beta (1301)** — his prior "still broken" reports were all on pre-B3 builds.
2. If he still freezes on ≥1301: it's device/state-specific — the diagnostic build (1305, heartbeat stall detector + masked replay) is the instrument; a heartbeat-overrun event during playback would name the blocked-JS culprit directly.
3. The 1300-vs-1301 soak's `app_opened`-adjacent metrics double as a freeze watch: a frozen-UI cohort shows up as short sessions with playback but no further interaction events.

---

## ADDENDUM (same day, later) — pre-B3 A/B run + boot-hang arms on the A35

Old sideload APKs were found in `/private/tmp` (`3.1.2-966-s15.apk` → versionCode 952, May 14–15 vintage = spreadsheet user 4's "3.1.3 – May 15"; `3.1.7-1250-s27.apk` = the tester's exact May-30 vintage, pre-B3), enabling the A/B without rebuilds.

**Freeze A/B — 1250 does NOT repro either (B3 attribution WEAKENED).** Fresh install of 1250 on the A35: onboarding responsive, Shuffle → `PLAYING` in 1.3s, navigation responsive mid-playback, mini-player mounted, pause fired in **~190ms** when its icon was hit dead-center (an initial miss was a ~30px touch-target difference vs 1303, not a bug), zero Choreographer skips. So the freeze is NOT broadly reproducible on the tester's own build vintage on healthy same-OEM-family hardware. Combined with the tester reporting the freeze persists on current builds: the freeze is most likely **device/environment-specific to his A55**, not a build regression B3 fixed. The earlier "B3 best-fit" attribution is downgraded accordingly.

**Boot-hang arms — May-15 build does NOT repro on Android 14.** versionCode 952 fresh install: online cold-start past splash in ~6s; **offline** fresh first-launch ALSO reached onboarding in ~6s. The "stuck on logo 10+ minutes" class does not reproduce on the A35 (Android 14 / One UI 6.1). All spreadsheet boot-hang reports with named hardware are **One UI 7 / Android 15–16 devices (S25 Ultra, S23+, A16)** — a fleet we don't own. Samsung Remote Test Lab (free remote S25/S24 access) is the cheapest path to a real repro attempt.

**Field telemetry (Sentry, 14d):** `slow-cold-start` QARIAHV2-G = 16 events / 12 users — OnePlus 8 Pro (Android 11) still firing on **1301**, Redmi 220733SI (Android 12), + our own A35 test builds. Breadcrumbs show init *progressing* (Verse Annotations 1.8s → DigitalKhatt → MushafPreload) — slow-but-completing, i.e. the deferred-DB-imports cold-start lever (Sprint 31 carryover), not a hang. `boot-not-completed` = 1 user/14d. **The tester's SM-A556E has zero Sentry events ever → he has not run the 1305 diagnostic build; that remains the only instrument for his persistent freeze.**

**Store-side note:** spreadsheet user 10 ("no install or beta option in Play Store") is consistent with the halted-prod state (production = halted 1251 + ancient v1 3.0.1) — promoting a soaked 1301 to production is the fix for that entire acquisition path.
