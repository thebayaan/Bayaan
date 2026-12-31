import React, {useEffect, useMemo} from 'react';
import {
  Canvas,
  Paragraph,
  Group,
  Rect, // @ai
  RoundedRect,
  Skia,
  TextHeightBehavior,
  TextDirection,
  TextAlign, // @ai
  type SkParagraph, // @ai
  type SkParagraphStyle, // @ai
  type SkTypefaceFontProvider,
  type SkTextStyle,
  type SkColor,
} from '@shopify/react-native-skia';
import {getTextAllahNameCharMap} from '@/services/mushaf/AllahNameHighlightService';
import {layoutWords} from '@/services/mushaf/lineWordSpans';
import {
  tajweedColors,
  REWAYAH_DIFF_BACKGROUND,
} from '@/constants/tajweedColors';
import type {IndexedTajweedData} from '@/utils/tajweedLoader';
import type {DKWordInfo} from '@/services/mushaf/DigitalKhattDataService';
import type {
  MushafArabicTextWeight,
  RewayahId,
} from '@/store/mushafSettingsStore';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {
  useRewayahWords,
  type RewayahWordsStatus, // @ai
} from '@/hooks/useRewayahWords';
import {
  createTextStrokePaint,
  getArabicTextWeightStrokeWidth,
} from '@/utils/skiaTextWeight';
import {disposeAfterPendingDraws} from '@/utils/skiaDeferredDispose';
import {computeVerseCharRuleMap, computeVerseDiffRanges} from './verseOverlays';

const paragraphStyle: SkParagraphStyle = {
  textHeightBehavior: TextHeightBehavior.DisableAll,
  textDirection: TextDirection.RTL,
};

// @ai-start
// Optional paragraph alignment. Absent: the RTL default (right edge), the
// same style object as before, so existing callers are unchanged.
export type SkiaVerseTextAlign = 'left' | 'right' | 'center';

function paragraphStyleFor(align?: SkiaVerseTextAlign): SkParagraphStyle {
  if (!align) return paragraphStyle;
  const textAlign =
    align === 'center'
      ? TextAlign.Center
      : align === 'left'
        ? TextAlign.Left
        : TextAlign.Right;
  return {...paragraphStyle, textAlign};
}
// @ai-end

// Corner radius for the rewayah-diff background tint; matches SkiaLine's
// 4px so list-mode and page-mode highlights look identical.
const DIFF_BG_RADIUS = 4;

const EMPTY_WORDS: DKWordInfo[] = [];

// @ai-start
interface CharRange {
  start: number;
  end: number;
}

/** Where inclusive character ranges are drawn; null when nowhere. */
function rectsOf(paragraph: SkParagraph, ranges: readonly CharRange[]) {
  const rects: {x: number; y: number; width: number; height: number}[] = [];
  for (const range of ranges) {
    try {
      // getRectsForRange uses a half-open range [start, end).
      for (const rect of paragraph.getRectsForRange(
        range.start,
        range.end + 1,
      )) {
        rects.push({
          x: rect.x,
          y: rect.y,
          width: rect.width,
          height: rect.height,
        });
      }
    } catch {
      // One bad range must not hide the others.
    }
  }
  return rects.length > 0 ? rects : null;
}
// @ai-end

interface SkiaVerseTextProps {
  verseKey?: string;
  text?: string;
  fontMgr: SkTypefaceFontProvider;
  fontFamily: string;
  fontSize: number;
  textColor: string;
  showTajweed: boolean;
  width: number;
  indexedTajweedData: IndexedTajweedData | null;
  arabicTextWeight?: MushafArabicTextWeight;
  showAllahNameHighlight?: boolean;
  allahNameHighlightColor?: string;
  /** Render text from this rewayah's DK words DB instead of the active
   *  mushaf one. Used by the player to show text matching the currently
   *  playing reciter's rewayah. Ignored if `text` prop is provided. */
  rewayah?: RewayahId;
  /** Rendered (instead of nothing) while the verse's words cannot be drawn
   *  yet: still loading, or failed / unavailable. @ai */
  renderPlaceholder?: (status: RewayahWordsStatus) => React.ReactNode;
  // @ai-start
  /** Draw exactly these words of `rewayah` (a rewayah verse row's own slots,
   *  verseUnitRows.ts) instead of reading `verseKey`'s words; overlays apply
   *  as usual. `verseKey` then only names the Hafs verse for Hafs tajweed
   *  (a Hafs verse row). Ignored if `text` is provided. */
  words?: readonly DKWordInfo[];
  /** Paragraph alignment; omitted keeps the RTL default (right edge). */
  textAlign?: SkiaVerseTextAlign;
  // @ai-end
  // @ai-start
  /** Inclusive character ranges of the rendered text to tint (the words a
   *  search matched), drawn under the text like the rewayah-diff tint. */
  highlightRanges?: readonly CharRange[];
  highlightColor?: string;
  /** Inclusive character ranges that stand out among the tinted ones: tinted
   *  once more, with a line under them in the color of the text, so that they
   *  are not told apart by color alone. Needs `highlightColor`. */
  markRanges?: readonly CharRange[];
  // @ai-end
}

