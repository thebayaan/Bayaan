// @ai-generated
/**
 * The one shared Quran reference parser used by Search tab, Mushaf search,
 * VersePicker, and Collection (bookmarks & notes).
 *
 * Understands:
 *  - Verse references: "2:255", "2 : 255", "٢:٢٥٥", "2 255", "kahf 10",
 *    "baqarah 255", "البقرة 255"
 *  - Verse ranges: "2:255-257", "٢:٢٥٥ – ٢٥٧", "2:280-3:5", "mulk 1-10",
 *    "18 1-10"
 *  - Named verses: "kursi", "ayat al kursi", "ayat al-kursi", "ayatul kursi",
 *    "الكرسي", "آية الكرسي"
 *  - Pages: "page 42", "pg 42", "p 42", "p50", "صفحة 42", "ص 42"
 *  - Juz: "juz", "jz", "جزء", "juz 30", "jz 30", "j 30", "j30", "الجزء 30",
 *    "amma", "juz amma", "tabarak", "عم", "تبارك"
 *  - Plain numbers (surah / juz / page) and surah names (opt-in per surface)
 */
import {SURAHS, type Surah} from '@/data/surahData';
import {
  anchorTarget,
  verseQueryTarget,
  type ShownVerses,
  type VerseTarget,
} from '@/components/mushaf/mushafSearchVerses';
import {rankSurahs} from './catalog';
import {JUZ_START_PAGES} from './constants';
import {normalizeSearchText, toSearchKey, tokenize} from './normalize';
import type {PageEdition} from '@/services/mushaf/mushafLineLayout';
import {isPage, juzStartPage} from '@/services/mushaf/pageEditions';

export const HAFS_SHOWN: ShownVerses = {rewayah: 'hafs', units: null};

// Verses people look for by name, keyed by toSearchKey(name) -> Hafs key.
export const NAMED_VERSES: Readonly<Record<string, string>> = {
  kursi: '2:255',
  'ayat al kursi': '2:255',
  'ayatul kursi': '2:255',
  'ayat ul kursi': '2:255',
  الكرسي: '2:255',
  'ايه الكرسي': '2:255',
};

export const NAMED_JUZ: Readonly<Record<string, number>> = {
  amma: 30,
  'juz amma': 30,
  tabarak: 29,
  'juz tabarak': 29,
  عم: 30,
  'جزء عم': 30,
  تبارك: 29,
  'جزء تبارك': 29,
};

const JUZ_LIST_KEYWORDS = new Set(['juz', 'jz', 'جزء', 'الاجزاء']);

// Prefix words that mean "surah" rather than a surah name ("surah 36", "سورة 36").
const SURAH_PREFIX_WORDS = new Set([
  'surah',
  'surat',
  'sura',
  'soorah',
  'chapter',
  'سوره',
  'سورت',
]);
const SURAH_LINK_WORDS = new Set(['e', 'no', 'number', 'رقم']);

export type QuranReference =
  | {
      kind: 'verse';
      surah: number;
      ayah: number;
      target: VerseTarget;
      named?: boolean;
    }
  | {
      kind: 'range';
      startSurah: number;
      startAyah: number;
      endSurah: number;
      endAyah: number;
      startTarget: VerseTarget;
      endTarget: VerseTarget;
    }
  | {
      kind: 'page';
      page: number;
    }
  | {
      kind: 'juz';
      juz: number;
      page: number;
      byNumber?: boolean;
    }
  | {
      kind: 'juz-list';
    }
  | {
      kind: 'surah';
      surah: Surah;
      byNumber?: boolean;
    };

