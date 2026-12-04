// @ai-generated
/**
 * Page numbers in the two page editions (mushafLineLayout.ts): 'madani'
 * numbers the 604 pages of the 1421H and 1441H lines, 'indopak' IndoPak's own
 * 610. A verse, a surah or a juz can start on another page number in each, so
 * a page number means something only with its edition, and convertPage finds
 * a page of one edition in the other.
 *
 * Pure: it reads the generated tables (mushafTables.ts) and imports no React,
 * no data service and no settings store, so widgets, link handling,
 * migrations and tests can call it without a words DB. What the app serves
 * now is read through hooks/useServedPageEdition.ts. An edition's layout is
 * built on the first call that needs it and then kept; the page counts, the
 * Madani juz (utils/quranPages.ts) and a conversion within one edition build
 * none.
 *
 * These layouts are this module's own. DigitalKhattDataService keeps one of
 * the line layout it serves too, so an IndoPak reader holds IndoPak's layout
 * twice, and its first conversion between the editions builds the Madani
 * one here as well. They are not shared through a module memo on purpose:
 * the data service's tests mock the tables with rows that change between the
 * services they build, and a shared memo would hand a later service the
 * layout of earlier rows.
 */
import {buildMushafLayout, type MushafLayout} from './mushafLayout';
import {
  PAGE_COUNT,
  type MushafLineLayout,
  type PageEdition,
} from './mushafLineLayout';
import {loadVerseIndex} from './mushafTables';
import {verseIndexOfWord} from './wordStore';
import {getJuzForPage, JUZ_START_PAGES} from '@/utils/quranPages';

// The lines each edition's pages are built from. Madani's are the 1421H
// lines: the 1441H lines give every verse and every surah the same page
// (mushafTables1441.test.ts), so either would do.
const LAYOUT_OF: Readonly<Record<PageEdition, MushafLineLayout>> = {
  madani: '1421',
  indopak: 'indopak',
};

/** The first verse of each juz, 1 to 30: the usual division, as
 *  data/quran-translation.json numbers it, which the Madani pages follow
 *  (checked in pageEditions.test.ts). */
export const JUZ_START_VERSES: readonly string[] = [
  '1:1',
  '2:142',
  '2:253',
  '3:93',
  '4:24',
  '4:148',
  '5:82',
  '6:111',
  '7:88',
  '8:41',
  '9:93',
  '11:6',
  '12:53',
  '15:1',
  '17:1',
  '18:75',
  '21:1',
  '23:1',
  '25:21',
  '27:56',
  '29:46',
  '33:31',
  '36:28',
  '39:32',
  '41:47',
  '46:1',
  '51:31',
  '58:1',
  '67:1',
  '78:1',
];

/** The first verse of each juz (para) of IndoPak's own pages, 1 to 30: the
 *  South Asian division, which starts juz 4, 7, 11, 14, 20, 21 and 23 on
 *  other verses than JUZ_START_VERSES. Each opens its IndoPak page, and every
 *  para but the first and the last two takes 20 pages (checked in
 *  pageEditions.test.ts). */
export const INDOPAK_JUZ_START_VERSES: readonly string[] = [
  '1:1',
  '2:142',
  '2:253',
  '3:92',
  '4:24',
  '4:148',
  '5:83',
  '6:111',
  '7:88',
  '8:41',
  '9:94',
  '11:6',
  '12:53',
  '15:2',
  '17:1',
  '18:75',
  '21:1',
  '23:1',
  '25:21',
  '27:60',
  '29:45',
  '33:31',
  '36:22',
  '39:32',
  '41:47',
  '46:1',
  '51:31',
  '58:1',
  '67:1',
  '78:1',
];

// The verses each edition's juz start on.
const JUZ_START_VERSES_OF: Readonly<Record<PageEdition, readonly string[]>> = {
  madani: JUZ_START_VERSES,
  indopak: INDOPAK_JUZ_START_VERSES,
};

/** An edition's layout, and the first and last ayah word of each of its
 *  pages, by page number (0: none). */
interface Built {
  layout: MushafLayout;
  firstWord: number[];
  lastWord: number[];
}

// Built on first use and never cleared: the tables are build-time data.
const built = new Map<PageEdition, Built>();
// The juz start pages of an edition with no table of them (IndoPak), on
// first use.
const juzStarts = new Map<PageEdition, ReadonlyArray<number | undefined>>();

/** How many pages the edition numbers. */
export function pageCount(edition: PageEdition): number {
  return PAGE_COUNT[edition];
}

/** Whether `page` is a page of the edition: a whole number from 1 to its
 *  page count. */
export function isPage(page: number, edition: PageEdition): boolean {
  return Number.isInteger(page) && page >= 1 && page <= pageCount(edition);
}

function build(edition: PageEdition): Built {
  const known = built.get(edition);
  if (known) return known;
  const layout = buildMushafLayout(LAYOUT_OF[edition]);
  const firstWord = new Array<number>(pageCount(edition) + 1).fill(0);
  const lastWord = new Array<number>(pageCount(edition) + 1).fill(0);
  for (const [page, lines] of layout.pageLines) {
    for (const line of lines) {
      if (line.line_type !== 'ayah') continue;
      if (!firstWord[page]) firstWord[page] = line.first_word_id;
      lastWord[page] = line.last_word_id;
    }
  }
  const entry = {layout, firstWord, lastWord};
  built.set(edition, entry);
  return entry;
}

