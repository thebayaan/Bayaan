import {
  Skia,
  TextAlign,
  TextDirection, // @ai
  TextHeightBehavior,
  type SkParagraph,
  type SkParagraphBuilder,
  type SkTextFontFeatures,
  type SkTextStyle,
  type SkTypefaceFontProvider,
} from '@shopify/react-native-skia';
import {
  quranTextService,
  FONTSIZE,
  SPACEWIDTH,
  type LineTextInfo,
  type WordInfo,
  type SubWordInfo,
} from './QuranTextService';
import {LruMap} from '@/utils/lruMap';
// @ai-start
import {
  INDOPAK_FAMILY,
  RLO,
  STOCK_LINE_UNITS,
  stockNarrowedLengthenings,
  usesStockLayout,
} from './dkStockLayout';
import type {MushafLineLayout} from './mushafLineLayout';
// @ai-end

const lineParStyle = {
  textAlign: TextAlign.Left,
  textHeightBehavior: TextHeightBehavior.DisableAll,
};

// @ai-start
// A stock line (dkStockLayout.ts) is measured the way it is drawn: as one
// right-to-left run.
const stockLineParStyle = {
  ...lineParStyle,
  textDirection: TextDirection.RTL,
};

// How far the reference justifier lets a space grow before it lengthens
// letters, in font units: a space by its own width, the space beside a verse
// number by twice that.
const STOCK_MAX_SPACE_STRETCH = SPACEWIDTH;
const STOCK_MAX_AYA_SPACE_STRETCH = 2 * SPACEWIDTH;
// @ai-end

// --- Exported types ---

export interface JustResultByLine {
  fontFeatures: Map<number, SkTextFontFeatures[]>;
  simpleSpacing: number;
  ayaSpacing: number;
  fontSizeRatio: number;
  // @ai-start
  /**
   * On a line of the stock layout only (dkStockLayout.ts): the factor the
   * drawn line is narrowed by, sideways, when its text is wider than the
   * line; 1 otherwise. Such a line's `fontFeatures` are keyed by index in its
   * stock text (QuranTextService.getStockLine), its spacings are in font
   * units, and its `fontSizeRatio` is 1.
   */
  xScale?: number;
  // @ai-end
}

// --- Internal enums ---

const enum AppliedResult {
  NoChange,
  Positive,
  Overflow,
  Forbidden,
}

const enum StretchType {
  None = 0,
  Beh = 1,
  FinaAscendant = 2,
  OtherKashidas = 3,
  Kaf = 4,
  SecondKashidaNotSameSubWord = 5,
  SecondKashidaSameSubWord = 6,
}

// --- Internal types ---

interface JustInfo {
  fontFeatures: Map<number, SkTextFontFeatures[]>;
  desiredWidth: number;
  textLineWidth: number;
  layoutResults: LayoutResult[];
}

interface LayoutResult {
  parWidth: number;
  appliedKashidas: Map<
    StretchType,
    [subWordIndex: number, characterIndexInSubWord: number]
  >;
}

interface AppliedFeature {
  feature: SkTextFontFeatures;
  calcNewValue?: (prev: number | undefined, curr: number) => number;
}

interface SubWordsMatch {
  subWordIndexes: number[];
  matches: RegExpMatchArray[][];
}

// --- Character sets (from upstream) ---

const dualJoinLetters = quranTextService.dualJoinLetters;
const rightNoJoinLetters = quranTextService.rightNoJoinLetters;
const finalAscendant = 'آادذٱأإكلهة';

// @ai-start
// --- The IndoPak rule set ---
// applySimpleJust of DigitalKhatt's reference justifier, from digitalkhatt.org
// (ClientApp/src/app/components/hbmedina/just.service.ts, commit 4213fab9;
// MIT License, Copyright (c) 2024 DigitalKhatt, see THIRD_PARTY_LICENSES.md).
// The reference lengthens the lines of its IndoPak mushaf with these rules,
// and those of its Madinah ones with applyExperimentalJust. Its letter sets
// are kept as they are: they hold an alef with madda above (U+0622) that
// QuranTextService's do not, and the IndoPak text has none.
const simpleRightNoJoin = 'آاٱأإدذرزوؤءة';
const simpleDualJoin = 'بتثجحخسشصضطظعغفقكلمنهيئى';
const rightKash = simpleDualJoin.replace(/[لك]/gu, '');
const leftChars = simpleDualJoin + simpleRightNoJoin.replace('ء', '');
const leftKashidaFina = leftChars.replace(/[وهصضطظ]/gu, '');
const leftKashidaMedi = leftKashidaFina.replace('ه', '');
const jhk = 'جحخ';
const altFinPat = '^.*([بتثفكنصضسشقيئى])$';
const finalKashidaEndWord = `^.*([${rightKash}][آاٱأإملهة])$`;
const finalKashida = `^.*([${rightKash}][دذآاٱأإملهة])$`;
const hahKashida = `^.*([${jhk}][${leftKashidaMedi}]).*$|^.*([${jhk}][هة])$`;
const behBehPat = '^.+([بتثنيسشصض][بتثنيم]).+$';
const rehPat = `.*([${rightKash}][رز])`;
const otherPat = `.*([${rightKash}](?:[ل]|[${leftKashidaMedi}]))`;
const kafPat = '^.*([ك].).*$';
/** A wider final form of a subword's last letter. */
const simpleAltFina = new RegExp(altFinPat, 'du');
/** A kashida after a hah, or before the ascendant that ends a word. */
const simpleHahFinaAscendant = new RegExp(
  `${hahKashida}|${finalKashidaEndWord}`,
  'du',
);
/** Every rule: group 1 is a wider final form, group 8 a kaf, and every other
 *  group a kashida. */
const simpleAnyRule = new RegExp(
  [
    altFinPat,
    hahKashida,
    finalKashida,
    behBehPat,
    rehPat,
    otherPat,
    kafPat,
  ].join('|'),
  'du',
);
const SIMPLE_KAF_GROUP = 8;
/** Levels the reference gives its IndoPak lines, of wider forms and of
 *  kashidas alike. */
const SIMPLE_JUST_LEVELS = 2;

const enum SimpleRuleKind {
  AltFina = 1,
  HahFinaAscendant = 2,
  Any = 3,
}

/** The one rule a word takes in the IndoPak rule set. */
interface SimpleRule {
  kind: SimpleRuleKind;
  subWordIndex: number;
  /** The group of the pattern that matched. */
  group: number;
  /** Index, among the subword's base letters, of the group's first letter. */
  baseIndex: number;
}

function simpleRuleOf(
  kind: SimpleRuleKind,
  subWordIndex: number,
  match: RegExpExecArray,
): SimpleRule | null {
  const indices = (
    match as RegExpExecArray & {indices?: ([number, number] | undefined)[]}
  ).indices;
  if (!indices) return null;
  // The reference takes the last group that took part; only one does.
  let group = 0;
  for (let index = 1; index < indices.length; index++) {
    if (indices[index]) group = index;
  }
  const range = indices[group];
  return group > 0 && range
    ? {kind, subWordIndex, group, baseIndex: range[0]}
    : null;
}

