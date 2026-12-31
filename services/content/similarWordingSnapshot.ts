// @ai-generated
import type {QfSnapshot} from '@/types/content';
import {isPosition, readVerses, type PhraseVerse} from './mutashabihatSnapshot';
import {isRecord} from './qfSnapshot';

/** Words of a verse that differ from those of the other verse of its pair. */
export interface VerseDifference {
  /** Why, as Quran Foundation names it. Can be one this version does not know. */
  kind: string;
  /**
   * Positions of the words, counted as in `ranges`. Empty when only the other
   * verse has them.
   */
  positions: number[];
}

/**
 * A verse of a pair: its similar part, and the words in it that differ. Both
 * verses have the same differences in the same order.
 */
export interface PairVerse extends PhraseVerse {
  differences: VerseDifference[];
}

/** Two verses with almost the same wording. */
export interface SimilarPair {
  id: number;
  verses: PairVerse[];
}

function invalid(): Error {
  return new Error('invalid_similar_wording');
}

/** One difference as each of the two verses has it, in their order. */
function readDifference(
  value: unknown,
  verses: readonly PhraseVerse[],
): VerseDifference[] {
  if (!isRecord(value) || !Array.isArray(value.words)) throw invalid();
  const {kind, words} = value;
  if (typeof kind !== 'string' || !kind) throw invalid();
  if (words.length !== verses.length) throw invalid();
  const sides = verses.map(({surah, ayah, ranges}, side) => {
    const entry: unknown = words[side];
    if (
      !isRecord(entry) ||
      entry.verse_key !== `${surah}:${ayah}` ||
      !Array.isArray(entry.positions) ||
      !entry.positions.every(
        position =>
          isPosition(position) &&
          ranges.some(({from, to}) => position >= from && position <= to),
      )
    )
      throw invalid();
    return {kind, positions: entry.positions as number[]};
  });
  if (!sides.some(({positions}) => positions.length)) throw invalid();
  return sides;
}

function readPair(row: Record<string, unknown>): PairVerse[] {
  const verses = readVerses(row.members);
  if (
    verses.length !== 2 ||
    !Array.isArray(row.differences) ||
    !row.differences.length
  )
    throw invalid();
  const differences = row.differences.map(difference =>
    readDifference(difference, verses),
  );
  return verses.map((verse, side) => ({
    ...verse,
    differences: differences.map(sides => sides[side]),
  }));
}

/**
 * The pairs of a `similar_wording` snapshot: verses that are easy to mix up
 * because their wording is almost the same. A broken row refuses the whole
 * snapshot, as for the phrases, and record types and kinds of likeness this
 * version does not know are skipped.
 */
export function parseSimilarWording(snapshot: QfSnapshot): SimilarPair[] {
  const pairs: SimilarPair[] = [];
  const ids = new Set<number>();
  for (const row of snapshot.records) {
    if (
      row.record_type !== 'mutashabihat_group' ||
      row.kind !== 'similar_wording'
    )
      continue;
    if (!isPosition(row.id) || ids.has(row.id)) throw invalid();
    ids.add(row.id);
    pairs.push({id: row.id, verses: readPair(row)});
  }
  if (!pairs.length) throw new Error('empty_similar_wording');
  return pairs;
}
