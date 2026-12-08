import React, {
  forwardRef,
  useCallback,
  useImperativeHandle,
  useMemo,
  useRef,
  useState,
  useSyncExternalStore,
} from 'react';
import {View} from 'react-native';
import {useSafeAreaInsets} from 'react-native-safe-area-context';
import Color from 'color';
import * as Haptics from 'expo-haptics';
import {useTranslation} from 'react-i18next';
import {
  BayaanMushafPagerView,
  resolveRustMushafScript,
  type PageChangedEvent,
  type PageReadyEvent,
  type PagerTapLineCharEvent,
  type PagerWordGestureEvent,
} from '@/modules/bayaan-core';
import {
  digitalKhattDataService,
  type DKLine,
} from '@/services/mushaf/DigitalKhattDataService';
import {quranTextService} from '@/services/mushaf/QuranTextService';
import {
  mushafVerseMapService,
  selectionForUnitKeys,
} from '@/services/mushaf/MushafVerseMapService';
import {rewayahVerseUnitsService} from '@/services/mushaf/RewayahVerseUnitsService';
import {themeDataService} from '@/services/mushaf/ThemeDataService';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {useTajweedStore} from '@/store/tajweedStore';
import {
  useMushafVerseSelectionStore,
  verseActionsPayloadForUnits,
} from '@/store/mushafVerseSelectionStore';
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
import {SURAHS} from '@/data/surahData';
import {getSurahDisplayName, localizeDigits} from '@/i18n/format';
import i18n from '@/i18n';
import {showToast} from '@/utils/toastUtils';
import {showSheet} from '@/components/sheets/sheetControl';
import {showVerseActions} from '@/components/sheets/showVerseActions';
import {
  isNativeSwiftUISheetsEnabled,
  showNativeRecitationMistake,
} from '@/services/mushaf/nativeMushafBridge';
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
import {markAtChar} from '../skia/recitationTap';
import {
  getJuzForPage,
  getPageLabelOffsets,
  type MushafLayoutMetrics,
} from '../constants';

export interface RustMushafPagerHandle {
  scrollToPage: (page: number, animated?: boolean) => void;
  scrollToSurah?: (surahId: number, animated?: boolean) => void;
  scrollToVerse?: (verseKey: string, animated?: boolean) => void;
}

export interface RustMushafPagerProps {
  initialPage: number;
  currentPage: number;
  textColor: string;
  labelColor: string;
  borderColor: string;
  cardColor: string;
  bgColor: string;
  isBookLayout: boolean;
  metrics: MushafLayoutMetrics;
  scrollDirection?: 'horizontal' | 'vertical';
  facingPages?: boolean;
  facingGap?: number;
  contentTopInset?: number;
  contentBottomInset?: number;
  onPageChanged: (page: number) => void;
  onTap?: () => void;
  onFirstContent?: () => void;
}

interface SerializedPageOverlay {
  c?: Record<string, Record<string, string>>;
  h?: Record<
    string,
    Array<{start: number; end: number; color: string; style?: string}>
  >;
}

const EMPTY_LINES: DKLine[] = [];
const EMPTY_BG_MAP = new Map<number, LineHighlight[]>();

function computeSurahLabelForPage(pageNumber: number): string {
  const titleSurahs = digitalKhattDataService
    .getPageLines(pageNumber)
    .map(line => line.surah_number);
  const seen = new Set<number>();
  const names: string[] = [];
  for (const num of titleSurahs) {
    if (num >= 1 && num <= 114 && !seen.has(num)) {
      seen.add(num);
      names.push(getSurahDisplayName(SURAHS[num - 1]));
    }
  }
  if (names.length > 0) return names.join(' \u00B7 ');

  const pageToSurah = digitalKhattDataService.getPageToSurah();
  const surahId = pageToSurah[pageNumber];
  if (surahId >= 1 && surahId <= 114) {
    return getSurahDisplayName(SURAHS[surahId - 1]);
  }
  return '';
}

