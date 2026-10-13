# Qariah v2 — Regression Test Plan (3-stage)

The **device + feature-coverage** companion to [`verification-tiers.md`](./verification-tiers.md). The tier doc is the *automated-gate* axis (tsc / Jest / lint / `/code-review`) that runs **pre-merge**. This is the *device-validation* axis that runs **per build / per publish**, structured as three stages:

```
   Tier 0/1 gates  (tsc · Jest · lint · /code-review)     pre-merge, unchanged
        │
   build RELEASE (signed APK + IPA)                       compile = the build gate, preserved
        │
   ▼ STAGE 1 — BOOT GATE        every build     LOCAL attached device preferred → else BrowserStack;
                                                launches past splash + renders + no crash, both platforms (= hard-rule #5)
   ▼ STAGE 2 — FULL REGRESSION  every publish   BrowserStack matrix — every enabled feature across the fleet
                                                + app-profiling (CPU / memory / FPS) trend
   ▼ STAGE 3 — INTERNAL BETA    every publish   real humans on real OEM devices + diagnostics telemetry
       Qariah Beta (TestFlight) + Play Internal   (freeze / leak / stall) + soak + sign-off
   ▼ promote → public beta / prod
```

**Design principle:** BrowserStack does **breadth** (does it work across the OEM/OS fleet you can't own — the Samsung One UI / Xiaomi MIUI bug class). Internal beta does **depth** (audio, background survival, perf, the things a cloud session structurally can't do) **+ observability** (we *instrument* for perf/freeze/leaks rather than gate on a brittle reproduction). This matches how Qariah has *always* found real bugs: testers + Sentry/PostHog/Play-vitals.

> **Note on hard-rule #5.** The boot-gate ("launches past splash, both platforms") runs on a **local attached device/emulator when one is available** (preferred — fast, free) and falls back to **BrowserStack** when none is attached. Either satisfies the gate; both platforms are mandatory either way. Device-specific launch failures across the Samsung/Xiaomi fleet are caught by the **Stage 2** BrowserStack regression, not here. This updates hard-rule #5 from "local both platforms" to "local-first, BrowserStack-fallback" — a **clarification, not a lapse**. The local [`qariah-boot-gate-verify`](../../.claude/skills/qariah-boot-gate-verify/SKILL.md) skill is the local runner; its cold-pressure section is being trimmed (disproven — see [Instrumentation](#instrumentation--observability--the-114--perf-answer)).

---

## Stage 1 — Boot gate (local-first · BrowserStack fallback)

| | |
|---|---|
| **Runs** | every build — each release APK/IPA, before it goes anywhere downstream |
| **Where** | **local attached device/emulator preferred** (fast, free — the Pixel 3 via `qariah-boot-gate-verify` / `android-device-smoke.sh` + a local `maestro test`); **BrowserStack** smoke set as fallback when no device is attached |
| **Devices (BS fallback)** | 3 Android (clean Pixel · Samsung One UI · Xiaomi MIUI) + 2 iOS (current iPhone Pro · iPhone SE) |
| **Flows** | the `flows/smoke/` Maestro suite — runs identically local or on BS: launch past splash · all 5 tabs render · browse → single-rewaya reciter → **surah rows render (not skeleton)** · open Mushaf (real glyphs) · one deep link · no crash |
| **Pass** | both platforms launch past splash, no crash marker, all smoke flows green |
| **#114** | verified *functionally* (warm) — the cold-pressure repro is **gone**; the field watchdog catches a real-world hang (see [Instrumentation](#instrumentation--observability--the-114--perf-answer)). Fleet breadth for device-specific launch failures is Stage 2, not here |

This is the hard-rule #5 gate, now matrix-wide. If Stage 1 fails on any device the build does not advance — same stop-condition the boot-gate skill always had.

---

## Stage 2 — BrowserStack full regression

