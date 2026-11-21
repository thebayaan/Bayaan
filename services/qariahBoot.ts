// @ai Qariah (Pass B, TECH_DEBT #240) — Qariah's hooks on upstream's boot.
//
// Upstream moved the boot out of `app/_layout.tsx` into `services/appBoot.ts`
// (`bootApp()`, once per JS runtime, shared with the headless Android Auto
// root). Qariah's boot steps and boot instrumentation used to sit inline in
// `_layout.tsx` `prepare()`. They now live here, and `appBoot.ts` calls them
// with one line each, so the upstream file stays close to upstream:
//
//   qariahBootStarted(source)    first thing, before any await (also
//                                applies services/qariahInitConfig.ts; a
//                                car boot first inits Sentry, #287)
//   qariahBootStep(step)         in markBoot(), for every boot step
//   qariahSlowBootThresholdMs()  the slow-cold-start budget
//   qariahReportSlowColdStart()  the slow-cold-start watchdog body
//   qariahAfterAudioReady()      after expo-audio is ready
//   qariahAfterCatalogReady()    after the reciter catalog is ready (also
//                                starts the local notifications, Sprint 48)
//   qariahBootCompleted()        after the 'ready' step
//
// Each one keeps the behaviour that `_layout.tsx` had before Pass B. Each one
// is also report-only or best-effort, so a throw in a hook must never stop the
// boot: `guardHook()` catches it, reports it, and lets the boot go on.
// `services/__tests__/appBoot.qariah.characterization.test.ts` pins the hook
// order, the flag-gated services and this guard.

import * as Sentry from '@sentry/react-native';
import * as Font from 'expo-font';
import Constants from 'expo-constants';
import {appInitializer} from '@/services/AppInitializer';
import {applyQariahInitConfig} from '@/services/qariahInitConfig';
import {mushafPreloadService} from '@/services/mushaf/MushafPreloadService';
import {mushafSessionStore} from '@/services/mushaf/MushafSessionStore'; // @ai
import {whenSplashHidden} from '@/utils/bootSplash';
import {bootMark} from '@/services/diagnostics/bootMarks';
import {isLiteMode} from '@/services/lite/liteMode';
import {isQariahFeatureEnabled} from '@/config/qariahFeatureFlags';
import {refetchCatalogToVersion} from '@/services/dataService';
import {initCatalogVersionPolling} from '@/services/catalogVersionPoll';
// Qariah (Sprint 48, S48.6): the boot hook of the local notifications.
import {startQariahNotifications} from '@/services/notifications/backgroundTask';
import {DIAGNOSTIC_BUILD_FLAG} from '@/services/diagnostics/diagnostics';
import {initSentryForCarRoot} from '@/services/diagnostics/sentryInit'; // @ai TECH_DEBT #287
import {
  markBootStarted,
  markBootStep,
  markBootCompleted,
} from '@/services/diagnostics/bootSentinel';

/** Diagnostic builds report a wedged boot sooner. */
const DIAGNOSTIC_SLOW_BOOT_THRESHOLD_MS = 5000;

/**
 * Run a hook body. A throw is reported and swallowed, so the boot goes on.
 * Upstream's `runBoot()` calls the hooks with no try, and the slow-boot hook
 * runs in a timer, where a throw is an uncaught (fatal) error in a release
 * build.
 */
function guardHook(hook: string, body: () => void): void {
  try {
    body();
  } catch (error) {
    if (__DEV__) console.warn(`[qariahBoot] ${hook} failed:`, error);
    try {
      Sentry.captureException(error, {
        tags: {scope: 'cold-start', boot_hook: hook},
      });
    } catch {
      // The report must not throw into the boot either.
    }
  }
}

// Narrows the `any`-typed expoConfig.extra.version, as app/_layout.tsx does
// for the Sentry release: both fields, or 'unknown' for both.
function readBootVersion(): {version: string; build: string} {
  const raw: unknown = Constants.expoConfig?.extra?.version;
  if (raw != null && typeof raw === 'object') {
    const v = raw as Record<string, unknown>;
    if (
      typeof v.semanticVersion === 'string' &&
      (typeof v.buildNumber === 'string' || typeof v.buildNumber === 'number')
    ) {
      return {version: v.semanticVersion, build: String(v.buildNumber)};
    }
  }
  return {version: 'unknown', build: 'unknown'};
}

