// @ai-generated
/**
 * The page lines of the 1441H print (Madani 1441, mushafLineLayout.ts),
 * decoded as the app decodes them, against the 1421H lines every other font
 * is set on. No DB needed.
 *
 * The two layouts have the same 604 pages, each beginning and ending on the
 * same word, so a verse's page and a surah's first page are the same in
 * both. What differs is where a page's lines break, and where 18 surah
 * titles stand: the 1421H layout ends the page before with the title, the
 * 1441H print opens the surah's page with it.
 */
import {execFileSync} from 'child_process';
import * as path from 'path';

import type {DKLine} from '../DigitalKhattDataService';
import {buildMushafLayout} from '../mushafLayout';
import {loadPageLineRows, loadVerseIndex} from '../mushafTables';

const REPO_ROOT = path.resolve(__dirname, '../../..');
const GENERATOR = 'scripts/rewayah/gen-mushaf-tables-1441.mjs';

const lines1421 = loadPageLineRows('1421');
const lines1441 = loadPageLineRows('1441');

function byPage(rows: readonly DKLine[]): Map<number, DKLine[]> {
  const pages = new Map<number, DKLine[]>();
  for (const row of rows) {
    const page = pages.get(row.page_number);
    if (page) page.push(row);
    else pages.set(row.page_number, [row]);
  }
  return pages;
}

const ayah = (rows: readonly DKLine[]) =>
  rows.filter(row => row.line_type === 'ayah');
const lineKey = (row: DKLine) => `${row.page_number}:${row.line_number}`;

/** The page and line of each surah's title. */
function titles(rows: readonly DKLine[]): Map<number, string> {
  const out = new Map<number, string>();
  for (const row of rows) {
    if (row.line_type === 'surah_name') out.set(row.surah_number, lineKey(row));
  }
  return out;
}

describe('the generated 1441H page lines', () => {
  it('are what the generator makes of qcf-pages.json now', () => {
    // Throws (and prints why) when the module is stale or fails a check.
    expect(() =>
      execFileSync(process.execPath, [GENERATOR, '--check'], {
        cwd: REPO_ROOT,
        stdio: 'pipe',
      }),
    ).not.toThrow();
  });

  it('hold 604 pages of 9,046 lines, 8,820 of them ayah lines, 30 centred', () => {
    expect(byPage(lines1441).size).toBe(604);
    expect(lines1441).toHaveLength(9046);
    expect(ayah(lines1441)).toHaveLength(8820);
    expect(ayah(lines1441).filter(row => row.is_centered === 1)).toHaveLength(
      30,
    );
  });

  it('number the lines of each page from 1, without a gap', () => {
    for (const [, rows] of byPage(lines1441)) {
      expect(rows.map(row => row.line_number)).toEqual(
        rows.map((_, i) => i + 1),
      );
    }
  });

  it('give the ayah lines every word once, in order', () => {
    const index = loadVerseIndex();
    const totalWords = index.last[index.last.length - 1];
    expect(totalWords).toBe(83_668);
    let next = 1;
    for (const row of ayah(lines1441)) {
      expect(row.first_word_id).toBe(next);
      expect(row.last_word_id).toBeGreaterThanOrEqual(row.first_word_id);
      next = row.last_word_id + 1;
    }
    expect(next - 1).toBe(totalWords);
  });

  it('give each page the line count and the first and last word of the 1421H page', () => {
    const pages1421 = byPage(lines1421);
    for (const [page, rows] of byPage(lines1441)) {
      const other = pages1421.get(page) ?? [];
      expect({page, lines: rows.length}).toEqual({page, lines: other.length});
      const words = (r: DKLine[]) => {
        const a = ayah(r);
        return [a[0].first_word_id, a[a.length - 1].last_word_id];
      };
      expect({page, words: words(rows)}).toEqual({page, words: words(other)});
    }
  });

  it('centre the 30 lines the 1421H layout centres', () => {
    const centred = (rows: readonly DKLine[]) =>
      ayah(rows)
        .filter(row => row.is_centered === 1)
        .map(lineKey);
    expect(centred(lines1441)).toEqual(centred(lines1421));
  });

  it('open the first page of 18 surahs with their title, which ends the page before in the 1421H layout', () => {
    const before = titles(lines1421);
    const after = titles(lines1441);
    expect(after.size).toBe(114);
    const moved = [...after]
      .filter(([surah, key]) => before.get(surah) !== key)
      .map(([surah]) => surah);
    expect(moved).toEqual([
      4, 10, 22, 23, 24, 26, 27, 32, 33, 37, 38, 45, 47, 53, 60, 64, 65, 80,
    ]);
    for (const surah of moved) {
      const [page, line] = (before.get(surah) as string).split(':');
      expect(line).toBe('15');
      expect(after.get(surah)).toBe(`${Number(page) + 1}:1`);
    }
    // The first of them: page 76 gives an-Nisa's title to page 77.
    expect(byPage(lines1421).get(77)?.[0].line_type).toBe('basmallah');
    expect(byPage(lines1441).get(77)?.[0]).toMatchObject({
      line_type: 'surah_name',
      surah_number: 4,
    });
    expect(byPage(lines1441).get(77)?.[1].line_type).toBe('basmallah');
  });

  it('give every verse, and every surah, the page the 1421H layout gives it', () => {
    const layout1421 = buildMushafLayout('1421');
    const layout1441 = buildMushafLayout('1441');
    expect(layout1441.verseToPage.size).toBe(6236);
    expect(layout1441.verseToPage).toEqual(layout1421.verseToPage);
    expect(layout1441.surahStartPages).toEqual(layout1421.surahStartPages);
    expect(layout1441.pageToSurah).toEqual(layout1421.pageToSurah);
    // Each basmala line still opens its surah, on the 1441H lines.
    expect(
      [...layout1441.basmalaSurahs.values()].sort((a, b) => a - b),
    ).toEqual([...layout1421.basmalaSurahs.values()].sort((a, b) => a - b));
    expect(layout1441.basmalaSurahs.get('77:2')).toBe(4);
    expect(layout1421.basmalaSurahs.get('77:1')).toBe(4);
  });
});

describe('the default line layout', () => {
  it('is the 1421H one, for every caller that names none', () => {
    expect(loadPageLineRows()).toEqual(lines1421);
    expect(buildMushafLayout().pageLines).toEqual(
      buildMushafLayout('1421').pageLines,
    );
  });
});
