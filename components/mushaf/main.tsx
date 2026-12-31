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
import {useRouter, useNavigation, useIsFocused} from 'expo-router';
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
import {moderateScale} from '@/utils/scale';
import Color from 'color';
import {useSafeAreaInsets} from 'react-native-safe-area-context';
import {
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
import {readerPresence} from '@/services/mushaf/readerPresence';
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
import {endMemoryVisit} from '@/services/hifz/openPage'; // @ai
import {RecitationModelUpdateBanner} from './RecitationModelUpdateBanner';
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
import {qfAction} from '@/services/analytics/qf/qfAction'; // @ai
// @ai-start
import {createQfMushafPageChange} from '@/services/analytics/qf/qfMushafPageChange';
// @ai-end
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
import {nextTitleShift} from './titleShift'; // @ai
// @ai-end
// @ai-start
import type {PageEdition} from '@/services/mushaf/mushafLineLayout';
import {
  convertPage,
  isPage,
  juzOfPage,
  pageCount,
} from '@/services/mushaf/pageEditions';
import {useServedPageEdition} from '@/hooks/useServedPageEdition';
import {hafsKeyOf} from '@/utils/pageEditionParams';
import {
  convertPosition,
  liveAnchorOn,
  openPosition,
  type LiveVerses,
  type ReaderPosition,
} from './readerPosition';
import {
  isTakeActive,
  useRecitationTrackingStore,
} from '@/store/recitationTrackingStore';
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
  // @ai-start
  /** Even-numbered page (left side). `null` only for an odd page count;
   *  604 and 610 pages both pair every page. */
  left: number | null;
  // @ai-end
}

function pageToSpreadIndex(page: number): number {
  return Math.floor((page - 1) / 2);
}

