import {digitalKhattDataService, DKLine} from './DigitalKhattDataService';
import {LruMap} from '@/utils/lruMap';

// Bounded per-line text/analysis caches (~20 pages × 15 lines). Covers mounted
// pages plus recent back-swipes without growing monotonically across a reading
// session; misses recompute synchronously from WordStore in microseconds.
export const MAX_QURAN_TEXT_CACHE_ENTRIES = 300;
// @ai-start
import {
  followsRubElHizb,
  INDOPAK_FAMILY,
  indopakLineWidths,
  isInnerWordSpace,
  stockLineText,
  stockSpaceKern,
  stockLineWidthRatio,
  usesStockLayout,
  type StockLineText,
} from './dkStockLayout';
import type {MushafLineLayout} from './mushafLineLayout';
// @ai-end

export const enum SpaceType {
  Simple = 1,
  Aya,
}

export interface SubWordInfo {
  baseText: string;
  baseIndexes: number[];
}

export interface WordInfo {
  startIndex: number;
  endIndex: number;
  text: string;
  baseText: string;
  baseIndexes: number[];
  subwords: SubWordInfo[];
}

export interface LineTextInfo {
  ayaSpaceIndexes: number[];
  simpleSpaceIndexes: number[];
  spaces: Map<number, SpaceType>;
  wordInfos: WordInfo[];
  // @ai-start
  /** Stock lines only: font units a space is narrower than its spacing, by
   *  its index (dkStockLayout.ts stockSpaceKern). Absent: none is. */
  spaceKerns?: Map<number, number>;
  // @ai-end
}

// @ai-start
/** A line as the stock layout sets it (dkStockLayout.ts): its text, and the
 *  words and spaces of that text. Indexes are into `text`. */
export interface StockLine extends StockLineText {
  info: LineTextInfo;
}
// @ai-end

// Reference coordinate system constants (from DigitalKhatt reference)
export const PAGE_WIDTH = 17000;
export const INTERLINE = 1800;
export const TOP = 200;
export const MARGIN = 400;
export const FONTSIZE = 1000;
export const SPACEWIDTH = 100;

const dualJoinLetters = 'بتثجحخسشصضطظعغفقكلمنهيئى';
const rightNoJoinLetters = 'ادذرزوؤأٱإءة';

class QuranTextService {
  private bases = new Set<number>();
  private lineTextCache: LruMap<string, string> = new LruMap(
    MAX_QURAN_TEXT_CACHE_ENTRIES,
  );
  private lineTextInfoCache: LruMap<string, LineTextInfo> = new LruMap(
    MAX_QURAN_TEXT_CACHE_ENTRIES,
  );
  private stockLineCache: LruMap<string, StockLine> = new LruMap(
    MAX_QURAN_TEXT_CACHE_ENTRIES,
  ); // @ai

  // Line width ratios for special pages (pages with shorter lines)
  private madinaLineWidths = new Map<string, number>();
  // @ai The same for the 1441H print's lines (initLineWidths).
  private madinaLineWidths1441 = new Map<string, number>();
  // @ai-start
  // The older path's widths of the lines a page is set on.
  private readonly olderLineWidths: Readonly<
    Record<MushafLineLayout, (key: string) => number | undefined>
  > = {
    '1421': key => this.madinaLineWidths.get(key),
    '1421r': key => this.madinaLineWidths.get(key),
    '1441': key => this.madinaLineWidths1441.get(key),
    // IndoPak's own lines: the reference's widths on the older path too.
    indopak: key => indopakLineWidths()[key],
  };
  // @ai-end

  public readonly dualJoinLetters = dualJoinLetters;
  public readonly rightNoJoinLetters = rightNoJoinLetters;

  constructor() {
    this.initBases();
    this.initLineWidths();
  }