export interface ParseQuranReferenceOptions {
  /** Rewayah on screen and its verse units (defaults to Hafs). */
  shown?: ShownVerses;
  /** Page edition (defaults to 'madani' 604 pages; 'indopak' has 610). */
  edition?: PageEdition;
  /**
   * Custom verse resolver for callers that use their own numbering adapter
   * (such as VersePicker's RangePickerNumbering).
   */
  resolveVerse?: (surah: number, ayah: number) => VerseTarget | null;
  /**
   * Custom resolver for a Hafs anchor (named verses like "kursi"). Defaults
   * to `anchorTarget(hafsKey, shown)`.
   */
  resolveHafsAnchor?: (hafsKey: string) => VerseTarget | null;
  /**
   * Include bare surah-name matches (e.g. "mulk" -> surah 67). True for
   * Mushaf search and VersePicker; false for go-to-only surfaces like the
   * Search tab where surahs are already returned by the catalog source.
   */
  includeSurahNames?: boolean;
  /**
   * Include plain-number candidates ("18" -> surah 18, juz 18, page 18).
   * Defaults to true.
   */
  includePlainNumber?: boolean;
  /**
   * Include bare "juz" / "jz" / "جزء" -> `{kind: 'juz-list'}`.
   * Defaults to true.
   */
  includeJuzList?: boolean;
  /** Maximum surah candidates for "surahName verse" queries. Defaults to 3. */
  maxSurahCandidates?: number;
}

function isOnlySurahPrefix(text: string): boolean {
  const tokens = tokenize(toSearchKey(text));
  if (tokens.length === 0) return false;
  return tokens.every(
    (token, i) =>
      SURAH_PREFIX_WORDS.has(token) ||
      (SURAH_LINK_WORDS.has(token) &&
        i > 0 &&
        SURAH_PREFIX_WORDS.has(tokens[i - 1])),
  );
}

function compareRef(s1: number, a1: number, s2: number, a2: number): number {
  return s1 !== s2 ? s1 - s2 : a1 - a2;
}

function parseTargetPair(verseKey: string): [number, number] {
  const [s, a] = verseKey.split(':').map(Number);
  return [s, a];
}

function makeRangeRef(
  s1: number,
  a1: number,
  s2: number,
  a2: number,
  resolve: (s: number, a: number) => VerseTarget | null,
): QuranReference | null {
  const t1 = resolve(s1, a1);
  const t2 = resolve(s2, a2);
  if (!t1 || !t2) return null;
  if (s1 === s2 && a1 === a2) {
    return {kind: 'verse', surah: s1, ayah: a1, target: t1};
  }
  if (compareRef(s1, a1, s2, a2) <= 0) {
    return {
      kind: 'range',
      startSurah: s1,
      startAyah: a1,
      endSurah: s2,
      endAyah: a2,
      startTarget: t1,
      endTarget: t2,
    };
  }
  return {
    kind: 'range',
    startSurah: s2,
    startAyah: a2,
    endSurah: s1,
    endAyah: a1,
    startTarget: t2,
    endTarget: t1,
  };
}

/**
 * Parses a user query into structured Quran references.
 *
 * Pure, synchronous, and rewayah-aware.
 */
