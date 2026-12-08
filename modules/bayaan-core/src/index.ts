import React from 'react';
import {Platform, type ViewProps} from 'react-native';
import {
  requireOptionalNativeModule,
  requireNativeViewManager,
  type EventSubscription,
} from 'expo-modules-core';

// ============================================================================
// Types
// ============================================================================

export type BayaanMushafScript =
  | 'madani_1421'
  | 'madani_1405'
  | 'madani_1441'
  | 'indopak';

export function resolveRustMushafScript(
  mushafRenderer?: string | null,
  uthmaniFont?: string | null,
): BayaanMushafScript {
  if (mushafRenderer === 'dk_indopak') return 'indopak';
  if (mushafRenderer === 'dk_v1') return 'madani_1405';
  if (mushafRenderer === 'dk_v2') return 'madani_1421';
  return uthmaniFont === 'v1' ? 'madani_1405' : 'madani_1421';
}

export type BayaanArabicTextWeight = 'normal' | 'medium' | 'bold';

export type TilawaWordStatus =
  | 'pending'
  | 'current'
  | 'revealed'
  | 'mistake'
  | 'skipped';

export interface BayaanWarmupResult {
  ready: boolean;
  rustVersion: string;
  sqliteVersion: string;
  fontsLoaded: number;
  hasSearch: boolean;
  hasMushaf: boolean;
  warmedPages?: number[];
  elapsedMs?: number;
}

export interface RustQuranSearchHit {
  verseKey: string;
  surah: number;
  ayah: number;
  pageNumber: number;
  arabicText: string;
  translationText: string;
  score: number;
  matchType: 'arabic' | 'translation';
}

export interface RustQuranRoot {
  id: number;
  root: string;
  words: number;
  ayahs: number;
}

export interface RustQuranRootLemmaRow {
  id: number;
  rootId: number;
  lemma: string | null;
  words: number;
  ayahs: number;
  postings: string;
}

export interface RustQuranTextSearchResult {
  kind: 'phrase' | 'allWords';
  hits: Array<{
    verseIndex: number;
    verseKey: string;
    score: number;
    matches: Array<{position: number; length: number}>;
  }>;
  ayahCount: number;
  occurrenceCount: number;
  elapsedMs: number;
}

export interface RustNavigationResult {
  kind: 'verse' | 'page' | 'surah' | 'juz' | 'hizb';
  surah?: number;
  ayah?: number;
  pageNumber: number;
  juz?: number;
  hizb?: number;
  verseKey?: string;
}

export interface TilawaArtifactStatus {
  id: string;
  displayName: string;
  fileName: string;
  status: 'notDownloaded' | 'downloading' | 'verifying' | 'ready' | 'error';
  bytesDownloaded: number;
  totalBytes: number;
  fraction: number;
  isRequired: boolean;
  errorMessage?: string;
}

export interface TilawaModelStatus {
  isCoreReady: boolean;
  isJudgeReady: boolean;
  isDownloading: boolean;
  activeArtifact?: string;
  overallFraction: number;
  installedBytes: number;
  coreTotalBytes: number;
  fullTotalBytes: number;
  isOrtAvailable: boolean;
  artifacts: TilawaArtifactStatus[];
  error?: string;
}

export interface TilawaStartSessionResult {
  started: boolean;
  pageNumber: number;
  totalWords: number;
  fromVerse?: string;
  toVerse?: string;
  error?: string;
}

export interface NativeV1LoadResult {
  loaded: boolean;
  loadMs?: number;
  judgeLoaded?: boolean;
  wordCounts?: Record<string, number>;
  error?: string;
}

export interface NativeV1WordUpdate {
  surah: number;
  ayah: number;
  wordInAyah: number;
  status: TilawaWordStatus;
}

export interface NativeV1FeedResult {
  updates: NativeV1WordUpdate[];
  ortMs: number;
}

