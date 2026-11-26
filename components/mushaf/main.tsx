import React, {useState, useMemo, useRef, useCallback, useEffect} from 'react';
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
  Platform, // @ai Sprint 52 AP-19
  useWindowDimensions,
  type LayoutChangeEvent,
} from 'react-native';
import {isRTL} from '@/utils/rtl'; // @ai Sprint 52 AP-19
import {useResponsive} from '@/hooks/useResponsive';
import {FlatList} from 'react-native-gesture-handler';
import Animated, {
  useSharedValue,
  useAnimatedStyle,
  withTiming,
} from 'react-native-reanimated';
import {useRouter, useNavigation} from 'expo-router';
import {useTheme} from '@/hooks/useTheme';
import {useMushafWordTracking} from '@/hooks/useMushafWordTracking'; // @ai Qariah (#847)
import {useReadingThemeColors} from '@/hooks/useReadingThemeColors';
import {Ionicons, Feather} from '@expo/vector-icons';
import {mushafShareUrl, shareUrl} from '@/utils/shareUtils';
import branding from '@/config/branding';
import {SheetManager} from 'react-native-actions-sheet';
import {GlassView} from 'expo-glass-effect';
import {USE_GLASS, useGlassColorScheme} from '@/hooks/useGlassProps';
import {FrostedView} from '@/components/FrostedView';
import {BackButton} from '@/components/BackButton';
import MushafSearchView from './MushafSearchView';
// @ai-start
import {TabletDialog} from '@/components/layout/TabletDialog';
import {SHEET_MAX_HEIGHT} from '@/components/sheets/AdaptiveActionSheet';
// @ai-end
import {moderateScale} from '@/utils/scale';
import Color from 'color';
import {useSafeAreaInsets} from 'react-native-safe-area-context';
import {
  getJuzForPage,
  getPageEdgeLayout,
  getPageLabelOffsets, // @ai
  READER_HEADER_FALLBACK_HEIGHT, // @ai #382
  readerHeaderBodyHeight, // @ai #382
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
import {useMushafVerseSelectionStore} from '@/store/mushafVerseSelectionStore';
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
import {
  midPageSurahStartKey,
  setAskedSurahStart,
} from '@/utils/mushafSurahStart'; // @ai
import {evenHitSlop, headerIconSize} from './mushafHitSlop'; // @ai Qariah
import {useRecitationFollowAlong} from './RecitationMicButton';
import SkiaPage from './skia/SkiaPage';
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
import {firstOpenInSession} from '@/services/analytics/qariahEventGates'; // @ai Qariah (TECH_DEBT #391)
import {
  qcfFontLoader,
  getQCFFontVariant,
} from '@/services/mushaf/QCFFontLoader'; // @ai
import {mushafPreloadService} from '@/services/mushaf/MushafPreloadService';
// @ai-start
import {pagerDirectionProps} from './pagerDirection'; // @ai Qariah (TECH_DEBT #315)
import {useFirstContent} from '@/hooks/useFirstContent';
import {sideInsetsFor, screenTreeIsRTL} from './readerSideInsets'; // @ai Qariah (TECH_DEBT #386)
import {useTranslation} from 'react-i18next';
import i18n from '@/i18n';
import {getSurahDisplayName, localizeDigits} from '@/i18n/format';
// @ai-end
import {useHeaderHeight} from 'expo-router/react-navigation'; // @ai
import {RewayahFallbackBanner} from '@/components/MushafSettingsContent'; // @ai
import {
  MushafRotationStage,
  mushafPageTestID,
  useMushafRotationStage,
} from './MushafRotationStage'; // @ai
import {readerListKey, readingListKey} from './readerListKey'; // @ai
import {useReaderListStart} from './readerListStart'; // @ai Sprint 52 Task 8
// @ai-start Sprint 52 Task 8: the ayah panel
import {AyahPanelHost} from './ayah-panel/AyahPanelHost';
import {
  AYAH_PANEL_WIDTH,
  closeAyahPanel,
  isAyahPanelOpen,
  registerAyahPanelHost,
  useAyahPanelStore,
} from './ayah-panel/ayahPanelStore';
import {
  readerAccessibility,
  useAyahPanelPresentation,
} from './ayah-panel/useAyahPanelPresentation';
// @ai-end
import {pageFrameKey, usePageDrawReport} from './pageDrawReport'; // @ai
// @ai-start
import {ReaderKeyCommands} from '@/components/keyboard/ReaderKeyCommands';
import {keyCommandsSupported} from '@/services/keyboard/keyCommands';
import {closeTopSheet} from '@/services/keyboard/keyActions';
import {ReadingSettingsPopover} from '@/components/popovers/ToolPopovers'; // @ai
// @ai-end

const TOTAL_PAGES = 604;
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
// @ai Qariah (TECH_DEBT #315): the pagers follow the native layout direction, not the app language.
const PAGER_DIRECTION = pagerDirectionProps();

function pageToSpreadIndex(page: number): number {
  return Math.floor((page - 1) / 2);
}

function spreadPrimaryPage(spread: Spread): number {
  return spread.right;
}

// @ai-start
/** The page a visible spread stands for: the current page if the spread
 *  holds it, otherwise the spread's first page. */
function spreadPageToKeep(spread: Spread, current: number): number {
  if (current === spread.right || current === spread.left) return current;
  return spreadPrimaryPage(spread);
}
// @ai-end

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
// @ai — memoized below as DKPageView (#272)
const DKPageViewBase: React.FC<{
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
  // @ai-start
  // The page reports its paint to the rotation stage (iOS rotation cover).
  const rotationStage = useMushafRotationStage();
  const handleReady = useCallback(() => {
    setPageReady(true);
    rotationStage.notePagePainted(pageNumber);
  }, [rotationStage, pageNumber]);
  const insets = useSafeAreaInsets();
  // Each later draw of the page drops the stage's portrait snapshot (#272).
  const handleDraw = usePageDrawReport(
    pageNumber,
    pageReady,
    pageFrameKey(metrics, insets),
  );
  // @ai-end
  // @ai — Mushaf 1440's glyphs (Hafs); another rewayah draws with the
  // Madani font on the same page.
  const isQCF = useDrawsQCF();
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
      testID={mushafPageTestID(pageNumber)} // @ai — the rotation stage finds it
      style={{
        width: metrics.pageWidth,
        // Page geometry and the Quran canvas use physical book coordinates.
        direction: 'ltr',
        height: metrics.screenHeight,
        backgroundColor: isBookLayout ? bgColor : cardColor,
        // QCF fonts load async — keep page visible so the background color
        // shows immediately after navigation instead of a blank white screen
        opacity: isQCF ? 1 : pageReady ? 1 : 0,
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
          onReady={handleReady} // @ai
          onDraw={handleDraw} // @ai
          onTap={onTap}
          onFirstContent={onFirstContent}
        />
      ) : (
        <SkiaPage
          pageNumber={pageNumber}
          textColor={textColor}
          dividerColor={labelColor}
          contentMarginLeft={effectiveMarginLeft}
          onReady={handleReady} // @ai
          onDraw={handleDraw} // @ai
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
// @ai-start — #272: memo, so each commit is a new picture that the rotation stage counts as a draw.
const DKPageView = React.memo(DKPageViewBase);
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
  const rotationStage = useMushafRotationStage(); // @ai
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
          // @ai TECH_DEBT #386: `pageOffsetX` is a physical left inset, and
          // the page draws in physical coordinates; in an RTL pager the
          // padding went to the right (the page under the navigation bar).
          direction: 'ltr',
        }}
        showsVerticalScrollIndicator={false}
        // @ai — the rotation stage maps the page text from where it shows.
        onScroll={e =>
          rotationStage.noteScrollY(pageNumber, e.nativeEvent.contentOffset.y)
        }
        scrollEventThrottle={16}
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
  initialVerseKey, // @ai TECH_DEBT #411: the List views start at it
  onFirstContent, // @ai
}: MushafViewerProps) {
  // QARIAHV2-C: an OEM can destroy the Activity in the background; ignore the benign deactivate rejection.
  useKeepAwake(undefined, {suppressDeactivateWarnings: true});
  const {t} = useTranslation(['reader', 'common', 'qariah']);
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
  const [askedSurah, setAskedSurah] = useState<AskedSurah | null>(() =>
    initialSurahId ? {surahId: initialSurahId, page: initialPage} : null,
  );
  useEffect(() => {
    setAskedSurah(prev => (prev && prev.page !== currentPage ? null : prev));
  }, [currentPage]);
  // Play starts at the asked surah while its page shows, when the surah
  // starts mid-page (utils/mushafSurahStart.ts).
  useEffect(() => {
    const verseKey = askedSurah
      ? midPageSurahStartKey(askedSurah.surahId, digitalKhattDataService)
      : undefined;
    setAskedSurahStart(
      askedSurah && verseKey ? {page: askedSurah.page, verseKey} : null,
    );
    return () => setAskedSurahStart(null);
  }, [askedSurah]);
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
  const pageLayout = useMushafSettingsStore(s => s.pageLayout);
  const viewMode = useMushafSettingsStore(s => s.viewMode);
  const scrollDirection = useMushafSettingsStore(s => s.scrollDirection);
  const rewayah = useMushafSettingsStore(s => s.rewayah);
  const mushafRenderer = useMushafSettingsStore(s => s.mushafRenderer);
  const rewayahFallbackFrom = useMushafSettingsStore(
    s => s.rewayahFallbackFrom,
  ); // @ai
  // @ai Qariah (#847): the word mark, in the Skia page and scroll views only.
  const drawsQCF = useDrawsQCF(); // @ai
  useMushafWordTracking(!drawsQCF && viewMode === 'mushaf');
  const isVertical = scrollDirection === 'vertical';
  const isBookLayout = pageLayout === 'book';
  const edgeBg = isDarkMode ? '#000' : readingColors.card;
  const pageBg = isDarkMode ? readingColors.card : readingColors.background;
  const edgeBorderColor = isDarkMode
    ? Color(theme.colors.border).darken(0.3).toString()
    : Color(theme.colors.border).lighten(0.3).toString();
  const router = useRouter();
  const navigation = useNavigation();
  const flatListRef = useRef<FlatList>(null);
  const continuousListRef = useRef<ContinuousListViewHandle>(null);
  const insets = useSafeAreaInsets();
  // @ai — the iOS 26 Stack header is transparent and drawn over the content
  const rawHeaderHeight = useHeaderHeight(); // @ai
  const {isTablet} = useResponsive();
  const {width: windowWidth, height: windowHeight} = useWindowDimensions();
  // A paged, `inverted` FlatList preserves its pixel scroll offset when its
  // items resize on rotation, so the visible page drifts to a different index
  // (old offset ÷ new item width); `initialScrollIndex` is mount-only and never
  // re-fires. Remount the list on an orientation flip via this key so it starts
  // fresh at `initialScrollIndex = currentPage` and never inherits the stale
  // offset. Keyed on orientation (not raw dimensions) so the on-screen keyboard
  // shrinking the height never remounts the reader.
  // @ai — the lists remount on `listKey` (readerListKey.ts, #275); `orientationKey` starts a rotation turn.
  const orientationKey = windowWidth > windowHeight ? 'landscape' : 'portrait';
  // @ai-start Sprint 52 Task 8
  // The ayah panel: beside the reader pane from 900 pt, a card below. Only a
  // tablet reader registers, so phones keep the verse-actions sheet.
  const ayahPanel = useAyahPanelPresentation(isTablet);
  const panelDocked = ayahPanel === 'side';
  const panelDockedRef = useRef(panelDocked);
  panelDockedRef.current = panelDocked;
  useEffect(() => (isTablet ? registerAyahPanelHost() : undefined), [isTablet]);
  // The panel shows the page of its ayah. When the ayah is on the other page
  // of the reader's spread, the reader takes the ayah's page, in this render,
  // before a list remounts: one page beside the panel (an 11-inch iPad) is
  // that page, and the spread after close holds it.
  const panelPage = useAyahPanelStore(s => s.page);
  const panelRevision = useAyahPanelStore(s => s.revision);
  const [pageSyncRevision, setPageSyncRevision] = useState(panelRevision);
  if (pageSyncRevision !== panelRevision) {
    setPageSyncRevision(panelRevision);
    if (
      panelPage !== null &&
      panelPage !== currentPage &&
      pageToSpreadIndex(panelPage) === pageToSpreadIndex(currentPage)
    ) {
      setCurrentPage(panelPage);
    }
  }
  // @ai-end

  // Measured size of the FlatList container. Using `useWindowDimensions()`
  // alone overestimates the available space on iPad because the stack
  // header and toolbar eat real pixels that `useSafeAreaInsets()` does not
  // report. `onLayout` gives us the exact space the pages actually own.
  const [containerSize, setContainerSize] = useState<{
    width: number;
    height: number;
    docked?: boolean; // @ai Sprint 52 Task 8: measured beside the panel
  } | null>(null);

  const onContainerLayout = useCallback((e: LayoutChangeEvent) => {
    const {width, height} = e.nativeEvent.layout;
    const docked = panelDockedRef.current; // @ai
    setContainerSize(prev => {
      if (
        prev &&
        prev.width === width &&
        prev.height === height &&
        prev.docked === docked // @ai
      )
        return prev;
      return {width, height, docked}; // @ai docked
    });
  }, []);
  // @ai Sprint 52 Task 8: a size measured with the panel open (or closed) is
  // stale once it closes (or opens); the window size less the panel stands
  // in until onLayout measures again, so the list remounts once.
  const measuredSize =
    containerSize && !!containerSize.docked === panelDocked
      ? containerSize
      : null;

  // On rotation the measured size is stale for a frame — fall back to window
  // dims until `onLayout` reports the new size.
  useEffect(() => {
    setContainerSize(null);
  }, [windowWidth, windowHeight]);

  // @ai TECH_DEBT #386: the header and the bottom bar take the physical side
  // insets on their own side in the Arabic UI.
  const chromeSides = sideInsetsFor(insets, screenTreeIsRTL());

  // @ai-start Qariah (TECH_DEBT #382, issue #901)
  // The phone header is taller than the 60 the layout assumed (73 on the
  // Pixel 3), so phone landscape measures it: its labels go below it. The
  // inset of the render that laid the header out is the one to subtract.
  const insetTopRef = useRef(insets.top);
  insetTopRef.current = insets.top;
  const [headerBodyHeight, setHeaderBodyHeight] = useState<number | null>(null);
  const onHeaderLayout = useCallback((e: LayoutChangeEvent) => {
    const body = readerHeaderBodyHeight(
      e.nativeEvent.layout.height,
      insetTopRef.current,
    );
    setHeaderBodyHeight(prev => (prev === body ? prev : body));
  }, []);
  // @ai-end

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
    // @ai-start #382: phone landscape uses the measured header (measured
    // already in portrait, so a turn changes the metrics once). Portrait and
    // tablets keep 60, so their metrics do not change when it is measured.
    headerHeight: USE_GLASS
      ? 0
      : !isTablet && windowWidth > windowHeight
        ? (headerBodyHeight ?? READER_HEADER_FALLBACK_HEIGHT)
        : READER_HEADER_FALLBACK_HEIGHT,
    // @ai-end
    // @ai — beside the ayah panel the pane is narrower than the window, also
    // before onLayout measures it.
    containerWidth: isTablet
      ? (measuredSize?.width ??
        (panelDocked ? windowWidth - AYAH_PANEL_WIDTH : undefined))
      : undefined,
    containerHeight: isTablet ? measuredSize?.height : undefined, // @ai
    // @ai — a pane beside the panel in a landscape window keeps a spread
    // when each page is 420 pt or more (the 13-inch iPad).
    landscapeWindow: panelDocked ? windowWidth >= windowHeight : undefined,
  });
  const listKey = readerListKey(metrics); // @ai — #258, #275
  // @ai-start Sprint 52 Task 8 (AP-19)
  // The key of the two horizontal page lists: the geometry (listKey) and
  // what the list shows. A switch between Mushaf and List on a tablet that
  // shows spreads changes the list's items (spreads or pages), so the list
  // remounts at the reader's page instead of keeping a spread offset.
  const pagerShowsSpreads = metrics.facingPages && viewMode === 'mushaf';
  const pagerKey = `${listKey}|${viewMode}|${
    pagerShowsSpreads ? 'spreads' : 'pages'
  }`;
  // Each pager list keeps the page it mounted at, and its reports move the
  // reader only once it shows that page (on Android in RTL the scroll view
  // first reports page 1; readerListStart.ts).
  const {
    page: listStartPage,
    accepts: listAccepts,
    release: listRelease,
  } = useReaderListStart(
    `${pagerKey}|${isVertical ? 'scroll' : 'pager'}`,
    currentPage,
    page => (pagerShowsSpreads ? pageToSpreadIndex(page) : page - 1),
  );
  // @ai-start Sprint 52 AP-19: on Android in RTL, a horizontal FlatList can
  // draw index 0 although it mounted with `initialScrollIndex` (the reader
  // then holds page 2 while the list shows page 1). Scroll each new pager
  // list to its start once, two frames after the mount (the FlashList
  // pattern in CLAUDE.md "RN / UI component gotchas"). The start gate above
  // ignores the list's early reports, and the report of this scroll opens it.
  useEffect(() => {
    if (Platform.OS !== 'android' || !isRTL || isVertical) return;
    const index = pagerShowsSpreads
      ? Math.min(pageToSpreadIndex(listStartPage), SPREAD_COUNT - 1)
      : Math.min(listStartPage - 1, TOTAL_PAGES - 1);
    let second = 0;
    const first = requestAnimationFrame(() => {
      second = requestAnimationFrame(() => {
        flatListRef.current?.scrollToIndex({index, animated: false});
      });
    });
    return () => {
      cancelAnimationFrame(first);
      cancelAnimationFrame(second);
    };
    // Once for each mount of a pager list (its key); the start page is
    // frozen for that mount.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [pagerKey, isVertical]);
  // @ai-end
  // @ai-end
  // @ai-start
  // The vertical mushaf shows one page per row, also where the pager shows
  // spreads.
  const scrollMetrics = useMemo(() => singlePageLayout(metrics), [metrics]);
  // iPad: the list and translation views take the measured pane, not the
  // launch-time screen size. Phones keep their layout.
  const readingPageSize = useMemo(
    () =>
      isTablet
        ? {width: metrics.screenWidth, height: metrics.screenHeight}
        : undefined,
    [isTablet, metrics.screenWidth, metrics.screenHeight],
  );
  // A tap on the status bar scrolls a vertical reader back to page 1. On
  // iPad the toolbar sits close enough to the status bar (the mini in
  // landscape) that tapping its buttons did that too, so iPads turn it off.
  const scrollsToTop = !isTablet;
  // @ai-end
  // @ai Sprint 52 Task 8: the vertical list keeps its verse while its text
  // column keeps its width (the ayah panel opening beside a 680 pt column).
  const verticalListKey = readingPageSize
    ? readingListKey(readingPageSize.width)
    : listKey;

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

  const currentSurahId =
    askedSurah && askedSurah.page === currentPage
      ? askedSurah.surahId // @ai
      : pageToSurah[currentPage] || 1;

  // @ai — load verse annotations for every surah on the current page.
  // Nothing in the horizontal paged pipeline loaded the store before, so
  // bookmark tints never painted and the long-press sheet showed stale
  // bookmark state on cold entry (tapping it then INSERTed a duplicate row).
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
  const openedPagesRef = useRef(new Set<number>()); // @ai Qariah (TECH_DEBT #391)

  const trackPageChange = useCallback(
    (page: number) => {
      const surahId = pageToSurah[page] || 1;
      const juzNumber = getJuzForPage(page);

      // Fire page_opened
      // @ai Qariah (TECH_DEBT #391): once for each page in a Mushaf session.
      if (firstOpenInSession(openedPagesRef.current, page)) {
        analyticsService.trackMushafPageOpened({
          page_number: page,
          surah_id: surahId,
          juz_number: juzNumber,
        });
      }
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
    SheetManager.show('mushaf-layout', {payload: {context: 'mushaf'}});
  }, []);
  // @ai-end

  // iOS 26: configure Stack navigator header based on current mode
  useEffect(() => {
    if (!USE_GLASS) return;

    // @ai Sprint 52 Task 8: the ayah card is modal, as the search card.
    if (isImmersive || isSearchMode || ayahPanel === 'card') {
      // Hide native header — search overlay renders its own UI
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
          tintColor: isDarkMode ? 'rgba(0,0,0,0.5)' : undefined,
        }
      : {};
    navigation.setOptions({
      headerShown: true,
      headerBackVisible: true,
      headerSearchBarOptions: undefined,
      headerTitle: () => (
        <TitleWrapper
          {...titleWrapperProps}
          style={{
            borderRadius: moderateScale(14),
            paddingHorizontal: moderateScale(14),
            paddingVertical: moderateScale(6),
            overflow: 'hidden' as const,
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
              }}>
              {t('mushaf.headerMeta', {
                page: currentPage,
                juz: getJuzForPage(currentPage),
                rewayah: getRewayahShortLabel(rewayah),
              })}
            </Text>
          </Pressable>
        </TitleWrapper>
      ),
      headerLeft: undefined,
      headerRight: () => (
        <View
          style={{
            flexDirection: 'row',
            alignItems: 'center',
            gap: moderateScale(20),
            paddingHorizontal: moderateScale(6),
          }}>
          <Pressable
            onPress={handleSharePage}
            hitSlop={8}
            accessibilityRole="button" // @ai
            accessibilityLabel={t('mushaf.sharePage')} // @ai
          >
            <Feather
              name="share"
              size={moderateScale(20)}
              color={theme.colors.text}
            />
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
                accessibilityRole="button"
                accessibilityLabel={t('mushaf.settings')}
                testID="mushaf-settings-button">
                <Ionicons
                  name="options-outline"
                  size={moderateScale(22)}
                  color={theme.colors.text}
                />
              </Pressable>
            )}
          </ReadingSettingsPopover>
          {/* @ai-end */}
        </View>
      ),
    });
  }, [
    ayahPanel, // @ai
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
  ]);

  const onViewableItemsChanged = useCallback(
    ({viewableItems}: {viewableItems: ListViewToken[]}) => {
      if (viewableItems.length === 0) return;
      // @ai Sprint 52 Task 8: not before a new list shows its start page.
      if (!listAccepts(viewableItems[0].index)) return;
      const first = viewableItems[0].item;
      if (first == null) return;
      // Page number depends on data shape: `number` for single-page data,
      // `Spread` object for facing-pages data.
      // @ai — a spread keeps the reader's page when it shows that page.
      const page: number =
        typeof first === 'number'
          ? first
          : spreadPageToKeep(first as Spread, currentPageRef.current); // @ai
      setCurrentPage(page);
      useMushafPlayerStore.setState({currentPage: page});
      mushafSessionStore.setLastReadPage(page);
      trackPageChange(page);
      const surahId = digitalKhattDataService.initialized
        ? digitalKhattDataService.getPageToSurah()[page]
        : undefined;
      if (surahId) {
        useMushafSettingsStore.getState().updateActiveChain(surahId, page);
      }
    },
    [trackPageChange, listAccepts], // @ai listAccepts
  );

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
  const pageToFlatListIndex = useCallback(
    (page: number) => (showsSpreads ? pageToSpreadIndex(page) : page - 1), // @ai
    [showsSpreads], // @ai
  );

  const navigateToPage = useCallback(
    (targetPage: number) => {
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
      if (isVertical) {
        continuousListRef.current?.scrollToPage(targetPage);
      } else {
        listRelease(); // @ai — the reader moves the list
        flatListRef.current?.scrollToIndex({
          index: pageToFlatListIndex(targetPage),
          animated: false,
        });
      }
    },
    // @ai: listRelease
    [
      isVertical,
      mushafRenderer,
      pageToFlatListIndex,
      readingColors.text,
      listRelease,
    ],
  );

  const navigateToPageAnimated = useCallback(
    (targetPage: number) => {
      if (isVertical) {
        continuousListRef.current?.scrollToPage(targetPage, true);
      } else {
        listRelease(); // @ai — the reader moves the list
        flatListRef.current?.scrollToIndex({
          index: pageToFlatListIndex(targetPage),
          animated: true,
        });
      }
    },
    [isVertical, pageToFlatListIndex, listRelease], // @ai
  );

  // In vertical mode, scroll to the exact verse during playback
  const navigateToVerseAnimated = useCallback((verseKey: string) => {
    continuousListRef.current?.scrollToVerse(verseKey, true);
  }, []);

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
      if (isVertical) {
        continuousListRef.current?.scrollToSurah(surahId);
      } else if (targetPage) {
        navigateToPage(targetPage);
      }
    },
    [isVertical, surahStartPages, navigateToPage],
  );

  // Subscribe to external navigation requests (e.g. from Similar Verses)
  const navRequestId = useMushafNavigationStore(s => s.requestId);
  useEffect(() => {
    if (navRequestId === 0) return;
    const {targetPage, targetVerseKey, clear} =
      useMushafNavigationStore.getState();
    const {targetSurahId} = useMushafNavigationStore.getState(); // @ai
    if (targetPage) {
      navigateToPage(targetPage);
      // @ai Qariah: a surah link names its surah on a page that two surahs share, as at mount.
      if (targetSurahId)
        setAskedSurah({surahId: targetSurahId, page: targetPage});
      if (targetVerseKey) {
        useMushafVerseSelectionStore
          .getState()
          .selectVerse(targetVerseKey, targetPage);
      }
      clear();
    }

    // Auto-clear the temporary highlight after 2 seconds
    const timer = setTimeout(() => {
      useMushafVerseSelectionStore.getState().clearSelection();
    }, 3000);

    return () => clearTimeout(timer);
  }, [navRequestId, navigateToPage]);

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
      if (isVertical) {
        setIsSearchMode(false);
        // The vertical views scroll to the verse's first slot: a unit's
        // storage anchor ('S:A:W' for each part of a split Hafs verse, which
        // the list view finds as its own row), else the Hafs verse. @ai
        const scrollKey = target.unit?.anchor ?? target.scrollHafsKey;
        if (scrollKey) {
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
      // @ai-end
      const timer = setTimeout(() => {
        useMushafVerseSelectionStore.getState().clearSelection();
      }, 3000);
      return () => clearTimeout(timer);
    },
    [isVertical, navigateToPage],
  );

  const resumeChain = useCallback(
    (index: number, page: number) => {
      setIsSearchMode(false);
      useMushafSettingsStore.getState().resumeChain(index);
      if (isVertical) {
        continuousListRef.current?.scrollToPage(page);
      } else {
        listRelease(); // @ai — the reader moves the list
        flatListRef.current?.scrollToIndex({
          index: pageToFlatListIndex(page),
          animated: false,
        });
      }
    },
    [isVertical, pageToFlatListIndex, listRelease], // @ai
  );

  const openSearchMode = useCallback(() => setIsSearchMode(true, false), []);
  const openSearchWithFocus = useCallback(
    () => setIsSearchMode(true, true),
    [],
  );

  // Vertical mode callbacks — update the same state as horizontal FlatList
  const handleContinuousPageChange = useCallback(
    (page: number) => {
      // Record last-read unconditionally so "Continue Reading" resumes
      // correctly even when the viewer mounts on a fresh page (e.g.
      // opened via a surah tap) and the user never scrolls away. The
      // horizontal onViewableItemsChanged handler does the same.
      mushafSessionStore.setLastReadPage(page);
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
  useEffect(() => {
    if (isPlayerActive) {
      useMushafPlayerStore.setState({currentPage: currentPage});
    }
  }, [currentPage, isPlayerActive]);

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
    // @ai Sprint 52 Task 8: then the ayah panel.
    if (isAyahPanelOpen()) {
      closeAyahPanel();
      return;
    }
    if (isSearchMode) setIsSearchMode(false);
    else if (isImmersive) toggleImmersive();
  }, [isSearchMode, isImmersive, setIsSearchMode, toggleImmersive]);
  // @ai-end

  // @ai Sprint 52 Task 8: the reader pane; on a tablet the ayah panel sits
  // beside it (below).
  const reader = (
    <View
      onLayout={onContainerLayout}
      // @ai — the ayah card is modal: the reader under it is hidden from
      // VoiceOver and TalkBack.
      {...readerAccessibility(ayahPanel)}
      style={[
        styles.container,
        styles.readerPane, // @ai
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
      {/* @ai — the stage keeps the page coherent during an iOS rotation. */}
      <MushafRotationStage
        orientation={orientationKey}
        metrics={metrics}
        currentPage={currentPage}
        paged={!isVertical && viewMode === 'mushaf'}
        isBookLayout={isBookLayout}
        // @ai — the same value as <StatusBar hidden> below (#272).
        statusBarHidden={isImmersive && !isSearchMode}
        backdropColor={
          isVertical
            ? readingColors.background
            : isBookLayout
              ? edgeBg
              : readingColors.card
        }>
        {isVertical && viewMode === 'mushaf' ? (
          <ContinuousMushafView
            key={listKey}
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
            key={verticalListKey} // @ai Sprint 52 Task 8
            ref={continuousListRef}
            textColor={readingColors.text}
            labelColor={readingColors.textSecondary}
            borderColor={edgeBorderColor}
            onTap={toggleImmersive}
            initialPage={currentPage}
            onCurrentPageChange={handleContinuousPageChange}
            width={readingPageSize?.width} // @ai
            scrollsToTop={scrollsToTop} // @ai
            initialVerseKey={initialVerseKey} // @ai TECH_DEBT #411
            onFirstContent={onFirstContent} // @ai
          />
        ) : metrics.facingPages && viewMode === 'mushaf' ? (
          <FlatList
            key={pagerKey} // @ai Sprint 52 Task 8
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
            // @ai Sprint 52 Task 8: the page the list mounted at, not the
            // live page that its own first reports could change.
            initialScrollIndex={Math.min(
              pageToSpreadIndex(listStartPage),
              SPREAD_COUNT - 1,
            )}
            onScrollBeginDrag={listRelease} // @ai
            // @ai — a settled scroll is a real one (also a VoiceOver or
            // TalkBack page turn, which sends no drag).
            onMomentumScrollEnd={listRelease}
            getItemLayout={(_, index) => ({
              length: metrics.screenWidth,
              offset: metrics.screenWidth * index,
              index,
            })}
            // @ai Qariah (TECH_DEBT #315)
            {...PAGER_DIRECTION}
            onViewableItemsChanged={onViewableItemsChanged}
            viewabilityConfig={viewabilityConfig}
            windowSize={7}
            maxToRenderPerBatch={3}
            initialNumToRender={1}
            decelerationRate="fast"
          />
        ) : (
          <FlatList
            key={pagerKey} // @ai Sprint 52 Task 8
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
                    // @ai TECH_DEBT #265 — the page takes the pager item size.
                    metrics={metrics}
                    pageSize={readingPageSize} // @ai
                    // @ai TECH_DEBT #411: the page the reader opened at
                    // starts at the verse it opened for.
                    startVerseKey={
                      item === initialPage ? initialVerseKey : undefined
                    }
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
            // @ai Sprint 52 Task 8: the page the list mounted at.
            initialScrollIndex={Math.min(listStartPage - 1, TOTAL_PAGES - 1)}
            onScrollBeginDrag={listRelease} // @ai
            // @ai — a settled scroll is a real one (also a VoiceOver or
            // TalkBack page turn, which sends no drag).
            onMomentumScrollEnd={listRelease}
            getItemLayout={(_, index) => ({
              length: metrics.screenWidth,
              offset: metrics.screenWidth * index,
              index,
            })}
            // @ai Qariah (TECH_DEBT #315)
            {...PAGER_DIRECTION}
            onViewableItemsChanged={onViewableItemsChanged}
            viewabilityConfig={viewabilityConfig}
            windowSize={7}
            maxToRenderPerBatch={3}
            initialNumToRender={1}
            decelerationRate="fast"
          />
        )}
      </MushafRotationStage>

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
                  // @ai-start TECH_DEBT #386: the physical insets on their
                  // own side in the Arabic UI (readerSideInsets.ts).
                  direction: screenTreeIsRTL() ? 'rtl' : 'ltr',
                  paddingLeft: Math.max(chromeSides.left, moderateScale(12)),
                  paddingRight: Math.max(chromeSides.right, moderateScale(12)),
                  // @ai-end
                  backgroundColor: theme.colors.background,
                  borderBottomWidth: StyleSheet.hairlineWidth,
                  borderBottomColor: theme.colors.border,
                },
              ]}
              onLayout={onHeaderLayout} // @ai #382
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
                        hitSlop={HEADER_ICON_HIT_SLOP} // @ai Qariah
                        accessibilityRole="button"
                        accessibilityLabel={t('mushaf.settings')}
                        testID="mushaf-settings-button">
                        <Ionicons
                          name="options-outline"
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
                  // @ai-start TECH_DEBT #386 (readerSideInsets.ts)
                  direction: screenTreeIsRTL() ? 'rtl' : 'ltr',
                  paddingLeft: chromeSides.left,
                  paddingRight: chromeSides.right,
                  // @ai-end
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
      {/* Search mode overlay                                               */}
      {/* ================================================================ */}
      {/* @ai-start */}
      {/* iPad: a centered card over the dimmed page, not a full screen */}
      {isSearchMode && isTablet && (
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
      {isSearchMode && !isTablet /* @ai */ && (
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

  // @ai-start Sprint 52 Task 8
  // Phones: the reader alone, as before. Tablets: a row of the reader pane
  // (`flex: 1, minWidth: 0`, so it measures the space left) and the ayah
  // panel at the trailing edge, the pattern of the Settings split. The
  // reader keeps its place in the tree, so opening the panel does not
  // remount it. In RTL the row mirrors and the panel is at the left.
  if (!isTablet) return reader;
  return (
    <View style={[styles.container, styles.panelRow]} accessible={false}>
      {reader}
      <AyahPanelHost
        presentation={ayahPanel}
        // The iOS 26 Stack header and toolbar span the window, over the panel.
        topInset={USE_GLASS ? rawHeaderHeight : insets.top}
        bottomInset={insets.bottom + (USE_GLASS ? GLASS_TOOLBAR_HEIGHT : 0)}
      />
    </View>
  );
  // @ai-end
}
// @ai-end

// @ai-start Qariah (UX critique 2026-11-11): Mushaf settings in the header
// is 34 pt (padding 6, icon 22). It sits at the end of its 44 pt header slot
// and in the middle of the header row, so it grows the same on each side to
// 44 pt and stays in the slot: no change on screen (mushafHitSlop.ts).
const HEADER_ICON_HIT_SLOP = evenHitSlop(headerIconSize(moderateScale));
// @ai-end

// @ai Sprint 52 Task 8: height of the iOS 26 Stack toolbar over the panel.
const GLASS_TOOLBAR_HEIGHT = 50;

const styles = StyleSheet.create({
  container: {
    flex: 1,
  },
  // @ai-start Sprint 52 Task 8
  panelRow: {
    flexDirection: 'row',
  },
  readerPane: {
    minWidth: 0,
  },
  // @ai-end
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
