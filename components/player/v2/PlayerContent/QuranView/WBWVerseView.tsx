import React, {
  memo,
  useCallback,
  useEffect,
  useMemo,
  useState,
  useSyncExternalStore,
} from 'react';
import {
  PixelRatio,
  Pressable,
  StyleSheet,
  Text,
  View,
  type GestureResponderEvent,
  type LayoutChangeEvent,
} from 'react-native';
import {moderateScale, verticalScale} from '@/utils/scale';
import {
  Canvas,
  Paragraph,
  Skia,
  TextHeightBehavior,
  TextDirection,
  type SkTypefaceFontProvider,
  type SkTextStyle,
  type SkColor,
} from '@shopify/react-native-skia';
import Color from 'color';
import type {DKWordInfo} from '@/services/mushaf/DigitalKhattDataService';
import {wbwDataService, type WBWWord} from '@/services/wbw/WBWDataService';
import {
  getWbwGlossDirection,
  getWbwLanguageConfig,
  type WbwDirection,
  type WbwLanguageCode,
} from '@/services/wbw/wbwLanguages';
import {resolveUiFontFamily} from '@/i18n/fonts';
import {alignDkWithWbw} from '@/services/wbw/wordAlignment'; // @ai
import {useRewayahWords} from '@/hooks/useRewayahWords';
import {useTheme} from '@/hooks/useTheme';
import {mediumHaptics} from '@/utils/haptics';
import {
  alignWordTajweed,
  detectWordTafkhim,
} from '@/services/mushaf/TajweedAlignmentService';
import {wordContainsAllahName} from '@/services/mushaf/AllahNameHighlightService';
import {tajweedColors} from '@/constants/tajweedColors';
import type {IndexedTajweedData} from '@/utils/tajweedLoader';
import {slotTajweedSegments} from '@/utils/quranWordPositions';
import type {
  MushafArabicTextWeight,
  RewayahId,
} from '@/store/mushafSettingsStore';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {
  createTextStrokePaint,
  getArabicTextWeightStrokeWidth,
} from '@/utils/skiaTextWeight';
import {disposeAfterPendingDraws} from '@/utils/skiaDeferredDispose';
// @ai-start
import {useTranslation} from 'react-i18next';
import {forceLTR} from '@/utils/rtl';
// @ai-end

// --- Constants ---

const skParagraphStyle = {
  textHeightBehavior: TextHeightBehavior.DisableAll,
  textDirection: TextDirection.RTL,
};

const GAP = moderateScale(16);
const DIVIDER_MARGIN = verticalScale(4);
const DIVIDER_TOTAL_H = DIVIDER_MARGIN * 2 + StyleSheet.hairlineWidth;
const TRANSLIT_LINE_H = moderateScale(14);
const TRANS_LINE_H = moderateScale(14);
const TRANS_LINE_H_NON_LATIN = moderateScale(17);
const PADDING_VERTICAL = verticalScale(8);
const TRANS_FONT_SIZE = moderateScale(11);
const TRANSLIT_FONT_SIZE = moderateScale(10.5);
const MIN_COL_WIDTH = moderateScale(36);
const HIGHLIGHT_PADDING = moderateScale(4);
const HIGHLIGHT_RADIUS = moderateScale(6);
// Metal GPU textures are limited to 8192 physical pixels.
// Divide by device pixel ratio to get safe logical-point limit.
const MAX_CANVAS_HEIGHT = Math.floor(8192 / PixelRatio.get()) - 100;

// --- Types ---

