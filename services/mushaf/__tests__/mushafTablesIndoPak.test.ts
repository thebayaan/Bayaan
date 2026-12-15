// @ai-generated
/**
 * IndoPak's own 610 pages and the widths of their short lines
 * (mushafTablesIndoPak.generated.ts), read raw: the line codes of
 * PAGE_LINES_INDOPAK, in the code of mushafTables.generated.ts, and
 * INDOPAK_LINE_WIDTHS against the widths measured on reference renderings
 * of the pages (scripts/indopak/sources/indopak_15_line_widths_measured.json),
 * and the widths vendored from digitalkhatt.org
 * (scripts/indopak/sources/indopak_15_line_widths.json) against the
 * source's values, written out below; then decoded as the app decodes them
 * (loadPageLineRows('indopak'), buildMushafLayout('indopak')). Only the
 * generator's runs and the check of the DB's centred lines need the layout DB
 * (node:sqlite, Node >= 22.13): its check of the committed module, and the
 * faults it refuses in a copy of its inputs.
 */
import {execFileSync, spawnSync} from 'child_process';
import {
  copyFileSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from 'fs';
import * as os from 'os';
import * as path from 'path';

import {hasNodeSqlite} from '../__fixtures__/bundledDkSqlite';
import type {DKLine} from '../DigitalKhattDataService';
import {buildMushafLayout} from '../mushafLayout';
import {loadPageLineRows, loadVerseIndex} from '../mushafTables';
import {
  INDOPAK_LINE_WIDTHS,
  PAGE_LINES_INDOPAK,
} from '../mushafTablesIndoPak.generated';
import {verseIndexOfWord} from '../wordStore';

const REPO_ROOT = path.resolve(__dirname, '../../..');
const GENERATOR = 'scripts/rewayah/gen-mushaf-tables-indopak.mjs';
const WIDTHS_FILE = 'scripts/indopak/sources/indopak_15_line_widths.json';
const MEASURED_FILE =
  'scripts/indopak/sources/indopak_15_line_widths_measured.json';
// The generator's other inputs.
const LAYOUT_DB = 'data/mushaf/legacy/indopak/qudratullah-indopak-15-lines.db';
const TABLES_FILE = 'services/mushaf/mushafTables.generated.ts';

// indoPak15LineWidths, lines 63-106 of ClientApp/src/app/services/
// qurantext.service.ts in digitalkhatt.org at 4213fab9, each entry
// [P * 15 + L, width] written as "P:L": width. Only
// `vendor-indopak-text.mjs <checkout> --check` reads that file, and CI has no
// checkout, so the values are written out here: a width changed in both the
// vendored copy and the module still fails.
const SOURCE_WIDTHS: Readonly<Record<string, number>> = {
  '255:4': 0.9,
  '312:4': 0.6,
  '331:12': 0.7,
  '349:15': 0.9,
  '396:8': 0.7,
  '417:15': 0.8,
  '440:7': 0.5,
  '452:11': 0.8,
  '495:11': 0.8,
  '498:7': 0.7,
  '510:15': 0.6,
  '523:8': 0.8,
  '528:11': 0.7,
  '531:7': 0.7,
  '548:15': 0.5,
  '554:9': 0.7,
  '569:10': 0.8,
  '573:12': 0.3,
  '576:2': 0.5,
  '577:15': 0.5,
  '580:5': 0.7,
  '581:15': 0.5,
  '584:2': 0.3,
  '590:10': 0.8,
  '591:11': 0.5,
  '592:8': 0.7,
  '594:2': 0.8,
  '595:3': 0.6,
  '596:4': 0.7,
  '596:15': 0.6,
  '598:9': 0.8,
  '599:15': 0.5,
  '602:2': 0.5,
  '602:15': 0.5,
  '605:10': 0.5,
  '606:2': 0.5,
  '606:9': 0.8,
  '606:15': 0.7,
  '609:11': 0.7,
  '609:15': 0.7,
  '610:5': 0.5,
  '610:10': 0.7,
};

// The line code (gen-mushaf-tables.mjs): # a surah name, * a basmala, letter
// n an ayah line of n words, lower case when the line is centred.
const isAyah = (code: string) => code !== '#' && code !== '*';
const isCentred = (code: string) => isAyah(code) && code >= 'a';
const wordsOf = (code: string) =>
  code.charCodeAt(0) - (isCentred(code) ? 97 : 65) + 1;

const pageOf = (key: string) => Number(key.split(':')[0]);
const lineOf = (key: string) => Number(key.split(':')[1]);

/** Every line's code, keyed "page:line" (both from 1), in page order. */
const codes = new Map<string, string>(
  PAGE_LINES_INDOPAK.flatMap((pageCodes, pageIndex) =>
    [...pageCodes].map((code, lineIndex): [string, string] => [
      `${pageIndex + 1}:${lineIndex + 1}`,
      code,
    ]),
  ),
);
const widthKeys = Object.keys(INDOPAK_LINE_WIDTHS);

describe("IndoPak's own pages", () => {
  (hasNodeSqlite() ? it : it.skip)(
    'are what the generator makes of the DB and the widths now',
    () => {
      // Throws (and prints why) when the module is stale or fails a check.
      expect(() =>
        execFileSync(process.execPath, [GENERATOR, '--check'], {
          cwd: REPO_ROOT,
          stdio: 'pipe',
        }),
      ).not.toThrow();
    },
  );

  it('are 610 pages of 9,131 lines: 114 surah names, 112 basmalas and 8,905 ayah lines of 83,668 words', () => {
    expect(PAGE_LINES_INDOPAK).toHaveLength(610);
    // 8 lines on pages 1 and 2, 10 on page 610, 15 on the 607 others.
    expect(PAGE_LINES_INDOPAK.map(pageCodes => pageCodes.length)).toEqual([
      8,
      8,
      ...new Array(607).fill(15),
      10,
    ]);
    const all = [...codes.values()];
    expect(all).toHaveLength(9131);
    expect(all.filter(code => code === '#')).toHaveLength(114);
    expect(all.filter(code => code === '*')).toHaveLength(112);
    const ayah = all.filter(isAyah);
    expect(ayah).toHaveLength(8905);
    expect(ayah.reduce((sum, code) => sum + wordsOf(code), 0)).toBe(83_668);
    // At most 15 words on a line: no letter after O (or o).
    expect(ayah.filter(code => !/^[A-Oa-o]$/.test(code))).toEqual([]);
    expect(Math.max(...ayah.map(wordsOf))).toBe(15);
  });

  it('end no page on a surah name or a basmala, and give every surah but 1 and 9 its basmala right after its name', () => {
    for (const pageCodes of PAGE_LINES_INDOPAK) {
      expect(pageCodes).toMatch(/[A-Za-z]$/);
    }
    const all = PAGE_LINES_INDOPAK.join('');
    // Every basmala follows a surah name.
    [...all].forEach((code, i) => {
      if (code === '*') expect(all[i - 1]).toBe('#');
    });
    // The surah names in order, from 1: those not followed by a basmala.
    const withoutBasmala: number[] = [];
    let surah = 0;
    [...all].forEach((code, i) => {
      if (code !== '#') return;
      surah += 1;
      if (all[i + 1] !== '*') withoutBasmala.push(surah);
    });
    expect(surah).toBe(114);
    expect(withoutBasmala).toEqual([1, 9]);
  });

  it('give the surah names of 99 to 114 to pages 605 to 610, which only this edition has', () => {
    const namePages: number[] = [];
    PAGE_LINES_INDOPAK.forEach((pageCodes, pageIndex) => {
      for (const code of pageCodes) {
        if (code === '#') namePages.push(pageIndex + 1);
      }
    });
    expect(namePages).toHaveLength(114);
    expect(namePages[97]).toBeLessThan(605);
    expect(namePages.slice(98)).toEqual([
      605, 605, 606, 606, 607, 607, 607, 608, 608, 608, 608, 609, 609, 609, 610,
      610,
    ]);
  });

  it('centre 43 ayah lines, 1:2 and 467:2 among them', () => {
    const centred = [...codes]
      .filter(([, code]) => isCentred(code))
      .map(([key]) => key);
    expect(centred).toHaveLength(43);
    expect(centred).toContain('1:2');
    expect(centred).toContain('467:2');
  });
});

describe('the widths of their short lines', () => {
  it('are the 42 measured on reference renderings, and the 14 of the rule for pages 1 and 2, sorted by page, then line', () => {
    expect(widthKeys).toHaveLength(56);
    expect(widthKeys).toEqual(
      [...widthKeys].sort(
        (a, b) => pageOf(a) - pageOf(b) || lineOf(a) - lineOf(b),
      ),
    );
    const vendored = JSON.parse(
      readFileSync(path.join(REPO_ROOT, WIDTHS_FILE), 'utf8'),
    ) as Record<string, number>;
    expect(Object.keys(vendored)).toHaveLength(42);
    expect(vendored).toEqual(SOURCE_WIDTHS);
    const measured = JSON.parse(
      readFileSync(path.join(REPO_ROOT, MEASURED_FILE), 'utf8'),
    ) as Record<string, number | null>;
    // Every vendored line and 467:2; 498:7 with no width.
    expect(Object.keys(measured).sort()).toEqual(
      [...Object.keys(vendored), '467:2'].sort(),
    );
    expect(measured['498:7']).toBeNull();
    const afterPage2 = widthKeys.filter(key => pageOf(key) > 2);
    expect(
      Object.fromEntries(
        afterPage2.map(key => [key, INDOPAK_LINE_WIDTHS[key]]),
      ),
    ).toEqual(
      Object.fromEntries(
        Object.entries(measured).filter(([, width]) => width !== null),
      ),
    );
    // In hundredths, and on 34 of the 41 vendored lines with a width
    // narrower than the vendored one.
    for (const key of afterPage2) {
      const width = INDOPAK_LINE_WIDTHS[key];
      expect(Math.round(width * 100) / 100).toBe(width);
    }
    expect(
      afterPage2.filter(
        key => key in vendored && INDOPAK_LINE_WIDTHS[key] < vendored[key],
      ),
    ).toHaveLength(34);
    // The rule (qurantext.service.ts:173-184): line 2 at 0.7 * 0.8, written
    // 0.56, and lines 3 to 8 at 0.7, on pages 1 and 2.
    const rule: Record<string, number> = {};
    for (const page of [1, 2]) {
      rule[`${page}:2`] = 0.56;
      for (let line = 3; line <= 8; line++) rule[`${page}:${line}`] = 0.7;
    }
    expect(
      Object.fromEntries(
        widthKeys
          .filter(key => pageOf(key) <= 2)
          .map(key => [key, INDOPAK_LINE_WIDTHS[key]]),
      ),
    ).toEqual(rule);
  });

  it('sit after page 2 on the lines the codes centre, and only there; 2:2 is a basmala', () => {
    expect(widthKeys.filter(key => !codes.has(key))).toEqual([]);
    // The basmala of page 2: the source justifies it as text, like 1:2.
    expect(codes.get('2:2')).toBe('*');
    // The DB centres 467:2: the reference pages draw it at 0.83.
    expect(codes.get('467:2')).toMatch(/^[a-o]$/);
    expect(INDOPAK_LINE_WIDTHS['467:2']).toBe(0.83);
    // The DB does not centre 498:7: the reference pages draw it whole.
    expect(codes.get('498:7')).toMatch(/^[A-O]$/);
    expect(widthKeys).not.toContain('498:7');
    expect(
      widthKeys.filter(
        key => pageOf(key) > 2 && !isCentred(codes.get(key) ?? '#'),
      ),
    ).toEqual([]);
    expect(
      [...codes]
        .filter(
          ([key, code]) =>
            pageOf(key) > 2 && isCentred(code) && !widthKeys.includes(key),
        )
        .map(([key]) => key),
    ).toEqual([]);
  });
});

// The ayah lines the layout DB centres (is_centered = 1), page by page: 43.
// The generator keeps all of them centred.
const DB_CENTRED_AYAH_LINES = [
  '1:2',
  '255:4',
  '312:4',
  '331:12',
  '349:15',
  '396:8',
  '417:15',
  '440:7',
  '452:11',
  '467:2',
  '495:11',
  '510:15',
  '523:8',
  '528:11',
  '531:7',
  '548:15',
  '554:9',
  '569:10',
  '573:12',
  '576:2',
  '577:15',
  '580:5',
  '581:15',
  '584:2',
  '590:10',
  '591:11',
  '592:8',
  '594:2',
  '595:3',
  '596:4',
  '596:15',
  '598:9',
  '599:15',
  '602:2',
  '602:15',
  '605:10',
  '606:2',
  '606:9',
  '606:15',
  '609:11',
  '609:15',
  '610:5',
  '610:10',
];

const rowKey = (row: DKLine) => `${row.page_number}:${row.line_number}`;

function rowsByPage(rows: readonly DKLine[]): Map<number, DKLine[]> {
  const pages = new Map<number, DKLine[]>();
  for (const row of rows) {
    const page = pages.get(row.page_number);
    if (page) page.push(row);
    else pages.set(row.page_number, [row]);
  }
  return pages;
}

describe("IndoPak's own pages, as the app decodes them", () => {
  const rows = loadPageLineRows('indopak');
  const pages = rowsByPage(rows);
  const ayahRows = rows.filter(row => row.line_type === 'ayah');

  it('are 610 pages of 9,131 rows, 114 surah names, 8,905 ayah lines and 112 basmalas, their lines numbered from 1', () => {
    expect([...pages.keys()]).toEqual(
      Array.from({length: 610}, (_, i) => i + 1),
    );
    expect(rows).toHaveLength(9131);
    const kinds: Record<string, number> = {};
    for (const row of rows)
      kinds[row.line_type] = (kinds[row.line_type] ?? 0) + 1;
    expect(kinds).toEqual({surah_name: 114, ayah: 8905, basmallah: 112});
    expect([...pages.values()].map(pageRows => pageRows.length)).toEqual([
      8,
      8,
      ...new Array(607).fill(15),
      10,
    ]);
    const misnumbered = [...pages]
      .filter(([, pageRows]) =>
        pageRows.some((row, i) => row.line_number !== i + 1),
      )
      .map(([page]) => page);
    expect(misnumbered).toEqual([]);
  });

  it('give the ayah lines every word id once, in order, from 1 to 83,668', () => {
    const index = loadVerseIndex();
    expect(index.last[index.last.length - 1]).toBe(83_668);
    expect(ayahRows.map(row => row.first_word_id)).toEqual([
      1,
      ...ayahRows.slice(0, -1).map(row => row.last_word_id + 1),
    ]);
    expect(
      ayahRows.filter(row => row.last_word_id < row.first_word_id),
    ).toEqual([]);
    expect(ayahRows[ayahRows.length - 1].last_word_id).toBe(83_668);
  });

  it("put no verse on two pages: every verse has a page, and each page's first ayah word is a verse's first word", () => {
    expect(buildMushafLayout('indopak').verseToPage.size).toBe(6236);
    const index = loadVerseIndex();
    const notFirst = [...pages]
      .filter(([, pageRows]) => {
        const first = pageRows.find(row => row.line_type === 'ayah');
        if (!first) return true;
        const verse = verseIndexOfWord(index, first.first_word_id);
        return verse < 0 || index.first[verse] !== first.first_word_id;
      })
      .map(([page]) => page);
    expect(notFirst).toEqual([]);
  });

  it('put 113:1 to 114:6 on page 610, on 10 lines', () => {
    const page610 = pages.get(610) ?? [];
    expect(page610).toHaveLength(10);
    expect(
      page610
        .filter(row => row.line_type === 'surah_name')
        .map(row => row.surah_number),
    ).toEqual([113, 114]);
    const onPage610 = [...buildMushafLayout('indopak').verseToPage]
      .filter(([, page]) => page === 610)
      .map(([key]) => key);
    expect(onPage610).toEqual([
      '113:1',
      '113:2',
      '113:3',
      '113:4',
      '113:5',
      '114:1',
      '114:2',
      '114:3',
      '114:4',
      '114:5',
      '114:6',
    ]);
    const ayah610 = page610.filter(row => row.line_type === 'ayah');
    expect(ayah610[ayah610.length - 1].last_word_id).toBe(83_668);
  });

  it("centre 43 ayah rows: the DB's centred lines", () => {
    const centred = ayahRows.filter(row => row.is_centered === 1).map(rowKey);
    expect(centred).toHaveLength(43);
    expect(centred).toEqual(DB_CENTRED_AYAH_LINES);
  });

  (hasNodeSqlite() ? it : it.skip)(
    'take the centred lines the DB has, written out above',
    () => {
      const {DatabaseSync} = require('node:sqlite');
      const db = new DatabaseSync(path.join(REPO_ROOT, LAYOUT_DB), {
        readOnly: true,
      });
      try {
        const centred = db
          .prepare(
            "SELECT page_number, line_number FROM pages WHERE line_type = 'ayah' AND is_centered = 1 ORDER BY page_number, line_number",
          )
          .all() as {page_number: number; line_number: number}[];
        expect(
          centred.map(row => `${row.page_number}:${row.line_number}`),
        ).toEqual(DB_CENTRED_AYAH_LINES);
      } finally {
        db.close();
      }
    },
  );

  it('encode back to PAGE_LINES_INDOPAK', () => {
    const encoded = [...pages.values()].map(pageRows =>
      pageRows
        .map(row => {
          if (row.line_type === 'surah_name') return '#';
          if (row.line_type === 'basmallah') return '*';
          const a = row.is_centered === 1 ? 97 : 65;
          return String.fromCharCode(a + row.last_word_id - row.first_word_id);
        })
        .join(''),
    );
    expect(encoded).toEqual(PAGE_LINES_INDOPAK);
  });
});

// The committed inputs pass every check of the generator, so only a copy of
// them with a fault shows that a check still refuses it.
(hasNodeSqlite() ? describe : describe.skip)(
  'the generator, on a copy of its inputs with one fault',
  () => {
    let repo = '';
    beforeEach(() => {
      repo = mkdtempSync(path.join(os.tmpdir(), 'indopak-tables-'));
      for (const file of [
        GENERATOR,
        LAYOUT_DB,
        WIDTHS_FILE,
        MEASURED_FILE,
        TABLES_FILE,
      ]) {
        mkdirSync(path.dirname(path.join(repo, file)), {recursive: true});
        copyFileSync(path.join(REPO_ROOT, file), path.join(repo, file));
      }
    });
    afterEach(() => rmSync(repo, {recursive: true, force: true}));

    /** Sets a column of one line in the copy of the layout DB. */
    function setLine(
      page: number,
      line: number,
      column: string,
      value: number,
    ) {
      const {DatabaseSync} = require('node:sqlite');
      const db = new DatabaseSync(path.join(repo, LAYOUT_DB));
      try {
        const {changes} = db
          .prepare(
            `UPDATE pages SET ${column} = ? WHERE page_number = ? AND line_number = ?`,
          )
          .run(value, page, line);
        expect(changes).toBe(1);
      } finally {
        db.close();
      }
    }
    const generate = () =>
      spawnSync(process.execPath, [path.join(repo, GENERATOR)], {
        cwd: repo,
        encoding: 'utf8',
      });

    it('refuses a verse on two pages', () => {
      // Page 3 ends on line 15, which holds all of 2:15 (words 196 to 203).
      // Its last word moves to line 1 of page 4.
      setLine(3, 15, 'last_word_id', 202);
      setLine(4, 1, 'first_word_id', 203);
      const result = generate();
      expect(result.status).toBe(1);
      expect(result.stderr).toContain(
        '[gen-mushaf-tables-indopak] page 3: words 69-202 are not whole verses',
      );
    });

    it('refuses a line the DB centres that has no width', () => {
      // 300:5: an ayah line the DB does not centre.
      setLine(300, 5, 'is_centered', 1);
      const result = generate();
      expect(result.status).toBe(1);
      expect(result.stderr).toContain(
        '[gen-mushaf-tables-indopak] centred lines with no width: 300:5 467:2',
      );
    });

    it('refuses a width on a basmala line', () => {
      // 50:2: the basmala of surah 3.
      const file = path.join(repo, WIDTHS_FILE);
      const widths = JSON.parse(readFileSync(file, 'utf8'));
      writeFileSync(
        file,
        JSON.stringify({...widths, '50:2': 0.5}, null, 2) + '\n',
      );
      const result = generate();
      expect(result.status).toBe(1);
      expect(result.stderr).toContain(
        `[gen-mushaf-tables-indopak] ${WIDTHS_FILE}: 50:2 is a basmallah line, not an ayah line`,
      );
    });

    it('refuses measured widths that leave out a line, or take a line away but 498:7', () => {
      const file = path.join(repo, MEASURED_FILE);
      const measured = JSON.parse(readFileSync(file, 'utf8'));
      const {'467:2': _left, ...without} = measured;
      writeFileSync(file, JSON.stringify(without, null, 2) + '\n');
      let result = generate();
      expect(result.status).toBe(1);
      expect(result.stderr).toContain(
        `[gen-mushaf-tables-indopak] ${MEASURED_FILE}: not the lines of ${WIDTHS_FILE} and 467:2`,
      );

      writeFileSync(
        file,
        JSON.stringify({...measured, '255:4': null}, null, 2) + '\n',
      );
      result = generate();
      expect(result.status).toBe(1);
      expect(result.stderr).toContain(
        `[gen-mushaf-tables-indopak] ${MEASURED_FILE}: 255:4: no width, but only 498:7 has none`,
      );
    });
  },
);