/**
 * The rule of a word, found as the reference finds it: a wider final form of
 * its last subword's last letter; else, unless the word ends in a yeh, a
 * kashida after a hah or before the ascendant that ends that subword; else
 * the first rule of the last subword that has one. Null for a word with none
 * (a verse number has no base letter).
 */
function simpleRuleOfWord(wordInfo: WordInfo): SimpleRule | null {
  if (!wordInfo.baseText.length) return null;
  const lastIndex = wordInfo.subwords.length - 1;
  const lastText = wordInfo.subwords[lastIndex].baseText;
  let match = simpleAltFina.exec(lastText);
  if (match) return simpleRuleOf(SimpleRuleKind.AltFina, lastIndex, match);
  if ('يئى'.includes(wordInfo.baseText.slice(-1))) return null;
  match = simpleHahFinaAscendant.exec(lastText);
  if (match) {
    return simpleRuleOf(SimpleRuleKind.HahFinaAscendant, lastIndex, match);
  }
  for (let subIndex = lastIndex; subIndex >= 0; subIndex--) {
    match = simpleAnyRule.exec(wordInfo.subwords[subIndex].baseText);
    if (match) return simpleRuleOf(SimpleRuleKind.Any, subIndex, match);
  }
  return null;
}
// @ai-end

// @ai-start
// Per-partition page-cache bound. A reader rarely keeps more than a handful of
// recently visited pages hot; the MMKV layer backs anything evicted, so a
// modest cap keeps the in-memory cache useful without growing toward a whole
// mushaf per rewayah/font/ratio partition.
// @ai-end
const MAX_CACHED_PAGES_PER_PARTITION = 50;

// --- JustService class ---

export class JustService {
  private lineText: string;
  private textStyle: SkTextStyle;
  private parInfiniteWidth: number;
  private lineWidth = 2000;
  private desiredWidth: number;
  private fontSize: number;
  private paraBuilder: SkParagraphBuilder;
  private ownsParaBuilder: boolean;
  private fontFamily: string;
  private stock: boolean; // @ai

  constructor(
    private pageNumber: number,
    private lineIndex: number,
    private lineTextInfo: LineTextInfo,
    private fontMgr: SkTypefaceFontProvider,
    private fontSizeLineWidthRatio: number,
    private lineWidthRatio: number,
    pParBuilder?: SkParagraphBuilder,
    fontFamily: string = 'DigitalKhatt',
  ) {
    this.fontFamily = fontFamily;
    this.desiredWidth = lineWidthRatio * this.lineWidth;
    this.lineText = quranTextService.getLineText(pageNumber, lineIndex);
    this.parInfiniteWidth = 1.5 * this.desiredWidth;
    this.fontSize = this.fontSizeLineWidthRatio * this.lineWidth;
    // @ai-start
    this.stock = usesStockLayout(fontFamily);
    if (this.stock) {
      // A stock line holds STOCK_LINE_UNITS whatever ratio the caller draws
      // at (one layout of a page serves every screen, and the stored one
      // names no ratio). It is measured at one px a font unit, so the
      // paragraph's widths are the font's own whole units: the numbers the
      // reference justifier compares. Its text is the stock text.
      this.lineWidth = STOCK_LINE_UNITS;
      this.desiredWidth = Math.round(lineWidthRatio * this.lineWidth);
      this.lineText = quranTextService.getStockLine(
        pageNumber,
        lineIndex,
        fontFamily,
      ).text;
      this.parInfiniteWidth = 2 * this.lineWidth;
      this.fontSize = FONTSIZE;
    }
    // @ai-end

    this.textStyle = {
      fontFamilies: [fontFamily],
      fontSize: this.fontSize,
    };

    if (pParBuilder) {
      this.paraBuilder = pParBuilder;
      this.ownsParaBuilder = false;
    } else {
      this.paraBuilder = Skia.ParagraphBuilder.Make(
        this.stock ? stockLineParStyle : lineParStyle, // @ai
        this.fontMgr,
      );
      this.ownsParaBuilder = true;
    }
  }

  justifyLine(): JustResultByLine {
    try {
      return this.justifyLineInternal();
    } finally {
      if (this.ownsParaBuilder) {
        this.paraBuilder?.dispose?.();
      }
    }
  }

  private justifyLineInternal(): JustResultByLine {
    if (this.stock) return this.justifyStockLine(); // @ai
    const desiredWidth = this.desiredWidth;
    const scale = this.fontSize / FONTSIZE;
    const defaultSpaceWidth = SPACEWIDTH * scale;
    const lineTextInfo = this.lineTextInfo;

    const totalSpaces =
      lineTextInfo.ayaSpaceIndexes.length +
      lineTextInfo.simpleSpaceIndexes.length;

    let textWidthByWord = defaultSpaceWidth * totalSpaces;
    const layoutResults: LayoutResult[] = [];

    for (
      let wordIndex = 0;
      wordIndex < lineTextInfo.wordInfos.length;
      wordIndex++
    ) {
      const wordInfo = lineTextInfo.wordInfos[wordIndex];

      const paragraphBuilder = this.paraBuilder;
      paragraphBuilder.reset();
      paragraphBuilder.pushStyle(this.textStyle);
      paragraphBuilder.addText(wordInfo.text);
      const paragraph = paragraphBuilder.pop().build();
      paragraph.layout(this.parInfiniteWidth);
      const parWidth = paragraph.getLongestLine();

      textWidthByWord += parWidth;
      layoutResults.push({parWidth, appliedKashidas: new Map()});
      paragraph.dispose();
    }

    // Measure full line text width
    const getTextWidth = (): number => {
      const paragraphBuilder = this.paraBuilder;
      paragraphBuilder.reset();
      paragraphBuilder.pushStyle(this.textStyle);
      paragraphBuilder.addText(this.lineText);
      const paragraph = paragraphBuilder.pop().build();
      paragraph.layout(this.parInfiniteWidth);
      const parWidth = paragraph.getLongestLine();
      paragraph.dispose();
      return parWidth;
    };

    let currentLineWidth = getTextWidth();
    const diff = desiredWidth - currentLineWidth;

    let fontSizeRatio = 1;
    let simpleSpacing = SPACEWIDTH;
    let ayaSpacing = SPACEWIDTH;
    let justResults: JustInfo | undefined;

    if (diff > 0) {
      // Stretch
      const maxStretchBySpace = defaultSpaceWidth * 0.5;
      const maxStretchByAyaSpace = defaultSpaceWidth * 2;

      const maxStretch =
        maxStretchBySpace * lineTextInfo.simpleSpaceIndexes.length +
        maxStretchByAyaSpace * lineTextInfo.ayaSpaceIndexes.length;

      const stretch = Math.min(desiredWidth - currentLineWidth, maxStretch);
      const spaceRatio = maxStretch !== 0 ? stretch / maxStretch : 0;
      const stretchBySpace = spaceRatio * maxStretchBySpace;
      const stretchByAyaSpace = spaceRatio * maxStretchByAyaSpace;

      const simpleSpaceWidth = defaultSpaceWidth + stretchBySpace;
      let ayaSpaceWidth = defaultSpaceWidth + stretchByAyaSpace;

      currentLineWidth += stretch;

      // Kashida stretching via OpenType cv01–cv18 feature expansion
      if (desiredWidth > currentLineWidth) {
        const justInfo: JustInfo = {
          textLineWidth: currentLineWidth,
          fontFeatures: new Map(),
          layoutResults,
          desiredWidth,
        };
        this.stretchLine(justInfo); // @ai
        justResults = justInfo;
        currentLineWidth = justResults.textLineWidth;
      }

      // Distribute remaining width (or compensate overshoot) across spaces
      const addToSpace =
        (desiredWidth - currentLineWidth) / lineTextInfo.spaces.size;
      simpleSpacing = (simpleSpaceWidth + addToSpace) / scale;
      ayaSpacing = (ayaSpaceWidth + addToSpace) / scale;
    } else {
      // Shrink
      fontSizeRatio = desiredWidth / currentLineWidth;
    }

    return {
      fontFeatures: justResults?.fontFeatures || new Map(),
      simpleSpacing,
      ayaSpacing,
      fontSizeRatio,
    };
  }