  clearCaches(): void {
    this.lineTextCache.clear();
    this.lineTextInfoCache.clear();
    this.stockLineCache.clear(); // @ai
    // Page layouts are keyed by rewayah/font/ratio; clear them on the same
    // transitions (e.g. rewayah change) so stale partitions don't accumulate.
    // Required lazily to avoid a JustificationService ⇄ QuranTextService
    // import cycle (JustificationService imports from this module).
    const {JustService} =
      require('./JustificationService') as typeof import('./JustificationService');
    JustService.clearPageLayoutCache();
  }

  private initBases(): void {
    for (let i = 0; i < dualJoinLetters.length; i++) {
      this.bases.add(dualJoinLetters.charCodeAt(i));
    }
    for (let i = 0; i < rightNoJoinLetters.length; i++) {
      this.bases.add(rightNoJoinLetters.charCodeAt(i));
    }
  }

  private initLineWidths(): void {
    // Special line widths for pages with shorter lines
    // Key format: "pageNumber:lineNumber" (1-indexed page, 1-indexed line)
    // Reference uses 0-indexed pageIndex; we use 1-indexed pageNumber

    // Pages 1-2 (Al-Fatiha, Al-Baqarah opening) have centered shorter lines
    const ratio = 0.9;
    for (let pageNumber = 1; pageNumber <= 2; pageNumber++) {
      this.madinaLineWidths.set(`${pageNumber}:2`, ratio * 0.5);
      this.madinaLineWidths.set(`${pageNumber}:3`, ratio * 0.7);
      this.madinaLineWidths.set(`${pageNumber}:4`, ratio * 0.9);
      this.madinaLineWidths.set(`${pageNumber}:5`, ratio);
      this.madinaLineWidths.set(`${pageNumber}:6`, ratio * 0.9);
      this.madinaLineWidths.set(`${pageNumber}:7`, ratio * 0.7);
      this.madinaLineWidths.set(`${pageNumber}:8`, ratio * 0.4);
    }

    // Last pages with shorter lines
    // @ai-start
    // 600:10 is the line the layout centres (`وَمَآ أَدْرَىٰكَ مَا هِيَهْ`);
    // this entry used to name 600:9, a full line, and drew it at 84%.
    this.madinaLineWidths.set('600:10', 0.84);
    // @ai-end
    this.madinaLineWidths.set('602:5', 0.61);
    this.madinaLineWidths.set('602:15', 0.59);
    this.madinaLineWidths.set('603:10', 0.68);
    this.madinaLineWidths.set('604:4', 0.836);
    this.madinaLineWidths.set('604:9', 0.836);
    this.madinaLineWidths.set('604:14', 0.717);
    this.madinaLineWidths.set('604:15', 0.54);

    // @ai-start
    // The 1441H print's lines (Madani 1441, mushafLineLayout.ts) centre the
    // same lines. 600:10 begins one word later there: the 1421H line opens
    // with ۝٩, which the 1441H print sets at the end of 600:9. Its width is
    // the one its words take set as the 1421H line is set at 84% (the same
    // spaces and lengthened letters), to a hundredth, as dkStockLayout.ts
    // derives the stock widths of such lines. 528:9 and 602:11 begin one word
    // later too, but have no width here: they are drawn at their natural
    // width on either print's lines (isNaturalWidthLine).
    this.madinaLineWidths1441 = new Map(this.madinaLineWidths);
    this.madinaLineWidths1441.set('600:10', 0.77);
    // @ai-end
  }

  /**
   * Get the full text of a line by joining word texts with spaces
   */
  getLineText(pageNumber: number, lineIndex: number): string {
    const key = `${pageNumber}:${lineIndex}`;
    const cached = this.lineTextCache.get(key);
    if (cached !== undefined) return cached;

    const lines = digitalKhattDataService.getPageLines(pageNumber);
    if (lineIndex >= lines.length) return '';

    const line = lines[lineIndex];
    const text = digitalKhattDataService.getLineText(line);
    this.lineTextCache.set(key, text);
    return text;
  }

