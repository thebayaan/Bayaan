// @ai-generated
import i18n from '@/i18n';
import {keyFor} from './contentKeys';
import {slots} from './contentTables';
import {parseMutashabihat, type WordRange} from './mutashabihatSnapshot';
import {parseVerseKey} from './qfSnapshot';
import {createTableInstaller} from './tableInstaller';

/** The one source today; every device installs it by itself. */
export const MUTASHABIHAT_KEY = keyFor('mutashabihat', '1');

const mutashabihat = createTableInstaller({
  kind: 'mutashabihat',
  file: 'mutashabihat.db',
  schema: [
    `CREATE TABLE IF NOT EXISTS shared_phrases (
      resource_key TEXT NOT NULL, id INTEGER NOT NULL,
      verse_count INTEGER NOT NULL, source TEXT NOT NULL,
      PRIMARY KEY (resource_key, id))`,
    `CREATE TABLE IF NOT EXISTS shared_phrase_verses (
      resource_key TEXT NOT NULL, phrase_id INTEGER NOT NULL,
      surah INTEGER NOT NULL, ayah INTEGER NOT NULL,
      ranges TEXT NOT NULL,
      PRIMARY KEY (resource_key, phrase_id, surah, ayah))`,
    `CREATE INDEX IF NOT EXISTS shared_phrase_verses_verse
      ON shared_phrase_verses (surah, ayah)`,
  ],
  tables: ['shared_phrases', 'shared_phrase_verses'],
  name: () => i18n.t('sheets:verseActions.sharedPhrases'),
  parse: parseMutashabihat,
  rows: (phrases, key, source) => [
    [
      'shared_phrases (resource_key, id, verse_count, source)',
      phrases.map(({id, verses}) => [key, id, verses.length, source]),
    ],
    [
      'shared_phrase_verses (resource_key, phrase_id, surah, ayah, ranges)',
      phrases.flatMap(({id, verses}) =>
        verses.map(({surah, ayah, ranges}) => [
          key,
          id,
          surah,
          ayah,
          JSON.stringify(ranges),
        ]),
      ),
    ],
  ],
});
export const mutashabihatInstaller = mutashabihat.installer;
export const onMutashabihatChange = mutashabihat.onChange;

/** A phrase of the verse that was asked for. */
export interface VersePhrase {
  key: string;
  /** Where the phrase is in that verse. */
  ranges: WordRange[];
  /** How many verses have the phrase, that verse included. */
  verseCount: number;
  /** The other verses that have it, in the order of the mushaf. */
  verses: {verseKey: string; ranges: WordRange[]}[];
}

export interface SharedPhrases {
  phrases: VersePhrase[];
  /** Who the phrases are from, to credit under them. */
  sources: string[];
}

interface PhraseVerseRow {
  resource_key: string;
  phrase_id: number;
  verse_count: number;
  source: string;
  surah: number;
  ayah: number;
  ranges: string;
}

/** Whether the verse (a Hafs key) has an installed phrase to show. */
export async function hasSharedPhrases(verseKey: string): Promise<boolean> {
  const verse = parseVerseKey(verseKey);
  if (!verse) return false;
  const keys = await mutashabihat.keys();
  if (!keys.length) return false;
  const row = await (
    await mutashabihat.database()
  ).getFirstAsync(
    `SELECT 1 FROM shared_phrase_verses
     WHERE surah = ? AND ayah = ? AND resource_key IN (${slots(keys)}) LIMIT 1`,
    [verse.surah, verse.ayah, ...keys],
  );
  return row !== null;
}

/**
 * The phrases of a verse (a Hafs key) that other verses have word for word,
 * the rarest first, each with those verses.
 */
export async function getSharedPhrases(
  verseKey: string,
): Promise<SharedPhrases> {
  const verse = parseVerseKey(verseKey);
  const keys = verse ? await mutashabihat.keys() : [];
  if (!verse || !keys.length) return {phrases: [], sources: []};
  // One statement: an update between two would mix the old copy and the new.
  const rows = await (
    await mutashabihat.database()
  ).getAllAsync<PhraseVerseRow>(
    `SELECT resource_key, phrase_id, verse_count, source, surah, ayah, ranges
     FROM shared_phrases JOIN shared_phrase_verses USING (resource_key)
     WHERE phrase_id = id AND (resource_key, id) IN (
       SELECT resource_key, phrase_id FROM shared_phrase_verses
       WHERE surah = ? AND ayah = ? AND resource_key IN (${slots(keys)}))
     ORDER BY verse_count, resource_key, id, surah, ayah`,
    [verse.surah, verse.ayah, ...keys],
  );
  const phrases = new Map<string, VersePhrase>();
  for (const row of rows) {
    const key = `${row.resource_key}:${row.phrase_id}`;
    const phrase = phrases.get(key) ?? {
      key,
      ranges: [],
      verseCount: row.verse_count,
      verses: [],
    };
    phrases.set(key, phrase);
    const ranges = JSON.parse(row.ranges) as WordRange[];
    if (row.surah === verse.surah && row.ayah === verse.ayah)
      phrase.ranges = ranges;
    else phrase.verses.push({verseKey: `${row.surah}:${row.ayah}`, ranges});
  }
  return {
    phrases: [...phrases.values()],
    sources: [...new Set(rows.map(row => row.source))],
  };
}