export function parseQuranReference(
  query: string,
  options: ParseQuranReferenceOptions = {},
): QuranReference[] {
  const {
    shown = HAFS_SHOWN,
    edition = 'madani',
    resolveVerse = (s, a) => verseQueryTarget(s, a, shown),
    resolveHafsAnchor = hafsKey => anchorTarget(hafsKey, shown),
    includeSurahNames = false,
    includePlainNumber = true,
    includeJuzList = true,
    maxSurahCandidates = 3,
  } = options;

  const q = normalizeSearchText(query).replace(/[–—]/g, '-');
  if (!q) return [];

  const results: QuranReference[] = [];

  // 1. Page: "page 42", "pg 42", "p 42", "p50", "صفحة 42", "ص 42"
  const pageMatch = q.match(/^(?:page|pg|p|صفحه|ص)\s*(\d+)$/i);
  if (pageMatch) {
    const page = parseInt(pageMatch[1], 10);
    if (isPage(page, edition)) {
      results.push({kind: 'page', page});
    }
    return results;
  }

  // 2. All juz list: "juz", "jz", "جزء", "الاجزاء"
  if (JUZ_LIST_KEYWORDS.has(q)) {
    return includeJuzList ? [{kind: 'juz-list'}] : [];
  }

  // 3. Explicit juz number ("juz 30", "jz 30", "j 30", "j30", "الجزء 30") or
  //    named juz ("amma", "juz amma", "tabarak", "عم", "تبارك")
  const juzMatch = q.match(/^(?:juz|jz|j|الجزء|جزء|ج)\s*(\d+)$/i);
  const key = toSearchKey(q);
  const namedJuz = NAMED_JUZ[q] ?? NAMED_JUZ[key];
  if (juzMatch || namedJuz) {
    const juz = juzMatch ? parseInt(juzMatch[1], 10) : namedJuz;
    if (juz >= 1 && juz <= 30) {
      results.push({
        kind: 'juz',
        juz,
        page: juzStartPage(juz, edition) ?? JUZ_START_PAGES[juz - 1],
      });
    }
    if (juzMatch) return results;
    if (!includeSurahNames) return results;
  }

  // 4. Named verse: "kursi", "ayat al-kursi", "ayatul kursi", "آية الكرسي"
  const namedVerseKey = NAMED_VERSES[key];
  if (namedVerseKey) {
    const target = resolveHafsAnchor(namedVerseKey);
    if (target) {
      const [surah, ayah] = parseTargetPair(target.verseKey);
      results.push({kind: 'verse', surah, ayah, target, named: true});
    }
    return results;
  }

  // 5. Cross-surah range: "2:280-3:5"
  let m = q.match(/^(\d+)\s*:\s*(\d+)\s*-\s*(\d+)\s*:\s*(\d+)$/);
  if (m) {
    const ref = makeRangeRef(
      parseInt(m[1], 10),
      parseInt(m[2], 10),
      parseInt(m[3], 10),
      parseInt(m[4], 10),
      resolveVerse,
    );
    return ref ? [ref] : [];
  }

  // 6. Same-surah range: "2:255-257"
  m = q.match(/^(\d+)\s*:\s*(\d+)\s*-\s*(\d+)$/);
  if (m) {
    const surah = parseInt(m[1], 10);
    const ref = makeRangeRef(
      surah,
      parseInt(m[2], 10),
      surah,
      parseInt(m[3], 10),
      resolveVerse,
    );
    return ref ? [ref] : [];
  }

  // 7. Colon verse: "2:255"
  m = q.match(/^(\d+)\s*:\s*(\d+)$/);
  if (m) {
    const surah = parseInt(m[1], 10);
    const ayah = parseInt(m[2], 10);
    const target = resolveVerse(surah, ayah);
    return target ? [{kind: 'verse', surah, ayah, target}] : [];
  }

  // 8. Space-separated surah + range: "18 1-10"
  m = q.match(/^(\d+)\s+(\d+)\s*-\s*(\d+)$/);
  if (m) {
    const surah = parseInt(m[1], 10);
    const ref = makeRangeRef(
      surah,
      parseInt(m[2], 10),
      surah,
      parseInt(m[3], 10),
      resolveVerse,
    );
    return ref ? [ref] : [];
  }

  // 9. Space-separated surah + verse: "2 255"
  m = q.match(/^(\d+)\s+(\d+)$/);
  if (m) {
    const surah = parseInt(m[1], 10);
    const ayah = parseInt(m[2], 10);
    const target = resolveVerse(surah, ayah);
    return target ? [{kind: 'verse', surah, ayah, target}] : [];
  }

  // 10. Plain number: "18", "42", "500"
  if (/^\d+$/.test(q)) {
    if (!includePlainNumber) return results;
    const n = parseInt(q, 10);
    if (n >= 1 && n <= 114) {
      results.push({kind: 'surah', surah: SURAHS[n - 1], byNumber: true});
    }
    if (n >= 1 && n <= 30) {
      results.push({
        kind: 'juz',
        juz: n,
        page: juzStartPage(n, edition) ?? JUZ_START_PAGES[n - 1],
        byNumber: true,
      });
    }
    if (isPage(n, edition)) {
      results.push({kind: 'page', page: n});
    }
    return results;
  }

  // 11. Surah name + verse or range: "kahf 10", "mulk 1-10", "baqarah 255",
  //     "البقرة 255", "surah baqarah 255". Guard against bare "surah 36" which
  //     refers to surah 36, not a verse.
  m = q.match(/^(.+?)\s+(\d+)(?:\s*-\s*(\d+))?$/);
  if (m) {
    const namePart = m[1].trim();
    const from = parseInt(m[2], 10);
    const to = m[3] ? parseInt(m[3], 10) : null;

    if (isOnlySurahPrefix(namePart)) {
      if (to === null && from >= 1 && from <= 114 && includeSurahNames) {
        results.push({kind: 'surah', surah: SURAHS[from - 1], byNumber: true});
      }
      return results;
    }

    // Avoid hijacking queries like "al-fatihah (1)" (paren prevents match)
    // or pure numbers (handled above).
    const candidates = rankSurahs(namePart).slice(0, maxSurahCandidates);
    const verseRefs: QuranReference[] = [];
    for (const surah of candidates) {
      if (to !== null) {
        const ref = makeRangeRef(surah.id, from, surah.id, to, resolveVerse);
        if (ref) verseRefs.push(ref);
      } else {
        const target = resolveVerse(surah.id, from);
        if (target) {
          verseRefs.push({kind: 'verse', surah: surah.id, ayah: from, target});
        }
      }
    }
    if (verseRefs.length > 0) {
      return [...results, ...verseRefs];
    }
  }

  // 12. Optional bare surah name search (for Mushaf / VersePicker)
  if (includeSurahNames) {
    for (const surah of rankSurahs(query)) {
      results.push({kind: 'surah', surah});
    }
  }

  return results;
}

