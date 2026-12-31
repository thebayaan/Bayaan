// @ai-generated
import {
  getSharedPhrases,
  hasSharedPhrases,
  onMutashabihatChange,
  type VersePhrase,
} from '@/services/content/mutashabihatInstaller';
import {
  getSimilarWording,
  hasSimilarWording,
  onSimilarWordingChange,
  type SimilarVerse,
} from '@/services/content/similarWordingInstaller';
import {useInstalledContent, type InstalledReader} from './useInstalledContent';

/** What the Shared Phrases screen lists for a verse. */
export interface SharedWording {
  /** Phrases that other verses have word for word. */
  phrases: VersePhrase[];
  /** Verses with almost the same wording. */
  pairs: SimilarVerse[];
  /** Who both are from, to credit under them. */
  sources: string[];
}

// The two lists are installed apart from each other, so one that is missing or
// cannot be read must not hide the other.
const both: Pick<InstalledReader<unknown>, 'kinds' | 'onChange'> = {
  kinds: ['mutashabihat', 'similar_wording'],
  onChange(listener) {
    const stops = [
      onMutashabihatChange(listener),
      onSimilarWordingChange(listener),
    ];
    return () => stops.forEach(stop => stop());
  },
};

const HAS_SHARED: InstalledReader<boolean> = {
  ...both,
  async read(verseKey) {
    return (
      (await hasSharedPhrases(verseKey).catch(() => false)) ||
      hasSimilarWording(verseKey)
    );
  },
  none: false,
};

const SHARED: InstalledReader<SharedWording> = {
  ...both,
  async read(verseKey) {
    const [{phrases, sources}, similar] = await Promise.all([
      getSharedPhrases(verseKey).catch(() => ({phrases: [], sources: []})),
      getSimilarWording(verseKey).catch(() => ({pairs: [], sources: []})),
    ]);
    return {
      phrases,
      pairs: similar.pairs,
      sources: [...new Set([...sources, ...similar.sources])],
    };
  },
  none: {phrases: [], pairs: [], sources: []},
};

/**
 * Whether the verse (a Hafs key) shares a phrase with others, or is almost the
 * same as another, on this device.
 */
export function useHasSharedPhrases(verseKey: string | null): boolean {
  return useInstalledContent(HAS_SHARED, verseKey) ?? false;
}

/** The verse's phrases and similar verses, undefined while they are read. */
export function useSharedPhrases(verseKey: string): SharedWording | undefined {
  return useInstalledContent(SHARED, verseKey);
}
