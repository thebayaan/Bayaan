// @ai-generated
/**
 * The phrases of contracts/content/v1/envelope-mutashabihat.json (real
 * records) against the words DBs of the mushaf: in Hafs every listed verse has
 * the same words at its places, but for the vowels and an "and" or "so"
 * before the first; in every other rewayah the places are found too. Runs when
 * BAYAAN_OVERLAY_DB_DIR is set, like the other *.alldbs suites:
 *
 *   BAYAAN_OVERLAY_DB_DIR=bundled npx jest sharedPhraseText.alldbs --watchAll=false
 */
import * as fs from 'fs';
import * as path from 'path';
import {normalizeForMatch} from '@/services/wbw/wordAlignment';
import {highlightedVerse, phraseWords} from '../sharedPhraseText';

interface SqliteDb {
  prepare(sql: string): {all(): Record<string, unknown>[]};
  close(): void;
}
let sqlite: {
  DatabaseSync: new (file: string, opts?: object) => SqliteDb;
} | null = null;
try {
  sqlite = require('node:sqlite');
} catch {
  sqlite = null;
}

const REPO = path.resolve(__dirname, '../../../..');
const DK_DIR = path.join(REPO, 'data/mushaf/digitalkhatt');
const ENVELOPE = path.join(
  REPO,
  'contracts/content/v1/envelope-mutashabihat.json',
);
const run =
  process.env.BAYAAN_OVERLAY_DB_DIR && sqlite ? describe : describe.skip;

interface Phrase {
  id: number;
  members: {
    verse_key: string;
    phrase_ranges: {word_from: number; word_to: number}[];
  }[];
}

type Words = Map<string, {text: string; wordPositionInVerse: number}[]>;

function wordsOf(file: string): Words {
  if (!sqlite) throw new Error('node:sqlite is missing');
  const db = new sqlite.DatabaseSync(path.join(DK_DIR, file), {readOnly: true});
  const words: Words = new Map();
  for (const row of db
    .prepare('SELECT surah, ayah, word, text FROM words ORDER BY id')
    .all()) {
    const key = `${row.surah}:${row.ayah}`;
    const verse = words.get(key) ?? [];
    verse.push({
      text: String(row.text ?? ''),
      wordPositionInVerse: Number(row.word),
    });
    words.set(key, verse);
  }
  db.close();
  return words;
}

run('the phrases in the words of the mushaf', () => {
  const phrases = (
    JSON.parse(fs.readFileSync(ENVELOPE, 'utf8')) as {
      snapshot: {records: Phrase[]};
    }
  ).snapshot.records;
  const places = phrases.flatMap(({id, members}) =>
    members.flatMap(({verse_key: verseKey, phrase_ranges}) =>
      phrase_ranges.map(({word_from: from, word_to: to}) => ({
        id,
        verseKey,
        range: {from, to},
      })),
    ),
  );

  it('reads the same words in every verse of a phrase', () => {
    const hafs = wordsOf('digital-khatt-v2.db');
    const found = new Map<number, string[]>();
    for (const {id, verseKey, range} of places) {
      const words = hafs.get(verseKey) ?? [];
      const phrase = phraseWords(words, verseKey, range);
      const {text, highlights} = highlightedVerse(words, verseKey, [range]);
      expect(
        highlights.map(({start, end}) => text.slice(start, end + 1)),
      ).toEqual([phrase]);
      found.set(id, [...(found.get(id) ?? []), normalizeForMatch(phrase)]);
    }
    for (const texts of found.values()) {
      const bare = texts.reduce((a, b) => (b.length < a.length ? b : a));
      expect(bare).not.toBe('');
      // "and" and "so" are one letter, written with the first word.
      for (const text of texts)
        expect([bare, `و${bare}`, `ف${bare}`]).toContain(text);
    }
  });

  it('finds every place in the words of the other rewayat', () => {
    const files = fs
      .readdirSync(DK_DIR)
      .filter(file => /^dk_words_.*\.db$/.test(file));
    expect(files.length).toBeGreaterThan(6);
    for (const file of files) {
      const words = wordsOf(file);
      const missing = places.filter(
        ({verseKey, range}) =>
          highlightedVerse(words.get(verseKey) ?? [], verseKey, [range])
            .highlights.length !== 1,
      );
      expect([file, missing]).toEqual([file, []]);
    }
  });
});