export interface TilawaStateEvent {
  phase:
    | 'idle'
    | 'starting'
    | 'listening'
    | 'completed'
    | 'permission_denied'
    | 'models_missing'
    | 'error';
  isListening: boolean;
  micLevel: number;
  isSpeech: boolean;
  pageNumber: number;
  revealedCount: number;
  totalWords: number;
  mistakeCount: number;
  currentVerseKey?: string;
  completedPage: boolean;
  error?: string;
}

export interface TilawaWordUpdatesEvent {
  pageNumber: number;
  wordStatuses: Record<string, TilawaWordStatus>;
  revealedCount: number;
  totalWords: number;
  mistakeCount: number;
  currentVerseKey?: string;
  completedPage: boolean;
}

export interface TapLineCharEvent {
  nativeEvent?: {
    lineIndex: number;
    charIndex: number;
  };
}

export interface WordGestureEvent {
  nativeEvent: {
    verseKey: string;
    surah: number;
    ayah: number;
    wordPosition: number;
    lineIndex: number;
    charIndex: number;
  };
}

export interface PageReadyEvent {
  nativeEvent: {
    pageNumber: number;
    cacheHit?: boolean;
  };
}

export interface PageChangedEvent {
  nativeEvent: {
    pageNumber: number;
  };
}

export interface PagerTapLineCharEvent {
  nativeEvent?: {
    pageNumber: number;
    lineIndex: number;
    charIndex: number;
  };
}

export interface PagerWordGestureEvent {
  nativeEvent: {
    pageNumber: number;
    verseKey: string;
    surah: number;
    ayah: number;
    wordPosition: number;
    lineIndex: number;
    charIndex: number;
  };
}

export interface BayaanMushafPagerViewProps extends ViewProps {
  initialPage: number;
  targetPage: number;
  scrollNonce: number;
  scrollAnimated: boolean;
  script?: BayaanMushafScript;
  rewayah?: string;
  darkMode?: boolean;
  tajweedEnabled?: boolean;
  arabicTextWeight?: BayaanArabicTextWeight;
  isBookLayout: boolean;
  symmetricEdges: boolean;
  centerShortPages: boolean;
  textColor: string;
  dividerColor: string;
  labelColor: string;
  borderColor: string;
  cardColor: string;
  bgColor: string;
  edgeStripOuterColor: string;
  edgeStripInnerColor: string;
  pageWidth: number;
  pageOffsetX: number;
  contentWidth: number;
  contentHeight: number;
  baseLineHeight: number;
  paddingHorizontal: number;
  paddingTop: number;
  safeAreaTop: number;
  labelTop: number;
  pageNumberBottom: number;
  pageLabelsJson: string;
  pageOverlaysJson: string;
  scrollDirection?: 'horizontal' | 'vertical';
  facingPages?: boolean;
  facingGap?: number;
  contentTopInset?: number;
  contentBottomInset?: number;
  onPageChanged?: (event: PageChangedEvent) => void;
  onTapEmpty?: (event: PagerTapLineCharEvent) => void;
  onVerseDragStart?: (event: PagerWordGestureEvent) => void;
  onVerseDragUpdate?: (event: PagerWordGestureEvent) => void;
  onVerseDragEnd?: (event: PagerWordGestureEvent) => void;
  onPageReady?: (event: PageReadyEvent) => void;
}

export interface BayaanQCFPageViewProps extends ViewProps {
  pageNumber: number;
  darkMode?: boolean;
  tajweedEnabled?: boolean;
  textColor: string;
  dividerColor: string;
  arabicTextWeight?: BayaanArabicTextWeight;
  contentWidth: number;
  contentHeight: number;
  contentMarginLeft: number;
  paddingTop: number;
  baseLineHeight: number;
  centerOpeningPages?: boolean;
  selectedVerseKeys?: string[];
  activePlayingVerseKey?: string | null;
  highlightsJson?: string;
  onTapEmpty?: () => void;
  onLongPressVerse?: (event: {
    nativeEvent: {
      surah: number;
      ayah: number;
      wordPosition: number;
      verseKey: string;
    };
  }) => void;
  onPageReady?: (event: PageReadyEvent) => void;
}

