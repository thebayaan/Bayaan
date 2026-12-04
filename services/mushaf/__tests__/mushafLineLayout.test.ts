// @ai-generated
/**
 * The line layouts and page editions (mushafLineLayout.ts): which lines each
 * font and rewayah are set on, and how many pages each edition numbers.
 * IndoPak's own pages are served (INDOPAK_OWN_PAGES): lineLayoutFor gives
 * 'indopak' only to the IndoPak font with Hafs, as lineLayoutWithIndoPakPages
 * does. The IndoPak option's description names its page count (page-edition
 * decision 4, stock-layout.md).
 */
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
  MUSHAF_LINE_LAYOUTS,
  PAGE_COUNT,
} from '../mushafLineLayout';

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
  it('numbers the pages of each line layout as its edition does: 604, 604 and 610', () => {
    expect(MUSHAF_LINE_LAYOUTS).toEqual(['1421', '1441', 'indopak']);
    expect(
      MUSHAF_LINE_LAYOUTS.map(layout => [
        layout,
        EDITION_OF_LAYOUT[layout],
        PAGE_COUNT[EDITION_OF_LAYOUT[layout]],
        buildMushafLayout(layout).pageLines.size,
      ]),
    ).toEqual([
      ['1421', 'madani', 604, 604],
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
    // Madani 1441 has its print's lines, IndoPak with Hafs its own; every
    // other font the 1421H ones.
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
            : renderer === 'dk_indopak' && rewayah === 'hafs'
              ? 'indopak'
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
    expect(lineLayoutWithIndoPakPages('dk_indopak', 'warsh')).toBe('1421');
    expect(lineLayoutWithIndoPakPages(undefined, 'hafs')).toBe('1421');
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
    expect(lineLayoutsOf('hafs')).toEqual(['1421', '1441', 'indopak']);
    for (const rewayah of ALL_REWAYAH_IDS.filter(id => id !== 'hafs')) {
      expect(lineLayoutsOf(rewayah)).toEqual(['1421', '1441']);
    }
  });
});
