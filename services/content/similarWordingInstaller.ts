// @ai-generated
import i18n from '@/i18n';
import {keyFor} from './contentKeys';
import {slots} from './contentTables';
import type {WordRange} from './mutashabihatSnapshot';
import {parseVerseKey} from './qfSnapshot';
import {
  parseSimilarWording,
  type VerseDifference,
} from './similarWordingSnapshot';
import {createTableInstaller} from './tableInstaller';

/** The one source today; every device installs it by itself. */
export const SIMILAR_WORDING_KEY = keyFor('similar_wording', '1');

const similarWording = createTableInstaller({
  kind: 'similar_wording',
  file: 'similar-wording.db',
  // Two rows a pair, one for each verse.
  schema: [
    `CREATE TABLE IF NOT EXISTS similar_wording (
      resource_key TEXT NOT NULL, pair_id INTEGER NOT NULL,
      surah INTEGER NOT NULL, ayah INTEGER NOT NULL,
      ranges TEXT NOT NULL, differences TEXT NOT NULL, source TEXT NOT NULL,
      PRIMARY KEY (resource_key, pair_id, surah, ayah))`,
    `CREATE INDEX IF NOT EXISTS similar_wording_verse
      ON similar_wording (surah, ayah)`,
  ],
  tables: ['similar_wording'],
  name: () => i18n.t('sheets:sharedPhrases.similarWording'),
  parse: parseSimilarWording,
  rows: (pairs, key, source) => [
    [
      'similar_wording (resource_key, pair_id, surah, ayah, ranges, differences, source)',
      pairs.flatMap(({id, verses}) =>
        verses.map(({surah, ayah, ranges, differences}) => [
          key,
          id,
          surah,
          ayah,
          JSON.stringify(ranges),
          JSON.stringify(differences),
          source,
        ]),
      ),
    ],
  ],
});
export const similarWordingInstaller = similarWording.installer;
export const onSimilarWordingChange = similarWording.onChange;

/** A verse with almost the same wording as the verse that was asked for. */
export interface SimilarVerse {
  key: string;
  verseKey: string;
  /** The part of it that is alike. */
  ranges: WordRange[];
  /** Its words that differ. */
  differences: VerseDifference[];
  /** The same differences, in the verse that was asked for. */
  askedDifferences: VerseDifference[];
}

export interface SimilarWording {
  pairs: SimilarVerse[];
  /** Who the pairs are from, to credit under them. */
  sources: string[];
}

interface PairRow {
  resource_key: string;
  pair_id: number;
  surah: number;
  ayah: number;
  ranges: string;
  differences: string;
  asked: string;
  source: string;
}

/** Whether the verse (a Hafs key) is in an installed pair. */
export async function hasSimilarWording(verseKey: string): Promise<boolean> {
  const verse = parseVerseKey(verseKey);
  if (!verse) return false;
  const keys = await similarWording.keys();
  if (!keys.length) return false;
  const row = await (
    await similarWording.database()
  ).getFirstAsync(
    `SELECT 1 FROM similar_wording
     WHERE surah = ? AND ayah = ? AND resource_key IN (${slots(keys)}) LIMIT 1`,
    [verse.surah, verse.ayah, ...keys],
  );
  return row !== null;
}

/**
 * The verses with almost the same wording as a verse (a Hafs key), in the
 * order of the mushaf.
 */
export async function getSimilarWording(
  verseKey: string,
): Promise<SimilarWording> {
  const verse = parseVerseKey(verseKey);
  const keys = verse ? await similarWording.keys() : [];
  if (!verse || !keys.length) return {pairs: [], sources: []};
  // CROSS JOIN makes SQLite look up the verse first, and not go through all
  // the pairs.
  const rows = await (
    await similarWording.database()
  ).getAllAsync<PairRow>(
    `SELECT other.*, asked.differences AS asked
     FROM similar_wording asked CROSS JOIN similar_wording other
       ON other.resource_key = asked.resource_key
       AND other.pair_id = asked.pair_id
       AND (other.surah != asked.surah OR other.ayah != asked.ayah)
     WHERE asked.surah = ? AND asked.ayah = ?
       AND asked.resource_key IN (${slots(keys)})
     ORDER BY other.surah, other.ayah, other.resource_key, other.pair_id`,
    [verse.surah, verse.ayah, ...keys],
  );
  return {
    pairs: rows.map(row => ({
      key: `${row.resource_key}:${row.pair_id}`,
      verseKey: `${row.surah}:${row.ayah}`,
      ranges: JSON.parse(row.ranges) as WordRange[],
      differences: JSON.parse(row.differences) as VerseDifference[],
      askedDifferences: JSON.parse(row.asked) as VerseDifference[],
    })),
    sources: [...new Set(rows.map(row => row.source))],
  };
}
