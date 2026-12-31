// @ai-generated
/**
 * The phrases of contracts/content/v1/envelope-mutashabihat.json (real
 * records) against the words DBs of the mushaf: in Hafs every listed verse has
 * the same words at its places, but for the vowels and an "and" or "so"
 * before the first; in every other rewayah the places are found too. And the
 * pairs of envelope-similar-wording.json: what is not marked is the same in
 * both verses. Runs when BAYAAN_OVERLAY_DB_DIR is set, like the other *.alldbs suites:
 *
 *   BAYAAN_OVERLAY_DB_DIR=bundled npx jest sharedPhraseText.alldbs --watchAll=false
 */
import * as fs from 'fs';
import * as path from 'path';
import {normalizeForMatch} from '@/services/wbw/wordAlignment';
import {
  differingWords,
  highlightedVerse,
  phraseWords,
} from '../sharedPhraseText';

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
const records = (name: string): unknown[] =>
  JSON.parse(
    fs.readFileSync(
      path.join(REPO, `contracts/content/v1/envelope-${name}.json`),
      'utf8',
    ),
  ).snapshot.records;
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
  const phrases = records('mutashabihat') as Phrase[];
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

interface Pair extends Phrase {
  differences: {
    kind: string;
    words: {verse_key: string; positions: number[]}[];
  }[];
}

run('the words that differ in the words of the mushaf', () => {
  const pairs = records('similar-wording') as Pair[];
  const sides = pairs.map(({members, differences}) =>
    members.map(({verse_key: verseKey, phrase_ranges: [range]}, side) => ({
      verseKey,
      range: {from: range.word_from, to: range.word_to},
      marks: differences.flatMap(({words}) => words[side].positions),
    })),
  );
  type Side = (typeof sides)[number][number];

  // The hamza of one word has several spellings: أَءِذَا and أَئِذَا.
  const bareLetters = (text: string) =>
    normalizeForMatch(text).replace(/[ءي]/g, '').replace(/\s+/g, ' ').trim();

  function read(words: Words, {verseKey, range, marks}: Side) {
    const verse = words.get(verseKey) ?? [];
    const {
      text,
      highlights,
      marked = [],
    } = highlightedVerse(verse, verseKey, [range], marks);
    return {text, highlights, marked};
  }

  it('leaves the same words unmarked in both verses', () => {
    const hafs = wordsOf('digital-khatt-v2.db');
    for (const pair of sides) {
      const same = pair.map(side => {
        const {text, highlights, marked} = read(hafs, side);
        expect(marked).toHaveLength(side.marks.length);
        const [{start, end}] = highlights;
        // The similar part without the marked words, whatever their order.
        const chars = [...text.slice(start, end + 1)].map((char, index) =>
          marked.some(m => start + index >= m.start && start + index <= m.end)
            ? ' '
            : char,
        );
        return bareLetters(chars.join(''));
      });
      expect(same[1]).toBe(same[0]);
    }
  });

  it('finds every marked word inside the tint in the other rewayat', () => {
    const files = fs
      .readdirSync(DK_DIR)
      .filter(file => /^dk_words_.*\.db$/.test(file));
    for (const file of files) {
      const words = wordsOf(file);
      const wrong = sides.flat().filter(side => {
        const {highlights, marked} = read(words, side);
        return (
          highlights.length !== 1 ||
          marked.length !== side.marks.length ||
          marked.some(
            ({start, end}) =>
              start < highlights[0].start || end > highlights[0].end,
          )
        );
      });
      expect([file, wrong]).toEqual([file, []]);
    }
  });

  it('marks no word that the rewayah reads alike in both verses', () => {
    // تُرْجَعُونَ in 2:28; 3:83 has يُرْجَعُونَ in Hafs, and the same in Warsh.
    const pair = pairs.find(({members}) => members[1].verse_key === '3:83');
    if (!pair) throw new Error('no pair for 3:83');
    const [asked, other] = [0, 1].map(side => ({
      verseKey: pair.members[side].verse_key,
      differences: pair.differences.map(({kind, words}) => ({
        kind,
        positions: words[side].positions,
      })),
    }));
    const marks = (file: string) => {
      const words = wordsOf(file);
      return differingWords(
        {
          ...other,
          key: 'x',
          ranges: [],
          askedDifferences: asked.differences,
        },
        words.get(other.verseKey) ?? [],
        asked.verseKey,
        words.get(asked.verseKey) ?? [],
      );
    };
    const hafs = marks('digital-khatt-v2.db');
    expect(hafs).toEqual(other.differences.flatMap(one => one.positions));
    const word = pair.differences.find(({kind}) => kind === 'form_or_vowel');
    expect(marks('dk_words_warsh.db')).toEqual(
      hafs.filter(mark => !word?.words[1].positions.includes(mark)),
    );
  });
});
