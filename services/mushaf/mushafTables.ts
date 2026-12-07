// @ai-generated
// RFC-023 step 3: the verse index and the page lines are the same for every
// rewayah, so a script generates them (scripts/rewayah/gen-mushaf-tables.mjs).
// They load with the Mushaf data (after the splash, RFC-023 step 1), not with
// the bundle.
import type {DKLine} from './DigitalKhattDataService';
import {
  MADANI_1421_LINE_MOVES,
  type MushafLineLayout,
} from './mushafLineLayout';
import {
  buildVerseIndex,
  type VerseIndex,
  type VerseRangeRow,
} from './wordStore';

// The line codes of PAGE_LINES (scripts/rewayah/gen-mushaf-tables.mjs).
const SURAH_NAME = '#';
const BASMALA = '*';
const UPPER_A = 65; // 'A': an ayah line of 1 word
const LOWER_A = 97; // 'a': the same, centred

type GeneratedTables = typeof import('./mushafTables.generated');
// The 1441H print's page lines, in the same code
// (scripts/rewayah/gen-mushaf-tables-1441.mjs). Loaded only for Madani 1441.
type GeneratedTables1441 = typeof import('./mushafTables1441.generated');
// IndoPak's own 610 pages, in the same code
// (scripts/rewayah/gen-mushaf-tables-indopak.mjs).
type GeneratedTablesIndoPak = typeof import('./mushafTablesIndoPak.generated');

let verseIndex: VerseIndex | null = null;

function generated(): GeneratedTables {
  return require('./mushafTables.generated') as GeneratedTables;
}

let codes1421r: readonly string[] | null = null;

/** PAGE_LINES with MADANI_1421_LINE_MOVES applied. */
function madani1421Codes(): readonly string[] {
  if (codes1421r) return codes1421r;
  const codes = [...generated().PAGE_LINES];
  for (const {page, line} of MADANI_1421_LINE_MOVES) {
    const chars = codes[page - 1].split('');
    // Both lines are uncentred ayah lines of more than one word ('B'..'Z').
    chars[line - 1] = String.fromCharCode(chars[line - 1].charCodeAt(0) - 1);
    chars[line] = String.fromCharCode(chars[line].charCodeAt(0) + 1);
    codes[page - 1] = chars.join('');
  }
  codes1421r = codes;
  return codes;
}

const PAGE_LINE_CODES: Readonly<
  Record<MushafLineLayout, () => readonly string[]>
> = {
  '1421': () => generated().PAGE_LINES,
  '1421r': madani1421Codes,
  '1441': () =>
    (require('./mushafTables1441.generated') as GeneratedTables1441)
      .PAGE_LINES_1441,
  // IndoPak's own pages (renderer dk_indopak with Hafs): loaded only for them.
  indopak: () =>
    (require('./mushafTablesIndoPak.generated') as GeneratedTablesIndoPak)
      .PAGE_LINES_INDOPAK,
};

/** The page line codes of a line layout (mushafLineLayout.ts). */
function pageLineCodes(layout: MushafLineLayout): readonly string[] {
  return PAGE_LINE_CODES[layout]();
}

/** The verse index, built on first use. All 8 words DBs share it. */
export function loadVerseIndex(): VerseIndex {
  if (verseIndex) return verseIndex;
  const {SURAH_VERSE_COUNTS, VERSE_WORD_COUNTS} = generated();
  const rows: VerseRangeRow[] = [];
  let next = 0;
  let first = 1;
  SURAH_VERSE_COUNTS.forEach((verses, surahIndex) => {
    for (let ayah = 1; ayah <= verses; ayah++) {
      const last = first + VERSE_WORD_COUNTS[next] - 1;
      rows.push({surah: surahIndex + 1, ayah, first, last});
      first = last + 1;
      next += 1;
    }
  });
  verseIndex = buildVerseIndex(rows);
  return verseIndex;
}

/**
 * Every page line, by page and line, as the layout database has them. The
 * order gives the rest: the line numbers, the word ids of the ayah lines (one
 * after the other from 1) and the surah of each surah name line. `layout`:
 * whose lines (mushafLineLayout.ts); every layout shares the verse index.
 */
export function loadPageLineRows(layout: MushafLineLayout = '1421'): DKLine[] {
  const rows: DKLine[] = [];
  let lastWord = 0;
  let surah = 0;
  pageLineCodes(layout).forEach((codes, pageIndex) => {
    for (let i = 0; i < codes.length; i++) {
      const line = {page_number: pageIndex + 1, line_number: i + 1};
      // 0 where a line type has no such value ('' in the layout database).
      if (codes[i] === SURAH_NAME) {
        surah += 1;
        rows.push({
          ...line,
          line_type: 'surah_name',
          is_centered: 1,
          first_word_id: 0,
          last_word_id: 0,
          surah_number: surah,
        });
      } else if (codes[i] === BASMALA) {
        rows.push({
          ...line,
          line_type: 'basmallah',
          is_centered: 1,
          first_word_id: 0,
          last_word_id: 0,
          surah_number: 0,
        });
      } else {
        const code = codes.charCodeAt(i);
        const centred = code >= LOWER_A;
        const words = code - (centred ? LOWER_A : UPPER_A) + 1;
        rows.push({
          ...line,
          line_type: 'ayah',
          is_centered: centred ? 1 : 0,
          first_word_id: lastWord + 1,
          last_word_id: lastWord + words,
          surah_number: 0,
        });
        lastWord += words;
      }
    }
  });
  return rows;
}
