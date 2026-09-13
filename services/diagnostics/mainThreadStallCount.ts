// @ai
// services/diagnostics/mainThreadStallCount.ts
// --------------------------------------------
// Carries the number of native main-thread stalls in one process to the next
// cold start. There it rides on the existing once-per-process PostHog event
// `cold_start_began` as `prev_process_main_thread_stalls`. No new event.
//
// Why (#217 review): the stall buffer in diagnostics.ts rides on other Sentry
// events, so it is evidence, not a rate. A stall that recovers with no later
// Sentry event leaves no trace there. This count keeps a rate: the share of
// cold starts whose previous process had at least one stall.
//
// Persisted in MMKV because the process that stalled may die (an ANR kill)
// before it can report. FAILS CLOSED: when the store cannot be opened, read or
// written, nothing is carried and nothing is sent. Never throws.

interface CountStore {
  getString(key: string): string | undefined;
  set(key: string, value: string): void;
  remove(key: string): boolean;
}

const KEY = 'diag:main-thread-stalls:last-process';

// undefined = not tried yet; null = cannot persist (fail closed).
let _store: CountStore | null | undefined;
function store(): CountStore | null {
  if (_store !== undefined) return _store;
  try {
    // Lazy: diagnostics.ts is imported by many Jest suites, and
    // react-native-mmkv cannot load in Jest. Same 'analytics' store as the
    // memory probe; the key prefix keeps them apart.
    const {createMMKV} =
      require('react-native-mmkv') as typeof import('react-native-mmkv');
    _store = createMMKV({id: 'analytics'}) as unknown as CountStore;
  } catch {
    _store = null;
  }
  return _store;
}

// The previous process's count. undefined = not read yet in this process.
let previous: number | null | undefined;

/** Read and clear the previous process's count, once per process. It runs
 *  before the first write of this process, so a new stall never overwrites
 *  the value that has not been reported yet. */
function readPrevious(): void {
  if (previous !== undefined) return;
  previous = null;
  try {
    const s = store();
    if (!s) return;
    const raw = s.getString(KEY);
    if (raw) {
      const n = Number(raw);
      if (Number.isInteger(n) && n > 0) previous = n;
    }
    s.remove(KEY);
  } catch {
    previous = null;
  }
}

/** Record how many stalls this process has had so far. */
export function persistMainThreadStallCount(count: number): void {
  try {
    readPrevious();
    store()?.set(KEY, String(count));
  } catch {
    // fail closed — never throw into the watchdog listener
  }
}

/** The previous process's stall count, or null when it had none or it cannot
 *  be read. Returns a value only once per process. */
export function takePreviousProcessMainThreadStalls(): number | null {
  try {
    readPrevious();
    const value = previous ?? null;
    previous = null;
    return value;
  } catch {
    return null;
  }
}

/** Test seam — forget the handle and the read state (a new process). The
 *  stored value, if any, stays. */
export function __resetMainThreadStallCountForTests(): void {
  _store = undefined;
  previous = undefined;
}