/**
 * REPORT-ONLY boot-not-completed sentinel (§2). Call it as the FIRST thing,
 * before any await: a synchronous MMKV write that survives even a hard native
 * freeze of everything after it. qariahBootCompleted() clears it. On the NEXT
 * launch, an uncleared sentinel means THIS launch hung. Observe only.
 *
 * `source` is the root that started the boot: CarRoot passes 'car' to
 * bootApp(). When the phone boot has not set the sentinel, a car boot marks
 * the runtime as car-first, and no later boot in it sets the sentinel.
 */
export function qariahBootStarted(source: 'phone' | 'car' = 'phone'): void {
  // @ai TECH_DEBT #287: a car-first process never loads app/_layout.tsx, where Sentry.init runs.
  // First, so the boot's breadcrumbs and reports reach Sentry. Once per process (getClient).
  if (source === 'car') guardHook('carRootSentry', initSentryForCarRoot);
  // Qariah's skips and overrides of the AppInitializer services (TECH_DEBT
  // #243), for every boot (a car boot too), before runBoot() can call
  // initialize(). Idempotent, so a retried boot can apply it again. A throw
  // leaves upstream's full service list: a slower boot, not a broken one.
  guardHook('qariahInitConfig', () => applyQariahInitConfig(appInitializer));
  guardHook('qariahBootStarted', () => {
    if (source === 'car' && !sentinelActive) carRootBootsFirst = true;
    if (carRootBootsFirst) return;
    sentinelActive = true;
    const {version, build} = readBootVersion();
    markBootStarted(version, build);
  });
}

// @ai Qariah (Sprint 46, Pass B review): the boot-not-completed sentinel is
// for the phone boot only. The headless Android Auto root (CarRoot) can boot
// first, and Android can stop a car service process during the boot: its
// sentinel would read as a phone hang on the next launch (#187). (A car boot
// has its own Sentry since TECH_DEBT #287: initSentryForCarRoot above.)
let carRootBootsFirst = false;
let sentinelActive = false;

/**
 * Persist the furthest boot step synchronously, so a hard wedge at this step
 * is named in the NEXT launch's boot-not-completed report (a cheap MMKV set).
 */
export function qariahBootStep(step: string): void {
  bootMark(`boot:${step}`); // Lite step 1c: lab timing marks.
  guardHook('qariahBootStep', () => {
    if (sentinelActive) markBootStep(step);
  });
}

/** The slow-cold-start budget: diagnostic builds tighten it to 5 s. */
export function qariahSlowBootThresholdMs(defaultMs: number): number {
  return DIAGNOSTIC_BUILD_FLAG ? DIAGNOSTIC_SLOW_BOOT_THRESHOLD_MS : defaultMs;
}

/**
 * The 'slow-cold-start' event, with the slow init service.
 *
 * Sprint 34 (S34.1) — REPORT-ONLY. 95% of field slow-cold-start events stall
 * at boot_step='catalog-ready' = inside appInitializer.initialize(), but the
 * 10 s batch timeout only ever named 'non-critical-batch'. The per-service
 * snapshot names the slow service: `slow_init_service` (a queryable tag) = the
 * first still-in-flight service at the budget mark; the full completed and
 * in-flight lists ride in extra.
 */
export function qariahReportSlowColdStart(lastBootStep: string): void {
  guardHook('qariahReportSlowColdStart', () => {
    const initSnap = appInitializer.getInitSnapshot();
    Sentry.captureMessage('slow-cold-start', {
      level: 'warning',
      tags: {
        scope: 'cold-start',
        boot_step: lastBootStep,
        slow_init_service: initSnap.inFlight[0] ?? 'none',
      },
      extra: {
        init_in_flight: initSnap.inFlight,
        init_completed: initSnap.completed,
      },
    });
    // Diagnostic build: a stuck-on-logo hang may have the OS kill us before
    // the next natural flush, so push the event out immediately.
    if (DIAGNOSTIC_BUILD_FLAG) void Sentry.flush();
  });
}

