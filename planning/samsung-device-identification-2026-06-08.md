# Samsung device identification — UK beta tester (reciter-profile skeleton hang)

**Date:** 2026-06-08
**Purpose:** Identify the EXACT Samsung phone a specific UK beta tester is using, so the owner can buy the same model for troubleshooting.
**Verdict (one line):** **Samsung Galaxy A55 5G — model `SM-A556E`**, Android 14 / One UI 6.1. Confidence **~97%**. Buy this.

---

## 1. Buy recommendation

### PRIMARY — buy this: Samsung Galaxy A55 5G, `SM-A556E` — confidence 97%

| Field | Value |
|---|---|
| Marketing name | **Samsung Galaxy A55 5G** |
| Model number | **SM-A556E** (the `E` = international / EMEA dual-SIM variant; the UK retail variant) |
| Display | 6.6" 1080×2340 (FHD+), 120 Hz, Super AMOLED — matches the ~1080×2340 native res, NOT an S-Ultra |
| SoC | Exynos 1480, 8 GB RAM (mid-range — relevant to the cold-start-race nature of the bug) |
| OS as seen | **Android 14 / One UI 6.1** (the device is eligible up to Android 16 / One UI 8; he was still on 14 in the evidence) |
| UK availability | Sold widely in the UK (Samsung UK, Vodafone, Argos, Amazon UK, EE, carriers). ~£300–£400 new, cheaper used/refurb. Vodafone-locked unit consistent with the "Vodafone" app on his home screen. |

**Evidence chain (decisive):**

1. **About-phone screenshot (`WhatsApp Image 2026-05-28 at 13.34.47.jpeg` → "Software information"):** every string points at `SM-A556E`:
   - One UI version **6.1**, Android version **14**
   - Baseband `A556EXXS7AYD1`
   - Build number `UP1A.231005.007.A556EXXS7AYD1`
   - SE-for-Android `SEPF_SM-A556E_14_0001`
   - Service-provider `SAOMC_SM-A556E_OWO_TPA_14_0016`
   - (Note: the 2nd attached screenshot in that file slot is actually a **Google Play** page, not the About page — see §4. The About-phone "Software information" frame is the one carrying the model strings, and it is unambiguous.)
2. **PostHog analytics:** `SM-A556E` is the **only Samsung model that appears in Liverpool** (his city) — 9 person_ids (= one physical phone across reinstalls/data-clears per the device-ID-inflation caveat), 330 events, all `GB`. No other Samsung model has a Liverpool fingerprint.
3. **One UI / nav-bar match:** all 112 video frames show the One UI "III" recents soft key, One UI "App info" / "Storage" / "Software information" layouts, and One UI status-bar styling — all consistent with One UI 6.1 on an A-series device.
4. **Screen aspect:** WhatsApp-downscaled frames are 390×850 (≈1080×2340 native), ruling out a 1440×3120 S-Ultra; consistent with the A55's FHD+ panel.

### ALTERNATE 1 — Samsung Galaxy A23 5G, `SM-A235F` — confidence 2% (only if you doubt the About screenshot)
- `SM-A235F` is the single **highest-volume Samsung in our analytics** (1,152 events / 12 users) and **dominates the boot-hang signature** (138 opens, low playback). It is the model most over-represented in the hang class **across the whole user base** — but the per-device geo + the About-phone screenshot both pin THIS user to the A55, not the A23. Buy the A23 only as a cheap second test device for the broader Samsung-A-series cohort, not as "his" phone.

### ALTERNATE 2 — Samsung Galaxy A52, `SM-A525F` — confidence <1%
- Appears in the Sentry `QARIAHV2-C` Android-lifecycle crash cohort (×2) alongside the A23. Not this user. Listed only because it's a known Samsung crash-cohort device.

> **Why the A55 over the analytics-dominant A23:** the task says "prefer a model that (a) matches this user's screen/One UI and (b) is over-represented in the boot-hang analytics." (a) is decisive and points hard at the A55 (his own About screen). (b) points at the A23 cohort-wide, but the A55 *also* shows the hang signature for THIS user's own sessions (build 1250: opens with 0 plays in the 5/30 reinstall loop). The About-phone screenshot is ground truth and overrides cohort frequency. **Buy the A55 (SM-A556E).** If budget allows a second unit for the broader cohort, add the A23 (SM-A235F).