function spreadPages(spread: Spread): number[] {
  return spread.left === null ? [spread.right] : [spread.right, spread.left];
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
function getJuzLabelForPage(pageNumber: number, edition: PageEdition): string {
  return i18n.t('common:labels.juzNumber', {
    number: juzOfPage(pageNumber, edition),
  });
}
// @ai-end

// @ai-start
/**
 * What a switch of page editions keeps in view (page-edition decision 2,
 * stock-layout.md), from the stores: the selection, and the verse being recited
 * (a recitation take) or played (the player, paused included). Optional
 * chaining: test mocks create empty stores.
 */
function readLive(): LiveVerses {
  const selection = useMushafVerseSelectionStore.getState();
  const tracking = useRecitationTrackingStore.getState();
  const player = useMushafPlayerStore.getState();
  const recited =
    tracking?.status && isTakeActive(tracking.status)
      ? tracking.verseKey
      : null;
  const played =
    player?.playbackState && player.playbackState !== 'idle'
      ? player.currentVerseKey
      : null;
  return {
    selectedPage: selection?.selectedPageNumber ?? null,
    selectedHafsKey: selection?.selectedUnits?.[0]?.hafsKeys?.[0] ?? null,
    playingKey: recited ?? played ?? null,
  };
}
// @ai-end

// ============================================================================
// Digital Khatt PageView (Skia-based with DK V1/V2 fonts)
// ============================================================================
// @ai-start
const DKPageViewImpl: React.FC<{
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
  const handlePageReady = useCallback(() => setPageReady(true), []);
  const insets = useSafeAreaInsets();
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
          onReady={handlePageReady}
          onTap={onTap}
          onFirstContent={onFirstContent}
        />
      ) : (
        <SkiaPage
          pageNumber={pageNumber}
          textColor={textColor}
          dividerColor={labelColor}
          contentMarginLeft={effectiveMarginLeft}
          onReady={handlePageReady}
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
const DKPageView = React.memo(DKPageViewImpl);
DKPageView.displayName = 'DKPageView';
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
const DKSpreadViewImpl: React.FC<{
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
  /** The page edition of the page numbers, for their juz labels. */
  pageEdition: PageEdition;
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
  pageEdition,
  onTap,
  onFirstContent,
}) => {
  // Subscribe to i18n language changes so React.memo does not freeze
  // localized surah/juz/page labels when the user switches language.
  useTranslation('common');
  const spreadBg = isBookLayout ? edgeBg : cardColor;
  // Two facing pages report once, when both have content: half a spread is not
  // the page the user asked for. A page can report again (a remount of
  // QCFPage), so this counts pages, not reports.
  const pagesWithContentRef = useRef(new Set<number>());
  const handleLeftFirstContent = useCallback(() => {
    if (!onFirstContent || leftPageNumber == null) return;
    const pages = pagesWithContentRef.current;
    if (pages.has(leftPageNumber)) return;
    pages.add(leftPageNumber);
    if (pages.size === 2) onFirstContent();
  }, [onFirstContent, leftPageNumber]);
  const handleRightFirstContent = useCallback(() => {
    if (!onFirstContent) return;
    const pages = pagesWithContentRef.current;
    if (pages.has(pageNumber)) return;
    pages.add(pageNumber);
    if (pages.size === 2) onFirstContent();
  }, [onFirstContent, pageNumber]);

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
          juzLabel={getJuzLabelForPage(pageNumber, pageEdition)}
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
        juzLabel={getJuzLabelForPage(pageNumber, pageEdition)}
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
          juzLabel={getJuzLabelForPage(leftPageNumber, pageEdition)}
          pageLabel={localizeDigits(leftPageNumber)}
          labelColor={labelColor}
          borderColor={borderColor}
          cardColor={cardColor}
          bgColor={bgColor}
          isBookLayout={isBookLayout}
          metrics={metrics}
          onTap={onTap}
          onFirstContent={onFirstContent ? handleLeftFirstContent : undefined}
        />
        <View style={{width: metrics.facingGap, height: '100%'}} />
        <DKPageView
          pageNumber={pageNumber}
          textColor={textColor}
          surahLabel={getSurahNamesForPage(pageNumber)}
          juzLabel={getJuzLabelForPage(pageNumber, pageEdition)}
          pageLabel={localizeDigits(pageNumber)}
          labelColor={labelColor}
          borderColor={borderColor}
          cardColor={cardColor}
          bgColor={bgColor}
          isBookLayout={isBookLayout}
          metrics={metrics}
          onTap={onTap}
          onFirstContent={onFirstContent ? handleRightFirstContent : undefined}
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
        juzLabel={getJuzLabelForPage(pageNumber, pageEdition)}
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
const DKSpreadView = React.memo(DKSpreadViewImpl);
DKSpreadView.displayName = 'DKSpreadView';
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
  // @ai-start
  /** The page edition of `pageNumber`; a Madani page when not given
   *  (page-edition decision 1, stock-layout.md). The reader converts it to
   *  the edition served. */
  pageEdition?: PageEdition;
  /** A verse on `pageNumber` that keeps the page exact when it is converted
   *  to the edition served. */
  initialAnchor?: string;
  // @ai-end
}

// @ai-start
/** A surah the reader was explicitly sent to, pinned to the page it starts
 *  on, a page of `edition`. */
type AskedSurah = {surahId: number; page: number; edition: PageEdition};

/**
 * The asked surah in the page edition shown. One asked in the other edition
 * (the edition switched while the reader was on its page, or the reader
 * opened on a page of the other edition) stays only when it starts on the
 * page shown, pinned there; else there is none. Whether the reader had
 * reached its page before the switch is not checked: one asked just before,
 * while the list had not yet reported its page, also stays when it starts
 * on the page shown, so the header still names a surah that starts there.
 * Derived in each render, not converted in state: React can drop a state
 * update made during a render when an earlier update of the same state is
 * still pending, and the header then named the last surah to start on the
 * page.
 */
function askedSurahIn(
  asked: AskedSurah | null,
  edition: PageEdition,
  page: number,
  surahStartPages: Record<number, number>,
): AskedSurah | null {
  if (!asked || asked.edition === edition) return asked;
  return surahStartPages[asked.surahId] === page
    ? {surahId: asked.surahId, page, edition}
    : null;
}
// @ai-end

export default function MushafViewer({
  pageNumber: initialPage,
  initialSurahId,
  initialVerseKey,
  onFirstContent, // @ai
  pageEdition: initialEdition = 'madani', // @ai
  initialAnchor, // @ai
}: MushafViewerProps) {
  // @ai-start
  // On Android the unmount-time deactivate rejects when the OS destroyed the
  // Activity first ("The current activity is no longer available"). The
  // library option catches that rejection; the screen lock is gone anyway.
  useKeepAwake(undefined, {suppressDeactivateWarnings: true});
  const {t, i18n: i18nInstance} = useTranslation(['reader', 'common']);
  const language = i18nInstance?.language ?? i18n.language;
  // Where the reader stands: a page of a page edition, and the verse that
  // keeps it exact across a switch of editions (readerPosition.ts). It opens
  // on `initialPage` of `initialEdition`, in the edition served.
  const servedEdition = useServedPageEdition();
  const [position, setPosition] = useState<ReaderPosition>(() =>
    openPosition(
      initialPage,
      initialEdition,
      hafsKeyOf(initialVerseKey) ?? initialAnchor ?? null,
      servedEdition,
    ),
  );
  // The page the lists open on, which reports the first content. It follows
  // a switch of editions, which a late settings load can bring at launch.
  const [openedPage, setOpenedPage] = useState(position.page);
  // @ai-end
  // @ai-start
  // Read by the viewability handler, which must not change identity. A spread
  // shows two pages, so keep whichever one the reader was already on instead
  // of snapping to the spread's first page (page 2 would become page 1 after
  // a round trip to landscape).
  const currentPageRef = useRef(position.page);
  // @ai-end
  // @ai-start
  // Twelve Madani pages and eleven IndoPak ones open one surah and start
  // another (Madani 591 has At-Tariq and Al-A'la; Madani 601-604 start three
  // apiece, IndoPak 608 four). `pageToSurah` can only name one surah per
  // page, so it names the last one to start there. When the reader was sent
  // to a specific surah, remember it for as long as they stay on that page;
  // turning the page makes the question moot.
  const [askedSurah, setAskedSurah] = useState<AskedSurah | null>(() => {
    if (initialSurahId) {
      return {
        surahId: initialSurahId,
        page: initialPage,
        edition: initialEdition,
      };
    }
    // Reopened at the last-read page with nothing else asked (Continue
    // reading, the widget, the restore at launch): the surah the header
    // named there, saved with the page. The page alone names the last surah
    // to start on it, which was then saved over the one being read (open
    // Al-Ikhlas, go back, Continue reading, go back: An-Nas).
    const resumed =
      !initialVerseKey && mushafSessionStore.getLastReadPage() === position.page
        ? mushafSessionStore.getLastReadSurahId(position.edition)
        : null;
    return resumed &&
      digitalKhattDataService.getSurahStartPages()[resumed] === position.page
      ? {surahId: resumed, page: position.page, edition: position.edition}
      : null;
  });
  // The edition served changed (a switch between IndoPak's own pages and a
  // Madani font, or a late settings load at launch): the position converts
  // in this render (page-edition decision 2, stock-layout.md). React renders
  // again before it commits, so no frame shows the old number on the new pages,
  // and the lists below get the converted page in the same commit. React does
  // not keep that update when an earlier update of the position is still queued
  // (a page report of another priority, even one that changes nothing): it
  // renders once more from the position before, after the switch has moved the
  // selection to its new page, and converting again would land on another page.
  // So the conversion is kept with the position it came from, and a render from
  // that same position takes it as it is. The asked surah follows in
  // askedSurahIn.
  const conversionRef = useRef<{
    from: ReaderPosition;
    to: ReaderPosition;
  } | null>(null);
  // Whether the pager shows spreads, as of the render before (it is worked
  // out further down): a verse on the facing page is then on the page.
  const spreadsShownRef = useRef(false);
  let shown = position;
  if (position.edition !== servedEdition) {
    const kept = conversionRef.current;
    const conversion =
      kept && kept.from === position && kept.to.edition === servedEdition
        ? kept
        : {
            from: position,
            to: convertPosition(
              position,
              servedEdition,
              liveAnchorOn(position, readLive(), spreadsShownRef.current),
            ),
          };
    conversionRef.current = conversion;
    shown = conversion.to;
    setPosition(shown);
    setOpenedPage(shown.page);
  }
  const currentPage = shown.page;
  const pageEdition = shown.edition;
  const totalPages = pageCount(pageEdition);
  currentPageRef.current = currentPage;
  // For callbacks whose identity must not change with the edition.
  const pageEditionRef = useRef(pageEdition);
  pageEditionRef.current = pageEdition;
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
  const continuousListRef = useRef<ContinuousListViewHandle>(null);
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
      // @ai-start
      const next = nextTitleShift({
        x,
        width: w,
        shift: titleShiftRef.current,
        windowWidth,
        limit: HEADER_SIDE_WIDTH,
      });
      if (next === null) return;
      // @ai-end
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

  // @ai-start
  const pages = useMemo(
    () => Array.from({length: totalPages}, (_, i) => i + 1),
    [totalPages],
  );
  // @ai-end

  // Spread list — only used when `metrics.facingPages` is true (iPad
  // landscape). Kept stable across renders to avoid re-triggering FlatList
  // recycling on every metrics change.
  // @ai-start
  const spreads = useMemo<Spread[]>(
    () =>
      Array.from({length: Math.ceil(totalPages / 2)}, (_, i) => {
        const right = i * 2 + 1;
        const left = i * 2 + 2;
        return {right, left: left > totalPages ? null : left};
      }),
    [totalPages],
  );
  // @ai-end
  // @ai — the report of the first content goes only to the item that shows
  // the page the viewer opens on.
  const firstContentOf = useCallback(
    (...shownPages: (number | null)[]) =>
      shownPages.includes(openedPage) ? onFirstContent : undefined,
    [openedPage, onFirstContent],
  );

  // Memoize FlatList item renderers and layout callbacks so turning a page
  // (which updates `currentPage` in MushafViewer) does not re-render every
  // mounted Skia page and force redundant GPU redraws across the window.
  const readingTextColor = readingColors.text;
  const readingTextSecondaryColor = readingColors.textSecondary;
  const getHorizontalItemLayout = useCallback(
    (_: unknown, index: number) => ({
      length: metrics.screenWidth,
      offset: metrics.screenWidth * index,
      index,
    }),
    [metrics.screenWidth],
  );
  const spreadKeyExtractor = useCallback(
    (item: Spread) => `spread-${item.right}`,
    [],
  );
  const pageKeyExtractor = useCallback((item: number) => item.toString(), []);
  const renderSpreadItem = useCallback(
    ({item}: {item: Spread}) => (
      <DKSpreadView
        pageNumber={item.right}
        leftPageNumber={item.left}
        textColor={readingTextColor}
        labelColor={readingTextSecondaryColor}
        borderColor={edgeBorderColor}
        cardColor={pageBg}
        bgColor={edgeBg}
        edgeBg={edgeBg}
        isBookLayout={isBookLayout}
        metrics={metrics}
        pageEdition={pageEdition} // @ai
        onTap={toggleImmersive}
        onFirstContent={firstContentOf(item.right, item.left)} // @ai
      />
    ),
    [
      readingTextColor,
      readingTextSecondaryColor,
      edgeBorderColor,
      pageBg,
      edgeBg,
      isBookLayout,
      metrics,
      pageEdition,
      toggleImmersive,
      firstContentOf,
    ],
  );
  // Only track currentPage in renderPageItem when in list mode so mushaf-mode
  // page turns never invalidate renderPageItem (#482) while ReadingPageView
  // keeps its RFC-018 current-page reflection slot.
  const listCurrentPage = viewMode === 'list' ? currentPage : 0; // @ai
  const renderPageItem = useCallback(
    ({item}: {item: number}) => {
      if (viewMode === 'list') {
        return (
          <ReadingPageView
            pageNumber={item}
            textColor={readingTextColor}
            surahLabel={getSurahNamesForPage(item)}
            juzLabel={getJuzLabelForPage(item, pageEdition)} // @ai
            pageLabel={localizeDigits(item)}
            labelColor={readingTextSecondaryColor}
            borderColor={edgeBorderColor}
            cardColor={pageBg}
            bgColor={edgeBg}
            isBookLayout={isBookLayout}
            onTap={toggleImmersive}
            pageSize={readingPageSize} // @ai
            onFirstContent={firstContentOf(item)} // @ai
            isCurrentPage={item === listCurrentPage} // @ai — RFC-018 slot
          />
        );
      }
      return (
        <DKSpreadView
          pageNumber={item}
          textColor={readingTextColor}
          labelColor={readingTextSecondaryColor}
          borderColor={edgeBorderColor}
          cardColor={pageBg}
          bgColor={edgeBg}
          edgeBg={edgeBg}
          isBookLayout={isBookLayout}
          metrics={metrics}
          pageEdition={pageEdition} // @ai
          onTap={toggleImmersive}
          onFirstContent={firstContentOf(item)} // @ai
        />
      );
    },
    [
      viewMode,
      readingTextColor,
      readingTextSecondaryColor,
      edgeBorderColor,
      pageBg,
      edgeBg,
      isBookLayout,
      // language: recompute imperative i18n labels for ReadingPageView on switch
      // eslint-disable-next-line react-hooks/exhaustive-deps
      language,
      pageEdition,
      toggleImmersive,
      readingPageSize,
      firstContentOf,
      listCurrentPage,
      metrics,
    ],
  );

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
  // "Recite from memory" changed the settings for this visit only.
  useEffect(() => () => endMemoryVisit(), []);
  // @ai-end

  // @ai-start
  // The asked surah in the edition shown; turning the page makes the
  // question moot, and an edition switch keeps it only as askedSurahIn does.
  const askedHere = askedSurahIn(
    askedSurah,
    pageEdition,
    currentPage,
    surahStartPages,
  );
  useEffect(() => {
    // From the service itself: the `{}` that surahStartPages falls back to
    // is a new object in each render.
    const starts = digitalKhattDataService.initialized
      ? digitalKhattDataService.getSurahStartPages()
      : {};
    setAskedSurah(prev => {
      const here = askedSurahIn(prev, pageEdition, currentPage, starts);
      return here && here.page !== currentPage ? null : here;
    });
  }, [currentPage, pageEdition]);
  /** The surah known to be on the current page; none before the map loads. */
  const knownSurahId: number | undefined =
    askedHere && askedHere.page === currentPage
      ? askedHere.surahId
      : pageToSurah[currentPage];
  const currentSurahId = knownSurahId || 1;
  const currentJuz = juzOfPage(currentPage, pageEdition);
  // @ai-start
  // Measured again a moment after the title first shows and after its text
  // changes: a measure taken before the header had placed it is not repeated
  // by any layout event.
  useEffect(() => {
    if (!USE_GLASS || !titleReady) return;
    const again = setTimeout(centerTitlePill, 500);
    return () => clearTimeout(again);
  }, [titleReady, currentPage, currentSurahId, rewayah, centerTitlePill]);
  // @ai-end

  // Last-read is the page on screen together with the surah the header
  // names for it, so "Continue reading" names the same surah. It used to
  // save the page alone, and Home guessed the surah from it: the surah
  // before, for every surah that starts on a shared page (open Ya-Sin, go
  // back: "Continue reading: Fatir"). Saved on mount too, so a reader
  // opened on a surah and closed without a page turn still counts.
  useEffect(() => {
    if (knownSurahId) {
      mushafSessionStore.setLastRead(currentPage, knownSurahId, pageEdition);
    } else mushafSessionStore.setLastReadPage(currentPage, pageEdition);
  }, [currentPage, knownSurahId, pageEdition]);

  // A switch of page editions (the position converted in the render): the
  // selection moves to its verse's page before the first frame on the new
  // pages, and the Recent reads chain to the page shown. The paged lists
  // remount and report their page, which showPage tracks; the vertical
  // Mushaf view remounts on the page it was on, which
  // handleContinuousPageChange ignores, so it is tracked here.
  const editionRef = useRef(pageEdition);
  useLayoutEffect(() => {
    if (editionRef.current === pageEdition) return; // mount, same edition
    editionRef.current = pageEdition;
    const selection = useMushafVerseSelectionStore.getState();
    const key = selection?.selectedUnits?.[0]?.hafsKeys?.[0];
    if (selection?.selectedPageNumber != null && key) {
      const page = digitalKhattDataService.getPageForVerse(key);
      if (page) selection.moveSelectionToPage?.(page);
    }
    if (knownSurahId) {
      useMushafSettingsStore
        .getState()
        .updateActiveChain(knownSurahId, currentPage, pageEdition);
    }
    if (isVertical) trackPageChange(currentPage);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [pageEdition]);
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
    // The same number holds other surahs in the other page edition. @ai
  }, [currentPage, pageEdition, loadAnnotationsForSurahs]); // @ai

  // --- Analytics: mushaf page tracking ---
  const pageReadTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const pageVisibleSinceRef = useRef<number>(Date.now());
  const sessionStartRef = useRef<number>(Date.now());
  const pagesOpenedRef = useRef<number>(1);
  const pagesReadRef = useRef<number>(0);

  // @ai-start
  // Quran Foundation mushaf_page_changed (see createQfMushafPageChange).
  const [qfPageChange] = useState(() =>
    createQfMushafPageChange({
      track: props => qfAction('mushaf_page_changed', props),
      surahForPage: page =>
        (digitalKhattDataService.initialized
          ? digitalKhattDataService.getPageToSurah()[page]
          : undefined) || 1,
      pageForVerse: verseKey =>
        digitalKhattDataService.getPageForVerse(verseKey),
      now: Date.now,
    }),
  );
  const qfMark = qfPageChange.mark;
  const qfPageChanged = qfPageChange.pageChanged;
  // @ai-end

  const trackPageChange = useCallback(
    (page: number) => {
      const surahId = pageToSurah[page] || 1;
      // @ai-start
      // The page edition that numbers the page, sent with both events.
      const edition = pageEditionRef.current;
      const juzNumber = juzOfPage(page, edition);
      qfPageChanged(page);
      // @ai-end

      // Fire page_opened
      analyticsService.trackMushafPageOpened({
        page_number: page,
        surah_id: surahId,
        juz_number: juzNumber,
        page_edition: edition, // @ai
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
          page_edition: edition, // @ai
        });
        pagesReadRef.current += 1;
      }, 15_000);
    },
    [pageToSurah, qfPageChanged], // @ai
  );

  // Reading under another screen pushed over the reader isn't credited.
  const readerFocused = useIsFocused();
  useEffect(() => {
    readerPresence.setReaderFocused(readerFocused);
  }, [readerFocused]);

  // Track initial page + start page_read timer on mount
  useEffect(() => {
    trackPageChange(openedPage); // @ai
    readerPresence.showPages([openedPage]);
    return () => {
      readerPresence.stop();
      // Session ended on unmount
      if (pageReadTimerRef.current) {
        clearTimeout(pageReadTimerRef.current);
      }
      analyticsService.trackMushafSessionEnded({
        pages_opened: pagesOpenedRef.current,
        pages_read: pagesReadRef.current,
        total_duration_ms: Date.now() - sessionStartRef.current,
      });
      qfAction('mushaf_closed', {pages_opened: pagesOpenedRef.current}); // @ai
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  // @ai-start
  // Page-edition decision 3 (stock-layout.md): an IndoPak page is shared as the
  // Madani page that holds most of it (no anchor), which every link opens.
  const handleSharePage = useCallback(() => {
    const sharedPage =
      pageEdition === 'madani'
        ? currentPage
        : convertPage(currentPage, pageEdition, 'madani').page;
    const url = mushafShareUrl(sharedPage, isDarkMode ? 'dark' : 'light');
    shareUrl(
      url,
      t('mushaf.shareMessage', {
        page: sharedPage,
        appName: branding.appName,
      }),
    );
  }, [currentPage, pageEdition, isDarkMode, t]);
  // @ai-end

  // @ai-start
  const openReadingSettingsSheet = useCallback(() => {
    showSheet('mushaf-layout', {payload: {context: 'mushaf'}});
  }, []);
  // @ai-end

  // iOS 26: configure Stack navigator header based on current mode
  useEffect(() => {
    if (!USE_GLASS) return;

    if (isImmersive || isSearchMode) {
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
                // @ai-start
                // Shrinks before it cuts: the box is narrow on a phone, and a
                // three-digit page pushed the rewayah off the end.
                adjustsFontSizeToFit
                minimumFontScale={0.75}
                // @ai-end
                numberOfLines={1}>
                {t('mushaf.headerMeta', {
                  page: currentPage,
                  juz: currentJuz, // @ai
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
    currentJuz, // @ai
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
  // `shownPages` are the pages on screen (both pages of a spread), which
  // the QF activity day tracker credits as read.
  const showPage = useCallback(
    (page: number, shownPages: readonly number[] = [page]) => {
      // @ai-start
      // A page turn drops the anchor kept from a switch of editions; a list
      // that remounts and reports the page it shows keeps it.
      setPosition(p =>
        p.page === page ? p : {page, edition: p.edition, anchor: null},
      );
      // @ai-end
      useMushafPlayerStore.setState({currentPage: page});
      trackPageChange(page);
      readerPresence.showPages(shownPages);
      const surahId = digitalKhattDataService.initialized
        ? digitalKhattDataService.getPageToSurah()[page]
        : undefined;
      if (surahId) {
        // @ai-start
        useMushafSettingsStore
          .getState()
          .updateActiveChain(surahId, page, pageEditionRef.current);
        // @ai-end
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
      showPage(
        spreadPageToShow(spread, currentPageRef.current, jumpTarget),
        spreadPages(spread),
      );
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
      useMushafSettingsStore
        .getState()
        .startNewChain(surahId, page, pageEditionRef.current);
    }
  }, []);
  // Opening the reader somewhere other than where reading stopped (a surah
  // from the Surahs tab, a bookmark, a link) is a jump like one made inside
  // the reader. It used to start no chain, so the first page shown simply
  // overwrote the active one: read Al-Baqarah to page 30, open Ya-Sin, and
  // page 30 was gone from Recent reads. A layout effect, so it runs before
  // the list can report its first page (which moves the active chain).
  useLayoutEffect(() => {
    startChainAt(openedPage);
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
  spreadsShownRef.current = showsSpreads && !isVertical; // @ai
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
      const onShownSpread =
        showsSpreads && sameSpread(page, currentPageRef.current);
      if (onShownSpread && page !== currentPageRef.current) {
        // The spread on screen is unchanged: keep crediting both its pages.
        showPage(page, spreadPages(spreads[pageToSpreadIndex(page)]));
      }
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
    [showsSpreads, showPage, pageToFlatListIndex, spreads],
  );
  // @ai-end

  const navigateToPage = useCallback(
    (targetPage: number) => {
      qfMark('jump'); // @ai
      // @ai-start
      // A page past either end (reciting the last word of the last page
      // asked for the page after it) made `scrollToIndex` throw and took the
      // whole app to its error screen. There is nowhere to go, so stay put.
      // @ai-end
      if (!isPage(targetPage, pageEditionRef.current)) return; // @ai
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
        // @ai-start
        useMushafSettingsStore
          .getState()
          .startNewChain(surahId, targetPage, pageEditionRef.current);
        // @ai-end
      }
      if (isVertical) {
        continuousListRef.current?.scrollToPage(targetPage);
      } else {
        jumpPagerTo(targetPage); // @ai
      }
    },
    [isVertical, mushafRenderer, jumpPagerTo, readingColors.text], // @ai
  );

  const navigateToPageAnimated = useCallback(
    (targetPage: number) => {
      if (!isPage(targetPage, pageEditionRef.current)) return; // @ai
      if (isVertical) {
        continuousListRef.current?.scrollToPage(targetPage, true);
      } else {
        flatListRef.current?.scrollToIndex({
          index: pageToFlatListIndex(targetPage),
          animated: true,
        });
      }
    },
    [isVertical, pageToFlatListIndex],
  );

  // In vertical mode, scroll to the exact verse during playback
  const navigateToVerseAnimated = useCallback((verseKey: string) => {
    continuousListRef.current?.scrollToVerse(verseKey, true);
  }, []);

  // Auto-page-turn during mushaf playback
  // @ai-start
  // Turns the audio makes are not the person's: no page-change action.
  const autoTurnToPage = useCallback(
    (page: number) => {
      qfMark('auto');
      navigateToPageAnimated(page);
    },
    [qfMark, navigateToPageAnimated],
  );
  // Every ayah during playback: only one on another page is a turn.
  const autoTurnToVerse = useCallback(
    (verseKey: string) => {
      qfPageChange.autoScrollToVerse(verseKey);
      navigateToVerseAnimated(verseKey);
    },
    [qfPageChange, navigateToVerseAnimated],
  );
  // @ai-end
  useMushafAutoPageTurn(
    currentPage,
    autoTurnToPage, // @ai
    isVertical ? autoTurnToVerse : undefined, // @ai
  );

  const navigateToSurah = useCallback(
    (surahId: number) => {
      qfMark('jump'); // @ai
      setIsSearchMode(false);
      const targetPage = surahStartPages[surahId];
      // @ai-start
      if (targetPage) {
        setAskedSurah({
          surahId,
          page: targetPage,
          edition: pageEditionRef.current,
        });
      }
      // @ai-end
      if (isVertical) {
        // A jump, as in page mode (navigateToPage): the place being read
        // keeps its own Recent reads chip. @ai
        if (targetPage) startChainAt(targetPage); // @ai
        continuousListRef.current?.scrollToSurah(surahId);
      } else if (targetPage) {
        navigateToPage(targetPage);
      }
    },
    [isVertical, surahStartPages, navigateToPage, startChainAt], // @ai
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
      qfMark('jump'); // @ai
      const target = verseNavigationTarget(verseKey, rewayah);
      if (isVertical) {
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
    const {targetPage, targetVerseKey, targetEdition, clear} =
      useMushafNavigationStore.getState();
    const {targetSurahId} = useMushafNavigationStore.getState(); // @ai
    if (!targetPage) return;
    clear();
    // A page of the other page edition is converted to the one shown, by its
    // verse when it names one; a request with no edition is a Madani page
    // (page-edition decision 1, stock-layout.md). Within one edition the page
    // is as asked.
    const from = targetEdition ?? 'madani';
    const page =
      from === pageEditionRef.current
        ? targetPage
        : convertPage(
            targetPage,
            from,
            pageEditionRef.current,
            hafsKeyOf(targetVerseKey),
          ).page;
    // To the verse itself: the vertical views scroll to its row instead of
    // the top of its page, and it is selected and flashed as any jump is.
    if (targetVerseKey) navigateToVerse(targetVerseKey, page);
    else navigateToPage(page);
    // A surah link names its surah, as at mount. @ai
    if (targetSurahId) {
      setAskedSurah({
        surahId: targetSurahId,
        page,
        edition: pageEditionRef.current,
      });
    }
  }, [navRequestId, navigateToPage, navigateToVerse]);
  // @ai-end

  const resumeChain = useCallback(
    (index: number, page: number) => {
      if (!isPage(page, pageEditionRef.current)) return; // @ai
      qfMark('jump'); // @ai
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

  // Vertical mode callbacks — update the same state as horizontal FlatList
  const handleContinuousPageChange = useCallback(
    (page: number) => {
      // Last-read is saved by the effect on `currentPage`, with its surah. @ai
      if (page !== currentPage) {
        // @ai-start
        // A page turn drops the kept anchor, as in showPage.
        setPosition(p =>
          p.page === page ? p : {page, edition: p.edition, anchor: null},
        );
        // @ai-end
        useMushafPlayerStore.setState({currentPage: page});
        trackPageChange(page);
        readerPresence.showPages([page]);
        const surahId = pageToSurah[page];
        if (surahId) {
          // @ai-start
          useMushafSettingsStore
            .getState()
            .updateActiveChain(surahId, page, pageEditionRef.current);
          // @ai-end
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
          pageCount={totalPages}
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
        {isVertical && viewMode === 'mushaf' ? (
          <ContinuousMushafView
            key={readerListKey('mushaf-scroll', metrics.screenWidth, pageEdition)} // @ai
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
            key={readerListKey('spreads', metrics.screenWidth, pageEdition)} // @ai
            ref={flatListRef}
            data={spreads}
            renderItem={renderSpreadItem}
            keyExtractor={spreadKeyExtractor}
            horizontal
            pagingEnabled
            showsHorizontalScrollIndicator={false}
            // @ai-start
            initialScrollIndex={Math.min(
              pageToSpreadIndex(currentPage),
              spreads.length - 1,
            )}
            // @ai-end
            getItemLayout={getHorizontalItemLayout}
            inverted={!isRTL}
            style={appLayoutDirection}
            onViewableItemsChanged={onViewableItemsChanged}
            viewabilityConfig={viewabilityConfig}
            windowSize={3}
            maxToRenderPerBatch={2}
            initialNumToRender={1}
            decelerationRate="fast"
          />
        ) : (
          <FlatList
            key={readerListKey('pages', metrics.screenWidth, pageEdition)} // @ai
            ref={flatListRef}
            data={pages}
            renderItem={renderPageItem}
            keyExtractor={pageKeyExtractor}
            horizontal
            pagingEnabled
            showsHorizontalScrollIndicator={false}
            initialScrollIndex={Math.min(currentPage - 1, totalPages - 1)} // @ai
            getItemLayout={getHorizontalItemLayout}
            inverted={!isRTL}
            style={appLayoutDirection}
            onViewableItemsChanged={onViewableItemsChanged}
            viewabilityConfig={viewabilityConfig}
            windowSize={3}
            maxToRenderPerBatch={2}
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
                        juz: currentJuz, // @ai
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

          {/* Non-intrusive Cloud OTA recitation model update banner (only shown when a newer compatible model is ready and recitation is idle) */}
          <Animated.View
            style={[
              styles.modelUpdateBannerLayer,
              overlayAnimatedStyle,
              {
                bottom:
                  (USE_GLASS ? insets.bottom + moderateScale(66) : insets.bottom + moderateScale(78)),
                left: Math.max(insets.left, moderateScale(16)),
                right: Math.max(insets.right, moderateScale(16)),
              },
            ]}
            pointerEvents={isImmersive ? 'none' : 'box-none'}>
            <RecitationModelUpdateBanner />
          </Animated.View>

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
}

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
  modelUpdateBannerLayer: {
    position: 'absolute',
    zIndex: 11,
  },
  // @ai-end
});