export interface BayaanReadingListViewProps extends ViewProps {
  scrollDirection?: 'horizontal' | 'vertical';
  initialPage: number;
  currentPage?: number;
  targetPage?: number;
  scrollNonce?: number;
  darkMode?: boolean;
  isBookLayout?: boolean;
  rewayah?: string;
  script?: BayaanMushafScript;
  selectedTranslationId?: string;
  showTranslation?: boolean;
  showTransliteration?: boolean;
  showWBW?: boolean;
  wbwShowTranslation?: boolean;
  wbwShowTransliteration?: boolean;
  arabicFontSize?: number;
  translationFontSize?: number;
  transliterationFontSize?: number;
  activePlayingVerseKey?: string | null;
  textColor: string;
  labelColor: string;
  borderColor: string;
  cardColor: string;
  bgColor: string;
  topInset?: number;
  bottomInset?: number;
  onPageChanged?: (event: {
    nativeEvent: {page: number; surah: number; ayah?: number; verseKey?: string};
  }) => void;
  onTapEmpty?: () => void;
  onOpenVerseActions?: (event: {
    nativeEvent: {
      surahNumber: number;
      ayahNumber: number;
      verseKey: string;
      verseKeys: string[];
    };
  }) => void;
}

export interface NativeReadingOptionEvent {
  type: string;
  value?: any;
}

export interface NativePlayerOptionEvent {
  type: string;
  [key: string]: any;
}

export interface NativeAudioStateEvent {
  type: string;
  playbackState?: string;
  surah?: number;
  ayah?: number;
  verseKey?: string;
  wordPosition?: number;
  inBasmala?: boolean;
  currentTimeMs?: number;
  durationMs?: number;
  error?: string;
}

export interface NativeRecitationSheetEvent {
  type: string;
  kind?: string;
  [key: string]: any;
}

export interface NativeTranslationsSettingsEvent {
  type:
    | 'selectTranslation'
    | 'selectTafseer'
    | 'downloadTranslation'
    | 'downloadTafseer'
    | 'deleteTranslation'
    | 'deleteTafseer'
    | 'dismissed';
  identifier?: string;
}

export interface NativeVerseActionEvent {
  type:
    | 'playSelection'
    | 'toggleBookmark'
    | 'setHighlight'
    | 'saveNote'
    | 'deleteNote'
    | 'navigateToVerse'
    | 'openTranslationsSettings'
    | 'dismissed';
  verseKey?: string;
  verseKeys?: string[];
  loop?: boolean;
  bookmarked?: boolean;
  color?: string;
  content?: string;
  page?: number;
  flashPositions?: number[];
}

export interface NativeMushafSearchActionEvent {
  type:
    | 'navigateToPage'
    | 'resumeChain'
    | 'navigateToSurah'
    | 'navigateToVerse'
    | 'clearRecentReads'
    | 'closed';
  page?: number;
  index?: number;
  surahId?: number;
  verseKey?: string;
  flashPositions?: number[];
}

export interface BayaanMushafPageViewProps extends ViewProps {
  pageNumber: number;
  script?: BayaanMushafScript;
  rewayah?: string;
  textColor: string;
  dividerColor: string;
  backgroundColorHex?: string;
  darkMode?: boolean;
  tajweedEnabled?: boolean;
  arabicTextWeight?: BayaanArabicTextWeight;
  /** Disable vertical centering of pages 1-2 (used by vertical continuous scroll mode). */
  disableShortPageCentering?: boolean;
  contentWidth: number;
  contentHeight: number;
  contentMarginLeft: number;
  paddingTop: number;
  paddingHorizontal: number;
  baseLineHeight?: number;
  selectedVerseKeys?: string[];
  activePlayingVerseKey?: string | null;
  activeWordPosition?: number;
  /** JSON-encoded map of verseKey -> CSS color string for user highlights & themes */
  highlightsJson?: string;
  /** JSON-encoded map of lineIndex -> { charIndex -> CSS color } for Rewayah foreground rules, Silah, exact Allah/Rabb char spans, hidden memorisation words, and live recitation mistake colors */
  lineCharColorsJson?: string;
  /** JSON-encoded map of lineIndex -> Array<{ start, end, color, style? }> for all unified SkiaLine highlight layers (diffs, themes, bookmarks, highlights, playback, basmala, selection, recitation, search flash) */
  lineHighlightsJson?: string;
  /** Backwards-compatible alias for layer -1 Rewayah diff background bands */
  wordBackgroundsJson?: string;
  /** JSON-encoded map of "surah:ayah:pos" -> TilawaWordStatus */
  recitationWordStatusesJson?: string;
  onTapEmpty?: (event: TapLineCharEvent) => void;
  onVerseDragStart?: (event: WordGestureEvent) => void;
  onVerseDragUpdate?: (event: WordGestureEvent) => void;
  onVerseDragEnd?: (event: WordGestureEvent) => void;
  onPageReady?: (event: PageReadyEvent) => void;
}

