# Qariah Observability & Triage-Bot Expert Review — 2026-06-14

**Method.** Five independent domain experts (Reliability/SRE, Growth/User-Journey, Android, iOS, Observability-Program) each reviewed the live signals for their domain **without being primed** with what the team already knows. Each (1) analyzed the raw data, (2) critiqued the triage bot, and only **then** (3) reconciled against a sealed list of known issues. They hit live APIs (Sentry EU, PostHog US, Play Developer Reporting, App Store Connect), read the actual triage scripts, and compared against the ~56 bot-filed GitHub issues. This document synthesizes them; the five full reports are preserved verbatim at the bottom.

Data sources: Sentry `de.sentry.io` (qariah/qariahv2), PostHog US cloud, Google Play Developer Reporting API, App Store Connect API, and `gh` issue corpus. All numbers below are what the experts observed live on 2026-06-14 unless noted.

> **Confidence note.** A few decision-grade claims (vc1255 = 7.07% crash rate; App Store reviews are 100% v1; the cold-start culprit = Tafseer DB) come from live expert queries and are worth a 5-minute human confirm before acting — pointers are in each section.

---

## Executive summary (the 30-second read)

**The triage system is six well-built collectors with no shared brain.** Each lane (Sentry, PostHog, Play-vitals, Play-reviews, App-Store-reviews, TestFlight) is deterministic, deduped, capped, and secret-clean — genuinely good engineering *in isolation*. But at the seam they fail three ways, and every expert hit the same wall independently:

1. **Fragmentation** — one root cause becomes N issues across lanes. **35 of 56 open issues (63%) collapse into just ~5 root causes.** A maintainer sees 56 problems; there are ~12.
2. **No lifecycle** — nothing auto-closes. When build 1318's freeze fix verifies, **none of the ~9 issues it spawned will close** (no issue even references build 1318). Fixed problems linger forever.
3. **Re-filing** — unstable upstream IDs (Play `errorIssueId` changes across windows; Sentry splits one message into 4 shortIds) defeat the dedup, which is the mechanical cause of the **06-13/14 issue flood**.

Fixing those three at the system seam (correlation + stable-signature dedup + auto-lifecycle) collapses the tracker from 56 → ~12 actionable threads and lets shipped fixes retire their own tickets.

**Five genuinely-new facts the fresh eyes surfaced that the team did not already have:**

