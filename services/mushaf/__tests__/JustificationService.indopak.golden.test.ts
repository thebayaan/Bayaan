// @ai-generated
/**
 * JustService justifies the IndoPak text as DigitalKhatt's reference
 * justifier does with its IndoPak rules (applySimpleJust), on real Skia:
 * CanvasKit (canvaskit-wasm, the Skia react-native-skia draws with on the
 * web) and the IndoPak font. The cases are lines of the IndoPak text on
 * IndoPak's own 610 pages, each with what the reference gives it
 * (__fixtures__/indopakJustifierGolden.json, written by
 * scripts/indopak/justifier-golden.mjs): every rule the reference applies
 * anywhere on those pages is applied on some of them. The fixture names the
 * tables its lines and widths come from (tablesSha256,
 * MUSHAF_TABLES_INDOPAK_SHA256): a change of the IndoPak lines or widths
 * fails here until scripts/indopak/justifier-golden.mjs writes the fixture
 * again.
 *
 * The reference's spacings hold the font's own space (200 units); JustService
 * gives a spacing over the font's space as SPACEWIDTH (stockLine.ts draws a
 * gap that much wider than the font's space), so the two are compared less
 * their own space.
 *
 * With INDOPAK_JUSTIFIER_CASES naming a file in the fixture's format
 * (scripts/indopak/compare-justifier.mjs writes one for a range of pages),
 * those lines are checked instead, and every difference is written to the
 * file INDOPAK_JUSTIFIER_DIFFS names.
 */
import * as fs from 'fs';
import * as path from 'path';
import {fontProviderOf, loadCanvasKitSkia} from '@/test-utils/canvasKitSkia';
import type {JustResultByLine} from '../JustificationService';
import {PAGE_COUNT} from '../mushafLineLayout';
import {MUSHAF_TABLES_INDOPAK_SHA256} from '../rewayahDataManifest';

interface Features {
  name: string;
  value: number;
}
interface Expected {
  fontFeatures: [number, Features[]][];
  simpleSpacing: number;
  ayaSpacing: number;
  xScale: number;
}
interface GoldenLine {
  page: number;
  line: number;
  text: string;
  desiredWidth: number;
  labels?: string[];
  expected: Expected;
}
interface Golden {
  source: {
    fontSha256: string;
    wordsSha256: string;
    tablesSha256: string;
    spaceWidth: number;
  };
  pagesOfLayout?: number;
  labelCountsOfAllPages?: Record<string, number>;
  lines: GoldenLine[];
}

const ROOT = path.resolve(__dirname, '../../..');
const FIXTURE = path.join(
  __dirname,
  '../__fixtures__/indopakJustifierGolden.json',
);
const FONT_FILE = path.join(
  ROOT,
  'data/mushaf/indopak/DigitalKhattIndoPak.otf',
);
const WORDS_DB = path.join(
  ROOT,
  'data/mushaf/digitalkhatt/dk_words_indopak.db',
);
const FAMILY = 'DigitalKhattIndoPak';
const CASES = process.env.INDOPAK_JUSTIFIER_CASES;
const DIFFS = process.env.INDOPAK_JUSTIFIER_DIFFS;

const golden: Golden = JSON.parse(
  fs.readFileSync(CASES ? path.resolve(CASES) : FIXTURE, 'utf8'),
);

// Each case is the one line of a page of its own (QuranTextService reads a
// line through the data service, by page and index).
const mockPages: string[] = golden.lines.map(line => line.text);
jest.mock('../DigitalKhattDataService', () => ({
  digitalKhattDataService: {
    getPageLines: (page: number) =>
      page >= 1 && page <= mockPages.length
        ? [
            {
              page_number: page,
              line_number: 1,
              line_type: 'ayah',
              is_centered: 0,
              first_word_id: 0,
              last_word_id: 0,
            },
          ]
        : [],
    getLineText: (line: {page_number: number}) =>
      mockPages[line.page_number - 1] ?? '',
  },
}));

// Skia is CanvasKit here, set up before any module that draws is loaded.
const mockSkia: {api: unknown} = {api: null};
jest.mock('@shopify/react-native-skia', () => ({
  ...jest.requireActual('@shopify/react-native-skia/lib/commonjs/skia/types'),
  Skia: mockSkia.api,
}));

type Modules = {
  JustService: typeof import('../JustificationService').JustService;
  quranTextService: typeof import('../QuranTextService').quranTextService;
  SPACEWIDTH: number;
  STOCK_LINE_UNITS: number;
  fontMgr: import('@shopify/react-native-skia').SkTypefaceFontProvider;
};
let modules: Modules;

beforeAll(async () => {
  const skia = await loadCanvasKitSkia();
  mockSkia.api = skia;
  const fontMgr = fontProviderOf(skia, {[FAMILY]: FONT_FILE});
  const {
    setStockDrawingSupported,
    STOCK_LINE_UNITS,
  } = require('../dkStockLayout');
  setStockDrawingSupported([FAMILY]);
  const {JustService} = require('../JustificationService');
  const {quranTextService, SPACEWIDTH} = require('../QuranTextService');
  modules = {
    JustService,
    quranTextService,
    SPACEWIDTH,
    STOCK_LINE_UNITS,
    fontMgr,
  };
});

