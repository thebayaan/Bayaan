// @ai-generated
/**
 * Tells screens that content sync loaded a manifest (the catalog of what
 * can be installed may have changed). Kept free of imports so a store can
 * listen without loading the engine.
 */
const listeners = new Set<() => void>();

export function notifyManifestLoaded(): void {
  listeners.forEach(listener => listener());
}

export function subscribeManifestLoaded(listener: () => void): () => void {
  listeners.add(listener);
  return () => {
    listeners.delete(listener);
  };
}
