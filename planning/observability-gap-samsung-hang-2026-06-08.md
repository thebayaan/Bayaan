# Observability plan — make the Samsung "can't use the app" hangs DETECTABLE

**Date:** 2026-06-08
**Author:** instrumentation design pass (read-only; no code changed)
**Problem owner:** the 2026-06 tester round (`planning/user-feedback-triage-2026-06.md`)

## The gap in one sentence

Our two automated detectors — `scripts/sentry-triage.mjs` (crashes) and
`scripts/posthog-triage.mjs` (volume/ratio regressions) — both go blind on the
exact failure shape that dominates tester feedback: **a screen that hangs but
never throws and never crashes.** Two concrete instances:

1. **Reciter-profile surah list stuck on the skeleton forever** — the
   `neighborsReady` gate in `components/reciter-profile/ReciterProfile.tsx` never
   lifts on certain Samsung / single-tab / cold-start conditions. No exception →
   no Sentry event. The user simply never reaches a `playback_started`, so in
   PostHog it's invisible at the per-device level and drowned in aggregate.
2. **Splash / cold-start hang ("stuck on the green logo")** — 5 of 10 Android
   testers (#4/#5/#8/#9/#10). Only ONE related Sentry capture exists
   (`QARIAHV2-F`, an ANR) and it has **`release: None`** — Android release tagging
   is (was) broken, so we can't even tie it to a build.

Today the only signal is a human typing "stuck on logo" into a feedback sheet.
This plan makes both classes produce a **discrete, queryable, auto-filing**
signal — and fixes the release-tagging prerequisite that makes any of it usable.

> **What already exists (don't rebuild it).** `app/_layout.tsx` already has a
> `slow-cold-start` boot watchdog (8s budget, `boot_step` tag) and explicit
> `release`/`dist` tagging derived from `expoConfig.extra.version`;
> `services/diagnostics/diagnostics.ts` has the JS-stall heartbeat,
> fetch-lifecycle breadcrumbs, and device-tier context, gated by the
> `diagnostics_mode` PostHog flag. This plan **extends** those, plugs the two
> specific holes they don't cover (a `prepare()` that *finishes* but whose splash
> never hides; a render-gate that never lifts), and wires the new signals into
> the triage scripts so they auto-file.

---

## Recommended instrumentation, ordered by leverage

| # | Instrument | Where | Fires when | Auto-files via |
|---|---|---|---|---|
| **0** | **Verify/repair Android `release`+`dist` tagging** | `app/_layout.tsx` `Sentry.init` (already coded — must be confirmed live on an Android release build) | prerequisite — every signal below is useless without it | n/a (gate) |
| **1** | **Render/skeleton watchdog** in ReciterProfile | `components/reciter-profile/ReciterProfile.tsx` | surah list still in skeleton after **5s** | Sentry `reciter-profile-surahs-stalled` message **+** PostHog `reciter_profile_surahs_stalled` event |
| **2** | **Boot-not-completed sentinel** | `app/_layout.tsx` (`prepare()` early write + boot-success clear) read on next launch | previous launch wrote the sentinel and never cleared it → reported on the *next* boot | Sentry `previous-launch-incomplete` + PostHog `boot_incomplete_detected` |
| **3** | **TTI / splash-hide watchdog** (covers the `prepare()`-finished-but-splash-stuck case the existing watchdog misses) | `app/_layout.tsx` `onLayoutRootView` gate | splash not hidden **12s** after JS start | Sentry `splash-not-hidden` + PostHog `splash_hidden` (success) / `splash_hide_timeout` |
| **4** | **ANR / app-hang capture** explicit config | `Sentry.init` in `app/_layout.tsx` | native main-thread freeze (Android ANR / iOS app-hang) | rides existing Sentry → `sentry-triage.mjs` (ANR rule already present) |
| **5** | **PostHog discrete-fault tripwire** | `scripts/posthog-triage.mjs` | **ANY** occurrence of `reciter_profile_surahs_stalled` / `boot_incomplete_detected` / `splash_hide_timeout` on the latest build | files immediately, no volume floor |
| **6** | **Sentry message allow-list** | `scripts/sentry-triage.mjs` | the new `level:warning` messages aren't dropped as noise + get a correlation note | the Sentry job (with `--include-warnings`) |

Everything below specifies each row concretely — event names, file, threshold,
and the actual code shape.

---

## 0. PREREQUISITE — confirm Android `release` + `dist` are populated

**Why first:** the captured ANR (`QARIAHV2-F`) landed with `release: None`. Until
release/dist are set on Android, `sentry-triage.mjs` can't tell which build a
hang is on, the release-health gate in `docs/operations/diagnostics-and-release-health.md`
can't compute crash-free-sessions per release, and every signal in this plan is
un-actionable.

**Status:** the fix is **already in source** — `app/_layout.tsx` lines ~116–145
derive `sentryRelease = `${appId}@${semanticVersion}+${buildNumber}`` and
`sentryDist = String(buildNumber)` from `Constants.expoConfig.extra.version`
(injected by `scripts/generate-version.js`) and pass them to `Sentry.init`. This
is more reliable than Sentry's native auto-detect, which was returning `None` on
Android.

**What's left (the actual task for this sprint):**

1. **Verify it on a real Android release build, not just in source.** Build a
   release APK (`scripts/android-archive.sh`), launch on the Pixel 3, force a
   `captureMessage('release-tag-probe')`, and confirm in Sentry that the event
   carries `release: com.qariah.app@3.1.8+<build>` and `dist: <build>` — NOT
   `None`. This must be a **release** build: `Constants.expoConfig.extra.version`
   is only populated when `generate-version.js` ran (the archive scripts run it;
   a bare `expo run:android` debug may not).
2. **Belt-and-suspenders: also set it natively** so events captured *before* JS
   `Sentry.init` runs (the earliest boot frames, where the worst hangs live) are
   still tagged. In `android/app/build.gradle` the `sentry { }` block injects
   `io.sentry.dist` / a release into `AndroidManifest.xml` meta-data at build
   time. Confirm `sentry-android-gradle-plugin` is applied and add, in the
   `defaultConfig` `manifestPlaceholders` or via the plugin, the same
   `versionName+versionCode`. (The JS-side `Sentry.init` value wins once JS runs;
   the manifest value covers the pre-JS window.)
3. **Add the build number to Settings → About prominently** (feedback-triage item
   D6) so a tester's report carries the exact `dist` we can pivot on.

**Acceptance:** a fresh Android release event in Sentry shows a non-`None`
`release` + `dist`. Add this as an explicit check to
`.claude/skills/qariah-boot-gate-verify` Android step (next to the existing
reciter-profile-render step #6 from TECH_DEBT #114).

---

## 1. Render / skeleton watchdog (the `neighborsReady` gate)

### The exact state to hook

In `components/reciter-profile/ReciterProfile.tsx`:

- The skeleton overlay (`<SurahListSkeleton>`, line ~1143) is mounted while
  **`!neighborsReady`** (state declared line ~326).
- `neighborsReady` is lifted to `true` from exactly two places:
  1. `handlePagerContentSizeChange` (line ~811) — the normal multi-tab path, gated
     on the horizontal pager's `onContentSizeChange`.
  2. the single-tab fallback `useEffect` (line ~847, the "DO NOT DROP" Qariah
     divergence) — `tabs.length <= 1`.
- The 2026-06-04 hotfix bug was precisely (2) being silently dropped → on Android
  single-tab reciters the gate never lifted → **skeleton forever.** That class can
  recur (TECH_DEBT #115 flags this file as a recurrence site) and other
  not-yet-known Samsung/ScrollView quirks can wedge path (1).

A watchdog observing the **outcome** (`neighborsReady` still false after N
seconds) catches the whole class regardless of *which* lift path failed — it does
not care *why* the gate is stuck.

### The hook (add inside `ReciterProfileContent`)

```tsx
// Render watchdog — if the surah list is still skeleton after the budget, the
// neighborsReady gate failed to lift (the 2026-06-04 single-tab class, or any
// future ScrollView quirk). Fire ONE discrete fault signal per mount. This is a
// silent hang today (no throw, no crash) — making it queryable is the whole point.
const RECITER_SURAHS_STALL_MS = 5000;
const stallFiredRef = useRef(false);
useEffect(() => {
  if (neighborsReady) return; // already rendered — nothing to watch
  const t = setTimeout(() => {
    if (stallFiredRef.current) return;
    stallFiredRef.current = true;
    const ctx = {
      reciter_id: currentReciterId,
      reciter_name: reciter?.name ?? null,
      rewaya_id: selectedRewayatId ?? null,
      tabs_count: tabs.length,
      neighbors_ready: neighborsReady,        // expected false here
      pager_scrolled: pagerScrolledRef.current,
      platform: Platform.OS,
    };
    // Sentry — warning-level message (NOT an exception; nothing threw).
    Sentry.captureMessage('reciter-profile-surahs-stalled', {
      level: 'warning',
      tags: {
        scope: 'reciter-profile',
        tabs_count: String(tabs.length),
        rp_platform: Platform.OS,
      },
      extra: ctx, // release/dist/$app_build come from Sentry.init + device context
    });
    // PostHog — discrete product-fault event (drives the per-build tripwire).
    analyticsService.trackReciterProfileSurahsStalled(ctx);
  }, RECITER_SURAHS_STALL_MS);
  return () => clearTimeout(t);
}, [neighborsReady, currentReciterId, reciter, selectedRewayatId, tabs.length]);

// Companion SUCCESS event — fire once when the gate DOES lift, so PostHog can
// compute a stall RATE (stalled / (stalled + rendered)) per build, and so the
// tripwire has a denominator proving the screen is reached at all.
const renderedFiredRef = useRef(false);
useEffect(() => {
  if (!neighborsReady || renderedFiredRef.current) return;
  renderedFiredRef.current = true;
  analyticsService.trackReciterProfileSurahsRendered({
    reciter_id: currentReciterId,
    rewaya_id: selectedRewayatId ?? null,
    tabs_count: tabs.length,
    platform: Platform.OS,
  });
}, [neighborsReady, currentReciterId, selectedRewayatId, tabs.length]);
```

`Platform` and `Sentry` are already imported in this file's import set
(`Platform` from `react-native`; add `import * as Sentry from '@sentry/react-native'`
if not present — it is not currently imported here, so add it).

### New analytics events (catalog + service)

In `services/analytics/events.ts` add to `ANALYTICS_EVENTS`:

```ts
  RECITER_PROFILE_SURAHS_STALLED: 'reciter_profile_surahs_stalled',
  RECITER_PROFILE_SURAHS_RENDERED: 'reciter_profile_surahs_rendered',
```

and the prop interfaces:

```ts
export interface ReciterProfileSurahsStalledProps {
  reciter_id: string;
  reciter_name: string | null;
  rewaya_id: string | null;
  tabs_count: number;
  neighbors_ready: boolean;
  pager_scrolled: boolean;
  platform: string;
}
export interface ReciterProfileSurahsRenderedProps {
  reciter_id: string;
  rewaya_id: string | null;
  tabs_count: number;
  platform: string;
}
```

In `services/analytics/AnalyticsService.ts` add the two thin `track*` methods
following the existing pattern (`this.capture(ANALYTICS_EVENTS.X, {...props})`).

### Threshold rationale

- **5s** is well past every legitimate path: the wrapper's `InteractionManager`
  defer caps at 300ms (line ~1265), the pager content-size callback fires within
  one or two frames on a working device, and `getReciterByIdSync` is synchronous.
  5s with the gate still down is unambiguously a wedge, not slowness. (Distinct
  from the 12s cold-start budget — this is a post-navigation screen render.)
- Fire **once per mount** (`stallFiredRef`) so a user staring at a wedged screen
  doesn't spam N events.

---

## 2. Boot-not-completed sentinel (survives a true hang)

### The feasibility problem this solves

A genuine splash hang may freeze the JS thread or get the app OEM-killed *before*
any in-process watchdog can `captureMessage` + flush. The existing
`slow-cold-start` watchdog (8s `setTimeout` in `prepare()`) only fires if the JS
event loop is still alive to run the timer — a hard native hang silences it. The
honest fix is a **persisted sentinel written early and checked on the NEXT
launch**: if launch N never cleared it, launch N+1 reports that N hung.

### The hook (`app/_layout.tsx`)

Use the existing `analytics` MMKV store (the one `services/analytics/deviceId.ts`
already opens — `createMMKV({id: 'analytics'})`). Add a tiny module:

```ts
// services/diagnostics/bootSentinel.ts
import {createMMKV} from 'react-native-mmkv';
const mmkv = createMMKV({id: 'analytics'});
const PENDING = 'boot_pending';        // {startedAt, version, build}
const LAST_OK = 'boot_last_completed'; // timestamp

/** Call as the FIRST thing in prepare(), before any await. */
export function markBootStarted(version: string, build: string): void {
  // If a PENDING record already exists, the PREVIOUS launch never cleared it.
  const prev = mmkv.getString(PENDING);
  mmkv.set(PENDING, JSON.stringify({startedAt: Date.now(), version, build}));
  if (prev) {
    try {
      pendingFromLastLaunch = JSON.parse(prev);
    } catch {/* ignore */}
  }
}
let pendingFromLastLaunch: {startedAt: number; version: string; build: string} | null = null;
export function consumePreviousIncompleteBoot() {
  const p = pendingFromLastLaunch;
  pendingFromLastLaunch = null;
  return p;
}
/** Call when the app is fully interactive (markBoot('ready')). */
export function markBootCompleted(): void {
  mmkv.delete(PENDING);
  mmkv.set(LAST_OK, String(Date.now()));
}
```

Wire into `prepare()`:

```ts
async function prepare() {
  const ver = versionInfo?.semanticVersion ?? 'unknown';
  const build = String(versionInfo?.buildNumber ?? 'unknown');
  markBootStarted(ver, build);          // FIRST line, before any await

  // ...existing markBoot()/init sequence unchanged...

  markBoot('ready');
  markBootCompleted();                  // clear the sentinel — boot succeeded
  // ...
}
```

And report the previous incomplete boot once, after Sentry is live (it is — init
runs at module scope above `RootLayout`). Best place: a `useEffect` in
`AnalyticsConnector` after `posthog` is connected, so the PostHog event has an
instance:

```ts
useEffect(() => {
  if (!posthog) return;
  const prev = consumePreviousIncompleteBoot();
  if (!prev) return;
  Sentry.captureMessage('previous-launch-incomplete', {
    level: 'warning',
    tags: {scope: 'cold-start', incomplete_build: prev.build},
    extra: prev,
  });
  analyticsService.trackBootIncompleteDetected({
    failed_version: prev.version,
    failed_build: prev.build,
    detected_at_ms: Date.now(),
  });
}, [posthog]);
```

### New events

`ANALYTICS_EVENTS.BOOT_INCOMPLETE_DETECTED: 'boot_incomplete_detected'` +
`BootIncompleteDetectedProps { failed_version: string; failed_build: string; detected_at_ms: number }`
+ `analyticsService.trackBootIncompleteDetected`.

### Why this is the strongest boot signal

It is the **only** mechanism that survives a fully wedged launch — it needs
nothing from the hung process except the MMKV write that already happened on the
*first* line of `prepare()` (synchronous, pre-await). The trade-off (it reports
one launch late, and only if the user relaunches) is acceptable: every "stuck on
logo, reinstalled, still stuck" tester (#8/#9) relaunched many times — each
relaunch now emits the signal for the prior hang. A user who hangs once and
never returns is the one case we still miss; nothing in-process can catch that
either.

---

## 3. TTI / splash-hide watchdog (the gap the existing watchdog misses)

### Why the existing `slow-cold-start` watchdog isn't enough

The current watchdog (`prepare()` `setTimeout`, cleared in `finally`) measures
only the duration of `prepare()`. But the splash is hidden in a **separate** gate
— `onLayoutRootView` (line ~316) — which hides only when
`appIsReady && fontsLoaded && isPlayerReady && !hasShareIntent && mushafRestoreHandled`
all hold. If `prepare()` *finishes* but one of those other flags never flips
(e.g. `fontsLoaded` stalls, or `mushafRestoreHandled` is stuck), the user is
stuck on the splash and the existing watchdog has already been cleared in
`finally`. **That hang is currently invisible.**

### The hook (`app/_layout.tsx`, module/`RootLayout` scope)

Anchor a single watchdog to "JS start → splash actually hidden", independent of
`prepare()`:

```ts
const SPLASH_TTI_BUDGET_MS = 12000;
const jsStartRef = useRef(Date.now());
const splashHiddenRef = useRef(false);

// Arm once, on mount.
useEffect(() => {
  const t = setTimeout(() => {
    if (splashHiddenRef.current) return; // splash hid in time — no-op
    const elapsed = Date.now() - jsStartRef.current;
    Sentry.captureMessage('splash-not-hidden', {
      level: 'warning',
      tags: {scope: 'cold-start', boot_step: 'splash-gate'},
      extra: {
        elapsed_ms: elapsed,
        app_is_ready: appIsReadyRef.current,
        fonts_loaded: fontsLoadedRef.current,
        player_ready: isPlayerReadyRef.current,
        mushaf_restore_handled: mushafRestoreHandledRef.current,
        has_share_intent: hasShareIntent,
      },
    });
    void Sentry.flush();
    analyticsService.trackSplashHideTimeout({elapsed_ms: elapsed});
  }, SPLASH_TTI_BUDGET_MS);
  return () => clearTimeout(t);
}, []);
```

In the existing `onLayoutRootView`, right after `await SplashScreen.hideAsync()`
succeeds, record success + a TTI metric:

```ts
splashHiddenRef.current = true;
const tti = Date.now() - jsStartRef.current;
analyticsService.trackSplashHidden({tti_ms: tti, platform: Platform.OS});
```

(Use `useRef` mirrors of the gate booleans, updated alongside their `setState`,
so the timer closure reads live values without re-arming.)

### New events

- `SPLASH_HIDDEN: 'splash_hidden'` — success, carries `tti_ms` (a real
  time-to-interactive distribution to chart per build/device-tier).
- `SPLASH_HIDE_TIMEOUT: 'splash_hide_timeout'` — discrete fault.

### Threshold rationale

- **12s** for the splash gate vs the existing watchdog's 8s for `prepare()`:
  the splash gate includes everything *after* `prepare()` (fonts, player, mushaf
  restore, first layout), so it must be looser than the inner `prepare()` budget
  to avoid double-firing on the same slow-but-eventually-fine boot. 12s is past
  the worst measured cold start (~4.2–5.8s on a Pixel 3 release, per Sprint 30)
  with comfortable headroom. A Samsung S25 Ultra (high-end, ruled out as low-RAM
  by feedback #4) that's still on the splash at 12s is hung, not slow.

> Keep the existing 8s `slow-cold-start` watchdog too — the two are complementary:
> the inner one names the stalled `boot_step` *inside* `prepare()`; this outer one
> catches a `prepare()` that finished but never reached a visible UI.

---

## 4. ANR / native-hang capture (Sentry config)

The splash-hang class and the Samsung activity-kill class can manifest as a
native **main-thread freeze** that the JS watchdogs can't see (JS is blocked).
Sentry RN 7.11.0 captures these natively, but make it explicit and tuned:

In `Sentry.init` (`app/_layout.tsx`):

```ts
// iOS app-hang detection — surfaces a "stuck UI" as an App Hanging event.
appHangTimeoutInterval: 3, // seconds; default 2 — 3 trims false positives on slow cold start
// Android ANR detection is on by default in @sentry/react-native's native layer;
// it needs release/dist (section 0) to be useful. enableNdk stays default.
```

Notes:
- Android ANRs already flow to Sentry — `sentry-triage.mjs` `KNOWLEDGE` already
  has an `/\bANR\b|ApplicationNotResponding/i` rule with the correct correlation
  note (boot/main-thread hang → the stuck-on-logo cluster). The fix it needs is
  section 0 (release tagging), not new code.
- iOS app-hangs are NOT on by default in all configs — adding
  `appHangTimeoutInterval` makes the iOS half of this class (e.g. the #1 iOS
  scroll-to-ayah wedge) reportable too.
- These ride the existing `beforeSend` (drops `environment==='development'`), so
  sim noise stays out.

---

## 5. PostHog signals + `posthog-triage.mjs` consumption (the discrete tripwire)

### The key insight

The existing PostHog detectors are RATIO/VOLUME-based and gate on
`--tripwire-opens=25` / `--min-opens=40` because ratios are noisy at low beta
DAU. **The new events are different in kind: they are discrete fault events, not
ratios.** A single `reciter_profile_surahs_stalled` on the latest build is a
real, reproduced wedge — there is no "noisy at low volume" concern. So they get a
**zero-floor, any-occurrence** tripwire.

### Script change shape (`scripts/posthog-triage.mjs`)

Add a new signal **before** the existing ratio/zero-tripwire logic (it does not
depend on `app_opened` volume):

```js
// --- DISCRETE FAULT EVENTS — any occurrence on the latest build files an issue.
// These are silent-hang fault signals (not ratios), so NO volume floor applies.
const FAULT_EVENTS = [
  { event: 'reciter_profile_surahs_stalled', sev: 'high',
    label: 'reciter-profile surah list stuck on skeleton',
    hint: 'The neighborsReady gate never lifted (the 2026-06-04 single-tab class, '
        + 'TECH_DEBT #114/#115, or a new Samsung ScrollView quirk). Cross-check '
        + 'Sentry `reciter-profile-surahs-stalled` for device/rewaya breakdown.' },
  { event: 'boot_incomplete_detected', sev: 'critical',
    label: 'a previous launch never completed boot',
    hint: 'The boot sentinel found an uncleared boot_pending from a prior launch '
        + '— a hard splash/cold-start hang (the #1 tester theme). Pivot on '
        + 'failed_build; cross-check Sentry `previous-launch-incomplete`.' },
  { event: 'splash_hide_timeout', sev: 'critical',
    label: 'splash never hidden within 12s',
    hint: 'prepare() may have finished but a gate (fonts/player/mushaf) never '
        + 'flipped, OR a true hang. Cross-check Sentry `splash-not-hidden` extra.' },
];

// newest build by semver among versions that have ANY event in window:
const latest = versions[versions.length - 1]; // already computed below; hoist it

for (const f of FAULT_EVENTS) {
  const rows = await hogql(
    `SELECT properties.$app_version AS ver, properties.$app_build AS build,
            count() AS n, count(DISTINCT person_id) AS users
       FROM events
      WHERE timestamp > now() - INTERVAL ${WINDOW_PARSED.n} ${WINDOW_PARSED.unit}
        AND event = '${f.event}'
        AND properties.$app_version IS NOT NULL
      GROUP BY ver, build
      ORDER BY ver DESC`);
  // Only fire for the newest build(s) so we don't re-litigate already-shipped fixes.
  const onLatest = rows.filter(([ver]) => semverCmp(ver, latest) >= 0);
  const total = onLatest.reduce((a, [, , n]) => a + Number(n), 0);
  const users = onLatest.reduce((a, [, , , u]) => a + Number(u), 0);
  if (total > 0) {
    signals.push({
      key: `fault:${f.event}:${latest}`,
      severity: f.sev,
      kind: 'investigate',
      title: `[PostHog] ${f.label} — ${total} event(s)/${users} user(s) on ${latest}`,
      body: faultBody({ event: f.event, label: f.label, hint: f.hint,
                        version: latest, total, users, rows: onLatest }),
    });
  }
}
```

- Reuse the existing dedup (the marker `posthog-triage-id:fault:<event>:<ver>`
  in the body) so it files **once per build**, then stays quiet until the next
  build still shows it.
- Label `posthog` + `investigate` (these are device/repro investigations, no
  stack trace) — consistent with the script's existing posture. But severity is
  `high`/`critical`, so they sort to the top of the cap.
- Add a small `faultBody()` helper mirroring `regressionBody()` with a table of
  `version · build · n · users` and a "cross-check Sentry" pointer.

### Why this works at low DAU

It needs exactly **one** event. The whole reason these hangs were invisible is
that they produce *no* downstream event (so ratios can't see them) and *no*
exception (so Sentry can't see them). Now they produce a dedicated event whose
mere existence on the latest build is the alarm. No floor, no baseline, no ratio.

---

## 6. `sentry-triage.mjs` — don't drop the new warnings; correlate them

The new Sentry messages are `level: warning`. Two changes to
`scripts/sentry-triage.mjs`:

1. **Run the Sentry job with `--include-warnings`** (or add these three messages
   to a small always-included allow-list) so `reciter-profile-surahs-stalled`,
   `previous-launch-incomplete`, and `splash-not-hidden` aren't filtered out by
   the default `['fatal','error']` level gate. The cleanest shape: a
   `MESSAGE_ALLOWLIST` regex checked in the level filter —

   ```js
   const MESSAGE_ALLOWLIST =
     /reciter-profile-surahs-stalled|previous-launch-incomplete|splash-not-hidden|slow-cold-start/i;
   // in the level filter:
   if (!LEVELS.includes(i.level) && !MESSAGE_ALLOWLIST.test(haystack(i))) continue;
   ```

   This keeps the firehose of generic warnings out while letting our four
   purpose-built signals through regardless of `--include-warnings`.

2. **Add `KNOWLEDGE` entries** so the filed issue carries the right correlation
   note and severity instead of "uncategorized":

   ```js
   { re: /reciter-profile-surahs-stalled/i,
     category: 'reciter-profile render hang (skeleton gate)',
     note: 'The neighborsReady gate in components/reciter-profile/ReciterProfile.tsx '
         + 'never lifted — surah list stuck on skeleton. This is the 2026-06-04 '
         + 'single-tab class (TECH_DEBT #114 boot-gate, #115 recurrence site). Read '
         + 'the extra for tabs_count/rewaya/platform; tabs_count<=1 on Android => the '
         + 'single-tab useEffect fallback regressed again. iOS can NOT reproduce '
         + '(UIScrollView always fires onContentSizeChange).' },
   { re: /previous-launch-incomplete|splash-not-hidden/i,
     category: 'cold-start / splash hang',
     note: 'A launch did not reach interactive (the #1 tester theme — stuck on the '
         + 'green logo, Android #4/#5/#8/#9). `previous-launch-incomplete` = the boot '
         + 'sentinel caught a prior wedged launch (survives a hard hang); '
         + '`splash-not-hidden` = prepare() finished but a splash-hide gate '
         + '(fonts/player/mushaf) never flipped. Check the extra for which flag was '
         + 'still false, and the device_tier context (is_low_ram). Verify '
         + 'bundleFirstCatalog + deferMushafPreload are in the affected build.' },
   ```

   (`slow-cold-start` already has the ANR/boot rule via the `\bANR\b` entry, but
   add an explicit `slow-cold-start` regex so the *message* form is categorized
   too.)

---

## Tie-ins — flag gating, the twice-daily workflow, auto-filing

### Which signals are always-on vs flag-gated

| Signal | Gating | Reason |
|---|---|---|
| Boot sentinel (§2) | **always-on** | the hang it catches happens before/around flag resolution; must not depend on `diagnostics_mode` |
| Splash-hide watchdog (§3) | **always-on** | same — `docs/operations/diagnostics-and-release-health.md` §1 already states the cold-start boot watchdog is always-on, build-independent |
| Reciter render watchdog (§1) | **always-on** (cheap: one `setTimeout` per profile mount) | the wedge it catches is the actual user-blocking bug; a single timer is negligible overhead, no reason to sample it away |
| ANR/app-hang (§4) | **always-on** (native) | a freeze is the highest-value signal; never sample it |

This matches the existing split: the heavy probes in
`services/diagnostics/diagnostics.ts` (heartbeat, fetch-wrap) stay gated by
`diagnostics_mode` + `sampleRate`; these new **discrete fault** signals are
cheap and always-on, like the existing `slow-cold-start` watchdog. The PostHog
events flush on the normal `flushInterval: 30000` / `flushAt: 20`; the boot/splash
Sentry messages call `Sentry.flush()` immediately (the hang may get the app
killed).

### The diagnostics-watch workflow (`.github/workflows/diagnostics-watch.yml`)

No structural change needed — both jobs already run twice daily (08:13 + 20:13
UTC) and auto-file. Two small touches:

1. In the **sentry** job step, the script change in §6 makes the four warning
   messages flow through; if you prefer the flag form, append `--include-warnings`
   to the `node scripts/sentry-triage.mjs` invocation.
2. The **posthog** job needs no flag change — the §5 fault tripwire runs
   unconditionally inside the existing script. The `claude-enrich` job
   (gated on `vars.DIAGNOSTICS_TRIAGE_CLAUDE == 'true'`) will then add a
   root-cause comment to each freshly-filed hang issue automatically.

### What auto-files a GitHub issue

| Condition | Detector | Label | Severity |
|---|---|---|---|
| ANY `reciter_profile_surahs_stalled` on latest build | posthog (§5) | `posthog` `investigate` | high |
| ANY `boot_incomplete_detected` on latest build | posthog (§5) | `posthog` `investigate` | critical |
| ANY `splash_hide_timeout` on latest build | posthog (§5) | `posthog` `investigate` | critical |
| Sentry `reciter-profile-surahs-stalled` (warning) | sentry (§6) | `sentry` `bug` | derived (high) |
| Sentry `previous-launch-incomplete` / `splash-not-hidden` | sentry (§6) | `sentry` `bug` | derived |
| Android ANR / iOS app-hang event | sentry (existing ANR rule) | `sentry` `bug` | critical (fatal) |

Both detectors fire for the same underlying fault from two angles (PostHog: "it
happened, here's the build + user count"; Sentry: "here's the device, rewaya,
which gate flag was false, breadcrumb trail"). The dedup markers keep each side
to one issue per build.

---

## Implementation checklist (small-sprint sized)

- [ ] **§0** Verify Android release/dist on a real release APK (Pixel 3); add the
      native manifest fallback; add a check to the boot-gate skill. *(prereq)*
- [ ] **§1** Add render/skeleton watchdog + success event to
      `ReciterProfile.tsx`; add 2 events to `events.ts` + `AnalyticsService.ts`;
      add `import * as Sentry` to the component.
- [ ] **§2** Add `services/diagnostics/bootSentinel.ts`; wire `markBootStarted`
      (first line of `prepare()`) + `markBootCompleted` (after `markBoot('ready')`)
      + report-on-next-boot in `AnalyticsConnector`; add 1 event.
- [ ] **§3** Add splash-hide watchdog in `RootLayout`; record success +
      `tti_ms` in `onLayoutRootView`; add 2 events.
- [ ] **§4** Add `appHangTimeoutInterval: 3` to `Sentry.init`.
- [ ] **§5** Add the discrete-fault tripwire block + `faultBody()` to
      `posthog-triage.mjs`.
- [ ] **§6** Add `MESSAGE_ALLOWLIST` + 2 `KNOWLEDGE` entries to `sentry-triage.mjs`.
- [ ] Boot-gate both platforms (hard-rule #5); confirm the new events land in
      PostHog (force a stall on a single-tab reciter on Android) + the Sentry
      messages land with non-`None` release.

**New event names introduced (7):** `reciter_profile_surahs_stalled`,
`reciter_profile_surahs_rendered`, `boot_incomplete_detected`, `splash_hidden`,
`splash_hide_timeout` (PostHog) — plus Sentry messages
`reciter-profile-surahs-stalled`, `previous-launch-incomplete`,
`splash-not-hidden`.

**Net code surface:** ~3 small edits to `_layout.tsx`, ~1 new 30-line module, ~2
hooks in `ReciterProfile.tsx`, ~10 lines in the analytics catalog/service, ~40
lines across the two triage scripts. No new dependencies. No native module work
beyond confirming the Sentry gradle plugin's release injection.
