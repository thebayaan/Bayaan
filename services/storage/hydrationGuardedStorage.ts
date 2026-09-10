/**
 * Hydration-guarded persistence for zustand `persist` stores.
 *
 * WHY THIS EXISTS (GitHub #329 / Sentry QARIAHV2-20 / TECH_DEBT #191)
 * ------------------------------------------------------------------
 * zustand@4's `persist` middleware wraps every store so that ANY `set()` calls
 * `setItem()` unconditionally, with no hydration check
 * (`node_modules/zustand/middleware.js`):
 *
 *     var configResult = config(function () {
 *       set.apply(void 0, arguments);
 *       void setItem();          // <- fires on EVERY set(), unguarded
 *     }, get, api);
 *
 * When the hydrating read REJECTS, the promise chain skips `set(stateFromStorage,
 * true)` and lands in `.catch`, so the store sits at its DEFAULTS and
 * `persist.hasHydrated()` stays false. The next write of any kind then persists
 * those defaults over the user's real data — permanent, silent loss with no
 * crash and no telemetry.
 *
 * On iOS the read failure is real and observed in production: the app declares
 * `UIBackgroundModes = audio + remote-notification` and sets no
 * `NSFileProtection` class, so it inherits
 * `NSFileProtectionCompleteUntilFirstUserAuthentication`. A background wake
 * BEFORE the first unlock after a reboot finds the container unreadable and
 * AsyncStorage's `manifest.json` read fails with `NSCocoaErrorDomain 257`.
 *
 * THE FIX
 * -------
 * Refuse to persist until a read has actually succeeded. The discriminator
 * already existed (`hasHydrated()`); it was simply never consulted on the write
 * path. Guarding inside the storage adapter is strictly better than reading
 * `persist.hasHydrated()` from the store, because the adapter owns both halves
 * of the signal and has no chicken-and-egg with the store it belongs to.
 *
 * CRITICAL: a fresh install is a SUCCESSFUL read.
 * `AsyncStorage.getItem` RESOLVES with `null` when the key is absent; zustand
 * treats that as "no persisted state", merges nothing, and flips
 * `hasHydrated()` to true. Only a REJECTED read is a failure. The guard
 * therefore keys off resolve-vs-reject, never off the value — so first-run
 * persistence keeps working exactly as before.
 *
 * All 17 persisted stores go through this module. When adding a persisted
 * store, use `guardedJSONStorage` — the completeness check is that every
 * `persist(` call site in the tree names it. Note that a store can reach
 * AsyncStorage through the `@/utils/storage` alias rather than importing it
 * directly (`hooks/useSettings.ts` does), so grepping for AsyncStorage alone
 * under-counts; grep for `persist(`.
 *
 * THE WRITE HALF (GitHub #398)
 * ----------------------------
 * A failed WRITE is the other half of QARIAHV2-20 and is not destructive — the
 * in-memory state stays correct — but it is silent, because zustand discards
 * the rejection (see `services/storage/storageWriteNotice.ts` for the exact
 * mechanism). This adapter catches it, classifies it and hands it to
 * `notifyStorageWriteFailure`, which shows one out-of-storage notice per
 * session across all 17 stores.
 *
 * Deliberately NOT done here (see #329): retrying the read harder, or writing
 * defaults back after a failed read. Recovering a readable container mid-process
 * (`applicationProtectedDataDidBecomeAvailable`) is the follow-up; blocking the
 * destructive write is the fix.
 *
 * @ai Authored with AI assistance.
 */

import AsyncStorage from '@react-native-async-storage/async-storage';
import * as Sentry from '@sentry/react-native';
import {createJSONStorage} from 'zustand/middleware';
import type {StateStorage} from 'zustand/middleware';

import {notifyStorageWriteFailure} from './storageWriteNotice';

/**
 * The guard deliberately sits BENEATH the JSON layer, on the raw string
 * storage — do not lift it above `createJSONStorage`.
 *
 * That placement is what separates the two failure modes that look alike:
 *
 *   - storage UNREADABLE (`getItem` rejects) — the bytes may still be there and
 *     perfectly good, so writing would destroy them. Writes are refused.
 *   - value present but UNPARSEABLE (`JSON.parse` throws in the layer above) —
 *     the read itself succeeded, so the guard has already opened the gate. The
 *     stored blob is already garbage and overwriting it is the only way to
 *     recover, which is exactly what zustand does today. That self-healing is
 *     preserved.
 *
 * Move the guard above the JSON layer and the second case starts being treated
 * as the first: one corrupt blob would lock its store read-only on every launch,
 * forever.
 */