// ============================================================================
// Native Module & View Bridge
// ============================================================================

interface BayaanCoreNativeModule {
  isAvailable(): boolean;
  warmup(): Promise<BayaanWarmupResult>;
  warmupMushaf(
    pages: number[],
    script: string,
    rewayah: string,
    widthPx: number,
    fontSizePx: number,
    darkMode: boolean,
    tajweedEnabled: boolean,
  ): Promise<BayaanWarmupResult>;
  prefetchPages(
    pageNumber: number,
    script: string,
    rewayah: string,
    widthPx: number,
    fontSizePx: number,
    darkMode: boolean,
    tajweedEnabled: boolean,
  ): void;
  searchQuran(
    query: string,
    limit: number,
    offset: number,
  ): Promise<RustQuranSearchHit[]>;
  getQuranRoots(): Promise<RustQuranRoot[]>;
  searchQuranRootLemmas(rootId: number): Promise<RustQuranRootLemmaRow[]>;
  searchQuranTextStructured(
    query: string,
    limit: number,
  ): Promise<RustQuranTextSearchResult>;
  parseNavigation(
    input: string,
    script: string,
  ): Promise<RustNavigationResult | null>;
  tilawaGetStatus(): Promise<TilawaModelStatus>;
  tilawaDownloadModels(includeJudge: boolean): Promise<TilawaModelStatus>;
  tilawaCancelDownload(): void;
  tilawaDeleteModels(): Promise<TilawaModelStatus>;
  tilawaStartPageSession(
    pageNumber: number,
    script: string,
    rewayah: string,
  ): Promise<TilawaStartSessionResult>;
  tilawaStopSession(): Promise<void>;
  tilawaHoldSession(): void;
  tilawaReleaseSession(): void;
  tilawaSetMistakeHaptics(enabled: boolean): void;
  tilawaLoadNativeV1(
    modelPath: string,
    refPath: string,
    judgePath: string | null,
  ): Promise<NativeV1LoadResult>;
  tilawaStartNativeV1Range(
    fromSurah: number,
    fromAyah: number,
    toSurah: number,
    toAyah: number,
  ): Promise<{started: boolean; totalWords: number; error?: string}>;
  tilawaFeedNativeV1PcmBase64(pcmBase64: string): Promise<NativeV1FeedResult>;
  tilawaFinishNativeV1Range(): Promise<NativeV1WordUpdate[]>;
  tilawaUnloadNativeV1(): Promise<void>;
  presentNativeVerseActions(payload: Record<string, any>): void;
  dismissNativeVerseActions(): void;
  presentNativeMushafSearch(payload: Record<string, any>): void;
  dismissNativeMushafSearch(): void;
  presentNativeReadingOptions(payload: Record<string, any>): void;
  dismissNativeReadingOptions(): void;
  presentNativePlayerOptions(payload: Record<string, any>): void;
  dismissNativePlayerOptions(): void;
  nativeAudioStart(payload: Record<string, any>): void;
  nativeAudioPause(): void;
  nativeAudioResume(): void;
  nativeAudioStop(): void;
  nativeAudioSetRate(rate: number): void;
  nativeAudioNextVerse(): void;
  nativeAudioPreviousVerse(): void;
  shareMushafPageNative(page: number, isDarkMode: boolean): void;
  presentNativeRecitationSheet(kind: string, payload: Record<string, any>): void;
  updateNativeRecitationPractice(payload: Record<string, any>): void;
  updateNativeWhichAyah(payload: Record<string, any>): void;
  dismissNativeRecitationSheet(): void;
  presentNativeTranslationsSettings(payload: Record<string, any>): void;
  updateNativeTranslationsProgress(
    kind: string,
    id: string,
    progress: number,
    done: boolean,
    failed: boolean,
  ): void;
  dismissNativeTranslationsSettings(): void;
  presentNativeMushaf(payload: Record<string, any>): void;
  dismissNativeMushaf(): void;
  isNativeMushafPresented(): boolean;
  addListener(
    eventName: string,
    listener: (...args: any[]) => void,
  ): EventSubscription;
}

