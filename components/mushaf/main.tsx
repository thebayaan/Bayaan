import React, {
  useState,
  useMemo,
  useRef,
  useCallback,
  useEffect,
  useLayoutEffect, // @ai
} from 'react';
// @ai-start
import {
  HEADER_ITEM_SIZE,
  HEADER_PILL_PADDING,
  tintedHeaderRight,
  tintedRootBackOptions,
} from '@/components/TintedHeader';
// @ai-end
import {useKeepAwake} from 'expo-keep-awake';
import {
  View,
  StyleSheet,
  Text,
  Pressable,
  ScrollView,
  type ListViewToken,
  StatusBar,
  BackHandler,
  useWindowDimensions,
  type LayoutChangeEvent,
} from 'react-native';
import type {ViewInstance} from 'react-native'; // @ai
import {useResponsive} from '@/hooks/useResponsive';
import {FlatList} from 'react-native-gesture-handler';
import Animated, {
  useSharedValue,
  useAnimatedStyle,
  withTiming,
} from 'react-native-reanimated';
import {useRouter, useNavigation} from 'expo-router';
import type {NativeStackNavigationProp} from 'expo-router/native-stack'; // @ai
import {useTheme} from '@/hooks/useTheme';
import {useReadingThemeColors} from '@/hooks/useReadingThemeColors';
import {Ionicons} from '@expo/vector-icons';
import {ReaderOptionsIcon, ShareIcon} from '@/components/ActionIcons'; // @ai
import {mushafShareUrl, shareUrl} from '@/utils/shareUtils';
import branding from '@/config/branding';
import {GlassView} from 'expo-glass-effect';
import {
  USE_GLASS,
  useGlassColorScheme,
  useGlassTint,
} from '@/hooks/useGlassProps';
import {FrostedView} from '@/components/FrostedView';
import {BackButton} from '@/components/BackButton';
import MushafSearchView from './MushafSearchView';
// @ai-start
import {TabletDialog} from '@/components/layout/TabletDialog';
import {SHEET_MAX_HEIGHT} from '@/components/sheets/AdaptiveActionSheet';
// @ai-end
import {moderateScale, verticalScale} from '@/utils/scale';
import Color from 'color';
import {useSafeAreaInsets} from 'react-native-safe-area-context';
import {
  getJuzForPage,
  getPageEdgeLayout,
  getPageLabelOffsets, // @ai
  readerListKey, // @ai
  singlePageLayout, // @ai
  useMushafLayout,
  type MushafLayoutMetrics,
} from './constants';
import {digitalKhattDataService} from '@/services/mushaf/DigitalKhattDataService';
import {SURAHS} from '@/data/surahData';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {getRewayahShortLabel} from '@/utils/rewayahLabels';
import {mushafSessionStore} from '@/services/mushaf/MushafSessionStore';
import {useMushafNavigationStore} from '@/store/mushafNavigationStore';
// @ai-start
import {
  SELECTION_FLASH_MS,
  flashedSelectionClearer,
  useMushafVerseSelectionStore,
} from '@/store/mushafVerseSelectionStore';
// @ai-end
import {useMushafPlayerStore} from '@/store/mushafPlayerStore';
import {useVerseAnnotationsStore} from '@/store/verseAnnotationsStore';
import {
  followShownRewayah, // @ai
  mushafVerseMapService,
  verseNavigationTarget, // @ai
} from '@/services/mushaf/MushafVerseMapService';
import type {RewayahId} from '@/services/rewayah/RewayahIdentity'; // @ai
import {useMushafAutoPageTurn} from '@/hooks/useMushafAutoPageTurn';
import {MushafPlayerBar} from './MushafPlayerBar';
import {useRecitationFollowAlong} from './RecitationMicButton';
import SkiaPage from './skia/SkiaPage';
import RustMushafPage from './native/RustMushafPage';
import RustMushafPager, {
  type RustMushafPagerHandle,
} from './native/RustMushafPager';
import NativeReadingList from './native/NativeReadingList';
import {isRustMushafEnabled} from '@/services/mushaf/rustMushafWarmup';
import {
  isBayaanNativePagerAvailable,
  isBayaanNativeReadingListAvailable,
} from '@/modules/bayaan-core';
import {
  isNativeSwiftUISheetsEnabled,
  shareNativeMushafPage,
  showNativeMushafSearch,
  showNativeReadingOptions,
} from '@/services/mushaf/nativeMushafBridge';
import QCFPage, {type QCFPageFrame} from './qcf/QCFPage';
import {useDrawsQCF} from './qcf/useDrawsQCF'; // @ai
import {qcfDataService} from '@/services/mushaf/QCFDataService'; // @ai
import ReadingPageView from './reading/ReadingPageView';
import ContinuousListView, {
  type ContinuousListViewHandle,
} from './reading/ContinuousListView';
import ContinuousMushafView from './skia/ContinuousMushafView';
import PageEdgeDecoration, {
  EDGE_BORDER_RADIUS,
  EDGE_HORIZONTAL_INSET,
} from './PageEdgeDecoration';
import {analyticsService} from '@/services/analytics/AnalyticsService';
import {
  qcfFontLoader,
  getQCFFontVariant,
} from '@/services/mushaf/QCFFontLoader'; // @ai
import {mushafPreloadService} from '@/services/mushaf/MushafPreloadService';
// @ai-start
import {useFirstContent} from '@/hooks/useFirstContent';
import {appLayoutDirection, isRTL} from '@/utils/rtl';
import {useTranslation} from 'react-i18next';
import i18n from '@/i18n';
import {getSurahDisplayName, localizeDigits} from '@/i18n/format';
// @ai-end
import {useHeaderHeight} from 'expo-router/react-navigation'; // @ai
import {RewayahFallbackBanner} from '@/components/MushafSettingsContent'; // @ai
// @ai-start
import {ReaderKeyCommands} from '@/components/keyboard/ReaderKeyCommands';
import {keyCommandsSupported} from '@/services/keyboard/keyCommands';
import {closeTopSheet} from '@/services/keyboard/keyActions';
import {ReadingSettingsPopover} from '@/components/popovers/ToolPopovers'; // @ai
import {sameSpread, spreadPageToShow} from './spreadPage'; // @ai
// @ai-end

// @ai-start
// The header's two actions sit in fixed slots, so the action pill has a
// known width; the back item takes the same width and the title centers.
const HEADER_ACTION_SLOT = moderateScale(36);
const HEADER_SIDE_WIDTH = 2 * HEADER_ACTION_SLOT + 2 * HEADER_PILL_PADDING;
// iOS insets the bar's side items 20pt from the screen edges; the title
// keeps this much clear of them.
const HEADER_EDGE_INSET = 20;
const HEADER_TITLE_GAP = moderateScale(6);
const headerSlotStyle = {
  width: HEADER_ACTION_SLOT,
  height: HEADER_ITEM_SIZE,
  alignItems: 'center',
  justifyContent: 'center',
} as const;
// @ai-end
const TOTAL_PAGES = 604;
import {showSheet} from '@/components/sheets/sheetControl'; // @ai
// @ai-start
import {ReaderLayoutTransition} from '@/components/mushaf-options/ReaderLayoutTransition';
import {readingLayoutOf} from '@/components/mushaf-options/readingLayout';
// @ai-end
const ANIMATION_DURATION = 300;

// ============================================================================
// Spread helpers — iPad landscape renders two facing pages per FlatList item.
// Spread N (0-indexed) contains pages (2N+1, 2N+2), with the odd page on the
// right and the even page on the left (standard RTL mushaf convention).
// ============================================================================
interface Spread {
  /** Odd-numbered page (right side in RTL reading order). */
  right: number;
  /** Even-numbered page (left side). `null` only if the mushaf has an odd
   *  total page count — for 604 pages every spread has both. */
  left: number | null;
}

const SPREAD_COUNT = Math.ceil(TOTAL_PAGES / 2);

// @ai-start
/** A page the pager can scroll to. `scrollToIndex` throws for any other. */
function isMushafPage(page: number): boolean {
  return Number.isInteger(page) && page >= 1 && page <= TOTAL_PAGES;
}
// @ai-end

function pageToSpreadIndex(page: number): number {
  return Math.floor((page - 1) / 2);
}

// ============================================================================
// Helpers
// ============================================================================

// @ai-start
function getSurahNamesForPage(pageNumber: number, mushaf1440 = false): string {
  // The surahs whose title is on the page. Mushaf 1440's print places some
  // titles on another page than the DigitalKhatt layout does (a title that
  // ended a 1421H page opens the next 1441H page).
  const titleSurahs = mushaf1440
    ? qcfDataService
        .getPage(pageNumber)
        .lines.map(line =>
          line.kind === 'surah_name' ? (line.surahNumber ?? 0) : 0,
        )
    : digitalKhattDataService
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

  // Fallback: surah_number is only set on surah_name lines in the DB,
  // so pages without a header need the pageToSurah mapping.
  const pageToSurah = digitalKhattDataService.getPageToSurah();
  const surahId = pageToSurah[pageNumber];
  if (surahId >= 1 && surahId <= 114)
    return getSurahDisplayName(SURAHS[surahId - 1]);
  return '';
}
// @ai-end

// @ai-start
function getJuzLabelForPage(pageNumber: number): string {
  return i18n.t('common:labels.juzNumber', {
    number: getJuzForPage(pageNumber),
  });
}
// @ai-end

