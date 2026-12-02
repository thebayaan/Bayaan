// @ai-generated
/**
 * The stock drawing check (stockDrawingProbe.ts) on a real Skia: CanvasKit
 * (test-utils/canvasKitSkia.ts) with the app's own fonts. Each family of the
 * stock layout passes on the text it draws: the Uthmani line in
 * DigitalKhattV2, and in DigitalKhattIndoPak the same words of DigitalKhatt's
 * IndoPak text, as its words DB holds them.
 */
import * as path from 'path';
import type {SkTypefaceFontProvider} from '@shopify/react-native-skia';
import {hasNodeSqlite} from '@/services/mushaf/__fixtures__/bundledDkSqlite';
import {fontProviderOf, loadCanvasKitSkia} from '@/test-utils/canvasKitSkia';

const mockSkia: {api: unknown} = {api: null};
jest.mock('@shopify/react-native-skia', () => ({
  ...jest.requireActual('@shopify/react-native-skia/lib/commonjs/skia/types'),
  Skia: mockSkia.api,
}));
// QuranTextService loads the data service; the probe reads no data.
jest.mock('@/services/mushaf/DigitalKhattDataService', () => ({
  digitalKhattDataService: {},
}));

const ROOT = path.resolve(__dirname, '../../../..');
const FONT_FILES: Record<string, string> = {
  DigitalKhattV2: path.join(
    ROOT,
    'data/mushaf/digitalkhatt/DigitalKhattFont.otf',
  ),
  DigitalKhattIndoPak: path.join(
    ROOT,
    'data/mushaf/indopak/DigitalKhattIndoPak.otf',
  ),
};
const INDOPAK_WORDS_DB = path.join(
  ROOT,
  'data/mushaf/digitalkhatt/dk_words_indopak.db',
);

type Probe = typeof import('../stockDrawingProbe');
let probe: Probe;
let stockFamilies: () => readonly string[];
let fontMgr: SkTypefaceFontProvider;

beforeAll(async () => {
  const skia = await loadCanvasKitSkia();
  mockSkia.api = skia;
  fontMgr = fontProviderOf(skia, FONT_FILES);
  probe = require('../stockDrawingProbe');
  stockFamilies = require('@/services/mushaf/dkStockLayout').stockFamilies;
});

it.each(Object.keys(FONT_FILES))('finds nothing wrong with %s', family => {
  expect(probe.checkStockDrawing(fontMgr, family)).toBeNull();
});

it('sets every family of the stock layout the stock way', () => {
  const warn = jest.spyOn(console, 'warn').mockImplementation(() => undefined);
  expect(probe.probeStockDrawing(fontMgr)).toEqual(stockFamilies());
  expect(warn).not.toHaveBeenCalled();
  warn.mockRestore();
});

(hasNodeSqlite() ? it : it.skip)(
  'checks the IndoPak face on the IndoPak words of 2:3:6 to 2:4:4',
  () => {
    const {DatabaseSync} = require('node:sqlite');
    const db = new DatabaseSync(INDOPAK_WORDS_DB, {readOnly: true});
    const words = db
      .prepare(
        "SELECT text FROM words WHERE location IN ('2:3:6', '2:3:7', '2:3:8', '2:3:9', '2:4:1', '2:4:2', '2:4:3', '2:4:4') ORDER BY id",
      )
      .all()
      .map((row: {text: string}) => row.text);
    db.close();

    const text = probe.probeTextOf('DigitalKhattIndoPak');
    expect(words).toHaveLength(8);
    expect(text.line).toBe(words.join(' '));
    expect(text.word).toBe(words[5]);
    // The Uthmani families keep their own line.
    expect(probe.probeTextOf('DigitalKhattV2').line).not.toBe(text.line);
  },
);
