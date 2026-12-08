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

if (Platform.OS === 'ios' && NativeBayaanCore) {
  try {
    NativeMushafPageView = requireNativeViewManager<BayaanMushafPageViewProps>(
      'BayaanCore',
    );
  } catch {
    NativeMushafPageView = null;
  }
}

export const isBayaanCoreAvailable = (): boolean =>
  Boolean(NativeBayaanCore && NativeMushafPageView && NativeBayaanCore.isAvailable());

export const BayaanMushafPageView = NativeMushafPageView;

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
};

export default BayaanCore;