/** The key ("2:255") of the verse that holds the word. */
function verseOfWord(wordId: number): string | undefined {
  const index = loadVerseIndex();
  const verse = verseIndexOfWord(index, wordId);
  return verse < 0 ? undefined : index.keys[verse];
}

/** The page the verse ("2:255") is on, or undefined for a key that names no
 *  verse. */
export function pageOfVerse(
  verseKey: string,
  edition: PageEdition,
): number | undefined {
  return build(edition).layout.verseToPage.get(verseKey);
}

/** The key of the first verse on the page: the verse of its first ayah
 *  word. */
export function firstVerseOfPage(
  page: number,
  edition: PageEdition,
): string | undefined {
  if (!isPage(page, edition)) return undefined;
  const word = build(edition).firstWord[page];
  return word ? verseOfWord(word) : undefined;
}

/** The page the surah starts on: the page of its first verse. */
export function surahStartPage(
  surah: number,
  edition: PageEdition,
): number | undefined {
  return build(edition).layout.surahStartPages[surah];
}

/** The surah the reader's header names on the page: the last surah to start
 *  on or before it. */
export function headerSurahOfPage(
  page: number,
  edition: PageEdition,
): number | undefined {
  if (!isPage(page, edition)) return undefined;
  return build(edition).layout.pageToSurah[page];
}

/** The pages the edition's juz start verses are on, for an edition with no
 *  table of them. */
function juzStartPages(
  edition: PageEdition,
): ReadonlyArray<number | undefined> {
  const known = juzStarts.get(edition);
  if (known) return known;
  const starts = JUZ_START_VERSES_OF[edition].map(verse =>
    pageOfVerse(verse, edition),
  );
  juzStarts.set(edition, starts);
  return starts;
}

/** The juz the page is in: the last juz to start on or before it, at least
 *  1. Madani reads its table (utils/quranPages.ts), as before. */
export function juzOfPage(page: number, edition: PageEdition): number {
  if (edition === 'madani') return getJuzForPage(page);
  let juz = 1;
  juzStartPages(edition).forEach((start, i) => {
    if (start !== undefined && page >= start) juz = i + 1;
  });
  return juz;
}

/** The page the juz (1 to 30) starts on. Madani reads its table
 *  (utils/quranPages.ts), which the start verses give too. */
export function juzStartPage(
  juz: number,
  edition: PageEdition,
): number | undefined {
  if (!Number.isInteger(juz) || juz < 1 || juz > JUZ_START_VERSES.length) {
    return undefined;
  }
  return edition === 'madani'
    ? JUZ_START_PAGES[juz - 1]
    : juzStartPages(edition)[juz - 1];
}

/** The page with the most words; ties go to the lower page. 0 when no page
 *  has any. */
export function mostWordsPage(counts: ReadonlyMap<number, number>): number {
  let best = 0;
  let most = 0;
  for (const [page, words] of counts) {
    if (words > most || (words === most && page < best)) {
      best = page;
      most = words;
    }
  }
  return best;
}

/**
 * The page of `to` for `page` of `from`, and the verse to keep as its
 * anchor, so that converting back gives `page` again. In this order:
 *  1. Within one edition, the page and the anchor as given; nothing is built.
 *  2. An anchor (a verse key) that names a verse wins: the page of `to` it is
 *     on, even when `page` is not a page of `from`.
 *  3. A page that is not a page of `from` is moved into `to`'s pages (1 when
 *     it is not a finite number), with no anchor.
 *  4. Otherwise the page of `to` that holds most of the page's words (ties to
 *     the lower page), anchored on the first verse of the page whose first
 *     word is on it.
 */
export function convertPage(
  page: number,
  from: PageEdition,
  to: PageEdition,
  anchor?: string | null,
): {page: number; anchor: string | null} {
  if (from === to) return {page, anchor: anchor ?? null};
  if (anchor) {
    const anchored = pageOfVerse(anchor, to);
    if (anchored !== undefined) return {page: anchored, anchor};
  }
  if (!isPage(page, from)) {
    return {
      page: Number.isFinite(page)
        ? Math.min(Math.max(Math.trunc(page), 1), pageCount(to))
        : 1,
      anchor: null,
    };
  }
  const source = build(from);
  const target = build(to);
  const first = source.firstWord[page];
  const last = source.lastWord[page];
  // How many of the page's words each page of `to` it overlaps holds.
  const counts = new Map<number, number>();
  for (
    let p = pageOfWord(first, to);
    p >= 1 && p <= pageCount(to) && target.firstWord[p] <= last;
    p++
  ) {
    const start = Math.max(first, target.firstWord[p]);
    const end = Math.min(last, target.lastWord[p]);
    counts.set(p, end - start + 1);
  }
  const best = mostWordsPage(counts);
  // Every page of either edition starts on a verse's first word, so the later
  // of the two pages' first words starts the first verse of the page on it.
  return {
    page: best,
    anchor: verseOfWord(Math.max(first, target.firstWord[best])) ?? null,
  };
}

/** The page of the edition that holds the word: its verse's page, as no
 *  verse is on two pages in either edition. 0 for none. */
function pageOfWord(wordId: number, edition: PageEdition): number {
  const verse = verseOfWord(wordId);
  return verse === undefined ? 0 : (pageOfVerse(verse, edition) ?? 0);
}