  // @ai-start
  /**
   * Justification of a stock line (dkStockLayout.ts), after the reference
   * justifier of digitalkhatt.org. Against justifyLine above:
   *  - the line and its words are measured as one right-to-left run each, in
   *    whole font units (measureStockText);
   *  - a space grows by up to its own width (twice that beside a verse
   *    number) before letters are lengthened;
   *  - what the lengthening leaves is spread over the spaces only when the
   *    line is still short: a lengthening step is taken only while the sum
   *    stays under the line's width, and none is taken back;
   *  - a line wider than its width is narrowed sideways (`xScale`), at the
   *    font's own spaces, and keeps its letters' size.
   * Spacings are in font units, SPACEWIDTH being the font's own space,
   * whatever its width (the IndoPak face's is 200 units): stockLine.ts draws
   * a gap that much wider than the font's space. Letters are lengthened by
   * the family's rules (stretchLine).
   *
   * A lengthening step's gain is measured on its word alone, as the reference
   * measures it. Where the font sets a word closer to its neighbour (a kaf
   * tucked over the word before), the line gains a little more or less than
   * was counted, and nothing measures the line again: 55 of the 8,820 Hafs
   * lines end 100 to 350 font units off their width (page 330 line 12 is
   * 350 wider, about 2% of the line). The reference draws these lines the
   * same, centred on the column, and so does stockLineX (stockLine.ts).
   */
  private justifyStockLine(): JustResultByLine {
    const desiredWidth = this.desiredWidth;
    const lineTextInfo = this.lineTextInfo;

    const layoutResults: LayoutResult[] = lineTextInfo.wordInfos.map(
      wordInfo => ({
        parWidth: this.measureStockText(wordInfo.text),
        appliedKashidas: new Map(),
      }),
    );

    // A space set narrower than its spacing (stockSpaceKern) leaves the line
    // that much shorter before it is stretched or narrowed.
    let currentLineWidth = this.measureStockText(this.lineText);
    lineTextInfo.spaceKerns?.forEach(kern => {
      currentLineWidth -= kern;
    });

    let xScale = 1;
    let simpleSpacing = SPACEWIDTH;
    let ayaSpacing = SPACEWIDTH;
    let fontFeatures = new Map<number, SkTextFontFeatures[]>();

    if (desiredWidth > currentLineWidth) {
      const maxStretch =
        STOCK_MAX_SPACE_STRETCH * lineTextInfo.simpleSpaceIndexes.length +
        STOCK_MAX_AYA_SPACE_STRETCH * lineTextInfo.ayaSpaceIndexes.length;
      const stretch = Math.min(desiredWidth - currentLineWidth, maxStretch);
      const spaceRatio = maxStretch !== 0 ? stretch / maxStretch : 0;
      simpleSpacing = SPACEWIDTH + spaceRatio * STOCK_MAX_SPACE_STRETCH;
      ayaSpacing = SPACEWIDTH + spaceRatio * STOCK_MAX_AYA_SPACE_STRETCH;
      currentLineWidth += stretch;

      if (desiredWidth > currentLineWidth) {
        const justInfo: JustInfo = {
          textLineWidth: currentLineWidth,
          fontFeatures: new Map(),
          layoutResults,
          desiredWidth,
        };
        this.stretchLine(justInfo);
        fontFeatures = justInfo.fontFeatures;
        currentLineWidth = justInfo.textLineWidth;
      }

      if (desiredWidth > currentLineWidth && lineTextInfo.spaces.size > 0) {
        const addToSpace =
          (desiredWidth - currentLineWidth) / lineTextInfo.spaces.size;
        simpleSpacing += addToSpace;
        ayaSpacing += addToSpace;
      }
    } else if (currentLineWidth > 0) {
      xScale = desiredWidth / currentLineWidth;
      // Joins the reference pages of the New Madina typeface lengthen on a
      // narrowed line; the line keeps its xScale and is drawn wider, centred
      // (stockLineX). IndoPak keeps the reference justifier's narrowing.
      if (this.fontFamily === INDOPAK_FAMILY) {
        return {
          fontFeatures,
          simpleSpacing,
          ayaSpacing,
          fontSizeRatio: 1,
          xScale,
        };
      }
      stockNarrowedLengthenings(this.lineText, xScale).forEach(
        (lengthening, index) => {
          fontFeatures.set(index, [lengthening]);
        },
      );
    }

    return {fontFeatures, simpleSpacing, ayaSpacing, fontSizeRatio: 1, xScale};
  }

  /**
   * Width of `text` in font units, shaped the way a stock line is drawn: as
   * one right-to-left run (the override keeps a verse number in the run).
   * The font's advances are whole units; the rounding takes out what a
   * platform's text stack adds to them in the last decimals.
   */
  private measureStockText(text: string): number {
    const paragraphBuilder = this.paraBuilder;
    paragraphBuilder.reset();
    paragraphBuilder.pushStyle(this.textStyle);
    paragraphBuilder.addText(RLO + text);
    const paragraph = paragraphBuilder.pop().build();
    paragraph.layout(this.parInfiniteWidth);
    const width = Math.round(paragraph.getLongestLine());
    paragraph.dispose();
    return width;
  }
  // @ai-end

  // @ai-start
  /**
   * Lengthens letters of a line by its family's rules, as the reference
   * justifier does by mushaf: the IndoPak rules (applySimpleJust) for the
   * IndoPak family, the Madinah ones (applyExperimentalJust) otherwise.
   */
  private stretchLine(justInfo: JustInfo): void {
    if (this.fontFamily === INDOPAK_FAMILY) {
      this.applySimpleJust(justInfo);
    } else {
      this.applyExperimentalJust(justInfo);
    }
  }

