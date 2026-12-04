// @ai-generated
/**
 * The stock DigitalKhatt layout of a 15-line page (Madani, and IndoPak's own).
 *
 * DigitalKhatt's reference renderer (digitalkhatt.org) sets a full line of
 * the New Madina typeface on 16,400 font units, shapes it as one
 * right-to-left run, and narrows an overfull line sideways. Bayaan's older
 * layout sets the same line on 18,000 units, so its letters are smaller on
 * the line and need far more lengthening to fill it.
 *
 * A font family listed here is set the stock way, once this build's Skia has
 * been seen to draw such a line right in that family
 * (setStockDrawingSupported). What that changes:
 *  - the line holds STOCK_LINE_UNITS (dkPageGeometry.ts);
 *  - a line the width table of its line layout names takes that width
 *    (stockLineWidthRatio: STOCK_LINE_WIDTHS, STOCK_LINE_WIDTHS_1441 or
 *    INDOPAK_LINE_WIDTHS);
 *  - a rub' el hizb mark is followed by a space (stockLineText);
 *  - JustificationService follows the reference justifier (space limits, an
 *    overfull line narrowed through `xScale`, no `bism` form on 1:1, and
 *    for IndoPak the reference's IndoPak rules);
 *  - SkiaLine draws the line as one run (stockLine.ts).
 *
 * This module holds only numbers and text rules: no Skia and no data service,
 * so QuranTextService and JustificationService can both import it.
 */
import type {MushafLineLayout} from './mushafLineLayout';

/** Font units a full line holds (the reference's text width). */
export const STOCK_LINE_UNITS = 16400;

/** A basmala line's size, as a share of the text size. */
export const STOCK_BASMALA_SIZE = 0.9;

/**
 * The least line distance the letters are sized for, in em: on a page whose
 * lines are closer than this to each other at the full stock size, the letters
 * (and with them the text column) are sized down to it. DigitalKhatt's own
 * tooling sets its pages with 1,683 units between baselines.
 */
export const STOCK_MIN_LINE_PITCH = 1.683;

/** RIGHT-TO-LEFT OVERRIDE: first in a stock line's paragraph, so SkParagraph
 *  shapes the whole line, verse numbers included, as one right-to-left run. */
export const RLO = '\u202e';

/** ARABIC START OF RUB EL HIZB. */
const RUB_EL_HIZB = '۞';

/** The family of renderer dk_indopak's pages: DigitalKhatt's IndoPak text in
 *  its IndoPak typeface (DigitalKhattDataService.pageText). */
export const INDOPAK_FAMILY = 'DigitalKhattIndoPak';

/**
 * The least line distance, in em, the IndoPak text's letters are sized for.
 * Its marks reach further below a line than the New Madina text's. Of the 82
 * surah headers with a line above them on their page, the marks under that
 * line reached the header's frame, at STOCK_MIN_LINE_PITCH, at 58 on a
 * 375 × 667 pt phone (the Madani 1421 text: 38), at 36 on a 360 × 740 pt
 * phone and at 28 in the vertical view of a 393 × 852 pt phone; at this
 * distance, at 35, 4 and 4.
 */
export const INDOPAK_MIN_LINE_PITCH = 1.8;

/** The least line distance, in em, a family's letters are sized for
 *  (dkPageGeometry's `minLinePitch`). */
export function stockMinLinePitch(fontFamily: string | undefined): number {
  return fontFamily === INDOPAK_FAMILY
    ? INDOPAK_MIN_LINE_PITCH
    : STOCK_MIN_LINE_PITCH;
}

/**
 * The families set the stock way. A family is what a page is drawn in, so
 * this takes in every rewayah of Madani 1421 and of Madani 1441 (the same
 * family on the 1441H print's lines; no rewayah has a family of its own) and
 * the pages Mushaf 1440 draws in this family: those of a rewayah other than
 * Hafs (getDkFontFamily); and IndoPak, the pages of renderer dk_indopak, set
 * on the lines lineLayoutFor gives dk_indopak.
 */
