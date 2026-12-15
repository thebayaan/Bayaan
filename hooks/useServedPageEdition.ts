// @ai-generated
/**
 * What the data service serves now, for React and for plain callers: the
 * line layout and the page edition (mushafLineLayout.ts). Tolerates test
 * stand-ins without the members or without subscribeCacheChanges: they
 * read as Madani 1421 and never notify.
 */
import {useSyncExternalStore} from 'react';
import {digitalKhattDataService} from '@/services/mushaf/DigitalKhattDataService';
import type {
  MushafLineLayout,
  PageEdition,
} from '@/services/mushaf/mushafLineLayout';

export function subscribeToServing(listener: () => void): () => void {
  if (typeof digitalKhattDataService?.subscribeCacheChanges !== 'function') {
    return () => undefined;
  }
  return digitalKhattDataService.subscribeCacheChanges(listener);
}

export function getServedLineLayout(): MushafLineLayout {
  return digitalKhattDataService?.servedLineLayout ?? '1421';
}

export function getServedPageEdition(): PageEdition {
  return digitalKhattDataService?.servedPageEdition ?? 'madani';
}

export function useServedLineLayout(): MushafLineLayout {
  return useSyncExternalStore(subscribeToServing, getServedLineLayout);
}

export function useServedPageEdition(): PageEdition {
  return useSyncExternalStore(subscribeToServing, getServedPageEdition);
}