  /**
   * Get line metadata: lineType (0=ayah, 1=surah_name, 2=basmallah), lineWidthRatio
   * @ai `fontFamily`: the family the line is drawn in. A family set the stock
   * way (dkStockLayout.ts) has its own widths for the short centred lines, so
   * every caller that justifies or places a line passes it.
   */
  getLineInfo(
    pageNumber: number,
    lineIndex: number,
    fontFamily?: string, // @ai
  ): {lineType: number; lineWidthRatio: number; isCentered: boolean} {
    const lines = digitalKhattDataService.getPageLines(pageNumber);
    if (lineIndex >= lines.length) {
      return {lineType: 0, lineWidthRatio: 1, isCentered: false};
    }

    const line = lines[lineIndex];
    let lineType = 0;
    if (line.line_type === 'surah_name') lineType = 1;
    else if (line.line_type === 'basmallah') lineType = 2;

    // Line number is 1-indexed in the DB
    // @ai-start
    // The widths are those of the lines the pages are set on. A stand-in
    // service without servedLineLayout (tests) reads as the 1421H lines.
    const lineLayout = digitalKhattDataService.servedLineLayout ?? '1421';
    const key = `${pageNumber}:${line.line_number}`;
    const lineWidthRatio = usesStockLayout(fontFamily)
      ? stockLineWidthRatio(pageNumber, line.line_number, lineLayout)
      : this.olderLineWidths[lineLayout](key) || 1;
    // @ai-end

    return {
      lineType,
      lineWidthRatio,
      isCentered: line.is_centered === 1,
    };
  }

  /**
   * Analyze text of a line: find word boundaries, classify spaces
   */
  analyzeText(pageNumber: number, lineIndex: number): LineTextInfo {
    const key = `${pageNumber}:${lineIndex}`;
    const cached = this.lineTextInfoCache.get(key);
    if (cached) return cached;

    // @ai-start
    const lineTextInfo = this.analyzeLine(
      this.getLineText(pageNumber, lineIndex),
      false,
    );
    this.lineTextInfoCache.set(key, lineTextInfo);
    return lineTextInfo;
  }

  /**
   * A line as the stock layout sets it (dkStockLayout.ts): the line text with
   * a space after each rub' el hizb mark, and the words and spaces of that
   * text. JustService justifies this text for a stock family, and SkiaLine
   * draws it; `toStockIndex` / `toSourceIndex` map between it and the line
   * text every overlay indexes into.
   */
  getStockLine(
    pageNumber: number,
    lineIndex: number,
    fontFamily?: string,
  ): StockLine {
    const madina = fontFamily !== INDOPAK_FAMILY;
    const key = `${pageNumber}:${lineIndex}${madina ? '' : ':indopak'}`;
    const cached = this.stockLineCache.get(key);
    if (cached) return cached;

    const line = this.stockLineOf(
      this.getLineText(pageNumber, lineIndex),
      fontFamily,
    );
    this.stockLineCache.set(key, line);
    return line;
  }

  /**
   * A line text as the stock layout sets it (getStockLine, not cached).
   * `fontFamily`: the New Madina rules (the space inside a word, the
   * narrower verse gaps, a standalone hamza kept in its subword) are set for
   * every family but the IndoPak one, which keeps the reference's.
   */
  stockLineOf(lineText: string, fontFamily?: string): StockLine {
    const {text, insertedSpaces} = stockLineText(lineText);
    const madina = fontFamily !== INDOPAK_FAMILY;
    return {text, insertedSpaces, info: this.analyzeLine(text, true, madina)};
  }