interface WBWVerseViewProps {
  verseKey: string;
  textColor: string;
  arabicFontSize: number;
  dkFontFamily: string;
  fontMgr: SkTypefaceFontProvider | null;
  showTranslation: boolean;
  showTransliteration: boolean;
  onWordPress: (position: number) => void;
  selectedWordPosition: number | null;
  showTajweed: boolean;
  indexedTajweedData: IndexedTajweedData | null;
  arabicTextWeight?: MushafArabicTextWeight;
  showAllahNameHighlight?: boolean;
  allahNameHighlightColor?: string;
  onTap?: () => void;
  onLongPress?: () => void;
  /** Select a word with a plain tap instead of a long press (the i'rab
   *  view, where tapping a word is the whole interaction). */
  selectOnTap?: boolean;
  /** Context rewayah (player track or mushaf setting). Word-by-word data
   *  is Hafs-only, so the Arabic here is always rendered in Hafs — this
   *  prop only drives the "Showing Hafs" disclosure label. */
  rewayah?: RewayahId;
  // @ai-start
  /** Show only the Hafs words at these word positions of `verseKey`
   *  (inclusive; the verse-end marker when its slot is in range): the part of
   *  a Hafs verse that one rewayah verse row holds (verseUnitRows.ts). The
   *  words are matched over the whole verse first, so the slice keeps the
   *  whole verse's pairing. Omitted: the whole verse. */
  wordRange?: {first: number; last: number};
  /** Disclosure text in a non-Hafs context instead of "Word-by-word shown in
   *  Hafs" (a verse row names the Hafs verse, e.g. "... in Hafs 1:7"). */
  hafsNotice?: string;
  /** Optional fallback writing direction for WBW gloss text when words do not
   *  carry an explicit `translationLanguage` (e.g. `'rtl'` for Urdu/Persian). */
  translationDirection?: WbwDirection;
  // @ai-end
}

interface MatchedWord {
  dkWord: DKWordInfo;
  wbwWord: WBWWord;
}

interface PositionedWord {
  paragraph: ReturnType<ReturnType<typeof Skia.ParagraphBuilder.Make>['build']>;
  strokeParagraph: ReturnType<
    ReturnType<typeof Skia.ParagraphBuilder.Make>['build']
  > | null;
  arabicWidth: number;
  arabicHeight: number;
  columnWidth: number;
  x: number;
  y: number;
  totalItemHeight: number;
  /** DK word position — always unique, used as React key */
  dkPosition: number;
  /** WBW word position: what onWordPress reports for this word */
  position: number;
  translation: string;
  transliteration: string;
  isEndMarker: boolean;
}

interface ComputedLayout {
  items: PositionedWord[];
  totalHeight: number;
}

// --- Helpers ---

function buildParagraph(
  text: string,
  fontMgr: SkTypefaceFontProvider,
  fontFamily: string,
  fontSize: number,
  textColor: string,
  charToRule?: Map<number, string> | null,
  arabicTextWeight: MushafArabicTextWeight = 'normal',
  allahNameHighlightColor?: string,
) {
  const baseColor = Skia.Color(allahNameHighlightColor || textColor);
  const strokeWidth = getArabicTextWeightStrokeWidth(
    arabicTextWeight,
    fontSize,
  );
  const baseStyle = {
    color: baseColor,
    fontFamilies: [fontFamily],
    fontSize,
  };

  const build = (withStroke: boolean) => {
    const builder = Skia.ParagraphBuilder.Make(skParagraphStyle, fontMgr);

    const pushStyle = (style: SkTextStyle, styleColor: SkColor) => {
      const strokePaint = withStroke
        ? createTextStrokePaint(styleColor, strokeWidth)
        : undefined;
      if (strokePaint) {
        builder.pushStyle(style, strokePaint);
      } else {
        builder.pushStyle(style);
      }
    };

    pushStyle(baseStyle, baseColor);

    if (allahNameHighlightColor || (charToRule && charToRule.size > 0)) {
      // Per-character tajweed coloring, with Allah-name override taking priority.
      for (let i = 0; i < text.length; i++) {
        const rule = charToRule?.get(i);
        const resolvedColor =
          allahNameHighlightColor ||
          (rule && tajweedColors[rule] ? tajweedColors[rule] : null);
        if (resolvedColor) {
          const charColor = Skia.Color(resolvedColor);
          pushStyle(
            {
              ...baseStyle,
              color: charColor,
            },
            charColor,
          );
          builder.addText(text.charAt(i));
          builder.pop();
        } else {
          builder.addText(text.charAt(i));
        }
      }
    } else {
      builder.addText(text);
    }

    builder.pop();
    const p = builder.build();
    p.layout(1000); // Large width, single word never wraps
    return p;
  };

  const p = build(false);
  const strokeP = strokeWidth > 0 ? build(true) : null;
  return {
    paragraph: p,
    strokeParagraph: strokeP,
    width: Math.ceil(p.getLongestLine()) + 1,
    height: p.getHeight(),
  };
}

const skLTRParagraphStyle = {
  textHeightBehavior: TextHeightBehavior.DisableAll,
  textDirection: TextDirection.LTR,
};