interface SharedOverlayContext {
  textColor: string;
  isDarkMode: boolean;
  showThemes: boolean;
  tajweedEnabled: boolean;
  rewayahDiffPaintEnabled: boolean;
  showAllahNameHighlight: boolean;
  allahNameHighlightColor: string;
  rewayah: string;
  textRewayah: string;
  textIdentity: string | null;
  verseUnitsVersion: number;
  indexedTajweedData: ReturnType<typeof useTajweedStore.getState>['indexedTajweedData'];
  selectedVerseKeys: string[];
  selectedRewayah: ReturnType<typeof useMushafVerseSelectionStore.getState>['selectedRewayah'];
  selectedPageNumber: number | null;
  persistentHighlights: ReturnType<typeof useVerseAnnotationsStore.getState>['highlights'];
  bookmarkedVerseKeys: ReturnType<typeof useVerseAnnotationsStore.getState>['bookmarkedVerseKeys'];
  bookmarkRows: ReturnType<typeof useVerseAnnotationsStore.getState>['bookmarkRows'];
  highlightRows: ReturnType<typeof useVerseAnnotationsStore.getState>['highlightRows'];
  playbackBand: ReturnType<typeof usePlaybackBand>;
  basmalaSurah: number | null;
  playbackBgColor: string;
  selectionBgColor: string;
}

/**
 * Computes exact `origin/develop` per-character foreground colors + unified line highlights
 * (Rewayah Silah/diffs, Allah/Rabb, Themes, Bookmarks, 5-color Highlights, Playback, Basmala,
 * Selection, Hide-and-Reveal, Live Recitation Marks, and Search Word Flash) for one page slot.
 */
