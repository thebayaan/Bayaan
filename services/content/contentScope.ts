import branding from '@/config/branding';
import type {ContentKind} from '@/types/content';
import {resolveContentApiBase} from './contentApi';

// Kept apart from contentSync so a store (the settings migration) can ask
// which kinds the engine owns without loading the engine and its stores.

/**
 * The single gate for every caller: the kinds this engine owns. Empty without
 * an API base URL, or when a fork keeps its own tafsirProvider: the cycle is
 * anchored on tafsir (adoption, first-launch install), so the engine only runs
 * while it owns tafsir. Translations ride along unless a fork keeps its own
 * translationProvider (RFC-009).
 */
export function managedKinds(): ContentKind[] {
  if (branding.tafsirProvider || resolveContentApiBase() === null) return [];
  // @ai-start
  // Word-by-word meanings and transliterations ride along with tafsir: the
  // bundled English stays the fallback, so no fork provider replaces them.
  const readingAids: ContentKind[] = [
    'wbw_translation',
    'wbw_transliteration',
    'chapter_info',
    'related_verses',
    'mutashabihat',
    'similar_wording',
  ];
  // Keep off until every surface uses the same launch edition. Bind Mushaf
  // word layouts and Second Look scoring to that edition, and fall back to
  // the bundle everywhere if their word alignment cannot be verified.
  if (process.env.EXPO_PUBLIC_QPC_HAFS_ENABLED === 'true')
    readingAids.push('hafs_text');
  return branding.translationProvider
    ? ['tafsir', ...readingAids]
    : ['tafsir', 'translation', ...readingAids];
  // @ai-end
}

// When false, initContentSync, installContent and removeContent must not be called.
export function isEngineManagingTafsir(): boolean {
  return managedKinds().includes('tafsir');
}

export function isEngineManagingTranslations(): boolean {
  return managedKinds().includes('translation');
}

export function isEngineManagingWordByWord(): boolean {
  return managedKinds().includes('wbw_translation'); // @ai
}