  /**
   * The reference's IndoPak rules (applySimpleJust), with the arguments its
   * stretchLine gives them: every word, not one word at a time, and two
   * levels of wider forms and of kashidas. Each word has one rule
   * (simpleRuleOfWord). A level applies each word's rule once more, from the
   * line's last word to its first. A step that would take the line to its
   * width or past it ends the stretching; one the rule forbids, or that
   * changes nothing, moves on to the next word.
   */
  private applySimpleJust(justInfo: JustInfo): void {
    const wordInfos = this.lineTextInfo.wordInfos;
    const rules = wordInfos.map(simpleRuleOfWord);
    for (let level = 1; level <= SIMPLE_JUST_LEVELS; level++) {
      for (let wordIndex = wordInfos.length - 1; wordIndex >= 0; wordIndex--) {
        const rule = rules[wordIndex];
        if (!rule) continue;
        const {kind, subWordIndex, group, baseIndex} = rule;
        let result: AppliedResult;
        if (
          kind === SimpleRuleKind.AltFina ||
          (kind === SimpleRuleKind.Any && group === 1)
        ) {
          const wordInfo = wordInfos[wordIndex];
          result = this.applyAlternate(
            justInfo,
            wordIndex,
            wordInfo.startIndex +
              wordInfo.subwords[subWordIndex].baseIndexes[baseIndex],
          );
        } else if (kind === SimpleRuleKind.Any && group === SIMPLE_KAF_GROUP) {
          result = this.applyKaf(
            justInfo,
            wordIndex,
            subWordIndex,
            baseIndex,
            baseIndex + 1,
          );
        } else {
          result = this.applyKashida(
            justInfo,
            wordIndex,
            subWordIndex,
            baseIndex,
            baseIndex + 1,
          );
        }
        if (result === AppliedResult.Overflow) return;
      }
    }
  }
  // @ai-end

  // --- Subword-based justification (ported from upstream applyExperimentalJust) ---

  private applyExperimentalJust(justInfo: JustInfo): void {
    this.applyKashidasSubWords(justInfo, StretchType.Beh, 2) ||
      this.applyAlternatesSubWords(justInfo, 'بتثكن', 2) ||
      this.applyKashidasSubWords(justInfo, StretchType.FinaAscendant, 3) ||
      this.applyKashidasSubWords(justInfo, StretchType.OtherKashidas, 2) ||
      this.applyAlternatesSubWords(justInfo, 'ىصضسشفقيئ', 2) ||
      this.applyKashidasSubWords(justInfo, StretchType.Kaf, 1) ||
      this.applyKashidasSubWords(justInfo, StretchType.Beh, 1) ||
      this.applyAlternatesSubWords(justInfo, 'بتثكن', 1) ||
      this.applyKashidasSubWords(justInfo, StretchType.FinaAscendant, 1) ||
      this.applyKashidasSubWords(justInfo, StretchType.OtherKashidas, 1) ||
      this.applyAlternatesSubWords(justInfo, 'ىصضسشفقيئ', 1) ||
      this.applyAlternatesSubWords(justInfo, 'بتثكن', 2) ||
      this.applyAlternatesSubWords(justInfo, 'ىصضسشفقيئبتثكن', 2) ||
      this.applyKashidasSubWords(justInfo, StretchType.Beh, 1) ||
      this.applyKashidasSubWords(justInfo, StretchType.FinaAscendant, 1) ||
      this.applyKashidasSubWords(justInfo, StretchType.OtherKashidas, 1) ||
      this.applyAlternatesSubWords(justInfo, 'ىصضسشفقيئبتثكن', 2) ||
      this.applyKashidasSubWords(
        justInfo,
        StretchType.SecondKashidaNotSameSubWord,
        2,
      ) ||
      this.applyKashidasSubWords(
        justInfo,
        StretchType.SecondKashidaSameSubWord,
        2,
      );
  }

  private matchSubWords(wordInfo: WordInfo, exprs: RegExp[]): SubWordsMatch {
    const result: SubWordsMatch = {subWordIndexes: [], matches: []};

    for (let subIndex = 0; subIndex < wordInfo.subwords.length; subIndex++) {
      const subWord = wordInfo.subwords[subIndex];
      const subWordMatches: RegExpMatchArray[] = [];
      result.matches.push(subWordMatches);

      for (const regExpr of exprs) {
        const matches = subWord.baseText.matchAll(regExpr);
        for (const match of matches) {
          subWordMatches.push(match);
        }
      }

      if (subWordMatches.length > 0) {
        result.subWordIndexes.push(subIndex);
      }
    }

    return result;
  }

