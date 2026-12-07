// @ai-generated
/**
 * The paragraph of a line of the stock layout (services/mushaf/
 * dkStockLayout.ts): the whole line as one right-to-left run, each gap at its
 * justified width.
 *
 * One run. SkParagraph shapes neighbouring style blocks together while their
 * font and size agree, and a RIGHT-TO-LEFT OVERRIDE at the start keeps the
 * verse numbers (digits, which would run left to right) in the words' run.
 * Every block is at one size, so the font's spacing between particular words
 * applies, as it does where the line was justified (JustService measures a
 * stock line the same way). A block is as long as its style allows: a
 * lengthened letter is a block of its own, and so is a run of a word's
 * letters that share a colour and take no feature.
 *
 * The gaps. SkParagraph adds a block's `wordSpacing` after a space only when
 * both the space and the cluster drawn next to it carry one. In a
 * right-to-left run that cluster ends the word before the space, so the px a
 * gap gains are set on the space and on every block of the word before it.
 * (justifiedSpace.ts widens a space through its font size instead, which
 * shapes each word apart.)
 *
 * stockDrawingProbe.ts checks, where the fonts load, that this build's Skia
 * sets a line built here as the layout expects.
 */
import {
  Skia,
  TextDirection,
  TextHeightBehavior,
  type SkColor,
  type SkPaint,
  type SkParagraph,
  type SkTextFontFeatures,
  type SkTextStyle,
  type SkTypefaceFontProvider,
} from '@shopify/react-native-skia';
import type {JustResultByLine} from '@/services/mushaf/JustificationService';
import {
  FONTSIZE,
  SPACEWIDTH,
  SpaceType,
  type StockLine,
} from '@/services/mushaf/QuranTextService';
import {
  RLO,
  STOCK_BASMALA_SIZE,
  toSourceIndex,
  toStockIndex,
} from '@/services/mushaf/dkStockLayout';
import {createTextStrokePaint} from '@/utils/skiaTextWeight';
import {justifiedLineStrut} from './justifiedSpace';

/** Characters a stock paragraph holds before the line's text: the override. */
const PARAGRAPH_PREFIX = RLO.length;

/** Index in a stock line's paragraph of the character at `sourceIndex` of
 *  the line text (the text every overlay indexes into). */
export function stockParagraphIndex(
  line: Pick<StockLine, 'insertedSpaces'>,
  sourceIndex: number,
): number {
  return toStockIndex(line.insertedSpaces, sourceIndex) + PARAGRAPH_PREFIX;
}

/** Index in the line text of the character at `paragraphIndex` of a stock
 *  line's paragraph (what a hit test on the paragraph returns). */
export function stockSourceIndex(
  line: Pick<StockLine, 'insertedSpaces'>,
  paragraphIndex: number,
): number {
  return toSourceIndex(
    line.insertedSpaces,
    Math.max(0, paragraphIndex - PARAGRAPH_PREFIX),
  );
}

/**
 * How a touch on a line's paragraph is read when the paragraph is not the
 * line text drawn as it is: a stock line's paragraph holds its stock text
 * after the override, and is drawn narrowed sideways.
 */
export interface ParagraphHitInfo {
  /** The factor the paragraph is drawn narrowed by, sideways, from the x it
   *  is placed at. */
  xScale: number;
  /** Index in the line text of the character at an index of the paragraph. */
  charIndexOf: (paragraphIndex: number) => number;
}

/** The range of a stock line's first word in its paragraph: [start, end). */
export function stockFirstWordRange(
  line: Pick<StockLine, 'info'>,
): [number, number] | null {
  const firstWord = line.info.wordInfos[0];
  if (!firstWord) return null;
  return [
    firstWord.startIndex + PARAGRAPH_PREFIX,
    firstWord.endIndex + 1 + PARAGRAPH_PREFIX,
  ];
}

