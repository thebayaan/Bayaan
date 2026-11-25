# Qariah v2 — Regression Test Plan (3-stage)

The **device + feature-coverage** companion to [`verification-tiers.md`](./verification-tiers.md). The tier doc is the *automated-gate* axis (tsc / Jest / lint / `/code-review`) that runs **pre-merge**. This is the *device-validation* axis that runs **per build / per publish**, structured as three stages. It also holds the [case catalog](#case-catalog): every device test case, with the stage where it runs.

```
   Tier 0/1 gates  (tsc · Jest · lint · /code-review)     pre-merge, unchanged
        │
   build RELEASE (signed APK + IPA)                       compile = the build gate, preserved
        │
   ▼ STAGE 1 — BOOT GATE        every publish   agent cases on BOTH platforms: LOCAL attached device preferred →
                                                else BrowserStack (= hard-rule #5); owner cases run on the published beta
   ▼ STAGE 2 — FULL REGRESSION  by change      the cases of the areas that the changed paths map to;
                                + risk trigger  a risk trigger adds whole areas; every P0/P1 case on a production
                                + RC build      candidate (local first, BrowserStack for breadth)
   ▼ STAGE 3 — INTERNAL BETA    every publish   real humans on real OEM devices + diagnostics telemetry
       Qariah Beta (TestFlight) + Play Internal   (freeze / leak / stall) + soak; its exit criteria gate production
   ▼ promote → public beta / prod                 owner decision — see "Production promotion gate"
```

**Design principle:** BrowserStack does **breadth** (does it work across the OEM/OS fleet you can't own — the Samsung One UI / Xiaomi MIUI bug class). Internal beta does **depth** (audio, background survival, perf, the things a cloud session structurally can't do) **+ observability** (we *instrument* for perf/freeze/leaks rather than gate on a brittle reproduction). This matches how Qariah has *always* found real bugs: testers + Sentry/PostHog/Play-vitals.

> **Note on hard-rule #5.** The boot-gate ("launches past splash, both platforms") runs on a **local attached device/emulator when one is available** (preferred — fast, free) and falls back to **BrowserStack** when none is attached. Either satisfies the gate; both platforms are mandatory either way. Device-specific launch failures across the Samsung/Xiaomi fleet are caught by the **Stage 2** BrowserStack regression, not here. This updates hard-rule #5 from "local both platforms" to "local-first, BrowserStack-fallback" — a **clarification, not a lapse**. The local [`qariah-boot-gate-verify`](../../.claude/skills/qariah-boot-gate-verify/SKILL.md) skill is the local runner; its cold-pressure section is being trimmed (disproven — see [Instrumentation](#instrumentation--observability--the-114--perf-answer)).

---

## Stage 1 — Boot gate (local-first · BrowserStack fallback)

| | |
|---|---|
| **Runs** | every build that goes to a beta or to production — inside verification Tier 2, at every beta publish, whatever the change |
| **Where** | **local attached device/emulator preferred** (fast, free — the Pixel 3 via `qariah-boot-gate-verify` / `android-device-smoke.sh` + a local `maestro test`); **BrowserStack** smoke set as fallback when no device is attached |
| **Devices (BS fallback)** | 3 Android (clean Pixel · Samsung One UI · Xiaomi MIUI) + 2 iOS (current iPhone Pro · iPhone SE) |
| **Cases** | the `Stage 1` cases of the [case catalog](#case-catalog) (QP-00 to QP-12). The `flows/smoke/` Maestro suite automates QP-01, QP-03, QP-04 and QP-09 — launch past splash · all 5 tabs render · browse → single-rewaya reciter → **surah rows render (not skeleton)** · open Mushaf (real glyphs) · no crash. The agent runs QP-05 and QP-08 with the flows of their catalog rows, and then reads the device (`dumpsys`). |
| **Who** | The agent runs the agent cases on both platforms before the beta upload. The owner runs the owner part on the published beta, on test phones. |
| **Pass** | both platforms launch past splash, no crash marker, all smoke flows green, every Stage 1 agent case passes. Owner: every Stage 1 owner case passes. |
| **#114** | verified *functionally* (warm) — the cold-pressure repro is **gone**; the field watchdog catches a real-world hang (see [Instrumentation](#instrumentation--observability--the-114--perf-answer)). Fleet breadth for device-specific launch failures is Stage 2, not here |

This is the hard-rule #5 gate, now matrix-wide. If Stage 1 fails on any device the build does not advance — same stop-condition the boot-gate skill always had.

The agent cases gate the beta upload. The owner cases do not block the beta, because the owner runs them on the beta. They gate a production promotion.

---

## Stage 2 — Full regression (on the attached devices)

**BrowserStack is out of the pipeline (owner, 2026-11-01).** Its App Automate has no minutes since 2026-09-07, and its fleet has no Galaxy A-series and no low-end phone. Breadth now comes from the Samsung Galaxy A10s and the Pixel 3. The harness in `scripts/browserstack/` stays in the repository, and nothing calls it.

| | |
|---|---|
| **Runs** | at every publish, for the areas that the changed paths map to ([choose the cases](#choose-the-cases-for-a-change)). A risk trigger ([`verification-tiers.md`](./verification-tiers.md) → "When to run the full regression (Stage 2)") adds whole areas: that is the full regression. A production candidate runs every Stage 2 case with P0 or P1 ([Production promotion gate](#production-promotion-gate)). Policy mode runs it too (`auto-sprint-policy.json` → `verify.stage2`). |
| **Where** | the Pixel 3, the Galaxy A10s and the test iPhone. The emulator `qariah_pixel_7` and the iOS simulators for what needs no physical device. Owner cases on physical test phones ([device inventory](#device-inventory-and-limits)). |
| **Cases** | the `Stage 2` cases of the [case catalog](#case-catalog). The `flows/regression/*` Maestro suites automate the cases that name a flow in the Maestro column. |
| **Pass** | Every P0 case passes. An agent P0 FAIL stops the beta upload (a Tier-2 hard stop). An agent P0 case whose device is absent is `NOT RUN — no device`: report it in GATE 2 (in policy mode, it holds the PR). A P1 or P2 FAIL gets a TECH_DEBT row. On a production candidate, each P1 fail needs a written owner decision. No crash. |

---

## Stage 3 — Internal beta (depth + observability)

The physical-depth layer + the perf/leak observability net + the soak. **Channels:** Qariah Beta on TestFlight (`com.qariah.app.beta`) + Play **Internal Testing** (`com.qariah.app`, internal track). Never public-beta/prod from this stage.

### 3a — Tester checklist (the depth rows BrowserStack can't do)

The tester checklist is the set of `owner` cases in the [case catalog](#case-catalog):

- For a beta: the Stage 1 path (QP-00 to QP-12), plus the owner cases of the sprint's mapped and triggered areas (`qariah-post-sprint` Step 6.6 lists them).
- For a production candidate: every owner case with P0 or P1 in Stage 1 and Stage 2, the deferred "Run on the RC" cases, and the Stage 3 cases.

Run them on real OEM hardware ([device inventory](#device-inventory-and-limits)). Each tester records **device + OS version**. A cloud session structurally can't do them (sessions are short-lived & wiped per run; audio output is limited to select devices/browsers; no dev-settings; no OEM battery manager; no cross-app; real-account auth risk). The checklist themes and their cases:

- **Audio** — PLY-01, PLY-12 (onset, gapless)
- **Background** — BGA-01; **OEM battery-kill survival + prompt** (Samsung "Sleeping apps" / MIUI) — EDG-13, the *signature* bug class
- **Media controls** — BGA-02, BGA-04, BGA-05, BGA-06
- **Follow-along** — PLY-08, MSH-08; sleep timer — PLY-02
- **Downloads/offline** — DLD-01
- **User-state** — AUTH-04, AUTH-06, AUTH-10, AUTH-11; persists across update — UPG-01, UPG-02
- **iOS sign-in persistence (#207)** — AUTH-01, AUTH-02
- **Perf feel** — PERF-03, PERF-05, STB-03 on a release build (hard-rule #15)
- **Widgets and Live Activity** (Sprint 46) — WID-02 to WID-09 on a physical phone; the lock-screen views of WID-06
- **Arabic on a device** (Sprint 47) — I18N-07 on a physical phone with the device language set to Arabic; the I18N agent cases once on a physical iPhone and on the Pixel
- **Local notifications** (Sprint 48) — the iOS parts of NTF-01, NTF-02, NTF-04 and NTF-06, and NTF-08, on a physical iPhone; the two-night run of NTF-10 on a TestFlight beta

### 3b — Observability (the instrument-don't-gate answer)

The beta build runs with **diagnostics enabled** (dial `diagnostics_mode` rollout **up** for the beta cohort — TECH_DEBT #152 is exactly this lever) so the probes Qariah already ships report to Sentry/PostHog:

| Signal | Existing instrument | Catches |
|---|---|---|
| main-thread freeze | `modules/qariah-anr-watchdog` → RATE: PostHog `cold_start_began` properties `prev_process_watchdog_ran` / `prev_process_build` / `prev_process_main_thread_stalls`; EVIDENCE: the `main_thread_stalls` context + `diag.main-thread-stall` breadcrumb on other Sentry events (tag `main_thread_stall_seen:true`). Builds before #217 send a `main-thread-stall` event instead | freeze-after-playback / Redmi class |
| memory / **leak** | `services/diagnostics/memoryWatch.ts` + `modules/qariah-memory` | OOM + leaks (watch for **monotonic memory growth / repeated trims** across a session) |
| skeleton never renders | `hooks/useContentReadyWatchdog.ts` → `screen-content-stalled` | **the #114 class** — wire it to the reciter profile + Listen tab (TECH_DEBT #154) so a non-rendering surah list self-reports from the field |
| boot completion | `bootSentinel.ts` (`markBootStep`) | boot hangs (furthest-milestone) |
| crash-free | Sentry + `scripts/release-health.mjs` | the promote gate |
| render perf / vitals | Play vitals + `scripts/play-vitals.mjs` | ANR-rate / frame regressions in the field |

### 3c — Exit criteria (promote to public-beta/prod only if ALL hold)

These are the go/no-go criteria for a production promotion. They merge the earlier Stage 3 list with the exit criteria of the 3.2.2 release test plan (after its adversarial review). A release test plan adds only the criteria that are specific to its release.

1. The candidate is a `qariah-main` build with QF production and the bundle id `com.qariah.app`. Its build log says `QF env: production`. Its build number is above the Play versionCode floor.
2. The verification Tier 2 release boot gate passes on the candidate on both platforms (hard-rule #5). The Android smoke suite and the iOS 18 smoke suite pass in full.
3. Every Stage 1 case passes on the candidate, on one iPhone and one Android test phone.
4. Every Stage 2 P0 case passes on both platforms. Each P1 fail has a written owner decision.
5. UPG-01 to UPG-05 pass on the candidate with real production data on both platforms. Any data loss is a no-go.
6. Soak and crash-free rates, in two parts:
   - Internal beta: a soak of 3 days or more with no new fatal issue (STB-01). An internal beta cannot give 50 organic sessions. So the crash-free rates do not gate here.
   - Production ramp: check the first Play step and the first days of the iOS phased release. Crash-free sessions must be 99.5% or more, and crash-free users 99.0% or more, from 50 or more organic sessions (`node scripts/release-health.mjs --release=<version>+<build>`). Do not go to the next step before this is true.
7. No new fatal Sentry issue (crash or ANR) first seen in the beta or the candidate on a real device, unless it has a known cause.
8. No rise against production, per 1,000 sessions, in these Sentry messages:
   - `slow-cold-start`, `splash-hide-timeout` and `reciter-profile-surahs-stalled`: `scripts/sentry-triage.mjs` reads them.
   - `screen-content-stalled`, `mushaf-settings-hydration-timeout`, `persist-read-failed` and `persist-write-suppressed`: no script reads them. In Sentry Issues, search `message:"<name>" release:com.qariah.app@<version>+<build>` for each name. Divide the event count by the release's session count from Release Health. Do the same for the production release.
9. **No leak signal** — no monotonic memory climb / OOM cluster from the memory probe.
10. No rise in the main-thread stall RATE vs the prior build: Android `cold_start_began` with `prev_process_main_thread_stalls` > 0 ÷ Android `cold_start_began` with `prev_process_watchdog_ran`, grouped by `prev_process_build` (not by the event's own build: after an update, the first cold start reports the old build's process) (or `main-thread-stall` events on builds before #217). The first build with #217 has no baseline, because the build before it sent events and no record. Do not use the count of Sentry events tagged `main_thread_stall_seen:true` as a rate: the tag stays on for the whole process, so it counts other events, and zero tagged events does not mean zero stalls
11. Play vitals at each staged-rollout step: the user-perceived ANR rate stays below 0.47%, and the crash rate below 1.09%, for the candidate versionCode. Neither is above the current production versionCode in the same window. Otherwise, stop the ramp.
12. PERF-01 to PERF-05, PERF-07 and the ROT-01 time bar pass on the Pixel 3 and on one iPhone.
13. For an App Store (production) submission only: `node scripts/asc-phased-release.mjs status --require` exits 0 for the new iOS version, because it has a phased release (TECH_DEBT #188). Run it before the version goes to App Store review. It exits 1 when the version has none, and 2 when the check could not run (a read error, a missing key); neither is a pass. A TestFlight public beta has no App Store version to submit, so this criterion does not apply to it. For a public beta, skip the check, or run it with `--allow-no-phased-release`: it then passes with a WARNING when no version is waiting. The same flag also passes a waiting version that has no phased release, on purpose, as a 100% release.
14. When the minimum OS changed: the owner recorded a decision on DEV-02.
15. The tester checklist (3a) passed, or the owner accepted each gap in writing.
16. The owner closed the GATE 2 items that the release test plan lists.

**No-go** at once for any of these: data loss after an upgrade; a crash at launch on any matrix device; audio that stops in the background on the Pixel 3 or the iPhone; a failed QF sign-in on the candidate; a Mushaf font that does not show text.

---

## Production promotion gate

The production candidate ("RC") is a `qariah-main` build. On `qariah-main`, `scripts/ios-archive.sh` and `scripts/android-archive.sh` select QF production and the bundle id `com.qariah.app`. A sprint-branch beta uses QF prelive, so it cannot be the candidate. The **RC only** cases give a false result on such a beta.

Do these steps in this order:

1. Build the candidate from `qariah-main` after the sprint PR merges. Check that its build log says `QF env: production`.
2. Run Stage 1 on the candidate: every case, on both platforms.
3. Run every Stage 2 case with P0 or P1 on the candidate. Run each P0 case on iOS and on Android. Run each P1 case on the platform that the case names. If the case names none, use Android for an `agent` case and iOS for an `owner` case.
4. Run the **RC only** cases. Also run each "Run on the RC" list in the handoffs of the sprints since the last production release (`qariah-post-sprint` Step 6.6).
5. Soak the candidate on internal testers. Then check the Stage 3 exit criteria (3c).
6. Give the result to the owner. The promotion is an owner decision. A sprint run never promotes: `qariah-sprint-run` stops at the internal beta.
7. Before an iOS version goes to App Store review (production only, not a TestFlight public beta), run `node scripts/asc-phased-release.mjs status --require` (exit 0 needed; criterion 13 of 3c).
8. At the promotion (public beta or production), publish the source mirror and check the privacy policy: `qariah-post-sprint` → "After GATE 2 — a public-beta or production release".

Write the result in the release test plan (`planning/test-plan-<version>.md`, see the [template](#release-test-plan-template)): a verdict for each case id and one go/no-go line.

---

## Instrumentation & observability — the #114 / perf answer

**We do not cold-pressure-gate.** The pressure theory for the reciter-profile skeleton hang never panned out — the real cause was an **invisible UI layer** (the gorhom `BottomSheetBackdrop` eating touches while the closed PlayerSheet backdrop stayed `pointerEvents:auto` on a slow CPU — the Redmi-freeze H3 fix), and the durable fixes already shipped (PR #214/#227). A brittle, probabilistic `always_finish_activities` reproduction was chasing the wrong variable.

So the freeze / hang / leak / perf class is handled by **continuous instrumentation that self-reports from both test and field**, not a gate:
- **In test (Stage 2):** BrowserStack `appProfiling` gives CPU/memory/FPS with build-over-build trend — a gross regression (memory doubles, FPS halves) is flagged automatically.
- **In the field (Stage 3):** the diagnostics probes above report freeze / leak / stall / crash-free to Sentry/PostHog/Play-vitals on real devices over real sessions — which is where a slow leak or an OEM-specific freeze actually shows up.

**Action items this implies (small, mostly already-scoped):**
1. Wire `useContentReadyWatchdog` to the **reciter profile** (and the Listen tab — TECH_DEBT #154). It's the purpose-built detector for the #114 skeleton-hang class; today it's only on Mushaf.
2. Ship the internal-beta build with **diagnostics on** / `diagnostics_mode` dialed up for the beta cohort (TECH_DEBT #152) so the probes actually report.
3. Turn on `appProfiling` for the Stage-2 BrowserStack runs (if available for Maestro) for the CPU/mem/FPS trend.

---

## Device inventory and limits

Grounded in the live fleet (CLAUDE.md S34: Android 11 ≈40%, 14 ≈33%; OnePlus/Samsung/Xiaomi ≈87%; 3 GB+ RAM; nobody < Android 10; minSdk 24).

> **Correction (2026-10-26).** Two of the S34 figures are wrong now. PostHog (30 days, lab excluded) shows 211 of 3,757 Android users (5.6%) on Android 10 or older. Sentry's `ram_tier` tag shows 95 Android users below 3 GB RAM (about 13% of the tagged users), and 51% of them hit `splash-hide-timeout`. The Play privacy floor hid this cohort from S34. Details: [`planning/samsung-a10s-device-plan.md`](../../planning/samsung-a10s-device-plan.md).

**What the team has (2026-10-18; the Galaxy A10s row changed on 2026-10-25 and 2026-10-26):**

| Device | Status | Catalog cases that need it |
|---|---|---|
| Android emulator `qariah_pixel_7` (API 34, Google APIs image, no Play Store) | Yes, on the Mac. The default agent device, and the only AVD. It also has `com.qariah.app.alpha` installed, so name the package in a link intent (see [Agent tools](#agent-tools)). | Most Android `agent` cases; BGA-03 (the Android 13+ dialog); EDG-01, EDG-11, EDG-12, STB-05, STB-06; the Android part of WID-01 to WID-05 (home-screen widgets) |
| Android tablet emulator `qariah_tablet` (Pixel Tablet, API 34, 2560×1600 px) | Yes, on the Mac (made 2026-11-07, Sprint 52). The app is locked to portrait on Android, so turn the emulator to portrait (`settings put system user_rotation 1`) and set the width class with the density: `wm density 240` gives a 1066 dp window (the 900 pt class and wider), `wm density 320` gives 800 dp (600–899), `wm density 200` gives 1280 dp. Launch the app again after a density change. It stands in for the iPad for the shared JavaScript layout; it cannot show a landscape spread. | ROT-06, DEV-03 to DEV-09 |
| Pixel 3 (Android 12, 4 GB RAM, `8BNX1CU9Z`) | Yes, when it is attached by USB. The low-RAM reference, and the Android test phone for owner cases. | PERF-01, PERF-02, PERF-04, PERF-05, PERF-07, STB-03, STB-07 |
| Samsung Galaxy A10s (`SM-A107F`, `R9AR20A7FPJ`; Android 10, One UI Core 2.1, MediaTek Helio P22, **32-bit only**, 1.8 GB RAM, 720 × 1520) | Yes, when it is attached by USB (since 2026-10-26; `ro.product.cpu.abilist` = `armeabi-v7a,armeabi`; `MemTotal` 1828148 kB). The owner's low-end phone. Release builds only (hard-rule #15): the debug APK over Metro says nothing about speed on this phone. The sideload APK of `scripts/android-archive.sh` carries `armeabi-v7a` and installs; the Play AAB serves the `armeabi-v7a` split to it. For a test build with telemetry off, use `SIDELOAD_ARCHS=armeabi-v7a bash scripts/android-archive.sh --lab`: real users own this model, so the lab filter cannot exclude it. Its own PERF floor; never compare it with the Pixel 3. Plan: [`planning/samsung-a10s-device-plan.md`](../../planning/samsung-a10s-device-plan.md). A 32-bit process has a smaller address space, so read the memory case PERF-07 and STB-03 with that in mind. Serialize it through `scripts/with-device-lock.sh --serial=R9AR20A7FPJ`, as the Pixel 3; with two Android phones attached, every `adb` call needs `-s <serial>`. | The Samsung low-end gaps: TECH_DEBT #126 (audio survives a full surah in the background on a Samsung A-series phone), #127 (the Android boot hang on a Samsung or throttled phone), #157 (no low-end device in the regression matrix). Cases: STB-07 (BACK or VOLUME during the splash) and STB-03 (taps on a slow phone); PERF-01 to PERF-05 and PERF-07 on a release build (its own floor); EDG-13 and BGA-01 (Samsung battery manager); the Android 10 parts of NTF and BGA; the Android owner cases, including WID-02 to WID-05 on hardware |
| iOS simulators | Yes: iPhone on iOS 18.2, 18.4, 18.6 and 26.5 (the iPhone 17 Pro on iOS 26.5 has a Dynamic Island); iPad Pro 11-inch (M5), iPad Pro 13-inch (M5), iPad mini, iPad Air. No runtime below 18.2. Maestro `setOrientation` does not turn the iPhone 17 Pro iOS 26.5 simulator (Sprint 46), so the iPhone ROT cases need another way to turn it. **On Xcode 26.6 (2026-11-07) no UI driver starts on a simulator** (Maestro and WebDriverAgent both stop at "unable to connect to com.apple.instruments.deviceservice.lockdown", on iOS 26.5 and 18.6; TECH_DEBT #407): until that is fixed, run the iPad cases on the Android tablet emulator and `simctl io screenshot` only. | All iOS `agent` cases; PLY-01 (`FloatingPlayer` on iOS 18, `MiniPlayer` on iOS 26); UPG-07, ROT-02, ROT-04 (iPad Pro 11-inch (M5) in Sprint 46), DEV-01, DEV-03; the iOS part of WID-01 to WID-03; WID-06 (the compact view) |
| The agent test iPhone (iPhone 15 Pro, iOS 27.0, USB) | Yes, when it is attached by USB (ready 2026-10-18). An agent builds a Release build, installs it, and drives it with the iPhone driver (Sprint 50): taps, text, swipes, system alerts, the screen tree, screenshots, screen frames, rotation, lock and Control Center (see "Agent tools" and `qariah-boot-gate-verify`, "Physical test iPhone"). The agent build has no Sentry and no PostHog, so take telemetry cases (rule R2) from a TestFlight beta. | Agent: the Stage 1 flows, and every iOS case whose Who column says `agent`, on iOS 27. Owner: only the iOS cases on the residual list of `planning/owner-cases-r7-pass-2026-11-01.md` |
| The owner's own iPhone | TestFlight betas only. An agent never installs a local build on it and never uses it for an agent case. Do not run the UPG cases on it (rule R3). | — |
| Physical iPad | No physical iPad is confirmed (#269). | EDG-20; ROT-04 on hardware |
| CarPlay: the iOS Simulator (I/O → External Displays → CarPlay) or the CarPlay Simulator app | Of no use until Apple grants the CarPlay audio entitlement (owner item O1). A build without the entitlement does not show in CarPlay. | CAR-01, CAR-03 |
| Android Auto Desktop Head Unit (DHU) | Not installed (checked 2026-10-18). Optional: Qariah has no Android Auto opt-in in the Play Console (owner item O4). | CAR-02, CAR-03 |
| iPhone on the minimum iOS (16.4) | No physical device and no simulator runtime | DEV-01, DEV-02 |
| Android 15 or 16 phone | No. The Mac has only the android-34 image. | EDG-15, EDG-16 on the OS where Play reports most ANRs |
| Samsung One UI (A-series) | Partly: the Galaxy A10s (above; One UI Core 2.1 on Android 10). No One UI 6 or 7 phone; beta testers on the roster have an A55 and an A35. | EDG-13, BGA-01, EDG-17 (RTL #140) |
| Xiaomi / Redmi | No. A tester on the roster has a Redmi Note 9. | EDG-13, STB-03 |
| itel / TECNO | No (the `vc1717` ANR cluster hardware) | STB-07 |

**What BrowserStack App Automate covers** (no minutes since 2026-09-07): breadth on a real-device matrix — old iOS versions, many OEMs, and OEM launch and layout faults (launch, render, navigate, start playback). It can run the Stage 1 smoke flows, the Stage 2 cases that have a Maestro flow, DEV-01 on an old iOS, and the layout checks of EDG-16 and EDG-17 on OEM skins.

**What BrowserStack cannot cover reliably.** These limits stay when you pay for a plan:

- **OEM background-audio kill** (EDG-13, and BGA-01 on Samsung or Xiaomi). Use a real phone on battery power, with the screen off, for a long idle. Cloud devices stay on USB power, and Android Doze does not start while a device charges. Cloud sessions are also short.
- **Audio output and the lock screen** (QP-06, BGA-01 to BGA-06, PLY-12). A cloud session gives no audio output. Maestro cannot lock the screen or read the OS Now Playing card. So the lock-screen ownership class (TECH_DEBT #213) and dual-audio defects stay out of reach.
- **Real QF accounts and persisted state** (AUTH, UPG). Sessions are wiped between runs, and a real account on a shared device is not advisable. The v1→v2 migration signal comes from field telemetry ([`active-rollout.json`](./active-rollout.json)).
- **No Galaxy A-series, itel, TECNO or Infinix.** Of 49 Android devices, Samsung coverage is the S20–S26 flagships, the Tab range, one Galaxy M32 and a Note 9. The `vc1717` ANR cluster is on itel and TECNO hardware. A flagship pass there is a false all-clear. A physical itel or TECNO (about $80) gives more ANR signal than a plan.
- **Weak low-end proxies.** The closest are `Xiaomi Redmi Note 11`, `Samsung Galaxy M32`, `Vivo Y21` and `Motorola Moto G71 5G`. Prefer the Redmi Note 11 (`2201117TG`): it is the largest single contributor to the memory-probe population. Below Android 11, the fleet has flagships only.

**BrowserStack — Android** (as the fleet actually stood on 2026-09-07): Smoke (3) Pixel 8 · Galaxy S23 · Redmi Note 11 · Regression (7) + Vivo Y21 + OnePlus 11R + Pixel 6 + Galaxy Tab S9 · Full (10, RC/quarterly) + S25 Ultra + Galaxy S24 + Galaxy M32 + Android 11→16 spread.
**BrowserStack — iOS:** Smoke (2) iPhone 15/16 Pro · iPhone SE · Regression (4) + iPhone 12/13 + iPad · Full (6+) + iOS 16→latest + iPad Pro.
**Beta tester roster (physical, Stage 3):** Pixel 3 (`8BNX1CU9Z`, low-RAM reference) · Samsung A55/A35 (OEM battery-kill, RTL #140) · Xiaomi Redmi Note 9 (slow-SoC freeze) · **an itel or TECNO handset — the `vc1717` ANR cluster hardware, absent from BrowserStack and from the lab** · an iPhone (+ older SE/12) for iOS background/auth/perf. Every device on this line is one BrowserStack cannot supply; that is why the roster exists.

---

## Case catalog

This is the one catalog of device test cases. The cases came from the 3.2.2 release test plan (after its adversarial review). A release test plan names cases by id; it does not copy them.

It replaced the feature coverage matrix (sections A–N) on 2026-10-17. Each matrix row became a case or merged into one. The header comment of each regression flow names its case id and its old matrix id. Three matrix rows have no case: C6 (the reciter-face collage is gone), the pinch-zoom of E9 (there is no zoom code), and F9 (word by word is off).

### Legend

| Field | Values |
|---|---|
| Pri | **P0** — a fail blocks the production promotion. **P1** — must pass, or the owner accepts the gap in a written decision. **P2** — record it; it does not block. |
| Who | **agent** — an agent runs it: simulator, emulator, Maestro, `adb`, `simctl`, the iPhone driver; no physical touch. **agent (needs the QF test account)** and **agent (needs the store account)** — an agent runs it when the test device has that account. Until then, the case has no result. **agent (not yet run: <why>)** — an agent can run it, but no agent ran it in the R7 pass. **owner (<reason>)** — a person runs it, for one reason from rule R7. A split value, for example "agent (Android), owner (a human ear)", names the runner for each platform or part. The R7 pass retired **both** and plain **owner**: no case has them now. In the owner list of a task, count the owner part of a split value. |
| Maestro | The flow file that automates the case, or "—". Smoke: `.maestro/flows/smoke/`. Regression: `.maestro/flows/regression/`. |
| When | **Stage 1** — every publish, whatever the change. It runs inside verification Tier 2. The agent cases gate the beta upload. The owner cases run on the published beta. **Stage 2** — the case runs when the changed paths map to its area, or when a risk trigger adds its area (`verification-tiers.md`). Every P0/P1 case runs on a production candidate. **Stage 3** — the beta soak and the production gate: telemetry and soak cases. They gate a production promotion, never a beta. **after O1 / after O4** — the CAR cases. They wait for an owner decision, and they do not run today. When the owner enables a car surface, the case becomes a Stage 2 case. |
| RC only | The case needs the production candidate (a `qariah-main` build with QF production). On a sprint-branch beta (QF prelive), it gives a false result. |

**R7 pass, 2026-11-01.** Agents tried every `owner` and `both` case on the Pixel 3, the Galaxy A10s and the test iPhone. Results: `planning/owner-cases-r7-pass-2026-11-01.md`. Evidence: `~/claude/.scratch/r7-pass/`.

A "bad frame" (ROT, EDG-20) is a blank, cropped, squeezed or doubled page in a screen video. Step through the video frame by frame.

**Retired ids — never reuse them.** Merged into other cases: LST-01, RCP-01, PLY-05, MSH-06, STB-04, PERF-06. Dropped in review: EDG-19, EDG-21, LNK-03, FLG-03. Give a new case the next free number of its area.

### Rules for every run

- **R1.** Judge performance on release builds only (hard-rule #15). Compare against the production build on the same device.
- **R2.** Read telemetry from physical devices only. Sentry drops simulator and emulator events (`contexts.device.simulator`). PostHog drops events when `!Device.isDevice`.
- **R3.** Run the UPG cases on a test device, not on a daily phone. Play does not install a lower versionCode, so a return to production needs an uninstall. A beta uses QF prelive. A prelive sign-in and then a production sign-in on one device gives the account check result `switched`. The app then removes the QF-linked notes from the device.
- **R4.** Before a session, copy the debug ID: Settings → PRIVACY → "Copy debug ID". Put it in each defect report with the device, the OS version, the steps and a screen video.
- **R5.** Use one Android install channel for both builds of an upgrade case: Play for both, or local APKs from one signer for both. The local APKs carry the upload key, and Play installs carry Play's app-signing key. A mixed upgrade fails with `INSTALL_FAILED_UPDATE_INCOMPATIBLE`.
- **R6.** Record a known flow fault as `KNOWN`, not as a case FAIL. Today there is one: `01-tabs.yaml` on iOS 26 (#219, QP-03). Then run the case by its steps, and record that result. The iOS regression flows (#259) pass on iOS 26.5 since Sprint 46: both Mushaf flows open Mushaf Settings by `id: mushaf-settings-button`, and `settings-subscreens.yaml` is platform-safe.
- **R7.** Try the driver before you mark a case `owner`. A case keeps a person for one reason only: a human ear, a physical accessory, a second real account, a store-signed install, or a human eye (a visual judgment that a screenshot assertion cannot make). A CAR case keeps `owner` while it waits for an owner decision. The QF test account of an environment and the store account of a test phone are not reasons: a case that needs only those is `agent (needs the QF test account)` or `agent (needs the store account)`. Results of the pass: `planning/owner-cases-r7-pass-2026-11-01.md`. Methods that an agent proved:
  - iPhone, 2026-10-26 (`~/claude/.scratch/sprint-51/ed-guide/`): WebDriverAgent drives SpringBoard (add widgets: long-press → Edit → Add Widget; a W3C touch flick moves the gallery). Control Center works on the locked phone with coordinate taps, and its `airplane-button` toggles airplane mode (the USB tunnel stays up).
  - iPhone, the lock screen (2026-11-01): `POST /wda/pressButton {name:"home"}` wakes a locked phone and keeps it locked. A screenshot in the next seconds shows the lock screen with the Now Playing card and its artwork, and coordinate taps act on its controls. `GET /wda/locked` stays true. The screen goes off after about 8 s, and then a screenshot is black. This corrects the older note that iOS blanks every lock-screen screenshot.
  - iPhone, an interruption (2026-11-01): `POST /session/<id>/wda/siri/activate {"text":"Set a timer for 6 seconds"}` rings a timer, and the ring pauses the audio. Read `player-play-pause` and `player-progress` from the screen tree. The test iPhone has no SIM, so a phone call does not run.
  - iPhone, a second audio app (2026-11-01): `scripts/iphone.sh open <audio URL>` plays in Safari. Read the Play or Pause button of each app from the screen tree.
  - iPhone, other apps (2026-11-01): the driver operates Control Center ("Add Controls" → "Add a Control" → search; read the `PlaybackControl` value) and the Shortcuts app.
  - iPhone, the clipboard (2026-11-01): WebDriverAgent reads an empty pasteboard. Paste into the reader search field ("Search surahs"), and read the `TextField` value. In the system share sheet, tap a cell by `--point`: a tap by text closes the sheet with no action.
  - iPhone, a cold start (2026-11-01): start `scripts/iphone.sh record <dir> --seconds 7 --fps 30`, tap the app icon, and count the frames from the tap to Listen content (about 25 fps).
  - Android, a second audio app (2026-11-01): open an audio URL in Chrome, tap play, and read the focus stack in `dumpsys audio` and the states in `dumpsys media_session`.
  - Android, battery power (2026-11-01): `dumpsys battery unplug`, `dumpsys deviceidle force-idle deep` and `settings put global low_power 1` on a USB phone. This simulates battery power. Run `dumpsys battery reset` after it.
  - Android, the clipboard (2026-11-01): `input keyevent 279` pastes into a focused field; read the `EditText` from `uiautomator dump`.
  - Telemetry (2026-11-01): a read-only HogQL query in PostHog by `properties.debug_id` shows the events of one test phone (STB-08, NTF-10).
- **R8.** Change a device setting only in the pass before the weekly production release (owner, 2026-11-01). Do not change one in a daily run or in a public-beta audit. The settings are airplane mode, the clock, the device language, dark mode, the font scale, Battery Saver, Low Power Mode, a simulated battery and Doze. Use only a test phone, and set each value back. In any other run, report the case `NOT RUN — weekly only`; this does not hold the run. An agent whose own rules stop the change reports `NOT RUN` too, and the weekly report names the case for the owner.

> **WARNING:** Do not run a Maestro flow on a device that holds data set D. Every flow starts with `launchApp: {clearState: true}` (`.maestro/README.md`, gotcha 5). It erases the app data, and so data set D. Run Maestro on the emulator, or before you make data set D.

### Agent tools

Android checks (the emulator `qariah_pixel_7` or the Pixel 3):

- Playback state and speed: `adb shell dumpsys media_session`.
- Media notification: `adb shell dumpsys notification`.
- Network: `adb shell cmd connectivity airplane-mode enable` and `… disable`.
- Media keys: `adb shell input keyevent KEYCODE_MEDIA_PAUSE` (also `KEYCODE_MEDIA_PLAY`). The media session has no skip-to-next action, so `KEYCODE_MEDIA_NEXT` does nothing. Production vc2027 is the same. While the API-34 emulator sleeps, the key events do not reach the session: use `adb shell cmd media_session dispatch pause` (also `play`).
- Links: `adb shell am start -a android.intent.action.VIEW -d '<url>' com.qariah.app`. Name the package: the emulator also has `com.qariah.app.alpha`, and an intent with no package shows a chooser with two "Qariah" entries.
- Widgets: `adb shell dumpsys appwidget` lists the widget providers.

iOS checks on the agent test iPhone (`<udid>` from `xcrun devicectl list devices`). Lock the device first: `scripts/with-device-lock.sh --serial=<udid> --label=<what> -- <command>`.

- Install and launch: `xcrun devicectl device install app --device <udid> <path>.app`, then `xcrun devicectl device process launch --device <udid> --terminate-existing com.qariah.app`.
- Process alive: `xcrun devicectl device info processes --device <udid> | grep 'Qariah.app/Qariah '`.
- Screenshot: `xcrun devicectl device capture screenshot --device <udid> --destination <file>.png`. An all-black file means that the screen is off. An app launch turns it on.
- Turn the device: `xcrun devicectl device orientation set --device <udid> landscapeLeft` (also `portrait`).
- Crash logs: `xcrun devicectl device info files --device <udid> --domain-type systemCrashLogs`.
- **The iPhone driver (Sprint 50, TECH_DEBT #299)** — taps and flows on the physical iPhone, through WebDriverAgent over the USB tunnel (design: `planning/sprint-50-iphone-driver-probe.md`):
  - Flows and cases: `scripts/iphone-device-test.sh [--app <Qariah.app>] <flow | dir | CASE-ID>…` (the device lock and the WebDriverAgent start are inside). A case id runs its Maestro flows, or a device case script in `scripts/iphone/cases.mjs` (QP-06, QP-07, QP-08). Evidence and `summary.json` in `~/claude/.scratch/iphone-device-test/<time>/`.
  - By hand: `scripts/iphone.sh tap "<text regex>" | tap --id <testID> | type | swipe down | wait | tree | screenshot <png> | a11y <png> | record <dir> | alert accept | lock | unlock | orientation landscape | open <url>`.
  - A system alert (the notification permission) shows as tappable elements. `a11y <png>` draws a box on each element that VoiceOver can reach.
  - Screen video: `scripts/iphone.sh record <dir> --seconds 7 --fps 30` saves the frames of the WebDriverAgent MJPEG stream (about 25 fps) and a contact sheet. The frames keep one buffer orientation, so judge a rotation frame by its content.
  - The locked screen: a screenshot shows it only while the screen is on. A black file means that the screen is off. Wake the phone first, as the lock-screen method above says (2026-11-01). The case scripts still read the system media controls in Control Center (the same remote commands as the lock screen); they reach the Now Playing page through the page indicator and never tap a Connectivity control.
  - `clearState` uninstalls and installs the app again. The keychain survives, so a QF sign-in survives too.

Maestro commands. Get the Android serial from `adb devices` (for example `emulator-5554`, the Pixel 3 `8BNX1CU9Z`, the A10s `R9AR20A7FPJ`). Pass it twice: to the lock, and to Maestro with `--device`. Maestro does not read `ANDROID_SERIAL`, so without `--device` it can run on a device that another run holds. With several devices attached and no serial, `with-device-lock.sh` stops and lists them.

- Android smoke: `scripts/with-device-lock.sh --serial=<serial> --label="smoke" -- maestro --device <serial> test .maestro/flows/smoke/`.
- Android regression: `scripts/with-device-lock.sh --serial=<serial> --label="regression" -- maestro --device <serial> test --include-tags=regression --exclude-tags=ios-only .maestro/`.
- iOS simulator: `maestro --device <sim-udid> test .maestro/flows/smoke/`. Get the udid from `xcrun simctl list devices booted`. Use a Release simulator build of the commit under test.
- iOS regression: `maestro --device <sim-udid> test --include-tags=regression --exclude-tags=android-only .maestro/`. The `android-only` flows are `player/clear-cache-stops.yaml` and `player/clear-cache-replay.yaml` (QP-08; iOS runs QP-08 by its case script). All 9 flows pass on iOS 26.5 (Sprint 46), and on iOS 18.2 (Sprint 48 Tier 2). Sprint 48 added `listen/newly-added.yaml` and `settings/notifications.yaml` (11 flows); both pass on iOS 18.2 with build 3356 and are not run on iOS 26.5 yet. On iOS, `player/queue-remove.yaml` runs only its setup, and `player/playlist-session-restore.yaml` does not read the time: the full player sheet was one accessibility element to Maestro. Sprint 50 exposes the content of the sheets (`accessible={false}` on the gorhom sheets) and gives the player controls labels and testIDs, so a later sprint can make these two flows complete on iOS.

### Choose the cases for a change

`qariah-sprint-kickoff` (Step 4) and `qariah-sprint-execute` (Step 1) use this procedure. It gives each task a list of case ids.

1. List the changed files: `git diff --name-only <base>..HEAD`, or the files that the task will change.
2. Find each path in the table below. Add **every** case of each area that its row names, at any stage. Also add the extra cases of the row.
3. Check the risk triggers in `verification-tiers.md` → "When to run the full regression (Stage 2)". Each fired trigger adds its areas, with the same rule.
4. Do not list Stage 1 per task: QP-00 to QP-12 always run.
5. Write the ids on the task (`**Test cases:**`). Mark each id `agent`, `owner` or `both` from its Who column. A split value counts as `both`. The agent runs the agent cases and the agent part of each `both` case. The owner list (`qariah-post-sprint` Step 6.6) gets the owner cases and the owner part of each `both` case. An `agent (needs …)` value counts as `agent`: report it `NOT RUN` until its account exists.
6. Order the cases by risk: upgrade, player and audio, Mushaf and rotation, sign-in, verse actions, hidden features, then the other areas.
7. Run each P0 case on iOS and on Android. Run each P1 and P2 case on the platform that the case names. If the case names none, use Android for an `agent` case and iOS for an `owner` case.

A path that is not in the table: find the screen that the code draws, and use the area of that screen. Docs, scripts, tests and CI map to no case.

| Changed path | Areas (every case) | Extra cases |
|---|---|---|
| `app/(tabs)/(a.home)/` (not `reciter/`), `components/browse/`, `components/cards/`, `components/hero/`, `components/RecitersView.tsx`, `homeRowConfig` | LST | — |
| `components/reciter-profile/`, `app/(tabs)/(a.home)/reciter/`, `app/(tabs)/(c.collection)/reciter/` | RCP | — |
| `components/player/` | PLY | — |
| `services/player/` (not the download files below), `services/audio/` | PLY, BGA | — |
| `hooks/usePlayer*.ts`, `hooks/useUnifiedPlayer.ts`, `components/sheets/PlaybackSpeedSheet.tsx`, `components/sheets/SleepTimerSheet.tsx`, `components/sheets/PlayerOptionsSheet.tsx` | PLY | — |
| `hooks/useBackgroundPlaybackPrompt.ts`, `store/backgroundPlaybackStore.ts` | BGA | EDG-13 |
| `services/downloadService.ts`, `services/player/store/downloadStore.ts`, `services/player/bulkDownloadSurahs.ts`, `components/reciter-downloads/`, `components/sheets/DownloadOptionsSheet.tsx` | DLD | RCP-04, EDG-05, EDG-09 |
| `components/mushaf/` (not the rotation files), `app/mushaf.tsx` — these draw the page, so a layout change can break a turn | MSH, ROT | — |
| `services/mushaf/`, `services/rewayah/`, `store/mushaf*.ts`, `components/sheets/Mushaf*.tsx` | MSH | — |
| `modules/rotation-stage/`, `components/mushaf/MushafRotationStage.tsx`, `components/mushaf/rotation*.ts` | ROT | EDG-20 |
| `components/sheets/VerseActionsSheet.tsx`, `components/sheets/VerseNoteSheet.tsx`, `hooks/useVerseActions.ts`, `hooks/useVerseAnnotations.ts`, `services/verse-annotations/`, `store/verseAnnotationsStore.ts` | VRS | UPG-02, MSH-12 |
| `components/share/` | — | VRS-04, LNK-01 |
| `components/mushaf/AyahCommunityReflections.tsx`, `components/mushaf/QuranReflectAyahReflections.tsx` | RFL | AUTH-07 |
| another `components/sheets/` file | the area of the screen that opens the sheet | — |
| `services/auth/`, `services/userState/`, `components/auth/`, `app/(tabs)/(d.settings)/sign-in.tsx`, `app/(tabs)/(d.settings)/data.tsx` | AUTH | UPG-05 |
| `services/storage/`, a persisted store (`persist(`), a SQLite schema, an MMKV key, a bundled DB file | UPG | EDG-01, EDG-02 |
| `app/(tabs)/(d.settings)/` (the other files), `components/settings/` | SET | — |
| `components/screens/TranslationsContent.tsx`, `services/translation/`, `services/tafseer/`, `store/translationStore.ts`, `store/tafseerStore.ts` | — | SET-06, DLD-03, VRS-05, MSH-10 |
| `store/themeStore.ts`, `hooks/useTheme.ts`, `hooks/useReadingThemeColors.ts` | — | SET-02, EDG-15 |
| `app/(tabs)/(b.search)/`, `components/search/`, `components/system-playlist/` | SRC | LST-04 |
| `app/(tabs)/(c.collection)/` (not `reciter/`), `components/collection/`, `components/playlist-detail/` | — | PLY-09, PLY-11, VRS-02, VRS-03, DLD-04, FLG-01 |
| `config/featureFlags.ts`, `config/branding.*` | FLG | — |
| `app/_layout.tsx`, `app/onboarding/`, `components/QariahRootEffects.tsx`, `components/ErrorBoundary.tsx`, `services/AppInitializer.ts`, `services/appBoot.ts`, `services/qariahBoot.ts`, `services/bootSplash/` | — | UPG-06, EDG-04, STB-07, STB-08, STB-09, PERF-01 |
| `modules/qariah-boot-splash/` (the splash mode, the remote off marker, the crash guard) | — | STB-07, STB-09 |
| `modules/qariah-mount-pump/`, `services/mountPump/` (the mount pump and the return-frame report), and each React Native upgrade (TECH_DEBT #412) | — | PERF-09, PERF-10, BGA-01, PLY-14 |
| `entry.ts` — it defines the notification background task at module scope, before the router loads, so it runs at every cold start and in every background run | STB, NTF | PERF-01, UPG-06, EDG-04 |
| `services/notifications/`, `components/notifications/`, `app/(tabs)/(d.settings)/notifications.tsx`, `components/settings/notificationsSettingsItem.ts` | NTF | SET-01 |
| `services/liveCatalogSignal.ts` (the foreground catalog check reads it), `services/mushafRestoreSignal.ts` (a cold-start notification tap waits for the Mushaf restore) | NTF | UPG-04 (step 4, the Mushaf restore at a cold start) |
| `components/listen/` (the Newly Added Recitations row, `RtlRowFlatList` for the right-to-left rows), `components/cards/RecitationCard.tsx`, `data/reciterCollections.ts` | LST | I18N-02 |
| `data/qariahReleasePages.ts`, `data/onboardingPages.ts` (the update pages) | — | UPG-01, UPG-06 |
| `data/changelog.json` | — | SET-05 |
| `config/qariahAnnouncement.ts` | — | NTF-06 |
| `services/diagnostics/` | — | STB-08 |
| `modules/bayaan-widgets/`, `targets/widgets/`, `services/widgets/`, `config/nativeWidgets*`, `plugins/withBayaanWidgets.js`, `plugins/withAppShortcuts.js`, `plugins/app-shortcuts/` | WID, SC | LNK-02 |
| `services/shortcuts/`, `app/continue-listening.tsx`, `app/continue-reading.tsx`, `app/search.tsx`, `withQariahAndroidShortcuts.js` | SC | WID-03, WID-04, WID-10, LNK-02, LNK-05 |
| `modules/bayaan-car/`, `services/car/`, `plugins/withBayaanCar.js` — `modules/bayaan-car/ios/PhoneSceneDelegate.swift` is the iOS scene of every launch, so it also carries links, the sign-in return and iPad windows | CAR, STB | PLY-04, UPG-06, LNK-02, AUTH-01, EDG-20 |
| `modules/` (another native module) | the native-module trigger names the areas | — |
| `app/player.tsx`, `app/quran/`, `app/mushaf/`, `components/mushaf/ReaderLinkRedirect.tsx`, `hooks/useReaderLinkPage.ts` — the link routes (`qariah://player`, `qariah://quran/<surah>?ayah=<n>`, `qariah://mushaf/<page>`) that the widgets open | LNK | MSH-07, WID-03 |
| `app/reciter/`, the scheme or associated domains in `app.config.js`, the Android intent filters | LNK | AUTH-01 |
| `i18n/` (the other files: `index.ts`, `resources.ts`, `language.ts`, `restart.ts`, `qariahOverrides.ts`, `qariahAppName.ts`, `qariahCatalog.ts`, `qariahList.ts`, `format.ts`) | I18N | SET-01, LST-03 |
| `i18n/locales/` (upstream locale files and `qariah.json`) | I18N | the area of the screen that shows the changed key |
| `i18n/overrides/` | — | I18N-08, I18N-09, and the area of the screen that shows the changed key |
| `withQariahNativeStrings.js`, `i18n/native/`, `targets/widgets/_shared/Localizable.xcstrings`, `ios/Qariah/Supporting/*.lproj/`, `android/app/src/main/res/values-ar/`, `android/app/src/main/res/values-b+ar/` | — | I18N-07, WID-01, WID-02 |
| `app/adhkar-playing.tsx`, `app/(tabs)/(a.home)/adhkar/`, `hooks/useLeaveHiddenRoute.ts` | FLG | LNK-06 |
| `components/tablet/`, `hooks/useResponsive.ts` | — | DEV-03 to DEV-09, ROT-04, ROT-06, UPG-07 |
| `utils/systemPlaylistSurahPress.ts`, `components/system-playlist/` | SRC | SRC-04, LST-04 |
| `config/appUrlScheme.js`, `scripts/ios-url-scheme.mjs`, `scripts/lib/ios-url-scheme.mjs` | LNK | LNK-07, AUTH-01 |
| `services/player/utils/queueNextSurah.ts`, `services/player/utils/nextSurah.ts` | PLY, BGA | PLY-13 |
| `components/mushaf/ArabicOnlySwitch.tsx`, `store/arabicOnlyStore.ts` | MSH, UPG | MSH-11 |
| `services/lite/`, `components/lite/`, `hooks/useLiteOnDemandData.ts`, `hooks/useTajweedOnDemand.ts`, `components/settings/liteModeSettingsItem.ts` (Lite mode) | — | SET-08, PERF-01, PERF-04, PERF-07, PLY-01 |
| `patches/react-native-worklets+*.patch`, `patches/react-native-reanimated+*.patch` (the frame loop in the background) | — | PERF-10, BGA-01 |

**Owner time estimate.** Since the R7 pass (2026-11-01), the owner list for a production candidate takes about 16 min: AUTH-05, BGA-04 and PLY-12. A second QF test account (owner, the weekend of 2026-11-07) moves AUTH-05 to an agent. The Stage 1 path has no owner case. Agents run the soak (STB-02: 2 h) and the NTF area; NTF-10 still needs two nights with no app launch, and NTF-02 needs a new recitation in the live catalog.

### QP — Stage 1 path

The agent runs the agent cases first, on the emulator and a simulator, with the smoke flows. Stop if one fails.

An agent then runs every step with `adb` on the Android test phone that holds data set D from the production build (rule R5). Do not run a Maestro flow on that phone (see the warning above). On the test iPhone, the agent runs the steps again with the iPhone driver, except QP-00 and QP-02. The iOS beta (`com.qariah.app.beta`) is a separate app, so it installs fresh.

An arrow (→) names the full Stage 2 case that the step shortens. Stage 2 does not repeat these steps.

| ID | Steps | Pass when | Pri | Who | Maestro | When |
|---|---|---|---|---|---|---|
| QP-00 → UPG-01 | On the production build: make data set D1–D7 (UPG area). Write down the counts on the Collection cards. Sign out of QF. | You have the counts of Qariahs, Downloads, Loved, Bookmarks and Personal Notes on paper. ACCOUNT shows "Sign in to Qariah". | P0 | agent | — | Stage 1 |
| QP-01 → UPG-01, UPG-06 | Install the build under test over production. Open the app. | The splash ends and the Listen tab shows content in 10 s or less. Settings → About Qariah shows the version and the build number under test. | P0 | agent | `smoke/00-launch.yaml` | Stage 1 |
| QP-02 → UPG-01, UPG-02 | Open Collection. | Each card shows the QP-00 count. The app does not show the first-run screens again. | P0 | agent | — | Stage 1 |
| QP-03 | Visit each of the 5 tabs. Then scroll the Listen tab to the end. | Each tab shows content. Under the "Browse by" card: "Continue Listening" first (after a play), then Newly Added Recitations, Browse by Rewaya, Browse by Country, Full Quran, Honored Qariahs, Paradise Qariahs. "Newly Added Recitations" shows recitation cards (the surah, the reciter, and the ayah range of a partial recitation), not reciter cards (LST-06). No "Trending This Week", "Browse by Translation", "Your Favorites", "Most Played by You", "Featured Qariahs" or "Your Playlists" row. The rows match production, except the Sprint 48 changes: no "Trending This Week" row, and the "Newly Added Recitations" row (recitation cards, second after "Continue Listening"; production shows "Newly Added" with reciter cards, after Full Quran). | P0 | agent | `smoke/01-tabs.yaml` | Stage 1 |
| QP-04 | "Browse by" → Qariahs. Open a reciter with one rewayah (for example Zaynab Talha). | The header shows the recitation count. Surah rows and JUZ dividers show in 6 s or less. No skeleton stays on screen (#114). | P0 | agent | `smoke/02-browse-to-play.yaml` | Stage 1 |
| QP-05 → PLY-01 | Tap a surah. Pause. Play. Agent (Android): read `dumpsys media_session`. Agent (iOS simulator): run the steps with `maestro --device <udid>`, and assert the mini player. | Audio starts in 3 s or less on Wi-Fi (agent: state `PLAYING`). The mini player shows the surah and the reciter. It has no ✕. | P0 | agent | `regression/player/play-pause.yaml` (Al-Mulk by Zaynab Talha; the mini player, Pause, Play; needs the Sprint 50 testIDs). PASS on the test iPhone, 2026-10-22 | Stage 1 |
| QP-06 → BGA-01, BGA-02 | Lock the phone for 60 s. Pause and play from the notification. | The audio continues while locked. The controls pause and resume it. | P0 | agent | iOS: `scripts/iphone-device-test.sh QP-06` (a case script: the position moves on during a 60 s lock; the Control Center Pause and Play; it reads the system controls in Control Center). PASS on the test iPhone, 2026-10-21 | Stage 1 |
| QP-07 → PLY-04 | Force-quit the app. Open it. Tap play in the mini player in the first second. | The audio starts. The button shows Pause. | P0 | agent | iOS: `scripts/iphone-device-test.sh QP-07` (a case script: force-quit, launch, tap the mini-player Play about 2 s later, assert Pause and a moving position). It failed on iOS before Sprint 50 (a 5 s wait on the first source of a player, fixed in Sprint 50 Task 23); PASS 3/3 on the test iPhone, 2026-10-22 | Stage 1 |
| QP-08 | While audio plays, go to Settings → Storage → "Clear cache" → "Clear". Agent: read `dumpsys media_session` and `dumpsys notification`. iOS: lock the phone and look at the lock screen. Then play a surah again. | Audio stops in 1 s or less. The mini player goes away. Android: no Qariah media notification. iOS: no Qariah lock-screen card. "Cache has been cleared." shows. The new play works (#235). | P0 | agent | Android: `regression/player/clear-cache-stops.yaml` (play, clear the cache, the mini player goes; then `dumpsys media_session`: no `state=3`, and `dumpsys notification --noredact`: no Qariah record) and `regression/player/clear-cache-replay.yaml` (play, clear the cache, play again: Pause; then `dumpsys media_session`: `state=3`). Each starts from `clearState` and plays by itself, so the order does not matter; tag `android-only` (#781). Both PASS on the Pixel 3 (3.2.4 (3943)) and on the Galaxy A10s (3.2.4 (3948)), 2026-11-07. iOS: `scripts/iphone-device-test.sh QP-08` (a case script: Storage → Clear cache while audio plays; the mini player goes; Control Center no longer plays Qariah; the next card tap plays). The next play failed on iOS before Sprint 50 (a react-native-screens tab-selection bug, patched in Sprint 50); PASS 2/2 on the test iPhone with the patch, 2026-10-22. The look of the lock screen: wake the locked phone and take a screenshot (rule R7); PASS on the test iPhone, 2026-11-01: no Qariah card | Stage 1 |
| QP-09 → MSH-01, VRS-02 | Mushaf tab → Al-Baqarah. Swipe 5 pages. Long-press a verse → "Bookmark". | The page shows Arabic text, not boxes. The verse gets a teal tint. Collection → Bookmarks lists the verse. | P0 | agent | `smoke/03-mushaf-open.yaml`, `regression/mushaf/mushaf-open-reader.yaml` | Stage 1 |
| QP-10 → ROT-01 | In the reader, turn the phone to landscape, then back to portrait. | iOS: 0 bad frames in a screen video. Android: a blank of 0.4 s or less is known (#266). Android: in landscape, a strip of the next page shows at the side; this is known (#284). The page number is the same after the turn. | P0 | agent | iOS: `scripts/iphone.sh record <dir> --seconds 7 --fps 30` while `scripts/iphone.sh orientation landscape` / `portrait` in the reader; inspect the frames of each turn (the stream keeps one buffer orientation). PASS on the test iPhone, 2026-10-21 (`~/claude/.scratch/sprint-50/qp10/`) | Stage 1 |
| QP-11 → AUTH-01, AUTH-03 | Settings → "Sign in to Qariah" → "Sign in with Quran Foundation". Sign in with a QF account of the build's environment (a beta: prelive; the RC: production). Then "Sign out" → "Sign out". | After sign-in, ACCOUNT shows "Signed in" and the email. After sign-out, it shows "Sign in to Qariah". Your favorites stay. | P0 | agent (needs the QF test account) | — | Stage 1 |
| QP-12 → MSH-04, MSH-05 | Settings → Mushaf Settings → REWAYAH → "Warsh 'an Nafi'". Open Al-Fatihah. Long-press verse 7. Then set Hafs again. | The page shows Warsh text with no box glyphs. The sheet names the Warsh verse. Hafs text comes back. | P0 | agent | iOS: by its steps with `scripts/iphone.sh` (the reader → `mushaf-settings-button` → REWAYAH → "Warsh 'an Nafi'"; long-press verse 7; set Hafs again), and judge the page screenshots. PASS on the test iPhone, 2026-10-22 (`~/claude/.scratch/sprint-50/qp12/`) | Stage 1 |

Stage 1 fails if one step fails. Stop and report it with the debug ID (rule R4).

### UPG — upgrade and first install

**Seed data set D.** Make it on the production build (iOS from the App Store; Android from the same channel as the new build, rule R5):

| # | Item to make |
|---|---|
| D1 | 3 favorite reciters (star). 2 loved surahs. 1 playlist with 2 surahs. |
| D2 | 2 downloaded surahs (surah ⋯ → "Download"). |
| D3 | 1 bookmark in Hafs. 1 personal note. If production allows a Warsh bookmark, add 1. |
| D4 | Settings → Mushaf Settings: List, Vertical, font Madani 1405, "Community Reflections" ON. Settings → APPEARANCE → Dark. |
| D5 | Settings → Translations & Tafaseer: download 1 more translation. |
| D6 | Play a surah, seek to 2:00, pause. Open the Mushaf at page 50 and leave it there. |
| D7 | Settings → PRIVACY: "Share anonymous usage data" OFF. |
| D8 | RC only: sign in to QF with a production account. Do the v1 restore if the account has v1 data. On a beta, sign out before the upgrade (QP-00). |

**Persisted data that an upgrade must keep.** A release test plan lists what its build changes in this data.

| Storage | Keys or files |
|---|---|
| AsyncStorage (zustand) | `mushaf-settings`, `player-store`, `player-favorite-reciters-storage`, `loved-tracks-store`, `downloads-store`, `player-recently-played-storage`, `play-count-storage`, `reciter-storage`, `settings-storage`, `theme-storage`, `tafseer-store`, `analytics-consent-store`, `background-playback`, `mushaf-player-store` |
| AsyncStorage flags | `@qariah:onboarded`, the last-seen version, `@qariah:v1RestoreDone`, `@qariah:notesRestoredAt`, `@qariah:qfAccountHash` |
| SQLite | `verse-annotations.db` (bookmarks, notes, highlights), `userState.db` (sync queue, QF caches), `playlists.db`, `translations.db`, `tafaseer.db` |
| SQLite (bundled) | DigitalKhatt DBs (`digital-khatt-v2.db`, `dk_words_warsh.db`, …), copied to `<base>.<sha8>.db` on the first launch |
| MMKV | `mushaf-session` (last screen and page), `mushaf-layouts`, `qcf-layouts`, `analytics` (device id = debug ID) |
| SecureStore | `qariah.auth.v2.access_token`, `…refresh_token`, `…id_token`, `…expires_at_ms` |
| Files | Downloaded audio |

| ID | Steps | Pass when | Pri | Who | Maestro | When |
|---|---|---|---|---|---|---|
| UPG-01 | 1. Make data set D on production. 2. Install the build under test over it (Android: one channel, rule R5; iOS: the RC only, because the beta app `com.qariah.app.beta` is a separate app). 3. Open the app. 4. Open the Mushaf. | No first-run screens and no "What's New" card, with one exception: an upgrade shows the Qariah update pages one time, for each release set in `data/qariahReleasePages.ts` (`QARIAH_RELEASE_SETS`) above the production version and at or below the build version, newest set first, then one feedback page. Example: 3.2.1 → 3.2.5 shows the 3.2.5 pages, the 3.2.3 pages and the feedback page. A build below the oldest set (3.2.3) shows none. Collection shows the D1 counts. Downloads lists the 2 surahs, and both play in airplane mode. The playlist has 2 surahs. The theme and the extra translation stay. The analytics switch stays OFF. The first Mushaf open after the upgrade shows text in 10 s or less. Record the Pixel 3 time. | P0 | agent (Android), agent (iOS: needs the store account) | — | Stage 2 |
| UPG-02 | 1. After UPG-01, open Collection → Bookmarks and Personal Notes. 2. Open each item. 3. Open Settings → Mushaf Settings. | The same bookmarks and notes, with the same verse labels. The reader shows each bookmark tint on its verse. Mushaf Settings shows the D4 values. | P0 | agent (Android), agent (iOS: needs the store account) | — | Stage 2 |
| UPG-03 | Only for an upgrade from a build before `mushaf-settings` v18. 1. On production, choose IndoPak and Warsh (skip if production does not allow it). 2. Upgrade. 3. Open Mushaf Settings and the reader. | FONT shows Madani 1421. REWAYAH stays Warsh. The page shows Warsh text with no box glyphs (v18 migration). | P1 | agent (Android), agent (iOS: needs the store account) | — | Stage 2 |
| UPG-04 | 1. After UPG-01, force-quit. 2. Open the app. 3. Tap play in the mini player. 4. Later, without an upgrade: open the reader at page 50, force-quit, open the app. | The app opens the Mushaf at page 50. No spinner stays on screen (`e68eeec7`). The reader shows the page in 3 s or less. The mini player shows the D6 surah. Play starts within 10 s of 2:00. | P0 | agent (Android), agent (iOS: needs the store account) | `regression/mushaf/mushaf-session-restore.yaml` (step 4 only); `regression/player/playlist-session-restore.yaml` (a playlist play restores and plays, TECH_DEBT #271; the time check runs on both platforms since Sprint 50) | Stage 2 |
| UPG-05 | **RC only.** 1. Upgrade with data set D8. 2. Open Settings. 3. Open "Your data". 4. Edit the D3 note. | ACCOUNT shows "Signed in" and the same email. No "Restore favorites" card shows. "Your data" shows "Re-check Qariah v1 account" if D8 did the restore. The edit reaches QF (check on a second device or after a reinstall). | P0 | agent (needs the QF test account) | — | Stage 2 |
| UPG-06 | 1. Delete the app. 2. Install the build. 3. Open it on Wi-Fi. | The intro card shows (it can show over the welcome or the sign-in screen). "Welcome to Qariah" → "Get started" → "Sign in to sync your reading" → "Skip for now" → Listen. Android 13+ shows the notification permission dialog. Listen shows content in 10 s or less. | P0 | agent | `smoke/00-launch.yaml` | Stage 2 |
| UPG-07 | iPad, fresh install. Step through the intro card. | The "Next" / "Get Started" button sits inside the card, above the dots. It does not cover the welcome screen's "Get started" (PR #360, #351). | P1 | agent | — | Stage 2 |

### PLY — player

| ID | Steps | Pass when | Pri | Who | Maestro | When |
|---|---|---|---|---|---|---|
| PLY-01 | 1. Open a reciter. 2. Tap a surah. 3. Pause and play from the mini player 3 times. Check iOS 18 (`FloatingPlayer`), iOS 26 (`MiniPlayer` in the tab-bar accessory) and Android. | Audio starts in 3 s or less on Wi-Fi. The button follows each tap. The mini player shows the title and the reciter. It has no ✕. No "Still loading…" text shows (PR #417 removed it). | P0 | agent | — | Stage 2 |
| PLY-02 | 1. Tap the mini player. 2. Drag the seek bar to the middle. 3. Tap next, then previous. 4. Set "Playback Speed" to 1.5×. 5. Set "Sleep Timer" to 5 min. Read `dumpsys media_session` after each step. | The full player opens. The position jumps. Next and previous change the track. The session shows speed 1.5. After 5 min the state is paused or stopped. "Turn Off Timer" cancels a timer. | P1 | agent | — | Stage 2 |
| PLY-03 | Tap 3 different surahs in 2 s (`adb shell input tap`). Read `dumpsys media_session`. | Only the last surah plays. One media session only. The button shows Pause. The full player shows the last surah. | P0 | agent | — | Stage 2 |
| PLY-04 | 1. Play a surah. Pause it. 2. Force-quit. 3. Open the app. 4. Tap play in the mini player in the first second. | Audio starts in 3 s or less. The button shows Pause. The button never shows Pause with no sound (PR #425, PR #422, #218). | P0 | agent | iOS: the QP-07 case script (`scripts/iphone-device-test.sh QP-07`) | Stage 2 |
| PLY-06 | 1. Queue 3 or more surahs (surah ⋯ → "Add to Queue"). 2. Open the full player → the queue. 3. Tap the third row. 4. Tap the ✕ of a row that does not play. 5. Tap the ✕ of the row that plays. Then tap pause and play. 6. Make a queue of one track, and tap its ✕. | The queue lists the surahs in order. The queue marks the current row. The third surah plays. Every row shows a ✕ inside the screen (#258, fixed in Sprint 46). Step 4 removes that row only. Step 5 loads the next track, and pause and play respond. Step 6 closes the full player and the mini player (#237). | P1 | agent | `regression/player/queue-remove.yaml` (step 4: the ✕ of row 1 of a queue of two, the count falls from 2 to 1; since Pass D the current row has no ✕, so the flow no longer taps `queue-remove-0` and step 6 is not in it; written in Sprint 52, queued for Tier 2; on iOS with `scripts/iphone-device-test.sh` since Sprint 50, when the full player sheet stopped being one accessibility element; PASS on the test iPhone, 2026-10-22) | Stage 2 |
| PLY-07 | 1. Play a surah in Listen. 2. In the Mushaf, long-press a verse → "Play from Here". 3. Go back to Listen and play. | You hear one stream at a time. Each new play stops the other player. | P1 | agent | — | Stage 2 |
| PLY-08 | 1. Play a Zaynab Talha surah. 2. Open the full player's Quran text. 3. Do the same with another reciter. | Zaynab Talha: the verse highlight moves with the audio (RFC-019 local timings, PR #264). Other reciters: the text shows "Verse tracking unavailable" or no highlight, and the audio plays. | P1 | agent | — | Stage 2 |
| PLY-09 | 1. Collection → Playlists → make a playlist. 2. Add 2 surahs. 3. Play it. 4. Delete it. | The playlist plays both surahs in order. After the delete, Playlists does not list it. | P2 | agent | — | Stage 2 |
| PLY-10 | Full player: tap the repeat control until it shows each mode. Let a short surah end in each mode. | Repeat off: the next track plays. Repeat one: the same surah starts again. Repeat all: the queue starts again after the last track. | P2 | agent | — | Stage 2 |
| PLY-11 | From the full player's options: love the track, download it, and add it to a playlist. | Collection → Loved lists the track. Collection → Downloads lists it after the download ends. The playlist lists it. | P2 | agent | — | Stage 2 |
| PLY-12 | Agent (Android): read the audio-onset result of the boot gate (`qariah-boot-gate-verify`, Android step 7). Owner: play a surah on Wi-Fi, listen to the first 5 s, and let it play into the next surah. | Agent: no underrun cluster at the start. Owner: no stutter at the start, and no gap or stutter at the track change. | P2 | agent (Android), owner (a human ear) | — | Stage 2 |
| PLY-13 | 1. Browse → a surah → tap one reciter row (a queue of one). 2. Seek to the last seconds. 3. Play the reciter's last surah to its end. 4. Start "Quick Listen" with Play All, a user playlist, and a user playlist with one surah, and let each end. | Step 2: the next surah by the same reciter and rewayah starts and shows in the queue (#557), also with the screen locked; a surah the reciter lacks is skipped. Step 3: playback stops. Step 4: playback stops after the last item, also in the one-surah playlist (owner decision 2026-10-26). Offline, a next surah that would stream is not queued. | P1 | agent | — | Stage 2 |
| PLY-14 | Android release build. 1. `scripts/lab/return-stall-play.yaml` (Al-Mulk, Zaynab Talha). 2. Open the full player. 3. Home. 4. Wait until `dumpsys media_session` shows the next surah (about 7 min). 5. Open the app. | In 3 s the header and the verses show the new surah, and the verse highlight follows the audio. No crash in `logcat -b crash` (PR #748: the UI holds the queue in the background). | P1 | agent | — | Stage 2 |

### BGA — background audio and media controls

| ID | Steps | Pass when | Pri | Who | Maestro | When |
|---|---|---|---|---|---|---|
| BGA-01 | 1. Play a surah. 2. Go to the home screen for 2 min. 3. Lock the phone for 5 min. | The audio continues the whole time. | P0 | agent | — | Stage 2 |
| BGA-02 | 1. Play a surah. 2. Lock the phone. 3. Pause and play from the lock screen (iOS) or with `KEYCODE_MEDIA_PAUSE` and `KEYCODE_MEDIA_PLAY` (Android). On iOS, also tap skip if the lock screen shows it. 4. Open the app. | The card (Android: `dumpsys notification`) shows the surah, the reciter and the artwork. Each control acts on the audio. The in-app button shows the same state in 2 s or less. | P0 | agent | — | Stage 2 |
| BGA-03 | Android 13+ emulator (`qariah_pixel_7`, API 34). 1. Fresh install. 2. Deny the notification dialog. 3. Play, then go to the home screen. | The dialog shows at first launch. After the deny, the prompt "Allow notifications to play in the background" can show, with "Open Settings". The app does not crash. | P1 | agent | — | Stage 2 |
| BGA-04 | 1. Play with wired headphones or Bluetooth. 2. Pull the plug or turn off Bluetooth. 3. Press the headset play button. | The audio does not move to the loudspeaker without a pause. The result matches production on the same phone. The headset button toggles play and pause. | P1 | owner (a physical accessory) | — | Stage 2 |
| BGA-05 | 1. Set speed to 1.5×. 2. Play. 3. Get a phone call, then end it. 4. Use Siri or the Google Assistant. 5. Let an alarm ring. | The audio pauses for each interruption. After each one, the button shows the true state. A tap on play continues from the same point at 1.5×. | P1 | agent | — | Stage 2 |
| BGA-06 | 1. Play in Qariah. 2. Play audio in another app. 3. Play Qariah again. | The other app stops Qariah. Qariah then stops the other app. You never hear two streams (`interruptionMode: 'doNotMix'`). | P1 | agent | — | Stage 2 |

### MSH — Mushaf reader

| ID | Steps | Pass when | Pri | Who | Maestro | When |
|---|---|---|---|---|---|---|
| MSH-01 | 1. Mushaf tab → Al-Baqarah. 2. Swipe 10 pages forward and 10 back. | The page shows Arabic glyphs in 3 s or less. Each page shows its page number and its surah and juz labels. No label is cut off. | P0 | agent | `smoke/03-mushaf-open.yaml`, `regression/mushaf/mushaf-open-reader.yaml` | Stage 2 |
| MSH-02 | Settings → Mushaf Settings. Try each mode: Mushaf + Horizontal, Mushaf + Vertical, List + Horizontal, List + Vertical. In Mushaf view, try PAGE DESIGN Fullscreen and Book. | Each mode shows text and scrolls. The reader keeps the page when you change the mode. | P0 | agent | — | Stage 2 |
| MSH-03 | For each FONT (Madani 1405, Madani 1421, IndoPak, Mushaf 1440), open pages 1, 2, 50 and 604. | Each page shows full text with no box glyphs. Pages 1 and 2 use their special layout. | P1 | agent | — | Stage 2 |
| MSH-04 | 1. Settings → Mushaf Settings → REWAYAH → "Warsh 'an Nafi'". 2. Turn on "Show Differences". 3. Open Al-Fatihah and page 50. 4. Go back to Hafs. | The page shows Warsh text with tinted words and a legend. The verse numbers follow Warsh. Hafs text comes back. With IndoPak, the helper text says "IndoPak shows Hafs only. …" and Warsh moves the font to Madani 1421. | P0 | agent | — | Stage 2 |
| MSH-05 | In Warsh: 1. Long-press Al-Fatihah verse 7. 2. "Bookmark". 3. Share → "Share Link". 4. "Play from Here". | The sheet names the Warsh verse. Collection → Bookmarks shows the Warsh number. In dark mode, the link is `https://qariah.org/quran/1/7?rewayah=warsh&word=5`. In light mode, it starts with `?theme=light&` before `rewayah`. Play starts at that verse, or the app says why it cannot ("Can't start at this verse" or "Verse tracking unavailable"). | P1 | agent | — | Stage 2 |
| MSH-07 | 1. In the reader, tap the search button ("Search surahs"). Type 604 in "Search surahs, pages, or juz...". Then type 1. 2. Search a surah name. 3. With the reader open, run `xcrun simctl openurl booted 'qariah://mushaf?page=300'` or `adb shell am start -a android.intent.action.VIEW -d 'qariah://mushaf?page=300' com.qariah.app`. 4. Open `qariah://mushaf/310` in the same way. Then tap Back. | Each search opens the right page or surah. Step 3: the reader shows page 300. Step 4: the reader shows page 310. `/mushaf/<page>` is a real route since Pass B (Sprint 46, `app/mushaf/[page].tsx`); before, it opened the home tab. Back goes to the screen before the reader, with one reader in the stack (#281 and #282, fixed in Sprint 47). | P1 | agent | — | Stage 2 |
| MSH-08 | Hafs. 1. Long-press a verse → "Play from Here". 2. Use "Repeat". 3. Open the Mushaf player options and look at the reciter list. | The verse highlight follows the audio. The repeat plays the verse again. The list shows Zaynab Talha only, the one reciter with verse timings (known #36). | P1 | agent | — | Stage 2 |
| MSH-09 | In the reader, tap the page once. Then tap it again. Do it in Mushaf + Horizontal and in List + Vertical. | The first tap hides the reader controls and the status bar. The second tap shows them again. While the controls are hidden, the page still swipes or scrolls. | P2 | agent | — | Stage 2 |
| MSH-10 | Settings → Mushaf Settings → VIEW TYPE List. Turn "Translation" on. Open Al-Baqarah. Then turn "Translation" off. | On: list view shows a translation under each verse. Off: list view shows the Arabic only. | P2 | agent | — | Stage 2 |
| MSH-11 | 1. Turn on transliteration. 2. Mushaf Settings → "Arabic text only" (the first control) on. 3. Off. 4. Force-quit and reopen. 5. In the reader's Mushaf (page) view, open Mushaf Settings. Do it from the reader in List view, from the full player and from Settings; English and Arabic. | Step 2 hides the translation, transliteration and word by word. Step 3 brings back transliteration (the set from before), also after step 4. Step 5: the switch is on, disabled, with a line that says why (#680). | P1 | agent | — | Stage 2 |
| MSH-12 | iPhone, Release build. 1. In the reader, tap Play in the toolbar, then Play in "Playback Settings". 2. Stop. 3. Long-press a verse → "Play from Here" (the audio starts at once, with no sheet). 4. Pause. 5. Stop. Do steps 3–5 three times. | Step 3: the sheet closes, and the main window has one full-screen view (a second one is the verse sheet's Modal that stayed presented). Step 4: the button shows Play and the audio stops. Step 5: the toolbar shows Search, Play and Options. Before the fix, step 4 did nothing on 4487 and 4521 (5 of 5): the reader ignored every touch until a restart (#876). | P0 | agent | iOS: `scripts/iphone-device-test.sh MSH-12` (a case script). PASS on the test iPhone, 2026-11-12 | Stage 2 |

### ROT — rotation

Record a screen video for each turn. Count the bad frames (see the legend).

| ID | Steps | Pass when | Pri | Who | Maestro | When |
|---|---|---|---|---|---|---|
| ROT-01 | iPhone. Mushaf + Horizontal, page 50. Turn portrait → landscape → portrait 3 times. Wait 2 s between turns. Tap the page after each turn. Count the frames from the turn start to a stable live page in a 60 fps video. | 0 bad frames. The page number is 50 after each turn. The tap works at once. The live page is stable in 1.5 s or less (the native timeout), usually in 0.5 s or less. | P0 | agent | — | Stage 2 |
| ROT-02 | iPhone. Do ROT-01 in the other 3 modes and with each font. Use iOS 18.2 and iOS 26.5 simulators. | 0 bad frames, except known #264 (List and Vertical, landscape → portrait, 3–5 frames). List + Horizontal in landscape shows the text and keeps the page (#265, fixed in Sprint 46; before, it showed a grey page). Note: Maestro `setOrientation` does not turn the iPhone 17 Pro iOS 26.5 simulator (Sprint 46). | P1 | agent | — | Stage 2 |
| ROT-03 | 1. Turn the phone 5 times fast. Touch the page during a turn. 2. Turn the reader 20 times fast (Maestro `setOrientation` loop, or by hand). | The touch removes the cover at once. The live page shows in 1.5 s or less. No crash (QARIAHV2-3X, PR #468). After step 2, the page is the start page. | P1 | agent | — | Stage 2 |
| ROT-04 | iPad. Portrait page 50 → landscape → portrait. Then do it on page 2 and on page 51. | Landscape shows the spread with page 50. Back in portrait, the page is 50, not 49 (`pageForSpread`). Pages 2 and 51 also come back to the same page. 0 bad frames. | P0 | agent (iPad simulator) | — | Stage 2 |
| ROT-05 | Android phone. Do ROT-01. Then do it in List + Horizontal. | The page is the same after each turn. List + Horizontal in landscape shows the text (#265, fixed in Sprint 46). Known: a blank of about 0.4 s (#266). In landscape, no strip of the next page shows at the side, and no line start is cut after 5 swipes (#284, fixed by React Native 0.86 in Sprint 47; the camera hole can still cover a few letters, #349). No crash. | P1 | agent | — | Stage 2 |
| ROT-06 | Android tablet emulator (make a `pixel_tablet` AVD on the installed android-34 image). Do ROT-04. | The page stays the same after each turn. | P2 | agent | — | Stage 2 |
| ROT-07 | Turn the device on Listen, Settings, the full player and the first-run screens. Leave the reader in landscape. | These screens stay in portrait. The app goes back to portrait when you leave the reader. | P1 | agent | — | Stage 2 |

### AUTH — QF sign-in and sync

Use QF accounts of the build's environment: prelive on a sprint-branch beta, production on the RC. Accounts A and B are two different accounts.

> **WARNING:** On Android, sign out before you install a beta over a signed-in production install. Otherwise AUTH-01 gives a false pass: Settings shows "Signed in" with the old production tokens. Every QF call then fails, and the app signs out when the token expires (`services/auth/qfOAuth.ts`).

| ID | Steps | Pass when | Pri | Who | Maestro | When |
|---|---|---|---|---|---|---|
| AUTH-01 | Settings → "Sign in to Qariah" → "Sign in with Quran Foundation". Sign in with account A. | The browser sheet closes and the app opens again. ACCOUNT shows "Signed in" and the email. "Your data" shows. On iOS, the sheet goes back to the app and the sign-in completes (the #207 defect class). | P0 | agent (needs the QF test account) | — | Stage 2 |
| AUTH-02 | Force-quit. Open the app. Wait 1 min. | ACCOUNT still shows "Signed in". | P0 | agent (needs the QF test account) | — | Stage 2 |
| AUTH-03 | "Sign out" → "Sign out of Qariah?" → "Sign out". | ACCOUNT shows "Sign in to Qariah". Favorites, downloads, bookmarks and notes stay. (Android: the closed sheet title under the tab bar is known #267.) | P0 | agent (needs the QF test account) | — | Stage 2 |
| AUTH-04 | Sign in with account A again. Wait 1 min. On the RC, use an account with 51 or more QF notes (the notes list pages at 50, #255). | QF notes and reflections come back with no duplicate. On the RC, all notes come back (the count matches QF). No "Restore favorites" card shows when the restore was done before. | P0 | agent (needs the QF test account) | — | Stage 2 |
| AUTH-05 | 1. Signed in as A, add a note (it syncs). 2. Sign out. 3. Sign in as B. 4. Sign out. 5. Sign in as A. | After step 3: A's QF-linked notes and their Mushaf markers are gone. Local-only notes, bookmarks and the player data stay. B's QF notes, if any, come back. After step 5: A's notes come back (the local rewayah and creation time can differ, by design). | P0 | owner (a second real account) | — | Stage 2 |
| AUTH-06 | Two devices, account A. 1. Add a note on device 1. 2. Open the app on device 2. 3. Edit on device 1. 4. Delete on device 1. 5. Force-quit and open both. | Device 2 shows the note, then the edit. After the delete, neither device shows the note. It does not come back after the relaunch. | P1 | agent (needs the QF test account) | — | Stage 2 |
| AUTH-07 | **RC only** (on a beta the post goes to prelive, but the links point to quranreflect.com). 1. Long-press a verse → "Publish Reflection". 2. Open Collection → Reflections. 3. Edit it. 4. "Remove Reflection". 5. Repeat in Warsh on a split verse. | The reflection shows in Reflections and on QuranReflect. The edit replaces it (a new post; likes go, known #256). After the remove, QuranReflect does not show it. After a relaunch, the Warsh verse sheet shows "Edit Reflection" and no duplicate note shows (`e7bdfa16`). | P1 | agent (needs the QF test account) | — | Stage 2 |
| AUTH-08 | Signed in. Set the clock 2 h ahead (or wait 1 h). Add a note. | ACCOUNT still shows "Signed in". The note reaches QF. | P1 | agent (needs the QF test account) | — | Stage 2 |
| AUTH-09 | Signed in. 1. Turn on airplane mode. 2. Set the clock 2 h ahead. 3. Open the app and add a note. 4. Turn off airplane mode and open the app again. | ACCOUNT stays "Signed in" offline (M1). The note syncs in 1 min or less after the network comes back. | P1 | agent (needs the QF test account) | — | Stage 2 |
| AUTH-10 | **RC only** (the v1 restore keys on sha256(email); on a beta it passes only when the prelive account email is the v1 email). Account with v1 data, first sign-in on the device. Tap "Restore favorites". | The restore completes ("Restore complete"). Favorites show. "Your data" shows "Re-check Qariah v1 account". | P1 | none (owner decision, 2026-11-01: not needed; no v1 test file, and this case does not run) | — | Stage 2 |
| AUTH-11 | "Your data" → "Export my data". Then "Import from file" with that file. | "Export ready" shows and the share sheet has the file. "Import complete" shows. No item shows two times. | P2 | agent (needs the QF test account) | — | Stage 2 |
| AUTH-12 | 1. Start a sign-in and cancel the browser sheet. 2. On a fresh install, sign in from the first-run sign-in screen. | Step 1: the app shows the sign-in screen again, with no error loop. Step 2: the first-run screens end on Listen, signed in. | P1 | agent (needs the QF test account) | — | Stage 2 |
| AUTH-13 | **Retired 2026-11-14 (owner).** PR #699 (SEM-S3) is reverted: the sign-in asks for the full scope list again, as production 3.2.3 does, so the shorter consent screen has nothing left to test. The id stays reserved. | — | — | — | — | — |

### VRS, RFL — verse actions and reflections

| ID | Steps | Pass when | Pri | Who | Maestro | When |
|---|---|---|---|---|---|---|
| VRS-01 | Long-press a verse, signed in. Then long-press a verse that has similar verses (for example Al-Baqarah 2:2). | The sheet shows "Play from Here", "Repeat", "Bookmark", "Add Personal Note", "Publish Reflection", "Translation", "Tafseer", "Theme", "Community Reflections", Copy and Share. The second verse also shows "Similar Verses". The sheet does NOT show "Highlight" or "Word by Word" (flags off). | P0 | agent (needs the QF test account) | — | Stage 2 |
| VRS-02 | 1. "Bookmark" a verse. 2. Open Collection → Bookmarks → the item. 3. "Remove Bookmark". | The verse gets a teal tint. Bookmarks lists it. The tap opens the reader at that verse. After the remove, the tint and the list item go. | P0 | agent | — | Stage 2 |
| VRS-03 | "Add Personal Note" → save. Then "Edit Personal Note". Then remove it. | Collection → Personal Notes shows the note, then the edit. After the remove, the note is gone. | P1 | agent | — | Stage 2 |
| VRS-04 | Share → "Share as Text", "Share as Image", "Share Link". Also Copy. | Each opens the share sheet with the verse. The text has the Arabic, the translation and the verse reference. Copy puts the same text on the clipboard. | P1 | agent | — | Stage 2 |
| VRS-05 | Open "Translation", "Tafseer", "Similar Verses" and "Shared Phrases". Drag-select 3 verses → "Play Selection". | Each screen shows content (Saheeh International by default). The selection plays the 3 verses. | P2 | agent (not yet run: the time limit of the pass) | — | Stage 2 |
| RFL-01 | Settings → Mushaf Settings. Find "Community Reflections". | The switch sits after "Thematic Highlighting". The help text is "Show community reflections under each ayah in list view". No "Learn more about QuranReflect" link. | P1 | agent | — | Stage 2 |
| RFL-02 | **RC only** (a beta reads reflections from apis-prelive, so an absent card is a false fail). List view, switch ON. Scroll Al-Baqarah. Tap "View N more". Turn the switch OFF. | A reflection card shows under the Arabic line of verses that have reflections. The link opens QuranReflect in the browser (home feed, known #99). OFF hides every card. | P1 | agent | — | Stage 2 |
| RFL-03 | **RC only** (on a beta, "No reflections yet" is a false pass). Long-press a verse → "Community Reflections". Then do it for a verse with none. Then do it offline. | The popup lists reflections, with no Arabic verse and no "View all" footer. An empty verse shows "No reflections yet". Offline: no crash. | P1 | agent | — | Stage 2 |

### FLG — hidden features

| ID | Steps | Pass when | Pri | Who | Maestro | When |
|---|---|---|---|---|---|---|
| FLG-01 | Visit each tab, a reciter profile, the full player, the verse sheet and Search → Browse All → filter. | No Adhkar row or screen. No "Uploads" card in Collection and no Uploads tab on a profile. No ambient-sounds control in the full player. The filter sheet "Filter Qariahs" shows "Rewayat Types" and no "Recitation Styles". No DEVELOPER section in Settings. iOS shows no notification prompt at launch. After the first completed play, the Qariah card "Notifications from Qariah" lists the five notification types (NTF-08, NTF-11): only for the `notify` arm; never for a holdout user. iOS: "Allow" and "Not now", only while the permission is not asked yet; "Not now" does not ask again. Android 13+ shows one system prompt at the first launch (the notification permission of the media notification, which the local notifications also use); the Android card asks for nothing ("Choose notifications" and "OK"), and it shows only while the notifications are on. | P0 | agent | `regression/collection/collection-grid.yaml` (Collection cards) | Stage 2 |
| FLG-02 | Take screenshots of the same screens on production and on the build under test: Listen, Collection, Settings, Mushaf Settings, verse sheet, full player, reciter profile. Compare them. | Each difference is an expected visible change. A release test plan lists them. A sprint has no release test plan: then each difference must trace to a story or an adopted PR in the sprint plan. Any other new control is an upstream leak: report it. | P0 | agent (Android), agent (iOS: needs the store account) | — | Stage 2 |

### LST, RCP, SRC, DLD — Listen, reciter profile, search and downloads

QP-03 covers the Listen rows. QP-04 covers the single-rewayah profile.

| ID | Steps | Pass when | Pri | Who | Maestro | When |
|---|---|---|---|---|---|---|
| LST-02 | "Browse by" → Qariahs, then Surahs, then Shuffle. | Qariahs opens the reciter grid. Surahs opens the surah list. Shuffle plays a recitation in 5 s or less. Android shows a toast. iOS shows nothing (known #220). | P1 | agent | — | Stage 2 |
| LST-03 | Tap a "Browse by Rewaya" card (for example Warsh). Go back. Tap a "Browse by Country" card (for example Algeria). | Each card opens a reciter list. The list length matches the count on its card. | P1 | agent | — | Stage 2 |
| LST-04 | Search → Browse All → filter → Warsh → Apply. Then Reset. | Browse All lists reciters. After Apply, only Warsh reciters show. Reset shows all again. | P1 | agent | `regression/search/browse-all.yaml` | Stage 2 |
| LST-05 | "Browse by" → Surahs. Tap "Asc", "Desc" and "Rev". Tap the view button. Force-quit, then open the screen again. Tap a surah. | Asc lists Al-Fatihah first. Desc lists An-Nas first. Rev lists Al-Alaq first (revelation order). The view changes between cards and a list. The sort and the view stay after the relaunch. The surah tap follows Settings → "Reciter Choice": a reciter sheet, the reciter list, or a play. | P2 | agent | — | Stage 2 |
| LST-06 | Listen → the "Newly Added Recitations" row (Sprint 48; the second row, after "Continue Listening"). Scroll the row to its end. Tap a card that shows an ayah range (for example "Al-Baqarah", "ayahs 1–69"). Open the full player's Quran text at once, before the audio moves on. Then tap a card with no range. | The row shows recitation cards, not reciter cards: the surah, the reciter, and the ayah range of a partial recitation. The row holds the recitations added in the last 30 days (the newest 10 when there are fewer), newest first. It has at most 20 cards, and at most 3 cards for each reciter. A tap plays that recitation: the mini player names the surah and the reciter, and the full player opens. For a partial recitation, the full player shows "… • Ayahs 1–69", and the ayah list starts at the first ayah of the range (2:1), not at the start of the surah. A complete recitation plays from the start. | P1 | agent | `regression/listen/newly-added.yaml` (the cards, the tap and the mini player; Android: the full player and its range text; not the ayah list start) | Stage 2 |
| LST-07 | Listen → Browse by → Surahs → Al-Mulk (a surah with partial recitations). | The rows with no ayah range (complete) come first; the rows with "ayahs N–M" come after; each group keeps its order (#532). | P2 | agent | — | Stage 2 |
| LST-08 | iPad (base iPad and iPad Pro 13-inch), portrait and landscape: Listen → "Browse by Country" → Egypt; Search → Browse All. | Every column of the reciter grid is on screen, and no card is cut at the right edge: Egypt shows all its Qariahs (#384). | P1 | agent (iPad simulator) | — | Stage 2 |
| LST-09 | Listen → the "Follow Along" row (#847; after "Continue Listening", before "Newly Added Recitations"). Tap a card. Once in Arabic. While fewer than 3 qariahs have follow-along (the live catalog on 2026-11-12: only Zaynab Talha), use a `--lab` build with `EXPO_PUBLIC_FOLLOW_ALONG_PREVIEW` (`<rewayahId>:<surah>,<surah>;…`). | The row shows only when 3 or more qariahs have follow-along. It shows recitation cards (surah, qariah), one card for each qariah, at most 10; each card is a surah that the player can follow along. A tap plays that recitation and the full player opens. The title is "Follow Along" (`home:home.followAlong`, also in Arabic); the qariah line of each card is the secondary text color. | P1 | agent | — | Stage 2 |
| RCP-07 | Open a qariah profile with follow-along on some surahs (for example Zaynab Talha: all 114), and one with none. Open the profile search. Once in Arabic. | Each surah with follow-along shows the "Follow Along" chip after the Makkah/Madinah chip; a surah with none shows no chip; a qariah with no follow-along shows no chip at all (#847). TalkBack and VoiceOver read "Follow Along" in the row label. | P1 | agent | — | Stage 2 |
| RCP-02 | Open a reciter with 2 or more rewayat (for example Saima Yaqoob, 5). Change tabs. | Each tab shows its surah list. | P1 | agent | — | Stage 2 |
| RCP-03 | Tap the star. Force-quit and open the app. | The star turns gold. Collection → Qariahs counts it, after the relaunch too. | P1 | agent | — | Stage 2 |
| RCP-04 | 1. Tap the download button ("Download all surahs") on a reciter with few surahs. 2. On a second reciter, start it and tap again. 3. Start it on a third reciter and go back. 4. Turn on airplane mode and play the step 1 surahs. | Step 1: a percent shows, then "Download Complete" and a check mark. Step 2: "Download Stopped" with the count. Step 3: the batch stops with no alert. Step 4: all finished surahs play offline. | P1 | agent | — | Stage 2 |
| RCP-05 | Open a reciter profile that shows a country and translations. | The info chips show the country and each translation. A tap on a chip does not crash the app. | P2 | agent | — | Stage 2 |
| RCP-06 | iPad Pro 13-inch, portrait and landscape, English and Arabic: open a single- and a multi-rewayah profile; select tab 2 and rotate. | "More options" and the surah names are on screen (#354); the same tab stays after the turn. | P1 | agent (iPad simulator) | — | Stage 2 |
| SRC-01 | Search tab → "Search surahs or qariahs" → type `baqara`. With the keyboard still open, tap the result. | Al-Baqarah shows with "Hafs". One tap opens it (Bayaan #298). | P1 | agent | `regression/search/search-results.yaml` | Stage 2 |
| SRC-02 | Search a reciter name (for example `Zaynab`). Tap the result. | The reciter profile opens. | P2 | agent | — | Stage 2 |
| SRC-03 | Tap a curated playlist card (for example "Stories of the Prophets"). | The tap opens or plays the playlist. No crash. The flow stays `wip` until a `testID` and a confirmed target exist (`.maestro/README.md`). | P2 | agent | `regression/search/system-playlist.yaml` (`wip`) | Stage 2 |
| SRC-04 | 1. Search → "Evening Serenity" (a curated playlist). 2. Look at a surah row. 3. Tap Al-Mulk. 4. Back. 5. Tap Play All. Once in Arabic. | Rows show a chevron (mirrored in Arabic), no "Play" and no "with <reciter>". Step 3 opens the reciter list of Al-Mulk, complete recitations first (#555, #532), with a title and a back button on iOS 26. Back returns to the playlist. Play All still plays. | P1 | agent | — | Stage 2 |
| DLD-01 | 1. Surah ⋯ → "Download". 2. Open Collection → Downloads. 3. Turn on airplane mode (Android: `cmd connectivity airplane-mode enable`). Play the surah and seek. | The surah options show "Downloading N%", then "Downloaded". Downloads lists it. It plays and seeks offline. | P0 | agent | — | Stage 2 |
| DLD-02 | Remove one download. Then Settings → Storage → "Remove all downloads". | Each removal deletes the item. The Storage numbers go down. "All downloads have been removed." shows. | P1 | agent | — | Stage 2 |
| DLD-03 | Settings → Translations & Tafaseer. Start a translation download. Start a second one at once. | The second shows "Please wait until the current download completes before starting another." The first completes. | P1 | agent | — | Stage 2 |
| DLD-04 | Collection → Downloads. Open one reciter's downloads. | The list shows only that reciter's downloaded surahs. Each one plays. | P2 | agent | — | Stage 2 |

### LNK, SET — links and Settings

| ID | Steps | Pass when | Pri | Who | Maestro | When |
|---|---|---|---|---|---|---|
| LNK-01 | Share a reciter, a surah and a verse. Open each link from Notes or Messages. | Links start with `https://qariah.org/` (PR #515), for example `https://qariah.org/reciter/<slug>`. Each opens the app when the `.well-known` files are live, and otherwise the browser at qariah.org (#516). | P1 | agent | The reciter link opened the app on the test iPhone, 2026-11-01 | Stage 2 |
| LNK-02 | With the app closed, open each link: `qariah://mushaf?page=50`, `qariah://reciter/zaynab-talha/1`, `qariah://player`, `qariah://quran/18?ayah=10`, `qariah://mushaf/50` and `qariah://quran/2/255`. Use `xcrun simctl openurl booted '<url>'` or `adb shell am start -a android.intent.action.VIEW -d '<url>' com.qariah.app`. After each cold open into the reader, look for the back control and the tab bar (iOS), or press Back (Android). Then do it again with the app open on Listen, and again with the Mushaf reader open. Use a release build: on a debug (dev client) build, a cold link opens the dev launcher, and the link is lost. | `?page=50` opens Mushaf page 50. The reciter link plays Al-Fatihah by Zaynab Talha and opens her profile. `qariah://player` opens the Listen tab and expands the full player one time (`app/player.tsx`). `/quran/18?ayah=10` opens the reader at page 294, the page of 18:10 (`app/quran/[surah].tsx`). `/mushaf/50` opens page 50 (`app/mushaf/[page].tsx`). Pass B (Sprint 46) made these three routes real; before, they opened the home tab. `/quran/2/255` (the ayah in the path, not in `?ayah=`) opens the home tab: `app/quran/[surah]/[ayah].tsx` is still an upstream stub for App Link verification, by design. Cold and warm opens give the same result. After a cold open into the reader, the reader opens over the tabs: iOS shows the back chevron, and the chevron (iOS) or Back (Android) shows the Listen tab (upstream #372, TECH_DEBT #283). With a reader open, a link turns the open reader (LNK-04, LNK-05). | P1 | agent | — | Stage 2 |
| LNK-04 | Open the reader at page 50. Run `qariah://mushaf?page=100` (`adb shell am start …` or `xcrun simctl openurl booted …`). Swipe to page 102, then run `qariah://mushaf?page=100` again. Then run `qariah://quran/86`. | The open reader turns to page 100, and to page 100 again after the swipe (a second link to the same page works). `qariah://quran/86` turns it to page 591, and the header names At-Tariq, not Al-A'la (TECH_DEBT #281, `78ad0959`). No second reader opens. | P1 | agent | — | Stage 2 |
| LNK-05 | Open the reader from the Listen tab at page 50. Run `qariah://mushaf/60`, then `qariah://quran/18?ayah=10`. Then tap Back (Android) or the back chevron (iOS). | Each link turns the open reader (page 60, then page 294). Back shows the Listen tab: there is one reader in the stack (`router.dismissTo`, TECH_DEBT #282). The ContinueReading widget does the same (WID-03). | P1 | agent | — | Stage 2 |
| LNK-06 | With the `adhkar` flag off (the shipped value), open `qariah://adhkar-playing` and `qariah://adhkar`, cold and then with the app open on Listen. | The app shows the Listen tab (or the screen before the link) after one frame. No adhkar screen shows, no audio starts, and no crash (Sprint 47 Task 10, the adhkar route gate). | P1 | agent | — | Stage 2 |
| LNK-07 | 1. Read the beta IPA: `unzip -p Qariah.ipa 'Payload/*.app/Info.plist' \| plutil -p -`. 2. With the production app and the beta on one iPhone: share an audio file to "Qariah Beta", tap a beta widget, sign in on the beta, open `qariah://player`. | Step 1: the URL types are `qariah-beta` and `exp+qariah-beta` only (no `com.qariah.app`). Step 2: the share and the widget open the beta; sign-in returns to the beta; `qariah://` opens the production app (#342). | P1 | agent (step 1), agent (step 2: needs the store account and the QF test account) | — | RC |
| SET-01 | Open Settings. Scroll to the end. | Sections: ACCOUNT, APPEARANCE, QURAN, AUDIO & PLAYBACK (Android also shows "Background Playback"), APP & DATA, FEEDBACK, ABOUT QARIAH, PRIVACY. APP & DATA shows Language, Notifications and Storage (Sprint 48). The Notifications row is hidden for a holdout user, and while the arm is not known (NTF-07). No DEVELOPER section. Mushaf Settings opens. | P0 | agent | `regression/settings/settings-subscreens.yaml` (Android and iOS since Sprint 46, #259); `regression/settings/notifications.yaml` (the Notifications row) | Stage 2 |
| SET-02 | APPEARANCE → Dark, then Light, then Auto. Change the system theme. | Dark makes the app dark. Light makes it light (upstream fix `21cdef93`). Auto follows the system. | P1 | agent | `regression/settings/theme.yaml` | Stage 2 |
| SET-03 | Turn "Share anonymous usage data" OFF. Force-quit and open the app. | The switch is still OFF. | P1 | agent | — | Stage 2 |
| SET-04 | Tap "Copy debug ID". Then "Help & Support". | "Debug ID copied" shows. The mail draft has the debug ID block in the body. | P2 | agent | — | Stage 2 |
| SET-05 | Open About Qariah, Credits, What's New, Terms of Service, Privacy Policy, Write a Review, Feature Requests. | About shows the version and the build number under test. What's New shows the newest entry of `data/changelog.json`. In the Arabic UI, its highlights and its New Features, Improvements and Bug Fixes lines are in Arabic (review pack section Q, TECH_DEBT #325, resolved 2026-11-08); in the English UI they are the English of the file. Each page or link opens. No crash. | P2 | agent (not yet run: the time limit of the pass) | — | Stage 2 |
| SET-06 | Settings → Translations & Tafaseer. Under Translations, make a second downloaded translation the active one. Under Tafaseer, download a tafseer and make it the active one. Then delete one translation ("Delete Translation" → "Delete"). | ACTIVE TRANSLATION and ACTIVE TAFSEER show the new choices. The verse "Translation" and "Tafseer" screens use them. The deleted translation is no longer downloaded. | P2 | agent | — | Stage 2 |
| SET-07 | Settings → "Default Qariah". Choose a qariah. Then open "Qariah Choice". Force-quit and open the app. | The "Default Qariah" row shows the chosen qariah after the relaunch. "Qariah Choice" opens with no crash. | P2 | agent | — | Stage 2 |
| SET-08 | Android. Settings → Lite mode. Choose On. Force-quit and open the app. Play a surah and open the full player. Tap "Show text". Then choose Automatic, and force-quit and open the app again. | The row shows "Now: Automatic (on for this phone)" on a phone with less than 3 GB of RAM or no 64-bit ABI (the A10s), and "Now: Automatic (off for this phone)" on others (the Pixel 3). The chooser has Automatic, On and Off. After the relaunch the row shows "Now: On", and the full player shows the Lite card ("Lite mode hides the verse text…") until "Show text" shows the verse text. The choice applies only at the next launch (PR #704). iOS has no Lite row. | P1 | agent | `regression/settings/lite-mode.yaml` (tag `android-only`) | Stage 2 |

### WID — native widgets, Live Activity and App Shortcuts

Upstream Pass B (Sprint 46) added these surfaces. Qariah ships a core set only, from `config/nativeWidgets.config.js` (owner decision O5):

- Android: ContinueListening, ContinueReading, QuickSurah and AyahOfTheDay.
- iOS: the same four, plus LiveActivity and PlaybackControl.

The other upstream widgets stay in the code and compile out. The iOS widget extension needs iOS 17 or later, so an iPhone on iOS 16.4–16.x has no widgets. To add a widget on Android, touch and hold the home screen → Widgets → Qariah. On iOS, touch and hold the home screen → Edit → Add Widget → Qariah. A widget tap opens the app through a link route (LNK-02): ContinueListening `qariah://player`, ContinueReading `qariah://mushaf/<page>`, AyahOfTheDay `qariah://quran/<surah>?ayah=<n>`.

| ID | Steps | Pass when | Pri | Who | Maestro | When |
|---|---|---|---|---|---|---|
| WID-01 | Open the widget picker. Android: also run `adb shell dumpsys appwidget`. iOS: open the Qariah page of the widget gallery. | Android: the picker lists exactly 4 Qariah widgets: "Ayah of the Day", "Continue Listening", "Continue Reading", "Quick Surah". `dumpsys appwidget` shows 4 Qariah providers. iOS: the gallery shows "Qariah" with the same 4 kinds only (10 sizes in all). No other upstream widget shows, for example Pinned Reciter, Tasbeeh, Recently Played, Bedtime, Adhkar or "Bayaan Now". | P0 | agent | — | Stage 2 |
| WID-02 | Play a surah and open the Mushaf once, so that the widgets have data. Add each of the 4 widgets in each size. | Each widget shows the Qariah Q mark, and the name "Qariah" where the widget shows a name. No widget shows the Bayaan mark or the word "Bayaan". The surah artwork shows. | P0 | agent | — | Stage 2 |
| WID-03 | With the app stopped, tap each widget. Then do it again with the app open. On ContinueListening, tap the body, not the play button. On QuickSurah, tap play. | ContinueListening opens the Listen tab and expands the full player one time. ContinueReading opens the reader at the last Mushaf page. QuickSurah plays its surah within 10 s, also when the app was stopped. It does not have to open the app: on iOS it plays in the background, with the app in the background or stopped (TECH_DEBT #374, owner decision 2026-10-26). AyahOfTheDay opens the reader at the page of its ayah. After a cold open into the reader, Back (Android) or the back chevron (iOS) shows the Listen tab (#283). With a reader open, ContinueReading turns that reader; it does not push a second one (#282). | P1 | agent | — | Stage 2 |
| WID-04 | 1. In the app, play a surah, seek to 2:00, and pause. 2. Force-quit the app. 3. Tap play on the ContinueListening widget. Agent (Android): read the position in `dumpsys media_session`. 4. Tap pause on the widget. | Step 3: the track plays from 2:00, or within 10 s of it. The widget button follows each tap (#285, fixed in Sprint 47; WID-10 runs the race that caused it). | P1 | agent (not yet run: the time limit of the pass; the iPhone add-widget method is proved) | — | Stage 2 |
| WID-05 | Add ContinueListening and ContinueReading. In the app, play a different surah, and open a different Mushaf page. Go back to the home screen. | The widgets show the new surah, the reciter and the new page. | P1 | agent (not yet run: the time limit of the pass; the iPhone add-widget method is proved) | — | Stage 2 |
| WID-06 | iOS, an iPhone with a Dynamic Island. 1. Play a surah. 2. Go to the home screen. 3. Touch and hold the Dynamic Island. 4. Lock the phone. Tap the activity on the lock screen, and unlock. 5. Stop the playback: remove the only track from the queue (PLY-06 step 6). | While the audio plays, the Dynamic Island shows the Qariah activity with the surah art (the compact view). Step 3 shows the expanded view. The lock screen shows the Qariah activity. The tap in step 4 opens the Listen tab with the full player (`qariah://player`). After step 5, the activity goes from the lock screen and from the Dynamic Island. | P1 | agent | — | Stage 2 |
| WID-07 | iOS 18 or later. Control Center → add a control → Qariah → "Play or Pause". Use it while the audio plays. Then force-quit the app and use it again. | The control shows "Qariah", and "Playing" or "Paused". Each tap pauses or plays the audio. After the force-quit, a tap does not crash the app; record what it does. | P2 | agent | — | Stage 2 |
| WID-08 | iOS. An iPhone with the TestFlight beta (`com.qariah.app.beta`) and the App Store app. Add the ContinueListening and ContinueReading widgets of the beta. Play a surah and open a Mushaf page in the beta only. Tap each beta widget. | The beta widgets show the beta app's surah and page, not the data of the App Store app (each app has its own App Group, `group.<bundle id>`). A tap opens the beta app. Android has no such case: the beta and production share `com.qariah.app`. | P2 | agent (needs the store account) | — | Stage 2 |
| WID-09 | **Retired 2026-11-11.** The App Shortcuts changed (Continue listening, Continue reading, Search, Play Surah, Pause): see SC-01 and SC-13. Do not give this id to another case. | — | — | — | — | — |
| WID-10 | Android emulator, release build (the Pixel 3 is too slow to open this race). 1. In the app, play a surah, seek to 6:00 or later, and pause. Force-stop the app (`adb shell am force-stop com.qariah.app`). 2. Tap the ContinueListening widget body. While the app opens, go to the home screen at once, before the saved position shows. 3. Force-stop the app again. 4. Tap play on the widget. Read the position in `adb shell dumpsys media_session`. Do steps 2–4 two times. | Step 4: the track plays from the saved position (within 10 s), not from 0:00, each time (TECH_DEBT #285: `isRestoreSeekPending()` keeps the position while the restore seek runs; the widget command plays the held source). A cold widget tap can wait about 3 s before the app opens (#300). | P1 | agent (Android) | — | Stage 2 |
| WID-11 | 1. App language Arabic on an English device. 2. Look at Continue Listening, Continue Reading, Quick Surah and Ayah of the Day (small and medium). 3. Set the app language to "System default". | Step 2: Arabic names, Arabic-Indic digits, and Ayah of the Day shows Quran text (the widget fonts are in the build). Step 3: the widgets follow the device language (#357). iOS small and medium sizes render content, not a grey box (#353). | P1 | agent | — | Stage 2 |

### SC — app shortcuts (iOS App Shortcuts, Android app shortcuts)

Owner request and approval 2026-11-11 (proposal https://claude.ai/artifact/BBg2cj1gbVhppCLoLronFM; code
`services/shortcuts/appShortcuts.ts`). iOS shows "Continue listening", "Continue reading" and "Search" next to Qariah
in Spotlight, then "Play Surah" and "Pause" in the Shortcuts app and for Siri. Android shows the same three when you
long-press the app icon. The labels are English on both platforms, also on an Arabic device (TECH_DEBT row 305).
A fresh subagent wrote these cases from the design, not from the code (2026-11-11).

- Android: each shortcut opens `qariah://continue-listening`, `qariah://continue-reading` or `qariah://search`.
- iOS: each shortcut opens the app and queues the widget command `openShortcut`. The app runs it when its player and
  session are ready.
- Release builds only: a debug build sends a cold link to the dev launcher (S47).
- These results fail any case at once: a crash, a blank screen or an unmatched-route screen (also after Back), two
  audio streams, "Bayaan" text. "From the saved position" means within 10 s of it (WID-04).

Agent tools for this area:

- Android shortcut list: `adb shell dumpsys shortcut`, then read the `com.qariah.app` package.
- Android launcher path by command: `adb shell am start -a android.intent.action.VIEW -d 'qariah://continue-listening' -f 0x10008000 com.qariah.app`.
  `0x10008000` is `FLAG_ACTIVITY_NEW_TASK | FLAG_ACTIVITY_CLEAR_TASK`, the flags that Android adds to a static
  shortcut. Without `-f` the link goes to the running activity, which does not test the launcher path.
- Android launcher path by hand: `uiautomator dump` for the bounds of the Qariah icon, `input swipe <x> <y> <x> <y> 1200`,
  dump again, tap the label. Do each case at least once this way on the Pixel 3.
- iOS Spotlight: the home screen (`POST /wda/pressButton {name:"home"}`), swipe down from the middle, type `Qariah`,
  read `scripts/iphone.sh tree`, tap by text (WebDriverAgent drives SpringBoard). iOS Shortcuts app:
  `xcrun devicectl device process launch --device <udid> com.apple.shortcuts`, then the driver. Siri text:
  `POST /session/<id>/wda/siri/activate {"text":"Continue Qariah"}`.

| ID | Steps | Pass when | Pri | Who | Maestro | When |
|---|---|---|---|---|---|---|
| SC-01 | iOS, the test iPhone, a release build that was opened once. 1. Spotlight from the home screen: type `Qariah`. 2. Read the buttons of the Qariah result. 3. The Shortcuts app → Qariah. | Spotlight shows "Continue listening", "Continue reading" and "Search", in this order. No "Al-Fatihah", "Al-Baqarah", "Ali 'Imran" or "Resume" button. The Shortcuts app shows "Continue listening", "Continue reading", "Search" and "Pause" first, then a Play tile for each suggested surah (iOS shows the "Play Surah" shortcut this way, one tile for each value of its parameter). No "Resume" tile. No "Bayaan" text. Each button and tile has an icon, and the driver can reach it. | P1 | agent | — | Stage 2 |
| SC-02 | Android: the Pixel 3 (Pixel launcher) and the Galaxy A10s (One UI). A release build. 1. `dumpsys shortcut`. 2. Long-press the Qariah icon on the home screen, then in the app drawer. 3. Drag "Continue reading" to the home screen, and tap the pinned shortcut. | Step 1: 3 manifest shortcuts, rank 0, 1, 2 in the order listening, reading, search; each intent is `android.intent.action.VIEW` with its `qariah://` link. Step 2: the menu shows "Continue listening", "Continue reading" and "Search", each with an icon, and no other app action. No "Bayaan" text. Step 3: the pinned shortcut acts as in SC-09. | P1 | agent | — | Stage 2 |
| SC-03 | Android and iOS: the Pixel 3 and the test iPhone. History: play Al-Mulk by Zaynab Talha, seek to 2:00, pause, go to Settings, force-quit. 1. Check that the process is gone. 2. Run "Continue listening" (Android: the long-press menu; iOS: Spotlight). 3. Wait 10 s and read the state. 4. Close the full player, tap the Collection tab. 5. Do steps 1–4 again (Android: `am start … -f 0x10008000`; iOS: the Shortcuts app tile). | The splash ends. The full player shows Al-Mulk by Zaynab Talha, and it plays from 2:00 (within 10 s). Android: one Qariah session with `state=3`. iOS: the button shows Pause and `player-progress` moves. The track is the one on the widget and the "Continue Listening" row. After you close the player, the mini player shows the track, and the tab tap works. | P0 | agent | — | Stage 2 |
| SC-04 | Android and iOS: the emulator `qariah_pixel_7` release build (it opens restore races, S47), the Pixel 3, the test iPhone. History: play Al-Mulk, seek to 6:00, pause; open the reader at page 50 from Listen and leave it open; force-quit. 1. Run "Continue listening". 2. Wait 5 s after the audio plays. 3. Close the full player. 4. Back. Do it three times on the emulator. | Each run: the audio plays from 6:00, never from 0:00 (the #285 class). The full player stays on top after the reader restore ends. At most one reader is open. Back shows the Listen tab, never a second reader (#282, #283). | P1 | agent | — | Stage 2 |
| SC-05 | Android and iOS, from the background each time. (a) A Newly Added card with an ayah range, paused in the middle. (b) A user playlist of 3 surahs, paused in track 2; let track 2 end. (c) A downloaded surah paused at 1:00, force-quit, airplane mode on. (d) A surah that is not downloaded, airplane mode on. (c) and (d) are weekly only (rule R8). | (a) The same recitation continues, and the full player shows "… • Ayahs 1–69". (b) Track 2 continues, and track 3 plays next. (c) It plays offline from 1:00. (d) The full player shows the result of a play tap offline (EDG-03). No crash, no spinner that stays. | P1 | agent | — | Stage 2 |
| SC-06 | Android and iOS. (a) Fresh install: first-run screens to Listen, Home, "Continue listening"; force-quit, run it again. (b) Fresh install, never opened: run "Continue listening"; on other fresh installs, "Continue reading" and "Search" once each. | (a) The Listen tab shows, and nothing plays (no Android session, no iOS mini player, no empty player sheet). (b) The first-run screens show one time (UPG-06); after "Skip for now", Listen shows, nothing plays, no crash. Record where "Continue reading" and "Search" go after the first-run screens. | P1 | agent | — | Stage 2 |
| SC-07 | Android and iOS. A track paused at 2:00. Start states: (a) the background on Settings; (b) Listen with a surah ⋯ sheet open; (c) the full player open; (d) the reader at page 50 with the verse actions sheet open. Go Home and run "Continue listening". Android: by the menu, by `am start … -f 0x10008000`, and by `am start` with no `-f`. iOS: Spotlight. Then close the player, tap a tab and a list row. | Each state: the full player shows on top and plays from 2:00. An open sheet closes. (c) the same player stays, no second sheet. (d) record whether the reader stays under the player; at most one reader; Back works as in LNK-05. After you close the player every tap works. Android launcher path: no first-run screens; a splash, if any, ends in 3 s or less. | P1 | agent | — | Stage 2 |
| SC-08 | Android and iOS. (a) Play Al-Mulk; at 3:00 go Home and run "Continue listening". (b) Reader: long-press a verse → "Play from Here"; Home; run it. (c) Android: (a) again by the long-press menu, so the activity starts again. Read the position every 0.5 s around the tap (`dumpsys media_session`, `player-progress`). | (a) and (c): the audio does not stop, the position does not jump back, the command does not pause it. One stream, one session; the full player shows. (b) Only one stream plays after the command (PLY-07); record which. | P1 | agent | — | Stage 2 |
| SC-09 | Android and iOS. The ContinueReading widget added. History: the reader in Hafs at page 50, swipe to 52, close it, Home. 1. Read the widget's page. 2. Force-quit; run "Continue reading" (Android: menu, then `am start … -f 0x10008000`; iOS: Spotlight, then the Shortcuts app). 3. Back. 4. Run it from the background on Listen. 5. Run it from the background with the full player open and audio playing. 6. Fresh install, first-run done, no reader opened: run it. 7. REWAYAH "Warsh 'an Nafi'": open a page, close the reader, Home, run it. | Steps 2 and 4: the reader shows page 52 (the widget's page) with Arabic text in 3 s or less. Step 3 shows Listen (#283). Step 5: the reader is on top, the audio continues, the mini player shows. Step 6: page 1, Al-Fatihah. Step 7: the same Warsh page with Warsh text. Another page than the widget's is a defect: record both. | P0 | agent | — | Stage 2 |
| SC-10 | Android and iOS. (a) Cold: the reader at page 50 from Listen left open, force-quit, "Continue reading"; three times on the emulator release build. (b) The reader at page 50 from Collection → Bookmarks, Home, run it. (c) (b) with the verse actions sheet open. Back after each part. | One reader shows page 50 each time; no second reader opens. Back shows the screen before the reader: (a) Listen, (b) and (c) Bookmarks, never an older reader (LNK-05, #282). (c) record whether the sheet closes. Taps work. | P1 | agent | — | Stage 2 |
| SC-11 | Android and iOS. Run "Search" from: (a) cold; (b) the background on Listen; (c) the reader open; (d) the full player open with audio; (e) a sheet open; (f) the Search tab on Browse All. Android: by the menu and by `am start … -f 0x10008000`; then Back. | The Search tab shows and is selected. Audio continues with the mini player. The reader, the player and the sheet do not cover Search. (f) record whether the Search root or Browse All shows. Android Back acts as after a tap on the Search tab. | P2 | agent | — | Stage 2 |
| SC-12 | Android and iOS. Run "Continue listening", pause, go to Collection. 1. Home, then the app icon. 2. Lock 10 s, unlock. 3. Android: Home, `am kill com.qariah.app`, open the app from Recents. 4. Android: `settings put global always_finish_activities 1`, Home and back, then set it to 0 (EDG-11). 5. Force-quit, the app icon. Do 1–5 again after "Continue reading" (swipe 3 pages after it) and after "Search" (go to Listen after it). | No step starts audio, opens the full player, turns the reader back, or opens Search again. Each step shows the screen that you left, or the normal last-screen restore after a force-quit. The paused track stays paused. | P1 | agent | — | Stage 2 |
| SC-13 | iOS, the test iPhone. A track paused at 2:00. 1. App in the background: the Siri text "Continue Qariah", then "Resume Qariah". 2. App open on Settings: "Continue Qariah". 3. While audio plays: the "Pause" phrase, then the "Play Surah" phrase. 4. Locked phone: "Continue Qariah", cancel the unlock, wait 1 min, unlock, tap the app icon. 5. Owner: say "Continue Qariah" and "Resume Qariah" to Siri. | 1 and 2: each phrase acts as SC-03; in step 2 within 3 s after Siri closes. 3: "Pause" pauses, "Play Surah" plays the surah you name. 4: nothing plays after the unlock; record it if iOS runs the command without the unlock. 5: Siri runs the Qariah shortcut, not a web search. | P2 | agent (1–4), owner (5: Siri voice) | — | Stage 2 |
| SC-14 | Android and iOS, from the production build. iOS: three user shortcuts in the Shortcuts app with the Qariah actions "Play Surah" (Al-Fatihah), "Pause" and "Resume". 1. Install the build under test over production; do not open it. 2. Spotlight, the Shortcuts app, the Android menu. 3. Open the app once and look again. 4. Run each user shortcut. | 2 and 3: iOS shows the SC-01 set, Android the SC-02 menu; no old surah button stays in Spotlight. 4: "Play Surah" plays Al-Fatihah, "Pause" pauses, "Resume" resumes (the "Resume Recitation" action stays; only its App Shortcut tile is gone). No crash; the UPG-01 data stays. | P1 | agent | — | Stage 2 |
| SC-15 | Android and iOS. (a) English device, Settings → Language → العربية: the lists (SC-01, SC-02), then each shortcut cold and from the background. (b) Device language Arabic: the lists and each shortcut once (weekly only, R8). | The labels stay English (by design). Each shortcut opens its target, and the target screen is Arabic and right to left. Android (b): the menu is right to left, and no label is cut. | P2 | agent | — | Stage 2 |
| SC-16 | iOS: the TestFlight beta (`com.qariah.app.beta`) and the App Store app on one iPhone. Android: the emulator with `com.qariah.app` and `com.qariah.app.alpha`. 1. In each app, play a different surah and open a different page. 2. Run each app's "Continue listening" and "Continue reading". On Android, long-press the `com.qariah.app` icon. | Each shortcut acts on its own app (each app has its own `group.<bundle id>`, WID-08). Android: the menu opens `com.qariah.app`; no chooser with two "Qariah" entries, no "App isn't installed". | P1 | agent | — | Stage 2 |
| SC-17 | Android, the Galaxy A10s, release build (`armeabi-v7a`). History as SC-03 and SC-09. 1. Force-stop; "Continue listening" by the menu. 2. Force-stop; "Continue reading". Each three times. 3. One time, Back while the splash shows. `logcat` after each run. | Each run: the command waits for the slow boot and acts (the audio from the saved position, or the reader at the page). Listen with nothing playing is a fail. No "isn't responding" dialog, no `ANR in com.qariah.app`. Step 3: no ANR; record what shows. | P1 | agent | — | Stage 2 |
| SC-18 | The tablet emulator `qariah_tablet`, portrait, `wm density 240` (sidebar) and `320` (rail), the iPad stand-in (#407). Each shortcut from the background at each width; one time with the ayah side panel open (DEV-07). | "Search": the sidebar or the rail marks Search, and the Search page shows. "Continue reading": the last page, one reader. "Continue listening": the full player plays. Record whether the ayah panel closes. No content under the sidebar. | P2 | agent | — | Stage 2 |

The cases most likely to fail (the test-plan agent): SC-12 step 3 (Android restores a task with its first intent after
process death, and React Native 0.88's `getInitialURL` no longer skips an intent launched from history; the
`qariah-shortcut-history` block in MainActivity drops the shortcut link of such an intent. On the Pixel a paused
player keeps the process alive, so `am kill` does not kill it: test the guard with step 4, "Don't keep activities"),
SC-07 and SC-08 by the real Android launcher (`NEW_TASK | CLEAR_TASK` starts MainActivity again), and SC-04 and SC-10
(a cold start where the last-screen restore, the restore seek and the command run at the same time).

### CAR — CarPlay and Android Auto

**These cases do not run today.** Pass B (Sprint 46) added the CarPlay and Android Auto code (`modules/bayaan-car/`, `services/car/`), but no user reaches a car surface yet:

- CarPlay: the build passes `carPlayAudioEntitlement: false` until Apple grants the CarPlay audio entitlement (owner item O1).
- Android Auto: Qariah has no Android Auto opt-in in the Play Console (owner item O4).

When the owner enables a surface, change the When of its cases to `Stage 2`. Until then, the Jest suites under `services/car/` are the only check (Tier 1). The [device inventory](#device-inventory-and-limits) names the car tools.

| ID | Steps | Pass when | Pri | Who | Maestro | When |
|---|---|---|---|---|---|---|
| CAR-01 | A build with the CarPlay audio entitlement. Open CarPlay in the iOS Simulator (I/O → External Displays → CarPlay) or in the CarPlay Simulator app. Open Qariah on the car screen. Browse each list, open a reciter, and play a surah. Pause and play on the Now Playing screen. | Qariah shows on the CarPlay home screen with its name and icon. Each list shows content. The surah plays, and the Now Playing controls act on it. The phone shows the same track. No "Bayaan" text. No crash. | P1 | owner (waits for the owner decision O1) | — | after O1 |
| CAR-02 | Optional. The Android Auto Desktop Head Unit (DHU) with the phone. For a local APK, turn on Android Auto developer settings → "Unknown sources". Open Qariah in the DHU. Browse each list, and play a surah. | Qariah shows with its name. Each list shows content. The surah plays, and the media controls act on it. No "Bayaan" text. No crash. | P2 | owner (waits for the owner decision O4) | — | after O4 |
| CAR-03 | Connect a car screen (CAR-01 or CAR-02). Cold-start the app. Look at the car lists and at the phone. | The car shows no Uploads row (`userUploads` is off). The phone shows Listen content in 10 s or less. The car snapshot does not open the uploads DB at boot: it waits for the restored session, and it skips the uploads while `userUploads` is off. `services/car/__tests__/CarSnapshotService.uploadsGate.test.ts` holds this rule at every Tier 1 run. | P2 | owner (waits for the owner decisions O1 and O4) | — | after O1 / after O4 |

### I18N — Arabic and RTL

Pass C (Sprint 47) added the Arabic UI: upstream's Arabic and RTL (Bayaan #349, #359, #379, #382), the Qariah `qariah` namespace and the Arabic overrides of upstream keys (`i18n/locales/<lang>/qariah.json`, `i18n/overrides/`), the native Arabic strings (`withQariahNativeStrings.js`, `i18n/native/`), and `name_arabic` / `bio_ar` in the catalog. Change the app language in Settings → Language. With the "System" choice, the app follows the device language. Known gaps: some rewayah names stay English (#304), some widget text stays English (#305), and the reciter header shows the counts twice (#306).

| ID | Steps | Pass when | Pri | Who | Maestro | When |
|---|---|---|---|---|---|---|
| I18N-01 | Settings → Language → العربية. Force-quit and open the app. Then Settings (الإعدادات) → Language → English. | Android: the app restarts its process at once and shows Arabic, laid out right to left (upstream #382). iOS: the choice applies the next time the app opens, so Arabic shows after the force-quit. No crash (upstream `af5f5473`). Arabic stays after the force-quit. Back in English, all text is English and laid out left to right. | P0 | agent | — | Stage 2 |
| I18N-02 | Arabic. Visit each tab. On the Listen tab, scroll each row, and open a "Browse by Country" card. Do it once on a FRESH install of a release build (iOS simulator: `xcrun simctl launch <udid> com.qariah.app -AppleLanguages '(ar)'`). | The tab labels are "الاستماع" and "المصحف" for Listen and Mushaf. The row titles, the country names and the reciter names are Arabic (`name_arabic`). Each horizontal row starts at the right. On the fresh install too, each horizontal row starts at its first card (the rewayah, country, Full Quran and Newly Added rows), and the country row has cards (#314, fixed in Sprint 48 by `components/listen/RtlRowFlatList.tsx`). No English Qariah text, no cut text, no overlap. Known: the country row order differs between iOS and Android (#323). | P1 | agent | — | Stage 2 |
| I18N-03 | Arabic. Open a reciter profile with a bio, a country and 2 or more rewayat (for example Saima Yaqoob). Tap the bio toggle. Open a translation reciter. | The name, the bio (`bio_ar`), the country chip and the narration line are Arabic. The bio toggle opens and closes the bio (no catalog bio is long enough to show it on 2026-10-19). The meta row beside the photo shows each count once and, for 2 or more rewayat, the narration names under the counts (#306). | P1 | agent | — | Stage 2 |
| I18N-04 | Arabic. Open Settings and scroll to the end. Open About, Credits and a sub-screen (for example Mushaf Settings). Go back with the back arrow. Turn on TalkBack or VoiceOver and touch the back arrow. | Each section title and row is Arabic. The row chevrons and the back arrow point the RTL way (the back arrow points right). The screen reader reads the Arabic word for "back". About and Credits show the Qariah text in Arabic. | P1 | agent | — | Stage 2 |
| I18N-05 | Arabic. Open the Mushaf reader at page 50. Swipe to the next page and back. Open the verse sheet on an ayah. Then do the same in English. | The swipe that goes from page 50 to page 51 is the same in Arabic and in English (`inverted={!isRTL}`). The juz and page labels and the verse sheet are Arabic. The Quran text is unchanged. | P1 | agent | — | Stage 2 |
| I18N-06 | Arabic. Search tab. Type `البقرة`. Then type `2`, then `٢` (Arabic-Indic digit), then `۲` (Persian digit). Then type part of an Arabic reciter name (for example the first word of Zaynab Talha's Arabic name). | `البقرة` finds Al-Baqarah. Each of the three digit forms gives the same result (Al-Baqarah first). The Arabic name finds the reciter. | P1 | agent | — | Stage 2 |
| I18N-07 | A physical phone with the device language set to Arabic, on a production-identity build (a beta build keeps the name "Qariah Beta"). Look at the home-screen name. Open the widget picker and add ContinueListening. iOS: also open the Shortcuts app → Qariah. | The home-screen name is "قارئة". The widget picker shows the Qariah widgets with Arabic names and descriptions. The widget text is Arabic, except the known English rows (#305). | P2 | agent (not yet run: the device language change needs a reboot or a Settings drag) | — | Stage 2 |
| I18N-08 | Arabic. Open the screens that name the app: the onboarding welcome page, Settings → Sign in, the sign-out sheet, Settings → the GitHub row, About and Credits; on a tablet, the sidebar. | Each shows "قارئة", with "تطبيق" before it in sentences that name the app. No Latin "Qariah" in Arabic text. In English, the same screens show "Qariah". | P2 | agent | — | Stage 2 |
| I18N-09 | English. Look at the Listen tab rewaya row, Settings → the GitHub row, Settings → Default Qariah, and Collection → Notes with no personal notes. | The Qariah wording shows: "Browse by Rewaya", "… is open source", "Only qariahs with the complete Quran are shown", "Add personal notes to verses to see them here." (`i18n/overrides/en.json`). | P2 | agent | — | Stage 2 |
| I18N-10 | English UI: Listen "Browse by", the Search placeholder, Browse All, a reciter profile, Settings → "Default Qariah", Notifications. Then the Arabic UI. | English says "Qariah(s)" where it said "Reciter(s)" (#535). The Arabic UI keeps the feminine words of glossary rows 1 and 2 (no native review, owner 2026-11-25). | P2 | agent | — | Stage 2 |

### NTF — local notifications

Sprint 48 (S48.6–S48.8) added Phase 1 local notifications. There is no push: the `pushNotifications` flag stays off. #845 (2026-11-11) added the sixth type, `follow_along`. The six types, in the order of the Settings page:

| Type | Switch | Who posts it, and when | Text (English) | A tap opens |
|---|---|---|---|---|
| `followed_recitation` | "New from qariahs you follow" | The app, after a catalog check finds a new recitation of a favorite reciter | "New from *reciter*" / "Surah *surah*, ayahs *a*–*b*, is ready to listen." | The recitation: it plays the range |
| `new_recitation` | "New recitations" | The app, for a new recitation of another reciter | "New recitation" / "Surah *surah*, ayahs *a*–*b*, by *reciter*." | The recitation |
| `follow_along` | "New follow-along" | The app, after a catalog check finds a listed surah with new follow-along (`has_timestamps` and `timestamps_surah_list`; an empty list = every listed surah). Not for a surah whose recitation is new in the same check | "New follow-along" / "*reciter* · *surah* now has follow-along." (2 or more: "*n* surahs now have follow-along, including *reciter* · *surah*.") | The recitation of the named surah (a favorite reciter first) |
| `kahf_friday` | "Friday Al-Kahf reminder" | The OS: a weekly alarm, Friday 09:00 local | "It's Friday" / "Listen to Surah Al-Kahf." | The reciters of Surah Al-Kahf |
| `continue_listening` | "Continue listening" | The OS: an alarm 3 days after the last play, moved into 09:00–21:00 | "Continue listening" / "Surah *surah* by *reciter* is waiting for you." | The last session: the player opens and continues |
| `whats_new` | "New features" | The app, from the background check after an update with a new announcement id (`config/qariahAnnouncement.ts`) | "New in this update" / "Arabic, Home Screen widgets and new recitations. Tap to see what's new." | The Listen tab |

Rules that the cases check:

- **Catalog check.** The background task (`expo-background-task`, at least 12 h apart; defined in `entry.ts`) and the foreground catalog refresh compare the live catalog with the last snapshot. The first check after an install records the snapshot and posts nothing. Two or more new recitations of one type give one summary ("New recitations" / "*n* new recitations on Qariah.").
- **Daily limit.** The app posts at most one notice each day of the types that it posts (`followed_recitation`, `whats_new`, `new_recitation`, `follow_along`, in that order). The recitations that it holds back stay new for a later day. The two OS types have their own schedule, so a Friday can bring the Al-Kahf reminder and one other notice (TECH_DEBT #328).
- **Inexact time.** Android delivers the two OS types in a window of 1 h (`dumpsys alarm` shows `window=+1h0m0s0ms`). The Al-Kahf reminder can come at any time from 09:00 to 10:00.
- **Permission.** Android 13+ uses the permission that the app asks for at the first launch; after the first completed play, an Android card only lists the types (NTF-11). iOS asks after the first completed play, with a card that lists the types (NTF-08), or from the banner of the Notifications page. No permission: nothing is scheduled, and the background task is not registered.
- **Holdout.** The PostHog flag `local_notifications_holdout` puts 15% of users in the holdout: no Notifications row or page, no notification card, nothing scheduled, no background task. The arm is decided once and kept in MMKV (`qariah-notifications`, key `holdout_arm`). Analytics consent OFF gives `notify`. A release build treats an unknown arm as the holdout; after 7 days with no flag value, the arm becomes `notify` (TECH_DEBT #329). To end the experiment and read its result, see [End the notifications holdout](diagnostics-and-release-health.md#8-end-the-notifications-holdout). A Maestro `clearState` removes the arm, so each flow run enrolls again.
- **iOS background run.** The iOS Simulator cannot run a BGTask, and on a device React Native may not start for one (TECH_DEBT #324). NTF-10 reads the field evidence.

Agent tools for this area (Android; the [Agent tools](#agent-tools) above also apply):

- Force the background task. Press HOME first: `expo-background-task` skips a run while the app is in the foreground ("runTasks: App is in the foreground"). Find the job id with `adb shell dumpsys jobscheduler | grep 'JOB #.*com.qariah.app/androidx.work'`. Then run `adb shell cmd jobscheduler run -f com.qariah.app <id>`.
- Scheduled alarms: `adb shell dumpsys alarm | grep -B2 -A6 com.qariah.app`. Posted notices: `adb shell dumpsys notification --noredact`.
- Clock (the emulator `qariah_pixel_7` is a Google APIs image, so `adb root` works): `adb root`, `adb shell settings put global auto_time 0`, `adb shell date MMDDhhmmYYYY.ss`. To force a delivery, set the clock past the end of the 1 h window. After the case, run `adb shell settings put global auto_time 1` and `adb unroot`.
- **DEV helpers (debug build only).** A release build has no hook that makes a catalog recitation "new", so the agent part of NTF-02, NTF-03 and NTF-07 runs on a debug build. `services/notifications/devTools.ts` installs a link handler in a `__DEV__` build: `adb shell am start -a android.intent.action.VIEW -d 'qariah://dev-notifications?cmd=<command>&args=<URL-encoded JSON array>' com.qariah.app`. The app must be running. The result goes to logcat (`adb logcat -s ReactNativeJS | grep '\[notifications\]\[dev\]'`). Commands: `arm`, `setArm` (`["holdout"]` or `["notify"]`), `clearArm`, `logScheduled`, `snapshotKeys`, `forgetSnapshotKeys` (an array of recitation keys: the next check sees them as new), `favorites`, `addFavorite` (a reciter id), `setConsent`, `clearDailyLimit`, `forgetAnnouncement`, `post` (`["kahf_friday"]`, `["continue_listening"]` or `["whats_new"]`: a notice to tap), `timingKeys`, `forgetTimingKeys` (an array of `rewayahId|surah` keys), `stageFollowAlong` (`["<rewayah id>", [2]]`: a foreground check on a copy of the catalog in memory, where that rewayah has follow-along on those surahs; `[]` means every listed surah; NTF-12). Example: `args=%5B%22holdout%22%5D` is `["holdout"]`. A debug build runs over Metro: run `adb reverse tcp:8081 tcp:8081` first (hard-rule #11). In a debug build, an unknown arm counts as `notify`.

| ID | Steps | Pass when | Pri | Who | Maestro | When |
|---|---|---|---|---|---|---|
| NTF-01 | Settings → APP & DATA → Notifications. Turn "Friday Al-Kahf reminder" OFF. Force-quit, open the page again, and turn it ON again. Then turn off the notification permission in the system settings (Android: App info → Notifications; iOS: Settings → the app → Notifications). Go back to the page, and tap the banner button. Do it once in Arabic. | The page shows "NOTIFICATION TYPES" with 6 switches, all ON after a fresh install: "New from qariahs you follow", "New recitations", "New follow-along", "Friday Al-Kahf reminder", "Continue listening", "New features". The OFF switch stays OFF after the force-quit, and the other switches stay ON. Android: OFF removes the Al-Kahf alarm (`dumpsys alarm`), and ON sets it again. With the permission off, the banner "Notifications are off for Qariah in your phone settings." shows, and "Open Settings" opens the system settings of the app. iOS, before the first answer: the button is "Allow notifications", and it shows the system dialog. In Arabic, the page is Arabic, and the switches are on the left. | P1 | agent | `regression/settings/notifications.yaml` (the page, the 6 switches, the value after a force-quit; Android and iOS simulator). A run with a holdout arm logs "NTF-01 SKIPPED" and ends: run it again. iOS banner: `regression/settings/notifications-permission-banner.yaml` (`ios-only`; "Allow notifications", "Don't Allow", the off banner, "Open Settings"), PASS on the test iPhone, 2026-10-21 | Stage 2 |
| NTF-02 | A reciter that you follow gets a new recitation. Agent (Android, debug build): `addFavorite` with a reciter id, then `forgetSnapshotKeys` with one recitation key of that reciter (`snapshotKeys` lists them). Press HOME and force the background task. Tap the notice. Owner (iOS): favorite a reciter. When the ops console adds a recitation of that reciter, open the app (the foreground check), or leave the iPhone overnight. | One notice: "New from *reciter*" / "Surah *surah*, ayahs *a*–*b*, is ready to listen." (no range text for a complete recitation). The tap opens the player with that recitation and its range, and it plays. No second notice for the same recitation. | P0 | agent (Android, debug build), agent (not yet run on iOS: needs a debug build) | — | Stage 2 |
| NTF-03 | Agent (Android, debug build). 1. With no favorite, `forgetSnapshotKeys` with one recitation key. Force the task. 2. The next day (or after `clearDailyLimit`), forget 4 keys of other reciters. Force the task. 3. Force the task again the same day. 4. Forget 1 key of a favorite reciter and 2 keys of other reciters. Force the task. | Step 1: one "New recitation" / "Surah *surah*, ayahs *a*–*b*, by *reciter*." notice. Step 2: one summary, "New recitations" / "4 new recitations on Qariah.". Step 3: nothing (the daily limit). Step 4: one "New from *reciter*" notice only. The other 2 recitations stay new, and a later day posts them. Never more than 1 app-posted notice in a day. | P1 | agent (Android, debug build) | — | Stage 2 |
| NTF-04 | Agent (Android, release build): read `dumpsys alarm`. Set the clock to Friday 08:59. At 09:02, look at the notices. Set the clock past 10:00 the same Friday. Tap the notice. Read `dumpsys alarm` again. Owner (iOS): turn off "Set Automatically" (Settings → General → Date & Time), set Friday 08:59, and wait until 10:00. | The Qariah alarm is set for Friday 09:00, with a window of 1 h. The reminder "It's Friday" / "Listen to Surah Al-Kahf." shows between 09:00 and 10:00 (an inexact alarm, so nothing at 09:02 is not a fail). The tap opens the reciters of Surah Al-Kahf. The next alarm is the next Friday at 09:00. With the switch OFF (NTF-01), no alarm is set. | P1 | agent (Android), agent (not yet run on iOS: the clock change) | — | Stage 2 |
| NTF-05 | Agent (Android, release build). Play a surah, and pause it. Read `dumpsys alarm`. Move the clock 1 h past the alarm time. Tap the notice. Then play again, and force-stop the app (`adb shell am force-stop com.qariah.app`). Open the app, and read `dumpsys alarm`. | After the play, an alarm is set 3 days later, in 09:00–21:00 (a play before 09:00 moves it to 09:00; from 21:00, to 20:00). The notice "Continue listening" / "Surah *surah* by *reciter* is waiting for you." shows in 1 h or less after that time. The tap opens the player at the saved position, and the audio continues. A new play moves the alarm. After the force-stop and the open, the same alarms come back, the "continue listening" one too (TECH_DEBT #330, fixed in Sprint 50; PASS on the Pixel, 3474, 2026-10-22). | P2 | agent (Android) | — | Stage 2 |
| NTF-06 | The "new features" notice after an update. **(a) An update from a build that has the background task** (a Sprint 48 beta or later). Agent (Android): open build N (it registers the task and records the announcement id). Press HOME. Install build N+1 over it with `adb install -r`, and do not open it. Build N+1 has a newer id in `config/qariahAnnouncement.ts` (for a test, a local build with a changed id; never distribute it). Force the task. Tap the notice. Force the task again. Open the app. **(b) A fresh install:** open the app, then force the task. **(c) Open first:** install build N+1 over build N, open it, then force the task. **(d) An update from a build without the task** (production 3.2.1 → the first build with notifications): install over it, and do not open the app. Owner (iOS): (a) with TestFlight betas. | (a) One notice, "New in this update" / "Arabic, Home Screen widgets and new recitations. Tap to see what's new.". The tap opens the Listen tab. The second forced run posts nothing, and the app posts no second notice when it opens. (b) No notice: the first start records the id. (c) No notice. The update pages show one time at the open when the build is 3.3.0 or later (UPG-01). (d) No notice is possible: the task registers only after a launch, so `dumpsys jobscheduler` shows no Qariah job until the first open. The update pages show at the first open. This is the Phase 1 limit: the first production release with notifications relies on the update pages. An Android `MY_PACKAGE_REPLACED` receiver could post at once after the update (owner option, TECH_DEBT #327). | P0 | agent (Android), agent (iOS: needs the store account) | — | Stage 2 |
| NTF-07 | Agent (Android, debug build): `setArm` with `["holdout"]`, then force-stop and open the app. Open Settings, and open `qariah://dev-notifications?cmd=logScheduled`. Read `dumpsys jobscheduler` and `dumpsys alarm`. Then `setArm` with `["notify"]`, and open the app again. A release install that PostHog put in the holdout (MMKV `holdout_arm=holdout`) is also a valid run. | Holdout: no Notifications row in Settings, `logScheduled` gives `[]`, no Qariah `androidx.work` job, and no Qariah alarm. iOS: no permission card after a completed play. `notify`: the row shows again. | P1 | agent (Android, debug build) | — | Stage 2 |
| NTF-08 | iOS. A fresh install of the beta (the permission is not asked yet). Go through the first-run screens. Play a short surah (for example Al-Kawthar) to its end. Tap "Not now" on the card. Play another surah to its end. Then do it again on a fresh install, and tap "Allow". | No card at launch. After the first completed play, the card "Notifications from Qariah" shows. It lists the five types (New from qariahs you follow, New recitations, Friday Al-Kahf reminder, Continue listening, New features) and "You choose which ones you get in Settings.", with "Not now" and "Allow". "Not now" closes it, and it does not show again. "Allow" shows the system dialog; after "Allow" there, the Notifications page shows no banner. A holdout user never sees the card. Android: NTF-11. | P1 | agent (iOS) | `regression/settings/notification-card.yaml` (the card, "Not now") and `regression/settings/notification-card-allow.yaml` (`ios-only`: "Allow", the system dialog, no off banner), with the iPhone runner on the test iPhone. Both PASS, 2026-10-21 | Stage 2 |
| NTF-09 | Agent (Android). Set the app language to Arabic. Make each notice: NTF-04 and NTF-05 (release build), and NTF-02, NTF-03 and NTF-06 (the debug helpers; `post` for the OS types). Open Settings → Notifications. | Each title and body is Arabic, for example "اليوم الجمعة" / "استمع إلى سورة الكهف.". The app name is "قارئة" ("تطبيق قارئة" in a sentence). The Notifications page is Arabic and right to left. | P2 | agent (Android) | — | Stage 2 |
| NTF-10 | The field evidence of the background task (TECH_DEBT #324). Owner: on a physical iPhone with a TestFlight beta, go through the first-run screens, play a surah to its end, and allow notifications (the card, then the system dialog). Then do not open the app for two nights (about 36 h), and keep the phone on power at night. Each launch of the app moves the earliest iOS run to 12 h after the launch, so one night cannot show a run (2026-10-21). Then open the app once: that launch sends the event. Do not use a local agent build: it sends no PostHog event, and `devicectl` cannot read its MMKV store (the App Group root). Agent: after that launch, read the PostHog event `notification_background_run` for the build (properties `platform`, `status`, `launch_was_background`), from physical devices only (rule R2). Do the same for the internal beta cohort during the soak. | Android: the event arrives from beta devices, and `status` is not an error. iOS: record whether any event has `launch_was_background: true`. If no iOS event comes after the soak, iOS catalog notices come only from the foreground check: record it for the owner decision on #324. | P1 | agent (needs the store account) | — | Stage 3 |
| NTF-11 | Android. A fresh install of a release build. Allow notifications in the system dialog at the first launch. Go through the first-run screens. Play a short surah (for example Al-Kawthar) to its end. Tap "Choose notifications". Go back, and play another surah to its end. Then do it again on a fresh install: deny the system dialog, play a surah to its end, then allow notifications in App info → Notifications, and play another surah to its end. Tap "OK". Do it once in Arabic. | After the first completed play, the card "Notifications from Qariah" shows the five types, "You choose which ones you get in Settings.", "OK" and "Choose notifications". It asks for no permission. "Choose notifications" opens Settings → Notifications; "OK" closes the card. After either answer, the card does not show again. With the notifications denied, no card shows; after the user allows them, the next completed play shows it. A holdout user never sees the card. Arabic: "إشعارات تطبيق قارئة", the Arabic type titles, "حسنًا" and "اختيار الإشعارات", right to left. | P1 | agent | `regression/settings/notification-card.yaml` (Android: the first case, English) | Stage 2 |
| NTF-12 | The follow-along notice (#845). Agent (Android and the test iPhone, debug build; the DEV helpers above). 1. Open the app and wait for the foreground check (logcat `catalog check (foreground)`): the follow-along baseline. 2. `addFavorite` with a reciter id, then `clearDailyLimit`, then `stageFollowAlong` with `["<rewayah id of that reciter>", [<a listed surah>]]`. Tap the notice. 3. `clearDailyLimit`, and `stageFollowAlong` with the same args. 4. `clearDailyLimit`, and `stageFollowAlong` with two more listed surahs of another reciter added. 5. Turn "New follow-along" OFF in Settings → Notifications, `clearDailyLimit`, and stage one more surah. Release build: a staged catalog over `EXPO_PUBLIC_CATALOG_URL` and `EXPO_PUBLIC_CATALOG_VERSION_URL` (a new `version` adds a surah to `timestamps_surah_list`), then force the background task. | Step 1: no notice. Step 2: one notice "New follow-along" / "*reciter* · *surah* now has follow-along."; the tap plays that recitation. Step 3: nothing. Step 4: one summary "*n* surahs now have follow-along, including *reciter* · *surah*." that names the favorite's surah first, if it is in the group. Step 5: nothing. Android: App info → Notifications lists the channel "New follow-along". Never more than 1 app-posted notice in a day. In Arabic the text is English until the review pack rows 624–629 get Arabic. | P1 | agent (Android, iOS; debug build) | — | Stage 2 |

### EDG — edge cases

| ID | Steps | Pass when | Pri | Who | Maestro | When |
|---|---|---|---|---|---|---|
| EDG-01 | Device storage full (QARIAHV2-20). Android emulator: fill the disk with `adb shell dd if=/dev/zero of=/sdcard/fill.bin bs=1048576 count=<N>` until 30 MB or less is free. Change the theme, add a favorite and a bookmark. Free the space. Relaunch. | The toast "Your device is out of storage" / "Changes aren't being saved. Free up space." shows one time only. No crash. Data from before the fill is still there after the relaunch (no reset to defaults). | P0 | agent | — | Stage 2 |
| EDG-02 | Upgrade from the production build with 300 MB or less free. Open the Mushaf in Hafs, then in Warsh. | The page shows, or "Couldn't load the mushaf" with "Try again" (no spinner that never ends). After you free space, "Try again" shows the page. A Warsh failure shows "Couldn't load Warsh" / "Showing Hafs instead." | P1 | agent | — | Stage 2 |
| EDG-03 | Airplane mode on, app used before. Cold start. Open a reciter. Tap a surah that you did not download. Play a downloaded surah. | Listen shows the cached catalog in 10 s or less. The stream does not play, with no crash; the result matches production. The downloaded surah plays. | P1 | agent | — | Stage 2 |
| EDG-04 | Fresh install with no network. Go through the first-run screens. | Listen shows the bundled catalog (`bundleFirstCatalog`). Sign-in fails with a message or a cancel. No crash. | P1 | agent | — | Stage 2 |
| EDG-05 | Turn on airplane mode (`cmd connectivity airplane-mode enable`) during a single download, then during "Download all surahs". Turn the network on and try again. | The single download stops with no crash and no false "Downloaded". The batch shows "Download Finished" with the failed count. The second try completes. | P1 | agent | — | Stage 2 |
| EDG-06 | Airplane mode on while the QF sign-in page is open. Close it. Turn the network on. Sign in. | The app stays signed out with no spinner that stays. The second sign-in works. | P1 | agent (needs the QF test account) | — | Stage 2 |
| EDG-07 | Slow network: `adb emu network delay gprs` and `adb emu network speed edge`; on iOS, the Network Link Conditioner "Very Bad Network". Play a stream, open a profile, open reflections. | Each screen shows a load state, then content or a message. No crash. No freeze longer than 1 s. | P2 | agent (not yet run: the time limit of the pass) | — | Stage 2 |
| EDG-08 | QF 401, 5xx and 429 (no device trigger without a proxy). Run `BAYAAN_OVERLAY_DB_DIR=bundled npx jest services/auth services/userState`. | All suites pass. They hold the H1, M1, M2, M4 and notes page-size rules (`qfOAuth.test.ts`, `AuthContext.test.tsx`, `syncQueue.test.ts`, `accountCleanup.test.ts`, `notes.listNotes.test.ts`). | P1 | agent | — | Stage 2 |
| EDG-09 | Start "Download all surahs". Force-stop the app in the middle (`adb shell am force-stop com.qariah.app`, or swipe it away on iOS). Relaunch. | No crash. A surah marked "Downloaded" plays offline. A new "Download all surahs" completes the rest. | P1 | agent | — | Stage 2 |
| EDG-10 | Signed in. Add a note. Force-quit in 1 s or less. Relaunch. | The note is on the device. It syncs in 1 min or less, with no duplicate. | P1 | agent (needs the QF test account) | — | Stage 2 |
| EDG-11 | Android: `adb shell settings put global always_finish_activities 1`. Open a profile, the full player and the reader at page 50. Go home and back each time. Set it back to 0 after. | No crash. The app shows the same screen or Listen. Audio that played continues. | P1 | agent | — | Stage 2 |
| EDG-12 | Android: pause, go home, run `adb shell am kill com.qariah.app`. Open the app. | A cold start shows the last screen and the mini-player track. | P1 | agent | — | Stage 2 |
| EDG-13 | OEM kill (Samsung One UI, Xiaomi). On battery power, play, then lock for 30 min. | The audio continues, or the prompt "Keep audio playing in the background" shows at the next open, with "Open Settings". | P1 | agent | — | Stage 3 |
| EDG-14 | Low Power Mode (iOS) or Battery Saver (Android). Play 10 min in the background. Turn 20 Mushaf pages. | The audio continues. The pages turn with no freeze. | P2 | agent | — | Stage 2 |
| EDG-15 | System dark mode, theme Auto. Visit each tab, the reader, the full player and the sheets. Relaunch. | Every screen is dark. No white flash between screens. The splash uses the dark style. | P1 | agent | — | Stage 2 |
| EDG-16 | Largest text: iOS Larger Text at the maximum, Android `adb shell settings put system font_scale 1.3`. Visit Listen, Settings, the full player, the sign-out sheet and the verse sheet. | No key text is cut off. You can tap every button. | P1 | agent | — | Stage 2 |
| EDG-17 | Device language Arabic. Visit each tab and the reader. Compare with production on the same device. | The layout direction is the same as production. Mushaf pages turn in the same direction. No crash. | P2 | agent (not yet run: the device language change needs a reboot or a Settings drag) | — | Stage 2 |
| EDG-18 | VoiceOver (iOS) and TalkBack (Android). Move through the mini player, the full player and the verse sheet. | iOS: each mini-player control is its own element with a label (#404). Android: record whether TalkBack reaches the full-player controls (open check #260). | P1 | agent | — | Stage 2 |
| EDG-20 | iPad. `app.config.js` and the committed `ios/Qariah/Info.plist` set `UIRequiresFullScreen` to false (#270, Sprint 46), so Split View and Stage Manager work. 1. Open the reader in Split View. 2. Drag the divider to 3 widths. 3. In a Stage Manager window, resize the window 3 times. 4. Do steps 2 and 3 again in List + Horizontal. 5. Try to open a second Qariah window (App Exposé → "+", or drag the app icon from the Dock to the side of the screen). | Each live resize shows 0 bad frames and keeps the page. The page fits the new width in 1.5 s or less. List + Horizontal shows the text at each width (#265, fixed in Sprint 46). Step 5: the app closes the second window at once, and the first window keeps working. Since Sprint 46 the app uses the UIScene lifecycle, and `PhoneSceneDelegate` keeps one phone scene. No crash (open check #269). | P1 | agent (not yet run: a driver for iPad Simulator window drags; the owner accepts a simulator, 2026-11-01) | — | Stage 2 |

### STB — stability

| ID | Steps | Pass when | Pri | Who | Maestro | When |
|---|---|---|---|---|---|---|
| STB-01 | Each day of the soak, read Sentry release `com.qariah.app@<version>+<build>` (or filter `dist:<build>`). Run `node scripts/release-health.mjs --release=<version>+<build> --dry-run`. Run `node scripts/play-vitals.mjs rates --dims=versionCode --days=7`. | No new fatal issue first seen in the build on a real device without a known cause. Record the crash-free rates and the session count (an internal beta rarely reaches 50 sessions; see 3c criterion 6). Play: an absent row means "too few users", not a pass. | P0 | agent | — | Stage 3 |
| STB-02 | Soak: play Full Quran (Zaynab Talha) or a playlist of 10 or more surahs, screen off, for 2 h. On Android, run `adb shell dumpsys meminfo com.qariah.app` at the start and at the end. | The audio still plays after 2 h, and the track moved on. No crash. The PSS grew 20% or less. Record the battery drop next to production on the same device. | P0 | agent | — | Stage 3 |
| STB-03 | Pixel 3 (low RAM). Tap play on 10 surah rows fast. Open and close the full player 20 times. Change tabs 30 times fast. Open and close the verse sheet 20 times. | No freeze: a tap gets a response in 1 s or less. One stream only. No crash. | P1 | agent | — | Stage 2 |
| STB-05 | Android release build. Swipe 100 Mushaf pages in 10 min. Read `dumpsys meminfo` TOTAL PSS at pages 20, 50 and 100. | PSS at page 100 is 15% or less above page 20. No low-memory kill. | P1 | agent | — | Stage 2 |
| STB-06 | Android: `adb shell am crash com.qariah.app`. Open the app 3 times. | Each launch reaches Listen. Data stays. No crash loop. | P1 | agent | — | Stage 2 |
| STB-07 | Pixel 3: cold start 10 times. Press BACK or VOLUME while the splash shows. | No "isn't responding" dialog. No `ANR in com.qariah.app` in `adb logcat`. A physical device sends one `boot_splash_flag_resolved` per process. Its variant matches the targeting of the PostHog flag `nonblocking_splash_v2` for this build. The log line `QariahBootSplash: boot splash mode=treatment` shows at each launch, the first launch after an install included (the default since 2026-11; `control` only after the flag gave `control` or `false` to an earlier launch). | P1 | agent | — | Stage 2 |
| STB-08 | Physical device, release build, analytics ON. Launch, play, open the Mushaf. Do it once on a fresh install. | PostHog gets `cold_start_began` and `splash_hidden` with the `$app_build` under test. A fresh install also sends the onboarding funnel events. Sentry events carry the boot breadcrumbs, and no event of this build has `environment: development`. With analytics OFF, no new PostHog events arrive. | P1 | agent | — | Stage 3 |
| STB-09 | Pixel 3 (Android 11 or later) and Galaxy A10s, a `--lab` release build, inside `scripts/with-device-lock.sh`. (a) Default: `scripts/lab/anr-probe.sh <serial> <dir> --arm=default`, and once with `--clear` (the first launch after an install). (b) Pixel 3 under load: `--arm=default --load=32 --back-at=2`. (c) The positive control, when `modules/qariah-boot-splash/` or `services/bootSplash/` changed: `--arm=control --load=32 --back-at=2`. | (a), (b): `splash:` shows `mode=treatment`, `anr_count: 0` (exit 0), and the longest frame on the A10s is 3,000 ms or less (2026-11-11: 1.6 s to 2.2 s). (c): the run gives the ANR "Application does not have a focused window" (exit 3); a control run with no ANR means that the load was too low, so the default runs prove nothing. | P1 | agent | — | Stage 2, a change to the boot path or to the boot splash |

### PERF — performance

Release builds only (rule R1). Same device, same data, production first. Do one warm-up launch after each install. On Android, run `scripts/perf-measure-android.sh --label prod-<build>`. Then install the build under test with `adb install -r`, and run it with `--label beta-<build>`. ROT-01 holds the rotation-time bar.

| ID | Steps | Pass when | Pri | Who | Maestro | When |
|---|---|---|---|---|---|---|
| PERF-01 | Pixel 3 cold start: section 1 of the script (`am start -W -S`, 5 runs). Read the TTI from the screenshot set (the first frame with content). Before the production run, record the device's `nonblocking_splash_v2` variant (PostHog `boot_splash_flag_resolved` for that device, or `cold_start_began` property `prev_process_boot_splash_mode`). | The median TotalTime of the build under test is 10% or less above production. TTI is 300 ms or less above production. If production ran `treatment`, record it next to the result: the two splash paths differ. | P0 | agent | — | Stage 2 |
| PERF-02 | Warm start: home, then `adb shell am start -W -n com.qariah.app/.MainActivity`, 5 runs. | The median is 10% or less above production. | P1 | agent | — | Stage 2 |
| PERF-03 | iPhone cold start: screen video from the icon tap to Listen content, 5 runs, production and then the build under test on the same phone. | The median is 10% or less above production. | P1 | agent (needs the store account) | — | Stage 2 |
| PERF-04 | Listen scroll: section 4 of the script (`dumpsys gfxinfo`, 4 swipe cycles). | Janky frames are 5 points or less above production. The 90th percentile is 4 ms or less above production. | P1 | agent | — | Stage 2 |
| PERF-05 | Mushaf page turn: reader page 50, reset `gfxinfo`, 20 swipes, read `gfxinfo`. iOS: screen video. | Android janky frames are 5 points or less above production. iOS shows no visible stall. | P1 | agent (not yet run: the time limit of the pass) | — | Stage 2 |
| PERF-07 | Memory: the script with `--mushaf` (PSS on a page in the reader), then 10 min in the reader. | PSS is 15% or less above production on the same page. | P1 | agent | — | Stage 2 |
| PERF-08 | Cold start, then open the Mushaf in the first 5 s. Record the install size on each build. | The page shows in 3 s or less (`deferMushafPreload`). Record the size; it does not gate. | P2 | agent (not yet run: the time limit of the pass) | — | Stage 2 |
| PERF-09 | Samsung Galaxy A10s, release build: `scripts/lab/return-stall.sh <serial> 3600 full <dir>` and `… 3600 fullpause <dir>`, inside `scripts/with-device-lock.sh`. An `INVALID` run (exit 9) does not count: run it again. For a change to the mount pump or a React Native upgrade, also run the modes `profile` (a reciter profile, a track change about each minute) and `mushaf` (the reader open) for 1,500 s, and read `adb logcat -s QariahMountPump`: no `unavailable` line. The pump is off by default: build the lab APK with `EXPO_PUBLIC_QARIAH_LAB_MOUNT_PUMP=on` in the environment for a pump run. The trace has the app's own sections (`MountItemDispatcher::mountViews`), so it shows what the return frame holds. Do not edit the script or its flows while a run is in progress. | The longest frame on return is 1,500 ms or less with audio playing, and 800 ms or less paused (2026-11-04: 767 ms and 881 ms playing, 465 ms paused; 5,965 ms before PR #748). | P1 | agent (2 h of device time) | — | Stage 2, a change to the player or to background playback |
| PERF-10 | Android, the A10s and the Pixel 3. Open Listen (the hero animates). Press Home and wait 10 s. Count the frames for 4 s: `atrace -a com.qariah.app view gfx`, then the `Choreographer#doFrame` slices of the main thread (the slice name on Android 10 and 12; Android 10 has no `Choreographer#onVsync` slice). Read the main-thread CPU ticks (`/proc/<pid>/task/<pid>/stat`, fields 14 and 15) at 0 s and at 60 s. Do it again with a surah playing. Open the app again. | With nothing playing: 0 frames in 4 s, and 20 ticks or less in 60 s on the main thread. With a surah playing: 0 frames, and the audio does not stop. After the return the Listen screen moves again. Before PR #773 (TECH_DEBT #397) the app drew 240 frames in 4 s in the background, and the A10s main thread used 406 ticks in 60 s with nothing playing. | P2 | agent | — | Stage 2 |

### DEV — device matrix

The [device inventory](#device-inventory-and-limits) names the devices that each case needs.

| ID | Steps | Pass when | Pri | Who | Maestro | When |
|---|---|---|---|---|---|---|
| DEV-01 | Install the oldest iOS simulator runtime that the installed Xcode accepts (Xcode → Settings → Components, or `xcodebuild -downloadPlatform iOS -buildVersion <version>`). Run the smoke flows and ROT-01 on a Release simulator build. | The smoke flows pass (except #219 on iOS 26). ROT-01 passes. Record the runtime version. If it is above the minimum deployment target (iOS 16.4 since SDK 56), record the gap. | P1 | agent | `smoke/` | Stage 2 |
| DEV-02 | When the minimum OS changes: in PostHog, query the share of distinct iOS devices on the production build in the last 30 days with `$os_version` below the new minimum. | Record the share. These users cannot get the new build and stay on the production build. Above 2%: the owner decides before the release. | P1 | agent | — | Stage 3 |
| DEV-03 | iPad simulator or the Android tablet emulator, at a window of 900 pt or more and at 600–899 pt. Visit each tab. Open the full player. | From 900 pt the labeled sidebar shows (240 pt; 280 pt from 1280 pt) with the Collection section (Loved, Downloads, Bookmarks, Personal Notes, Reflections, Playlists, Qariahs; no Uploads, no Adhkar); below 900 pt the icon rail shows. The docked or sidebar mini player shows. No content runs under the sidebar or the home indicator. (The 720 pt content column is gone since Sprint 52.) | P2 | agent | — | Stage 2 |
| DEV-04 | Tablet, Listen tab, at 1066 dp (or an iPad landscape window) and at 800 dp. Scroll through every row. | From 900 pt the "Browse by" card shows its title and the three tiles in one row, each tile with one caption line ("N qariahs", "114 surahs", "Random recitation"); below 900 pt the title is above the tiles, as on the phone. Each shelf shows whole cards and about 30% of the next card (4 + peek at 1066 dp, 3 + peek at 800 dp); the Newly Added, Browse by Country, Honored, Paradise and Full Quran rows follow the same sizes. A long name is cut at one line. Mock: `planning/ux/385-ipad-native/mocks/listen-*.png`. | P2 | agent | — | Stage 2 |
| DEV-05 | Tablet: open a qariah profile from the Listen tab, at both widths. | The hero shows the photo (240 pt from 900 pt, 200 below), the name, the meta line, then the Qariah country chip and the bio with Read more. A single-rewayah qariah shows one tab. From a 720 pt list width the surahs show as a table. Mock: `mocks/profile-*.png`. | P2 | agent | — | Stage 2 |
| DEV-06 | Tablet, Settings, at both widths. Open Notifications. Sign in with the QF test account if it is available, and open Your Data. | From 900 pt the list (titles only, 340 pt) sits beside the page; below 900 pt the list pushes with descriptions. The Qariah rows show: Sign in (or the signed-in row with the account email), Your Data when signed in, Notifications (when not in the holdout), the analytics switch; Background Playback and Lite mode on Android only. Each row opens its page in the detail pane. Mock: `mocks/settings-*.png`. | P2 | agent (needs the QF test account for the signed-in part) | — | Stage 2 |
| DEV-07 | Tablet: Mushaf reader. Long-press an ayah, then open Tafsir, then Reflections, then Personal Notes from the verse actions. Long-press another ayah. Close the panel. Repeat at the other width. | From a 900 pt window a 360 pt ayah panel opens on the trailing side (the left side in Arabic) with the title "Ayah {key}", the surah name, a close button and the Tafsir / Reflections / Personal Notes control; the page stays and the ayah stays highlighted. A long-press on another ayah moves the panel (no verse-actions card), unless a Personal Note is being written. Close clears the highlight. Below 900 pt the same content shows as a centred card. Phones keep the verse-actions card at every width. Test plan: `planning/test-plans/sprint-52-ayah-panel.md`. Mock: `mocks/mushaf-*-panel.png`, `mocks/reader-*.png`. | P1 | agent | — | Stage 2 |
| DEV-08 | Tablet, Surahs tab, with reading history of two surahs or more and a last-played track. | The Continue Reading carousel cards stay inside the pane (no overflow under the sidebar), and Continue Listening shows beside the carousel. | P2 | agent | — | Stage 2 |
| DEV-09 | Tablet: trigger the notification soft prompt (finish a first play on a fresh install), the onboarding, and the sign-out confirm (signed in). | Each shows as a centred card of at most 560 pt (onboarding: a centred column of at most 560 pt), not as a full-width bottom sheet. A tap outside closes only a prompt that a phone also lets you dismiss. | P2 | agent (needs the QF test account for sign-out) | — | Stage 2 |

---

## Explicitly out of scope (disabled flags)

OFF in `config/featureFlags.ts` — testing them is a false signal: `adhkar` · `ambientAudioOverlay` · `userUploads` (+ share-intent upload) · `wordByWordTransliteration` · `pushNotifications` · `coloredHighlights` · `qariahRecitationStyleFilter`. (The Browse-by-Translation row is hidden by `homeRowConfig` `enabled: false`, not by a flag. Since Sprint 48 the Trending This Week row and the upstream reciter-card Newly Added row are hidden in the same way.) FLG-01 checks only that these stay hidden. `pushNotifications` is remote push only: the local notifications of Sprint 48 do not use it, and the NTF area tests them.

Not in `config/nativeWidgets.config.js` (Sprint 46, owner decision O5): the upstream widgets PinnedReciter, Tasbeeh, RecentlyPlayed, LibraryShelf, Bedtime, ReciterSpotlight, Adhkar, HijriDate, Occasion and BayaanNow, and the iOS ListeningAccessory and PlaySurahControl. WID-01 checks only that they stay hidden. Siri is off (`siri: false`, O2). CarPlay (O1) and Android Auto (O4) are off for users: the CAR cases wait for those owner items.

**Maintenance hook:** a flag flipping ON owes its catalog case in the same PR — and its Maestro flow when an agent can run the case; flipping OFF deletes its flow and moves its case here. Keep the catalog and the flags in lockstep (the [`config/__tests__/branding-invariants.test.ts`](../../config/__tests__/branding-invariants.test.ts) "one assertion per invariant" model).

---

## Tooling

| Layer | Tool | Runs on |
|---|---|---|
| Stages 1 & 2 flows | **Maestro** (YAML) | attached device (`maestro test`) **and** BrowserStack App Automate — same file, two runners |
| Stage 2 profiling | BrowserStack `appProfiling` | cloud — CPU/mem/FPS trend |
| Stage 3 depth | tester checklist + the existing diagnostics probes | physical OEM devices + Sentry/PostHog/Play-vitals |
| Stage 1 local boot-gate (preferred) | [`qariah-boot-gate-verify`](../../.claude/skills/qariah-boot-gate-verify/SKILL.md) + [`scripts/android-device-smoke.sh`](../../scripts/android-device-smoke.sh) + local `maestro test` | attached device/emulator — the default Stage 1 runner when a device is present |

**Repo layout:**
```
.maestro/
  config.yaml
  subflows/        skip-onboarding · sign-in · open-single-rewaya · start-playback · open-mushaf
  flows/smoke/     Stage 1 (every build)
  flows/regression/  Stage 2 — listen/ mushaf/ player/ collection/ search/ settings/ auth/ notes/
scripts/browserstack/
  upload-app.sh    upload IPA/APK → app_url
  run-maestro.sh   upload flows + run on a named device set, poll, fetch report (App Automate Maestro REST API)
  device-sets.json smoke / regression / full device lists
```

**Sample** — a real verified Stage-2 flow (`.maestro/flows/regression/collection/collection-grid.yaml`), runs identically on the Pixel 3 and every BrowserStack device:
```yaml
appId: com.qariah.app
tags: [regression, collection]
---
- launchApp:
    clearState: true                     # deterministic Listen start (restoreSession — README gotcha #5)
- runFlow: ../../../subflows/skip-onboarding.yaml   # 3-step onboarding, no-op if onboarded
- tapOn: "Collection"
- assertVisible: "Bookmarks"             # every category renders (empty-state text proves it mounted)
- assertVisible: "Personal Notes"
- assertVisible: "Reflections"
- assertVisible: "Loved"
- assertVisible: "Downloads"
- assertVisible: "Playlists"
```
> Flows lean on text/structural selectors today. Stable `testID`s on cards/rows/player controls are the next step to unlock the backlog flows (LST-03, the PLY cases, SRC-03) — see `.maestro/README.md` § testID prerequisites. Maestro text is **full-match regex** (wildcard partials: `".*JUZ.*"`).

---

## Reporting & sign-off

Record each stage like boot-gate evidence (verification-tiers.md §"Record the tier you ran"), in the handoff / retro / `ACTIVE_SPRINTS` row:
- **Stage 1:** *"Stage 1 PASS @ `<sha>` — smoke 4/4 on Android and iOS, QP-05 and QP-08 PASS, 0 crash."*
- **Mapped areas:** *"`components/player/` → PLY; `services/audio/` → PLY, BGA. Agent: PLY-01, PLY-02, PLY-03, PLY-06, PLY-09, PLY-10, PLY-11, PLY-12, BGA-02, BGA-03 — 9/10 PASS, PLY-10 FAIL (P2, TECH_DEBT #N). Triggers: none. Owner list: QP-00 to QP-12, PLY-01, PLY-03 (iOS), PLY-04, PLY-07, PLY-08, PLY-12, BGA-01, BGA-02 (iOS), BGA-04, BGA-05, BGA-06 (about 60 min)."*
- **Trigger:** *"Trigger: auth change → AUTH, UPG-05, EDG-06, EDG-08, EDG-10. Agent: EDG-08 PASS. Owner list adds AUTH-01 to AUTH-12 (not the RC-only ones), EDG-06, EDG-10. Run on the RC: AUTH-07, AUTH-10, UPG-05."*
- **Stage 3:** *"Internal beta `<vc>` — tester checklist PASS (Pixel 3 + A55 + iPhone), 4-day soak, crash-free 99.7%, no leak/stall signal → cleared for prod."*
- ❌ Banned (hard-rule #5): *"deferred to next-build window"*, *"BrowserStack green so beta skipped."* Every Stage-3 owner case is run on real hardware or its gap is owner-accepted in writing.

**Gate:** a beta upload needs the Stage 1 agent cases green on both platforms, and no agent P0 FAIL in the mapped or triggered areas. Owner cases never block a beta. In policy mode, a fired trigger or a P0 `NOT RUN — no device` holds the PR for the owner (no auto-merge). **Promote** (beta → public/prod) needs the [production promotion gate](#production-promotion-gate).

---

## Rollout (don't boil the ocean)

1. **Stage 1 + runner scripts (week 1).** The smoke flows + `scripts/browserstack/{upload-app,run-maestro}.sh` + `device-sets.json` + `testID`s on the smoke-path components. Make it the boot-gate of record; update hard-rule #5 + the skill to match.
2. **Instrumentation (week 1–2).** Wire `useContentReadyWatchdog` to the reciter profile + Listen (#154); ship beta with diagnostics on / `diagnostics_mode` up (#152). This is the perf/freeze/#114 net — highest leverage, mostly already-built probes.
3. **Stage 2 flows (incremental).** **Initial set landed + verified on the Pixel 3 (6/6, 2026-06-30):** search-results (SRC-01), browse-all (LST-04), collection-grid (FLG-01), settings-subscreens (SET-01), theme (SET-02), mushaf-open-reader (MSH-01); system-playlist (SRC-03) is `wip` pending a testID (see `.maestro/README.md` Status). Add the remaining flows as each area is touched in a sprint (same PR — `qariah-post-sprint` Step 6.5). The catalog is the backlog: an `agent` case with "—" in its Maestro column is a flow to write. Until it has a flow, run it by its steps.
4. **Stage 3 formalization (before next prod-promote).** Tester checklist = the catalog's owner cases (3a), soak window + exit criteria (3c) enforced through the [production promotion gate](#production-promotion-gate), appProfiling trend wired.

---

## Release test plan template

Write one release test plan for each production candidate, at `planning/test-plan-<version>.md`. Keep it thin. It names the build and points to the catalog by case id. Do not copy a case into it: change the case in the catalog instead. Use these sections:

1. **Header** — the build under test (version, build number, commit, branch, PR). The production builds it is compared against, for each store. The delta (`<base>..HEAD`: commits, files, the main changes, and what is NOT in the build). The install channel for each platform, and how to check the version on the device.
2. **Stages and time for this build** — a table: stage, the cases that run, the owner time, the agent time, the devices.
3. **Rules for this build** — only what differs from the catalog rules R1–R6. Examples: the QF environment of the build, the **RC only** cases, a warning about a test device.
4. **Risk order** — the changes of this delta, highest risk first. Run the cases of each stage in this order.
5. **Fired risk triggers** — each trigger from `verification-tiers.md` that this delta fires, and the catalog areas it adds.
6. **Notes on catalog cases** — a value or an expectation that is true for this build only (for example a label, a flag variant, a migration).
7. **Expected visible changes** — the list that FLG-02 compares against.
8. **Exit criteria for this release** — only the criteria that 3c does not hold (for example the owner's open GATE 2 items).
9. **Known issues** — id, what you see, platform. Put beta-only behaviour in a second table.
10. **Coverage appendix** — each change in the delta → the case ids that cover it. Then the changes not tested on a device, with the reason.
11. **Verdicts** — the result of each claim that the plan checked, and of each case: pass, fail (with the defect link), or not run (with the reason). End with one go/no-go line.

---

## Cross-references
- [`docs/operations/verification-tiers.md`](./verification-tiers.md) — the pre-merge automated-gate axis this composes with, and the Stage 2 risk triggers
- [`.claude/skills/qariah-boot-gate-verify/SKILL.md`](../../.claude/skills/qariah-boot-gate-verify/SKILL.md) — the Stage-1 runner: local attached device first, BrowserStack smoke set as the fallback (its text says so since 2026-09-07)
- `qariah-sprint-kickoff` Step 4, `qariah-sprint-execute` Steps 1 and 4, `qariah-post-sprint` Steps 5, 6.5 and 6.6 — where the sprint process chooses, runs and reports the catalog cases
- [`feedback-graph.md`](./feedback-graph.md) — where Stage 1–3 sit in the end-to-end feedback → fix → publish → close graph (Tier 2 = Stage 1 + the mapped agent cases; the BrowserStack runner of Stage 2 is blocked, and a policy-mode run holds its PR when a trigger fires; Stage 3 → owner promote → `prod-close.mjs`)
- `hooks/useContentReadyWatchdog.ts` · `modules/qariah-anr-watchdog` · `services/diagnostics/memoryWatch.ts` — the Stage-3 field probes
- `config/featureFlags.ts` — source of truth for what's in scope
- TECH_DEBT #152 (dial diagnostics up — load-bearing for Stage 3) · #154 (content-watchdog → Listen/reciter)
- BrowserStack: [App Automate Maestro](https://www.browserstack.com/docs/app-automate/maestro) · [App Performance profiling](https://www.browserstack.com/docs/app-performance/getting-started/app-perf-app-automate)
