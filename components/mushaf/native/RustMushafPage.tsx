import React, {
  useCallback,
  useEffect,
  useMemo,
  useRef,
  useSyncExternalStore,
} from 'react';
import {View} from 'react-native';
import Color from 'color';
import {
  BayaanMushafPageView,
  resolveRustMushafScript,
  type PageReadyEvent,
  type TapLineCharEvent,
  type WordGestureEvent,
} from '@/modules/bayaan-core';
import {
  digitalKhattDataService,
  type DKLine,
} from '@/services/mushaf/DigitalKhattDataService';
import {quranTextService} from '@/services/mushaf/QuranTextService';
import {mushafVerseMapService} from '@/services/mushaf/MushafVerseMapService';
import {rewayahVerseUnitsService} from '@/services/mushaf/RewayahVerseUnitsService';
import {themeDataService} from '@/services/mushaf/ThemeDataService';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {useTajweedStore} from '@/store/tajweedStore';
import {useMushafVerseSelectionStore} from '@/store/mushafVerseSelectionStore';
import {useVerseAnnotationsStore} from '@/store/verseAnnotationsStore';
import {usePlaybackBasmalaSurah} from '@/store/mushafPlayerStore';
import {useRecitationTrackingStore} from '@/store/recitationTrackingStore';
import {useTheme} from '@/hooks/useTheme';
import {
  BOOKMARK_HIGHLIGHT_COLOR,
  HIGHLIGHT_COLORS,
} from '@/types/verse-annotations';
import {getAllahNameHighlightColorHex} from '@/constants/mushafAllahHighlight';
import {tajweedColors} from '@/constants/tajweedColors';
import {
  computeLineAllahNameColorMaps,
  computeLineCharRuleMaps,
  computeLineTajweedMaps,
  computePageDiffBackgrounds,
  getPageTextIdentity,
  isRewayahDiffPaintEnabled,
  isTajweedEnabled,
} from '../skia/pageOverlays';
import {
  basmalaPlaybackLines,
  computeUnitPageHighlightLayers,
  type LineHighlight,
} from '../skia/verseHighlightLayers';
import {usePlaybackBand} from '../skia/playbackBand';
import {usePageHighlightColors} from '../skia/usePageHighlightColors';
import {useRecitationHiddenText} from '../skia/useRecitationHiddenText';
import {useRecitationMarkColors} from '../skia/useRecitationMarkColors';
import {useRecitationLineHighlights} from '../skia/useRecitationLineHighlights';
import {useWordFlashHighlights} from '../skia/useWordFlashHighlights';
import {
  useVerseUnitDragSelect,
  type LineCharHit,
} from '../skia/verseUnitDragSelect';
import {markAtChar} from '../skia/recitationTap';
import {showSheet} from '@/components/sheets/sheetControl';
import {
  isNativeSwiftUISheetsEnabled,
  showNativeRecitationMistake,
} from '@/services/mushaf/nativeMushafBridge';
import {
  SCREEN_WIDTH as DEFAULT_SCREEN_WIDTH,
  SCREEN_HEIGHT as DEFAULT_SCREEN_HEIGHT,
  PAGE_PADDING_HORIZONTAL as DEFAULT_PAGE_PADDING_HORIZONTAL,
  PAGE_PADDING_TOP as DEFAULT_PAGE_PADDING_TOP,
  CONTENT_WIDTH as DEFAULT_CONTENT_WIDTH,
  CONTENT_HEIGHT as DEFAULT_CONTENT_HEIGHT,
  BASE_LINE_HEIGHT as DEFAULT_BASE_LINE_HEIGHT,
} from '../constants';

export interface RustMushafPageProps {
  pageNumber: number;
  textColor: string;
  dividerColor: string;
  contentMarginLeft?: number;
  onReady?: () => void;
  onTap?: () => void;
  screenWidth?: number;
  screenHeight?: number;
  contentWidth?: number;
  contentHeight?: number;
  baseLineHeight?: number;
  paddingHorizontal?: number;
  paddingTop?: number;
  /** `centerShortPages` of `getMushafLayout` (false in vertical continuous scroll). */
  centerShortPages?: boolean;
  /** Whether theme zebra bands paint on this page (true in paged, false in vertical scroll). */
  enableThemes?: boolean;
}