// ============================================================================
// Digital Khatt PageView (Skia-based with DK V1/V2 fonts)
// ============================================================================
// @ai-start
const DKPageView: React.FC<{
  pageNumber: number;
  textColor: string;
  surahLabel: string;
  juzLabel: string;
  pageLabel: string;
  labelColor: string;
  borderColor: string;
  cardColor: string;
  bgColor: string;
  isBookLayout: boolean;
  metrics: MushafLayoutMetrics;
  onTap?: () => void;
  onFirstContent?: () => void;
}> = ({
  pageNumber,
  textColor,
  surahLabel,
  juzLabel,
  pageLabel,
  labelColor,
  borderColor,
  cardColor,
  bgColor,
  isBookLayout,
  metrics,
  onTap,
  onFirstContent,
}) => {
  const [pageReady, setPageReady] = useState(false);
  const insets = useSafeAreaInsets();
  // @ai — Mushaf 1440's glyphs (Hafs); another rewayah draws with the
  // Madani font on the same page.
  const isQCF = useDrawsQCF();
  const useRustNative = !isQCF && isRustMushafEnabled();
  const shownSurahLabel = isQCF
    ? getSurahNamesForPage(pageNumber, true)
    : surahLabel;
  // A Skia page has opacity 0 until it is ready, so this reports after the
  // commit that shows it. QCFPage reports for itself.
  useFirstContent(pageReady && !isQCF, onFirstContent);

  const {isRightPage, contentMarginLeft} = useMemo(
    () => getPageEdgeLayout(pageNumber),
    [pageNumber],
  );

  // On tablet single-page views there is no facing page on the "spine" side,
  // so the asymmetric book-edge look leaves a sharp corner floating in empty
  // edgeBg — the user perceives that as a clipped / cut-off card. Render
  // with all four corners rounded instead. `facingPages` is still the source
  // of truth: once we add the real two-page spread, that path will use the
  // asymmetric decoration on each half of the spread.
  // @ai getMushafLayout marks those layouts with `symmetricEdges`.
  const useSymmetricEdges = isBookLayout && metrics.symmetricEdges; // @ai

  // In fullscreen mode, use symmetric padding; in book mode the content sits
  // against the spine. When we force symmetric edges on tablet single-page
  // we also symmetric-center the content so labels and page number align
  // with the centered card.
  const effectiveMarginLeft =
    isBookLayout && !useSymmetricEdges ? contentMarginLeft : undefined;
  const effectiveOuterMargin =
    isBookLayout && !useSymmetricEdges
      ? metrics.pageWidth - contentMarginLeft - metrics.contentWidth
      : metrics.paddingHorizontal;
  const effectiveLabelLeft =
    isBookLayout && !useSymmetricEdges
      ? contentMarginLeft + 8
      : metrics.paddingHorizontal + 8;

  // @ai — where Mushaf 1440 draws: the same text block as SkiaPage.
  const qcfContentLeft = effectiveMarginLeft ?? metrics.paddingHorizontal;
  const qcfFrame = useMemo<QCFPageFrame>(
    () => ({
      width: metrics.pageWidth,
      height: metrics.screenHeight,
      contentLeft: qcfContentLeft,
      contentTop: metrics.paddingTop,
      contentWidth: metrics.contentWidth,
      contentHeight: metrics.contentHeight,
      lineHeight: metrics.baseLineHeight,
      centerOpeningPages: metrics.centerShortPages, // @ai
    }),
    [
      metrics.pageWidth,
      metrics.screenHeight,
      qcfContentLeft,
      metrics.paddingTop,
      metrics.contentWidth,
      metrics.contentHeight,
      metrics.baseLineHeight,
      metrics.centerShortPages,
    ],
  );

  // @ai The label offsets live next to the gutter floors in constants.ts.
  const {labelTop, pageNumberBottom} = getPageLabelOffsets(metrics, {
    isBookLayout,
    insetTop: insets.top,
  });

  return (
    <View
      style={{
        width: metrics.pageWidth,
        // Page geometry and the Quran canvas use physical book coordinates.
        direction: 'ltr',
        height: metrics.screenHeight,
        backgroundColor: isBookLayout ? bgColor : cardColor,
        // QCF fonts load async and Rust native draws synchronously from its
        // pre-warmed LRU cache — keep visible immediately with zero blank flash.
        opacity: isQCF || useRustNative ? 1 : pageReady ? 1 : 0,
      }}>
      {isBookLayout && (
        <>
          {/* Card-colored background inside the frame, rounded to match outermost border */}
          <View
            style={[
              {
                position: 'absolute',
                top: insets.top,
                bottom: insets.top,
                backgroundColor: cardColor,
              },
              useSymmetricEdges
                ? {
                    left: EDGE_HORIZONTAL_INSET,
                    right: EDGE_HORIZONTAL_INSET,
                    borderTopLeftRadius: EDGE_BORDER_RADIUS,
                    borderBottomLeftRadius: EDGE_BORDER_RADIUS,
                    borderTopRightRadius: EDGE_BORDER_RADIUS,
                    borderBottomRightRadius: EDGE_BORDER_RADIUS,
                  }
                : isRightPage
                  ? {
                      left: 0,
                      right: EDGE_HORIZONTAL_INSET,
                      borderTopRightRadius: EDGE_BORDER_RADIUS,
                      borderBottomRightRadius: EDGE_BORDER_RADIUS,
                    }
                  : {
                      left: EDGE_HORIZONTAL_INSET,
                      right: 0,
                      borderTopLeftRadius: EDGE_BORDER_RADIUS,
                      borderBottomLeftRadius: EDGE_BORDER_RADIUS,
                    },
            ]}
          />
        </>
      )}
      {isQCF ? (
        <QCFPage
          pageNumber={pageNumber}
          textColor={textColor}
          dividerColor={labelColor}
          frame={qcfFrame} // @ai
          onReady={() => setPageReady(true)}
          onTap={onTap}
          onFirstContent={onFirstContent}
        />
      ) : useRustNative ? (
        <RustMushafPage
          pageNumber={pageNumber}
          textColor={textColor}
          dividerColor={labelColor}
          contentMarginLeft={effectiveMarginLeft}
          onReady={() => setPageReady(true)}
          onTap={onTap}
          screenWidth={metrics.pageWidth}
          screenHeight={metrics.screenHeight}
          contentWidth={metrics.contentWidth}
          contentHeight={metrics.contentHeight}
          baseLineHeight={metrics.baseLineHeight}
          paddingHorizontal={metrics.paddingHorizontal}
          paddingTop={metrics.paddingTop}
          centerShortPages={metrics.centerShortPages}
          enableThemes={true}
        />
      ) : (
        <SkiaPage
          pageNumber={pageNumber}
          textColor={textColor}
          dividerColor={labelColor}
          contentMarginLeft={effectiveMarginLeft}
          onReady={() => setPageReady(true)}
          onTap={onTap}
          screenWidth={metrics.pageWidth}
          screenHeight={metrics.screenHeight}
          contentWidth={metrics.contentWidth}
          contentHeight={metrics.contentHeight}
          baseLineHeight={metrics.baseLineHeight}
          paddingHorizontal={metrics.paddingHorizontal}
          paddingTop={metrics.paddingTop}
          centerShortPages={metrics.centerShortPages} // @ai
        />
      )}
      {isBookLayout && (
        <PageEdgeDecoration
          isRightPage={isRightPage}
          borderColor={borderColor}
          pageColor={cardColor}
          symmetric={useSymmetricEdges}
        />
      )}
      {/* Surah name(s) — top left */}
      <Text
        style={[
          styles.pageLabel,
          {
            color: labelColor,
            top: labelTop,
            left: effectiveLabelLeft,
          },
        ]}
        numberOfLines={1}>
        {shownSurahLabel}
      </Text>
      {/* Juz number — top right */}
      <Text
        style={[
          styles.pageLabel,
          {
            color: labelColor,
            top: labelTop,
            right: effectiveOuterMargin + 8,
            textAlign: 'right',
          },
        ]}
        numberOfLines={1}>
        {juzLabel}
      </Text>
      {/* Page number — bottom center */}
      <Text
        style={[
          styles.pageLabel,
          {
            color: labelColor,
            bottom: pageNumberBottom,
            left: 0,
            right: 0,
            textAlign: 'center',
          },
        ]}>
        {pageLabel}
      </Text>
    </View>
  );
};
// @ai-end

