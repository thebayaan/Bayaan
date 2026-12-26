// @ai-generated
/**
 * The word-by-word meanings edition lifecycle, in one place:
 *
 * - It follows mushafSettingsStore (one subscription) and pushes the chosen
 *   edition into WBWDataService, at startup and on every change, including
 *   settings arriving from storage or from another device.
 * - It knows whether word by word is in use: word-by-word mode on, or used
 *   this session (Word Study opened, an edition picked). Content sync
 *   installs the synced editions only for a reader who uses them, and
 *   follows onWordByWordInUse through its host (services/startContentSync).
 * - It exposes one version signal, which changes whenever the words a verse
 *   shows may change (another edition chosen, an edition installed or
 *   removed, the database opened), for the views and the picker.
 */
import {useSyncExternalStore} from 'react';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {wbwDataService} from './WBWDataService';

let version = 0;
const versionListeners = new Set<() => void>();
const inUseListeners = new Set<() => void>();
let usedThisSession = false;
let stopFollowingSettings: (() => void) | null = null;

function subscribe(
  listeners: Set<() => void>,
  listener: () => void,
): () => void {
  listeners.add(listener);
  return () => {
    listeners.delete(listener);
  };
}

function dataChanged(): void {
  version += 1;
  versionListeners.forEach(listener => listener());
}

function inUseNow(): void {
  inUseListeners.forEach(listener => listener());
}

/**
 * Follows the settings (once) and opens the bundled words. The selection is
 * pushed before the database opens, so a failed open here and a lazy open
 * later still show the chosen edition.
 */
export async function startWbwEditionController(): Promise<void> {
  if (!stopFollowingSettings) {
    // Each open, reload or edition change in the service bumps the version.
    wbwDataService.setInvalidationListener(dataChanged);
    stopFollowingSettings = useMushafSettingsStore.subscribe(
      (state, previous) => {
        const editionChanged =
          state.wbwTranslationId !== previous.wbwTranslationId;
        if (editionChanged)
          wbwDataService.setTranslationEdition(state.wbwTranslationId);
        // A new edition (for example from another device) installs now if
        // word by word is in use, not at the next foreground cycle.
        if (
          (state.showWBW && !previous.showWBW) ||
          (editionChanged && isWordByWordInUse())
        )
          inUseNow();
      },
    );
    wbwDataService.setTranslationEdition(
      useMushafSettingsStore.getState().wbwTranslationId,
    );
  }
  await wbwDataService.initialize();
}

/** Word Study opened or an edition picked: its editions install now. */
export function noteWordByWordUsed(): void {
  usedThisSession = true;
  inUseNow();
}

/** Word-by-word mode is on, or word by word was used this session. */
export function isWordByWordInUse(): boolean {
  return useMushafSettingsStore.getState().showWBW || usedThisSession;
}

/** Called each time word by word comes into use (mode on, Word Study, a pick). */
export function onWordByWordInUse(listener: () => void): () => void {
  return subscribe(inUseListeners, listener);
}

/** After content sync installed or removed an edition: the reader re-reads them. */
export async function reloadInstalledWordByWord(): Promise<void> {
  await wbwDataService.reloadSynced();
}

/**
 * Bumps the version signal from outside the words database: content sync
 * loaded a new manifest (not a 304), so the picker re-reads its offers.
 */
export function wordByWordDataChanged(): void {
  dataChanged();
}

export function getWbwDataVersion(): number {
  return version;
}

export function subscribeWbwData(listener: () => void): () => void {
  return subscribe(versionListeners, listener);
}

/**
 * Changes when the word-by-word words may have changed, so a view reading
 * wbwDataService looks its verse up again, and the picker reloads.
 */
export function useWbwDataVersion(): number {
  return useSyncExternalStore(
    subscribeWbwData,
    getWbwDataVersion,
    getWbwDataVersion,
  );
}

export function resetWbwEditionControllerForTesting(): void {
  stopFollowingSettings?.();
  stopFollowingSettings = null;
  wbwDataService.setInvalidationListener(null);
  usedThisSession = false;
  versionListeners.clear();
  inUseListeners.clear();
}
