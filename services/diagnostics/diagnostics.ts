// @ai
// Diagnostic instrumentation for the "app freezes / stuck on logo" reports.
//
// ENTIRELY gated behind EXPO_PUBLIC_DIAGNOSTIC_MODE === 'true'. A normal build
// (flag unset) imports this module but every entry point early-returns, so the
// shipping app is byte-for-behavior identical. Only a purpose-built diagnostic
// release APK (built with EXPO_PUBLIC_DIAGNOSTIC_MODE=true) turns it on.
//
// Coverage — the three freeze classes, each caught globally without touching
// screen/nav code:
//   1. Stuck-on-logo / cold-start hang  -> the boot watchdog in app/_layout.tsx
//      (fires 'slow-cold-start' tagged with the phase it stalled in; in
//      diagnostic mode the threshold drops to 5s and the event is flushed).
//   2. JS-thread stall (sync work / loop / blocking bridge call) -> the
//      heartbeat below: a timer that measures the gap between its own ticks; a
//      large overrun means the JS thread was blocked, so we capture+flush
//      'diagnostic-js-stall'.
//   3. Native main-thread freeze -> Sentry's Android ANR watchdog (already on;
//      the QARIAHV2-F ANR proves it works). The breadcrumbs + device context
//      set here ride along on whatever event it produces.
//
// Cost discipline (matches the build rationale given to the user): tracesSample
// stays untouched; flush() is scoped to actual diagnostic events + background
// only, never a hot path; breadcrumbs are in-memory ring-buffer pushes. So the
// build is not perceptibly slower than the normal release.

import * as Sentry from '@sentry/react-native';
import {AppState, type AppStateStatus} from 'react-native';

export const DIAGNOSTIC_MODE =
  process.env.EXPO_PUBLIC_DIAGNOSTIC_MODE === 'true';

const HEARTBEAT_INTERVAL_MS = 2000;
// Gap BEYOND the interval that counts as a stall (so a tick that arrives >5s
// late on a 2s cadence is a >3s freeze). 3s is comfortably past legitimate
// slow-but-not-frozen work (a heavy Skia render / SQLite import) so we don't
// flood Sentry with false positives.
const STALL_OVERRUN_THRESHOLD_MS = 3000;
const STALL_REPORT_DEBOUNCE_MS = 10000;

let installed = false;
let lastTick = 0;
let lastStallReportAt = 0;

/** In-memory breadcrumb. No-op unless this is a diagnostic build. */
export function diagBreadcrumb(
  message: string,
  data?: Record<string, unknown>,
): void {
  if (!DIAGNOSTIC_MODE) return;
  Sentry.addBreadcrumb({category: 'diag', message, level: 'info', data});
}

/**
 * Capture a diagnostic event and eagerly flush it so it survives the OS killing
 * a hung app a moment later. Flush is deliberately confined to this path.
 */
async function captureAndFlush(
  message: string,
  tags: Record<string, string>,
  extra?: Record<string, unknown>,
): Promise<void> {
  Sentry.captureMessage(message, {
    level: 'warning',
    tags: {scope: 'diagnostic', ...tags},
    extra,
  });
  try {
    await Sentry.flush();
  } catch {
    // best-effort; a failed flush must never throw into the heartbeat
  }
}

function bucketMs(ms: number): string {
  if (ms < 5000) return '3-5s';
  if (ms < 10000) return '5-10s';
  if (ms < 20000) return '10-20s';
  return '20s+';
}

function startHeartbeat(): void {
  lastTick = Date.now();
  setInterval(() => {
    const now = Date.now();
    const overrun = now - lastTick - HEARTBEAT_INTERVAL_MS;
    lastTick = now;
    if (overrun < STALL_OVERRUN_THRESHOLD_MS) return;
    // Debounce: one report per freeze, not one per missed tick when the thread
    // resumes after a long block.
    if (now - lastStallReportAt < STALL_REPORT_DEBOUNCE_MS) return;
    lastStallReportAt = now;
    void captureAndFlush(
      'diagnostic-js-stall',
      {
        app_state: AppState.currentState ?? 'unknown',
        stall_bucket: bucketMs(overrun),
      },
      {overrun_ms: overrun},
    );
  }, HEARTBEAT_INTERVAL_MS);
}

/**
 * Attach device-tier context — the dominant "stuck on logo" hypothesis is a
 * low-RAM device + heavy build, so total RAM is the single most useful field.
 * All best-effort; expo-device / expo-file-system never block boot.
 */
async function setDeviceContext(): Promise<void> {
  try {
    const Device = await import('expo-device');
    const totalMem = Device.totalMemory; // bytes (Android); null on some iOS
    const isLowRam =
      typeof totalMem === 'number' ? totalMem < 3 * 1024 * 1024 * 1024 : null;

    let freeStorageMb: number | null = null;
    try {
      const fs = await import('expo-file-system');
      const getFree = (fs as {getFreeDiskStorageAsync?: () => Promise<number>})
        .getFreeDiskStorageAsync;
      if (typeof getFree === 'function') {
        freeStorageMb = Math.round((await getFree()) / (1024 * 1024));
      }
    } catch {
      // free-storage API moved across expo-file-system majors; non-critical
    }

    Sentry.setContext('device_tier', {
      model: Device.modelName ?? null,
      brand: Device.brand ?? null,
      os: `${Device.osName ?? ''} ${Device.osVersion ?? ''}`.trim() || null,
      total_ram_mb:
        typeof totalMem === 'number'
          ? Math.round(totalMem / (1024 * 1024))
          : null,
      free_storage_mb: freeStorageMb,
      is_low_ram: isLowRam,
      cpu_abis: Device.supportedCpuArchitectures ?? null,
      year_class: Device.deviceYearClass ?? null,
    });
    if (isLowRam !== null) {
      Sentry.setTag('ram_tier', isLowRam ? 'low' : 'normal');
    }
  } catch {
    // expo-device optional; never block boot on context-gathering
  }
}

/**
 * Install all diagnostic probes. Call once, right after Sentry.init. No-op on a
 * normal (non-diagnostic) build and idempotent.
 */
export function installDiagnostics(): void {
  if (!DIAGNOSTIC_MODE || installed) return;
  installed = true;

  Sentry.setTag('diagnostic_build', 'true');
  void setDeviceContext();
  startHeartbeat();
  diagBreadcrumb('diagnostics-installed');

  // Flush queued events when the app goes to the background — if the user
  // force-quits a hung app right after, the trail still makes it out.
  AppState.addEventListener('change', (state: AppStateStatus) => {
    diagBreadcrumb('app-state', {state});
    if (state === 'background' || state === 'inactive') {
      void Sentry.flush();
    }
  });
}