| # | New fact | So what |
|---|---|---|
| 1 | **The cold-start culprit is now named: `Tafseer DB`.** The S34.1 `slow_init_service` probe has matured (builds 1307→1318) and consistently names Tafseer DB as the dominant stalling init service. | The #144 "lazy-open off-Listen DBs" fix was *gated on this field data* — **the gate is satisfied.** Ship it; it's evidence-backed, not hypothetical. |
| 2 | **Prod build vc1255 has a 7.07% user-perceived crash rate — 6.5× Google's 1.09% bad-behavior bar — and it is invisible** because no tool queries Play's rate metric set. The driver (media3 OOM) is **NOT** a low-RAM story (it inversely correlates with RAM; worst on 6-8 GB Samsung/Android-16). | The single most important Android fact, currently unseen. Reframe #7 from passive "monitoring" to active root-cause; add rate-awareness to the bot. |
| 3 | **D7 retention = 5%, D1 = 19%; 49% of installers never tap a single reciter.** WAU tracks installs ~1:1 (leaky bucket). Entirely uninstrumented and unmonitored. | This — not the crash backlog — is the metric that decides whether the beta becomes a product. |
| 4 | **The "critical App Store ★1 catalog bug" (#114 Zaynab Talha "surah removed") is a v1 phantom** — a 2025-03-03 review of the *Flutter v1* app (the public App Store build is still v1; v2 is TestFlight-only). Meanwhile a **real** iOS fatal (`MMKV App Group`, iPhone 16 Pro, build 1293) **silently recurred after being closed**. | The bot is pointing iOS triage at noise while hiding a real fatal. Fix v1/v2 attribution + add reopen-on-recurrence. |
| 5 | **The documented Claude root-cause "enrich" step does not exist** in the live `diagnostics-watch.yml` — it was dropped when that workflow superseded `sentry-triage.yml`, but the docs + scripts still expect it. | The program silently runs without the auto-root-cause layer it claims. Wire it or delete the references. |

**The reconciliation verdict:** the team's *root-cause understanding is excellent* (the expo-audio `runBlocking` deadlock, the PostHog artifacts, the dev/sim noise class are all correctly understood). What's inadequate is the **triage system's handling of that knowledge** — it can't group what the team already knows is one bug, can't retire what the team already fixed, and re-alarms on what the team already debunked.

---

## Part A — Consolidated recommendations

### Set 1 — Triage-bot / observability-system improvements (the explicit ask)

Prioritized by leverage. "Experts" = which of the five independently called for it.

| Rank | Recommendation | Why / leverage | Experts | Where |
|---|---|---|---|---|
| **1** | **Cross-source correlation layer.** A 7th `diagnostics-watch.yml` job (`scripts/incident-correlate.mjs`) that maps every filed issue to a canonical `incident:<key>` (`cold-start-hang`, `memory-oom`, `js-thread-freeze`, `bg-audio-kill`, `ios-first-ayah`) using the regex families **already in the lane KNOWLEDGE maps**, and files/links one umbrella issue per incident. | Collapses 35/56 fragmented issues into ~5 threads. The mapping already exists as prose — promote it to a label. | Observability, SRE, Android, iOS (all) | new `scripts/incident-correlate.mjs` |
| **2** | **Stable-signature dedup.** Dedup on a hash of the crash *signature* (`normalize(cause)+normalize(location)+type`) instead of the unstable upstream id (Play `errorIssueId`, Sentry shortId). | This is the *mechanical* fix for the 06-13/14 re-file flood — proven: one OOM class carried 3 different Play markers across closed/open issues. | Observability, Android, SRE | `play-vitals-triage.mjs`, `sentry-triage.mjs` |
| **3** | **Auto-lifecycle: resolve-on-quiet + close-on-fix + reopen-on-recurrence.** New `scripts/triage-lifecycle.mjs`: close an issue when its source signal is silent ≥N days (or quiet on builds ≥ a recorded `fixed-in:<build>`); **reopen** when a closed signature recurs on a newer build. | Lets build 1318's fix actually retire the ~9 freeze/cold-start issues; catches the QARIAHV2-P recurrence the bot is currently blind to. | all five | new `scripts/triage-lifecycle.mjs` |
| **4** | **Play vitals rate-awareness.** Each run, pull `crashRateMetricSet`/`anrRateMetricSet` per versionCode; stamp every issue with the build's actual rate + "×over Google's bar"; auto-escalate to `severity:critical` over 1.09% crash / 0.47% ANR. | Surfaces the invisible vc1255 7.07% crash. Severity is currently pure user-count, blind to Google's bars. Gives the prod-promote gate a rate alarm. | Android | `play-vitals-triage.mjs` (model the calls on `play-vitals.mjs`) |
| **5** | **PostHog: per-user funnels + `--min-baseline-users` floor + cohort-maturity + dev/sim ingestion guard.** Replace `count(event)/count(app_opened)` ratios with per-user conversion; skip comparisons where the baseline is <~30 distinct users; add a `__DEV__`/`isDevice` guard to PostHog ingestion (currently **only Sentry** drops dev/sim). | Permanently kills the recurring #149/#163/#174 measurement-artifact false-alarm class (#174's baseline was 11 users / 102 opens vs 169 users / 900 opens). | Growth, Observability | `posthog-triage.mjs`, `services/analytics/AnalyticsService.ts` |
| **6** | **Release-health lane + promote gate.** `scripts/release-health.mjs` reads Sentry crash-free sessions/users per release, files when the documented §3 thresholds fail (≥99.5% sessions / ≥99.0% users), and **blocks `promote-beta-to-prod.yml`**. | The richest, denominator-honest, artifact-immune signal — already instrumented (`enableAutoSessionTracking:true`) and documented as the launch gate, but queried by nothing. Directly relevant to the live 1307/1318→prod decision. | Observability, Growth | new `scripts/release-health.mjs` |
| **7** | **App Store v1/v2 attribution + auto-sweep phantoms.** Keep `appstore-reviews` paused until v2 is public; gate on the review's app-version, not a date sentinel; **auto-close #99/#111/#114 as v1 phantoms.** | The lane manufactured phantom *critical* iOS content bugs from 2022–2025 v1 reviews. | iOS | `appstore-reviews-triage.mjs` |
| **8** | **Wire or delete the `claude-enrich` job.** Either add the job the docs/scripts already expect (the `filed=` outputs are sitting unused) or remove the three doc/header references. | The program documents an auto-root-cause layer that doesn't run. | Observability | `diagnostics-watch.yml`, `docs/operations/diagnostics-and-release-health.md` |
| **9** | **Surface the tags the app already collects.** Render `slow_init_service`, `boot_step`, `device_tier`, `is_low_ram`, `app_memory` (PSS) in the issue body for cold-start/OOM categories — they're collected but never shown. Severity on the *collapsed signal's* summed reach; floor any `fatal` at `high`. | The cold-start answer (Tafseer DB) and the OOM memory context are buried; the `memoryWatch.ts` investment is stranded. | SRE, Observability | `sentry-triage.mjs` (`TAG_KEYS`, `classify()`) |
| **10** | **Categorize + dedup TestFlight feedback; add a review-sentiment/theme digest.** Keyword-categorize free-text (audio/download/loading/content/UX-regression) → label + severity; dedup cross-tester duplicates; weekly digest of rating trend + recurring asks (the `es`/Spanish demand recurs). | Feedback is transcribed at flat severity today; the content-defect pair #115+#110 and the regression #123 deserve higher signal; praise/sentiment is discarded. | iOS, Observability | `testflight-feedback-triage.mjs`, `play-reviews-triage.mjs` |

### Set 2 — Product/engineering actions the fresh analysis surfaced

These came out of the Phase-2 reconciliation as **genuinely new or under-appreciated** — worth acting on independent of the bot.

| Priority | Action | Evidence | Source |
|---|---|---|---|
| **P0** | **Ship #144 — lazy-open the off-Listen-path DBs (Tafseer DB first).** The cold-start gate is satisfied: `slow_init_service` names Tafseer DB through build 1318. Cold-start hang is the #1 user-impacting reliability problem (~57 user-hits), concentrated on **OnePlus 8 Pro / Android 11**. | SRE (probe matured), Android (co-occurs with ANR) | |
| **P0** | **Promote build 1318 to prod once the tester verifies** (#36) — drains the vc1251 `nativePollOnce` ANR (u=122+61) and the freeze. The fix (`patches/expo-audio+55.0.8.patch`, `Looper.myLooper()` guard) is verified-correct in-binary. | Android, SRE | |
| **P1** | **Actively root-cause the media3 OOM — it is NOT a low-RAM wave.** vc1255 @ 7.07% crash; inverse RAM correlation (3-4 GB = 1.14% vs 6-8 GB = 5.42%); worst on Samsung/Android-16. Audit media3 `LoadControl`/allocator buffer caps + image/Skia retention. `largeHeap` is already on and doesn't help. | Android | |
| **P1** | **Treat new-user retention/activation as the headline product problem.** D7 = 5%, D1 = 19%; 49% of installers never open a reciter (but post-reciter conversion is tight at ~41% activation). The fix is **first-run discovery/onboarding** (land users on a reciter/surah), not audio. **Add onboarding instrumentation** (`onboarding_started/step/completed/skipped`) — none exists. | Growth | |
| **P2** | **Fix QARIAHV2-P** — `MMKVPlatformContext.getAppGroupDirectory` fatal recurring on iPhone 16 Pro (build 1293); the App Group container (share-extension `group.com.qariah.*`) is unavailable when MMKV resolves it at init. Closed as #69, silently back. | iOS | |
| **P2** | **First-ayah / Bismillah content defect** (#115 "audio didn't play / first ayah missing vowels" + #110 "supposed to be Bismillah", 2 independent testers) — a catalog/data-rendering defect, public-launch ★1 risk. Re-rank from medium → high. | iOS | |
| **P2** | **Confirm + close the PostHog −41% alarm (#174) as an artifact** — per-user activation is flat at ~41% across all windows; the "drop" is an 11-user baseline + a session-resume denominator. Same class as the debunked #149/#163. | Growth | |
| **P3** | **Suppress QF-403 log spam at `beforeSend`** — QARIAHV2-H (`my-posts`, 74 ev/14 u) and -15 (`posts/feed`, 33 ev) are correctly *unfiled* but not *suppressed*; they dominate the Sentry dashboard. Mirror the bot's ignore-list into `beforeSend` (as already done for `posts-restore`/`notes-restore`). | SRE, iOS | |
| **P3** | **Fire `search_performed` on submit/debounce, not per keystroke** (one tester typing an email produced ~1,900 events) — data hygiene + protects any future search funnel. | Growth | |

---

## Part B — Full expert reports

The five reports below are preserved as written (independent Phase 1 → reconciled Phase 2).

---

### 1. Reliability / SRE Expert (Sentry)

**Reliability picture.** Prod data is clean — the dev/sim filter works (`environment=development` unresolved 14d = 0; `device.simulator:true` = 0; no-filter total 26 = production-filter total 26). 26 unresolved prod issues / 283 events / ~124 user-hits over 14d (matches the weekly "244 errors"). Minified titles mislead — decoded and collapsed by signal, the top problems:

1. **Cold-start / splash / init-hang cluster — #1 by reach, fragmented across 7 Sentry issues**: `slow-cold-start` (G 37ev/33u, N 3/3, 11 1/1), `splash-hide-timeout` (S 18/13, 10 5/1), `app-init-service-timeout` (12 5/5), `boot-not-completed` (W 1/1) ≈ 70 events / ~57 user-hits. Sharp concentration on **OnePlus 8 Pro / Android 11**. Spread across every build 1277→1318 → device/OS-bound, not a build regression. **The `slow_init_service` probe has matured: post-1307 builds name `Tafseer DB` as the dominant stalling service (1307/1309/1310/1313/1314/1318), Uploads Service + Verse Annotations secondary; `boot_step=catalog-ready` 36/37.** The field data the #144 fix was gated on has arrived.
2. **diagnostic-js-stall — JS-thread freeze**, fragmented across 4 issues (J 57/20, V 11/4, T 2/2, 14 1/1) ≈ 71 ev / ~27 u. Diagnostic-build-only by design (over-represented vs fleet), every event a felt freeze. Live through 1314; **zero on 1318** in window.
3. **QARIAHV2-15 `/posts/feed` 403 "token expired" (33 ev)** = the weekly "Escalating (32)" item, but it's **one user, iOS, build 1305 only** (a superseded build) — event-velocity from a single client's retry loop. `error`-level logging for an expected token expiry = poor hygiene.
4. **iOS build-1293 boot triple-fatal** — P (`MMKV getAppGroupDirectory threw`), Q (`C++ JSError null`), R (`markBootStarted of undefined`) are the **same user, same session, iPhone18,1 / iOS 26.5 / build 1293**; Q+R fire at the identical timestamp. One boot-time native-init failure surfacing three ways. Clean reproducer.
5. **QARIAHV2-C ExpoScreenOrientation** (14/6), Android, older builds, tapering.
6. **QARIAHV2-X playback-killed-in-background** (X 6/6 + 13 1/1), concentrated on the A35 the fix was verified on, **still firing on 1318** (telemetry working as designed).
7. **QARIAHV2-H `postsRestore /my-posts` 403** — 74 ev / 14 u, highest single frequency, last seen today — correctly classed as sync-noise but the `beforeSend` drop isn't catching this exact path.
8. **QARIAHV2-F ANR** carries `release=None / dist=None` → the Android native-manifest release-tagging gap; can't pin to a build.

**Triage-bot critique.** Scripts are strong where it counts (deterministic noise filter, dedup, cap, curated knowledge map, smart `MESSAGE_ALLOWLIST` for report-only warnings). Gaps: **(1) dedup key too literal** — Sentry splits one logical message into N issues (G/N/11 = three "slow-cold-start"; J/V/T/14 = four "diagnostic-js-stall"), bot files each at different severities (#164 high / #169 medium / #175 low for ONE hang). Add a second dedup layer on the normalized signal token → comment instead of re-file. Collapses ~14 Sentry issues to ~6. **(2) severity per-issue, so fragments under-rate** — compute on the collapsed signal's summed reach. **(3) no lifecycle** — file-only, nothing auto-resolves; add resolve-on-quiet + honor Sentry `is:resolved`. **(4) probe tags not surfaced** — add `slow_init_service`/`boot_step`/`device_tier`/`is_low_ram` to `TAG_KEYS`. **(5) default `--window=24h` splits clusters across daily runs** — run Sentry lane at 14d. **(6) no same-session correlation** (the 1293 P/Q/R triple filed as 3 unrelated issues).

**Reconciliation.** Cold-start handling is adequate in intent but **stale in conclusion** — the gate is now satisfied (Tafseer DB), ship #144. Freeze fix on 1318 consistent with "no 1318 events" but the bot can't confirm "went quiet on 1318" and won't close the 4 fragments → lifecycle rec pays off here. Genuinely new: the 1293 iOS triple-fatal as a correlated unit; the Tafseer-DB conclusion; the still-leaking `postsRestore`. **Single rec:** *Ship #144 (gate satisfied, Tafseer DB named) and in the same pass add signal-level dedup + a "fixed-in-build / signal-quiet" auto-resolve — the cold-start hang would have been one high-severity issue naming Tafseer DB weeks ago, auto-closing when 1318+lazy-open clears it.*

---

### 2. Growth / User-Journey Expert (PostHog)

*US PostHog cloud, 287 distinct persons / 30d (true beta scale → per-user funnels, not event-ratios).*

**Growth picture.** Acquisition healthy, bucket leaks. WAU (distinct `app_opened`): 5→14→34→76→94→127; new installs track it ~1:1 → **growth is install-driven, not retention-driven.** ~99% of all persons first appeared in the 30-day window.

Activation funnel (unique persons ever doing each step, 30d): app_opened 287 (100%) → **reciter_selected 145 (51%, −49% = biggest leak)** → playback_started 132 (46%) → **meaningful_listen 117 (41%)** → mushaf_page_opened 113 (39%) → search 71 (25%) → favorite 39 (14%). The bottleneck is **top-of-funnel discovery, not audio** — half never tap a reciter, but post-reciter conversion is tight. `meaningful_listen` (min(30s,10%)) is a well-chosen activation event; **41% first-listen activation is respectable.**

**Retention is the headline problem and nothing surfaces it.** Matured cohorts (n=192): **D1 19% / D3 13% / D7 5%**; any-day-wk1 28%, wk2 10%. ~95% gone by D7. Counterweight: 22% of all persons have >10 sessions (a habituated core), but the typical new installer churns fast.

**On #174 "−41% meaningful_listen" — confirmed measurement artifact.** Baseline 3.1.6 = 19.0% over **115 users / 807 opens** vs candidate... actually the bot compared candidate 3.1.8 (19.0%, 115 users) against baseline 3.1.6 (32.4%, **just 11 users / 102 opens**). Per-user activation is **rock-stable at ~41%** for 3.1.8 across every window (n=169); 3.1.6's 42–64% rides on 11–30 self-selected stragglers. Two compounding causes, neither real engagement loss: (1) 11-user non-random baseline; (2) `app_opened` is a **session-resume counter** (`trackAppOpened` fires on connect AND every `AppState 'active'` — `app/_layout.tsx:285,348`), so a fresh-install wave deflates the ratio mechanically. **Third instance of the identical pattern** (#149 mushaf −40%, #163 skip-rate retired, #174 ml −41%).

**Triage-bot critique.** `posthog-triage.mjs` is honest (self-documents that beta DAU is too low for ratio detection; gates behind `--min-opens`; retired skip_rate with a post-mortem; the zero-floor discrete-fault tripwire for silent hangs is exactly right). Gaps: **(1) it keeps firing the artifact it knows is one** — replace `count/app_opened` ratios with per-user funnel conversion (flat 42→41%, would NOT have fired). **(2) wrong denominator** — `app_opened` counts resumes; use distinct persons / true launches. **(3) unsafe baseline selection** — add `--min-baseline-users ≥30`. **(4) no cohort-maturity window.** **(5) zero growth signals** — no activation/retention/onboarding-completion; the bot can only cry "regression," never "the funnel is leaking." **(6) new bug: `search_performed` fires per keystroke** (one outlier ≈1,900 events) — would poison any search funnel.

**Reconciliation.** #174 known-suspected → **confirmed** + fix identified. Boot-hang (3/4/11/13) well-handled but **bounded**: `splash_stalled` hit only 5 persons all-time, `boot_not_completed` only 1 — so boot-hang is real but NOT the dominant retention drag; the 49% activation leak + 5% D7 is behavioral. **Dev/sim drop (item 13) is Sentry-only — PostHog has no dev/sim guard**, so emulator/dev events ingest and inflate every ratio (part of why #174 looked worse). Genuinely new: **retention is uninstrumented and is the worst metric**; the 49% activation leak; per-keystroke search inflation; no onboarding instrumentation. The three "measurement artifact" verdicts prove the ratio engine is structurally miscalibrated. **Single rec:** *Re-base analytics on per-user funnels + ship a retention/activation view — replace the count-ratio engine with per-user conversion + a min-baseline floor, add activation/D1/D7/onboarding signals, add a PostHog dev/sim guard, and fire `search_performed` on submit. The team stops chasing phantom regressions and starts working the one metric that decides whether the beta becomes a product: new-user retention.*

---

### 3. Android Expert (Play Vitals + Sentry)

**Android picture.** The fleet splits two ways and conflating them is the biggest trap:

| versionCode | What | Peak daily users | Crash rate (user-perceived) | ANR |
|---|---|---|---|---|
| **35** | Legacy **v1 (Flutter)** | **~200** (largest) | 4.0% blended | 0.456% |
| **1255** | **v2 prod (RN)** | ~100 | **7.07%** (9.1→7.0→5.6%) | 0.38% |
| 1251 | v2 prod (older) | <50/day floor | n/r (203 ANR-users in errors) | |
| 1300/1301/1309/1318 | v2 betas | <50/day floor | invisible | invisible |

**vc1255's 7.07% crash = #1 Android problem, ~6.5× Google's 1.09% bar.** Aggregate ANR ≈ 0.45% (on the 0.47% bar). Cohort cuts: API 36/Android 16 = 5.97%, Samsung = 5.43%, and a counter-intuitive **6-8 GB = 5.42% but 3-4 GB = 1.14%** — the crash burden is NOT on low-RAM devices.

Clusters: **(1) media3/ExoPlayer OOM — top v2 crash, on current prod vc1255.** All `java.lang.OutOfMemoryError` = ONE root cause: `ExoPlayerImplInternal.shouldContinueLoading` (u=52), `MediaCodec.getBuffer` (u=19+15+13+12), `Pair.create`, `CircularIntArray`, `HashMap$Values`, `MiuiStub`. vc1255-isolated ~19 of ~29 crash-users. Off the JS bridge → **Sentry never sees them.** **(2) main-thread wedge ANR `nativePollOnce` / "No focused window" on vc1251** (u=122+61+8) = "stuck on logo / won't open" = the expo-audio `runBlocking` deadlock + heavy cold-start. **(3) legacy-v1 Flutter + GMS/MiuiStub** = the entire ANR tail by count, not v2-actionable. **Sentry-android is blind to native crashes — Play sees ~271 crash-users Sentry cannot.**

**Triage-bot critique.** Works: deterministic design, `MIN_VERSION_CODE=500` v1 floor, `io.flutter` ignores, release/dist now wired. Gaps: **(1) no vitals-rate awareness (critical)** — `grep` confirms `play-vitals-triage.mjs` never calls the rate metric sets; severity is pure user-count → vc1255's 7% is filed nowhere. **(2) fragmentation** — one OOM split across ~8 issues (#160/#157/#153/#152/#151/#150/#125/#95), ANR across #74/#75/#91/#98/#180. Group by exception class. **(3) severity miscalibration** vs Google's bars (u=2-3 old-device aborts at medium; 7% build no critical). **(4) residual v1 leakage** past the floor. **(5) no reviews→crash correlation, no per-build vitals rollup.**

**Reconciliation.** Cluster 2 = the known expo-audio deadlock (patch verified correct, build 1318) — adequate, but still tester-verify while vc1251/1255 run in prod (the fix isn't in prod numbers; prize = u=122+61). **#7 media3 OOM is mis-framed as a passive "diffuse low-RAM wave"** — it's the largest v2 crash family, the dominant driver of the 7% on current prod, and NOT low-RAM. Genuinely new: **vc1255's 7.07% rate is the headline and appears nowhere** (no tool computes it); the OOM RAM-inversion; Sentry's native blindness. **Single rec:** *Make `play-vitals-triage.mjs` rate-threshold-aware and root-cause-grouped — pull the rate sets per versionCode, file ONE `severity:critical` issue per root-cause family over Google's bar stamped with the actual rate + "×over-bar." Converts the invisible vc1255/media3 fact from 8 scattered medium tickets into the one critical issue it is, and gives the prod-promote gate a rate-regression alarm. Pair with promoting 1318 to drain the vc1251 ANR.*

---

### 4. iOS Expert (App Store / TestFlight + Sentry)

**iOS picture.** The prod crash surface is small and healthy: `environment=production` + iOS 14d = 16 issues, only 3 fatal, every prod event on a **real device** (no simulator tag; iPhone16,1 / 18,1 / 18,2, iOS 26.5). The 3 prod fatals: **QARIAHV2-P** `MMKV getAppGroupDirectory threw` (2ev/1u, build 1293, iPhone 16 Pro — **#69 CLOSED 06-09, recurred since**); QARIAHV2-Q `C++ JSError null` (1/1, 1293); QARIAHV2-9 `EXC_BAD_ACCESS fetchNativeFrames` (old build, already fixed). Plus non-fatal R `markBootStarted of undefined` (1293). The 1293/iPhone18,x P+Q+R clustering = one newest-hardware boot stumble.

Where the iOS *volume* is (mostly noise/cross-platform): QARIAHV2-15 `posts/feed 403` (33 ev, build 1305, expected QF noise, correctly unfiled); QARIAHV2-H `postsRestore` (74 ev/14 u, cross-platform, correctly ignored but not `beforeSend`-dropped); diagnostic-js-stall **55 events Android vs 2 iOS** — iOS exposure to the expo-audio freeze is **latent**, not live.

**Sim/dev noise fully quarantined:** the `environment:development` iOS slice is exactly 3 issues (QARIAHV2-5 the RNScreens/RNSTabBar Swift-unowned SIGABRT = 10 ev / 4 *sim instances*, not humans; -7; -6). A search for `swift_abortRetainUnowned`/`RNSTabBar`/`simulator` across all envs = 0 → **~0% of iOS prod volume is this artifact.**

**Store/UX signal — platform split matters:** **App Store reviews (id 1594917787) are 100% Qariah *v1* (Flutter)** — live `customerReviews` distribution 1★:3/3★:5/4★:16/5★:76 with dates back to **2022-04**. The public App Store build is still v1; v2 is TestFlight-only. So **#114 Zaynab Talha "surah removed" (2025-03-03), #111 "Blank app" (2026-02-04), #99 "player doesn't work" (2026-03-06) are all v1 reviews** — phantom v2 bugs. **TestFlight (the real v2 signal) themes:** (1) **first-ayah Bismillah/vowels content defect** — #115 + #110 (build 992, 2 testers); (2) "Not loading" #159 (build **1305**, freshest, iOS 26.5); (3) tafsir download #119; (4) **player-pull-up UX regression** #123 ("it *used to* auto pull the player up").

**Triage-bot critique.** Good: deterministic filing, iOS-aware `IGNORE_PATTERNS`, `environment=production` scoping excludes the whole sim/RNS class, v1 pause sentinel. Gaps: **(1) the App Store lane filed v1 reviews as v2 bugs** — `V2_APPSTORE_LAUNCH_DATE='2099'` (paused now, no env in CI) but it ran once and dumped ~30 v1 reviews + 3 stuck ★1s; gate on the review's app-version, auto-close the phantoms. **(2) no ASC crash/MetricKit ingestion** — Sentry is the only crash source; add an `asc-metrics` lane (`perfPowerMetrics`: launch time, hang rate). **(3) reopen-gap (most important)** — dedup against `--state all` means a CLOSED issue recurring in prod is never re-filed (QARIAHV2-P proves it). **(4) TestFlight feedback transcribed flat** — categorize + dedup + content-defect severity bump. **(5) single-user fatals on new hardware under-ranked** — floor `fatal` on current devices at `high`. **(6) QF-403 ignore ≠ suppress** — mirror into `beforeSend`.

**Reconciliation.** Item 13 (sim/dev noise) quantified + adequate. **Item 10 (#114) misclassified by the team — it's a v1 phantom, not a v2 catalog concern.** Item 1 (expo-audio) iOS exposure latent (2 events). Item 15: re-rank #115+#110 to high (content correctness, launch-blocking). Genuinely new: **QARIAHV2-P reopen-gap** (real recurring iPhone-16-Pro MMKV App-Group fatal, bot blind); **the App Store lane produces phantom v2 bugs from v1 reviews**; no ASC MetricKit data. **Single rec:** *Fix the App Store v1/v2 attribution AND the closed-issue reopen gap together — auto-close #99/#111/#114 as v1 phantoms, and add reopen-on-recurrence so QARIAHV2-P resurfaces and gets fixed. Right now the bot invents a critical iOS content bug that doesn't exist in v2 while hiding a real iOS fatal that does.*

---

### 5. Observability-Program Expert (system + other signals)

**System assessment.** **(a) Orchestration — healthy.** `diagnostics-watch.yml` fires `cron '13 8,20 * * *'`; last 20 runs ~18 success, 1 by-design cancel, 1 manual failure; the two latest scheduled runs show all 6 lanes green. **One defect: the documented `claude-enrich` job does not exist** — the workflow header, docs §7, and every script's `filed=` output reference it, but `grep` finds it only in a comment; it was dropped when `diagnostics-watch.yml` superseded `sentry-triage.yml` (the "verified working" CLAUDE.md note refers to the retired workflow). **(b) Cross-source correlation — absent (the central weakness).** 35 of 56 open issues (63%) collapse into 5 root causes: cold-start/boot-hang = **17 issues** (Sentry ×6, PostHog ×2, Play ANR ×4, reviews ×4, TestFlight ×1); memory/OOM = **8**; expo-audio freeze = **4+** (also drives the ANRs, nothing links them); bg-audio-kill = 3; iOS first-ayah = 3. The KNOWLEDGE maps have correlation *prose* but no *mechanism*. **(c) Lifecycle — broken.** No resolve-on-quiet, no close-on-fix, no reopen. **Re-filing proven:** #76–#97 (a ~22-issue OOM cluster) bulk-closed NOT_PLANNED 06-10, then identical signatures re-filed as #125/#150-153/#157/#160 on 06-11/12 — because the Play `errorIssueId` marker is **unstable across windows** (one OOM class = 3 different markers). This is the mechanical driver of the 06-13/14 flood. And no issue references build 1318, so 1318's fix won't auto-close anything. **(d) Dedup — solid per stable id, but the id is the weak link** (unstable Play ids; Sentry 4 shortIds for one message; version-keyed PostHog markers re-fire on the next version). **(e) Noise — good with leaks:** v1 floor, QF ignores, dev/sim drop, App Store pause all work; leaks = the one-time App Store v1 flood (incl. ★5 praise filed as bugs) and the recurring PostHog artifact (#149 closed → #174 same class re-filed; baseline 102 vs 900 app_opened). **(f) Instrumentation→triage gap:** `memoryWatch.ts` attaches `app_memory` PSS specifically to classify OOM, but no triage KNOWLEDGE entry reads it → the 8 OOM issues classify as generic "native crash," memory context stranded. **(g) Taxonomy — mostly consistent**, minor drift; `severity:critical` isn't comparable across lanes (a ★1 review ≠ a fatal crash).

**Underused signals:** **(1) Sentry Release Health (crash-free sessions/users)** — instrumented (`enableAutoSessionTracking:true`), documented as the §3 go/no-go gate, queried by nothing. The best, artifact-immune signal, unused. **(2) Beta-vs-prod soak** — done by hand (1300 vs 1301 vs 1307); should be an auto-promote/rollback computation. **(3) Review-sentiment trend** — 4-5★ praise discarded; the `es`/Spanish demand + "download" theme never aggregated. **(4) No MTTR / recurrence counter** (would have flagged the OOM re-file loop). **(5) The diagnostics_mode critical-path funnel isn't monitored as a funnel.** **(6) No alert routing/SLA** — critical boot-hang and a low deep-link drop get equal (zero) routing.

**Reconciliation.** The team's root-cause understanding is excellent; the *system's handling of that knowledge* is the gap. Appendix #1 (expo-audio) is the textbook fragmentation case: ~9+ open issues, zero linked, none referencing 1318, none will auto-close. #9 (PostHog artifact) known-and-debunked yet re-filed (#174) — bot is artifact-blind by construction. Genuinely new: **the `claude-enrich` job is absent (not optional)**; **the unstable Play `errorIssueId` is the mechanical cause of the re-file flood**; the `app_memory`→triage gap; no release-health lane despite a fully-specified gate. **Single rec:** *Build one new `diagnostics-watch.yml` job (`scripts/incident-correlate.mjs`) reusing the existing KNOWLEDGE regex families that does three things: (1) tag/link every issue to a canonical `incident:<key>` (collapsing 35/56 into ~5); (2) dedup on a stable crash-signature hash instead of the unstable upstream id (stopping the re-file flood); (3) auto-close an incident's issues when its signal goes quiet on builds ≥ a recorded `fixed-in` build (so 1318's fix retires the cluster). Fixes fragmentation, re-filing, and never-closing in one place. Wiring/deleting the phantom `claude-enrich` job is the cheap fast-follow.*

---

## Where the experts converged vs. diverged

**Converged (independent agreement = high confidence):**
- Cross-source fragmentation is the #1 systemic flaw (all 5).
- No auto-lifecycle; fixed issues never close (all 5).
- Unstable dedup keys drive re-filing (Observability proved it; Android + SRE confirmed the symptom).
- Severity is miscalibrated (per-user-count, ignores fragmentation and Play's rate bars).

**Divergent / domain-unique (each expert's bombshell):**
- SRE: the cold-start culprit is **Tafseer DB** (gate satisfied).
- Growth: **D7 = 5%** retention is the real product problem; PostHog has no dev/sim guard.
- Android: **vc1255 = 7.07% crash, invisible**; media3 OOM is not low-RAM.
- iOS: App Store reviews are **100% v1 phantoms**; QARIAHV2-P silently recurred.
- Observability: the **`claude-enrich` job doesn't exist**; release-health is the unused artifact-immune gate.

*Each expert agent remains resumable for deeper drill-down (SRE `a789b9d29400f6930`, Growth `a4547235ed4b80718`, Android `acbf21babd3d6ffd6`, iOS `a8e1250c33d1140cd`, Observability `a4c40316ed334a74f`).*
