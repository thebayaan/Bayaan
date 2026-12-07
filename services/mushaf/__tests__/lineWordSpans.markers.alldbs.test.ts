// @ai-generated
/**
 * The verse-end marker that ends a slot (lineWordSpans.ts: wholeWordLength,
 * which every overlay's whole-word tint follows), on every bundled words DB.
 * Its pattern was widened for DigitalKhatt's IndoPak text, which ends a
 * marker with pause marks after its number, writes the Fatiha's basmala
 * with a marker and no number, and numbers the Fatiha's verse 6 with a sign
 * joined to its last word (slot 1:7:4):
 *  - on each of the 8 rewayah words DBs it finds, slot by slot, what the
 *    pattern before it found;
 *  - on the IndoPak words it finds the 6,236 verse-end slots of Hafs, each a
 *    marker alone, and the number at the end of slot 1:7:4, and nothing in
 *    any other slot.
 *
 * Runs wherever node:sqlite is (Node >= 22.13), on the bundled DBs, or on
 * those of BAYAAN_OVERLAY_DB_DIR as the other *.alldbs suites read them.
 */
import {bundledDkFile, hasNodeSqlite} from '../__fixtures__/bundledDkSqlite';
import {wholeWordLength} from '../lineWordSpans';

/** The pattern before the IndoPak text. */
const OLD_TRAILING_VERSE_MARKER = /(?:^| )۝[٠-٩۰-۹]+$/;

/** The base of every rewayah words DB (Hafs first). */
const WORDS_DBS = [
  'dk_words',
  'dk_words_shouba',
  'dk_words_bazzi',
  'dk_words_qumbul',
  'dk_words_warsh',
  'dk_words_qaloon',
  'dk_words_doori',
  'dk_words_soosi',
];

interface Slot {
  id: number;
  location: string;
  text: string;
}

function slotsOf(base: string): Slot[] {
  const {DatabaseSync} = require('node:sqlite');
  const db = new DatabaseSync(bundledDkFile(base), {readOnly: true});
  try {
    return db
      .prepare('SELECT id, location, text FROM words ORDER BY id')
      .all()
      .map((row: Slot) => ({
        id: Number(row.id),
        location: String(row.location),
        text: String(row.text ?? ''),
      }));
  } finally {
    db.close();
  }
}

const oldWholeWordLength = (text: string): number =>
  OLD_TRAILING_VERSE_MARKER.exec(text)?.index ?? text.length;

const markerOnly = (slots: Slot[]): number[] =>
  slots
    .filter(slot => slot.text !== '' && wholeWordLength(slot.text) === 0)
    .map(slot => slot.id);

(hasNodeSqlite() ? describe : describe.skip)(
  'the verse-end marker of a slot, on every words DB',
  () => {
    it.each(WORDS_DBS)(
      '%s: is found where the pattern before the IndoPak text found it',
      base => {
        const slots = slotsOf(base);
        expect(slots.length).toBe(83668);
        const differing = slots
          .filter(
            slot =>
              wholeWordLength(slot.text) !== oldWholeWordLength(slot.text),
          )
          .map(slot => slot.location);
        expect(differing).toEqual([]);
        // It is found at all: about one marker a verse.
        const found = slots.filter(
          slot => wholeWordLength(slot.text) < slot.text.length,
        );
        expect(found.length).toBeGreaterThan(6000);
      },
    );

    it('dk_words_indopak: is each of the 6,236 verse-end slots of Hafs, whole, and the end of 1:7:4', () => {
      const hafs = slotsOf('dk_words');
      const indopak = slotsOf('dk_words_indopak');
      expect(indopak.map(slot => slot.location)).toEqual(
        hafs.map(slot => slot.location),
      );

      const hafsMarkers = markerOnly(hafs);
      expect(hafsMarkers).toHaveLength(6236);
      expect(markerOnly(indopak)).toEqual(hafsMarkers);
      // One word of the IndoPak text ends in a verse number: the Fatiha's
      // verse 6, which ends inside Hafs 1:7, numbered with a
      // disputed-end-of-ayah sign (U+08E2) joined to its last word. The
      // number is not part of the word; the sign without a number (117
      // other slots) is, like a pause mark.
      const endsInNumber = indopak.filter(slot => {
        const length = wholeWordLength(slot.text);
        return length !== 0 && length !== slot.text.length;
      });
      expect(endsInNumber.map(slot => slot.location)).toEqual(['1:7:4']);
      const [fatiha6] = endsInNumber;
      expect(fatiha6.text).toBe('عَلَيْهِمْ٦࣢ۙ');
      expect(fatiha6.text.slice(0, wholeWordLength(fatiha6.text))).toBe(
        'عَلَيْهِمْ',
      );
      const unnumbered = indopak.filter(
        slot => slot.text.includes('\u08E2') && slot.location !== '1:7:4',
      );
      expect(unnumbered).toHaveLength(117);
      expect(
        unnumbered
          .filter(slot => wholeWordLength(slot.text) !== slot.text.length)
          .map(slot => slot.location),
      ).toEqual([]);

      // What the pattern before it missed: a marker with pause marks after
      // its number, and the basmala's marker, which has none.
      const missed = indopak.filter(
        slot =>
          wholeWordLength(slot.text) === 0 &&
          oldWholeWordLength(slot.text) !== 0,
      );
      expect(missed.length).toBeGreaterThan(0);
      const byLocation = new Map(indopak.map(slot => [slot.location, slot]));
      expect(byLocation.get('1:1:5')?.text).toBe('۝');
      expect(byLocation.get('1:2:5')?.text).toBe('۝١ۙ');
      expect(missed.map(slot => slot.location)).toEqual(
        expect.arrayContaining(['1:1:5', '1:2:5']),
      );
    });
  },
);
