// @ai-generated
/**
 * Whether this build's Skia draws a line of the stock layout right
 * (dkStockLayout.ts, stockLine.ts).
 *
 * The stock layout rests on behaviour of SkParagraph that none of its
 * interfaces promises. It is checked here, for each family, on one line of
 * the text that family draws, a line that holds a verse number:
 *  1. a RIGHT-TO-LEFT OVERRIDE takes no room;
 *  2. the line's width follows its font size (a line is justified at
 *     FONTSIZE and drawn at the screen's size, with no fit pass after);
 *  3. cut into blocks, the line is as wide as set in one block;
 *  4. `wordSpacing` on a space and on the word before it widens each gap by
 *     exactly its px, the gaps beside the verse number included (without the
 *     override a second run begins there, and the gaps at a run's ends take
 *     no spacing).
 * 3 and 4 are checked on the line as stockLine.ts builds it, cut both ways a
 * drawn line is: a block a letter (the finest cut, as where every letter has
 * another colour than the one before it) and a block a word.
 * MushafPreloadService runs it once on the loaded fonts, before a page can
 * draw. A family whose check fails, or where Skia throws, keeps the older
 * layout (setStockDrawingSupported), and the failure is reported; the other
 * families are set the stock way all the same.
 */
import * as Sentry from '@sentry/react-native';
import {
  Skia,
  TextDirection,
  TextHeightBehavior,
  type SkParagraph,
  type SkTypefaceFontProvider,
} from '@shopify/react-native-skia';
import {
  FONTSIZE,
  quranTextService,
  SPACEWIDTH,
} from '@/services/mushaf/QuranTextService';
import {
  INDOPAK_FAMILY,
  RLO,
  stockFamilies,
} from '@/services/mushaf/dkStockLayout';
import {buildStockParagraph} from './stockLine';

/** 2:3 and the start of 2:4, as page 2 sets them: a verse number between
 *  words, and a pair of words the font sets closer than a space apart. */
const PROBE_LINE =
  'وَمِمَّا رَزَقْنَٰهُمْ يُنفِقُونَ ۝٣ وَٱلَّذِينَ يُؤْمِنُونَ بِمَآ أُنزِلَ';
/** One word of it. */
const PROBE_WORD = 'يُؤْمِنُونَ';

/**
 * The same words in DigitalKhatt's IndoPak text (dk_words_indopak.db, slots
 * 2:3:6 to 2:4:4), as escapes: the text has a shadda before a fatha, and
 * combining grapheme joiners around a hamza and a madda, which an editor that
 * normalises Unicode would change. The space after its verse number follows
 * a pause mark, so it is a space between words.
 */
const INDOPAK_PROBE_WORDS = [
  '\u0648\u064e\u0645\u0650\u0645\u0651\u064e\u0627',
  '\u0631\u064e\u0632\u064e\u0642\u0652\u0646\u0670\u0647\u064f\u0645\u0652',
  '\u064a\u064f\u0646\u0652\u0641\u0650\u0642\u064f\u0648\u0652\u0646\u064e',
  '\u06dd\u0663\u06d9',
  '\u0648\u064e\u0627\u0644\u0651\u064e\u0630\u0650\u064a\u0652\u0646\u064e',
  '\u064a\u064f\u0648\u034f\u0654\u034f\u0652\u0645\u0650\u0646\u064f\u0648\u0652\u0646\u064e',
  '\u0628\u0650\u0645\u064e\u0627\u034f\u0653',
  '\u0627\u064f\u0646\u0652\u0632\u0650\u0644\u064e',
];

/** The line a family is checked on, and one word of it. */
export interface ProbeText {
  line: string;
  word: string;
}

const MADANI_PROBE: ProbeText = {line: PROBE_LINE, word: PROBE_WORD};
const INDOPAK_PROBE: ProbeText = {
  line: INDOPAK_PROBE_WORDS.join(' '),
  word: INDOPAK_PROBE_WORDS[5],
};

/** The text `fontFamily` is checked on: the text it draws. */
export function probeTextOf(fontFamily: string): ProbeText {
  return fontFamily === INDOPAK_FAMILY ? INDOPAK_PROBE : MADANI_PROBE;
}

/** Px per em the line is drawn at here: about a phone's text size in
 *  landscape, or a tablet's. A phone in portrait draws at about 20 to 25
 *  (dkPageGeometry). */
const DRAW_SIZE = 40;
/** The gap widths checked, in font units: SPACEWIDTH is the font's own
 *  space, whatever its width (stockLine.ts). */
const SIMPLE_SPACING = 187.5;
const AYA_SPACING = 262.25;
/** Px a width may be off by. A width that fails is off by a whole gap, a
 *  glyph's width, or the rounding of every advance: far more. */
export const PROBE_TOLERANCE = 0.1;
/** Px the paragraphs are laid out in: wider than the line at FONTSIZE. */
const LAYOUT_WIDTH = 64 * FONTSIZE;

function widthOf(paragraph: SkParagraph): number {
  const width = paragraph.getLongestLine();
  paragraph.dispose();
  return width;
}

