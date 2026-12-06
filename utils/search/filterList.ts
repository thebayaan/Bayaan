// @ai-generated
/**
 * Generic ranked list search built on `createSearchIndex` plus collection
 * matchers that always route surah & reciter entities through `createSurahSearch`
 * / `createReciterSearch` and verse references through `matchesVerseReference`
 * (search-guidelines §2.1 S1–S5, §3.1).
 *
 * Replaces `utils/collectionSearch.ts`.
 */
import type {Surah} from '@/data/surahData';
import type {Reciter} from '@/data/reciterData';
import {SURAH_ALIASES, SURAH_NAME_SPELLINGS} from '@/data/searchAliases';
import {getReciterDisplayName} from '@/i18n/format';
import {
  createReciterSearch,
  createSurahSearch,
  rankReciters,
  rankSurahs,
} from './catalog';
import {
  createSearchIndex,
  TIER,
  type SearchField,
  type SearchHit,
  type SearchIndex,
} from './createSearchIndex';
import {matchesVerseReference} from './references';

export interface RankListOptions<T> {
  boost?: (item: T) => number;
  fillerWords?: ReadonlySet<string>;
  /** Retry with `allowOneMissingWord` when the strict pass returns nothing. */
  allowOneMissingWordFallback?: boolean;
  limit?: number;
}

// Memoise indexes per `items` array reference + `fields` reference so typing
// character-by-character over an unchanged list does not rebuild the index.
const listIndexCache = new WeakMap<
  readonly unknown[],
  WeakMap<readonly SearchField<never>[], SearchIndex<never>>
>();

function getMemoizedIndex<T>(
  items: readonly T[],
  fields: readonly SearchField<T>[],
  options?: RankListOptions<T>,
): SearchIndex<T> {
  if (options?.boost || options?.fillerWords) {
    return createSearchIndex(items, {
      fields,
      boost: options.boost,
      fillerWords: options.fillerWords,
    });
  }
  let byFields = listIndexCache.get(items);
  if (!byFields) {
    byFields = new WeakMap();
    listIndexCache.set(items, byFields);
  }
  const key = fields as unknown as readonly SearchField<never>[];
  let index = byFields.get(key) as unknown as SearchIndex<T> | undefined;
  if (!index) {
    index = createSearchIndex(items, {fields});
    byFields.set(key, index as unknown as SearchIndex<never>);
  }
  return index;
}

/**
 * Ranks `items` against `query` using the shared `createSearchIndex` engine.
 * Returns `items` in their original order when `query` is blank, and in
 * relevance order while searching (S2, S4).
 */
export function rankList<T>(
  items: readonly T[],
  query: string,
  fields: readonly SearchField<T>[],
  options?: RankListOptions<T>,
): T[] {
  if (!query.trim()) return [...items];
  const index = getMemoizedIndex(items, fields, options);
  const limit = options?.limit;
  let hits: SearchHit<T>[] = index.search(query, limit);
  if (hits.length === 0 && options?.allowOneMissingWordFallback !== false) {
    hits = index.search(query, limit, {allowOneMissingWord: true});
  }
  return hits.map(hit => hit.item);
}

/**
 * Ranks a list of items that carry a surah and/or reciter (e.g. Loved tracks,
 * Downloads, Uploads) using `createSurahSearch` and `createReciterSearch` (S1),
 * plus optional extra text fields (e.g. upload title/filename) via
 * `createSearchIndex` (S2), returning matches in relevance order (S4).
 *
 * Also supports compound queries naming both a reciter and a surah (e.g.
 * "husary yaseen").
 */