const NativeBayaanCore: BayaanCoreNativeModule | null =
  Platform.OS === 'ios'
    ? requireOptionalNativeModule<BayaanCoreNativeModule>('BayaanCore')
    : null;

let NativeMushafPageView: React.ComponentType<BayaanMushafPageViewProps> | null =
  null;
let NativeMushafPagerView: React.ComponentType<BayaanMushafPagerViewProps> | null =
  null;
let NativeQCFPageViewImpl: React.ComponentType<BayaanQCFPageViewProps> | null =
  null;
let NativeReadingListViewImpl: React.ComponentType<BayaanReadingListViewProps> | null =
  null;

if (Platform.OS === 'ios' && NativeBayaanCore) {
  try {
    NativeMushafPageView = requireNativeViewManager<BayaanMushafPageViewProps>(
      'BayaanCore',
    );
  } catch {
    NativeMushafPageView = null;
  }
  try {
    NativeMushafPagerView = requireNativeViewManager<BayaanMushafPagerViewProps>(
      'BayaanCore',
      'BayaanMushafPager',
    );
  } catch {
    NativeMushafPagerView = null;
  }
  try {
    NativeQCFPageViewImpl = requireNativeViewManager<BayaanQCFPageViewProps>(
      'BayaanCore',
      'BayaanQCFPage',
    );
  } catch {
    NativeQCFPageViewImpl = null;
  }
  try {
    NativeReadingListViewImpl =
      requireNativeViewManager<BayaanReadingListViewProps>(
        'BayaanCore',
        'BayaanReadingList',
      );
  } catch {
    NativeReadingListViewImpl = null;
  }
}

export const isBayaanCoreAvailable = (): boolean =>
  Boolean(NativeBayaanCore && NativeMushafPageView && NativeBayaanCore.isAvailable());

export const isBayaanNativePagerAvailable = (): boolean =>
  Boolean(isBayaanCoreAvailable() && NativeMushafPagerView);

export const isBayaanNativeQCFAvailable = (): boolean =>
  Boolean(isBayaanCoreAvailable() && NativeQCFPageViewImpl);

export const isBayaanNativeReadingListAvailable = (): boolean =>
  Boolean(isBayaanCoreAvailable() && NativeReadingListViewImpl);

export const BayaanMushafPageView = NativeMushafPageView;
export const BayaanMushafPagerView = NativeMushafPagerView;
export const BayaanQCFPageView = NativeQCFPageViewImpl;
export const BayaanReadingListView = NativeReadingListViewImpl;

