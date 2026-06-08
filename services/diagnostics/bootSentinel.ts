// @ai
// Boot-not-completed sentinel — REPORT-ONLY observability for the Samsung
// "stuck on the green logo" hard-hang class
// (planning/observability-gap-samsung-hang-2026-06-08.md, §2).
//
// THE PROBLEM IT SOLVES: a genuine cold-start hang can freeze the JS thread or
// get the app OEM-killed BEFORE any in-process watchdog can captureMessage +
// flush. The existing 8s `slow-cold-start` watchdog only fires if the JS event
// loop is still alive to run its timer — a hard native hang silences it. This
// sentinel is the ONLY mechanism that survives a fully-wedged launch: it needs
// nothing from the hung process except one synchronous MMKV write on the FIRST
// line of prepare() (pre-await). If launch N never cleared it, launch N+1
// reports that N hung.
//
// REPORT-ONLY: this module writes/reads an MMKV flag and surfaces a signal on
// the next boot. It does NOT alter boot flow, force any ready state, or change
// what the user sees.

import {createMMKV} from 'react-native-mmkv';

// Reuse the existing 'analytics' MMKV store (already opened by deviceId.ts).
const mmkv = createMMKV({id: 'analytics'});

const PENDING_KEY = 'boot:incomplete'; // JSON {startedAt, version, build}
const LAST_OK_KEY = 'boot:last_completed'; // timestamp string

interface PendingBoot {
  startedAt: number;
  version: string;
  build: string;
}

// Captured synchronously inside markBootStarted (which runs on the first line of
// prepare()). consumePreviousIncompleteBoot() reads + clears it once, after
// PostHog is connected, so the report has an analytics instance.
let pendingFromLastLaunch: PendingBoot | null = null;

/**
 * Call as the FIRST thing in prepare(), before any await. Writes the sentinel
 * for THIS launch, and — if a sentinel from a PREVIOUS launch is still present —
 * stashes it so the previous incomplete boot can be reported once boot is far
 * enough along to emit telemetry.
 */
export function markBootStarted(version: string, build: string): void {
  try {
    const prev = mmkv.getString(PENDING_KEY);
    if (prev) {
      try {
        pendingFromLastLaunch = JSON.parse(prev) as PendingBoot;
      } catch {
        // Corrupt record — ignore; never block boot on the sentinel.
      }
    }
    mmkv.set(
      PENDING_KEY,
      JSON.stringify({startedAt: Date.now(), version, build}),
    );
  } catch {
    // MMKV must never throw into the boot path. Losing the sentinel just means
    // one missed signal, never a worse boot.
  }
}

/** Read + clear the stashed previous-launch sentinel (returns it at most once). */
export function consumePreviousIncompleteBoot(): PendingBoot | null {
  const p = pendingFromLastLaunch;
  pendingFromLastLaunch = null;
  return p;
}

/**
 * Call when the app is fully interactive (right after markBoot('ready')). Clears
 * THIS launch's sentinel so it isn't reported as incomplete on the next boot.
 */
export function markBootCompleted(): void {
  try {
    mmkv.remove(PENDING_KEY); // react-native-mmkv v4: key delete is remove()
    mmkv.set(LAST_OK_KEY, String(Date.now()));
  } catch {
    // Best-effort; a failed clear at worst yields one false-positive signal next
    // launch, never a degraded boot.
  }
}
