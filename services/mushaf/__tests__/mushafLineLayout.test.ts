// @ai-generated
/**
 * The line layouts and page editions (mushafLineLayout.ts): which lines each
 * font and rewayah are set on, and how many pages each edition numbers.
 * IndoPak's own pages are served (INDOPAK_OWN_PAGES): lineLayoutFor gives
 * 'indopak' only to the IndoPak font with Hafs, as lineLayoutWithIndoPakPages
 * does. The IndoPak option's description names its page count (page-edition
 * decision 4, stock-layout.md). Madani 1421 has lines of its own ('1421r'):
 * the 1421H lines with one word moved on page 254.
 */
import {createHash} from 'crypto';

import arSettings from '@/i18n/locales/ar/settings.json';
import enSettings from '@/i18n/locales/en/settings.json';
import {ALL_REWAYAH_IDS} from '@/services/rewayah/RewayahIdentity';
import type {MushafRenderer} from '@/store/mushafSettingsStore';

import {buildMushafLayout} from '../mushafLayout';
import {
  EDITION_OF_LAYOUT,
  lineLayoutFor,
  lineLayoutsOf,
  lineLayoutWithIndoPakPages,
  MADANI_1421_LINE_MOVES,
  MADANI_1421_LINES_SHA8,
  MUSHAF_LINE_LAYOUTS,
  PAGE_COUNT,
} from '../mushafLineLayout';
import {loadPageLineRows} from '../mushafTables';
import {MUSHAF_TABLES_SHA256} from '../rewayahDataManifest';

// Every renderer: tsc fails here when the union gains one.
const EVERY_RENDERER: Readonly<Record<MushafRenderer, true>> = {
  dk_v1: true,
  dk_v2: true,
  dk_1441: true,
  dk_indopak: true,
  qcf_v2: true,
};
const RENDERERS = [
  ...(Object.keys(EVERY_RENDERER) as MushafRenderer[]),
  undefined,
];

/** Every renderer, `undefined` included, with every rewayah. */
const PAIRS = RENDERERS.flatMap(renderer =>
  ALL_REWAYAH_IDS.map(rewayah => ({renderer, rewayah})),
);

