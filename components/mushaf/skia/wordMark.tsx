// @ai-generated
/**
 * Qariah (#847, word highlight B): the word mark of one Mushaf line.
 *
 * Owner decision 2026-11-12 (`planning/ux/mushaf-word-highlight/decision.md`):
 * only the current word has a tint, `text` at 30 % (light) and 28 % (dark),
 * with no ayah tint while a timed word is lit (`usePlaybackWordLit`, the page
 * renderers). No fade: the mark moves at once. Each mark is drawn to the
 * glyph band of its line, exactly as SkiaLine clamps the ayah tint (critique
 * round 2, finding 1).
 *
 * Each SkiaLine subscribes to the mark store with a selector of its own line
 * (useLineWordMark), so a new word redraws only the line that loses the mark
 * and the line that gets it: no page render, no paragraph build.
 */
import React, {useMemo} from 'react';
import {Group, RoundedRect, type SkParagraph} from '@shopify/react-native-skia';
import Color from 'color';
import {useTheme} from '@/hooks/useTheme';
import {quranTextService} from '@/services/mushaf/QuranTextService';
import {useMushafWordMarkStore} from '@/store/mushafWordMarkStore';
import {
  clampBandToSlot,
  clampRectToBand,
  mergeTouchingRects,
  rectsBand,
  shortestRectBand,
  type LineBand,
} from './justifiedSpace';

/** `--word-alone` of the approved mock (`mocks/base.css`). */
export function wordMarkColor(textColor: string, isDarkMode: boolean): string {
  return Color(textColor)
    .alpha(isDarkMode ? 0.28 : 0.3)
    .toString();
}

export interface CharRange {
  start: number;
  end: number;
}

/**
 * The marked character range of this line (inclusive), or null. Changes
 * only when the mark comes to this line, moves on it, or leaves it.
 */
export function useLineWordMarkRange(
  pageNumber: number,
  lineIndex: number,
  textIdentity: string | null | undefined,
): CharRange | null {
  const packed = useMushafWordMarkStore(s => {
    const mark = s.mark;
    if (!mark || mark.pageNumber !== pageNumber) return '';
    if (mark.lineIndex !== lineIndex) return '';
    // The place was found in other text (a rewayah switch, a data reload).
    if (textIdentity !== undefined && mark.textIdentity !== textIdentity) {
      return '';
    }
    return `${mark.start}:${mark.end}`;
  });
  return useMemo(() => {
    if (!packed) return null;
    const [start, end] = packed.split(':').map(Number);
    return {start, end};
  }, [packed]);
}

export interface MarkRect {
  x: number;
  y: number;
  width: number;
  height: number;
}

/**
 * The rects of `range` in a line's paragraph, clamped to the line's glyph
 * band in its slot: the band of the line's first word, as SkiaLine finds it
 * for the ayah tint (a justified space's rect is taller than the words).
 * `slotTop` is the slot's top relative to the paragraph (yPos -
 * adjustedYPos). Touching rects merge into one.
 */
export function wordMarkRects(
  paragraph: SkParagraph,
  pageNumber: number,
  lineIndex: number,
  range: CharRange,
  slotTop: number,
  lineHeight: number | undefined,
): MarkRect[] {
  const firstWord = quranTextService.analyzeText(pageNumber, lineIndex)
    .wordInfos[0];
  let band: LineBand | null = null;
  if (firstWord) {
    try {
      band = rectsBand(
        paragraph.getRectsForRange(
          firstWord.startIndex,
          firstWord.endIndex + 1,
        ),
      );
    } catch {
      band = null;
    }
  }
  let skRects: MarkRect[];
  try {
    skRects = paragraph
      .getRectsForRange(range.start, range.end + 1)
      .map(r => ({x: r.x, y: r.y, width: r.width, height: r.height}));
  } catch {
    return [];
  }
  const markBand = clampBandToSlot(
    band ?? shortestRectBand(skRects),
    slotTop,
    lineHeight,
  );
  return mergeTouchingRects(
    skRects.map(rect => clampRectToBand(rect, markBand)),
  ).filter(rect => rect.width > 0 && rect.height > 0);
}

export interface LineWordMarkInput {
  paragraph: SkParagraph | null | undefined;
  pageNumber: number;
  lineIndex: number;
  textIdentity: string | null | undefined;
  textColor: string;
  /** Where SkiaLine draws the paragraph. */
  xPos: number;
  yPos: number;
  adjustedYPos: number;
  lineHeight: number | undefined;
}

/**
 * The word mark of a line as a Skia element to draw under its text, or
 * null when the mark is not on this line.
 */
export function useLineWordMark(
  input: LineWordMarkInput,
): React.ReactElement | null {
  const {
    paragraph,
    pageNumber,
    lineIndex,
    textIdentity,
    textColor,
    xPos,
    yPos,
    adjustedYPos,
    lineHeight,
  } = input;
  const range = useLineWordMarkRange(pageNumber, lineIndex, textIdentity);
  const {isDarkMode} = useTheme();
  const color = useMemo(
    () => wordMarkColor(textColor, isDarkMode),
    [textColor, isDarkMode],
  );
  const rects = useMemo(
    () =>
      paragraph && range
        ? wordMarkRects(
            paragraph,
            pageNumber,
            lineIndex,
            range,
            yPos - adjustedYPos,
            lineHeight,
          )
        : null,
    [paragraph, range, pageNumber, lineIndex, yPos, adjustedYPos, lineHeight],
  );
  return useMemo(() => {
    if (!rects || rects.length === 0) return null;
    return (
      <Group>
        {rects.map((rect, i) => (
          <RoundedRect
            key={i}
            x={xPos + rect.x}
            y={adjustedYPos + rect.y}
            width={rect.width}
            height={rect.height}
            r={4}
            color={color}
          />
        ))}
      </Group>
    );
  }, [rects, xPos, adjustedYPos, color]);
}