const STOCK_FAMILIES: readonly string[] = ['DigitalKhattV2', INDOPAK_FAMILY];

/** The families this build's Skia was seen to draw right. */
let supportedFamilies: readonly string[] = [];

/** The font families the stock layout is meant for. */
export function stockFamilies(): readonly string[] {
  return STOCK_FAMILIES;
}

/**
 * Whether this build's Skia draws a stock line right (stockDrawingProbe.ts).
 * Off until MushafPreloadService has checked it on the loaded fonts, which is
 * before a page can draw; while it is off, every family keeps the older
 * layout. `supported`: true or false for every family, or the families
 * that were seen to draw right (each is checked in its own text).
 */
export function setStockDrawingSupported(
  supported: boolean | readonly string[],
): void {
  if (typeof supported === 'boolean') {
    supportedFamilies = supported ? STOCK_FAMILIES : [];
  } else {
    supportedFamilies = STOCK_FAMILIES.filter(family =>
      supported.includes(family),
    );
  }
}

/** Whether a font family is set the stock way now. */
export function usesStockLayout(fontFamily: string | undefined): boolean {
  return fontFamily !== undefined && supportedFamilies.includes(fontFamily);
}

/**
 * Width of the lines the layout centres, as a share of the full line. Key:
 * "page:line", both 1-indexed. These are the 30 centred ayah lines of the
 * 15-line layout (pages 1 and 2, and a surah's last line where it ends
 * short). The widths were measured, to a hundredth of the line, on an
 * existing rendering of this layout in the same typeface; digitalkhatt.org's
 * own table differs on most of them, and no rule from the lines' natural
 * widths gives these. That rendering is of the Hafs text: another rewayah's
 * text on such a line can be a little wider than its width, and is then
 * narrowed like any overfull line. A page takes the widths of the lines it
 * is set on: the IndoPak text on these lines takes these, and IndoPak's own
 * lines take their own table (INDOPAK_LINE_WIDTHS), in either family.
 */
const STOCK_LINE_WIDTHS: Readonly<Record<string, number>> = {
  '1:2': 0.61,
  '1:3': 0.81,
  '1:4': 0.9,
  '1:5': 0.9,
  '1:6': 0.9,
  '1:7': 0.77,
  '1:8': 0.46,
  '2:3': 0.84,
  '2:4': 0.9,
  '2:5': 0.9,
  '2:6': 0.9,
  '2:7': 0.79,
  '2:8': 0.45,
  '255:2': 0.74,
  '528:9': 0.52,
  '534:6': 0.7,
  '545:6': 0.72,
  '586:1': 0.8,
  '593:2': 0.77,
  '594:5': 0.65,
  '600:10': 0.71,
  '602:5': 0.6,
  '602:11': 0.86,
  '602:15': 0.49,
  '603:10': 0.58,
  '603:15': 0.56,
  '604:4': 0.52,
  '604:9': 0.51,
  '604:14': 0.6,
  '604:15': 0.45,
};

/**
 * The same widths for the lines of the 1441H print (Madani 1441), which
 * centres the same 30 lines. 27 hold the same words as in the 1421H layout
 * and keep their widths. The other three begin one word later: the 1421H
 * line opens with the end mark of the verse before (۝٦١, ۝٩, ۝٥), which the
 * 1441H print sets at the end of the line above. No rendering of these lines
 * in this typeface exists to measure, so their widths are derived: each is
 * the width of the line's words set with the spaces of the 1421H line at its
 * width, unnarrowed, to a hundredth; that is the 1421H line less the mark and
 * the space after it. The print bears them out to within two hundredths: its
 * own widths of these lines (0.5194, 0.7131 and 0.8494 of a full line of the
 * page), times 0.924, the middle ratio of a stock width to the print width
 * over the 14 centred lines after page 2 whose words did not move (the upper
 * of the two middle values; they run from 0.869 to 0.971), give 0.480, 0.659
 * and 0.785. With every print width taken to three decimals, as first
 * reported, these lines are 0.519, 0.713 and 0.849, the ratio is 0.9236, and
 * they give 0.479, 0.659 and 0.784: only the rounding of the inputs differs.
 */
