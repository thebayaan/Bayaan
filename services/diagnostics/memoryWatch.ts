// @ai
// services/diagnostics/memoryWatch.ts
// -----------------------------------
// REPORT-ONLY app-memory instrumentation. Attaches the app process's used
// memory (PSS, via react-native-device-info) to Sentry as a refreshed
// `app_memory` context + a breadcrumb trail, so a native crash — especially a
// libc SIGABRT from a failed native allocation (GH #143), or the OOM cluster
// (#150–154 / #157 / #160) — carries "how much memory was the app holding right
// before it died", which classifies it OOM-adjacent vs a logic abort.
//
// device-info's getUsedMemory() is PSS (native + dalvik + graphics) — a coarse
// but real pressure signal, and the right one for a *native* abort (a failed
// malloc/new aborts at the native layer). The precise dalvik-heap-max (the
// ~256 MB Java OOM cap) would need a native module reading Runtime.getRuntime();
// not worth one for this — the PSS trend plus Sentry's existing device
// free-memory context cover the classification.
//
// Telemetry only. Errors are swallowed — memory probing must never affect the app.

import DeviceInfo from 'react-native-device-info';
import * as Sentry from '@sentry/react-native';
import {AppState, type AppStateStatus} from 'react-native';
import {DIAGNOSTIC_BUILD_FLAG} from './diagnostics';

const MB = 1024 * 1024;
let started = false;
let lastUsedMB = 0;

/** Read app + device memory once and attach it to Sentry (context + breadcrumb). */
export async function captureMemorySnapshot(reason: string): Promise<void> {
  try {
    const [usedBytes, totalBytes] = await Promise.all([
      DeviceInfo.getUsedMemory(),
      DeviceInfo.getTotalMemory(),
    ]);
    if (!Number.isFinite(usedBytes) || usedBytes <= 0) return;
    const usedMB = Math.round(usedBytes / MB);
    const totalMB =
      Number.isFinite(totalBytes) && totalBytes > 0 ? Math.round(totalBytes / MB) : null;
    const pctOfDevice = totalMB ? Math.round((usedMB / totalMB) * 100) : null;
    const data = {
      app_used_mb: usedMB,
      device_total_mb: totalMB,
      app_pct_of_device: pctOfDevice,
      delta_mb: usedMB - lastUsedMB,
      reason,
    };
    // Context = last-known snapshot; it rides along on the next crash/event.
    // Always refreshed (cheap, no breadcrumb spam).
    Sentry.setContext('app_memory', data);
    // Breadcrumb ONLY on memory pressure (>=85%). Routine snapshots were
    // flooding the breadcrumb buffer and burying the freeze lead-in; the context
    // above already carries the latest value onto any captured event.
    if (pctOfDevice !== null && pctOfDevice >= 85) {
      Sentry.addBreadcrumb({
        category: 'memory',
        type: 'info',
        level: 'warning',
        message: `app_memory ${usedMB}MB${totalMB ? ` / ${totalMB}MB device` : ''} (${reason})`,
        data,
      });
    }
    lastUsedMB = usedMB;
  } catch {
    // report-only — never let memory probing throw into the boot path
  }
}

/**
 * Start report-only app-memory tracking. Idempotent; returns a cleanup fn.
 * Runs in ALL builds — cheap: one snapshot at boot + one on each foreground/
 * background transition. Adds 30s polling only in diagnostic builds (where the
 * extra resolution is wanted and overhead is acceptable).
 */
export function startMemoryWatch(): () => void {
  if (started) return () => {};
  started = true;
  void captureMemorySnapshot('boot');
  const sub = AppState.addEventListener('change', (s: AppStateStatus) => {
    if (s === 'active' || s === 'background') void captureMemorySnapshot(`appstate:${s}`);
  });
  let timer: ReturnType<typeof setInterval> | undefined;
  if (DIAGNOSTIC_BUILD_FLAG) {
    timer = setInterval(() => void captureMemorySnapshot('interval'), 30_000);
  }
  return () => {
    sub.remove();
    if (timer) clearInterval(timer);
    started = false;
  };
}