describe('mushafLineLayout', () => {
  it('numbers the pages of each line layout as its edition does: 604, 604, 604 and 610', () => {
    expect(MUSHAF_LINE_LAYOUTS).toEqual(['1421', '1421r', '1441', 'indopak']);
    expect(
      MUSHAF_LINE_LAYOUTS.map(layout => [
        layout,
        EDITION_OF_LAYOUT[layout],
        PAGE_COUNT[EDITION_OF_LAYOUT[layout]],
        buildMushafLayout(layout).pageLines.size,
      ]),
    ).toEqual([
      ['1421', 'madani', 604, 604],
      ['1421r', 'madani', 604, 604],
      ['1441', 'madani', 604, 604],
      ['indopak', 'indopak', 610, 610],
    ]);
  });

  it("names IndoPak's page count in the IndoPak option's description, in English and Arabic", () => {
    const pages = String(PAGE_COUNT.indopak);
    expect(enSettings.mushafSettings.fonts.indopak.description).toContain(
      pages,
    );
    expect(arSettings.mushafSettings.fonts.indopak.description).toContain(
      pages,
    );
  });

  it("gives 'indopak' only to the IndoPak font with Hafs, for any renderer and rewayah", () => {
    expect(PAIRS).toHaveLength(6 * ALL_REWAYAH_IDS.length);
    const served = PAIRS.filter(
      ({renderer, rewayah}) => lineLayoutFor(renderer, rewayah) === 'indopak',
    );
    expect(served).toEqual([{renderer: 'dk_indopak', rewayah: 'hafs'}]);
    // Madani 1441 has its print's lines, Madani 1421 its own, IndoPak with
    // Hafs its own and with another rewayah Madani 1421's (the store moves to
    // that font); every other font the 1421H ones.
    for (const {renderer, rewayah} of PAIRS) {
      expect({
        renderer,
        rewayah,
        layout: lineLayoutFor(renderer, rewayah),
      }).toEqual({
        renderer,
        rewayah,
        layout:
          renderer === 'dk_1441'
            ? '1441'
            : renderer === 'dk_v2'
              ? '1421r'
              : renderer === 'dk_indopak'
                ? rewayah === 'hafs'
                  ? 'indopak'
                  : '1421r'
                : '1421',
      });
    }
  });

  it('equals lineLayoutWithIndoPakPages for every renderer and rewayah', () => {
    for (const {renderer, rewayah} of PAIRS) {
      expect({
        renderer,
        rewayah,
        layout: lineLayoutFor(renderer, rewayah),
      }).toEqual({
        renderer,
        rewayah,
        layout: lineLayoutWithIndoPakPages(renderer, rewayah),
      });
    }
  });

  it("gives 'indopak', with IndoPak's own pages, only to the IndoPak font with Hafs", () => {
    expect(
      PAIRS.filter(
        ({renderer, rewayah}) =>
          lineLayoutWithIndoPakPages(renderer, rewayah) === 'indopak',
      ),
    ).toEqual([{renderer: 'dk_indopak', rewayah: 'hafs'}]);
    expect(lineLayoutWithIndoPakPages('dk_1441', 'hafs')).toBe('1441');
    expect(lineLayoutWithIndoPakPages('dk_indopak', 'warsh')).toBe('1421r');
    expect(lineLayoutWithIndoPakPages(undefined, 'hafs')).toBe('1421');
    expect(lineLayoutWithIndoPakPages('dk_v2', 'warsh')).toBe('1421r');
  });

  it('sets the pages of a rewayah only on a layout it can be set on', () => {
    for (const {renderer, rewayah} of PAIRS) {
      expect(lineLayoutsOf(rewayah)).toContain(
        lineLayoutFor(renderer, rewayah),
      );
      expect(lineLayoutsOf(rewayah)).toContain(
        lineLayoutWithIndoPakPages(renderer, rewayah),
      );
    }
    expect(lineLayoutsOf('hafs')).toEqual(['1421', '1421r', '1441', 'indopak']);
    for (const rewayah of ALL_REWAYAH_IDS.filter(id => id !== 'hafs')) {
      expect(lineLayoutsOf(rewayah)).toEqual(['1421', '1421r', '1441']);
    }
  });
});

describe("Madani 1421's lines", () => {
  const print = loadPageLineRows('1421');
  const madani = loadPageLineRows('1421r');
  const key = (row: {page_number: number; line_number: number}) =>
    `${row.page_number}:${row.line_number}`;

  it('names its tables by the 1421H tables and the moved words', () => {
    const moves = MADANI_1421_LINE_MOVES.map(m => `${m.page}:${m.line}`);
    const sha8 = createHash('sha256')
      .update(`${MUSHAF_TABLES_SHA256}+${moves.join(',')}`)
      .digest('hex')
      .slice(0, 8);
    expect(MADANI_1421_LINES_SHA8).toBe(sha8);
  });

  it('moves the last word of 254:6 to 254:7 and changes no other line', () => {
    expect(madani).toHaveLength(print.length);
    const changed = madani
      .map((row, i) => ({row, was: print[i]}))
      .filter(({row, was}) => JSON.stringify(row) !== JSON.stringify(was));
    expect(changed.map(({row}) => key(row))).toEqual(['254:6', '254:7']);
    const [six, seven] = changed;
    expect(six.row.first_word_id).toBe(six.was.first_word_id);
    expect(six.row.last_word_id).toBe(six.was.last_word_id - 1);
    expect(seven.row.first_word_id).toBe(seven.was.first_word_id - 1);
    expect(seven.row.last_word_id).toBe(seven.was.last_word_id);
  });

  it('keeps every line type and centring', () => {
    madani.forEach((row, i) => {
      expect(row.line_type).toBe(print[i].line_type);
      expect(row.is_centered).toBe(print[i].is_centered);
    });
  });
});