// ============================================================================
// DKSpreadView: FlatList item that hosts either a single centered page
// (phone + iPad portrait) or two facing pages (iPad landscape).
//
// When `metrics.facingPages` is true, the view renders
//   [ even-page | gap | odd-page ]
// so RTL reading order (right → left) matches a physical mushaf.
// ============================================================================
// @ai-start
const DKSpreadView: React.FC<{
  /** Primary page (odd / right side in facing mode). */
  pageNumber: number;
  /** Facing left page (even). Only used when `metrics.facingPages` is true. */
  leftPageNumber?: number | null;
  textColor: string;
  labelColor: string;
  borderColor: string;
  cardColor: string;
  bgColor: string;
  edgeBg: string;
  isBookLayout: boolean;
  metrics: MushafLayoutMetrics;
  onTap?: () => void;
  onFirstContent?: () => void;
}> = ({
  pageNumber,
  leftPageNumber,
  textColor,
  labelColor,
  borderColor,
  cardColor,
  bgColor,
  edgeBg,
  isBookLayout,
  metrics,
  onTap,
  onFirstContent,
}) => {
  const spreadBg = isBookLayout ? edgeBg : cardColor;
  // Two facing pages report once, when both have content: half a spread is not
  // the page the user asked for. A page can report again (a remount of
  // QCFPage), so this counts pages, not reports.
  const pagesWithContentRef = useRef(new Set<number>());
  const facingPageContent = (page: number) =>
    onFirstContent &&
    (() => {
      const pages = pagesWithContentRef.current;
      if (pages.has(page)) return;
      pages.add(page);
      if (pages.size === 2) onFirstContent();
    });

  // Phone landscape: scrollable page, offset past the cutout.
  // @ai pageOffsetX is the left cutout inset, and 0 where there is none. The
  // inverted list flips both the list and each cell, so left stays left.
  if (metrics.scrollContainerHeight) {
    return (
      <ScrollView
        style={{
          width: metrics.screenWidth,
          height: metrics.scrollContainerHeight,
          backgroundColor: spreadBg,
        }}
        contentContainerStyle={{
          height: metrics.screenHeight,
          paddingLeft: metrics.pageOffsetX, // @ai
        }}
        showsVerticalScrollIndicator={false}
        bounces={false}>
        <DKPageView
          pageNumber={pageNumber}
          textColor={textColor}
          surahLabel={getSurahNamesForPage(pageNumber)}
          juzLabel={getJuzLabelForPage(pageNumber)}
          pageLabel={localizeDigits(pageNumber)}
          labelColor={labelColor}
          borderColor={borderColor}
          cardColor={cardColor}
          bgColor={bgColor}
          isBookLayout={isBookLayout}
          metrics={metrics}
          onTap={onTap}
          onFirstContent={onFirstContent}
        />
      </ScrollView>
    );
  }

  // Fast-path for phones: width === screenWidth + offset === 0 means the
  // outer wrapper is a no-op, matching the pre-iPad layout byte-for-byte.
  const needsCentering = metrics.pageWidth < metrics.screenWidth;

  if (!needsCentering) {
    return (
      <DKPageView
        pageNumber={pageNumber}
        textColor={textColor}
        surahLabel={getSurahNamesForPage(pageNumber)}
        juzLabel={getJuzLabelForPage(pageNumber)}
        pageLabel={localizeDigits(pageNumber)}
        labelColor={labelColor}
        borderColor={borderColor}
        cardColor={cardColor}
        bgColor={bgColor}
        isBookLayout={isBookLayout}
        metrics={metrics}
        onTap={onTap}
        onFirstContent={onFirstContent}
      />
    );
  }

  // iPad landscape: render two facing pages side by side. Even page on the
  // left, odd page on the right. The inner DKPageView sizes itself with
  // `metrics.pageWidth` so the pair fits within `screenWidth` with
  // `facingGap` breathing room.
  if (metrics.facingPages && leftPageNumber != null) {
    return (
      <View
        style={{
          width: metrics.screenWidth,
          height: metrics.screenHeight,
          backgroundColor: spreadBg,
          flexDirection: 'row',
          direction: 'ltr',
          justifyContent: 'center',
          alignItems: 'center',
        }}>
        <DKPageView
          pageNumber={leftPageNumber}
          textColor={textColor}
          surahLabel={getSurahNamesForPage(leftPageNumber)}
          juzLabel={getJuzLabelForPage(leftPageNumber)}
          pageLabel={localizeDigits(leftPageNumber)}
          labelColor={labelColor}
          borderColor={borderColor}
          cardColor={cardColor}
          bgColor={bgColor}
          isBookLayout={isBookLayout}
          metrics={metrics}
          onTap={onTap}
          onFirstContent={facingPageContent(leftPageNumber)}
        />
        <View style={{width: metrics.facingGap, height: '100%'}} />
        <DKPageView
          pageNumber={pageNumber}
          textColor={textColor}
          surahLabel={getSurahNamesForPage(pageNumber)}
          juzLabel={getJuzLabelForPage(pageNumber)}
          pageLabel={localizeDigits(pageNumber)}
          labelColor={labelColor}
          borderColor={borderColor}
          cardColor={cardColor}
          bgColor={bgColor}
          isBookLayout={isBookLayout}
          metrics={metrics}
          onTap={onTap}
          onFirstContent={facingPageContent(pageNumber)}
        />
      </View>
    );
  }

  // iPad portrait single-page: centered in spread area.
  return (
    <View
      style={{
        width: metrics.screenWidth,
        height: metrics.screenHeight,
        backgroundColor: spreadBg,
        alignItems: 'center',
      }}>
      <DKPageView
        pageNumber={pageNumber}
        textColor={textColor}
        surahLabel={getSurahNamesForPage(pageNumber)}
        juzLabel={getJuzLabelForPage(pageNumber)}
        pageLabel={localizeDigits(pageNumber)}
        labelColor={labelColor}
        borderColor={borderColor}
        cardColor={cardColor}
        bgColor={bgColor}
        isBookLayout={isBookLayout}
        metrics={metrics}
        onTap={onTap}
        onFirstContent={onFirstContent}
      />
    </View>
  );
};
// @ai-end

// ============================================================================
// MushafViewer (main exported component)
// ============================================================================
interface MushafViewerProps {
  pageNumber: number;
  /** Surah the viewer was opened for, when `pageNumber` was derived from it. */
  initialSurahId?: number; // @ai
  initialVerseKey?: string;
  /**
   * Called once, when the page that the viewer opens on has content (RFC-023
   * step 5). Only that page reports: the list mounts it first.
   */
  onFirstContent?: () => void; // @ai
}

/** A surah the reader was explicitly sent to, pinned to the page it starts on. */
type AskedSurah = {surahId: number; page: number}; // @ai