---

## 2. His build — exact version + before/after-1261 verdict

| When | Build (from analytics) | Marketing ver | Source |
|---|---|---|---|
| 2026-05-19 | **1250** earlier → actually **952** | 3.1.2 | PostHog A556E |
| 2026-05-21 → 05-23 (incl. the **5/22 WORKING** video) | **976** | **3.1.5** | PostHog A556E |
| 2026-05-29 → **05-30 (the HANG videos)** | **1250** | **3.1.7** | PostHog A556E + Storage screen ("3.1.7") + APK filename `qariah-3.1.7-1253-e27.apk` in the 5/30 Google-Drive download view |
| 2026-06-08 (TODAY) | **1279** | **3.1.8** | PostHog A556E |

- **The hang he reported (5/30) was on build `3.1.7 (1250)`** (the download artifact was named `…-1253-…`; the running/embedded versionCode reported to PostHog was 1250 — the reinstall sequence in the event timeline confirms 1250).
- **VERDICT: BEFORE the fix.** The reciter-profile single-tab skeleton-hang fix shipped in **public beta build `1261`** (commit `cae7bb0`, PR #48, 2026-06-04). Builds **952 / 976 / 1250 are all before 1261** → all carried the bug. The 5/22 "working" session was build 976 (3.1.5) — the bug is a **race** (single-tab pager's native `onContentSizeChange` sometimes fires, sometimes not), so the same screen rendered on 5/22 and hung on 5/30. That intermittency is the bug's signature, not a different code path.
- **GOOD NEWS:** as of **today (2026-06-08 09:31)** this device is on **`3.1.8 (1279)` — AFTER 1261** → he now has the fix. Early today's session already shows a `playback_started` + `meaningful_listen` (functional). Worth a direct "please confirm reciter profiles now load" message before buying hardware.

---

## 3. Analytics device table

### PostHog — all Samsung models, last 45 days
| Model (SM-) | Marketing name | One UI / Android | Events | Users* | Boot-hang signature (opens / plays / meaningful) |
|---|---|---|---|---|---|
| **A556E** | **Galaxy A55 5G** (THIS USER) | 6.1 / **14** | 425 | 12* | 61 / 17 / 13 — hang loop on build 1250 (5/30) |
| A235F | Galaxy A23 5G | / 14 | 1152 | 12* | **138 / 20 / 15** — strongest cohort-wide hang signature |
| A256E | Galaxy A25 5G | / 16 | 920 | 1 | 68 / 56 / 54 — healthy |
| S948B | Galaxy S24 Ultra | / 16 | 278 | 1 | healthy |
| G990U | Galaxy S21 FE | / 16 | 237 | 1 | 41 / 18 / 10 |
| F741U | Galaxy Z Flip6 | / 16 | 219 | 1 | mixed |
| A366B | Galaxy A36 5G | / 16 | 169 | 1 | 22 / 8 / 5 |
| A175F | Galaxy A17 | / 15–16 | 182 | 1 | healthy |
| N981U | Galaxy Note20 5G | / 13 | 131 | 1 | low |
| S721B | Galaxy S24 FE | / 16 | 117 | 1 | mixed |
| A525F | Galaxy A52 | / 14 | 100 | 1 | mixed |
| S938B | Galaxy S25 Ultra | / 16 | 98 | 1 | 20 / 4 / 3 |
| G973F | Galaxy S10 | / 12 | 94 | 1 | low |
| A165F | Galaxy A16 | / 16 | 72 | 1 | **14 / 0 / 0** — hang signature |
| S731B | Galaxy S24 FE | / 16 | 61 | 1 | **10 / 0 / 0** — hang signature |
| A515F | Galaxy A51 | / 13 | 20 | 1 | low |
| A217F | Galaxy A21s | / 12 | 5 | 1 | 1 / 0 / 0 |

\* "Users" = distinct device/person IDs and is **inflated by reinstalls + data-clears** (hard-rule #13). The A556E's "12" and the A235F's "12" are each really ~1 physical phone churned across reinstalls. The A556E's 9 Liverpool person_ids are the SAME A55 across his 3+ uninstall/reinstall cycles on 5/30.

### Sentry — device tag breakdown on the Samsung-relevant production issues
| Issue | Title (class) | Samsung devices (model_id → events) | OS | Releases |
|---|---|---|---|---|
| **QARIAHV2-C** | `ExpoScreenOrientation.lockAsync … current activity no longer available` (Android Activity-lifecycle, the known Samsung native class) | **SM-A235F ×4, SM-A525F ×2, SM-G973F ×1** (+ Pixel 3 ×4) | Android 14 + 12 | 3.1.8 1252–1282 |
| QARIAHV2-7 | high-volume anon JS error (32 users, cross-platform) | SM-A366B ×7, SM-A256E ×6, SM-F741U ×5, SM-S938B ×2 (+ many iOS/Pixel) | mixed | 3.1.7 1245–1250, 3.1.8 1252–1271 |
| QARIAHV2-H | anon (5 users) | SM-F741U ×4 (+ Xiaomi 220733SI, iPhone) | Android 12/16, iOS | 3.1.8 1277–1292 |
| QARIAHV2-F | ANR | Redmi Note 9 Pro only | Android 12 | — |
| QARIAHV2-3 | `Couldn't create typeface for DigitalKhattV2` | iPhone17,1 only (not Samsung) | iOS 18.2 | 3.1.0 830 |

**Key Sentry insight:** the A55 (`SM-A556E`) does **NOT** appear in any Sentry crash issue. That is fully consistent with the root cause — the reciter-profile skeleton hang is a **silent JS gate** (`neighborsReady` never lifts), not a thrown error. It produces **zero Sentry events** and is only visible in PostHog as "opens without playback." This is why his problem is invisible in crash reporting and why the PostHog opens-vs-playback signature was the right lens.

---

## 4. Note on the second attached screenshot (Google Play page)

The file `WhatsApp Image 2026-05-22 at 22.07.30.jpeg` is actually the **About → Software information** screen (the model-bearing one). The `2026-05-28` file is a **Google Play** app page. The Play page's "Available on more devices" list shows **SM-G965F (Galaxy S9+, "Installed")** and **SM-M315F (Galaxy M31, "Phone")** — these are OTHER Samsung devices on the same Google account, NOT the device he's testing Qariah on. Do not be misled: the device that produced the bug videos + the About screen + the Liverpool analytics is the **A55 (SM-A556E)**. (He plausibly owns 3 Samsungs: A55 (primary, the bug device), S9+, M31.)

---

## 5. Repro recommendation for the owner

1. **First, message the tester** — he upgraded to `3.1.8 (1279)` (post-fix) *today*. Ask him to open a single-rewayat reciter (e.g. **Zaynab Talha** — the exact reciter in his videos, Hafs · Murattal, one tab) and confirm the surah list now renders. This may resolve it with zero hardware spend.
2. **If buying:** **Samsung Galaxy A55 5G, SM-A556E**, Android 14 / One UI 6.1 (or update to whatever he's on). UK retail or refurb. To force-reproduce the single-tab pager race on a mid-range Exynos device, throttle cold-start (background the app on first paint) and open a single-rewayat reciter on a build < 1261.
3. The fix is already shipped (1261+); the device is mostly useful for *regression-proofing* the single-tab pager path on real One-UI hardware, which our boot-gate (Pixel 3) cannot exercise identically (UIScrollView/native ScrollView callback timing differs by OEM).

---

## Appendix — raw confirmations
- A556E build history (PostHog): 952 (3.1.2, 5/19) → 976 (3.1.5, 5/21–23, **working video**) → 1250 (3.1.7, 5/29–30, **hang videos**) → 1279 (3.1.8, **today, post-fix**).
- 5/30 hang session event timeline (person c6773028, build 1250): 3× `Application Installed` between 17:06–17:13, each followed by `app_opened` → `reciter_selected` with **NO `playback_started`/`mushaf_page_opened`** until the 4th reinstall at 17:13:36 finally yielded `playback_started` @ 17:14:06. Exact match to the uninstall→reinstall→skeleton-hang video sequence.
- Fix commit `cae7bb0` (PR #48): restores the single-tab `useEffect` that dismisses the `neighborsReady` gate when `tabs.length <= 1` on Android. Shipped in public beta **1261**.