function usePageOverlayEntry(
  pageNumber: number | null,
  ctx: SharedOverlayContext,
): SerializedPageOverlay | null {
  const safePage = pageNumber ?? 0;

  const pageLines = useMemo<DKLine[]>(
    () =>
      safePage > 0 && digitalKhattDataService.initialized
        ? digitalKhattDataService.getPageLines(safePage)
        : EMPTY_LINES,
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [safePage, ctx.textIdentity],
  );

  const lineTajweedMaps = useMemo(
    () =>
      safePage > 0
        ? computeLineTajweedMaps(
            safePage,
            pageLines.length,
            ctx.indexedTajweedData,
            ctx.tajweedEnabled,
          )
        : null,
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [
      ctx.tajweedEnabled,
      ctx.indexedTajweedData,
      safePage,
      pageLines,
      ctx.rewayah,
      ctx.textRewayah,
      ctx.textIdentity,
    ],
  );

  const lineAllahNameColorMaps = useMemo(
    () =>
      safePage > 0
        ? computeLineAllahNameColorMaps(
            safePage,
            pageLines.length,
            ctx.allahNameHighlightColor,
            ctx.showAllahNameHighlight,
          )
        : null,
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [
      ctx.showAllahNameHighlight,
      safePage,
      pageLines,
      ctx.allahNameHighlightColor,
      ctx.rewayah,
      ctx.textRewayah,
      ctx.textIdentity,
    ],
  );

  const lineCharRuleMaps = useMemo(
    () =>
      safePage > 0
        ? computeLineCharRuleMaps(
            safePage,
            pageLines.length,
            lineTajweedMaps,
            ctx.rewayahDiffPaintEnabled,
          )
        : null,
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [
      lineTajweedMaps,
      safePage,
      pageLines,
      ctx.rewayahDiffPaintEnabled,
      ctx.rewayah,
      ctx.textRewayah,
      ctx.textIdentity,
    ],
  );

  const hiddenBase = useRecitationHiddenText(pageLines, lineAllahNameColorMaps);
  const lineCharColors = useRecitationMarkColors(
    pageLines,
    hiddenBase,
    ctx.isDarkMode,
  );

  const lineBackgroundHighlightsMap = useMemo<Map<number, LineHighlight[]>>(
    () => {
      if (safePage <= 0 || pageLines.length === 0) return EMPTY_BG_MAP;
      const layers = computeUnitPageHighlightLayers({
        pageNumber: safePage,
        shown: mushafVerseMapService.getShownVerseUnits(),
        segments: mushafVerseMapService,
        diffHighlights: computePageDiffBackgrounds(
          safePage,
          ctx.rewayahDiffPaintEnabled,
        ),
        themes: ctx.showThemes
          ? {
              color: Color(ctx.textColor).alpha(0.12).toString(),
              themeIndexOfHafsVerse: hafsKey =>
                themeDataService.getThemeForVerse(hafsKey)?.themeIndex,
            }
          : null,
        playbackBasmalaLines: basmalaPlaybackLines(
          pageLines,
          ctx.basmalaSurah,
          line => digitalKhattDataService.getBasmalaSurah(line),
          lineIndex =>
            quranTextService.getLineText(safePage, lineIndex).length,
        ),
        sources: {
          bookmarkedVerseKeys: ctx.bookmarkedVerseKeys,
          persistentHighlights: ctx.persistentHighlights,
          bookmarkRows: ctx.bookmarkRows,
          highlightRows: ctx.highlightRows,
          playback: ctx.playbackBand,
          selection:
            ctx.selectedVerseKeys.length > 0 &&
            ctx.selectedPageNumber === safePage
              ? {rewayah: ctx.selectedRewayah, verseKeys: ctx.selectedVerseKeys}
              : null,
        },
        bookmarkColor: BOOKMARK_HIGHLIGHT_COLOR,
        highlightColors: HIGHLIGHT_COLORS,
        playbackColor: ctx.playbackBgColor,
        selectionColor: ctx.selectionBgColor,
      });
      return layers ?? EMPTY_BG_MAP;
    },
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [
      safePage,
      pageLines,
      ctx.persistentHighlights,
      ctx.bookmarkedVerseKeys,
      ctx.bookmarkRows,
      ctx.highlightRows,
      ctx.playbackBand,
      ctx.basmalaSurah,
      ctx.playbackBgColor,
      ctx.selectedVerseKeys,
      ctx.selectedRewayah,
      ctx.selectedPageNumber,
      ctx.selectionBgColor,
      ctx.showThemes,
      ctx.textColor,
      ctx.rewayah,
      ctx.textRewayah,
      ctx.rewayahDiffPaintEnabled,
      ctx.textIdentity,
      ctx.verseUnitsVersion,
    ],
  );

  const recitationHighlights = useRecitationLineHighlights(
    safePage > 0 ? safePage : 1,
    pageLines,
    lineBackgroundHighlightsMap,
    ctx.textColor,
    ctx.isDarkMode,
  );

  const lineHighlights = useWordFlashHighlights(
    safePage > 0 ? safePage : 1,
    pageLines,
    recitationHighlights,
    ctx.textColor,
    ctx.isDarkMode,
  );

  return useMemo<SerializedPageOverlay | null>(() => {
    if (safePage <= 0 || pageLines.length === 0) return null;

    let cObj: Record<string, Record<string, string>> | undefined;
    for (let i = 0; i < pageLines.length; i++) {
      const ruleMap = lineCharRuleMaps?.[i];
      const colorMap = lineCharColors?.[i];
      if (!ruleMap && !colorMap) continue;
      const lineObj: Record<string, string> = {};
      if (ruleMap) {
        for (const [charIdx, rule] of ruleMap.entries()) {
          const hex = tajweedColors[rule];
          if (hex) lineObj[String(charIdx)] = hex;
        }
      }
      if (colorMap) {
        for (const [charIdx, color] of colorMap.entries()) {
          lineObj[String(charIdx)] = color;
        }
      }
      if (Object.keys(lineObj).length > 0) {
        if (!cObj) cObj = {};
        cObj[String(i)] = lineObj;
      }
    }

    let hObj:
      | Record<
          string,
          Array<{start: number; end: number; color: string; style?: string}>
        >
      | undefined;
    if (lineHighlights.size > 0) {
      for (const [lineIdx, entries] of lineHighlights.entries()) {
        if (entries.length > 0) {
          if (!hObj) hObj = {};
          hObj[String(lineIdx)] = entries.map(e => ({
            start: e.start,
            end: e.end,
            color: e.color,
            ...(e.style ? {style: e.style} : {}),
          }));
        }
      }
    }

    if (!cObj && !hObj) return null;
    return {
      ...(cObj ? {c: cObj} : {}),
      ...(hObj ? {h: hObj} : {}),
    };
  }, [safePage, pageLines.length, lineCharRuleMaps, lineCharColors, lineHighlights]);
}

/**
 * 120Hz native UIKit RTL horizontal Mushaf pager (`UICollectionView`) backed by
 * compiled Rust (`rustybuzz` HarfBuzz) shaping and CoreGraphics drawing.
 *
 * Replaces React Native's `FlatList` for single-page horizontal Digital Khatt Mushaf
 * while keeping 100% parity with Book/Fullscreen layouts, Book page-edge decoration,
 * Surah/Juz/Page labels, Tajweed, Rewayat/Silah, Themes, Bookmarks, 5-color Highlights,
 * Playback, Tilawa 2.1.0 Follow-Along, Search Word Flash, and native SwiftUI sheets.
 */