  private applyKashidasSubWords(
    justInfo: JustInfo,
    type: StretchType,
    nbLevels: number,
  ): boolean {
    const right =
      'بتثنيئ' + 'جحخ' + 'سش' + 'صض' + 'طظ' + 'عغ' + 'فق' + 'م' + 'ه';
    const left = 'ئبتثني' + 'جحخ' + 'طظ' + 'عغ' + 'فق' + 'ةلم' + 'رز';
    const mediLeftAsendant = 'ل';

    const wordInfos = this.lineTextInfo.wordInfos;
    const matchresult: SubWordsMatch[] = [];
    const regExprs: RegExp[] = [];

    if (type === StretchType.Beh) {
      regExprs.push(new RegExp(`^.+(?<k1>[بتثنيسشصض][بتثنيم]).+$`, 'gdu'));
    } else if (type === StretchType.FinaAscendant) {
      regExprs.push(new RegExp(`^.*(?<k1>[${right}][آادذٱأإكلهة])$`, 'gdu'));
    } else if (type === StretchType.OtherKashidas) {
      regExprs.push(new RegExp(`.*(?<k1>[${right}][رز])`, 'gdu'));
      regExprs.push(
        new RegExp(
          `.*(?<k1>[${right}](?:[${mediLeftAsendant}]|[${left.replace(
            'رز',
            '',
          )}]))`,
          'gdu',
        ),
      );
    } else if (type === StretchType.Kaf) {
      regExprs.push(new RegExp(`^.*(?<k1>[ك].).*$`, 'gdu'));
    } else if (type === StretchType.SecondKashidaNotSameSubWord) {
      regExprs.push(new RegExp(`^.+(?<k1>[بتثنيسشصض][بتثنيم]).+$`, 'gdu'));
      regExprs.push(new RegExp(`^.*(?<k1>[${right}][آادذٱأإكلهة])$`, 'gdu'));
      regExprs.push(new RegExp(`.*(?<k1>[${right}][رز])`, 'gdu'));
      regExprs.push(
        new RegExp(
          `.*(?<k1>[${right}](?:[${mediLeftAsendant}]|[${left.replace(
            'رز',
            '',
          )}]))`,
          'gdu',
        ),
      );
    } else if (type === StretchType.SecondKashidaSameSubWord) {
      regExprs.push(new RegExp(`^.+(?<k1>[بتثنيسشصض][بتثنيم]).+$`, 'gdu'));
      regExprs.push(new RegExp(`(?<k1>[${right}][آادذٱأإكلهة])$`, 'gdu'));
      regExprs.push(new RegExp(`(?<k1>[${right}][رز])`, 'gdu'));
      regExprs.push(
        new RegExp(
          `(?<k1>[${right}](?:[${mediLeftAsendant}]|[${left.replace(
            'رز',
            '',
          )}]))`,
          'gdu',
        ),
      );
    }

    for (let wordIndex = 0; wordIndex < wordInfos.length; wordIndex++) {
      matchresult.push(this.matchSubWords(wordInfos[wordIndex], regExprs));
    }

    for (let level = 1; level <= nbLevels; level++) {
      for (let wordIndex = 0; wordIndex < wordInfos.length; wordIndex++) {
        const subWordsMatch = matchresult[wordIndex];
        const wordLayout = justInfo.layoutResults[wordIndex];

        const type1Applied = wordLayout.appliedKashidas.get(StretchType.Beh);
        const type2Applied = wordLayout.appliedKashidas.get(
          StretchType.FinaAscendant,
        );
        const type3Applied = wordLayout.appliedKashidas.get(
          StretchType.OtherKashidas,
        );
        const type5Applied = wordLayout.appliedKashidas.get(
          StretchType.SecondKashidaNotSameSubWord,
        );

        // Mutual exclusivity: Beh, FinaAscendant, OtherKashidas
        if (type === StretchType.Beh && (type2Applied || type3Applied))
          continue;
        if (
          type === StretchType.FinaAscendant &&
          (type1Applied || type3Applied)
        )
          continue;
        if (
          type === StretchType.OtherKashidas &&
          (type1Applied || type2Applied)
        )
          continue;

        let done = false;

        for (
          let i = subWordsMatch.subWordIndexes.length - 1;
          i >= 0 && !done;
          i--
        ) {
          const subWordIndex = subWordsMatch.subWordIndexes[i];

          for (const match of subWordsMatch.matches[subWordIndex]) {
            const kashidaGroup = (match as any)?.indices?.[1] as
              | [number, number]
              | undefined;
            if (!kashidaGroup) continue;

            const firstSubWordMatchIndex = kashidaGroup[0];
            const secondSubWordMatchIndex = firstSubWordMatchIndex + 1;

            if (type === StretchType.SecondKashidaNotSameSubWord) {
              const type123 = type1Applied || type2Applied || type3Applied;
              if (type123 && type123[0] === subWordIndex) continue;
            } else if (type === StretchType.SecondKashidaSameSubWord) {
              const type123 = type1Applied || type2Applied || type3Applied;
              if (
                type123 &&
                type123[0] === subWordIndex &&
                type123[1] === firstSubWordMatchIndex
              )
                continue;
              if (
                type5Applied &&
                type5Applied[0] === subWordIndex &&
                type5Applied[1] === firstSubWordMatchIndex
              )
                continue;
            }

            let appliedResult = AppliedResult.Forbidden;

            if (type === StretchType.Kaf) {
              appliedResult = this.applyKaf(
                justInfo,
                wordIndex,
                subWordIndex,
                firstSubWordMatchIndex,
                secondSubWordMatchIndex,
              );
            } else {
              appliedResult = this.applyKashida(
                justInfo,
                wordIndex,
                subWordIndex,
                firstSubWordMatchIndex,
                secondSubWordMatchIndex,
              );
            }

            if (appliedResult === AppliedResult.Positive) {
              wordLayout.appliedKashidas.set(type, [
                subWordIndex,
                firstSubWordMatchIndex,
              ]);
            } else if (appliedResult === AppliedResult.Overflow) {
              return true;
            } else if (appliedResult === AppliedResult.Forbidden) {
              continue;
            }

            done = true;
            break;
          }
        }
      }
    }
    return false;
  }

  private applyAlternatesSubWords(
    justInfo: JustInfo,
    chars: string,
    nbLevels: number,
  ): boolean {
    const wordInfos = this.lineTextInfo.wordInfos;
    const matchresult: SubWordsMatch[] = [];

    const patternAlt = `^.*(?<alt>[${chars}])$`;
    const regExprAlt = [new RegExp(patternAlt, 'gdu')];

    for (let wordIndex = 0; wordIndex < wordInfos.length; wordIndex++) {
      matchresult.push(this.matchSubWords(wordInfos[wordIndex], regExprAlt));
    }

    for (let level = 1; level <= nbLevels; level++) {
      for (let wordIndex = 0; wordIndex < wordInfos.length; wordIndex++) {
        const wordInfo = wordInfos[wordIndex];
        const subWordsMatch = matchresult[wordIndex];

        for (let i = subWordsMatch.subWordIndexes.length - 1; i >= 0; i--) {
          const subWordIndex = subWordsMatch.subWordIndexes[i];
          const alt = (subWordsMatch.matches[subWordIndex][0] as any)
            ?.indices?.[1] as [number, number] | undefined;
          if (!alt) continue;
          const matchIndex = alt[0];
          const indexInLine =
            wordInfo.startIndex +
            wordInfo.subwords[subWordIndex].baseIndexes[matchIndex];

          const appliedResult = this.applyAlternate(
            justInfo,
            wordIndex,
            indexInLine,
          );

          if (appliedResult === AppliedResult.Overflow) {
            return true;
          } else if (appliedResult === AppliedResult.Forbidden) {
            continue;
          } else {
            break;
          }
        }
      }
    }
    return false;
  }