const EMPTY_BG_MAP = new Map<number, LineHighlight[]>();

/**
 * Native Rust (`rustybuzz` HarfBuzz) + Swift CoreGraphics (`CTFontDrawGlyphs`)
 * drop-in replacement for `SkiaPage` and `MushafPageContent` on iOS.
 *
 * Uses 100% of `origin/develop`'s exact overlay hooks, Rewayah verse-unit
 * selection, Tilawa 2.1.0 follow-along / hidden-text / mistake markings,
 * search word flash, and native SwiftUI sheets (including Word Study).
 */
const RustMushafPage: React.FC<RustMushafPageProps> = ({
  pageNumber,
  textColor,
  dividerColor,
  contentMarginLeft,
  onReady,
  onTap,
  screenWidth: propScreenWidth,
  screenHeight: propScreenHeight,
  contentWidth: propContentWidth,
  contentHeight: propContentHeight,
  baseLineHeight: propBaseLineHeight,
  paddingHorizontal: propPaddingHorizontal,
  paddingTop: propPaddingTop,
  centerShortPages = true,
  enableThemes = true,
}) => {
  const SCREEN_WIDTH = propScreenWidth ?? DEFAULT_SCREEN_WIDTH;
  const SCREEN_HEIGHT = propScreenHeight ?? DEFAULT_SCREEN_HEIGHT;
  const CONTENT_WIDTH = propContentWidth ?? DEFAULT_CONTENT_WIDTH;
  const CONTENT_HEIGHT = propContentHeight ?? DEFAULT_CONTENT_HEIGHT;
  const BASE_LINE_HEIGHT = propBaseLineHeight ?? DEFAULT_BASE_LINE_HEIGHT;
  const PAGE_PADDING_HORIZONTAL =
    propPaddingHorizontal ?? DEFAULT_PAGE_PADDING_HORIZONTAL;
  const PAGE_PADDING_TOP = propPaddingTop ?? DEFAULT_PAGE_PADDING_TOP;

  const {theme, isDarkMode} = useTheme();

  // Mushaf settings
  const showTajweed = useMushafSettingsStore(s => s.showTajweed);
  const showThemesSetting = useMushafSettingsStore(s => s.showThemes);
  const uthmaniFont = useMushafSettingsStore(s => s.uthmaniFont);
  const mushafRenderer = useMushafSettingsStore(s => s.mushafRenderer);
  const arabicTextWeight = useMushafSettingsStore(s => s.arabicTextWeight);
  const showAllahNameHighlight = useMushafSettingsStore(
    s => s.showAllahNameHighlight,
  );
  const allahNameHighlightColorSetting = useMushafSettingsStore(
    s => s.allahNameHighlightColor,
  );
  const rewayah = useMushafSettingsStore(s => s.rewayah);
  const showRewayahDiffs = useMushafSettingsStore(s => s.showRewayahDiffs);
  const indexedTajweedData = useTajweedStore(s => s.indexedTajweedData);

  const showThemes = enableThemes && showThemesSetting;

  // Identity of the active DK words cache + shown verse units version
  const textIdentity = useSyncExternalStore(
    digitalKhattDataService.subscribeCacheChanges,
    getPageTextIdentity,
  );
  const verseUnitsVersion = useSyncExternalStore(
    rewayahVerseUnitsService.subscribe,
    rewayahVerseUnitsService.getVersion,
  );

  const textRewayah = digitalKhattDataService.rewayah;
  const tajweedEnabled = isTajweedEnabled(showTajweed, textRewayah);
  const rewayahDiffPaintEnabled = isRewayahDiffPaintEnabled(
    showRewayahDiffs,
    textRewayah,
  );

  const script = useMemo(
    () => resolveRustMushafScript(mushafRenderer, uthmaniFont),
    [mushafRenderer, uthmaniFont],
  );

  const allahNameHighlightColor = useMemo(
    () =>
      getAllahNameHighlightColorHex(
        allahNameHighlightColorSetting,
        theme.isDarkMode,
      ),
    [allahNameHighlightColorSetting, theme.isDarkMode],
  );

  // Page lines (for char-index overlays & recitation tap hit-testing)
  const pageLines = useMemo<DKLine[]>(
    () => digitalKhattDataService.getPageLines(pageNumber),
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [pageNumber, textIdentity],
  );

  // Selection, annotations, and playback state
  const selectedVerseKeys = useMushafVerseSelectionStore(
    s => s.selectedVerseKeys,
  );
  const selectedRewayah = useMushafVerseSelectionStore(s => s.selectedRewayah);
  const selectedPageNumber = useMushafVerseSelectionStore(
    s => s.selectedPageNumber,
  );
  const persistentHighlights = useVerseAnnotationsStore(s => s.highlights);
  const bookmarkedVerseKeys = useVerseAnnotationsStore(
    s => s.bookmarkedVerseKeys,
  );
  const bookmarkRows = useVerseAnnotationsStore(s => s.bookmarkRows);
  const highlightRows = useVerseAnnotationsStore(s => s.highlightRows);
  const playbackBand = usePlaybackBand();
  const basmalaSurah = usePlaybackBasmalaSurah();

  // ── Foreground char colors (Tajweed + Rewayah Silah + Allah/Rabb + Hidden text + Recitation mistakes) ──
  const lineTajweedMaps = useMemo(
    () =>
      computeLineTajweedMaps(
        pageNumber,
        pageLines.length,
        indexedTajweedData,
        tajweedEnabled,
      ),
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [
      tajweedEnabled,
      indexedTajweedData,
      pageNumber,
      pageLines,
      rewayah,
      textRewayah,
      textIdentity,
    ],
  );

  const lineAllahNameColorMaps = useMemo(
    () =>
      computeLineAllahNameColorMaps(
        pageNumber,
        pageLines.length,
        allahNameHighlightColor,
        showAllahNameHighlight,
      ),
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [
      showAllahNameHighlight,
      pageNumber,
      pageLines,
      allahNameHighlightColor,
      rewayah,
      textRewayah,
      textIdentity,
    ],
  );

  const lineCharRuleMaps = useMemo(
    () =>
      computeLineCharRuleMaps(
        pageNumber,
        pageLines.length,
        lineTajweedMaps,
        rewayahDiffPaintEnabled,
      ),
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [
      lineTajweedMaps,
      pageNumber,
      pageLines,
      rewayahDiffPaintEnabled,
      rewayah,
      textRewayah,
      textIdentity,
    ],
  );

  // Memorisation hidden words (`rgba(0,0,0,0)`) + Live mistake letters (`#D32F2F`/`#FF6B6B`)
  const lineCharColors = useRecitationMarkColors(
    pageLines,
    useRecitationHiddenText(pageLines, lineAllahNameColorMaps),
    isDarkMode,
  );

  // Serialize unified foreground char colors (rewayah silah + Allah/Rabb + hidden text + mistake marks)
  // Note: Base 26-rule QPC Tajweed is painted directly by Rust `line.tajweedSpans` on Frame 0,
  // and `lineCharColorsJson` layers on top (so Silah, Allah/Rabb, hidden text, and mistakes win on overlap,
  // AND any refined JS Tajweed rules such as 37:130 override seamlessly once `indexedTajweedData` loads).
  const lineCharColorsJson = useMemo(() => {
    const out: Record<string, Record<string, string>> = {};
    let hasAny = false;
    for (let i = 0; i < pageLines.length; i++) {
      const ruleMap = lineCharRuleMaps?.[i];
      const colorMap = lineCharColors?.[i];
      if (!ruleMap && !colorMap) continue;
      const lineObj: Record<string, string> = {};
      if (ruleMap) {
        for (const [charIdx, rule] of ruleMap.entries()) {
          const hex = tajweedColors[rule];
          if (hex) {
            lineObj[String(charIdx)] = hex;
            hasAny = true;
          }
        }
      }
      if (colorMap) {
        for (const [charIdx, color] of colorMap.entries()) {
          lineObj[String(charIdx)] = color;
          hasAny = true;
        }
      }
      if (Object.keys(lineObj).length > 0) {
        out[String(i)] = lineObj;
      }
    }
    return hasAny ? JSON.stringify(out) : '';
  }, [pageLines.length, lineCharRuleMaps, lineCharColors]);

  // ── Unified background highlights + recitation marks + search word flash ──
  const {playbackBgColor, selectionBgColor} = usePageHighlightColors(
    textColor,
    isDarkMode,
  );

  const lineBackgroundHighlightsMap = useMemo<Map<number, LineHighlight[]>>(
    () => {
      const layers = computeUnitPageHighlightLayers({
        pageNumber,
        shown: mushafVerseMapService.getShownVerseUnits(),
        segments: mushafVerseMapService,
        diffHighlights: computePageDiffBackgrounds(
          pageNumber,
          rewayahDiffPaintEnabled,
        ),
        themes: showThemes
          ? {
              color: Color(textColor).alpha(0.12).toString(),
              themeIndexOfHafsVerse: hafsKey =>
                themeDataService.getThemeForVerse(hafsKey)?.themeIndex,
            }
          : null,
        playbackBasmalaLines: basmalaPlaybackLines(
          pageLines,
          basmalaSurah,
          line => digitalKhattDataService.getBasmalaSurah(line),
          lineIndex =>
            quranTextService.getLineText(pageNumber, lineIndex).length,
        ),
        sources: {
          bookmarkedVerseKeys,
          persistentHighlights,
          bookmarkRows,
          highlightRows,
          playback: playbackBand,
          selection:
            selectedVerseKeys.length > 0 && selectedPageNumber === pageNumber
              ? {rewayah: selectedRewayah, verseKeys: selectedVerseKeys}
              : null,
        },
        bookmarkColor: BOOKMARK_HIGHLIGHT_COLOR,
        highlightColors: HIGHLIGHT_COLORS,
        playbackColor: playbackBgColor,
        selectionColor: selectionBgColor,
      });
      return layers ?? EMPTY_BG_MAP;
    },
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [
      persistentHighlights,
      bookmarkedVerseKeys,
      bookmarkRows,
      highlightRows,
      playbackBand,
      basmalaSurah,
      playbackBgColor,
      selectedVerseKeys,
      selectedRewayah,
      selectedPageNumber,
      pageNumber,
      selectionBgColor,
      showThemes,
      textColor,
      rewayah,
      textRewayah,
      rewayahDiffPaintEnabled,
      pageLines,
      textIdentity,
      verseUnitsVersion,
    ],
  );

  const recitationHighlights = useRecitationLineHighlights(
    pageNumber,
    pageLines,
    lineBackgroundHighlightsMap,
    textColor,
    isDarkMode,
  );

  const lineHighlights = useWordFlashHighlights(
    pageNumber,
    pageLines,
    recitationHighlights,
    textColor,
    isDarkMode,
  );

  const lineHighlightsJson = useMemo(() => {
    if (lineHighlights.size === 0) return '';
    const out: Record<
      string,
      Array<{start: number; end: number; color: string; style?: string}>
    > = {};
    for (const [lineIdx, entries] of lineHighlights.entries()) {
      if (entries.length > 0) {
        out[String(lineIdx)] = entries.map(e => ({
          start: e.start,
          end: e.end,
          color: e.color,
          ...(e.style ? {style: e.style} : {}),
        }));
      }
    }
    return Object.keys(out).length > 0 ? JSON.stringify(out) : '';
  }, [lineHighlights]);

  // ── Exact `origin/develop` Gestures (Tap on Mistake Mark + Rewayah Verse-Unit Drag Select) ──
  const nativeCharAt = useCallback(
    (lineIndex: number, charIndex: number): LineCharHit | null => {
      if (lineIndex < 0 || charIndex < 0) return null;
      return {lineIndex, charIndex};
    },
    [],
  );

  const {onDragStart, onDragUpdate, onDragEnd} = useVerseUnitDragSelect(
    pageNumber,
    nativeCharAt,
  );

  const handleTap = useCallback(
    (event: TapLineCharEvent) => {
      const lineIndex = event?.nativeEvent?.lineIndex ?? -1;
      const charIndex = event?.nativeEvent?.charIndex ?? -1;
      const {marks} = useRecitationTrackingStore.getState();
      if (marks.length > 0 && lineIndex >= 0 && charIndex >= 0) {
        const line = pageLines[lineIndex];
        const mark = line ? markAtChar(line, charIndex, marks) : null;
        if (mark) {
          if (isNativeSwiftUISheetsEnabled()) {
            showNativeRecitationMistake(mark);
          } else {
            void showSheet('recitation-mistake', {payload: {mark}});
          }
          return;
        }
      }
      onTap?.();
    },
    [pageLines, onTap],
  );

  const handleDragStart = useCallback(
    (event: WordGestureEvent) => {
      const {lineIndex, charIndex} = event.nativeEvent;
      onDragStart(lineIndex, charIndex);
    },
    [onDragStart],
  );

  const handleDragUpdate = useCallback(
    (event: WordGestureEvent) => {
      const {lineIndex, charIndex} = event.nativeEvent;
      onDragUpdate(lineIndex, charIndex);
    },
    [onDragUpdate],
  );

  const handleDragEnd = useCallback(
    (_event: WordGestureEvent) => {
      onDragEnd();
    },
    [onDragEnd],
  );

  // Ready callback (fires once per pageNumber)
  const onReadyRef = useRef(onReady);
  onReadyRef.current = onReady;
  const readyFiredRef = useRef(false);

  useEffect(() => {
    readyFiredRef.current = false;
  }, [pageNumber]);

  const handlePageReady = useCallback((_event: PageReadyEvent) => {
    if (!readyFiredRef.current) {
      readyFiredRef.current = true;
      onReadyRef.current?.();
    }
  }, []);

  if (!BayaanMushafPageView) {
    return <View style={{width: SCREEN_WIDTH, height: SCREEN_HEIGHT}} />;
  }

  return (
    <View
      style={{
        width: SCREEN_WIDTH,
        height: SCREEN_HEIGHT,
        overflow: 'visible',
      }}>
      <BayaanMushafPageView
        style={{width: SCREEN_WIDTH, height: SCREEN_HEIGHT}}
        pageNumber={pageNumber}
        script={script}
        rewayah={textRewayah || rewayah}
        textColor={textColor}
        dividerColor={dividerColor}
        darkMode={isDarkMode}
        tajweedEnabled={tajweedEnabled}
        arabicTextWeight={arabicTextWeight}
        disableShortPageCentering={!centerShortPages}
        contentWidth={CONTENT_WIDTH}
        contentHeight={CONTENT_HEIGHT}
        contentMarginLeft={contentMarginLeft ?? PAGE_PADDING_HORIZONTAL}
        paddingTop={PAGE_PADDING_TOP}
        paddingHorizontal={PAGE_PADDING_HORIZONTAL}
        baseLineHeight={BASE_LINE_HEIGHT}
        lineCharColorsJson={lineCharColorsJson}
        lineHighlightsJson={lineHighlightsJson}
        onTapEmpty={handleTap}
        onVerseDragStart={handleDragStart}
        onVerseDragUpdate={handleDragUpdate}
        onVerseDragEnd={handleDragEnd}
        onPageReady={handlePageReady}
      />
    </View>
  );
};

export default React.memo(RustMushafPage);