/**
 * True when `query` parses as an explicit Quran reference (verse, range,
 * page, juz, named verse, or "surahName verse") rather than a plain name.
 */
export function isQuranReferenceQuery(
  query: string,
  shown: ShownVerses = HAFS_SHOWN,
): boolean {
  const refs = parseQuranReference(query, {
    shown,
    includeSurahNames: false,
    includePlainNumber: false,
    includeJuzList: false,
  });
  return refs.length > 0;
}

/**
 * Tests whether a saved verse (`surahNumber:ayahNumber`) matches a typed
 * reference query. Used by Collection bookmarks & notes.
 *
 * Understands partial typing ("2:", "2:2", "2:25" matches 2:255) as well as
 * full references ("2:255", "2:255-257", "2 255", "kahf 10", "kursi").
 */
export function matchesVerseReference(
  query: string,
  surahNumber: number,
  ayahNumber: number,
  shown: ShownVerses = HAFS_SHOWN,
): boolean {
  const q = normalizeSearchText(query).replace(/[–—]/g, '-');
  if (!q) return false;

  // Partial or exact colon prefix ("2:", "2:2", "2:25", "2:255").
  const prefixMatch = q.match(/^(\d+)\s*:\s*(\d*)$/);
  if (prefixMatch) {
    return (
      parseInt(prefixMatch[1], 10) === surahNumber &&
      String(ayahNumber).startsWith(prefixMatch[2])
    );
  }

  const refs = parseQuranReference(query, {
    shown,
    includeSurahNames: false,
    includePlainNumber: false,
    includeJuzList: false,
  });
  for (const ref of refs) {
    if (ref.kind === 'verse') {
      if (ref.surah === surahNumber && ref.ayah === ayahNumber) return true;
    } else if (ref.kind === 'range') {
      if (
        compareRef(surahNumber, ayahNumber, ref.startSurah, ref.startAyah) >=
          0 &&
        compareRef(surahNumber, ayahNumber, ref.endSurah, ref.endAyah) <= 0
      ) {
        return true;
      }
    }
  }
  return false;
}