/** The size, line box and whole-line features a stock line is set with. */
export interface StockLineSetting {
  /** Px per em of the line's characters. */
  fontSize: number;
  /** Px per em of the line box (the strut). */
  lineBoxSize: number;
  /** Features of the whole line. */
  lineFeatures?: SkTextFontFeatures[];
}

/**
 * How a stock line is set on a page whose text is `fontSize` px per em: a
 * basmala line is the font's own form of the basmala, smaller than the text,
 * unless the layout gives it a width of its own; any other line is plain text
 * at the text size. Every line keeps the text's line box, so a basmala stands
 * on the same baseline as a line of text in its place.
 * `lineType` and `lineWidthRatio`: QuranTextService.getLineInfo's (2 is a
 * basmala line).
 */
export function stockLineSetting(
  lineType: number,
  fontSize: number,
  lineWidthRatio = 1,
): StockLineSetting {
  // A basmala the layout sets on a width of its own (IndoPak 2:2) is set as
  // text, like the reference on pages 1-2; any other is the font's form of it.
  return lineType === 2 && lineWidthRatio === 1
    ? {
        fontSize: fontSize * STOCK_BASMALA_SIZE,
        lineBoxSize: fontSize,
        lineFeatures: [{name: 'basm', value: 1}],
      }
    : {fontSize, lineBoxSize: fontSize};
}

/**
 * The width a stock line's paragraph is laid out in, on a page `pageWidth`
 * wide: room for any line, and a whole number, because SkParagraph lays out
 * in the floor of the width it is given and a right-to-left line ends there.
 */
export function stockLayoutWidth(pageWidth: number): number {
  return Math.ceil(pageWidth * 2);
}

/**
 * The x a stock line's paragraph is placed at. The paragraph is laid out
 * `layoutWidth` wide (stockLayoutWidth), so its line ends at that x, and it
 * is drawn narrowed by `xScale` from the x it is placed at. The drawn line
 * sits in the middle of a page `pageWidth` wide: a justified line fills its
 * box there, and a line that misses its width by a little, or is set at its
 * natural width (a basmala), is centred in it.
 */
export function stockLineX(
  pageWidth: number,
  layoutWidth: number,
  lineWidth: number,
  xScale: number,
): number {
  return (pageWidth + lineWidth * xScale) / 2 - layoutWidth * xScale;
}

export interface StockParagraphOptions {
  line: StockLine;
  /** The line's justification: its spacings in font units, its font
   *  features by index in the stock text. */
  justification: Pick<
    JustResultByLine,
    'fontFeatures' | 'simpleSpacing' | 'ayaSpacing'
  >;
  fontMgr: SkTypefaceFontProvider;
  fontFamily: string;
  /** Px per em of every character of the line. */
  fontSize: number;
  /** Px per em of the line box, where it is not the characters' (a basmala
   *  keeps the text's line box: stockLineSetting). */
  lineBoxSize?: number;
  color: SkColor;
  /** Features of the whole line (a basmala's own form). */
  lineFeatures?: SkTextFontFeatures[];
  /** Another colour for the character at an index of the line text. */
  colorAt?: (sourceIndex: number) => SkColor | undefined;
  /** Above 0: the text is stroked this wide in its colours (the weight
   *  layer drawn under the filled text). */
  strokeWidth?: number;
  /** Width the paragraph is laid out in (stockLayoutWidth). */
  layoutWidth: number;
}

/** Whether two colours of a line's characters are the same colour (a colour
 *  is made anew each time it is asked for, so they are compared by value). */
function sameColor(a: SkColor | undefined, b: SkColor | undefined): boolean {
  if (a === b) return true;
  if (!a || !b || a.length !== b.length) return false;
  for (let i = 0; i < a.length; i++) {
    if (a[i] !== b[i]) return false;
  }
  return true;
}

