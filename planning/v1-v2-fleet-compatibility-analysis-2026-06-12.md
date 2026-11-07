# v1 vs v2 fleet — device / Android-version / RAM analysis (2026-06-12)

**Why:** before committing Sprint 34's "old-device & Android-version compatibility" scope, size the *real* fleet — the user's concern is "Qariah v1 was available to more devices than v2 will be." Two questions: (1) which devices/Android versions are actively on v1, and do we anticipate compatibility issues? (2) what's the RAM profile of the active fleet? Decided up front so we don't build levers for a cohort that isn't there.

## TL;DR

- **v2's compatibility floor is `minSdkVersion 24` (Android 7.0)** — Expo SDK 55 default, no `expo-build-properties` override. compileSdk/targetSdk **36 (Android 16)**.
- **No active user is anywhere near that floor.** The un-suppressed PostHog fleet's *lowest* OS is **Android 10** (1 user). The minSdk-24 exclusion bites **zero** measurable active users.
- The fleet is **bimodal: ~40 % Android 11, ~33 % Android 14**, ~54 % on Android 10–12 total, ~11 % on Android 15/16 (growing).
- **OEM-heavy: OnePlus + Samsung + Xiaomi ≈ 87 %** — exactly the aggressive-battery / OEM-boot brands behind our bg-audio-kill (#9, fixed) and One UI 7 boot-hang (#140) issues.
- **RAM floor ≈ 3 GB; no measurable ≤2 GB cohort** → **defer the low-RAM adaptive mode** (S34.2). Confirmed by Play `deviceRamBucket` + inferred from the device makeup.
  > **Superseded 2026-10-26.** Sentry's `ram_tier` tag shows 95 Android users below 3 GB in 30 days (about 13% of tagged users), and Play has 5 ANRs from the 2 GB Galaxy A10s on vc2027. The Play privacy floor hid the cohort. See `planning/samsung-a10s-device-plan.md`.
- **The addressable compat surface is NOT backward (minSdk) — it's (a) the Android-11 + OEM mid-fleet and (b) forward-compat (16 KB / Android 15-16).** Cold-start defer (S34.1) targets the single largest cohort (Android 11). 16 KB audit (S34.3) covers the forward edge.

## Method + the key caveat

v1 and v2 **share the Play package `com.qariah.app`** — v1 is legacy `versionCode 35`, v2 is `1255+`. So a single source (the shared listing's telemetry) covers both, split by versionCode.

Two lenses, because each has a blind spot:

1. **Play Developer Reporting API** (`crashRateMetricSet`, `distinctUsers`, read-only SA). Can dimension by `versionCode × apiLevel × deviceRamBucket × deviceBrand`. **Caveat: a per-day-per-slice privacy floor (~50 users/day) suppresses everything below it.** Our whole fleet is ~200 DAU, so almost every slice is suppressed — it only ever surfaced Android 14/15/16, which badly *under*-represents the older band. **Do not trust vitals slice composition for a fleet this small.** It *can* read RAM buckets, which PostHog can't.
2. **PostHog HogQL** (our own analytics, **no privacy floor**, 28-day distinct persons). v2-only (v1 didn't report here). The authoritative OS/manufacturer distribution. No RAM property.

## Data

### PostHog — v2 fleet, last 28 d (un-suppressed)

Android distinct persons by `$os_version`:

| Android | api | users | share |
|---|---|---|---|
| 11 | 30 | 79 | 40 % |
| 14 | 34 | 65 | 33 % |
| 12 | 31 | 26 | 13 % |
| 16 | 36 | 16 | 8 % |
| 15 | 35 | 6 | 3 % |
| 13 | 33 | 3 | 1.5 % |
| 10 | 29 | 1 | 0.5 % |

Total ≈ **196 Android** + **56 iOS** distinct (28 d). Manufacturer: **OnePlus 79, Samsung 72, Google 27, Xiaomi 16**, HUAWEI 1, motorola 1. `app_version × os` confirms the Android-11 cohort is on current v2 (3.1.6/3.1.7/3.1.8) — actively updating, not stuck.

### Play vitals — same package, 28 d (privacy-suppressed; RAM lens)

- `versionCode`: **vc35 (v1) ≈ 194 mean-daily-distinct** (single legacy build, still a large base); v2 fragmented across many vc's → mostly suppressed.
- `deviceRamBucket` (the only RAM source): surfaced buckets **3072 / 5120 / 6144 / 10240 MB** — i.e. **3 GB and up; nothing ≤ 2 GB clears the floor.**
- `apiLevel`: only 34/35/36 clear the daily floor (artifact of the floor, not the real distribution — cf. PostHog).
- `deviceBrand`: Samsung dominant, some Redmi/Xiaomi. `countryCode`: Nigeria visible.

## What this means for scope

| Lever | Verdict | Evidence |
|---|---|---|
| **S34.2 low-RAM adaptive mode** | **DEFER** | No measurable ≤2 GB cohort (RAM floor 3 GB); fleet is OnePlus/Samsung/Google/Xiaomi mid-to-flagship. Matches the owner's instinct. |
| **Backward-compat / lower minSdk** | **NON-ISSUE, not buildable** | Lowest active user is Android 10 (api 29) — minSdk-24 excludes nobody live. And Expo 55 / RN can't go below minSdk 24 without a framework downgrade. Document + accept; no lever. |
| **S34.1 defer DB imports (cold-start)** | **KEEP — highest value** | Targets the single largest cohort (Android 11, 40 %); the `slow-cold-start` Sentry signal is on Android 11 (OnePlus 8 Pro) + Android 12 (Redmi). |
| **S34.3 16 KB / Android 15+ readiness** | **KEEP — cheap, forward edge** | ~11 % already on Android 15/16 and growing; static `llvm-readelf` audit, no device needed. Rules 16 KB in/out as a #140 cause. |
| **#140 One UI 7 boot-hang (S34.6)** | **KEEP** | OEM brands = 87 % of fleet; A35 now on One UI 7 lets us repro in-house. |
| **S34.0 upstream / S34.4 archive / S34.5 PR re-check** | **KEEP** | unchanged. |

**Net reframe:** the sprint is not "old/low-RAM device" work — it's **"the Android-11 + OEM mid-fleet, plus forward 15/16 readiness."** Same story IDs minus S34.2, but with the targeting justified by data instead of assumed.

## Residual unknown (and why it doesn't block)

The exact count of *historical* v1 users on Android < 7 (devices v2 structurally can't serve on Expo 55) is invisible here — they can't run v2, don't appear in PostHog, and are suppressed in vitals. The authoritative source is **Play Console → Reach & devices → Device catalog** ("N devices excluded" + reason) and **Statistics → active devices by Android version filtered to the v1 app version** (or the Download-reports GCS bucket CSVs). But since (a) no *live* user is below Android 10 and (b) the floor isn't lowerable on Expo 55, this number is for **communication/awareness only, not a buildable lever** — not worth blocking the sprint on. Grab it from the Console if we want the exact "v1 reach − v2 reach" delta for a stakeholder.

## Cold-start lever (S34.1) — field-evidence analysis → DEFERRED as scoped

The owner challenged whether the planned "defer bundled DB-import services" cold-start lever is worth building. Clinical evidence said **no, as scoped** — replaced with a report-only timing probe.

**Mechanism (code):** `app/_layout.tsx prepare()` blocks the splash serially: `expoAudioService` → `getAllReciters()` (catalog) → `appInitializer.initialize()` → `restoreSession()`. `AppInitializer` runs 2 **critical-serial** services (Database, Playlist) then a **parallel non-critical batch** of ~13 services (incl. ~8 SQLite-DB opens: tafaseer/translations/wbw/QUL×3/timestamps/verse-annotations/uploads/playlists, + Arabic-font `loadAsync` + store hydration). The splash waits for the whole batch (`setAppIsReady` is after `await appInitializer.initialize()`).

**The named cost is first-install-only.** `tafseerDbService.importBundledIbnKathir()` (the ~1.4s service Sprint 30 named as the next bottleneck) short-circuits on `isDownloaded('169')` — "runs once on first launch, subsequent calls are no-ops." The tafaseer.db persists across app **updates**, so it only does work on a genuine fresh install.

**Field truth (Sentry, the 8s `slow-cold-start` watchdog):**
- **95 % of events stall at `boot_step=catalog-ready`** → the watchdog fired *inside* `appInitializer.initialize()` (catalog-ready marked, app-initializer-ready not). 20 events / ~16 users, last seen 2026-06-12.
- Devices: **OnePlus 8 Pro (A11) majority**, Redmi `220733SI` (A12), SM-A356U1 / A35 (A14) — the OEM mid-fleet.
- Releases spread across builds **1277–1301** → returning/update users, **not** fresh installs.
- The 10s batch timeout (`app-init-service-timeout`) fired twice, both `init_service=non-critical-batch` (OnePlus 8 Pro, build 1300) — the *whole batch* >10s, not one named service.

**Verdict:**
- **AGAINST S34.1 as scoped:** the expensive deferred cost (Tafseer import) is a **no-op** on the update launches that generate the field hangs → ~0 benefit for the hurting cohort. Parallel-batch trap (Sprint 30 rule #2) caps even the fresh-install win at `batch-max − next-slowest`. Would self-kill at <0.3s on the test-plan gate.
- **FOR cold-start work generally:** the hangs are real, live, and localized to the appInitializer batch on the dominant OEM cohort.
- **The real lever** is lazy-opening the **off-Listen-path** feature DBs (Tafseer/Translation/WBW/QUL — none needed until those surfaces open), which attacks the measured parallel-open contention and helps recurring starts. But it's **unmeasured per-service** (the batch timeout doesn't decompose) and the pathology is OEM-throttle-specific (won't fully repro on Pixel 3) → building blind is the same trap one layer down.

**Decision (owner, 2026-06-12): defer the DB-import defer; add a report-only per-service init-timing probe** so the next build's field data decomposes the `non-critical-batch` into named services — a future sprint then builds the right, measured lever. Mirrors the #53/#107 observability-first pattern. → revised **S34.1**.

## #140 One UI 7 / Android 15 boot-hang — repro attempt (S34.6)

The A35 (SM-A356U1) auto-updated to **One UI 7.0 / Android 15** (`ro.build.version.oneui=70000`, fingerprint `…:15/…A356U1UEU5BYE4`), giving us in-house hardware on #140's OS class for the first time. Result with the 1303 release build:

- **9 cold starts (5 online + 4 offline/airplane), all healthy: `am start -W` TotalTime 2.7–3.7 s. No boot-hang.**
- **Android-15 regression pass: clean** — no FATAL/ANR/SIGSEGV/SIGABRT, RN `Running "main"`, `topResumedActivity=com.qariah.app/.MainActivity` (foreground, no crash-to-launcher), no dropped-frame storms.

**#140 does NOT reproduce on the A35.** Combined with S34.3 (16 KB PASS), this **rules out a generic One-UI-7 / Android-15 / 16 KB boot-hang** — if it were OS-level, the A35 would hit it. #140 is therefore **S-class-Samsung-hardware-specific** (the reported devices are S25/S23-class with different SoC/storage than the mid-range A35's Exynos 1380) **or state-specific** (battery-restricted bucket / churned data). → **Owner-owed: Samsung RTL session on the actual reported hardware** (already flagged in the plan; we don't own those devices). Not a buildable in-house fix this sprint.

## Tooling

- `/tmp/qariah-fleet-probe.mjs` — Play Reporting probe (freshness-capped; versionCode/apiLevel/RAM/brand/country cuts). Promote to `scripts/` if we want this repeatable.
- `/tmp/qariah-posthog-os.mjs` — PostHog HogQL OS/manufacturer/app_version distribution.
- `/tmp/qariah-sentry-coldstart.mjs` + `/tmp/qariah-sentry-svctimeout.mjs` — Sentry boot_step / init_service / device breakdown for the cold-start hangs.