function measureTextWidth(
  text: string,
  fontMgr: SkTypefaceFontProvider,
  fontSize: number,
  direction: WbwDirection = 'ltr',
  translationLanguage?: WbwLanguageCode,
): number {
  const isRtl = direction === 'rtl';
  const builder = Skia.ParagraphBuilder.Make(
    isRtl ? skParagraphStyle : skLTRParagraphStyle,
    fontMgr,
  );
  builder.pushStyle({
    fontFamilies: isRtl
      ? ['PlexSansArabicSemiBold', 'ManropeRegular']
      : ['ManropeRegular'],
    fontSize,
  });
  builder.addText(text);
  builder.pop();
  const p = builder.build();
  // This SkParagraph is built only to measure; dispose its native memory
  // before returning so it doesn't leak on every recompute.
  let measured: number;
  try {
    p.layout(10000);
    measured = Math.ceil(p.getLongestLine()) + 1;
  } finally {
    p.dispose();
  }
  // Bundled Skia fontMgr carries Latin + Arabic typefaces only; Indic glosses
  // (Bengali, Hindi, Tamil) render via OS system font in RN Text, so ensure a
  // conservative width floor so columns never clip.
  const script = translationLanguage
    ? getWbwLanguageConfig(translationLanguage)?.script
    : undefined;
  if (script === 'Beng' || script === 'Deva' || script === 'Taml') {
    return Math.max(measured, Math.ceil(text.length * fontSize * 0.68));
  }
  return measured;
}

function computeColumnWidth(
  arabicWidth: number,
  translation: string,
  transliteration: string,
  showTranslation: boolean,
  showTransliteration: boolean,
  fontMgr: SkTypefaceFontProvider,
  translationDirection: WbwDirection = 'ltr',
  translationLanguage?: WbwLanguageCode,
): number {
  let maxWidth = arabicWidth;
  if (showTranslation && translation) {
    maxWidth = Math.max(
      maxWidth,
      measureTextWidth(
        translation,
        fontMgr,
        TRANS_FONT_SIZE,
        translationDirection,
        translationLanguage,
      ),
    );
  }
  if (showTransliteration && transliteration) {
    maxWidth = Math.max(
      maxWidth,
      measureTextWidth(transliteration, fontMgr, TRANSLIT_FONT_SIZE),
    );
  }
  // Add small buffer to account for Skia↔RN text measurement differences
  return Math.max(maxWidth + 2, MIN_COL_WIDTH);
}

function computeRTLLayout(
  items: Array<{
    paragraph: ReturnType<
      ReturnType<typeof Skia.ParagraphBuilder.Make>['build']
    >;
    strokeParagraph: ReturnType<
      ReturnType<typeof Skia.ParagraphBuilder.Make>['build']
    > | null;
    arabicWidth: number;
    arabicHeight: number;
    columnWidth: number;
    dkPosition: number;
    position: number;
    translation: string;
    transliteration: string;
    isEndMarker: boolean;
  }>,
  containerWidth: number,
  subTextHeight: number,
): ComputedLayout {
  const positioned: PositionedWord[] = [];
  let cursorX = containerWidth;
  let cursorY = 0;
  let rowMaxHeight = 0;

  for (const item of items) {
    const colWidth = item.columnWidth;
    const itemH = item.arabicHeight + (item.isEndMarker ? 0 : subTextHeight);

    // Wrap to next row if doesn't fit (unless it's the first item in a row)
    if (cursorX - colWidth < 0 && cursorX < containerWidth) {
      cursorY += rowMaxHeight + GAP;
      cursorX = containerWidth;
      rowMaxHeight = 0;
    }

    cursorX -= colWidth;

    positioned.push({
      ...item,
      x: cursorX,
      y: cursorY,
      totalItemHeight: itemH,
    });

    rowMaxHeight = Math.max(rowMaxHeight, itemH);
    cursorX -= GAP;
  }

  return {
    items: positioned,
    totalHeight: cursorY + rowMaxHeight,
  };
}

// --- Main component ---