/** Shape of the raw string-in/string-out storage zustand's JSON layer sits on. */
type RawStorage = Pick<StateStorage, 'getItem' | 'setItem' | 'removeItem'>;

function describeError(error: unknown): string {
  if (error instanceof Error) return `${error.name}: ${error.message}`;
  return String(error);
}

/**
 * Wraps a raw string storage so writes are refused until a read has succeeded.
 *
 * Exported for direct use / testing. Most callers want `guardedJSONStorage`.
 */
export function createHydrationGuardedStateStorage(
  storeName: string,
  base: RawStorage = AsyncStorage,
): StateStorage {
  // False until a read RESOLVES. A resolved `null` (fresh install) counts.
  let readSucceeded = false;
  // One report per store per process — this can fire on every keystroke-ish
  // write, and the condition is a single fact, not N facts.
  let reportedSuppression = false;
  let reportedReadFailure = false;
  let reportedWriteFailure = false;
  let suppressedWrites = 0;

  return {
    getItem: async (name: string) => {
      try {
        const value = await base.getItem(name);
        // Resolving is the success signal, whatever the value.
        readSucceeded = true;
        return value ?? null;
      } catch (error) {
        readSucceeded = false;
        if (!reportedReadFailure) {
          reportedReadFailure = true;
          Sentry.captureMessage('persist-read-failed', {
            level: 'warning',
            tags: {scope: 'persist', store: storeName},
            extra: {key: name, error: describeError(error)},
            // Group by message so this is its own triageable issue rather than
            // collapsing into whatever call-site Sentry infers.
            fingerprint: ['persist-read-failed'],
          });
        }
        // Re-throw so zustand's hydrate() takes its failure branch and
        // `persist.hasHydrated()` stays false. Swallowing here would make the
        // store claim it hydrated from empty storage — the exact lie that makes
        // the loss silent.
        throw error;
      }
    },

    setItem: async (name: string, value: string) => {
      if (!readSucceeded) {
        suppressedWrites += 1;
        if (!reportedSuppression) {
          reportedSuppression = true;
          Sentry.addBreadcrumb({
            category: 'persist',
            message: `write suppressed before a successful read (${storeName})`,
            level: 'warning',
          });
          Sentry.captureMessage('persist-write-suppressed', {
            level: 'warning',
            tags: {scope: 'persist', store: storeName},
            extra: {key: name},
            fingerprint: ['persist-write-suppressed'],
          });
        }
        if (__DEV__) {
          console.warn(
            `[persist] "${storeName}": refusing to write before a successful read ` +
              `(suppressed ${suppressedWrites}). Writing now would overwrite the ` +
              `user's stored data with defaults. See GitHub #329.`,
          );
        }
        return;
      }

      try {
        await base.setItem(name, value);
      } catch (error) {
        // zustand calls setItem as `void setItem()`, so a rejection here is an
        // UNHANDLED rejection today. Catching converts it into a signal and
        // keeps it off the global handler. Writes stay enabled — a transient
        // write failure (e.g. NSFileWriteOutOfSpaceError 640) is not a reason
        // to stop trying, and it cannot destroy already-stored data.
        //
        // The user-facing half (GitHub #398) lives on the SHARED surface, not
        // here: `notifyStorageWriteFailure` owns both the classification and a
        // once-per-SESSION latch, so a full volume failing all 17 stores at the
        // same moment still produces exactly one notice. The per-store latch
        // below stays per-store, because Sentry wants to know which stores
        // lost writes.
        const kind = notifyStorageWriteFailure(error);
        if (!reportedWriteFailure) {
          reportedWriteFailure = true;
          Sentry.captureMessage('persist-write-failed', {
            level: 'warning',
            tags: {scope: 'persist', store: storeName, writeErrorKind: kind},
            extra: {key: name, error: describeError(error)},
            fingerprint: ['persist-write-failed'],
          });
        }
      }
    },

    // Not guarded: removeItem only runs from an explicit `persist.clearStorage()`
    // — a deliberate act, not a side effect of a failed read.
    removeItem: (name: string) => base.removeItem(name),
  };
}

/**
 * Drop-in replacement for `createJSONStorage(() => AsyncStorage)` that refuses
 * to persist until a read has succeeded.
 *
 * Identical JSON semantics to `createJSONStorage` (same parse/stringify, same
 * `null` handling) — the only behavioural difference is the write guard.
 */
export function guardedJSONStorage<S>(
  storeName: string,
  base: RawStorage = AsyncStorage,
) {
  const guarded = createHydrationGuardedStateStorage(storeName, base);
  return createJSONStorage<S>(() => guarded);
}
