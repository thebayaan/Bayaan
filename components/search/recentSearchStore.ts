// @ai-generated
import AsyncStorage from '@react-native-async-storage/async-storage';
import type {Surah} from '@/data/surahData';
import type {Reciter} from '@/data/reciterData';

/** Where the Search tab keeps its recent searches. */
export const RECENT_SEARCHES_KEY = 'recentSearches';
export const MAX_RECENT_SEARCHES = 10;

/**
 * A recent search: a surah or reciter opened from the results, an ayah
 * opened from the Quran search or placed by Recite to search (its Hafs key
 * and the matched Digital Khatt slots), or adhkar.
 */
export type RecentSearchItem =
  | {type: 'surah' | 'reciter'; item: Surah | Reciter; timestamp: number}
  | {
      type: 'verse';
      verseKey: string;
      positions: number[];
      recited?: boolean;
      timestamp: number;
    }
  | {
      /** An adhkar collection, or one dhikr in it, opened from the results. */
      type: 'adhkar';
      superId: string;
      dhikrId?: string;
      /** As shown when it was opened, in the app's language then. */
      title: string;
      subtitle?: string;
      timestamp: number;
    };

/** A recited ayah as the Search tab stores it among its recent searches. */
export interface RecitedRecent {
  type: 'verse';
  verseKey: string;
  positions: number[];
  /** Placed by Recite to search, not typed. */
  recited: true;
  timestamp: number;
}

const listeners = new Set<() => void>();

/** Called whenever the stored list changes from outside the Search tab. */
export function subscribeRecentSearches(listener: () => void): () => void {
  listeners.add(listener);
  return () => listeners.delete(listener);
}

/**
 * Puts an ayah that Recite to search placed first in the Search tab's
 * recent searches (an older entry for the same ayah goes), and tells the
 * tab to read the list again.
 */
export async function rememberRecitedAyah(verseKey: string): Promise<void> {
  try {
    const stored = await AsyncStorage.getItem(RECENT_SEARCHES_KEY);
    const parsed: unknown = stored ? JSON.parse(stored) : [];
    const list = Array.isArray(parsed)
      ? (parsed as Array<{type?: string; verseKey?: string}>).filter(
          item => typeof item === 'object' && item !== null,
        )
      : [];
    const entry: RecitedRecent = {
      type: 'verse',
      verseKey,
      positions: [],
      recited: true,
      timestamp: Date.now(),
    };
    const updated = [
      entry,
      ...list.filter(
        item => !(item.type === 'verse' && item.verseKey === verseKey),
      ),
    ].slice(0, MAX_RECENT_SEARCHES);
    await AsyncStorage.setItem(RECENT_SEARCHES_KEY, JSON.stringify(updated));
    listeners.forEach(listener => listener());
  } catch (error) {
    console.error('Error saving a recited ayah:', error);
  }
}

/** The ayah Recite to search placed last, if any (its Hafs key). */
export async function getLastRecitedAyah(): Promise<string | null> {
  try {
    const stored = await AsyncStorage.getItem(RECENT_SEARCHES_KEY);
    const parsed: unknown = stored ? JSON.parse(stored) : [];
    if (!Array.isArray(parsed)) return null;
    const recited = (parsed as Array<Partial<RecitedRecent>>)
      .filter(item => item?.type === 'verse' && item.recited === true)
      .sort((a, b) => (b.timestamp ?? 0) - (a.timestamp ?? 0))[0];
    return typeof recited?.verseKey === 'string' ? recited.verseKey : null;
  } catch {
    return null;
  }
}