/** Builds and lays out the paragraph of a stock line. */
export function buildStockParagraph({
  line,
  justification,
  fontMgr,
  fontFamily,
  fontSize,
  lineBoxSize = fontSize,
  color,
  lineFeatures,
  colorAt,
  strokeWidth = 0,
  layoutWidth,
}: StockParagraphOptions): SkParagraph {
  const paragraphBuilder = Skia.ParagraphBuilder.Make(
    {
      textHeightBehavior: TextHeightBehavior.DisableAll,
      textDirection: TextDirection.RTL,
      strutStyle: justifiedLineStrut(fontFamily, lineBoxSize),
    },
    fontMgr,
  );
  const lineStyle: SkTextStyle = {
    color,
    fontFamilies: [fontFamily],
    fontSize,
  };
  if (lineFeatures) lineStyle.fontFeatures = lineFeatures;

  // The weight layer strokes every block in its colour: one paint a colour.
  const strokePaints = new Map<string, SkPaint | undefined>();
  const strokePaintOf = (styleColor: SkColor) => {
    const key = String(styleColor);
    if (!strokePaints.has(key)) {
      strokePaints.set(key, createTextStrokePaint(styleColor, strokeWidth));
    }
    return strokePaints.get(key);
  };
  const addBlock = (text: string, style: SkTextStyle, styleColor: SkColor) => {
    const strokePaint = strokeWidth > 0 ? strokePaintOf(styleColor) : undefined;
    if (strokePaint) {
      paragraphBuilder.pushStyle(style, strokePaint);
    } else {
      paragraphBuilder.pushStyle(style);
    }
    paragraphBuilder.addText(text);
    paragraphBuilder.pop();
  };

  addBlock(RLO, lineStyle, color);

  const {text, info, insertedSpaces} = line;
  for (const wordInfo of info.wordInfos) {
    const spaceType = info.spaces.get(wordInfo.endIndex + 1);
    // Px the gap after this word gains over the font's own space.
    let gapExtra = 0;
    if (spaceType !== undefined) {
      const spacing =
        spaceType === SpaceType.Aya
          ? justification.ayaSpacing
          : justification.simpleSpacing;
      const kern = info.spaceKerns?.get(wordInfo.endIndex + 1) ?? 0;
      gapExtra = ((spacing - kern - SPACEWIDTH) * fontSize) / FONTSIZE;
    }
    const wordStyle: SkTextStyle =
      gapExtra !== 0 ? {...lineStyle, wordSpacing: gapExtra} : lineStyle;

    // Neighbouring characters of one colour that take no feature of their
    // own go in as one block: they are set the same in one block or in
    // several, and each block costs a style and, in the weight layer, a
    // stroke.
    let run = '';
    let runColor: SkColor | undefined;
    const addRun = () => {
      if (run === '') return;
      addBlock(
        run,
        runColor ? {...wordStyle, color: runColor} : wordStyle,
        runColor ?? color,
      );
      run = '';
    };
    for (let i = wordInfo.startIndex; i <= wordInfo.endIndex; i++) {
      const features = justification.fontFeatures.get(i);
      const charColor = colorAt?.(toSourceIndex(insertedSpaces, i));
      if (text.charAt(i) === ' ') {
        // A space inside a word (QuranTextService.analyzeLine) keeps the
        // font's width: the word's style would widen it by the gap's extra.
        addRun();
        runColor = undefined;
        addBlock(' ', lineStyle, color);
        continue;
      }
      if (features) {
        addRun();
        const charStyle: SkTextStyle = {
          ...wordStyle,
          fontFeatures: lineFeatures
            ? [...lineFeatures, ...features]
            : features,
        };
        if (charColor) charStyle.color = charColor;
        addBlock(text.charAt(i), charStyle, charColor ?? color);
        continue;
      }
      if (!sameColor(runColor, charColor)) addRun();
      runColor = charColor;
      run += text.charAt(i);
    }
    addRun();

    if (spaceType !== undefined) addBlock(' ', wordStyle, color);
  }

  const paragraph = paragraphBuilder.build();
  paragraph.layout(layoutWidth);
  return paragraph;
}