  private applyKashida(
    justInfo: JustInfo,
    wordIndex: number,
    subWordIndex: number,
    firstSubWordMatchIndex: number,
    secondSubWordMatchIndex: number,
  ): AppliedResult {
    const wordInfos = this.lineTextInfo.wordInfos;
    const wordInfo = wordInfos[wordIndex];
    const subWordInfo = wordInfo.subwords[subWordIndex];
    const firstMatchIndex = subWordInfo.baseIndexes[firstSubWordMatchIndex];
    const secondMatchIndex = subWordInfo.baseIndexes[secondSubWordMatchIndex];
    const firstIndexInLine = wordInfo.startIndex + firstMatchIndex;
    const secondIndexInLine = wordInfo.startIndex + secondMatchIndex;

    const tempResult = new Map(justInfo.fontFeatures);

    const firstPrevFeatures = tempResult.get(firstIndexInLine);
    const secondPrevFeatures = tempResult.get(secondIndexInLine);

    // Block double-kashida on same character
    if (secondPrevFeatures?.find(a => a.name === 'cv01'))
      return AppliedResult.Forbidden;

    const chark3 = this.lineText[firstIndexInLine];
    const chark4 = this.lineText[secondIndexInLine];

    // Forbidden pairs
    if (chark4 === 'ق' && subWordInfo.baseIndexes.at(-1) === secondMatchIndex) {
      return AppliedResult.Forbidden;
    } else if (
      chark3 === 'ل' &&
      (chark4 === 'ك' ||
        chark4 === 'د' ||
        chark4 === 'ذ' ||
        chark4 === 'ة' ||
        (chark4 === 'ه' && subWordInfo.baseIndexes.at(-1) === secondMatchIndex))
    ) {
      return AppliedResult.Forbidden;
    } else if (
      'ئبتثنيى'.includes(chark3) &&
      subWordInfo.baseIndexes[0] !== firstMatchIndex &&
      'رز'.includes(chark4)
    ) {
      return AppliedResult.Forbidden;
    }

    const secondNewFeatures: {name: string; value: number}[] = [];

    let cv01Value = 0;

    const firstAppliedFeatures: AppliedFeature[] = [
      {
        feature: {name: 'cv01', value: 1},
        calcNewValue: (prev, curr) => {
          cv01Value = Math.min((prev || 0) + curr, 6);
          return cv01Value;
        },
      },
    ];

    if ('بتثنيئ'.includes(chark3)) {
      firstAppliedFeatures.push({feature: {name: 'cv10', value: 1}});
    }

    const finalSubWordMatch =
      subWordInfo.baseIndexes.at(-1) === secondMatchIndex;

    // Decomposition features (cv11–cv18)
    if ('ه'.includes(chark3) && 'م'.includes(chark4) && finalSubWordMatch) {
      firstAppliedFeatures.push({feature: {name: 'cv11', value: 1}});
      secondNewFeatures.push({name: 'cv11', value: 1});
    } else if (
      'بتثنيئ'.includes(chark3) &&
      subWordInfo.baseIndexes[0] === firstMatchIndex &&
      'جحخ'.includes(chark4)
    ) {
      firstAppliedFeatures.push({feature: {name: 'cv12', value: 1}});
      secondNewFeatures.push({name: 'cv12', value: 1});
    } else if (
      'م'.includes(chark3) &&
      subWordInfo.baseIndexes[0] === firstMatchIndex &&
      'جحخ'.includes(chark4)
    ) {
      firstAppliedFeatures.push({feature: {name: 'cv13', value: 1}});
      secondNewFeatures.push({name: 'cv13', value: 1});
    } else if (
      'فق'.includes(chark3) &&
      subWordInfo.baseIndexes[0] === firstMatchIndex &&
      'جحخ'.includes(chark4)
    ) {
      firstAppliedFeatures.push({feature: {name: 'cv14', value: 1}});
      secondNewFeatures.push({name: 'cv14', value: 1});
    } else if (
      'ل'.includes(chark3) &&
      subWordInfo.baseIndexes[0] === firstMatchIndex &&
      'جحخ'.includes(chark4)
    ) {
      firstAppliedFeatures.push({feature: {name: 'cv15', value: 1}});
      secondNewFeatures.push({name: 'cv15', value: 1});
    } else if (
      'عغ'.includes(chark3) &&
      subWordInfo.baseIndexes[0] === firstMatchIndex &&
      ('آادذٱأإل'.includes(chark4) ||
        ('بتثنيئ'.includes(chark4) && 'سش'.includes(subWordInfo.baseText?.[2])))
    ) {
      firstAppliedFeatures.push({feature: {name: 'cv16', value: 1}});
      secondNewFeatures.push({name: 'cv16', value: 1});
    } else if ('جحخ'.includes(chark3)) {
      if (
        'آادذٱأإل'.includes(chark4) ||
        ('هة'.includes(chark4) && finalSubWordMatch) ||
        ('بتثنيئ'.includes(chark4) &&
          subWordInfo.baseIndexes.at(-2) === secondMatchIndex &&
          'رزن'.includes(subWordInfo.baseText.at(-1)!))
      ) {
        firstAppliedFeatures.push({feature: {name: 'cv16', value: 1}});
        secondNewFeatures.push({name: 'cv16', value: 1});
      } else if (
        subWordInfo.baseIndexes[0] === firstMatchIndex &&
        'م'.includes(chark4)
      ) {
        firstAppliedFeatures.push({feature: {name: 'cv18', value: 1}});
        secondNewFeatures.push({name: 'cv18', value: 1});
      }
    } else if ('سشصض'.includes(chark3) && 'رز'.includes(chark4)) {
      firstAppliedFeatures.push({feature: {name: 'cv17', value: 1}});
      secondNewFeatures.push({name: 'cv17', value: 1});
    }

    const firstNewFeatures = this.mergeFeatures(
      firstPrevFeatures,
      firstAppliedFeatures,
    )!;

    let cv02Value: number;
    if (finalAscendant.includes(chark4) && finalSubWordMatch) {
      cv02Value = cv01Value;
    } else {
      cv02Value = 2 * cv01Value;
    }

    secondNewFeatures.push({name: 'cv02', value: cv02Value});

    tempResult.set(firstIndexInLine, firstNewFeatures);
    tempResult.set(secondIndexInLine, secondNewFeatures);

    return this.tryApplyFeatures(wordIndex, justInfo, tempResult);
  }

  private applyKaf(
    justInfo: JustInfo,
    wordIndex: number,
    subWordIndex: number,
    firstSubWordMatchIndex: number,
    secondSubWordMatchIndex: number,
  ): AppliedResult {
    const wordInfos = this.lineTextInfo.wordInfos;
    const wordInfo = wordInfos[wordIndex];
    const subWordInfo = wordInfo.subwords[subWordIndex];
    const firstMatchIndex = subWordInfo.baseIndexes[firstSubWordMatchIndex];
    const secondMatchIndex = subWordInfo.baseIndexes[secondSubWordMatchIndex];
    const firstIndexInLine = wordInfo.startIndex + firstMatchIndex;
    const secondIndexInLine = wordInfo.startIndex + secondMatchIndex;

    const tempResult = new Map(justInfo.fontFeatures);

    const firstPrevFeatures = tempResult.get(firstIndexInLine);
    const secondPrevFeatures = tempResult.get(secondIndexInLine);

    const firstAppliedFeatures: AppliedFeature[] = [
      {feature: {name: 'cv03', value: 1}, calcNewValue: () => 1},
    ];

    tempResult.set(
      firstIndexInLine,
      this.mergeFeatures(firstPrevFeatures, firstAppliedFeatures)!,
    );

    const secondAppliedFeatures: AppliedFeature[] = [
      {feature: {name: 'cv03', value: 1}, calcNewValue: () => 1},
    ];

    const secondMerged = this.mergeFeatures(
      secondPrevFeatures,
      secondAppliedFeatures,
    )!;
    tempResult.set(secondIndexInLine, secondMerged);

    // Adjust fatha on kaf if present
    let fathaIndex: number | undefined;
    if (this.lineText[firstIndexInLine + 1] === '\u064E') {
      fathaIndex = firstIndexInLine + 1;
    } else if (
      this.lineText[firstIndexInLine + 1] === '\u0651' &&
      this.lineText[firstIndexInLine + 2] === '\u064E'
    ) {
      fathaIndex = firstIndexInLine + 2;
    }

    if (fathaIndex !== undefined) {
      const cv01Value = secondMerged.find(a => a.name === 'cv01')?.value || 0;
      tempResult.set(fathaIndex, [
        {name: 'cv01', value: 1 + Math.floor(cv01Value / 3)},
      ]);
    }

    return this.tryApplyFeatures(wordIndex, justInfo, tempResult);
  }