/** JustService's justification of case `index` (page index + 1). */
function justify(index: number): JustResultByLine {
  const {JustService, quranTextService, STOCK_LINE_UNITS, fontMgr} = modules;
  const page = index + 1;
  const service = new JustService(
    page,
    0,
    quranTextService.getStockLine(page, 0, FAMILY).info,
    fontMgr,
    1,
    golden.lines[index].desiredWidth / STOCK_LINE_UNITS,
    undefined,
    FAMILY,
  );
  return service.justifyLine();
}

const sha256 = (file: string) =>
  require('crypto')
    .createHash('sha256')
    .update(fs.readFileSync(file))
    .digest('hex');

/** The ways a justification differs from the reference's, in words. */
function differences(line: GoldenLine, result: JustResultByLine): string[] {
  const {SPACEWIDTH} = modules;
  const out: string[] = [];
  const features = [...result.fontFeatures.entries()]
    .sort((a, b) => a[0] - b[0])
    .map(([index, list]) => [
      index,
      list.map(({name, value}) => ({name, value})),
    ]);
  if (JSON.stringify(features) !== JSON.stringify(line.expected.fontFeatures)) {
    out.push(
      `features ${JSON.stringify(features)} where the reference has ${JSON.stringify(line.expected.fontFeatures)}`,
    );
  }
  if (result.xScale !== line.expected.xScale) {
    out.push(
      `xScale ${result.xScale} where the reference has ${line.expected.xScale}`,
    );
  }
  const space = golden.source.spaceWidth;
  for (const key of ['simpleSpacing', 'ayaSpacing'] as const) {
    const ours = result[key] - SPACEWIDTH;
    const theirs = line.expected[key] - space;
    if (Math.abs(ours - theirs) > 1e-6) {
      out.push(
        `${key} ${ours} over the space where the reference has ${theirs}`,
      );
    }
  }
  return out;
}

describe('the IndoPak rules against the reference justifier', () => {
  it('is checked on the font, the words and the lines the cases were made from', () => {
    expect(sha256(FONT_FILE)).toBe(golden.source.fontSha256);
    expect(sha256(WORDS_DB)).toBe(golden.source.wordsSha256);
    expect(golden.source.tablesSha256).toBe(MUSHAF_TABLES_INDOPAK_SHA256);
    // The font's own space, which the reference's spacings hold.
    expect(golden.source.spaceWidth).toBe(200);
  });

  it('justifies every line as the reference does', () => {
    const found: {page: number; line: number; differences: string[]}[] = [];
    golden.lines.forEach((line, index) => {
      let lineDifferences: string[];
      try {
        lineDifferences = differences(line, justify(index));
      } catch (error) {
        lineDifferences = [`JustService threw ${String(error)}`];
      }
      if (lineDifferences.length > 0) {
        found.push({
          page: line.page,
          line: line.line,
          differences: lineDifferences,
        });
      }
    });
    if (DIFFS) fs.writeFileSync(DIFFS, JSON.stringify(found, null, 2));
    expect(found).toEqual([]);
  });

  (CASES ? it.skip : it)(
    "holds every rule and outcome the reference gives on IndoPak's own pages",
    () => {
      expect(golden.pagesOfLayout).toBe(PAGE_COUNT.indopak);
      // Cases on pages only IndoPak has.
      expect(golden.lines.some(line => line.page > PAGE_COUNT.madani)).toBe(
        true,
      );
      const counts = golden.labelCountsOfAllPages ?? {};
      const held = new Map<string, number>();
      for (const line of golden.lines) {
        for (const label of line.labels ?? []) {
          held.set(label, (held.get(label) ?? 0) + 1);
        }
      }
      // Each kind of rule of applySimpleJust (1: a wider final form, 2: a
      // kashida after a hah or before a final ascendant, 3: any rule, by the
      // group of its pattern), and the outcomes.
      for (const label of [
        'rule 1:1',
        'rule 2:1',
        'rule 2:2',
        'rule 2:3',
        'rule 3:1',
        'rule 3:2',
        'rule 3:4',
        'rule 3:5',
        'rule 3:6',
        'rule 3:7',
        'rule 3:8',
        'narrowed',
        'spaces only',
        'centred',
        'feature cv03',
      ]) {
        expect([label, counts[label] ?? 0]).not.toEqual([label, 0]);
      }
      for (const [label, count] of Object.entries(counts)) {
        expect([label, held.get(label) ?? 0]).toEqual([
          label,
          Math.min(count, Math.max(held.get(label) ?? 0, 1)),
        ]);
      }
      expect(golden.lines.length).toBeGreaterThanOrEqual(200);
    },
  );
});