export default function MushafViewer({
  pageNumber: initialPage,
  initialSurahId,
  initialVerseKey,
  onFirstContent, // @ai
}: MushafViewerProps) {
  // @ai-start
  // On Android the unmount-time deactivate rejects when the OS destroyed the
  // Activity first ("The current activity is no longer available"). The
  // library option catches that rejection; the screen lock is gone anyway.
  useKeepAwake(undefined, {suppressDeactivateWarnings: true});
  // @ai-end
  const {t} = useTranslation(['reader', 'common']);
  const [currentPage, setCurrentPage] = useState(initialPage);
  // @ai-start
  // Read by the viewability handler, which must not change identity. A spread
  // shows two pages, so keep whichever one the reader was already on instead
  // of snapping to the spread's first page (page 2 would become page 1 after
  // a round trip to landscape).
  const currentPageRef = useRef(initialPage);
  currentPageRef.current = currentPage;
  // @ai-end
  // @ai-start
  // Twelve pages open one surah and start another (591 has At-Tariq and
  // Al-A'la; 601-604 start three apiece). `pageToSurah` can only name one
  // surah per page, so it names the last one to start there. When the
  // reader was sent to a specific surah, remember it for as long as they
  // stay on that page; turning the page makes the question moot.
  const [askedSurah, setAskedSurah] = useState<AskedSurah | null>(() => {
    if (initialSurahId) return {surahId: initialSurahId, page: initialPage};
    // Reopened at the last-read page with nothing else asked (Continue
    // reading, the widget, the restore at launch): the surah the header
    // named there, saved with the page. The page alone names the last surah
    // to start on it, which was then saved over the one being read (open
    // Al-Ikhlas, go back, Continue reading, go back: An-Nas).
    const resumed =
      !initialVerseKey && mushafSessionStore.getLastReadPage() === initialPage
        ? mushafSessionStore.getLastReadSurahId()
        : null;
    return resumed &&
      digitalKhattDataService.getSurahStartPages()[resumed] === initialPage
      ? {surahId: resumed, page: initialPage}
      : null;
  });
  useEffect(() => {
    setAskedSurah(prev => (prev && prev.page !== currentPage ? null : prev));
  }, [currentPage]);
  // @ai-end
  const [isImmersive, setIsImmersive] = useState(false);
  const [isSearchMode, setIsSearchModeRaw] = useState(false);
  const [autoFocusSearch, setAutoFocusSearch] = useState(false);
  const setIsSearchMode = useCallback(
    (value: boolean | ((prev: boolean) => boolean), autoFocus?: boolean) => {
      const next = typeof value === 'function' ? value(isSearchMode) : value;
      setIsSearchModeRaw(next);
      // Defer store update to avoid setState-during-render
      queueMicrotask(() => {
        useMushafPlayerStore.setState({isSearchMode: next});
      });
      if (!next) setAutoFocusSearch(false);
      else if (autoFocus) setAutoFocusSearch(true);
    },
    [isSearchMode],
  );
  // iOS 26: sync search mode from store (toolbar search button sets store directly)
  const storeSearchMode = useMushafPlayerStore(s => s.isSearchMode);
  useEffect(() => {
    if (!USE_GLASS) return;
    if (storeSearchMode !== isSearchMode) {
      setIsSearchModeRaw(storeSearchMode);
      // Toolbar search button always means "search with focus"
      if (storeSearchMode) setAutoFocusSearch(true);
    }
  }, [storeSearchMode]);

  const {theme, isDarkMode} = useTheme();
  const readingColors = useReadingThemeColors();
  const glassColorScheme = useGlassColorScheme();
  const glassTint = useGlassTint(); // @ai
  const pageLayout = useMushafSettingsStore(s => s.pageLayout);
  const viewMode = useMushafSettingsStore(s => s.viewMode);
  const scrollDirection = useMushafSettingsStore(s => s.scrollDirection);
  const rewayah = useMushafSettingsStore(s => s.rewayah);
  const mushafRenderer = useMushafSettingsStore(s => s.mushafRenderer);
  const rewayahFallbackFrom = useMushafSettingsStore(
    s => s.rewayahFallbackFrom,
  ); // @ai
  const isVertical = scrollDirection === 'vertical';
  const isBookLayout = pageLayout === 'book';
  const edgeBg = isDarkMode ? '#000' : readingColors.card;
  const pageBg = isDarkMode ? readingColors.card : readingColors.background;
  const edgeBorderColor = isDarkMode
    ? Color(theme.colors.border).darken(0.3).toString()
    : Color(theme.colors.border).lighten(0.3).toString();
  const router = useRouter();
  const navigation = useNavigation();
  // @ai: the stack's own events (transitionEnd) for the title pill
  const stackNavigation =
    useNavigation<
      NativeStackNavigationProp<Record<string, object | undefined>>
    >();
  const flatListRef = useRef<FlatList>(null);
  const rustPagerRef = useRef<RustMushafPagerHandle>(null);
  const continuousListRef = useRef<ContinuousListViewHandle>(null);
  const isQCF = useDrawsQCF();
  const insets = useSafeAreaInsets();
  // @ai — the iOS 26 Stack header is transparent and drawn over the content
  const rawHeaderHeight = useHeaderHeight(); // @ai
  const {isTablet} = useResponsive();
  const {width: windowWidth, height: windowHeight} = useWindowDimensions();
  // @ai: the header title's box, between the two side items
  const headerTitleWidth =
    windowWidth -
    2 * (HEADER_EDGE_INSET + HEADER_SIDE_WIDTH + HEADER_TITLE_GAP);
  // How far the title pill is moved onto the screen's midline.
  const [titleShift, setTitleShift] = useState(0);
  const titleShiftRef = useRef(0);
  const titlePillRef = useRef<ViewInstance>(null);
  // Hidden until measured once the screen has settled: measured during the
  // push, its window position includes the slide and the shift is wrong.
  const [titleReady, setTitleReady] = useState(false);
  const titleSettledRef = useRef(false);
  const centerTitlePill = useCallback(() => {
    if (!titleSettledRef.current) return;
    titlePillRef.current?.measureInWindow((x, _y, w) => {
      // x includes the current shift; take it out to get where it lands.
      const landed = x - titleShiftRef.current + w / 2;
      const next = Math.round((windowWidth / 2 - landed) * 2) / 2;
      if (Math.abs(next - titleShiftRef.current) < 0.5) return;
      titleShiftRef.current = next;
      setTitleShift(next);
    });
  }, [windowWidth]);
  useEffect(() => {
    if (!USE_GLASS) return;
    const settle = () => {
      if (titleSettledRef.current) return;
      titleSettledRef.current = true;
      // A frame for the header's own layout, then measure and show.
      requestAnimationFrame(() => {
        centerTitlePill();
        requestAnimationFrame(() => setTitleReady(true));
      });
    };
    const unsubscribe = stackNavigation.addListener('transitionEnd', settle);
    // Opened without a push transition (first screen): settle anyway.
    const fallback = setTimeout(settle, 700);
    return () => {
      unsubscribe();
      clearTimeout(fallback);
    };
  }, [stackNavigation, centerTitlePill]);
  // A paged, `inverted` FlatList preserves its pixel scroll offset when its
  // items resize, so the visible page drifts to a different index (old offset
  // ÷ new item width); `initialScrollIndex` is mount-only and never re-fires.
  // Each reader list is keyed with `readerListKey` (what it shows + its item
  // width, never the height), so it remounts at `initialScrollIndex =
  // currentPage` on rotation, on a Stage Manager resize and on a switch
  // between pages and spreads, and the keyboard never remounts it. // @ai

  // Measured size of the FlatList container. Using `useWindowDimensions()`
  // alone overestimates the available space on iPad because the stack
  // header and toolbar eat real pixels that `useSafeAreaInsets()` does not
  // report. `onLayout` gives us the exact space the pages actually own.
  const [containerSize, setContainerSize] = useState<{
    width: number;
    height: number;
  } | null>(null);

  const onContainerLayout = useCallback((e: LayoutChangeEvent) => {
    const {width, height} = e.nativeEvent.layout;
    setContainerSize(prev => {
      if (prev && prev.width === width && prev.height === height) return prev;
      return {width, height};
    });
  }, []);

  // On rotation the measured size is stale for a frame — fall back to window
  // dims until `onLayout` reports the new size.
  useEffect(() => {
    setContainerSize(null);
  }, [windowWidth, windowHeight]);

  // Live mushaf layout metrics — tracks rotation / iPad / safe area.
  // On non-glass devices the `MushafPlayerBar` renders as a fixed-height
  // absolute bar; account for it so the page never sits underneath.
  //
  // Phone path: keep behaviour identical — don't pass measured dims so the
  // existing frozen-padding math still applies.
  // Tablet path: always use measured dims (falls back to window on first frame).
  const metrics = useMushafLayout({
    insets,
    // @ai-start
    // The side insets the page keeps clear of, as the header and toolbar
    // below do. On iOS they are the cutout (the sensor housing, 59/59 on a
    // Dynamic Island phone in landscape). On Android they are the display
    // cutout (a punch-hole camera) and, with button navigation, the
    // translucent navigation bar of the edge-to-edge app.
    sideInsets: {left: insets.left, right: insets.right},
    // @ai-end
    toolbarHeight: USE_GLASS ? 0 : 60,
    headerHeight: USE_GLASS ? 0 : 60,
    containerWidth: isTablet ? containerSize?.width : undefined,
    containerHeight: isTablet ? containerSize?.height : undefined,
  });
  // @ai-start
  // The vertical mushaf shows one page per row, also where the pager shows
  // spreads.
  const scrollMetrics = useMemo(() => singlePageLayout(metrics), [metrics]);
  // The list and translation views take the live size: the measured pane
  // on iPad, the window on a phone. They used to fall back to the screen
  // size the app launched with (portrait), so in phone landscape the pager
  // paged by the landscape width over portrait-sized pages: two narrow pages
  // side by side, each swipe moving more than two, the lower half cut off.
  // A phone's landscape `metrics.screenHeight` is the zoomed mushaf page,
  // taller than the screen, so phones take the window height.
  const readingPageSize = useMemo(
    () => ({
      width: metrics.screenWidth,
      height: isTablet ? metrics.screenHeight : windowHeight,
    }),
    [isTablet, metrics.screenWidth, metrics.screenHeight, windowHeight],
  );
  // A tap on the status bar scrolls a vertical reader back to page 1. On
  // iPad the toolbar sits close enough to the status bar (the mini in
  // landscape) that tapping its buttons did that too, so iPads turn it off.
  const scrollsToTop = !isTablet;
  // @ai-end

  // Reanimated overlay animation (same pattern as PlayerContent)
  const overlayOpacity = useSharedValue(1);

  useEffect(() => {
    overlayOpacity.value = withTiming(isImmersive ? 0 : 1, {
      duration: ANIMATION_DURATION,
    });
  }, [isImmersive, overlayOpacity]);

  const overlayAnimatedStyle = useAnimatedStyle(() => ({
    opacity: overlayOpacity.value,
  }));

  const toggleImmersive = useCallback(() => {
    setIsImmersive(prev => {
      useMushafPlayerStore.setState({isImmersive: !prev});
      return !prev;
    });
  }, []);

  const pages = useMemo(
    () => Array.from({length: TOTAL_PAGES}, (_, i) => i + 1),
    [],
  );

  // Spread list — only used when `metrics.facingPages` is true (iPad
  // landscape). Kept stable across renders to avoid re-triggering FlatList
  // recycling on every metrics change.
  const spreads = useMemo<Spread[]>(
    () =>
      Array.from({length: SPREAD_COUNT}, (_, i) => {
        const right = i * 2 + 1;
        const left = i * 2 + 2;
        return {right, left: left > TOTAL_PAGES ? null : left};
      }),
    [],
  );
  // @ai — the report of the first content goes only to the item that shows
  // the page the viewer opens on.
  const firstContentOf = (...shownPages: (number | null)[]) =>
    shownPages.includes(initialPage) ? onFirstContent : undefined;

  // DK data is pre-initialized by MushafPreloadService (AppInitializer priority 5)
  // before this tab mounts, so the synchronous check is safe.
  const pageToSurah = digitalKhattDataService.initialized
    ? digitalKhattDataService.getPageToSurah()
    : {};
  const surahStartPages = digitalKhattDataService.initialized
    ? digitalKhattDataService.getSurahStartPages()
    : {};

  useRecitationFollowAlong(currentPage);

  // @ai-start
  /** The surah known to be on the current page; none before the map loads. */
  const knownSurahId: number | undefined =
    askedSurah && askedSurah.page === currentPage
      ? askedSurah.surahId
      : pageToSurah[currentPage];
  const currentSurahId = knownSurahId || 1;

  // Last-read is the page on screen together with the surah the header
  // names for it, so "Continue reading" names the same surah. It used to
  // save the page alone, and Home guessed the surah from it: the surah
  // before, for every surah that starts on a shared page (open Ya-Sin, go
  // back: "Continue reading: Fatir"). Saved on mount too, so a reader
  // opened on a surah and closed without a page turn still counts.
  useEffect(() => {
    if (knownSurahId) mushafSessionStore.setLastRead(currentPage, knownSurahId);
    else mushafSessionStore.setLastReadPage(currentPage);
  }, [currentPage, knownSurahId]);
  // @ai-end

  // @ai — load verse annotations for every surah on the current page.
  // Nothing in the horizontal paged pipeline loaded the store before, so
  // bookmark tints never painted and the long-press sheet showed stale
  // bookmark state on cold entry (tapping it then threw on the UNIQUE
  // verse_key, before the insert became INSERT OR IGNORE).
  // Multi-surah aware because Juz-'Amma pages hold several surahs; the
  // continuous views' own per-surah loads become subset no-ops against this.
  const loadAnnotationsForSurahs = useVerseAnnotationsStore(
    s => s.loadAnnotationsForSurahs,
  );
  useEffect(() => {
    const verseKeys =
      mushafVerseMapService.getOrderedVerseKeysForPage(currentPage);
    let surahs = [
      ...new Set(verseKeys.map(vk => Number(vk.split(':')[0]))),
    ].filter(n => Number.isFinite(n) && n > 0);
    if (surahs.length === 0 && digitalKhattDataService.initialized) {
      const fallback = digitalKhattDataService.getPageToSurah()[currentPage];
      if (fallback) surahs = [fallback];
    }
    if (surahs.length > 0) void loadAnnotationsForSurahs(surahs);
  }, [currentPage, loadAnnotationsForSurahs]);

  // --- Analytics: mushaf page tracking ---
  const pageReadTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const pageVisibleSinceRef = useRef<number>(Date.now());
  const sessionStartRef = useRef<number>(Date.now());
  const pagesOpenedRef = useRef<number>(1);
  const pagesReadRef = useRef<number>(0);

  const trackPageChange = useCallback(
    (page: number) => {
      const surahId = pageToSurah[page] || 1;
      const juzNumber = getJuzForPage(page);

      // Fire page_opened
      analyticsService.trackMushafPageOpened({
        page_number: page,
        surah_id: surahId,
        juz_number: juzNumber,
      });
      pagesOpenedRef.current += 1;

      // Clear existing page_read timer
      if (pageReadTimerRef.current) {
        clearTimeout(pageReadTimerRef.current);
      }

      // Start new 15s timer for page_read
      pageVisibleSinceRef.current = Date.now();
      pageReadTimerRef.current = setTimeout(() => {
        const durationMs = Date.now() - pageVisibleSinceRef.current;
        analyticsService.trackMushafPageRead({
          page_number: page,
          duration_ms: durationMs,
          surah_id: surahId,
        });
        pagesReadRef.current += 1;
      }, 15_000);
    },
    [pageToSurah],
  );

  // Track initial page + start page_read timer on mount
  useEffect(() => {
    trackPageChange(initialPage);
    return () => {
      // Session ended on unmount
      if (pageReadTimerRef.current) {
        clearTimeout(pageReadTimerRef.current);
      }
      analyticsService.trackMushafSessionEnded({
        pages_opened: pagesOpenedRef.current,
        pages_read: pagesReadRef.current,
        total_duration_ms: Date.now() - sessionStartRef.current,
      });
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  const handleSharePage = useCallback(() => {
    if (isNativeSwiftUISheetsEnabled()) {
      shareNativeMushafPage(currentPage);
      return;
    }
    const url = mushafShareUrl(currentPage, isDarkMode ? 'dark' : 'light');
    shareUrl(
      url,
      t('mushaf.shareMessage', {
        page: currentPage,
        appName: branding.appName,
      }),
    );
  }, [currentPage, isDarkMode, t]);

  // @ai-start
  const openReadingSettingsSheet = useCallback(() => {
    if (isNativeSwiftUISheetsEnabled()) {
      showNativeReadingOptions('mushaf');
      return;
    }
    showSheet('mushaf-layout', {payload: {context: 'mushaf'}});
  }, []);
  // @ai-end

  // iOS 26: configure Stack navigator header based on current mode
  useEffect(() => {
    if (!USE_GLASS) return;

    if (isImmersive || (isSearchMode && !isNativeSwiftUISheetsEnabled())) {
      // Hide native header — RN search overlay renders its own UI
      navigation.setOptions({
        headerShown: false,
        headerSearchBarOptions: undefined,
      });
      return;
    }

    // Normal mode: Glass/blur title + options button
    const TitleWrapper = USE_GLASS ? GlassView : FrostedView;
    const titleWrapperProps = USE_GLASS
      ? {
          glassEffectStyle: 'regular' as const,
          colorScheme: glassColorScheme,
          tintColor: glassTint,
        }
      : {};
    const headerRightButtons = // @ai
      (
        <View
          style={{
            flexDirection: 'row',
            alignItems: 'center',
          }}>
          <Pressable
            onPress={handleSharePage}
            style={headerSlotStyle} // @ai
            hitSlop={8}
            accessibilityRole="button" // @ai
            accessibilityLabel={t('mushaf.sharePage')} // @ai
          >
            <ShareIcon size={moderateScale(20)} color={theme.colors.text} />
          </Pressable>
          {/* @ai-start */}
          {/* iPad: a popover anchored to the button. Elsewhere: the sheet. */}
          <ReadingSettingsPopover
            context="mushaf"
            onFallbackPress={openReadingSettingsSheet}>
            {onPress => (
              <Pressable
                onPress={onPress}
                hitSlop={8}
                style={headerSlotStyle} // @ai
                accessibilityRole="button"
                accessibilityLabel={t('mushaf.settings')}>
                <ReaderOptionsIcon
                  size={moderateScale(20)}
                  color={theme.colors.text}
                />
              </Pressable>
            )}
          </ReadingSettingsPopover>
          {/* @ai-end */}
        </View>
      );
    navigation.setOptions({
      headerShown: true,
      headerBackVisible: true,
      // @ai: may open first (restored, or from a link)
      ...tintedRootBackOptions(HEADER_SIDE_WIDTH),
      headerSearchBarOptions: undefined,
      headerTitle: () => (
        // @ai: the native title box and React's layout of it disagree on
        // its width, so the pill lands off center (more for longer names).
        // It measures where it lands and shifts onto the screen's midline;
        // its width is capped at the space between the side items, so a
        // long name truncates.
        <View
          ref={titlePillRef}
          onLayout={USE_GLASS ? centerTitlePill : undefined}
          style={
            USE_GLASS
              ? {
                  transform: [{translateX: titleShift}],
                  opacity: titleReady ? 1 : 0,
                }
              : undefined
          }>
          <TitleWrapper
            {...titleWrapperProps}
            style={{
              borderRadius: moderateScale(14),
              paddingHorizontal: moderateScale(14),
              paddingVertical: moderateScale(6),
              overflow: 'hidden' as const,
              maxWidth: USE_GLASS ? headerTitleWidth : undefined, // @ai
            }}>
            <Pressable
              onPress={() => setIsSearchMode(true)}
              accessibilityRole="button"
              accessibilityLabel={t('mushaf.searchSurahs')}
              style={{alignItems: 'center'}}>
              <View
                style={{
                  flexDirection: 'row',
                  alignItems: 'center',
                  gap: moderateScale(4),
                }}>
                <Text
                  style={{
                    fontSize: moderateScale(16),
                    fontFamily: 'Manrope-SemiBold',
                    color: theme.colors.text,
                    flexShrink: 1, // @ai: truncate a long name
                  }}
                  numberOfLines={1}>
                  {getSurahDisplayName(SURAHS[currentSurahId - 1])}
                </Text>
                <Ionicons
                  name="chevron-down"
                  size={moderateScale(14)}
                  color={theme.colors.textSecondary}
                />
              </View>
              <Text
                style={{
                  fontSize: moderateScale(12),
                  fontFamily: 'Manrope-Regular',
                  color: theme.colors.textSecondary,
                }}
                numberOfLines={1}>
                {t('mushaf.headerMeta', {
                  page: currentPage,
                  juz: getJuzForPage(currentPage),
                  rewayah: getRewayahShortLabel(rewayah),
                })}
              </Text>
            </Pressable>
          </TitleWrapper>
        </View>
      ),
      headerLeft: undefined,
      // @ai: back and actions in our tinted glass on glass devices
      ...tintedHeaderRight(() => headerRightButtons),
    });
  }, [
    openReadingSettingsSheet,
    isImmersive,
    isSearchMode,
    currentPage,
    currentSurahId,
    rewayah,
    handleSharePage,
    theme,
    isDarkMode,
    navigation,
    t,
    glassTint, // @ai
    headerTitleWidth, // @ai
    titleShift, // @ai
    titleReady, // @ai
    centerTitlePill, // @ai
  ]);

  // @ai-start
  // The page a jump in the paged pager asked for, until the spread holding
  // it comes into view. Without it a jump to an even page took the facing
  // odd page as current (see spreadPageToShow).
  const jumpTargetRef = useRef<number | null>(null);
  // @ai-end

  // The page now shown in the paged pager becomes the current page. @ai
  const showPage = useCallback(
    (page: number) => {
      setCurrentPage(page);
      useMushafPlayerStore.setState({currentPage: page});
      trackPageChange(page);
      const surahId = digitalKhattDataService.initialized
        ? digitalKhattDataService.getPageToSurah()[page]
        : undefined;
      if (surahId) {
        useMushafSettingsStore.getState().updateActiveChain(surahId, page);
      }
    },
    [trackPageChange],
  );

  // @ai-start
  const onViewableItemsChanged = useCallback(
    ({viewableItems}: {viewableItems: ListViewToken[]}) => {
      if (viewableItems.length === 0) return;
      const first = viewableItems[0].item;
      if (first == null) return;
      // Page number depends on data shape: `number` for single-page data,
      // `Spread` object for facing-pages data.
      if (typeof first === 'number') {
        jumpTargetRef.current = null;
        showPage(first);
        return;
      }
      const spread = first as Spread;
      const jumpTarget = jumpTargetRef.current;
      if (jumpTarget === spread.right || jumpTarget === spread.left) {
        jumpTargetRef.current = null;
      }
      showPage(spreadPageToShow(spread, currentPageRef.current, jumpTarget));
    },
    [showPage],
  );
  // @ai-end

  // @ai-start
  // Starts a new Recent reads chain at `page`, leaving the place being read
  // as its own chip. A no-op when the active chain is already on that page.
  const startChainAt = useCallback((page: number) => {
    const surahId = digitalKhattDataService.initialized
      ? digitalKhattDataService.getPageToSurah()[page]
      : undefined;
    if (surahId) {
      useMushafSettingsStore.getState().startNewChain(surahId, page);
    }
  }, []);
  // Opening the reader somewhere other than where reading stopped (a surah
  // from the Surahs tab, a bookmark, a link) is a jump like one made inside
  // the reader. It used to start no chain, so the first page shown simply
  // overwrote the active one: read Al-Baqarah to page 30, open Ya-Sin, and
  // page 30 was gone from Recent reads. A layout effect, so it runs before
  // the list can report its first page (which moves the active chain).
  useLayoutEffect(() => {
    startChainAt(initialPage);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);
  // @ai-end

  const viewabilityConfig = useMemo(
    () => ({
      itemVisiblePercentThreshold: 50,
    }),
    [],
  );

  // Convert a logical page number to the current FlatList's item index
  // (spread index when facing-pages is active, page index otherwise).
  // The List view pages singly even where the Mushaf shows spreads. @ai
  const showsSpreads = metrics.facingPages && viewMode === 'mushaf'; // @ai
  const useNativeRustPager =
    viewMode === 'mushaf' &&
    !isQCF &&
    !metrics.scrollContainerHeight &&
    isRustMushafEnabled() &&
    isBayaanNativePagerAvailable();
  const useNativeReadingList =
    viewMode === 'list' &&
    isNativeSwiftUISheetsEnabled() &&
    isBayaanNativeReadingListAvailable();

  const handleNativePagerPageChanged = useCallback(
    (page: number) => {
      jumpTargetRef.current = null;
      showPage(page);
    },
    [showPage],
  );

  const pageToFlatListIndex = useCallback(
    (page: number) => (showsSpreads ? pageToSpreadIndex(page) : page - 1), // @ai
    [showsSpreads], // @ai
  );

  // @ai-start
  // A jump in the paged pager. With spreads, the spread that comes into view
  // must stand for the page asked for, not its facing page. A jump to the
  // other page of the spread already shown moves nothing and the list
  // reports nothing, so that page is made current here.
  const jumpPagerTo = useCallback(
    (page: number) => {
      if (useNativeRustPager) {
        jumpTargetRef.current = null;
        rustPagerRef.current?.scrollToPage(page, false);
        return;
      }
      const onShownSpread =
        showsSpreads && sameSpread(page, currentPageRef.current);
      if (onShownSpread && page !== currentPageRef.current) showPage(page);
      // Kept until its spread reports. The spread shown reports nothing more,
      // unless an earlier jump that has not reported yet sent the list away.
      jumpTargetRef.current =
        showsSpreads && (!onShownSpread || jumpTargetRef.current !== null)
          ? page
          : null;
      // Also scrolled to the spread shown, where it does nothing: a quick
      // second jump back there, or a jump during a swipe, must bring the list
      // back, or the reader ends where the first jump or the swipe went.
      flatListRef.current?.scrollToIndex({
        index: pageToFlatListIndex(page),
        animated: false,
      });
    },
    [useNativeRustPager, showsSpreads, showPage, pageToFlatListIndex],
  );
  // @ai-end

  const navigateToPage = useCallback(
    (targetPage: number) => {
      // A page past either end (reciting the last word of page 604 asked for
      // 605) made `scrollToIndex` throw and took the whole app to its error
      // screen. There is nowhere to go, so stay put.
      if (!isMushafPage(targetPage)) return; // @ai
      setIsSearchMode(false);
      // Preload QCF page font immediately, overlapping with the scroll/animation
      // @ai-start
      // (Mushaf 1440 draws its glyphs for Hafs only.)
      if (
        mushafRenderer === 'qcf_v2' &&
        digitalKhattDataService.initialized &&
        digitalKhattDataService.rewayah === 'hafs'
      ) {
        const variant = getQCFFontVariant(
          useMushafSettingsStore.getState().showTajweed,
          Color(readingColors.text).isLight(),
        );
        qcfFontLoader.ensure(targetPage, variant).catch(() => undefined);
      }
      // @ai-end
      // Explicit navigation = start a new chain (preserves old position)
      const surahId = digitalKhattDataService.initialized
        ? digitalKhattDataService.getPageToSurah()[targetPage]
        : undefined;
      if (surahId) {
        useMushafSettingsStore.getState().startNewChain(surahId, targetPage);
      }
      if (useNativeRustPager) {
        jumpPagerTo(targetPage);
      } else if (useNativeReadingList || isVertical) {
        continuousListRef.current?.scrollToPage(targetPage);
      } else {
        jumpPagerTo(targetPage); // @ai
      }
    },
    [
      useNativeRustPager,
      useNativeReadingList,
      isVertical,
      mushafRenderer,
      jumpPagerTo,
      readingColors.text,
    ], // @ai
  );

  const navigateToPageAnimated = useCallback(
    (targetPage: number) => {
      if (!isMushafPage(targetPage)) return; // @ai
      if (useNativeRustPager) {
        rustPagerRef.current?.scrollToPage(targetPage, true);
      } else if (useNativeReadingList || isVertical) {
        continuousListRef.current?.scrollToPage(targetPage, true);
      } else {
        flatListRef.current?.scrollToIndex({
          index: pageToFlatListIndex(targetPage),
          animated: true,
        });
      }
    },
    [
      isVertical,
      useNativeRustPager,
      useNativeReadingList,
      pageToFlatListIndex,
    ],
  );

  // In vertical mode, scroll to the exact verse during playback
  const navigateToVerseAnimated = useCallback(
    (verseKey: string) => {
      if (useNativeRustPager) {
        rustPagerRef.current?.scrollToVerse?.(verseKey, true);
      } else {
        continuousListRef.current?.scrollToVerse(verseKey, true);
      }
    },
    [useNativeRustPager],
  );

  // Auto-page-turn during mushaf playback
  useMushafAutoPageTurn(
    currentPage,
    navigateToPageAnimated,
    isVertical ? navigateToVerseAnimated : undefined,
  );

  const navigateToSurah = useCallback(
    (surahId: number) => {
      setIsSearchMode(false);
      const targetPage = surahStartPages[surahId];
      if (targetPage) setAskedSurah({surahId, page: targetPage}); // @ai
      if (useNativeRustPager) {
        if (targetPage) navigateToPage(targetPage);
      } else if (useNativeReadingList || isVertical) {
        // A jump, as in page mode (navigateToPage): the place being read
        // keeps its own Recent reads chip. @ai
        if (targetPage) startChainAt(targetPage); // @ai
        continuousListRef.current?.scrollToSurah(surahId);
      } else if (targetPage) {
        navigateToPage(targetPage);
      }
    },
    [
      useNativeRustPager,
      useNativeReadingList,
      isVertical,
      surahStartPages,
      navigateToPage,
      startChainAt,
    ], // @ai
  );

  // @ai-start
  // Ends the flash of the verse just selected by a jump. One timer: a newer
  // jump replaces the older one's instead of adding to it (they stacked, and
  // each cleared whatever was selected when it fired).
  const flashTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const flashSelection = useCallback(() => {
    if (flashTimerRef.current !== null) clearTimeout(flashTimerRef.current);
    flashTimerRef.current = setTimeout(
      flashedSelectionClearer(),
      SELECTION_FLASH_MS,
    );
  }, []);
  useEffect(
    () => () => {
      if (flashTimerRef.current !== null) clearTimeout(flashTimerRef.current);
    },
    [],
  );
  // @ai-end

  // @ai-start
  // A selection of rewayah verse units is numbered in that rewayah: drop it
  // when the shown text switches to another rewayah (verse-units contract
  // 4.7), so no page (QCF included, which reads the keys as Hafs) paints it
  // there. A Hafs-keyed selection (route flash, QCF) means the same verses
  // in every rewayah and is left alone, as before. The new text's verse
  // units are requested at once and built by the units service after the
  // switch's interactions, in chunks: never on a page render or long-press.
  useEffect(() => {
    const unsubscribe = followShownRewayah();
    return () => {
      unsubscribe();
    };
  }, []);
  // @ai-end

  const navigateToVerse = useCallback(
    // @ai-start
    // `verseKey` is in the numbering of `rewayah`. Hafs by default: today's
    // callers (search, bookmark chips) pass Hafs keys, and the page paints
    // the shown rewayah's units holding that Hafs verse. A key in the shown
    // rewayah's own numbering selects exactly that verse unit (and scrolls
    // to its anchor's Hafs verse); a key of any other numbering selects
    // nothing rather than the wrong verse.
    (verseKey: string, page: number, rewayah: RewayahId = 'hafs') => {
      const target = verseNavigationTarget(verseKey, rewayah);
      if (useNativeRustPager) {
        navigateToPage(page);
      } else if (useNativeReadingList || isVertical) {
        setIsSearchMode(false);
        startChainAt(page); // a jump: see navigateToSurah
        // The vertical views scroll to the verse's first slot: a unit's
        // storage anchor ('S:A:W' for each part of a split Hafs verse, which
        // the list view finds as its own row), else the Hafs verse. @ai
        const scrollKey = target.unit?.anchor ?? target.scrollHafsKey;
        // A key that names no verse has no row to scroll to: the list view
        // went to the top of the Quran, the Mushaf view nowhere. A link can
        // bring one ('002:255', or an ayah past the end of its surah) with
        // a right page, so go to that page instead.
        if (
          scrollKey &&
          target.scrollHafsKey &&
          digitalKhattDataService.getPageForVerse(target.scrollHafsKey)
        ) {
          continuousListRef.current?.scrollToVerse(scrollKey);
        } else {
          continuousListRef.current?.scrollToPage(page);
        }
      } else {
        navigateToPage(page);
      }
      const selection = useMushafVerseSelectionStore.getState();
      if (target.hafsKey) selection.selectVerse(target.hafsKey, page);
      else if (target.unit) {
        selection.selectUnits(target.rewayah, [target.unit], page);
      }
      // A key that names no verse here selected nothing: there is no flash
      // to end, and what the reader had selected stays theirs.
      if (target.hafsKey || target.unit) flashSelection();
      // @ai-end
    },
    [isVertical, navigateToPage, flashSelection, startChainAt], // @ai
  );

  // @ai-start
  // Navigation requests from outside the viewer (a result tapped in the
  // verse sheet's Similar Verses, a link to the open reader). The sheet asks
  // only while a reader is open (isReaderOpen), which this reports.
  useEffect(() => useMushafNavigationStore.getState().readerOpened(), []);
  const navRequestId = useMushafNavigationStore(s => s.requestId);
  // A request made before this reader opened is not for it. One used to be
  // left behind when a result was tapped from the audio player, and was
  // then replayed here: a jump to a stale page, with a bogus Recent reads
  // chip. The effect also re-runs with nothing new whenever the navigate
  // functions change (theme, font, rotation); the same id is skipped.
  const handledNavRequestIdRef = useRef(navRequestId);
  useEffect(() => {
    if (navRequestId === handledNavRequestIdRef.current) return;
    handledNavRequestIdRef.current = navRequestId;
    const {targetPage, targetVerseKey, clear} =
      useMushafNavigationStore.getState();
    const {targetSurahId} = useMushafNavigationStore.getState(); // @ai
    if (!targetPage) return;
    clear();
    // To the verse itself: the vertical views scroll to its row instead of
    // the top of its page, and it is selected and flashed as any jump is.
    if (targetVerseKey) navigateToVerse(targetVerseKey, targetPage);
    else navigateToPage(targetPage);
    // A surah link names its surah, as at mount. @ai
    if (targetSurahId)
      setAskedSurah({surahId: targetSurahId, page: targetPage}); // @ai
  }, [navRequestId, navigateToPage, navigateToVerse]);
  // @ai-end

  const resumeChain = useCallback(
    (index: number, page: number) => {
      if (!isMushafPage(page)) return; // @ai
      setIsSearchMode(false);
      useMushafSettingsStore.getState().resumeChain(index);
      if (isVertical) {
        continuousListRef.current?.scrollToPage(page);
      } else {
        jumpPagerTo(page); // @ai
      }
    },
    [isVertical, jumpPagerTo], // @ai
  );

  const openSearchMode = useCallback(() => setIsSearchMode(true, false), []);
  const openSearchWithFocus = useCallback(
    () => setIsSearchMode(true, true),
    [],
  );

  // Present Pure Native SwiftUI Mushaf Search on iOS when `isSearchMode` opens
  const useNativeSwiftUISearch = isNativeSwiftUISheetsEnabled();
  useEffect(() => {
    if (!useNativeSwiftUISearch || !isSearchMode) return;
    void showNativeMushafSearch({
      autoFocus: autoFocusSearch,
      surahStartPages,
      callbacks: {
        onNavigateToPage: navigateToPage,
        onResumeChain: resumeChain,
        onNavigateToSurah: navigateToSurah,
        onNavigateToVerse: navigateToVerse,
        onClose: () => setIsSearchMode(false),
      },
    });
  }, [
    useNativeSwiftUISearch,
    isSearchMode,
    autoFocusSearch,
    surahStartPages,
    navigateToPage,
    resumeChain,
    navigateToSurah,
    navigateToVerse,
    setIsSearchMode,
  ]);

  // Vertical mode callbacks — update the same state as horizontal FlatList
  const handleContinuousPageChange = useCallback(
    (page: number) => {
      // Last-read is saved by the effect on `currentPage`, with its surah. @ai
      if (page !== currentPage) {
        setCurrentPage(page);
        useMushafPlayerStore.setState({currentPage: page});
        trackPageChange(page);
        const surahId = pageToSurah[page];
        if (surahId) {
          useMushafSettingsStore.getState().updateActiveChain(surahId, page);
        }
      }
    },
    [currentPage, pageToSurah, trackPageChange],
  );

  // Mushaf player state
  const mushafPlaybackState = useMushafPlayerStore(s => s.playbackState);
  const isPlayerActive = mushafPlaybackState !== 'idle';

  // Update mushaf player store with current page for auto-page-turn
  // @ai-start
  // Also while nothing plays, and again whenever playback starts or stops:
  // the iOS 26 toolbar opens Play, the play options and Recite for the page
  // it reads from the store. Mirrored only during playback, they opened for
  // page 1 after Stop, and in the scrolling layouts before the first page
  // turn.
  useEffect(() => {
    useMushafPlayerStore.setState({currentPage: currentPage});
  }, [currentPage, isPlayerActive]);
  // @ai-end

  // Android back handler — exit search mode instead of popping screen
  useEffect(() => {
    if (!isSearchMode) return;
    const sub = BackHandler.addEventListener('hardwareBackPress', () => {
      setIsSearchMode(false);
      return true;
    });
    return () => sub.remove();
  }, [isSearchMode]);

  // @ai-start
  // Esc on an iPad keyboard (reading standards §6): the topmost overlay,
  // then search, then immersive mode.
  const handleEscapeKey = useCallback(() => {
    if (closeTopSheet()) return;
    if (isSearchMode) setIsSearchMode(false);
    else if (isImmersive) toggleImmersive();
  }, [isSearchMode, isImmersive, setIsSearchMode, toggleImmersive]);
  // @ai-end

  return (
    <View
      onLayout={onContainerLayout}
      style={[
        styles.container,
        {
          backgroundColor: isVertical
            ? readingColors.background
            : isBookLayout
              ? edgeBg
              : readingColors.card,
        },
      ]}>
      {/* @ai-start */}
      {keyCommandsSupported() && (
        <ReaderKeyCommands
          currentPage={currentPage}
          pageStep={!isVertical && showsSpreads ? 2 : 1}
          canTurnPage={!isSearchMode}
          turnTo={navigateToPageAnimated}
          openSearch={openSearchWithFocus}
          onEscape={handleEscapeKey}
        />
      )}
      {/* @ai-end */}
      {/* Content area: horizontal FlatList or vertical continuous view */}
      {/* @ai: slides the new layout in and cross-fades a theme change */}
      <ReaderLayoutTransition
        layout={readingLayoutOf(viewMode, scrollDirection, pageLayout)}
        background={readingColors.background}>
        {useNativeReadingList ? (
          <NativeReadingList
            key={readerListKey(
              isVertical ? 'native-list-v' : 'native-list-h',
              metrics.screenWidth,
            )}
            ref={continuousListRef}
            initialPage={currentPage}
            scrollDirection={isVertical ? 'vertical' : 'horizontal'}
            isBookLayout={isBookLayout}
            textColor={readingColors.text}
            labelColor={readingColors.textSecondary}
            borderColor={edgeBorderColor}
            cardColor={pageBg}
            bgColor={edgeBg}
            onCurrentPageChange={handleContinuousPageChange}
            onTap={toggleImmersive}
            onFirstContent={onFirstContent}
          />
        ) : useNativeRustPager ? (
          <RustMushafPager
            key={readerListKey(
              isVertical
                ? 'rust-pager-v'
                : metrics.facingPages
                  ? 'rust-pager-spread'
                  : 'rust-pager',
              metrics.screenWidth,
            )}
            ref={rustPagerRef}
            initialPage={currentPage}
            currentPage={currentPage}
            textColor={readingColors.text}
            labelColor={readingColors.textSecondary}
            borderColor={edgeBorderColor}
            cardColor={pageBg}
            bgColor={isVertical ? readingColors.background : edgeBg}
            isBookLayout={isVertical ? false : isBookLayout}
            metrics={isVertical ? scrollMetrics : metrics}
            scrollDirection={isVertical ? 'vertical' : 'horizontal'}
            facingPages={!isVertical && metrics.facingPages}
            facingGap={metrics.facingGap}
            contentTopInset={insets.top + verticalScale(60)}
            contentBottomInset={insets.bottom + verticalScale(100)}
            onPageChanged={
              isVertical
                ? handleContinuousPageChange
                : handleNativePagerPageChanged
            }
            onTap={toggleImmersive}
            onFirstContent={onFirstContent}
          />
        ) : isVertical && viewMode === 'mushaf' ? (
          <ContinuousMushafView
            key={readerListKey('mushaf-scroll', metrics.screenWidth)} // @ai
            ref={continuousListRef}
            textColor={readingColors.text}
            dividerColor={readingColors.textSecondary}
            onTap={toggleImmersive}
            initialPage={currentPage}
            onCurrentPageChange={handleContinuousPageChange}
            metrics={scrollMetrics} // @ai
            scrollsToTop={scrollsToTop} // @ai
            onFirstContent={onFirstContent} // @ai
          />
        ) : isVertical && viewMode === 'list' ? (
          <ContinuousListView
            key={readerListKey('list-scroll', metrics.screenWidth)} // @ai
            ref={continuousListRef}
            textColor={readingColors.text}
            labelColor={readingColors.textSecondary}
            borderColor={edgeBorderColor}
            onTap={toggleImmersive}
            initialPage={currentPage}
            onCurrentPageChange={handleContinuousPageChange}
            width={readingPageSize.width} // @ai
            scrollsToTop={scrollsToTop} // @ai
            onFirstContent={onFirstContent} // @ai
          />
        ) : metrics.facingPages && viewMode === 'mushaf' ? (
          <FlatList
            key={readerListKey('spreads', metrics.screenWidth)} // @ai
            ref={flatListRef}
            data={spreads}
            renderItem={({item}) => (
              <DKSpreadView
                pageNumber={item.right}
                leftPageNumber={item.left}
                textColor={readingColors.text}
                labelColor={readingColors.textSecondary}
                borderColor={edgeBorderColor}
                cardColor={pageBg}
                bgColor={edgeBg}
                edgeBg={edgeBg}
                isBookLayout={isBookLayout}
                metrics={metrics}
                onTap={toggleImmersive}
                onFirstContent={firstContentOf(item.right, item.left)} // @ai
              />
            )}
            keyExtractor={item => `spread-${item.right}`}
            horizontal
            pagingEnabled
            showsHorizontalScrollIndicator={false}
            initialScrollIndex={Math.min(
              pageToSpreadIndex(currentPage),
              SPREAD_COUNT - 1,
            )}
            getItemLayout={(_, index) => ({
              length: metrics.screenWidth,
              offset: metrics.screenWidth * index,
              index,
            })}
            inverted={!isRTL}
            style={appLayoutDirection}
            onViewableItemsChanged={onViewableItemsChanged}
            viewabilityConfig={viewabilityConfig}
            windowSize={7}
            maxToRenderPerBatch={3}
            initialNumToRender={1}
            decelerationRate="fast"
          />
        ) : (
          <FlatList
            key={readerListKey('pages', metrics.screenWidth)} // @ai
            ref={flatListRef}
            data={pages}
            renderItem={({item}) => {
              if (viewMode === 'list') {
                return (
                  <ReadingPageView
                    pageNumber={item}
                    textColor={readingColors.text}
                    surahLabel={getSurahNamesForPage(item)}
                    juzLabel={getJuzLabelForPage(item)}
                    pageLabel={localizeDigits(item)}
                    labelColor={readingColors.textSecondary}
                    borderColor={edgeBorderColor}
                    cardColor={pageBg}
                    bgColor={edgeBg}
                    isBookLayout={isBookLayout}
                    onTap={toggleImmersive}
                    pageSize={readingPageSize} // @ai
                    onFirstContent={firstContentOf(item)} // @ai
                  />
                );
              }
              return (
                <DKSpreadView
                  pageNumber={item}
                  textColor={readingColors.text}
                  labelColor={readingColors.textSecondary}
                  borderColor={edgeBorderColor}
                  cardColor={pageBg}
                  bgColor={edgeBg}
                  edgeBg={edgeBg}
                  isBookLayout={isBookLayout}
                  metrics={metrics}
                  onTap={toggleImmersive}
                  onFirstContent={firstContentOf(item)} // @ai
                />
              );
            }}
            keyExtractor={item => item.toString()}
            horizontal
            pagingEnabled
            showsHorizontalScrollIndicator={false}
            initialScrollIndex={Math.min(currentPage - 1, TOTAL_PAGES - 1)}
            getItemLayout={(_, index) => ({
              length: metrics.screenWidth,
              offset: metrics.screenWidth * index,
              index,
            })}
            inverted={!isRTL}
            style={appLayoutDirection}
            onViewableItemsChanged={onViewableItemsChanged}
            viewabilityConfig={viewabilityConfig}
            windowSize={7}
            maxToRenderPerBatch={3}
            initialNumToRender={1}
            decelerationRate="fast"
          />
        )}
      </ReaderLayoutTransition>

      {/* ================================================================ */}
      {/* Normal mode header — fades out when immersive                    */}
      {/* ================================================================ */}
      <StatusBar hidden={isImmersive && !isSearchMode} animated />

      {!isSearchMode && (
        <>
          {/* Non-glass: custom header (iOS 26 uses Stack navigator header) */}
          {!USE_GLASS && (
            <Animated.View
              style={[
                styles.header,
                overlayAnimatedStyle,
                {
                  paddingTop: insets.top + moderateScale(8),
                  paddingLeft: Math.max(insets.left, moderateScale(12)),
                  paddingRight: Math.max(insets.right, moderateScale(12)),
                  backgroundColor: theme.colors.background,
                  borderBottomWidth: StyleSheet.hairlineWidth,
                  borderBottomColor: theme.colors.border,
                },
              ]}
              pointerEvents={isImmersive ? 'none' : 'auto'}>
              <View style={styles.headerRow}>
                {/* Left: back button */}
                <View style={styles.headerSide}>
                  <BackButton onPress={() => router.back()} />
                </View>

                {/* Center: tappable surah name + page/juz info */}
                <Pressable
                  style={styles.headerCenter}
                  onPress={openSearchMode}
                  accessibilityRole="button"
                  accessibilityLabel={t('mushaf.searchSurahs')}>
                  <View
                    style={[
                      styles.headerBox,
                      {
                        backgroundColor: Color(theme.colors.text)
                          .alpha(0.06)
                          .toString(),
                      },
                    ]}>
                    <View style={styles.headerBoxFirstRow}>
                      <Text
                        style={[
                          styles.headerSurahName,
                          {color: theme.colors.text},
                        ]}
                        numberOfLines={1}>
                        {getSurahDisplayName(SURAHS[currentSurahId - 1])}
                      </Text>
                      <Ionicons
                        name="chevron-down"
                        size={moderateScale(14)}
                        color={theme.colors.textSecondary}
                      />
                    </View>
                    <Text
                      style={[
                        styles.headerMeta,
                        {color: theme.colors.textSecondary},
                      ]}>
                      {t('mushaf.headerMeta', {
                        page: currentPage,
                        juz: getJuzForPage(currentPage),
                        rewayah: getRewayahShortLabel(rewayah),
                      })}
                    </Text>
                  </View>
                </Pressable>

                {/* Right: settings */}
                <View style={[styles.headerSide, {alignItems: 'flex-end'}]}>
                  {/* @ai-start */}
                  <ReadingSettingsPopover
                    context="mushaf"
                    onFallbackPress={openReadingSettingsSheet}>
                    {onPress => (
                      <Pressable
                        style={styles.headerIcon}
                        onPress={onPress}
                        accessibilityRole="button"
                        accessibilityLabel={t('mushaf.settings')}>
                        <ReaderOptionsIcon
                          size={moderateScale(22)}
                          color={theme.colors.text}
                        />
                      </Pressable>
                    )}
                  </ReadingSettingsPopover>
                  {/* @ai-end */}
                </View>
              </View>
              {/* @ai — Hafs is standing in for a rewayah that failed to load */}
              <RewayahFallbackBanner style={styles.headerFallbackBanner} />
            </Animated.View>
          )}

          {/* @ai-start */}
          {/* iOS 26: the same notice, under the transparent Stack header */}
          {USE_GLASS && rewayahFallbackFrom && (
            <Animated.View
              style={[
                styles.glassFallbackBanner,
                overlayAnimatedStyle,
                {
                  top: rawHeaderHeight + moderateScale(8),
                  left: Math.max(insets.left, moderateScale(12)),
                  right: Math.max(insets.right, moderateScale(12)),
                },
              ]}
              pointerEvents={isImmersive ? 'none' : 'box-none'}>
              <RewayahFallbackBanner
                style={[
                  styles.glassFallbackBannerCard,
                  {backgroundColor: theme.colors.background},
                ]}
              />
            </Animated.View>
          )}
          {/* @ai-end */}

          {/* ================================================================ */}
          {/* Normal mode bottom bar — non-glass (iOS 26 uses Stack.Toolbar)  */}
          {/* ================================================================ */}
          {!USE_GLASS && (
            <Animated.View
              style={[
                styles.bottomBar,
                overlayAnimatedStyle,
                {
                  paddingBottom: insets.bottom + 8,
                  paddingLeft: insets.left,
                  paddingRight: insets.right,
                  backgroundColor: theme.colors.background,
                  borderTopWidth: StyleSheet.hairlineWidth,
                  borderTopColor: theme.colors.border,
                },
              ]}
              pointerEvents={isImmersive ? 'none' : 'auto'}>
              <MushafPlayerBar
                currentPage={currentPage}
                onSearch={openSearchWithFocus}
              />
            </Animated.View>
          )}
        </>
      )}

      {/* ================================================================ */}
      {/* Search mode overlay (RN fallback when native SwiftUI Search is off) */}
      {/* ================================================================ */}
      {/* @ai-start */}
      {/* iPad: a centered card over the dimmed page, not a full screen */}
      {!useNativeSwiftUISearch && isSearchMode && isTablet && (
        <View style={styles.searchCardLayer}>
          <TabletDialog
            onClose={() => setIsSearchMode(false)}
            height={SHEET_MAX_HEIGHT}>
            <MushafSearchView
              onNavigateToPage={navigateToPage}
              onResumeChain={resumeChain}
              onNavigateToSurah={navigateToSurah}
              onNavigateToVerse={navigateToVerse}
              onClose={() => setIsSearchMode(false)}
              surahStartPages={surahStartPages}
              pageToSurah={pageToSurah}
              autoFocusSearch={autoFocusSearch}
              inCard={true}
            />
          </TabletDialog>
        </View>
      )}
      {/* @ai-end */}
      {!useNativeSwiftUISearch && isSearchMode && !isTablet /* @ai */ && (
        <MushafSearchView
          onNavigateToPage={navigateToPage}
          onResumeChain={resumeChain}
          onNavigateToSurah={navigateToSurah}
          onNavigateToVerse={navigateToVerse}
          onClose={() => setIsSearchMode(false)}
          surahStartPages={surahStartPages}
          pageToSurah={pageToSurah}
          autoFocusSearch={autoFocusSearch}
        />
      )}
    </View>
  );
}
// @ai-end

const styles = StyleSheet.create({
  container: {
    flex: 1,
  },
  // @ai-start
  searchCardLayer: {
    ...StyleSheet.absoluteFill,
    zIndex: 20,
  },
  // @ai-end
  page: {
    // width and height are provided inline per-page so pages stay in sync
    // with live window dimensions (rotation / iPad split-view aware).
  },

  // Per-page metadata labels
  pageLabel: {
    position: 'absolute',
    fontSize: 12,
    fontFamily: 'Manrope-Regular',
  },

  // Normal mode header
  header: {
    position: 'absolute',
    top: 0,
    left: 0,
    right: 0,
    zIndex: 10,
    paddingHorizontal: moderateScale(12),
    paddingBottom: moderateScale(8),
  },
  headerRow: {
    flexDirection: 'row',
    alignItems: 'center',
  },
  headerSide: {
    width: moderateScale(44),
  },
  headerCenter: {
    flex: 1,
    alignItems: 'center',
    justifyContent: 'center',
  },
  headerBox: {
    alignItems: 'center',
    paddingHorizontal: moderateScale(14),
    paddingVertical: moderateScale(6),
    borderRadius: moderateScale(10),
  },
  headerBoxFirstRow: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: moderateScale(4),
  },
  headerSurahName: {
    fontSize: moderateScale(16),
    fontFamily: 'Manrope-SemiBold',
  },
  headerMeta: {
    fontSize: moderateScale(12),
    fontFamily: 'Manrope-Regular',
  },
  headerIcon: {
    padding: moderateScale(6),
  },

  // Normal mode bottom bar
  bottomBar: {
    position: 'absolute',
    bottom: 0,
    left: 0,
    right: 0,
    zIndex: 10,
  },
  // @ai-start
  headerFallbackBanner: {
    marginTop: moderateScale(8),
    marginBottom: 0,
  },
  glassFallbackBanner: {
    position: 'absolute',
    zIndex: 10,
  },
  glassFallbackBannerCard: {
    marginBottom: 0,
  },
  // @ai-end
});