  private applyAlternate(
    justInfo: JustInfo,
    wordIndex: number,
    indexInLine: number,
  ): AppliedResult {
    const tempResult = new Map(justInfo.fontFeatures);
    const prevFeatures = tempResult.get(indexInLine);

    // If cv02 already applied, forbidden
    const cv02Value = prevFeatures?.find(a => a.name === 'cv02')?.value || 0;
    if (cv02Value > 0) return AppliedResult.Forbidden;

    const newFeatures = this.mergeFeatures(prevFeatures, [
      {
        feature: {name: 'cv01', value: 1},
        calcNewValue: (prev, curr) => Math.min((prev || 0) + curr, 12),
      },
    ])!;
    tempResult.set(indexInLine, newFeatures);

    // Adjust fatha if present
    let fathaIndex: number | undefined;
    if (this.lineText[indexInLine + 1] === '\u064E') {
      fathaIndex = indexInLine + 1;
    } else if (
      this.lineText[indexInLine + 1] === '\u0651' &&
      this.lineText[indexInLine + 2] === '\u064E'
    ) {
      fathaIndex = indexInLine + 2;
    }

    if (fathaIndex !== undefined) {
      const cv01FathaValue =
        newFeatures.find(a => a.name === 'cv01')?.value || 0;
      tempResult.set(fathaIndex, [
        {name: 'cv01', value: 1 + Math.floor(cv01FathaValue / 3)},
      ]);
    }

    return this.tryApplyFeatures(wordIndex, justInfo, tempResult);
  }

  private tryApplyFeatures(
    wordIndex: number,
    justInfo: JustInfo,
    newFeatures: Map<number, SkTextFontFeatures[]>,
  ): AppliedResult {
    const layout = justInfo.layoutResults[wordIndex];

    const paragraph = this.shapeWord(wordIndex, newFeatures);
    // @ai-start
    // A stock line counts in whole font units (measureStockText).
    const wordNewWidth = this.stock
      ? Math.round(paragraph.getLongestLine())
      : paragraph.getLongestLine();
    // @ai-end
    paragraph.dispose();

    const diff = wordNewWidth - layout.parWidth;

    if (
      wordNewWidth !== layout.parWidth &&
      justInfo.textLineWidth + diff < justInfo.desiredWidth
    ) {
      justInfo.textLineWidth += diff;
      layout.parWidth = wordNewWidth;
      justInfo.fontFeatures = newFeatures;
      return AppliedResult.Positive;
    } else if (diff === 0) {
      return AppliedResult.NoChange;
    } else {
      return AppliedResult.Overflow;
    }
  }

  private mergeFeatures(
    prevFeatures: SkTextFontFeatures[] | undefined,
    newFeatures: AppliedFeature[],
  ): SkTextFontFeatures[] | undefined {
    let mergedFeatures: SkTextFontFeatures[];

    if (prevFeatures) {
      mergedFeatures = prevFeatures.map(x => Object.assign({}, x));
    } else {
      mergedFeatures = [];
    }

    for (const newFeature of newFeatures) {
      const exist = mergedFeatures.find(
        prevFeature => prevFeature.name === newFeature.feature.name,
      );
      if (exist) {
        exist.value = newFeature.calcNewValue
          ? newFeature.calcNewValue(exist.value, newFeature.feature.value)
          : newFeature.feature.value;
      } else {
        const cloneNewFeature = {
          name: newFeature.feature.name,
          value: newFeature.calcNewValue
            ? newFeature.calcNewValue(undefined, newFeature.feature.value)
            : newFeature.feature.value,
        };
        mergedFeatures.push(cloneNewFeature);
      }
    }

    return mergedFeatures;
  }

  private shapeWord(
    wordIndex: number,
    justResults: Map<number, SkTextFontFeatures[]>,
  ): SkParagraph {
    const wordInfo = this.lineTextInfo.wordInfos[wordIndex];

    const paragraphBuilder = this.paraBuilder;
    paragraphBuilder.reset();
    paragraphBuilder.pushStyle(this.textStyle);
    if (this.stock) paragraphBuilder.addText(RLO); // @ai

    for (let i = wordInfo.startIndex; i <= wordInfo.endIndex; i++) {
      const char = this.lineText.charAt(i);
      const justInfo = justResults.get(i);

      if (justInfo) {
        const newtextStyle: SkTextStyle = {
          ...this.textStyle,
          fontFeatures: justInfo,
        };
        paragraphBuilder.pushStyle(newtextStyle);
        paragraphBuilder.addText(char);
        paragraphBuilder.pop();
      } else {
        paragraphBuilder.addText(char);
      }
    }

    const paragraph = paragraphBuilder.pop().build();
    paragraph.layout(this.parInfiniteWidth);
    return paragraph;
  }

  /**
   * Calculate justification for an entire page
   */
  static getPageLayout(
    pageNumber: number,
    fontSizeLineWidthRatio: number,
    fontMgr: SkTypefaceFontProvider,
    fontFamily: string = 'DigitalKhatt',
  ): JustResultByLine[] {
    const cachedPage = JustService.getCachedPageLayout(
      fontSizeLineWidthRatio,
      pageNumber,
      fontFamily,
    );
    if (cachedPage) {
      return cachedPage;
    }

    // @ai-start
    // A stock family (dkStockLayout.ts) is justified on its stock text, with
    // its own line widths, and its basmala is not justified as text unless
    // the layout gives it a width (below).
    const stock = usesStockLayout(fontFamily);
    const paraBuilder = Skia.ParagraphBuilder.Make(
      stock ? stockLineParStyle : lineParStyle,
      fontMgr,
    );
    // @ai-end
    const result: JustResultByLine[] = [];

    try {
      // Get all lines for this page from the data service
      const {digitalKhattDataService} = require('./DigitalKhattDataService');
      const pageLines = digitalKhattDataService.getPageLines(pageNumber);

      for (let lineIndex = 0; lineIndex < pageLines.length; lineIndex++) {
        // @ai-start
        const lineInfo = quranTextService.getLineInfo(
          pageNumber,
          lineIndex,
          fontFamily,
        );
        const lineTextInfo = stock
          ? quranTextService.getStockLine(pageNumber, lineIndex, fontFamily)
              .info
          : quranTextService.analyzeText(pageNumber, lineIndex);

        // A basmala the layout gives a width of its own (IndoPak 2:2) is
        // justified on that width as text, as the reference does on pages 1-2.
        if (
          stock &&
          lineInfo.lineType !== 0 &&
          !(lineInfo.lineType === 2 && lineInfo.lineWidthRatio !== 1)
        ) {
          result.push({
            fontFeatures: new Map(),
            simpleSpacing: SPACEWIDTH,
            ayaSpacing: SPACEWIDTH,
            fontSizeRatio: 1,
            xScale: 1,
          });
        } else if (
          // @ai-end
          lineInfo.lineType === 1 ||
          (lineInfo.lineType === 2 && pageNumber !== 1 && pageNumber !== 2)
        ) {
          result.push({
            fontFeatures: new Map(),
            simpleSpacing: SPACEWIDTH,
            ayaSpacing: SPACEWIDTH,
            fontSizeRatio: 1,
          });
        } else {
          const lineWidthRatio = lineInfo.lineWidthRatio;
          const justService = new JustService(
            pageNumber,
            lineIndex,
            lineTextInfo,
            fontMgr,
            fontSizeLineWidthRatio,
            lineWidthRatio,
            paraBuilder,
            fontFamily,
          );
          result.push(justService.justifyLine());
        }
      }
    } finally {
      paraBuilder?.dispose?.();
    }

    JustService.cachePageLayout(
      fontSizeLineWidthRatio,
      pageNumber,
      result,
      fontFamily,
    );
    return result;
  }

