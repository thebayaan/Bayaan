// @ai-generated
import type {QfSnapshot} from '@/types/content';
import {isPosition, readVerses, type PhraseVerse} from './mutashabihatSnapshot';
import {isRecord} from './qfSnapshot';

/** A verse of a pair: its similar part, and the words in it that differ. */
export interface PairVerse extends PhraseVerse {
  /**
   * Positions of the words, counted as in `ranges`. Empty when only the other
   * verse has more words.
   */
  marks: number[];
}

/** Two verses with almost the same wording. */
export interface SimilarPair {
  id: number;
  verses: PairVerse[];
}

function invalid(): Error {
  return new Error('invalid_similar_wording');
}

/** The positions a difference has in each of the two verses, in their order. */
function readDifference(
  value: unknown,
  verses: readonly PhraseVerse[],
): number[][] {
  if (!isRecord(value) || !Array.isArray(value.words)) throw invalid();
  const {words} = value;
  if (words.length !== verses.length) throw invalid();
  const sides = verses.map(({surah, ayah}, side) => {
    const entry: unknown = words[side];
    if (
      !isRecord(entry) ||
      entry.verse_key !== `${surah}:${ayah}` ||
      !Array.isArray(entry.positions) ||
      !entry.positions.every(isPosition)
    )
      throw invalid();
    return entry.positions;
  });
  if (!sides.some(side => side.length)) throw invalid();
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
  // Why two words differ (another word, another order, or a kind added later)
  // makes no difference here: they are all marked.
  const differences = row.differences.map(difference =>
    readDifference(difference, verses),
  );
  return verses.map((verse, side) => {
    const marks = differences
      .flatMap(positions => positions[side])
      .sort((a, b) => a - b);
    const inPart = (mark: number) =>
      verse.ranges.some(({from, to}) => mark >= from && mark <= to);
    if (!marks.every(inPart)) throw invalid();
    return {...verse, marks};
  });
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