// @ai-start
export const WBWVerseView = memo<WBWVerseViewProps>(
  ({
    verseKey,
    textColor,
    arabicFontSize,
    dkFontFamily,
    fontMgr,
    showTranslation,
    showTransliteration,
    onWordPress,
    selectedWordPosition,
    showTajweed,
    indexedTajweedData,
    arabicTextWeight = 'normal',
    showAllahNameHighlight = false,
    allahNameHighlightColor,
    onTap,
    onLongPress,
    selectOnTap = false,
    rewayah: rewayahProp,
    wordRange, // @ai
    hafsNotice: hafsNoticeText, // @ai
    translationDirection: translationDirectionProp,
  }) => {
    const {t} = useTranslation('player');
    const {theme} = useTheme();
    const [containerWidth, setContainerWidth] = useState(0);
    const activeRewayah = useMushafSettingsStore(s => s.rewayah);
    const contextRewayah = rewayahProp ?? activeRewayah;
    const showingHafsFallback = contextRewayah !== 'hafs';

    // Word-by-word data is Hafs-aligned — always read Hafs DK words so word
    // boundaries match the translation/transliteration payload. The hook
    // lazy-loads Hafs into the side cache when the mushaf is on another
    // rewayah and re-renders (via the DK cache version) once it is ready, so
    // the grid never stays on the empty pre-load word list.
    const {words: dkWords} = useRewayahWords(verseKey, 'hafs');

    // Subscribe to localized WBW updates (guarded so minimal unit-test mocks keep working).
    const subscribeWbw = useCallback(
      (listener: () => void) =>
        wbwDataService.subscribeCacheChanges?.(listener) ?? (() => undefined),
      [],
    );
    const getWbwVersion = useCallback(
      () => wbwDataService.getCacheVersion?.() ?? 0,
      [],
    );
    const wbwCacheVersion = useSyncExternalStore(
      subscribeWbw,
      getWbwVersion,
      getWbwVersion,
    );

    const activeWbwLanguage = wbwDataService.getActiveLanguage?.() ?? 'en';

    // Try sync cache first (localized when ready, or bundled fallback if cached)
    const cachedWords = useMemo(
      () => wbwDataService.getVerseWordsCached(verseKey),
      // eslint-disable-next-line react-hooks/exhaustive-deps -- wbwCacheVersion invalidates on localized load
      [verseKey, wbwCacheVersion],
    );
    const hasFinalSyncWords = Boolean(
      cachedWords &&
      (activeWbwLanguage === 'en' ||
        cachedWords.length === 0 ||
        cachedWords[0].translationLanguage === activeWbwLanguage),
    );

    const [asyncState, setAsyncState] = useState<{
      verseKey: string;
      words: WBWWord[];
    } | null>(null);

    useEffect(() => {
      let cancelled = false;

      if (!hasFinalSyncWords) {
        const localLoad = wbwDataService.getVerseWordsLocal
          ? wbwDataService.getVerseWordsLocal(verseKey)
          : wbwDataService.getVerseWords(verseKey);
        localLoad.then(words => {
          if (!cancelled) setAsyncState({verseKey, words});
        });
      }

      if (
        activeWbwLanguage !== 'en' &&
        wbwDataService.ensureChapterLoaded &&
        !wbwDataService.isVerseLocalized?.(verseKey)
      ) {
        const surah = Number(verseKey.split(':')[0]);
        if (Number.isInteger(surah) && surah >= 1 && surah <= 114) {
          wbwDataService.ensureChapterLoaded(surah).catch(() => undefined);
        }
      }

      return () => {
        cancelled = true;
      };
    }, [verseKey, hasFinalSyncWords, activeWbwLanguage, wbwCacheVersion]);

    const asyncWords =
      asyncState?.verseKey === verseKey ? asyncState.words : null;
    const wbwWords = hasFinalSyncWords
      ? cachedWords
      : (asyncWords ?? cachedWords);

    const effectiveTranslationLanguage: WbwLanguageCode | undefined =
      wbwWords?.[0]?.translationLanguage;
    const effectiveTranslationDirection: WbwDirection =
      effectiveTranslationLanguage
        ? getWbwGlossDirection(effectiveTranslationLanguage)
        : (translationDirectionProp ?? 'ltr');
    const effectiveTranslationScript = effectiveTranslationLanguage
      ? getWbwLanguageConfig(effectiveTranslationLanguage)?.script
      : undefined;
    const isNonLatinGloss =
      effectiveTranslationDirection === 'rtl' ||
      (effectiveTranslationScript !== undefined &&
        effectiveTranslationScript !== 'Latn');
    const translationFontFamily = effectiveTranslationLanguage
      ? resolveUiFontFamily('Manrope-Regular', effectiveTranslationLanguage)
      : 'Manrope-Regular';

    // By value: a new wordRange object with the same range is no change. @ai
    const sliceFirst = wordRange?.first; // @ai
    const sliceLast = wordRange?.last; // @ai

    // @ai-start
    // Pair the DK slots with the WBW words (services/wbw/wordAlignment.ts):
    // 1:1 in order, except where DK writes one WBW word as two slots
    // ("بَعْدَ مَا" in 2:181, 8:6 and 13:37). The end marker is never paired.
    const {matchedWords, verseEndMarker} = useMemo(() => {
      if (!wbwWords || wbwWords.length === 0)
        return {
          matchedWords: [] as MatchedWord[],
          verseEndMarker: null as DKWordInfo | null,
        };

      const {pairs, endMarker} = alignDkWithWbw(dkWords, wbwWords);
      const result: MatchedWord[] = pairs.map(pair => ({
        dkWord: pair.dk,
        wbwWord: pair.wbw,
      }));

      // A verse row's slice: the words (and the end marker) of its own slots.
      if (sliceFirst !== undefined && sliceLast !== undefined) {
        const inRange = (w: DKWordInfo) =>
          w.wordPositionInVerse >= sliceFirst &&
          w.wordPositionInVerse <= sliceLast;
        return {
          matchedWords: result.filter(m => inRange(m.dkWord)),
          verseEndMarker: endMarker && inRange(endMarker) ? endMarker : null,
        };
      }
      // @ai-end
      return {matchedWords: result, verseEndMarker: endMarker};
    }, [dkWords, wbwWords, sliceFirst, sliceLast]); // @ai

    // Derive colors once
    const derivedColors = useMemo(
      () => ({
        divider: Color(theme.colors.text).alpha(0.06).toString(),
        transliteration: Color(theme.colors.textSecondary)
          .alpha(0.5)
          .toString(),
        translation: Color(theme.colors.text).alpha(0.7).toString(),
      }),
      [theme.colors.text, theme.colors.textSecondary],
    );

    const handleLayout = useCallback((e: LayoutChangeEvent) => {
      const w = e.nativeEvent.layout.width;
      setContainerWidth(prev => (Math.abs(prev - w) > 1 ? w : prev));
    }, []);

    // Tajweed word data for this verse (null when tajweed is off)
    const tajweedWords = useMemo(
      () =>
        showTajweed && indexedTajweedData
          ? (indexedTajweedData[verseKey] ?? null)
          : null,
      [showTajweed, indexedTajweedData, verseKey],
    );

    // Build all Skia paragraphs + compute RTL layout in one pass
    const computedLayout = useMemo<ComputedLayout | null>(() => {
      if (!fontMgr || containerWidth <= 0 || matchedWords.length === 0)
        return null;

      const scaledFontSize = moderateScale(arabicFontSize);
      const transLineH = isNonLatinGloss
        ? TRANS_LINE_H_NON_LATIN
        : TRANS_LINE_H;
      const subTextH =
        DIVIDER_TOTAL_H +
        (showTransliteration ? TRANSLIT_LINE_H : 0) +
        (showTranslation ? transLineH : 0);

      const items = matchedWords.map(({dkWord, wbwWord}) => {
        // Compute per-character tajweed rules for this word
        let wordCharToRule: Map<number, string> | null = null;
        if (tajweedWords) {
          const segments = slotTajweedSegments(
            tajweedWords,
            dkWord.wordPositionInVerse,
          );
          wordCharToRule = segments
            ? alignWordTajweed(dkWord.text, segments)
            : detectWordTafkhim(dkWord.text);
        }

        const wordAllahHighlightColor =
          showAllahNameHighlight &&
          allahNameHighlightColor &&
          wordContainsAllahName(dkWord.text)
            ? allahNameHighlightColor
            : undefined;

        const {paragraph, strokeParagraph, width, height} = buildParagraph(
          dkWord.text,
          fontMgr,
          dkFontFamily,
          scaledFontSize,
          textColor,
          wordCharToRule,
          arabicTextWeight,
          wordAllahHighlightColor,
        );
        return {
          paragraph,
          strokeParagraph,
          arabicWidth: width,
          arabicHeight: height,
          columnWidth: computeColumnWidth(
            width,
            wbwWord.translation,
            wbwWord.transliteration,
            showTranslation,
            showTransliteration,
            fontMgr,
            effectiveTranslationDirection,
            effectiveTranslationLanguage,
          ),
          dkPosition: dkWord.wordPositionInVerse,
          position: wbwWord.position,
          translation: wbwWord.translation,
          transliteration: wbwWord.transliteration,
          isEndMarker: false,
        };
      });

      if (verseEndMarker) {
        const {paragraph, strokeParagraph, width, height} = buildParagraph(
          verseEndMarker.text,
          fontMgr,
          dkFontFamily,
          scaledFontSize,
          textColor,
          null,
          arabicTextWeight,
          undefined,
        );
        items.push({
          paragraph,
          strokeParagraph,
          arabicWidth: width,
          arabicHeight: height,
          columnWidth: width,
          dkPosition: verseEndMarker.wordPositionInVerse,
          position: -1,
          translation: '',
          transliteration: '',
          isEndMarker: true,
        });
      }

      return computeRTLLayout(items, containerWidth, subTextH);
    }, [
      fontMgr,
      containerWidth,
      matchedWords,
      verseEndMarker,
      arabicFontSize,
      dkFontFamily,
      textColor,
      showTranslation,
      showTransliteration,
      tajweedWords,
      arabicTextWeight,
      showAllahNameHighlight,
      allahNameHighlightColor,
      effectiveTranslationDirection,
      effectiveTranslationLanguage,
      isNonLatinGloss,
    ]);

    // Each PositionedWord owns Skia paragraphs (native memory JS GC does not
    // reclaim). Dispose the previous layout's paragraphs when the memo
    // recomputes (and on unmount). The cleanup runs with the prior
    // `computedLayout`, so the layout being rendered this frame is untouched.
    //
    // The dispose is DEFERRED behind a worklets UI-queue barrier. A direct
    // dispose frees a paragraph that a queued Skia draw still holds, and the
    // UI thread then aborts the app. See `utils/skiaDeferredDispose.ts`.
    useEffect(() => {
      return () => {
        if (!computedLayout) return;
        // @ai-start
        disposeAfterPendingDraws(
          computedLayout.items.flatMap(item => [
            item.paragraph,
            item.strokeParagraph,
          ]),
        );
        // @ai-end
      };
    }, [computedLayout]);

    // Highlight color for selected word
    const highlightColor = useMemo(
      () => Color(theme.colors.text).alpha(0.08).toString(),
      [theme.colors.text],
    );

    // Find layout items for the currently selected word (may be multiple DK
    // items when a compound word like "بَعْدَ مَا" maps to a single WBW word)
    const selectedItems = useMemo(() => {
      if (selectedWordPosition == null || !computedLayout) return [];
      return computedLayout.items.filter(
        item => !item.isEndMarker && item.position === selectedWordPosition,
      );
    }, [selectedWordPosition, computedLayout]);

    // Hit-test tap to find which word was pressed
    const handleWordPress = useCallback(
      (e: GestureResponderEvent) => {
        if (!computedLayout) return;
        const {locationX, locationY} = e.nativeEvent;
        // Adjust for padding
        const adjY = locationY - PADDING_VERTICAL;
        for (const item of computedLayout.items) {
          if (item.isEndMarker) continue;
          if (
            locationX >= item.x &&
            locationX <= item.x + item.columnWidth &&
            adjY >= item.y &&
            adjY <= item.y + item.totalItemHeight
          ) {
            mediumHaptics();
            onWordPress(item.position);
            return;
          }
        }
        // No word hit — forward to parent long-press handler
        onLongPress?.();
      },
      [computedLayout, onWordPress, onLongPress],
    );

    // Split layout items into canvas chunks that stay within Metal texture limits
    const canvasChunks = useMemo(() => {
      if (!computedLayout) return [];
      if (computedLayout.totalHeight <= MAX_CANVAS_HEIGHT) {
        return [
          {
            startY: 0,
            height: computedLayout.totalHeight,
            items: computedLayout.items,
          },
        ];
      }
      // Group items by row (same Y = same row)
      const rowYs = [...new Set(computedLayout.items.map(i => i.y))].sort(
        (a, b) => a - b,
      );
      const chunks: Array<{
        startY: number;
        height: number;
        items: PositionedWord[];
      }> = [];
      let chunkStartY = 0;
      let chunkItems: PositionedWord[] = [];
      for (const rowY of rowYs) {
        const rowItems = computedLayout.items.filter(i => i.y === rowY);
        const rowBottom = Math.max(
          ...rowItems.map(i => i.y + i.totalItemHeight),
        );
        if (
          rowBottom - chunkStartY > MAX_CANVAS_HEIGHT &&
          chunkItems.length > 0
        ) {
          const chunkEndY = Math.max(
            ...chunkItems.map(i => i.y + i.totalItemHeight),
          );
          chunks.push({
            startY: chunkStartY,
            height: chunkEndY - chunkStartY,
            items: chunkItems,
          });
          chunkStartY = rowY;
          chunkItems = [...rowItems];
        } else {
          chunkItems.push(...rowItems);
        }
      }
      if (chunkItems.length > 0) {
        const chunkEndY = Math.max(
          ...chunkItems.map(i => i.y + i.totalItemHeight),
        );
        chunks.push({
          startY: chunkStartY,
          height: chunkEndY - chunkStartY,
          items: chunkItems,
        });
      }
      return chunks;
    }, [computedLayout]);

    if (!wbwWords) return null;

    // Small disclosure when the active context rewayah isn't Hafs —
    // WBW data is Hafs-aligned, so the word grid here is always Hafs.
    // Secondary text: 0.8 alpha at least (ipad-standards §12).
    const hafsNotice = showingHafsFallback ? (
      <Text
        style={[
          styles.hafsNotice,
          {color: Color(textColor).alpha(0.8).toString()},
        ]}>
        {hafsNoticeText ?? t('verse.wbwHafsNotice') /* @ai */}
      </Text>
    ) : null;

    // Optimized single-canvas render when Skia is available and width is measured
    if (fontMgr && computedLayout) {
      return (
        <View>
          {hafsNotice}
          <Pressable
            onLayout={handleLayout}
            onPress={selectOnTap ? handleWordPress : onTap}
            onLongPress={selectOnTap ? undefined : handleWordPress}
            style={[
              styles.singleCanvasContainer,
              forceLTR,
              {height: computedLayout.totalHeight + PADDING_VERTICAL * 2},
            ]}>
            {/* Word highlight boxes (rendered before Canvas so text sits on top) */}
            {selectedItems.map(item => (
              <View
                key={`hl-${item.dkPosition}`}
                pointerEvents="none"
                style={{
                  position: 'absolute',
                  left: item.x - HIGHLIGHT_PADDING,
                  top: PADDING_VERTICAL + item.y - HIGHLIGHT_PADDING,
                  width: item.columnWidth + HIGHLIGHT_PADDING * 2,
                  height: item.totalItemHeight + HIGHLIGHT_PADDING * 2,
                  borderRadius: HIGHLIGHT_RADIUS,
                  backgroundColor: highlightColor,
                }}
              />
            ))}
            {/* Canvas chunks — split to stay within Metal texture size limits */}
            {canvasChunks.map((chunk, idx) => (
              <Canvas
                key={idx}
                pointerEvents="none"
                style={{
                  position: 'absolute',
                  top: PADDING_VERTICAL + chunk.startY,
                  left: 0,
                  width: containerWidth,
                  height: chunk.height,
                }}>
                {chunk.items.map(item => (
                  <React.Fragment key={item.dkPosition}>
                    {item.strokeParagraph && (
                      <Paragraph
                        paragraph={item.strokeParagraph}
                        x={item.x + (item.columnWidth - item.arabicWidth) / 2}
                        y={item.y - chunk.startY}
                        width={item.arabicWidth}
                      />
                    )}
                    <Paragraph
                      paragraph={item.paragraph}
                      x={item.x + (item.columnWidth - item.arabicWidth) / 2}
                      y={item.y - chunk.startY}
                      width={item.arabicWidth}
                    />
                  </React.Fragment>
                ))}
              </Canvas>
            ))}
            {/* Dividers + translation/transliteration overlays */}
            {computedLayout.items.map(item => {
              if (item.isEndMarker) return null;
              return (
                <View
                  key={`sub-${item.dkPosition}`}
                  style={[
                    styles.subTextOverlay,
                    {
                      left: item.x,
                      top: PADDING_VERTICAL + item.y + item.arabicHeight,
                      width: item.columnWidth,
                    },
                  ]}>
                  <View
                    style={[
                      styles.divider,
                      {backgroundColor: derivedColors.divider},
                    ]}
                  />
                  {showTransliteration && (
                    <Text
                      style={[
                        styles.transliterationText,
                        {color: derivedColors.transliteration},
                      ]}>
                      {item.transliteration}
                    </Text>
                  )}
                  {showTranslation && (
                    <Text
                      style={[
                        styles.translationText,
                        {
                          color: derivedColors.translation,
                          writingDirection: effectiveTranslationDirection,
                          ...(translationFontFamily === undefined
                            ? {fontFamily: undefined}
                            : undefined),
                        },
                      ]}>
                      {item.translation}
                    </Text>
                  )}
                </View>
              );
            })}
          </Pressable>
        </View>
      );
    }

    // Fallback: flex-wrap with RN Text (no Skia canvases)
    // Used when: fontMgr not ready, or containerWidth not measured yet
    return (
      <View
        onLayout={handleLayout}
        style={[styles.fallbackContainer, forceLTR]}>
        {hafsNotice}
        {matchedWords.map(({dkWord, wbwWord}) => (
          <Pressable
            key={dkWord.wordPositionInVerse}
            style={[
              styles.fallbackWordUnit,
              selectedWordPosition === wbwWord.position && {
                backgroundColor: highlightColor,
                borderRadius: HIGHLIGHT_RADIUS,
              },
            ]}
            onPress={
              selectOnTap
                ? () => {
                    mediumHaptics();
                    onWordPress(wbwWord.position);
                  }
                : onTap
            }
            onLongPress={
              selectOnTap
                ? undefined
                : () => {
                    mediumHaptics();
                    onWordPress(wbwWord.position);
                  }
            }>
            <Text
              style={[
                styles.fallbackArabicText,
                {
                  color: textColor,
                  fontSize: moderateScale(arabicFontSize),
                  fontFamily: dkFontFamily,
                },
              ]}>
              {dkWord.text}
            </Text>
            <View
              style={[styles.divider, {backgroundColor: derivedColors.divider}]}
            />
            {showTransliteration && (
              <Text
                style={[
                  styles.transliterationText,
                  {color: derivedColors.transliteration},
                ]}>
                {wbwWord.transliteration}
              </Text>
            )}
            {showTranslation && (
              <Text
                style={[
                  styles.translationText,
                  {
                    color: derivedColors.translation,
                    writingDirection: effectiveTranslationDirection,
                    ...(translationFontFamily === undefined
                      ? {fontFamily: undefined}
                      : undefined),
                  },
                ]}>
                {wbwWord.translation}
              </Text>
            )}
          </Pressable>
        ))}
        {verseEndMarker && (
          <View style={styles.fallbackWordUnit}>
            <Text
              style={[
                styles.fallbackArabicText,
                {
                  color: textColor,
                  fontSize: moderateScale(arabicFontSize),
                  fontFamily: dkFontFamily,
                },
              ]}>
              {verseEndMarker.text}
            </Text>
          </View>
        )}
      </View>
    );
  },
);
// @ai-end