  static getCachedPageLayout(
    fontSizeLineWidthRatio: number,
    pageNumber: number,
    fontFamily: string = 'DigitalKhatt',
  ): JustResultByLine[] | undefined {
    // 1. Check in-memory cache (fastest)
    const pageCache = getPageLayoutCache(fontSizeLineWidthRatio, fontFamily);
    const memoryHit = pageCache.get(pageNumber);
    if (memoryHit) return memoryHit;

    // 2. Check MMKV (synchronous, ~1ms)
    try {
      const {mushafLayoutCacheService} = require('./MushafLayoutCacheService');
      const mmkvHit = mushafLayoutCacheService.getPageLayout(
        pageNumber,
        fontFamily,
      );
      if (mmkvHit) {
        // Populate in-memory cache for fastest subsequent access (bounded)
        JustService.cachePageLayout(
          fontSizeLineWidthRatio,
          pageNumber,
          mmkvHit,
          fontFamily,
        );
        return mmkvHit;
      }
    } catch {
      // MMKV not available yet, fall through
    }

    return undefined;
  }

  static cachePageLayout(
    fontSizeLineWidthRatio: number,
    pageNumber: number,
    layout: JustResultByLine[],
    fontFamily: string = 'DigitalKhatt',
  ): void {
    const pageCache = getPageLayoutCache(fontSizeLineWidthRatio, fontFamily);
    // Bound the per-partition page cache. Eviction is insertion/rewarm order:
    // the delete+set below re-inserts on every write (and on an MMKV rewarm),
    // so the first key is always the oldest-written page to evict. An in-memory
    // read hit does not re-insert, so a resident page that is only re-read keeps
    // its original recency — this is not strict access-LRU, but every eviction
    // is backed by MMKV so it costs at most a ~1ms re-read.
    pageCache.delete(pageNumber);
    if (pageCache.size >= MAX_CACHED_PAGES_PER_PARTITION) {
      const oldest = pageCache.keys().next().value;
      if (oldest !== undefined) pageCache.delete(oldest);
    }
    pageCache.set(pageNumber, layout);
  }

  /**
   * Drop all in-memory page layouts. Layouts are keyed by rewayah/font/ratio,
   * so stale partitions accumulate as the user switches rewayah or font size;
   * call this on those transitions (QuranTextService.clearCaches does).
   */
  static clearPageLayoutCache(): void {
    pageLayoutsCache.clear();
  }
}

export function replacer(key: string, value: unknown): unknown {
  if (value instanceof Map) {
    return {
      dataType: 'Map',
      value: Array.from((value as Map<unknown, unknown>).entries()),
    };
  }
  return value;
}

export function reviver(key: string, value: unknown): unknown {
  if (typeof value === 'object' && value !== null) {
    if ((value as {dataType?: string}).dataType === 'Map') {
      return new Map((value as {value: [unknown, unknown][]}).value);
    }
  }
  return value;
}

// @ai-start
// The suffix of the partitions of pages set on each line layout
// (mushafLineLayout.ts).
const LINE_LAYOUT_PARTITION: Readonly<Record<MushafLineLayout, string>> = {
  '1421': '',
  '1421r': '+1421r',
  '1441': '+1441',
  indopak: '+indopak',
};
// @ai-end

function getPageLayoutCache(
  fontSizeLineWidthRatio: number,
  fontFamily: string,
): Map<number, JustResultByLine[]> {
  // Word widths differ per rewayah (same font, different text), so each
  // rewayah needs its own in-memory cache partition. Read from the settings
  // store at call time so cache keys stay in sync with whatever rewayah
  // the user has selected.
  const {useMushafSettingsStore} =
    require('@/store/mushafSettingsStore') as typeof import('@/store/mushafSettingsStore');
  const rewayah = useMushafSettingsStore.getState().rewayah;
  // @ai-start
  // A family set the stock way has another layout than the same family set
  // the older way, at any ratio: the two are kept apart here as they are
  // where they are stored (MushafLayoutCacheService's layoutFontKey).
  const layoutKind = usesStockLayout(fontFamily) ? '+stock' : '';
  // So are pages set on the 1441H print's lines (Madani 1441), on Madani
  // 1421's (mushafLineLayout.ts) and on IndoPak's own, as the data identity that names their stored layouts
  // does; the pages on the 1421H print's lines keep their keys. A stand-in
  // service without servedLineLayout (tests) reads as those lines. Required
  // lazily, as in getPageLayout.
  const {digitalKhattDataService} =
    require('./DigitalKhattDataService') as typeof import('./DigitalKhattDataService');
  const lines =
    LINE_LAYOUT_PARTITION[digitalKhattDataService?.servedLineLayout ?? '1421'];
  const cacheKey = `${fontFamily}${layoutKind}${lines}::${rewayah}::${fontSizeLineWidthRatio}`;
  // @ai-end
  const existing = pageLayoutsCache.get(cacheKey);
  if (existing) return existing;
  const created = new Map<number, JustResultByLine[]>();
  pageLayoutsCache.set(cacheKey, created);
  return created;
}

// Each entry is a per-rewayah/font/ratio partition, itself capped at
// MAX_CACHED_PAGES_PER_PARTITION pages. Bound the partition count too so
// orientation / iPad split-view / font-size churn never leaks old partitions.
const MAX_LAYOUT_PARTITIONS = 4;
const pageLayoutsCache = new LruMap<string, Map<number, JustResultByLine[]>>(
  MAX_LAYOUT_PARTITIONS,
);