/** Width of `text` set in one block at `fontSize`. */
function textWidth(
  fontMgr: SkTypefaceFontProvider,
  fontFamily: string,
  text: string,
  fontSize: number,
): number {
  const builder = Skia.ParagraphBuilder.Make(
    {
      textHeightBehavior: TextHeightBehavior.DisableAll,
      textDirection: TextDirection.RTL,
    },
    fontMgr,
  );
  builder.pushStyle({fontFamilies: [fontFamily], fontSize});
  builder.addText(text);
  builder.pop();
  const paragraph = builder.build();
  paragraph.layout(LAYOUT_WIDTH);
  return widthOf(paragraph);
}

/** How a checked line is cut into blocks: a block a letter, or a block a
 *  word (stockLine.ts cuts a drawn line at its colours and its lengthened
 *  letters, so anywhere from the one to the other). */
export type StockLineCut = 'letters' | 'words';

/** A check that failed: its name, the two widths that should agree, and for
 *  a check of the built line how that line was cut. */
export interface StockDrawingFailure {
  check: 'override' | 'size' | 'blocks' | 'gaps';
  cut?: StockLineCut;
  expected: number;
  measured: number;
}

/**
 * Checks the stock drawing of `fontFamily` on this Skia. Returns the first
 * check that fails, or null when a stock line is drawn right. Throws what
 * Skia throws.
 */
export function checkStockDrawing(
  fontMgr: SkTypefaceFontProvider,
  fontFamily: string,
): StockDrawingFailure | null {
  const failure = (
    check: StockDrawingFailure['check'],
    expected: number,
    measured: number,
    cut?: StockLineCut,
  ): StockDrawingFailure | null => {
    if (Math.abs(expected - measured) <= PROBE_TOLERANCE) return null;
    return cut ? {check, cut, expected, measured} : {check, expected, measured};
  };
  const scale = DRAW_SIZE / FONTSIZE;
  const probeText = probeTextOf(fontFamily);
  const line = quranTextService.stockLineOf(probeText.line, fontFamily);

  // 1. The override takes no room.
  const word = textWidth(fontMgr, fontFamily, probeText.word, DRAW_SIZE);
  const overridden = textWidth(
    fontMgr,
    fontFamily,
    RLO + probeText.word,
    DRAW_SIZE,
  );
  // 2. The width follows the size.
  const atFontSize = textWidth(fontMgr, fontFamily, RLO + line.text, FONTSIZE);
  const atDrawSize = textWidth(fontMgr, fontFamily, RLO + line.text, DRAW_SIZE);
  // 3 and 4. The line as SkiaLine draws it, at the font's own gaps and at
  // wider ones. buildStockParagraph ends a block where the colour changes:
  // with every other letter marked as coloured apart (in the same ink, which
  // is nothing to a width) the line is a block a letter, and without, a
  // block a word.
  const ink = Skia.Color('black');
  const everyOtherLetter = (sourceIndex: number) =>
    sourceIndex % 2 === 0 ? ink : undefined;
  const drawn = (
    simpleSpacing: number,
    ayaSpacing: number,
    cut: StockLineCut,
  ) =>
    widthOf(
      buildStockParagraph({
        line,
        justification: {fontFeatures: new Map(), simpleSpacing, ayaSpacing},
        fontMgr,
        fontFamily,
        fontSize: DRAW_SIZE,
        color: ink,
        colorAt: cut === 'letters' ? everyOtherLetter : undefined,
        layoutWidth: LAYOUT_WIDTH,
      }),
    );
  const gapsWidth =
    scale *
    ((SIMPLE_SPACING - SPACEWIDTH) * line.info.simpleSpaceIndexes.length +
      (AYA_SPACING - SPACEWIDTH) * line.info.ayaSpaceIndexes.length);
  const builtLine = (cut: StockLineCut) => {
    const plain = drawn(SPACEWIDTH, SPACEWIDTH, cut);
    const spaced = drawn(SIMPLE_SPACING, AYA_SPACING, cut);
    return (
      failure('blocks', atDrawSize, plain, cut) ??
      failure('gaps', plain + gapsWidth, spaced, cut)
    );
  };

  return (
    failure('override', word, overridden) ??
    failure('size', atFontSize * scale, atDrawSize) ??
    builtLine('letters') ??
    builtLine('words')
  );
}

/**
 * The families of the stock layout this Skia draws right, each checked on
 * its own text. A failure is reported once a font load, for each family that
 * fails: a warning, and a Sentry message that names the family and the
 * check, so a build whose Skia changed is seen. Never throws: the fonts it is
 * run on must load whatever it finds.
 */
export function probeStockDrawing(
  fontMgr: SkTypefaceFontProvider,
): readonly string[] {
  const drawnRight: string[] = [];
  for (const fontFamily of stockFamilies()) {
    let failure: StockDrawingFailure | null = null;
    let error: unknown;
    try {
      failure = checkStockDrawing(fontMgr, fontFamily);
    } catch (thrown) {
      error = thrown ?? new Error('Stock drawing check threw');
    }
    if (!failure && error === undefined) {
      drawnRight.push(fontFamily);
      continue;
    }
    try {
      console.warn(
        `[StockDrawingProbe] ${fontFamily} keeps the older layout:`,
        failure ?? error,
      );
      Sentry.captureMessage('stock-drawing-unsupported', {
        level: 'warning',
        extra: {
          fontFamily,
          ...(failure ?? {error: String(error)}),
        },
      });
    } catch {
      // A report that cannot be made changes nothing: the older layout is
      // kept all the same.
    }
  }
  return drawnRight;
}