export const BayaanCore = {
  isAvailable: isBayaanCoreAvailable,

  async warmup(): Promise<BayaanWarmupResult | null> {
    if (!NativeBayaanCore) return null;
    return NativeBayaanCore.warmup();
  },

  async warmupMushaf(
    pages: number[],
    script: BayaanMushafScript,
    rewayah: string,
    widthPx: number,
    fontSizePx: number,
    darkMode: boolean,
    tajweedEnabled: boolean,
  ): Promise<BayaanWarmupResult | null> {
    if (!NativeBayaanCore) return null;
    return NativeBayaanCore.warmupMushaf(
      pages,
      script,
      rewayah,
      widthPx,
      fontSizePx,
      darkMode,
      tajweedEnabled,
    );
  },

  prefetchPages(
    pageNumber: number,
    script: BayaanMushafScript,
    rewayah: string,
    widthPx: number,
    fontSizePx: number,
    darkMode: boolean,
    tajweedEnabled: boolean,
  ): void {
    if (!NativeBayaanCore) return;
    NativeBayaanCore.prefetchPages(
      pageNumber,
      script,
      rewayah,
      widthPx,
      fontSizePx,
      darkMode,
      tajweedEnabled,
    );
  },

  async searchQuran(
    query: string,
    limit = 40,
    offset = 0,
  ): Promise<RustQuranSearchHit[]> {
    if (!NativeBayaanCore) return [];
    return NativeBayaanCore.searchQuran(query, limit, offset);
  },

  async getQuranRoots(): Promise<RustQuranRoot[]> {
    if (!NativeBayaanCore) return [];
    return NativeBayaanCore.getQuranRoots();
  },

  async searchQuranRootLemmas(rootId: number): Promise<RustQuranRootLemmaRow[]> {
    if (!NativeBayaanCore) return [];
    return NativeBayaanCore.searchQuranRootLemmas(rootId);
  },

  async searchQuranTextStructured(
    query: string,
    limit = 6236,
  ): Promise<RustQuranTextSearchResult> {
    if (!NativeBayaanCore) {
      return {
        kind: 'phrase',
        hits: [],
        ayahCount: 0,
        occurrenceCount: 0,
        elapsedMs: 0,
      };
    }
    return NativeBayaanCore.searchQuranTextStructured(query, limit);
  },

  async parseNavigation(
    input: string,
    script: BayaanMushafScript = 'madani_1421',
  ): Promise<RustNavigationResult | null> {
    if (!NativeBayaanCore) return null;
    return NativeBayaanCore.parseNavigation(input, script);
  },

  async tilawaGetStatus(): Promise<TilawaModelStatus | null> {
    if (!NativeBayaanCore) return null;
    return NativeBayaanCore.tilawaGetStatus();
  },

  async tilawaDownloadModels(
    includeJudge = false,
  ): Promise<TilawaModelStatus | null> {
    if (!NativeBayaanCore) return null;
    return NativeBayaanCore.tilawaDownloadModels(includeJudge);
  },

  tilawaCancelDownload(): void {
    NativeBayaanCore?.tilawaCancelDownload();
  },

  async tilawaDeleteModels(): Promise<TilawaModelStatus | null> {
    if (!NativeBayaanCore) return null;
    return NativeBayaanCore.tilawaDeleteModels();
  },

  async tilawaStartPageSession(
    pageNumber: number,
    script: BayaanMushafScript = 'madani_1421',
    rewayah = 'hafs',
  ): Promise<TilawaStartSessionResult> {
    if (!NativeBayaanCore) {
      return {
        started: false,
        pageNumber,
        totalWords: 0,
        error: 'Native BayaanCore module unavailable on this platform.',
      };
    }
    return NativeBayaanCore.tilawaStartPageSession(pageNumber, script, rewayah);
  },

  async tilawaStopSession(): Promise<void> {
    if (!NativeBayaanCore) return;
    await NativeBayaanCore.tilawaStopSession();
  },

  tilawaHoldSession(): void {
    NativeBayaanCore?.tilawaHoldSession();
  },

  tilawaReleaseSession(): void {
    NativeBayaanCore?.tilawaReleaseSession();
  },

  tilawaSetMistakeHaptics(enabled: boolean): void {
    NativeBayaanCore?.tilawaSetMistakeHaptics(enabled);
  },

  async tilawaLoadNativeV1(
    modelPath: string,
    refPath: string,
    judgePath: string | null = null,
  ): Promise<NativeV1LoadResult> {
    if (!NativeBayaanCore) {
      return {loaded: false, error: 'Native BayaanCore unavailable'};
    }
    return NativeBayaanCore.tilawaLoadNativeV1(modelPath, refPath, judgePath);
  },

  async tilawaStartNativeV1Range(
    fromSurah: number,
    fromAyah: number,
    toSurah: number,
    toAyah: number,
  ): Promise<{started: boolean; totalWords: number; error?: string}> {
    if (!NativeBayaanCore) return {started: false, totalWords: 0};
    return NativeBayaanCore.tilawaStartNativeV1Range(
      fromSurah,
      fromAyah,
      toSurah,
      toAyah,
    );
  },

  async tilawaFeedNativeV1PcmBase64(
    pcmBase64: string,
  ): Promise<NativeV1FeedResult> {
    if (!NativeBayaanCore) return {updates: [], ortMs: 0};
    return NativeBayaanCore.tilawaFeedNativeV1PcmBase64(pcmBase64);
  },

  async tilawaFinishNativeV1Range(): Promise<NativeV1WordUpdate[]> {
    if (!NativeBayaanCore) return [];
    return NativeBayaanCore.tilawaFinishNativeV1Range();
  },

  async tilawaUnloadNativeV1(): Promise<void> {
    if (!NativeBayaanCore) return;
    await NativeBayaanCore.tilawaUnloadNativeV1();
  },

  addTilawaStateListener(
    listener: (event: TilawaStateEvent) => void,
  ): EventSubscription | null {
    if (!NativeBayaanCore) return null;
    return NativeBayaanCore.addListener('onTilawaStateChange', listener);
  },

  addTilawaWordUpdatesListener(
    listener: (event: TilawaWordUpdatesEvent) => void,
  ): EventSubscription | null {
    if (!NativeBayaanCore) return null;
    return NativeBayaanCore.addListener('onTilawaWordUpdates', listener);
  },

  addTilawaDownloadProgressListener(
    listener: (event: TilawaModelStatus) => void,
  ): EventSubscription | null {
    if (!NativeBayaanCore) return null;
    return NativeBayaanCore.addListener('onTilawaDownloadProgress', listener);
  },

  presentNativeVerseActions(payload: Record<string, any>): void {
    NativeBayaanCore?.presentNativeVerseActions(payload);
  },

  dismissNativeVerseActions(): void {
    NativeBayaanCore?.dismissNativeVerseActions();
  },

  addNativeVerseActionListener(
    listener: (event: NativeVerseActionEvent) => void,
  ): EventSubscription | null {
    if (!NativeBayaanCore) return null;
    return NativeBayaanCore.addListener('onNativeVerseAction', listener);
  },

  presentNativeMushafSearch(payload: Record<string, any>): void {
    NativeBayaanCore?.presentNativeMushafSearch(payload);
  },

  dismissNativeMushafSearch(): void {
    NativeBayaanCore?.dismissNativeMushafSearch();
  },

  addNativeMushafSearchListener(
    listener: (event: NativeMushafSearchActionEvent) => void,
  ): EventSubscription | null {
    if (!NativeBayaanCore) return null;
    return NativeBayaanCore.addListener('onNativeMushafSearchAction', listener);
  },

  presentNativeReadingOptions(payload: Record<string, any>): void {
    NativeBayaanCore?.presentNativeReadingOptions(payload);
  },

  dismissNativeReadingOptions(): void {
    NativeBayaanCore?.dismissNativeReadingOptions();
  },

  addNativeReadingOptionListener(
    listener: (event: NativeReadingOptionEvent) => void,
  ): EventSubscription | null {
    if (!NativeBayaanCore) return null;
    return NativeBayaanCore.addListener('onNativeReadingOptionEvent', listener);
  },

  presentNativePlayerOptions(payload: Record<string, any>): void {
    NativeBayaanCore?.presentNativePlayerOptions(payload);
  },

  dismissNativePlayerOptions(): void {
    NativeBayaanCore?.dismissNativePlayerOptions();
  },

  addNativePlayerOptionListener(
    listener: (event: NativePlayerOptionEvent) => void,
  ): EventSubscription | null {
    if (!NativeBayaanCore) return null;
    return NativeBayaanCore.addListener('onNativePlayerOptionEvent', listener);
  },

  nativeAudioStart(payload: Record<string, any>): void {
    NativeBayaanCore?.nativeAudioStart(payload);
  },

  nativeAudioPause(): void {
    NativeBayaanCore?.nativeAudioPause();
  },

  nativeAudioResume(): void {
    NativeBayaanCore?.nativeAudioResume();
  },

  nativeAudioStop(): void {
    NativeBayaanCore?.nativeAudioStop();
  },

  nativeAudioSetRate(rate: number): void {
    NativeBayaanCore?.nativeAudioSetRate(rate);
  },

  nativeAudioNextVerse(): void {
    NativeBayaanCore?.nativeAudioNextVerse();
  },

  nativeAudioPreviousVerse(): void {
    NativeBayaanCore?.nativeAudioPreviousVerse();
  },

  addNativeAudioStateListener(
    listener: (event: NativeAudioStateEvent) => void,
  ): EventSubscription | null {
    if (!NativeBayaanCore) return null;
    return NativeBayaanCore.addListener('onNativeAudioStateEvent', listener);
  },

  shareMushafPageNative(page: number, isDarkMode: boolean): void {
    NativeBayaanCore?.shareMushafPageNative(page, isDarkMode);
  },

  presentNativeRecitationSheet(
    kind: string,
    payload: Record<string, any>,
  ): void {
    NativeBayaanCore?.presentNativeRecitationSheet(kind, payload);
  },

  updateNativeRecitationPractice(payload: Record<string, any>): void {
    NativeBayaanCore?.updateNativeRecitationPractice(payload);
  },

  updateNativeWhichAyah(payload: Record<string, any>): void {
    NativeBayaanCore?.updateNativeWhichAyah(payload);
  },

  dismissNativeRecitationSheet(): void {
    NativeBayaanCore?.dismissNativeRecitationSheet();
  },

  addNativeRecitationSheetListener(
    listener: (event: NativeRecitationSheetEvent) => void,
  ): EventSubscription | null {
    if (!NativeBayaanCore) return null;
    return NativeBayaanCore.addListener(
      'onNativeRecitationSheetEvent',
      listener,
    );
  },

  presentNativeTranslationsSettings(payload: Record<string, any>): void {
    NativeBayaanCore?.presentNativeTranslationsSettings(payload);
  },

  updateNativeTranslationsProgress(
    kind: 'translation' | 'tafseer',
    id: string,
    progress: number,
    done: boolean,
    failed: boolean,
  ): void {
    NativeBayaanCore?.updateNativeTranslationsProgress(
      kind,
      id,
      progress,
      done,
      failed,
    );
  },

  dismissNativeTranslationsSettings(): void {
    NativeBayaanCore?.dismissNativeTranslationsSettings();
  },

  addNativeTranslationsSettingsListener(
    listener: (event: NativeTranslationsSettingsEvent) => void,
  ): EventSubscription | null {
    if (!NativeBayaanCore) return null;
    return NativeBayaanCore.addListener(
      'onNativeTranslationsSettingsEvent',
      listener,
    );
  },

  presentNativeMushaf(payload: Record<string, any>): void {
    NativeBayaanCore?.presentNativeMushaf(payload);
  },

  dismissNativeMushaf(): void {
    NativeBayaanCore?.dismissNativeMushaf();
  },

  isNativeMushafPresented(): boolean {
    if (!NativeBayaanCore) return false;
    return NativeBayaanCore.isNativeMushafPresented();
  },

  addNativeMushafClosedListener(
    listener: (event: {lastPage?: number; lastSurahId?: number}) => void,
  ): EventSubscription | null {
    if (!NativeBayaanCore) return null;
    return NativeBayaanCore.addListener('onNativeMushafClosed', listener);
  },
};

export default BayaanCore;