  /**
   * Words and spaces of a line's text. `stock`: the space after a rub' el
   * hizb mark is of the verse-number kind (it stretches like the one beside
   * a verse number), as the stock layout sets it.
   */
  private analyzeLine(
    lineText: string,
    stock: boolean,
    madina = stock,
  ): LineTextInfo {
    // @ai-end
    const lineTextInfo: LineTextInfo = {
      ayaSpaceIndexes: [],
      simpleSpaceIndexes: [],
      wordInfos: [],
      spaces: new Map(),
    };

    if (!lineText) {
      return lineTextInfo; // @ai
    }

    let currentWord: WordInfo = {
      text: '',
      startIndex: 0,
      endIndex: -1,
      baseText: '',
      baseIndexes: [],
      subwords: [{baseText: '', baseIndexes: []}],
    };
    lineTextInfo.wordInfos.push(currentWord);

    for (let i = 0; i < lineText.length; i++) {
      const char = lineText.charAt(i);
      // @ai-start
      if (madina && char === ' ' && isInnerWordSpace(lineText, i)) {
        // A space inside one word: it stays in the word at the font's width.
        currentWord.text += char;
        currentWord.endIndex = i;
        continue;
      }
      // @ai-end
      if (char === ' ') {
        // Classify space type
        // Aya space: before verse end marker ۝ (U+06DD) or after Arabic-Indic digit
        const prevCharCode = i > 0 ? lineText.charCodeAt(i - 1) : 0;
        const nextCharCode =
          i < lineText.length - 1 ? lineText.charCodeAt(i + 1) : 0;

        if (
          (prevCharCode >= 0x0660 && prevCharCode <= 0x0669) ||
          nextCharCode === 0x06dd ||
          (stock && followsRubElHizb(lineText, i)) // @ai
        ) {
          lineTextInfo.ayaSpaceIndexes.push(i);
          lineTextInfo.spaces.set(i, SpaceType.Aya);
          // @ai-start
          const kern = madina ? stockSpaceKern(lineText, i) : 0;
          if (kern > 0) {
            (lineTextInfo.spaceKerns ??= new Map()).set(i, kern);
          }
          // @ai-end
        } else {
          lineTextInfo.simpleSpaceIndexes.push(i);
          lineTextInfo.spaces.set(i, SpaceType.Simple);
        }

        currentWord = {
          text: '',
          startIndex: i + 1,
          endIndex: i,
          baseText: '',
          baseIndexes: [],
          subwords: [{baseText: '', baseIndexes: []}],
        };
        lineTextInfo.wordInfos.push(currentWord);
      } else {
        currentWord.text += char;
        if (this.bases.has(char.charCodeAt(0))) {
          currentWord.baseText += char;
          const posInWord = i - currentWord.startIndex;
          currentWord.baseIndexes.push(posInWord);

          // Subword decomposition: hamza starts a new subword before itself.
          // @ai-start
          // A stock line keeps a standalone hamza in the subword before it
          // and ends that subword after it, like any letter that does not
          // join the next one, so the letter before the hamza is not the end
          // of a subword: a final yeh or feh before it (شَيْءٍ, دِفْءࣱ) is not
          // lengthened as a word's last letter.
          let isHamza = false;
          if (char === 'ء' && !madina) {
            // @ai-end
            currentWord.subwords.push({baseText: '', baseIndexes: []});
            isHamza = true;
          }

          const subWord = currentWord.subwords[currentWord.subwords.length - 1];
          subWord.baseText += char;
          subWord.baseIndexes.push(posInWord);

          // Right-non-joining letters end the current subword
          if (
            i < lineText.length - 1 &&
            rightNoJoinLetters.includes(char) &&
            !isHamza
          ) {
            currentWord.subwords.push({baseText: '', baseIndexes: []});
          }
        }
        currentWord.endIndex = i;
      }
    }

    return lineTextInfo; // @ai
  }

  /**
   * Check if the character at the given index is the last base letter in the text
   */
  isLastBase(text: string, index: number): boolean {
    for (let charIndex = index + 1; charIndex < text.length; charIndex++) {
      if (this.bases.has(text.charCodeAt(charIndex))) {
        return false;
      }
    }
    return true;
  }

  /**
   * Count base letters in text
   */
  nbBases(text: string): number {
    let nb = 0;
    for (let charIndex = 0; charIndex < text.length; charIndex++) {
      if (this.bases.has(text.charCodeAt(charIndex))) {
        nb++;
      }
    }
    return nb;
  }
}

export const quranTextService = new QuranTextService();
