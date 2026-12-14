// @ai-generated
import {useSyncExternalStore} from 'react';

// Kept apart from WBWDataService so views (and tests that stub the service)
// can follow changes without the service itself.
let version = 0;
const listeners = new Set<() => void>();

/** Called by WBWDataService whenever the words a verse shows may change. */
export function bumpWbwDataVersion(): void {
  version += 1;
  listeners.forEach(listener => listener());
}

export function getWbwDataVersion(): number {
  return version;
}

export function subscribeWbwDataVersion(listener: () => void): () => void {
  listeners.add(listener);
  return () => {
    listeners.delete(listener);
  };
}

/**
 * Changes when the word-by-word words may have changed (another meanings
 * edition chosen, a synced edition installed or removed), so a view reading
 * wbwDataService looks its verse up again.
 */
export function useWbwDataVersion(): number {
  return useSyncExternalStore(
    subscribeWbwDataVersion,
    getWbwDataVersion,
    getWbwDataVersion,
  );
}