const RustMushafPager = forwardRef<RustMushafPagerHandle, RustMushafPagerProps>(
  (
    {
      initialPage,
      currentPage,
      textColor,
      labelColor,
      borderColor,
      cardColor,
      bgColor,
      isBookLayout,
      metrics,
      scrollDirection = 'horizontal',
      facingPages = false,
      facingGap = 12,
      contentTopInset = 100,
      contentBottomInset = 100,
      onPageChanged,
      onTap,
      onFirstContent,
    },
    ref,
  ) => {
    const insets = useSafeAreaInsets();
    const {theme, isDarkMode} = useTheme();
    const {i18n: activeI18n} = useTranslation();
    const language = activeI18n.language;

    // Mushaf settings
    const showTajweed = useMushafSettingsStore(s => s.showTajweed);
    const showThemes = useMushafSettingsStore(s => s.showThemes);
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
    const totalPages = script === 'indopak' ? 610 : 604;

    // Programmatic scroll state (imperative ref -> native scrollNonce)
    const [scrollCmd, setScrollCmd] = useState({
      page: initialPage,
      animated: false,
      nonce: 0,
    });
    const [pendingTargetPage, setPendingTargetPage] = useState<number | null>(
      null,
    );
    const activePage = pendingTargetPage ?? currentPage;

    useImperativeHandle(
      ref,
      () => {
        const goToPage = (page: number, animated = false) => {
          const clamped = Math.max(1, Math.min(totalPages, Math.round(page)));
          setPendingTargetPage(clamped === currentPage ? null : clamped);
          setScrollCmd(prev => ({
            page: clamped,
            animated,
            nonce: prev.nonce + 1,
          }));
        };
        return {
          scrollToPage: goToPage,
          scrollToSurah: (surahId: number, animated = false) => {
            const startPages = digitalKhattDataService.initialized
              ? digitalKhattDataService.getSurahStartPages()
              : {};
            const p = startPages[surahId];
            if (p) goToPage(p, animated);
          },
          scrollToVerse: (verseKey: string, animated = false) => {
            const p = digitalKhattDataService.initialized
              ? digitalKhattDataService.getPageForVerse(verseKey)
              : 0;
            if (p) goToPage(p, animated);
          },
        };
      },
      [totalPages, currentPage],
    );

    // Exact darkened strip colors matching PageEdgeDecoration.tsx
    const {edgeStripOuterColor, edgeStripInnerColor} = useMemo(() => {
      const base = Color(cardColor);
      return {
        edgeStripOuterColor: base.darken(0.08).toString(),
        edgeStripInnerColor: base.darken(0.04).toString(),
      };
    }, [cardColor]);

    // Exact per-page label offsets matching DKPageView & constants.ts
    const {labelTop, pageNumberBottom} = useMemo(
      () =>
        getPageLabelOffsets(metrics, {
          isBookLayout,
          insetTop: insets.top,
        }),
      [metrics, isBookLayout, insets.top],
    );

    // Precompute all 604 Surah / Juz / Page labels once per locale or text load
    const pageLabelsJson = useMemo(() => {
      const surahs: string[] = new Array(totalPages);
      const juzs: string[] = new Array(totalPages);
      const pages: string[] = new Array(totalPages);
      const hasData = digitalKhattDataService.initialized;

      for (let p = 1; p <= totalPages; p++) {
        surahs[p - 1] = hasData ? computeSurahLabelForPage(p) : '';
        juzs[p - 1] = i18n.t('common:labels.juzNumber', {
          number: getJuzForPage(p),
        });
        pages[p - 1] = localizeDigits(p);
      }
      return JSON.stringify({surahs, juzs, pages});
      // eslint-disable-next-line react-hooks/exhaustive-deps
    }, [totalPages, language, textIdentity]);

    // Shared overlay store subscriptions
    const allahNameHighlightColor = useMemo(
      () =>
        getAllahNameHighlightColorHex(
          allahNameHighlightColorSetting,
          theme.isDarkMode,
        ),
      [allahNameHighlightColorSetting, theme.isDarkMode],
    );

    const selectedVerseKeys = useMushafVerseSelectionStore(
      s => s.selectedVerseKeys,
    );
    const selectedRewayah = useMushafVerseSelectionStore(
      s => s.selectedRewayah,
    );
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
    const {playbackBgColor, selectionBgColor} = usePageHighlightColors(
      textColor,
      isDarkMode,
    );

    const overlayCtx: SharedOverlayContext = {
      textColor,
      isDarkMode,
      showThemes,
      tajweedEnabled,
      rewayahDiffPaintEnabled,
      showAllahNameHighlight,
      allahNameHighlightColor,
      rewayah,
      textRewayah,
      textIdentity,
      verseUnitsVersion,
      indexedTajweedData,
      selectedVerseKeys,
      selectedRewayah,
      selectedPageNumber,
      persistentHighlights,
      bookmarkedVerseKeys,
      bookmarkRows,
      highlightRows,
      playbackBand,
      basmalaSurah,
      playbackBgColor,
      selectionBgColor,
    };

    // Fixed 3-page sliding window: [prev, current, next] so adjacent pages are
    // 100% painted with overlays BEFORE a swipe completes!
    const prevPage = activePage > 1 ? activePage - 1 : null;
    const nextPage = activePage < totalPages ? activePage + 1 : null;

    const prevOverlay = usePageOverlayEntry(prevPage, overlayCtx);
    const currOverlay = usePageOverlayEntry(activePage, overlayCtx);
    const nextOverlay = usePageOverlayEntry(nextPage, overlayCtx);

    const pageOverlaysJson = useMemo(() => {
      const map: Record<string, SerializedPageOverlay> = {};
      let hasAny = false;
      if (prevPage && prevOverlay) {
        map[String(prevPage)] = prevOverlay;
        hasAny = true;
      }
      if (currOverlay) {
        map[String(activePage)] = currOverlay;
        hasAny = true;
      }
      if (nextPage && nextOverlay) {
        map[String(nextPage)] = nextOverlay;
        hasAny = true;
      }
      return hasAny ? JSON.stringify(map) : '';
    }, [prevPage, prevOverlay, activePage, currOverlay, nextPage, nextOverlay]);

    // ── Page Change Callback ──
    const onPageChangedRef = useRef(onPageChanged);
    onPageChangedRef.current = onPageChanged;

    const handleNativePageChanged = useCallback((event: PageChangedEvent) => {
      const page = event?.nativeEvent?.pageNumber;
      if (typeof page === 'number' && page >= 1) {
        setPendingTargetPage(null);
        onPageChangedRef.current(page);
      }
    }, []);

    // ── First Content / Ready Callback ──
    const onFirstContentRef = useRef(onFirstContent);
    onFirstContentRef.current = onFirstContent;
    const firstContentFiredRef = useRef(false);

    const handleNativePageReady = useCallback((_event: PageReadyEvent) => {
      if (!firstContentFiredRef.current) {
        firstContentFiredRef.current = true;
        onFirstContentRef.current?.();
      }
    }, []);

    // ── Tap Handling (Recitation mistake sheet OR toggle immersive mode) ──
    const onTapRef = useRef(onTap);
    onTapRef.current = onTap;

    const handleNativeTap = useCallback((event: PagerTapLineCharEvent) => {
      const pageNumber = event?.nativeEvent?.pageNumber ?? 0;
      const lineIndex = event?.nativeEvent?.lineIndex ?? -1;
      const charIndex = event?.nativeEvent?.charIndex ?? -1;
      const {marks} = useRecitationTrackingStore.getState();
      if (marks.length > 0 && pageNumber > 0 && lineIndex >= 0 && charIndex >= 0) {
        const lines = digitalKhattDataService.getPageLines(pageNumber);
        const line = lines[lineIndex];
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
      onTapRef.current?.();
    }, []);

    // ── Page-Aware Rewayah Verse-Unit Long-Press & Drag Selection ──
    const dragPageRef = useRef<number>(0);
    const dragStartKeyRef = useRef<string | null>(null);
    const dragCurrentKeyRef = useRef<string | null>(null);

    const handleDragStart = useCallback((event: PagerWordGestureEvent) => {
      const {pageNumber, lineIndex, charIndex} = event.nativeEvent;
      if (pageNumber <= 0 || lineIndex < 0 || charIndex < 0) return;

      const key =
        mushafVerseMapService.findUnitAtCharIndex(
          pageNumber,
          lineIndex,
          charIndex,
        )?.verseKey ?? null;

      dragPageRef.current = pageNumber;
      dragStartKeyRef.current = key;

      if (!key) {
        if (mushafVerseMapService.isShownVerseUnitsPending()) {
          showToast(
            i18n.t('reader:verseUnits.preparing'),
            i18n.t('reader:verseUnits.tryAgainShortly'),
            'none',
          );
        }
        return;
      }

      dragCurrentKeyRef.current = key;
      Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Medium);
      const selection = selectionForUnitKeys([key]);
      if (selection) {
        useMushafVerseSelectionStore
          .getState()
          .selectUnits(selection.rewayah, selection.units, pageNumber);
      }
    }, []);

    const handleDragUpdate = useCallback((event: PagerWordGestureEvent) => {
      const startKey = dragStartKeyRef.current;
      if (!startKey) return;
      const {pageNumber, lineIndex, charIndex} = event.nativeEvent;
      const activeDragPage = dragPageRef.current || pageNumber;
      if (activeDragPage <= 0 || lineIndex < 0 || charIndex < 0) return;

      const currentKey =
        mushafVerseMapService.findUnitAtCharIndex(
          activeDragPage,
          lineIndex,
          charIndex,
        )?.verseKey ?? null;
      if (!currentKey || currentKey === dragCurrentKeyRef.current) return;

      const ordered =
        mushafVerseMapService.getOrderedUnitKeysForPage(activeDragPage);
      const startIdx = ordered.indexOf(startKey);
      const currentIdx = ordered.indexOf(currentKey);
      if (startIdx === -1 || currentIdx === -1) return;

      if (currentIdx < startIdx) {
        if (dragCurrentKeyRef.current !== startKey) {
          dragCurrentKeyRef.current = startKey;
          const selection = selectionForUnitKeys([startKey]);
          if (selection) {
            useMushafVerseSelectionStore
              .getState()
              .selectUnits(selection.rewayah, selection.units, activeDragPage);
          }
        }
        return;
      }

      dragCurrentKeyRef.current = currentKey;
      Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Light);
      const selection = selectionForUnitKeys(
        ordered.slice(startIdx, currentIdx + 1),
      );
      if (selection) {
        useMushafVerseSelectionStore
          .getState()
          .selectUnits(selection.rewayah, selection.units, activeDragPage);
      }
    }, []);

    const handleDragEnd = useCallback((_event: PagerWordGestureEvent) => {
      if (!dragStartKeyRef.current) return;
      const {selectedRewayah: selRewayah, selectedUnits} =
        useMushafVerseSelectionStore.getState();
      const payload = selRewayah
        ? verseActionsPayloadForUnits(selRewayah, selectedUnits)
        : null;
      dragStartKeyRef.current = null;
      dragCurrentKeyRef.current = null;
      if (!payload) return;
      showVerseActions(payload);
    }, []);

    if (!BayaanMushafPagerView) {
      return (
        <View
          style={{
            width: metrics.screenWidth,
            height: metrics.screenHeight,
            backgroundColor: isBookLayout ? bgColor : cardColor,
          }}
        />
      );
    }

    return (
      <BayaanMushafPagerView
        style={{
          width: metrics.screenWidth,
          height: metrics.screenHeight,
        }}
        initialPage={initialPage}
        targetPage={scrollCmd.page}
        scrollNonce={scrollCmd.nonce}
        scrollAnimated={scrollCmd.animated}
        script={script}
        rewayah={textRewayah || rewayah}
        darkMode={isDarkMode}
        tajweedEnabled={tajweedEnabled}
        arabicTextWeight={arabicTextWeight}
        isBookLayout={isBookLayout}
        symmetricEdges={metrics.symmetricEdges}
        centerShortPages={metrics.centerShortPages}
        textColor={textColor}
        dividerColor={labelColor}
        labelColor={labelColor}
        borderColor={borderColor}
        cardColor={cardColor}
        bgColor={bgColor}
        edgeStripOuterColor={edgeStripOuterColor}
        edgeStripInnerColor={edgeStripInnerColor}
        pageWidth={metrics.pageWidth}
        pageOffsetX={metrics.pageOffsetX}
        contentWidth={metrics.contentWidth}
        contentHeight={metrics.contentHeight}
        baseLineHeight={metrics.baseLineHeight}
        paddingHorizontal={metrics.paddingHorizontal}
        paddingTop={metrics.paddingTop}
        safeAreaTop={insets.top}
        labelTop={labelTop}
        pageNumberBottom={pageNumberBottom}
        pageLabelsJson={pageLabelsJson}
        pageOverlaysJson={pageOverlaysJson}
        scrollDirection={scrollDirection}
        facingPages={facingPages}
        facingGap={facingGap}
        contentTopInset={contentTopInset}
        contentBottomInset={contentBottomInset}
        onPageChanged={handleNativePageChanged}
        onTapEmpty={handleNativeTap}
        onVerseDragStart={handleDragStart}
        onVerseDragUpdate={handleDragUpdate}
        onVerseDragEnd={handleDragEnd}
        onPageReady={handleNativePageReady}
      />
    );
  },
);

RustMushafPager.displayName = 'RustMushafPager';

export default React.memo(RustMushafPager);