const SkiaVerseText: React.FC<SkiaVerseTextProps> = ({
  verseKey,
  text,
  fontMgr,
  fontFamily,
  fontSize,
  textColor,
  showTajweed,
  width,
  indexedTajweedData,
  arabicTextWeight = 'normal',
  showAllahNameHighlight = false,
  allahNameHighlightColor,
  rewayah,
  renderPlaceholder, // @ai
  words: givenWords, // @ai
  textAlign, // @ai
  highlightRanges, // @ai
  highlightColor, // @ai
  markRanges, // @ai
}) => {
  // When no explicit prop, follow the mushaf setting. This is the mushaf
  // list-mode / preview case; the player passes an explicit prop.
  const mushafRewayah = useMushafSettingsStore(s => s.rewayah);
  const effectiveRewayah = (rewayah ?? mushafRewayah) as Parameters<
    typeof useRewayahWords
  >[1];

  // Reactive read; re-renders when the requested rewayah's cache transitions
  // from loading → ready (or the words cache changes). Only queried when
  // `text` isn't provided directly.
  const {words: verseWords, status} = useRewayahWords(
    text !== undefined || givenWords ? null : (verseKey ?? null), // @ai
    effectiveRewayah,
  );
  // @ai — a verse row's own words, else the words of `verseKey`.
  const words = givenWords ?? verseWords;
  // The rendered verse string: blank slots skipped, single spaces, multi-token
  // slots whole. Every overlay below indexes into this exact string.
  const wordsText = useMemo(() => layoutWords(words).text, [words]);
  const verseText = text ?? (status === 'ready' ? wordsText : '');

  // Pre-built `text` inputs (share card / similar-verse snippets) have no
  // per-word metadata, so no tajweed or rewayah highlight applies to them.
  const showRewayahDiffs = useMushafSettingsStore(s => s.showRewayahDiffs);
  const textProvided = text !== undefined;
  const overlayWords = textProvided ? EMPTY_WORDS : words;

  // Char→rule map: Hafs tajweed base layer (Hafs text only) + rewayah
  // foreground categories / silah on top (only with 'Show differences' on
  // and for the active mushaf rewayah, whose diff data is loaded). Same
  // precedence as SkiaPage / ContinuousMushafView.
  const charToRule = useMemo(
    () =>
      textProvided
        ? null
        : computeVerseCharRuleMap({
            verseKey,
            words: overlayWords,
            rewayah: effectiveRewayah,
            mushafRewayah,
            showTajweed,
            indexedTajweedData,
            showRewayahDiffs,
          }),
    [
      textProvided,
      verseKey,
      overlayWords,
      effectiveRewayah,
      mushafRewayah,
      showTajweed,
      indexedTajweedData,
      showRewayahDiffs,
    ],
  );

  const charToAllahHighlight = useMemo(() => {
    if (!showAllahNameHighlight || !allahNameHighlightColor || !verseText) {
      return null;
    }
    return getTextAllahNameCharMap(verseText);
  }, [showAllahNameHighlight, allahNameHighlightColor, verseText]);

  const built = useMemo(() => {
    if (!verseText || width <= 0) {
      return {paragraph: null, strokeParagraph: null, height: 0, yOffset: 0};
    }

    const color = Skia.Color(textColor);
    const strokeWidth = getArabicTextWeightStrokeWidth(
      arabicTextWeight,
      fontSize,
    );
    const yOffset = Math.ceil(strokeWidth);
    const baseStyle: SkTextStyle = {
      color,
      fontFamilies: [fontFamily],
      fontSize,
    };

    const buildParagraph = (withStroke: boolean) => {
      const builder = Skia.ParagraphBuilder.Make(
        paragraphStyleFor(textAlign), // @ai
        fontMgr,
      );
      const strokePaint = withStroke
        ? createTextStrokePaint(color, strokeWidth)
        : undefined;

      try {
        const pushStyle = (style: SkTextStyle, styleColor: SkColor) => {
          if (strokePaint) {
            strokePaint.setColor?.(styleColor);
            builder.pushStyle(style, strokePaint);
          } else {
            builder.pushStyle(style);
          }
        };

        pushStyle(baseStyle, color);

        for (let i = 0; i < verseText.length; i++) {
          const char = verseText.charAt(i);
          const allahHighlight = charToAllahHighlight?.has(i);
          const rule = charToRule?.get(i);
          const resolvedColor = allahHighlight
            ? allahNameHighlightColor
            : rule && tajweedColors[rule]
              ? tajweedColors[rule]
              : null;

          if (resolvedColor) {
            const charColor = Skia.Color(resolvedColor);
            const charStyle: SkTextStyle = {
              ...baseStyle,
              color: charColor,
            };
            pushStyle(charStyle, charColor);
            builder.addText(char);
            builder.pop();
          } else {
            builder.addText(char);
          }
        }

        builder.pop();
        const p = builder.build();
        p.layout(width);
        return p;
      } finally {
        strokePaint?.dispose?.();
        builder?.dispose?.();
      }
    };

    const p = buildParagraph(false);
    const strokeP = strokeWidth > 0 ? buildParagraph(true) : null;
    return {
      paragraph: p,
      strokeParagraph: strokeP,
      height: p.getHeight() + yOffset * 2,
      yOffset,
    };
  }, [
    verseText,
    width,
    textColor,
    fontFamily,
    fontSize,
    fontMgr,
    charToRule,
    charToAllahHighlight,
    arabicTextWeight,
    allahNameHighlightColor,
    textAlign, // @ai
  ]);

  const {paragraph, strokeParagraph, height, yOffset} = built;

  // SkParagraph holds native memory that JS GC does not reclaim. Dispose the
  // previous paragraphs when the memo recomputes (and on unmount). The cleanup
  // runs with the prior `built` value, so the paragraph being rendered this
  // frame is never disposed early.
  //
  // The dispose is DEFERRED behind a worklets UI-queue barrier. A direct
  // dispose frees a paragraph that a queued Skia draw still holds, and the UI
  // thread then aborts the app. See `utils/skiaDeferredDispose.ts`.
  useEffect(() => {
    return () => {
      disposeAfterPendingDraws([built.paragraph, built.strokeParagraph]); // @ai
    };
  }, [built]);

  // Rewayah diff backgrounds: whole-word variants (differs from Hafs), drawn
  // under the text. Same data and gates as the page renderers (which use
  // getDiffRangesForLine), over the verse-level word list; a trailing inline
  // verse marker is never tinted.
  const diffBgRects = useMemo(() => {
    if (!paragraph || textProvided) return null;
    const ranges = computeVerseDiffRanges({
      words: overlayWords,
      rewayah: effectiveRewayah,
      mushafRewayah,
      showRewayahDiffs,
    });
    if (ranges.length === 0) return null;

    const rects: Array<{
      x: number;
      y: number;
      width: number;
      height: number;
    }> = [];
    for (const r of ranges) {
      try {
        // getRectsForRange uses a half-open range [start, end).
        const skRects = paragraph.getRectsForRange(r.start, r.end + 1);
        for (const rect of skRects) {
          rects.push({
            x: rect.x,
            y: rect.y,
            width: rect.width,
            height: rect.height,
          });
        }
      } catch {
        // Ignore per-range failures; don't want one bad range to wipe
        // the whole set of highlights on this verse.
      }
    }
    return rects.length > 0 ? rects : null;
  }, [
    paragraph,
    textProvided,
    showRewayahDiffs,
    effectiveRewayah,
    mushafRewayah,
    overlayWords,
  ]);

  // @ai-start
  // The given character ranges, under the text.
  const highlightRects = useMemo(
    () =>
      paragraph && highlightColor && highlightRanges
        ? rectsOf(paragraph, highlightRanges)
        : null,
    [paragraph, highlightRanges, highlightColor],
  );
  const markRects = useMemo(
    () =>
      paragraph && highlightColor && markRanges
        ? rectsOf(paragraph, markRanges)
        : null,
    [paragraph, markRanges, highlightColor],
  );
  const markLine = Math.max(2, fontSize / 8);
  // @ai-end

  if (!paragraph || width <= 0) {
    return renderPlaceholder ? <>{renderPlaceholder(status)}</> : null; // @ai
  }

  return (
    <Canvas pointerEvents="none" style={{width, height, direction: 'rtl'}}>
      {/* @ai-start */}
      {highlightRects && highlightColor && (
        <Group>
          {highlightRects.map((rect, i) => (
            <RoundedRect
              key={i}
              x={rect.x}
              y={rect.y + yOffset}
              width={rect.width}
              height={rect.height}
              r={DIFF_BG_RADIUS}
              color={highlightColor}
            />
          ))}
        </Group>
      )}
      {markRects && highlightColor && (
        <Group>
          {markRects.map((rect, i) => (
            <Group key={i}>
              <RoundedRect
                x={rect.x}
                y={rect.y + yOffset}
                width={rect.width}
                height={rect.height}
                r={DIFF_BG_RADIUS}
                color={highlightColor}
              />
              <Rect
                x={rect.x}
                y={rect.y + yOffset + rect.height - markLine}
                width={rect.width}
                height={markLine}
                color={textColor}
              />
            </Group>
          ))}
        </Group>
      )}
      {/* @ai-end */}
      {diffBgRects && (
        <Group>
          {diffBgRects.map((rect, i) => (
            <RoundedRect
              key={i}
              x={rect.x}
              y={rect.y + yOffset}
              width={rect.width}
              height={rect.height}
              r={DIFF_BG_RADIUS}
              color={REWAYAH_DIFF_BACKGROUND}
            />
          ))}
        </Group>
      )}
      {strokeParagraph && (
        <Paragraph
          paragraph={strokeParagraph}
          x={0}
          y={yOffset}
          width={width}
        />
      )}
      <Paragraph paragraph={paragraph} x={0} y={yOffset} width={width} />
    </Canvas>
  );
};

export default React.memo(SkiaVerseText);