export function rankCollectionItems<T>(
  items: readonly T[],
  query: string,
  extract: {
    getSurah?: (item: T) => Surah | null | undefined;
    getReciter?: (item: T) => Reciter | null | undefined;
    getExtraText?: (item: T) => readonly (string | null | undefined)[];
  },
): T[] {
  const q = query.trim();
  if (!q) return [...items];

  // Collect distinct surahs & reciters present in `items`.
  const surahsById = new Map<number, Surah>();
  const recitersById = new Map<string, Reciter>();
  for (const item of items) {
    const surah = extract.getSurah?.(item);
    if (surah) surahsById.set(surah.id, surah);
    const reciter = extract.getReciter?.(item);
    if (reciter) recitersById.set(reciter.id, reciter);
  }

  // Score surahs through the shared surah ranker (S1).
  const surahScores = new Map<number, number>();
  if (surahsById.size > 0) {
    const surahHits = createSurahSearch([...surahsById.values()]).search(q);
    for (const hit of surahHits) {
      surahScores.set(hit.item.id, hit.score);
    }
  }

  // Score reciters through the shared reciter ranker (S1).
  const reciterScores = new Map<string, number>();
  if (recitersById.size > 0) {
    const reciterIndex = createReciterSearch([...recitersById.values()]);
    let reciterHits = reciterIndex.search(q);
    if (reciterHits.length === 0) {
      reciterHits = reciterIndex.search(q, undefined, {
        allowOneMissingWord: true,
      });
    }
    for (const hit of reciterHits) {
      reciterScores.set(hit.item.id, hit.score);
    }
  }

  // Score optional extra text fields through createSearchIndex (S2).
  const extraScores = new Map<T, number>();
  if (extract.getExtraText) {
    const extraIndex = createSearchIndex(items, {
      fields: [
        {
          get: item =>
            (extract.getExtraText?.(item) ?? []).filter(
              (v): v is string => typeof v === 'string' && v.length > 0,
            ),
          weight: 1,
        },
      ],
    });
    let extraHits = extraIndex.search(q);
    if (extraHits.length === 0) {
      extraHits = extraIndex.search(q, undefined, {allowOneMissingWord: true});
    }
    for (const hit of extraHits) {
      extraScores.set(hit.item, hit.score);
    }
  }

  const scored: Array<{item: T; score: number; index: number}> = [];
  items.forEach((item, index) => {
    const surah = extract.getSurah?.(item);
    const reciter = extract.getReciter?.(item);
    const sScore = surah ? (surahScores.get(surah.id) ?? 0) : 0;
    const rScore = reciter ? (reciterScores.get(reciter.id) ?? 0) : 0;
    const eScore = extraScores.get(item) ?? 0;
    let best = Math.max(sScore, rScore, eScore);
    // Slight tie-break boost when both surah and reciter match.
    if (sScore > 0 && rScore > 0) best += 5;
    if (best > 0) {
      scored.push({item, score: best, index});
    }
  });

  if (scored.length > 0) {
    scored.sort((a, b) => b.score - a.score || a.index - b.index);
    return scored.map(entry => entry.item);
  }

  // Fallback for compound queries spanning surah + reciter (e.g. "husary yaseen"):
  // index combined surah + reciter + extra fields with the same aliases & names.
  const combinedIndex = createSearchIndex(items, {
    fields: [
      {
        get: item => {
          const surah = extract.getSurah?.(item);
          if (!surah) return [];
          return [
            surah.name,
            surah.name_arabic,
            surah.translated_name_english,
            String(surah.id),
            ...(SURAH_ALIASES[surah.id] ?? []),
            ...(SURAH_NAME_SPELLINGS[surah.id] ?? []),
          ];
        },
        weight: 1,
      },
      {
        get: item => {
          const reciter = extract.getReciter?.(item);
          if (!reciter) return [];
          return [reciter.name, getReciterDisplayName(reciter, 'ar')];
        },
        weight: 1,
      },
      {
        get: item =>
          (extract.getExtraText?.(item) ?? []).filter(
            (v): v is string => typeof v === 'string' && v.length > 0,
          ),
        weight: 0.9,
      },
    ],
  });
  return combinedIndex.search(q).map(hit => hit.item);
}

/**
 * Ranks verse-bearing collection items (bookmarks, notes) against `query`:
 * matches verse references ("2:255", "2:25", "2:255-257", "kahf 10", "kursi")
 * via `matchesVerseReference` (S5), surah names via `rankSurahs` (S1), and
 * optional note text via `createSearchIndex` (S2), ordered by relevance (S4).
 */
export function rankVerseItems<T>(
  items: readonly T[],
  query: string,
  extract: {
    getSurahNumber: (item: T) => number;
    getAyahNumber: (item: T) => number;
    getSurah: (item: T) => Surah | undefined;
    getText?: (item: T) => string | null | undefined;
  },
): T[] {
  const q = query.trim();
  if (!q) return [...items];

  const surahsById = new Map<number, Surah>();
  for (const item of items) {
    const surah = extract.getSurah(item);
    if (surah) surahsById.set(surah.id, surah);
  }

  const surahScores = new Map<number, number>();
  if (surahsById.size > 0) {
    const surahHits = createSurahSearch([...surahsById.values()]).search(q);
    for (const hit of surahHits) {
      surahScores.set(hit.item.id, hit.score);
    }
  }

  const textScores = new Map<T, number>();
  if (extract.getText) {
    const textIndex = createSearchIndex(items, {
      fields: [{get: item => extract.getText?.(item) ?? '', weight: 1}],
    });
    let textHits = textIndex.search(q);
    if (textHits.length === 0) {
      textHits = textIndex.search(q, undefined, {allowOneMissingWord: true});
    }
    for (const hit of textHits) {
      textScores.set(hit.item, hit.score);
    }
  }

  const scored: Array<{item: T; score: number; index: number}> = [];
  items.forEach((item, index) => {
    const surahNum = extract.getSurahNumber(item);
    const ayahNum = extract.getAyahNumber(item);
    const refMatch = matchesVerseReference(q, surahNum, ayahNum)
      ? TIER.exact + 10
      : 0;
    const sScore = surahScores.get(surahNum) ?? 0;
    const tScore = textScores.get(item) ?? 0;
    const best = Math.max(refMatch, sScore, tScore);
    if (best > 0) {
      scored.push({item, score: best, index});
    }
  });

  scored.sort((a, b) => b.score - a.score || a.index - b.index);
  return scored.map(entry => entry.item);
}

// Re-export the canonical entity rankers so callers have one import hub.
export {rankSurahs, rankReciters};