> ### ⚠️ BLOCKED: App Automate is on the account, but its minutes are spent (re-verified 2026-09-07)
>
> **This whole stage is currently unavailable, and no amount of harness fixing changes that.**
> Read this before re-diagnosing a BrowserStack failure.
>
> The two BrowserStack products are not interchangeable:
>
> | | What it is | API |
> |---|---|---|
> | **App Automate** | automated test execution (Appium / Espresso / XCUITest / **Maestro**) | full REST API — upload app, upload suite, run on a device matrix, poll results. **This is what `scripts/browserstack/run-maestro.sh` needs.** |
> | **App Live** | a human interactively driving one real device streamed in a browser | **upload only** — there is NO API to start a session, tap, swipe, or run a flow |
>
> **The account HAS App Automate, and the Maestro runner is available on it.** It sits on the
> **Free** plan (`automate_plan: "Free"`, 5 parallel sessions). The trial minutes are spent, so
> `POST /app-automate/upload` returns **HTTP 403
> `BROWSERSTACK_TESTING_TIME_LIMIT_EXHAUSTED`** — and it returns that before it reads the file,
> so an empty POST reproduces it. The credentials are valid, and every read-only endpoint
> returns 200, so the block looks like a config bug when it is an entitlement one.
>
> Do **not** read this section as *"we do not have App Automate"*. We do. It has no minutes.
> The earlier version of this note said the subscription was App Live only; that was wrong.
> Endpoint reality (re-probed 2026-09-07):
>
> - `POST /app-automate/upload` → **403** `BROWSERSTACK_TESTING_TIME_LIMIT_EXHAUSTED` ← the block
> - `GET  /app-automate/plan.json`, `devices.json`, `maestro/v2/builds` → **200**
> - `POST /app-live/upload` → **200** (works)
> - `GET  /app-live/recent_apps` → **200** (works)
> - `GET  /app-live/plan.json`, `GET /app-live/devices.json` → **404** (do not exist)
>
> **Consequence:** automated Stage-2 regression across the OEM fleet requires buying an
> **App Automate** plan. Until then Stage 2 is *manual*: upload the release build to App Live
> and drive the Samsung One UI / Xiaomi MIUI devices by hand. That still covers the breadth
> Stage 2 exists for (the device-specific bug class), just without automation or a pass/fail gate.
>
> ### What the fleet cannot reach (device catalogue read 2026-09-07)
>
> Buy the plan for **breadth on the functional surface** — launch, render, navigate, start
> playback, across many OEMs and OS versions. Three limits are structural. They do not change
> when you pay:
>
> - **No Galaxy A-series, no itel, no TECNO, no Infinix.** Of 49 Android devices, Samsung
>   coverage is the S20–S26 flagships, the Tab range, one **Galaxy M32** and a Note 9. The
>   `vc1717` ANR cluster sits on itel and TECNO hardware, so this fleet cannot reproduce it.
>   A flagship pass there is a false all-clear, which is worse than no test.
> - **No audio, and no device lock.** A cloud session gives no audio output, and Maestro
>   cannot lock the screen or read the OS Now Playing card. The lock-screen ownership class
>   (TECH_DEBT #213) and any dual-audio defect stay out of reach at every stage.
> - **The low-end proxies are weak.** The closest are `Xiaomi Redmi Note 11`,
>   `Samsung Galaxy M32`, `Vivo Y21` and `Motorola Moto G71 5G`. Prefer the Redmi Note 11: it
>   is `2201117TG`, the largest single contributor to the memory-probe population. Below
>   Android 11 the fleet keeps only flagships, so low-end Android 10 coverage is gone.
>
> An ~$80 physical itel or TECNO buys more of the ANR signal than a plan does, because it is
> the hardware class that reproduces. Treat the plan as a standing breadth gate, not as an
> answer to a live audio defect.
>
> ```bash
> # stage a build for a manual App Live session (both platforms accepted)
> curl -u "$BROWSERSTACK_USERNAME:$BROWSERSTACK_ACCESS_KEY" \
>   -X POST https://api-cloud.browserstack.com/app-live/upload \
>   -F "file=@$HOME/qariah-releases/<build>.apk" -F 'data={"custom_id":"qariah-<version>"}'
> ```
>
> **What App Live still cannot do:** the v1→v2 user-data migration (needs a real QF account
> and persisted session state; App Live sessions are wiped between runs, and signing into a
> real account on a shared cloud device is not advisable). That signal only comes from field
> telemetry — which is why the daily triage loop's rollout watch
> ([`active-rollout.json`](./active-rollout.json)) treats it as the primary signal.
>
> The `scripts/browserstack/` harness was nonetheless repaired on first real use (5 devices
> that do not exist, an android+ios build split, a vacuous-pass guard, plus
> `validate-device-sets.mjs`). It is correct and ready the day App Automate is purchased.

| | |
|---|---|
| **Runs** | every publish (the functional content of Tier 2) — and the *full* device set on release candidates / after an upstream-absorption merge |
| **Devices** | The authority is [`scripts/browserstack/device-sets.json`](../../scripts/browserstack/device-sets.json), not this row — validate it with `validate-device-sets.mjs` before a run. Regression set: 7 Android (Smoke 3 + Redmi Note 11 + Vivo Y21 + OnePlus 11R + Galaxy Tab S9) + 5 iOS. **Full set** (RC/quarterly): 15–20 incl. S25 Ultra, Galaxy M32, Android 11→16 spread. **Until 2026-09-07 this row named an A55 and an A16; BrowserStack carries no Galaxy A-series at all** — see the fleet note above. |
| **Flows** | the `flows/regression/*` Maestro suites — **all enabled features** ([coverage matrix](#feature-coverage-matrix), Stage-2 rows) |
| **Instrumentation** | enable `appProfiling` → CPU / memory / FPS / app-size per session + **build-over-build trend comparison** (auto-flags a gross perf or memory regression). *Caveat: BrowserStack documents profiling for Appium/Espresso/XCUITest; confirm it captures for the Maestro runner — if not, rely on Stage-2 device logs + the Stage-3 field probes for the perf signal.* |
| **Pass** | all flows green across the set · no crash · profiling within trend (no CPU/memory/FPS cliff vs the last build) |

---

## Stage 3 — Internal beta (depth + observability)

The physical-depth layer + the perf/leak observability net + the soak. **Channels:** Qariah Beta on TestFlight (`com.qariah.app.beta`) + Play **Internal Testing** (`com.qariah.app`, internal track). Never public-beta/prod from this stage.

### 3a — Tester checklist (the depth rows BrowserStack can't do)

Run on real OEM hardware ([roster](#device-matrix)). Each tester records **device + OS version**. These are the 🔴 rows — a cloud session structurally can't do them (sessions are short-lived & wiped per run; audio output is limited to select devices/browsers; no dev-settings; no OEM battery manager; no cross-app; real-account auth risk):

- **Audio** — output plays, no stutter at onset, gapless across tracks, speed/scrub sound correct
- **Background** — continues backgrounded + screen-locked (minutes); **OEM battery-kill survival + prompt** (Samsung "Sleeping apps" / MIUI) — the *signature* bug class
- **Media controls** — notification + lock-screen transport (play/pause/skip), persists across backgrounding
- **Follow-along** — highlight tracks audio (rewaya with timing); sleep-timer countdown fires
- **Downloads/offline** — download → play with network off
- **User-state** — v1 restore on first sign-in; sync round-trip; export → import; **persists across reinstall/update** (no deleted-note resurrect)
- **iOS sign-in persistence (#207)** — consent → stays signed-in → Settings reachable
- **Perf feel** — no jank/freeze on a real low-RAM device (Pixel 3), release build (hard-rule #15)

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

- soak ≥ **3–7 days** on internal beta
- tester checklist signed off (or each gap explicitly accepted in writing by the owner)
- **no new crash-class** in Sentry; crash-free sessions ≥ the release-health threshold
- **no leak signal** — no monotonic memory climb / OOM cluster from the memory probe
- no `screen-content-stalled` spike vs the prior build
- no rise in the main-thread stall RATE vs the prior build: Android `cold_start_began` with `prev_process_main_thread_stalls` > 0 ÷ Android `cold_start_began` with `prev_process_watchdog_ran`, grouped by `prev_process_build` (not by the event's own build: after an update, the first cold start reports the old build's process) (or `main-thread-stall` events on builds before #217). The first build with #217 has no baseline, because the build before it sent events and no record. Do not use the count of Sentry events tagged `main_thread_stall_seen:true` as a rate: the tag stays on for the whole process, so it counts other events, and zero tagged events does not mean zero stalls
- Play vitals not regressed (crash-rate / ANR-rate under Google's bar)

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

## Device matrix

Grounded in the live fleet (CLAUDE.md S34: Android 11 ≈40%, 14 ≈33%; OnePlus/Samsung/Xiaomi ≈87%; 3 GB+ RAM; nobody < Android 10; minSdk 24).

**BrowserStack — Android** (as the fleet actually stood on 2026-09-07): Smoke (3) Pixel 8 · Galaxy S23 · Redmi Note 11 · Regression (7) + Vivo Y21 + OnePlus 11R + Pixel 6 + Galaxy Tab S9 · Full (10) + S25 Ultra + Galaxy S24 + Galaxy M32 + Android 11→16 spread. No Galaxy A-series exists on the fleet; the A55/A16 this line named before are a physical-device task.
**BrowserStack — iOS:** Smoke (2) iPhone 15/16 Pro · iPhone SE · Regression (4) + iPhone 12/13 + iPad · Full (6+) + iOS 16→latest + iPad Pro.
**Beta tester roster (physical, Stage 3):** Pixel 3 (`8BNX1CU9Z`, low-RAM reference) · Samsung A55/A35 (OEM battery-kill, RTL #140) · Xiaomi Redmi Note 9 (slow-SoC freeze) · **an itel or TECNO handset — the `vc1717` ANR cluster hardware, absent from BrowserStack and from the lab** · an iPhone (+ older SE/12) for iOS background/auth/perf. Every device on this line is one BrowserStack cannot supply; that is why the roster exists.

---

## Feature coverage matrix

Every **enabled** feature (disabled flags excluded — see [out of scope](#explicitly-out-of-scope-disabled-flags)). **Stage**: 1 = BS boot · 2 = BS regression · 3 = internal beta · 2+3 = BS functional + beta depth. **How**: M = Maestro flow · ✋ = tester checklist · 📈 = telemetry probe. † = needs the *Full* device set (RC/quarterly).

### A. Launch, navigation & deep links
| # | Flow / check | Stage | How |
|---|---|---|---|
| A1 | Cold launch → past splash → Listen renders (across matrix) | 1 | M |
| A2 | Switch all 5 tabs; each renders | 1 | M |
| A3 | Single-rewaya reciter surah rows render <6s (#114) — functional across matrix | 1 | M |
| A3b | #114 in the field: skeleton-never-renders self-reports | 3 | 📈 (content-watchdog) |
| A4 | Deep link `/quran/[surah]` → Mushaf at surah | 1 | M |
| A5 | Deep link `/quran/[surah]/[ayah]` highlights verse | 2 | M |
| A6 | Deep link `/reciter/[slug]/[surah]` pre-selects rewaya+surah | 2 | M |
| A7 | Deep link **from another app** / universal link | 3 | ✋ |
| A8 | Session restore on cold start (tab, player pos, page, verse) | 3 | ✋ |

### B. Onboarding & auth
| # | Flow / check | Stage | How |
|---|---|---|---|
| B1 | Welcome → Skip → Listen (no sign-in required) | 1 | M |
| B2 | Onboarding funnel events fire | 2 | M + Jest |
| B3 | What's New on version bump; re-viewable in Settings | 2 | M |
| B4 | QF sign-in round-trip (throwaway account) | 2 | M |
| B5 | **iOS** sign-in persists + Settings reachable (#207) | 3 | ✋ |
| B6 | Sign-out modal → token cleared, local state kept | 2 | M |

### C. Listen / browse / catalog
| # | Flow / check | Stage | How |
|---|---|---|---|
| C1 | Home rows render + auto-hide when empty | 2 | M |
| C2 | Browse-by-Rewaya → plays rewaya set | 2 | M |
| C3 | Browse-by-Country → filtered list | 2 | M |
| C4 | Browse All grid renders + scrolls | 2 | M |
| C5 | Browse All Surahs → search → open Mushaf | 2 | M |
| C6 | Reciter-face collage renders | 2 | M (+ 3 ✋ perf) |
| C7 | Continue-Listening row + resume | 3 | ✋ |

### D. Reciter profile
| # | Flow / check | Stage | How |
|---|---|---|---|
| D1 | Single-rewaya: hero + chips + surah list | 1 | M |
| D2 | Multi-rewaya: tabs switch, each list renders | 2 | M |
| D3 | Info chips (country/translations/specialization) | 2 | M |
| D4 | Favorite (star) toggles + persists | 2 | M |
| D5 | Share reciter → share sheet + deep link | 3 | ✋ |

### E. Mushaf reader
| # | Flow / check | Stage | How |
|---|---|---|---|
| E1 | Open Mushaf → DigitalKhatt/Skia page renders (real glyphs) | 1 | M |
| E2 | Page nav: slider, next/prev, swipe | 2 | M |
| E3 | Jump-to-page (clamps [1,604]) | 2 | M |
| E4 | Jump-to-surah | 2 | M |
| E5 | List ↔ Page view toggle | 2 | M |
| E6 | Inline translations show/hide + reorder | 2 | M |
| E7 | Inline tafseer show/hide + picker | 2 | M |
| E8 | Mushaf settings (font/line/style/theme) | 2 | M |
| E9 | Immersive: hide chrome, pinch-zoom, swipe | 2+3 | M (+ ✋ zoom) |
| E10 | Follow-along highlight during playback | 3 | ✋ |
| E11 | Mushaf renders across sizes / RTL † | 2 | M |

### F. Verse actions / notes / reflections / community
| # | Flow / check | Stage | How |
|---|---|---|---|
| F1 | Long-press → VerseActionsSheet (all rows) | 2 | M |
| F2 | Copy ayah / copy+translation / share verse | 2 | M |
| F3 | Bookmark → Collection › Bookmarks | 2 | M |
| F4 | Personal note add/edit/remove → Collection › Notes | 2 | M |
| F5 | Publish reflection (signed-in) → Collection › Reflections | 2 | M |
| F6 | Community reflections inline + "view all" modal | 2 | M |
| F7 | Tafseer overlay renders | 2 | M |
| F8 | Translation overlay renders | 2 | M |
| F9 | Word-by-word overlay (rewaya with timing) | 2 | M |
| F10 | Similar verses sheet | 2 | M |
| F11 | Note/reflection delete propagates to QF (no resurrect) | 3 | ✋ |

### G. Audio player
| # | Flow / check | Stage | How |
|---|---|---|---|
| G1 | Browse → tap surah → playback starts (state=playing) | 2+3 | M (state) + ✋ (audio out) |
| G2 | Mini-player → full player sheet expands | 1 | M |
| G3 | Play / pause / resume (3→2→3) | 2+3 | M + ✋ |
| G4 | Skip prev / next | 2 | M |
| G5 | Progress scrub / seek | 2+3 | M + ✋ |
| G6 | Playback speed 0.5×–2.0× | 3 | ✋ (audible) |
| G7 | Repeat off/one/all | 2 | M |
| G8 | Shuffle (playlist mode) | 2 | M |
| G9 | Queue view / reorder / swipe-remove | 2 | M |
| G10 | Love / download / add-to-playlist from player | 2 | M |
| G11 | In-player Quran text + follow-along + tap-to-Mushaf | 3 | ✋ |
| G12 | Sleep timer (presets + custom + countdown) | 3 | ✋ |
| G13 | Audio-onset: no underrun cluster | 3 | ✋ 📈 |
| G14 | Gapless / no stutter across track boundary | 3 | ✋ |

### H. Background audio & media controls — Stage 3 entirely
| # | Flow / check | Stage | How |
|---|---|---|---|
| H1 | Audio continues backgrounded | 3 | ✋ |
| H2 | Audio continues screen-locked (minutes) | 3 | ✋ |
| H3 | Media notification transport | 3 | ✋ |
| H4 | Lock-screen media controls | 3 | ✋ |
| H5 | OEM battery-kill survival + prompt (Samsung/Xiaomi) | 3 | ✋ |
| H6 | Process-death → `playback-killed` sentinel + prompt | 3 | ✋ 📈 |
| H7 | No main-thread freeze on play (Redmi class) | 3 | 📈 (anr-watchdog) |

### I. Collection / favorites / downloads / playlists
| # | Flow / check | Stage | How |
|---|---|---|---|
| I1 | Collection grid renders all categories | 2 | M |
| I2 | Favorite reciters (add/remove) | 2 | M |
| I3 | Download → appears → play offline | 3 | ✋ |
| I4 | Downloads by reciter sub-view | 2 | M |
| I5 | Loved recitations | 2 | M |
| I6 | Playlist CRUD (create/add/reorder/rename/delete/share) | 2 | M |
| I7 | Download management (remove, priority) | 2 | M |

### J. Search & filters
| # | Flow / check | Stage | How |
|---|---|---|---|
| J1 | Search → real-time surah + reciter results | 2 | M |
| J2 | Tap result → correct destination | 2 | M |
| J3 | Filters: Country, Rewaya (Style hidden in Qariah) | 2 | M |
| J4 | System-playlist detail | 2 | M |

### K. Settings & sub-screens
| # | Flow / check | Stage | How |
|---|---|---|---|
| K1 | Settings index renders all sections | 1 | M |
| K2 | Mushaf Settings sub-screen | 2 | M |
| K3 | Translations & Tafaseer (reorder/enable/select) | 2 | M |
| K4 | Default Reciter / Reciter Choice | 2 | M |
| K5 | Background Playback row + guide (Android) | 3 | ✋ |
| K6 | Storage (sizes, clear cache) | 2 | M |
| K7 | Write a Review → store flow | 3 | ✋ |
| K8 | Help & Support / Feature Requests → mail composer | 2+3 | M (open) + ✋ (mail) |
| K9 | What's New / About / Credits | 2 | M |
| K10 | Theme picker (light/dark/sepia/system) | 2 | M |
| K11 | Analytics opt-out toggle flips + persists | 2 | M + Jest |

### L. User-state sync / v1 restore / export-import — Stage 3
| # | Flow / check | Stage | How |
|---|---|---|---|
| L1 | Sign-in → v1 restore modal → merge | 3 | ✋ |
| L2 | Retry restore (Settings › Your Data) | 3 | ✋ |
| L3 | QF user-state sync round-trip | 3 | ✋ |
| L4 | Export → JSON share sheet | 3 | ✋ |
| L5 | Import JSON → preview → merge | 3 | ✋ |
| L6 | State persists across reinstall / update | 3 | ✋ |

### M. Responsive / tablet / RTL / theming
| # | Flow / check | Stage | How |
|---|---|---|---|
| M1 | Tablet sidebar nav + mini-player footer † | 2 | M |
| M2 | Max-width container on all tab routes † | 2 | M |
| M3 | Portrait lock except Mushaf; re-lock on exit | 3 | ✋ |
| M4 | RTL / Arabic rendering across devices (#140) † | 2 | M |
| M5 | System font-scaling doesn't break layout † | 2 | M |
| M6 | Dark/sepia themes across screens † | 2 | M |

### N. Cross-cutting non-functional
| # | Flow / check | Stage | How |
|---|---|---|---|
| N1 | Cold-start TTI within budget (release) | 2+3 | 📈 (appProfiling + Play vitals) |
| N2 | Scroll smoothness / no jank on low-RAM | 3 | ✋ 📈 |
| N3 | No OOM / **leak** under pressure | 2+3 | 📈 (appProfiling + memory probe) |
| N4 | No crash-on-launch across the matrix | 1 | M |
| N5 | Telemetry sanity (no dev-env noise, diagnostics gated) | — | Jest + Sentry |

---

## Explicitly out of scope (disabled flags)

OFF in `config/featureFlags.ts` — testing them is a false signal: `adhkar` · `ambientAudioOverlay` · `userUploads` (+ share-intent upload) · `wordByWordTransliteration` · `pushNotifications` · `coloredHighlights` · `qariahRecitationStyleFilter`. (The Browse-by-Translation row is hidden by `homeRowConfig` `enabled: false`, not by a flag.)

**Maintenance hook:** a flag flipping ON owes its Maestro flow + matrix row in the same PR; flipping OFF deletes its flow. Keep the matrix and the flags in lockstep (the [`config/__tests__/branding-invariants.test.ts`](../../config/__tests__/branding-invariants.test.ts) "one assertion per invariant" model).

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
> Flows lean on text/structural selectors today. Stable `testID`s on cards/rows/player controls are the next step to unlock the backlog flows (browse-by, player G-series, J4) — see `.maestro/README.md` § testID prerequisites. Maestro text is **full-match regex** (wildcard partials: `".*JUZ.*"`).

---

## Reporting & sign-off

Record each stage like boot-gate evidence (verification-tiers.md §"Record the tier you ran"), in the handoff / retro / `ACTIVE_SPRINTS` row:
- **Stage 1:** *"BS boot gate PASS @ `<sha>` — 5/5 devices launch past splash, 0 crash."*
- **Stage 2:** *"BS regression PASS — 12/12 devices, all flows green, appProfiling within trend (mem +2%, FPS flat)."*
- **Stage 3:** *"Internal beta `<vc>` — tester checklist PASS (Pixel 3 + A55 + iPhone), 4-day soak, crash-free 99.7%, no leak/stall signal → cleared for prod."*
- ❌ Banned (hard-rule #5): *"deferred to next-build window"*, *"BrowserStack green so beta skipped."* Every Stage-3 ✋ row is run on real hardware or its gap is owner-accepted in writing.

**Gate:** publish (push to internal beta) requires Stages 1 + 2 green. **Promote** (beta → public/prod) requires Stage 3 exit criteria met.

---

## Rollout (don't boil the ocean)

1. **Stage 1 + runner scripts (week 1).** The smoke flows + `scripts/browserstack/{upload-app,run-maestro}.sh` + `device-sets.json` + `testID`s on the smoke-path components. Make it the boot-gate of record; update hard-rule #5 + the skill to match.
2. **Instrumentation (week 1–2).** Wire `useContentReadyWatchdog` to the reciter profile + Listen (#154); ship beta with diagnostics on / `diagnostics_mode` up (#152). This is the perf/freeze/#114 net — highest leverage, mostly already-built probes.
3. **Stage 2 flows (incremental).** **Initial set landed + verified on the Pixel 3 (6/6, 2026-06-30):** search-results (J1/J2), browse-all (C4), collection-grid (I1), settings-subscreens (K1/K2), theme (K10), mushaf-open-reader (E1); system-playlist (J4) is `wip` pending a testID (see `.maestro/README.md` Status). Add the remaining `flows/regression/*` as each area is touched in a sprint (same PR — `qariah-post-sprint` Step 6.5). The matrix is the backlog; until a row's flow exists, run it in App Live manually.
4. **Stage 3 formalization (before next prod-promote).** Tester checklist as a shared doc, soak window + exit criteria enforced, appProfiling trend wired.

---

## Cross-references
- [`docs/operations/verification-tiers.md`](./verification-tiers.md) — the pre-merge automated-gate axis this composes with
- [`.claude/skills/qariah-boot-gate-verify/SKILL.md`](../../.claude/skills/qariah-boot-gate-verify/SKILL.md) — the Stage-1 runner: local attached device first, BrowserStack smoke set as the fallback (its text says so since 2026-09-07)
- [`feedback-graph.md`](./feedback-graph.md) — where Stage 1–3 sit in the end-to-end feedback → fix → publish → close graph (Tier 2 = Stage 1; Stage 2 drawn as blocked; Stage 3 → owner promote → `prod-close.mjs`)
- `hooks/useContentReadyWatchdog.ts` · `modules/qariah-anr-watchdog` · `services/diagnostics/memoryWatch.ts` — the Stage-3 field probes
- `config/featureFlags.ts` — source of truth for what's in scope
- TECH_DEBT #152 (dial diagnostics up — load-bearing for Stage 3) · #154 (content-watchdog → Listen/reciter)
- BrowserStack: [App Automate Maestro](https://www.browserstack.com/docs/app-automate/maestro) · [App Performance profiling](https://www.browserstack.com/docs/app-performance/getting-started/app-perf-app-automate)
</content>
