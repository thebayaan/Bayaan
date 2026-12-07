// @ai-generated
/**
 * Where the text column of a DigitalKhatt page sits in its content width, and
 * how large its letters are. One place for the paged view (SkiaPage) and the
 * vertical view (continuousRenderConstants.ts), so the size a page is
 * justified for is always the size it is drawn at. MushafPageIcon, which no
 * screen renders, follows it too.
 */
import {FONTSIZE, MARGIN, PAGE_WIDTH} from './QuranTextService';
import {STOCK_LINE_UNITS, STOCK_MIN_LINE_PITCH} from './dkStockLayout';

export interface DkPageGeometry {
  /** Px per unit of the 17,000-unit page the margins are given on. */
  scale: number;
  /** Px from each edge of the content to the text column. */
  margin: number;
  /** Px width of a full text line. */
  lineWidth: number;
  /** Px per em of the text. */
  fontSize: number;
  /** `fontSize / lineWidth`: what JustService justifies a page for, and part
   *  of the key its layouts are cached under. */
  fontSizeLineWidthRatio: number;
}

/**
 * Geometry of a page `contentWidth` px wide. `stockLayout`: whether the
 * family drawn is set the stock way (`usesStockLayout(fontFamily)`).
 *
 * The older layout: margins of 400 units on a page of 17,000, and a line of
 * 18,000 font units between them.
 *
 * The stock layout (dkStockLayout.ts): the same column, holding
 * STOCK_LINE_UNITS, so the letters are about a tenth larger. `linePitch` (px
 * from one line to the next) keeps them from outgrowing the page's lines:
 * where the pitch is under `minLinePitch` em at that size (the family's
 * `stockMinLinePitch`: STOCK_MIN_LINE_PITCH, or more for IndoPak), the
 * letters are sized down to it, though never under the older layout's size,
 * and the column narrows with them. A line always holds STOCK_LINE_UNITS,
 * whatever the screen, so one justification of a page serves every screen.
 */
export function dkPageGeometry(
  contentWidth: number,
  stockLayout: boolean,
  linePitch?: number,
  minLinePitch: number = STOCK_MIN_LINE_PITCH,
): DkPageGeometry {
  const scale = contentWidth / PAGE_WIDTH;
  const margin = MARGIN * scale;
  const lineWidth = contentWidth - 2 * margin;
  const fontSize = FONTSIZE * scale * 0.9;
  if (!stockLayout) {
    return {
      scale,
      margin,
      lineWidth,
      fontSize,
      fontSizeLineWidthRatio: fontSize / lineWidth,
    };
  }

  const fontSizeLineWidthRatio = FONTSIZE / STOCK_LINE_UNITS;
  const fullSize = lineWidth * fontSizeLineWidthRatio;
  const pitchSize =
    linePitch !== undefined && linePitch > 0
      ? Math.max(fontSize, linePitch / minLinePitch)
      : fullSize;
  if (pitchSize >= fullSize) {
    return {
      scale,
      margin,
      lineWidth,
      fontSize: fullSize,
      fontSizeLineWidthRatio,
    };
  }
  const columnWidth = pitchSize / fontSizeLineWidthRatio;
  return {
    scale,
    margin: (contentWidth - columnWidth) / 2,
    lineWidth: columnWidth,
    fontSize: pitchSize,
    fontSizeLineWidthRatio,
  };
}