WBWVerseView.displayName = 'WBWVerseView';

const styles = StyleSheet.create({
  hafsNotice: {
    fontFamily: 'Manrope-Medium',
    fontSize: moderateScale(11), // the caption size of the type ramp
    textAlign: 'center',
    marginBottom: verticalScale(4),
  },
  // --- Optimized single-canvas layout ---
  singleCanvasContainer: {
    position: 'relative',
    width: '100%',
  },
  subTextOverlay: {
    position: 'absolute',
    alignItems: 'center',
  },
  divider: {
    height: StyleSheet.hairlineWidth,
    width: '80%',
    marginVertical: DIVIDER_MARGIN,
  },
  transliterationText: {
    fontFamily: 'Manrope-Regular',
    fontSize: moderateScale(10.5),
    fontStyle: 'italic',
    textAlign: 'center',
  },
  translationText: {
    fontFamily: 'Manrope-Regular',
    fontSize: moderateScale(11),
    textAlign: 'center',
  },
  // --- Fallback flex-wrap layout (no Skia) ---
  fallbackContainer: {
    flexDirection: 'row-reverse',
    flexWrap: 'wrap',
    justifyContent: 'flex-start',
    gap: GAP,
    paddingVertical: PADDING_VERTICAL,
  },
  fallbackWordUnit: {
    alignItems: 'center',
  },
  fallbackArabicText: {
    textAlign: 'center',
    writingDirection: 'rtl',
  },
});