const STOCK_LINE_WIDTHS_1441: Readonly<Record<string, number>> = {
  ...STOCK_LINE_WIDTHS,
  '528:9': 0.48,
  '600:10': 0.64,
  '602:11': 0.79,
};

type LineWidths = Readonly<Record<string, number>>;

/** IndoPak's widths (gen-mushaf-tables-indopak.mjs), loaded on first use. */
export function indopakLineWidths(): LineWidths {
  return (
    require('./mushafTablesIndoPak.generated') as typeof import('./mushafTablesIndoPak.generated')
  ).INDOPAK_LINE_WIDTHS;
}

const STOCK_WIDTHS: Readonly<Record<MushafLineLayout, () => LineWidths>> = {
  '1421': () => STOCK_LINE_WIDTHS,
  '1441': () => STOCK_LINE_WIDTHS_1441,
  // IndoPak's lines have one table, the reference's, in any family.
  indopak: indopakLineWidths,
};

/** A stock line's width as a share of the full line: 1 unless the table of
 *  its line layout names it. `lineNumber` is the layout's own, 1-indexed. */
export function stockLineWidthRatio(
  pageNumber: number,
  lineNumber: number,
  layout: MushafLineLayout = '1421',
): number {
  return STOCK_WIDTHS[layout]()[`${pageNumber}:${lineNumber}`] ?? 1;
}

/** A line's text as the stock layout sets it. */
export interface StockLineText {
  text: string;
  /** Indexes in `text` of the spaces added after a rub' el hizb mark,
   *  ascending. Empty for nearly every line. */
  insertedSpaces: readonly number[];
}

const NO_INSERTED_SPACES: readonly number[] = [];

/**
 * The text of a line as the stock layout sets it: a rub' el hizb mark is
 * followed by a space (the words data joins the mark to the word it opens).
 * The justifier stretches that space like the one beside a verse number
 * (QuranTextService.getStockLine).
 */
export function stockLineText(lineText: string): StockLineText {
  if (!lineText.includes(RUB_EL_HIZB)) {
    return {text: lineText, insertedSpaces: NO_INSERTED_SPACES};
  }
  let text = '';
  const insertedSpaces: number[] = [];
  for (let i = 0; i < lineText.length; i++) {
    const char = lineText.charAt(i);
    text += char;
    if (
      char === RUB_EL_HIZB &&
      i < lineText.length - 1 &&
      lineText.charAt(i + 1) !== ' '
    ) {
      insertedSpaces.push(text.length);
      text += ' ';
    }
  }
  return {text, insertedSpaces};
}

/** Whether the space at `index` of a stock text follows a rub' el hizb mark. */
export function followsRubElHizb(text: string, index: number): boolean {
  return index > 0 && text.charAt(index - 1) === RUB_EL_HIZB;
}

/**
 * Index in the stock text of the character at `sourceIndex` of the line text
 * it was made from. The j-th added space follows the mark that sits at source
 * index `insertedSpaces[j] - j - 1`.
 */
export function toStockIndex(
  insertedSpaces: readonly number[],
  sourceIndex: number,
): number {
  let shift = 0;
  while (
    shift < insertedSpaces.length &&
    insertedSpaces[shift] - shift - 1 < sourceIndex
  ) {
    shift++;
  }
  return sourceIndex + shift;
}

/**
 * Index in the line text of the character at `stockIndex` of its stock text.
 * An added space gives the mark before it: both belong to the same word of
 * the line text.
 */
export function toSourceIndex(
  insertedSpaces: readonly number[],
  stockIndex: number,
): number {
  let shift = 0;
  while (shift < insertedSpaces.length && insertedSpaces[shift] <= stockIndex) {
    shift++;
  }
  return stockIndex - shift;
}