/**
 * Sprint 30 (B1/B7) — defer the Mushaf font stack OFF the splash-blocking
 * path. Fire the Skia/SQLite preload AND the RN-side DigitalKhatt OTFs
 * non-awaited so the Listen landing tab (which never touches the Mushaf font
 * stack) is interactive ~2 s sooner. Mushaf surfaces subscribe via
 * useMushafFontMgr and re-render when ready; worst case is a brief
 * fallback-glyph flash if the Mushaf tab is opened within ~2 s of cold launch
 * (no crash — null fontMgr is guarded; initialize() is idempotent). When the
 * flag is off, the preload stays a blocking AppInitializer step and the OTFs
 * load in its 'Arabic Fonts' service (services/qariahInitConfig.ts).
 *
 * The preload starts only after the splash has gone (whenSplashHidden()). Not
 * awaited was not enough: on a Samsung A10s (Android 10, 32-bit, 2 GB) it held
 * the JS thread for about 6.7 s in one piece (the 83,668 words turned into JS
 * objects and maps; the SQLite read itself ran on an IO thread), so the splash
 * gates waited for it, and the splash watchdog revealed the app at 12 s
 * (`splash-hide-timeout`). Started after the hide, the same build was ready in
 * 10.5-10.9 s instead of 16.7 s (planning/a10s-performance-review-2026-10-27.md).
 * A reader that opens before the hide (a restored session, a link) starts the
 * load itself (app/mushaf.tsx, app/quran/[surah].tsx); the other Mushaf
 * screens show their loading state until it is done. A launch that never
 * hides the splash (the headless Android Auto root) never needs it.
 */
// @ai Qariah (Lite mode): Lite's first screen finishes its rows and photos in
// about 2 s after the splash on a Samsung A10s, so its Mushaf load waits that
// much longer.
const LITE_MUSHAF_LOAD_DELAY_MS = 3000;

export function qariahAfterAudioReady(): void {
  guardHook('qariahAfterAudioReady', () => {
    if (!isQariahFeatureEnabled('deferMushafPreload')) {
      // The flag off is upstream's start: after the splash hides (upstream's
      // after-splash effect in app/_layout.tsx, which Qariah's layout leaves
      // out because this hook starts the load).
      void whenSplashHidden().then(() => mushafPreloadService.startIfIdle());
      return;
    }
    // @ai-start
    // Every phone loads the Mushaf data after the splash (since 2026-10-29 the
    // load reads only a verse index: planning/lite-mode-design.md, sections
    // 7f and 11). Lite mode waits LITE_MUSHAF_LOAD_DELAY_MS more; a Mushaf
    // screen opened before that starts the load itself (useLiteOnDemandData).
    const lite = isLiteMode();
    // A launch that reopens the reader (its last screen was the reader) needs
    // the data first: its load starts now, during the boot, not after the
    // splash (the splash waits for the reader anyway).
    const restoring = mushafSessionStore.getLastScreenWasMushaf();
    // @ai-end
    void (async () => {
      try {
        // @ai-start
        if (!restoring) {
          await whenSplashHidden();
          if (lite) {
            await new Promise(resolve =>
              setTimeout(resolve, LITE_MUSHAF_LOAD_DELAY_MS),
            );
          }
        }
        // @ai-end
        await Promise.all([
          mushafPreloadService.initialize(),
          Font.loadAsync({
            DigitalKhattV1: require('@/data/mushaf/legacy/DigitalKhattQuranicV1.otf'),
            DigitalKhattV2: require('@/data/mushaf/digitalkhatt/DigitalKhattFont.otf'),
          }),
        ]);
        if (__DEV__) console.log('[App] Deferred Mushaf preload complete');
      } catch (err) {
        if (__DEV__) console.warn('[App] Deferred Mushaf preload failed:', err);
      }
    })();
  });
}

/**
 * Sprint 17 (S17.6) — RFC-010 catalog-version polling. No-ops when
 * branding.catalogVersionEndpoint is unset.
 *
 * Sprint 48 (S48.6) — the local notifications: register the background
 * catalog check, and run one foreground check after the next catalog load.
 * `startQariahNotifications()` returns at once (timers and a catalog
 * subscription; services/notifications/backgroundTask.ts), so it never blocks
 * the boot. Its own guard: a throw in the poll must not skip it.
 */
export function qariahAfterCatalogReady(): void {
  guardHook('qariahAfterCatalogReady', () =>
    initCatalogVersionPolling(refetchCatalogToVersion),
  );
  guardHook('qariahAfterCatalogReady', () => startQariahNotifications());
}

/**
 * REPORT-ONLY — the boot reached 'ready'; clear the sentinel so it is not
 * reported as incomplete on the next launch (§2).
 */
export function qariahBootCompleted(): void {
  guardHook('qariahBootCompleted', () => {
    if (sentinelActive) markBootCompleted();
  });
}
