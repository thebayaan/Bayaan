import {Platform} from 'react-native';
import {router} from 'expo-router';
import {
  BayaanCore,
  isBayaanCoreAvailable,
  resolveRustMushafScript,
  type NativeAudioStateEvent,
  type NativeMushafSearchActionEvent,
  type NativePlayerOptionEvent,
  type NativeReadingOptionEvent,
  type NativeRecitationSheetEvent,
  type NativeTranslationsSettingsEvent,
  type NativeVerseActionEvent,
} from '@/modules/bayaan-core';
import type {SheetProps} from 'react-native-actions-sheet';
import {SURAHS} from '@/data/surahData';
import {RECITERS} from '@/data/reciterData';
import {AVAILABLE_TRANSLATIONS} from '@/data/availableTranslations';
import {AVAILABLE_TAFASEER} from '@/data/availableTafaseer';
import {RECITATION_DOWNLOAD_MB} from '@/constants/recitation';
import {getSurahDisplayName, localizeDigits} from '@/i18n/format';
import {getTranslationName} from '@/utils/translationLookup';
import {useThemeStore} from '@/store/themeStore';
import {
  useMushafSettingsStore,
  type MushafAllahNameHighlightColor,
  type MushafArabicTextWeight,
  type MushafRenderer,
} from '@/store/mushafSettingsStore';
import {useVerseAnnotationsStore} from '@/store/verseAnnotationsStore';
import {useMushafVerseSelectionStore} from '@/store/mushafVerseSelectionStore';
import {useVerseSelectionStore} from '@/store/verseSelectionStore';
import {useMushafPlayerStore} from '@/store/mushafPlayerStore';
import {useMushafNavigationStore} from '@/store/mushafNavigationStore';
import {useMushafWordFlashStore} from '@/store/mushafWordFlashStore';
import {useTranslationStore} from '@/store/translationStore';
import {useTafseerStore} from '@/store/tafseerStore';
import {useFavoriteRecitersStore} from '@/store/favoriteRecitersStore';
import {useReciterStore} from '@/store/reciterStore';
import {usePracticeStore} from '@/store/practiceStore';
import {useAyahIdentifyStore} from '@/store/ayahIdentifyStore';
import {usePlayerStore} from '@/services/player/store/playerStore';
import {digitalKhattDataService} from '@/services/mushaf/DigitalKhattDataService';
import {mushafVerseMapService} from '@/services/mushaf/MushafVerseMapService';
import {verseAnnotationService} from '@/services/verse-annotations/VerseAnnotationService';
import {
  chooseMushafRenderer,
  chooseMushafRewayah,
} from '@/components/sheets/rewayahSelection';
import {
  dismissRecitationMark,
  holdRecitationTracking,
  releaseRecitationTracking,
} from '@/services/recitation/RecitationTrackingService';
import {recitationLogDatabase} from '@/services/recitation/RecitationLogDatabase';
import {
  startPractice,
  stopPractice,
} from '@/services/recitation/practice/PracticeService';
import {
  startAyahIdentify,
  stopAyahIdentify,
} from '@/services/recitation/identify/AyahIdentifyService';
import {recitationModelNeedsDownload} from '@/services/recitation/engineHost';
import type {WordMark} from '@/services/recitation/wordMarks';
import type {RecitationSummary} from '@/store/recitationTrackingStore';
import type {PracticeTarget} from '@/services/recitation/practice/types';
import type {ShownFlag} from '@/services/recitation/flags';
import {showSheet} from '@/components/sheets/sheetControl';
import type {HighlightColor} from '@/types/verse-annotations';
import type {RewayahId} from '@/services/rewayah/RewayahIdentity';

type VerseActionsPayload = NonNullable<SheetProps<'verse-actions'>['payload']>;

let verseActionSubInstalled = false;
let lastActiveRewayah: RewayahId = 'hafs';

export function isNativeSwiftUISheetsEnabled(): boolean {
  if (Platform.OS !== 'ios') return false;
  if (typeof process !== 'undefined' && process.env?.JEST_WORKER_ID) {
    return false;
  }
  return isBayaanCoreAvailable();
}

function parseVerseKeyNumbers(vk: string): [number, number] {
  const [s, a] = vk.split(':').map(Number);
  return [s || 1, a || 1];
}

function ensureVerseActionListener(): void {
  if (verseActionSubInstalled) return;
  const sub = BayaanCore.addNativeVerseActionListener(
    (event: NativeVerseActionEvent) => {
      void handleNativeVerseAction(event);
    },
  );
  if (sub) {
    verseActionSubInstalled = true;
  }
}

async function handleNativeVerseAction(
  event: NativeVerseActionEvent,
): Promise<void> {
  const keys =
    event.verseKeys && event.verseKeys.length > 0
      ? event.verseKeys
      : event.verseKey
        ? [event.verseKey]
        : [];
  const firstKey = keys[0] ?? '1:1';
  const lastKey = keys[keys.length - 1] ?? firstKey;
  const rewayah = lastActiveRewayah;

  switch (event.type) {
    case 'dismissed': {
      useVerseSelectionStore.getState().clearSelection();
      useMushafVerseSelectionStore.getState().clearSelection();
      break;
    }

    case 'toggleBookmark': {
      const store = useVerseAnnotationsStore.getState();
      const shouldBookmark = Boolean(event.bookmarked);
      await verseAnnotationService.initialize();
      for (const vk of keys) {
        const [s, a] = parseVerseKeyNumbers(vk);
        if (shouldBookmark) {
          await verseAnnotationService.addBookmark(vk, s, a, rewayah);
          store.addBookmark(vk, rewayah);
        } else {
          await verseAnnotationService.removeBookmark(vk);
          store.removeBookmark(vk);
        }
      }
      break;
    }

    case 'setHighlight': {
      const store = useVerseAnnotationsStore.getState();
      const color = (event.color || '') as HighlightColor | '';
      await verseAnnotationService.initialize();
      for (const vk of keys) {
        const [s, a] = parseVerseKeyNumbers(vk);
        if (color) {
          await verseAnnotationService.upsertHighlight(vk, s, a, color, rewayah);
          store.setHighlight(vk, color, rewayah);
        } else {
          await verseAnnotationService.removeHighlight(vk);
          store.removeHighlight(vk);
        }
      }
      break;
    }

    case 'saveNote': {
      const content = event.content?.trim() ?? '';
      if (!content) break;
      const [s, a] = parseVerseKeyNumbers(firstKey);
      await verseAnnotationService.initialize();
      const existing = await verseAnnotationService.getNotesForVerse(firstKey);
      if (existing.length > 0) {
        await verseAnnotationService.updateNote(existing[0].id, content);
      } else {
        await verseAnnotationService.addNote(
          firstKey,
          s,
          a,
          content,
          keys.length > 1 ? keys : undefined,
          rewayah,
        );
      }
      useVerseAnnotationsStore.getState().addNote(firstKey, rewayah);
      break;
    }

    case 'deleteNote': {
      await verseAnnotationService.initialize();
      const existing = await verseAnnotationService.getNotesForVerse(firstKey);
      for (const row of existing) {
        await verseAnnotationService.deleteNoteById(row.id);
      }
      useVerseAnnotationsStore.getState().removeNote(firstKey);
      break;
    }

    case 'playSelection': {
      const [startS, startA] = parseVerseKeyNumbers(firstKey);
      const [endS, endA] = parseVerseKeyNumbers(lastKey);
      const mushafStore = useMushafPlayerStore.getState();
      const page =
        (digitalKhattDataService.initialized
          ? digitalKhattDataService.getPageForVerse(firstKey)
          : 0) ||
        mushafStore.currentPage ||
        1;

      if (!mushafStore.rewayatId) {
        useMushafPlayerStore.setState({
          currentPage: page,
          pendingStartVerseKey: firstKey,
        });
        if (isNativeSwiftUISheetsEnabled()) {
          void showNativePlayerOptions(page);
        } else {
          void showSheet('mushaf-player-options', {
            payload: {currentPage: page},
          });
        }
        break;
      }

      mushafStore.stop();
      if (event.loop) {
        mushafStore.setRange(
          {surah: startS, ayah: startA},
          {surah: endS, ayah: endA},
        );
        mushafStore.setVerseRepeatCount(firstKey !== lastKey ? 1 : 0);
        mushafStore.setRangeRepeatCount(0);
      } else {
        const surahInfo = SURAHS.find(s => s.id === startS);
        const lastAyah = surahInfo?.verses_count ?? endA;
        mushafStore.setRange(
          {surah: startS, ayah: startA},
          {surah: startS, ayah: lastAyah},
        );
        mushafStore.setVerseRepeatCount(1);
        mushafStore.setRangeRepeatCount(1);
      }
      if (isNativeSwiftUISheetsEnabled()) {
        startNativeMushafAudioFromStore(page, firstKey);
      } else {
        mushafStore.startPlayback(page, firstKey);
      }
      break;
    }

    case 'navigateToVerse': {
      const vk = event.verseKey;
      const page = event.page ?? 1;
      if (!vk) break;
      useVerseSelectionStore.getState().clearSelection();
      useMushafVerseSelectionStore.getState().clearSelection();
      if (event.flashPositions && event.flashPositions.length > 0) {
        useMushafWordFlashStore.getState().show(vk, event.flashPositions);
      }
      useMushafNavigationStore.getState().navigateTo({page, verseKey: vk});
      break;
    }

    case 'openTranslationsSettings': {
      if (isNativeSwiftUISheetsEnabled()) {
        setTimeout(() => {
          void showNativeTranslationsSettings('translations');
        }, 180);
      } else {
        usePlayerStore.getState().setSheetMode('hidden');
        setTimeout(() => {
          router.push('/translations');
        }, 250);
      }
      break;
    }
  }
}

export async function showNativeVerseActions(
  payload: VerseActionsPayload,
): Promise<void> {
  ensureVerseActionListener();

  const theme = useThemeStore.getState().theme;
  const settings = useMushafSettingsStore.getState();
  const annotations = useVerseAnnotationsStore.getState();

  const rawKeys =
    payload.verseKeys && payload.verseKeys.length > 0
      ? payload.verseKeys
      : payload.verseKey
        ? [payload.verseKey]
        : [`${payload.surahNumber}:${payload.ayahNumber}`];
  const firstKey = rawKeys[0] ?? '1:1';
  const [sNum, aNum] = parseVerseKeyNumbers(firstKey);
  const rewayah = (payload.rewayah ?? settings.rewayah ?? 'hafs') as RewayahId;
  lastActiveRewayah = rewayah;

  const surahObj = SURAHS[sNum - 1];
  const surahName = surahObj ? getSurahDisplayName(surahObj) : `Surah ${sNum}`;

  const lastKey = rawKeys[rawKeys.length - 1] ?? firstKey;
  const [, lastAyah] = parseVerseKeyNumbers(lastKey);
  const verseRefText =
    rawKeys.length > 1 ? `${sNum}:${aNum}–${lastAyah}` : `${sNum}:${aNum}`;

  const isBookmarked = rawKeys.every(k => annotations.bookmarkedVerseKeys.has(k));
  const highlightColor = annotations.highlights[firstKey] ?? '';

  let existingNote = '';
  try {
    await verseAnnotationService.initialize();
    const notes = await verseAnnotationService.getNotesForVerse(firstKey);
    if (notes.length > 0) existingNote = notes[0].content;
  } catch {
    // Non-fatal
  }

  const initialWordKey = payload.word
    ? `${payload.word.verseKey}:${payload.word.position}`
    : undefined;

  const script = resolveRustMushafScript(
    settings.mushafRenderer,
    settings.uthmaniFont,
  );

  BayaanCore.presentNativeVerseActions({
    verseKey: firstKey,
    surahNumber: sNum,
    ayahNumber: aNum,
    verseKeys: rawKeys,
    surahName,
    verseRefText,
    rewayah,
    initialScreen: payload.initialScreen ?? null,
    initialWordKey: initialWordKey ?? null,
    wordStudyOnly: Boolean(payload.wordStudyOnly),
    isBookmarked,
    highlightColor,
    existingNote,
    isDarkMode: theme.isDarkMode,
    textColor: theme.colors.text,
    textSecondary: theme.colors.textSecondary,
    textTertiary: theme.colors.textTertiary,
    borderColor: theme.colors.border,
    backgroundColor: theme.colors.background,
    cardColor: theme.colors.card,
    accentColor: theme.colors.primary,
    script,
    arabicFontSize: settings.arabicFontSize,
    wbwShowTranslation: settings.wbwShowTranslation,
    wbwShowTransliteration: settings.wbwShowTransliteration,
    selectedTranslationId: settings.selectedTranslationId,
  });
}

// MARK: - Pure Native SwiftUI Mushaf Search Bridge

export interface NativeSearchCallbacks {
  onNavigateToPage: (page: number) => void;
  onResumeChain: (index: number, page: number) => void;
  onNavigateToSurah: (surahId: number) => void;
  onNavigateToVerse: (verseKey: string, page: number) => void;
  onClose: () => void;
}

let activeSearchCallbacks: NativeSearchCallbacks | null = null;
let searchSubInstalled = false;

function ensureSearchListener(): void {
  if (searchSubInstalled) return;
  const sub = BayaanCore.addNativeMushafSearchListener(
    (event: NativeMushafSearchActionEvent) => {
      const cbs = activeSearchCallbacks;
      if (!cbs) return;
      switch (event.type) {
        case 'navigateToPage':
          if (typeof event.page === 'number') {
            cbs.onNavigateToPage(event.page);
          }
          break;
        case 'resumeChain':
          if (typeof event.index === 'number' && typeof event.page === 'number') {
            cbs.onResumeChain(event.index, event.page);
          }
          break;
        case 'navigateToSurah':
          if (typeof event.surahId === 'number') {
            cbs.onNavigateToSurah(event.surahId);
          }
          break;
        case 'navigateToVerse':
          if (event.verseKey && typeof event.page === 'number') {
            if (event.flashPositions && event.flashPositions.length > 0) {
              useMushafWordFlashStore
                .getState()
                .show(event.verseKey, event.flashPositions);
            }
            cbs.onNavigateToVerse(event.verseKey, event.page);
          }
          break;
        case 'clearRecentReads':
          useMushafSettingsStore.getState().clearRecentPages();
          break;
        case 'closed':
          cbs.onClose();
          break;
      }
    },
  );
  if (sub) {
    searchSubInstalled = true;
  }
}

export async function showNativeMushafSearch(opts: {
  autoFocus: boolean;
  surahStartPages: Record<number, number>;
  callbacks: NativeSearchCallbacks;
}): Promise<void> {
  ensureSearchListener();
  activeSearchCallbacks = opts.callbacks;

  const theme = useThemeStore.getState().theme;
  const settings = useMushafSettingsStore.getState();

  const recentReads = (settings.recentPages ?? []).map(r => {
    const surahObj = SURAHS[r.surahId - 1];
    return {
      surahId: r.surahId,
      surahName: surahObj ? getSurahDisplayName(surahObj) : `Surah ${r.surahId}`,
      page: r.page,
    };
  });

  let bookmarks: Array<{verseKey: string; surahName: string; page: number}> = [];
  try {
    await verseAnnotationService.initialize();
    const allBm = await verseAnnotationService.getAllBookmarks();
    bookmarks = allBm.slice(0, 20).map(b => {
      const surahObj = SURAHS[b.surahNumber - 1];
      const page = digitalKhattDataService.initialized
        ? digitalKhattDataService.getPageForVerse(b.verseKey) || 1
        : 1;
      return {
        verseKey: b.verseKey,
        surahName: surahObj
          ? getSurahDisplayName(surahObj)
          : `Surah ${b.surahNumber}`,
        page,
      };
    });
  } catch {
    // Non-fatal
  }

  const startPagesStrKeyed: Record<string, number> = {};
  for (const [k, v] of Object.entries(opts.surahStartPages)) {
    startPagesStrKeyed[String(k)] = v;
  }

  const script = resolveRustMushafScript(
    settings.mushafRenderer,
    settings.uthmaniFont,
  );

  BayaanCore.presentNativeMushafSearch({
    autoFocus: opts.autoFocus,
    isDarkMode: theme.isDarkMode,
    textColor: theme.colors.text,
    textSecondary: theme.colors.textSecondary,
    textTertiary: theme.colors.textTertiary,
    borderColor: theme.colors.border,
    backgroundColor: theme.colors.background,
    cardColor: theme.colors.card,
    accentColor: theme.colors.primary,
    script,
    rewayah: settings.rewayah,
    selectedTranslationId: settings.selectedTranslationId,
    recentReads,
    bookmarks,
    surahStartPages: startPagesStrKeyed,
  });
}

// ============================================================================
// 1. Pure Native SwiftUI Reading Options / Layout Sheet (`mushaf-layout`)
// ============================================================================

let readingOptionsSubInstalled = false;

function ensureReadingOptionsListener(): void {
  if (readingOptionsSubInstalled) return;
  const sub = BayaanCore.addNativeReadingOptionListener(
    (event: NativeReadingOptionEvent) => {
      const settings = useMushafSettingsStore.getState();
      switch (event.type) {
        case 'setViewMode':
          if (event.value === 'mushaf' || event.value === 'list') {
            settings.setViewMode(event.value);
          }
          break;
        case 'setLayout': {
          const ev = event as Record<string, any>;
          if (
            ev.scrollDirection === 'horizontal' ||
            ev.scrollDirection === 'vertical'
          ) {
            settings.setScrollDirection(ev.scrollDirection);
          }
          if (ev.pageLayout === 'book' || ev.pageLayout === 'fullscreen') {
            settings.setPageLayout(ev.pageLayout);
          }
          break;
        }
        case 'setThemeMode': {
          const ev = event as Record<string, any>;
          if (
            ev.value === 'light' ||
            ev.value === 'dark' ||
            ev.value === 'system'
          ) {
            useThemeStore.getState().setThemeMode(ev.value);
          }
          if (typeof ev.pairedThemeId === 'string' && ev.pairedThemeId) {
            settings.setReadingTheme(ev.pairedThemeId);
          }
          break;
        }
        case 'setReadingTheme':
          if (typeof event.value === 'string') {
            settings.setReadingTheme(event.value);
          }
          break;
        case 'setArabicTextWeight':
          if (
            event.value === 'normal' ||
            event.value === 'medium' ||
            event.value === 'bold'
          ) {
            settings.setArabicTextWeight(event.value as MushafArabicTextWeight);
          }
          break;
        case 'setArabicFontSize':
          if (typeof event.value === 'number') {
            settings.setArabicFontSize(event.value);
          }
          break;
        case 'setTranslationFontSize':
          if (typeof event.value === 'number') {
            settings.setTranslationFontSize(event.value);
          }
          break;
        case 'setTransliterationFontSize':
          if (typeof event.value === 'number') {
            settings.setTransliterationFontSize(event.value);
          }
          break;
        case 'toggleTranslation':
          if (Boolean(event.value) !== settings.showTranslation) {
            settings.toggleTranslation();
          }
          break;
        case 'toggleTransliteration':
          if (Boolean(event.value) !== settings.showTransliteration) {
            settings.toggleTransliteration();
          }
          break;
        case 'toggleWBW':
          if (Boolean(event.value) !== settings.showWBW) {
            settings.toggleWBW();
          }
          break;
        case 'setTajweed':
          if (Boolean(event.value) !== settings.showTajweed) {
            settings.toggleTajweed();
          }
          break;
        case 'setAllahHighlight':
          if (Boolean(event.value) !== settings.showAllahNameHighlight) {
            settings.toggleAllahNameHighlight();
          }
          break;
        case 'setAllahHighlightColor':
          if (
            event.value === 'gold' ||
            event.value === 'emerald' ||
            event.value === 'blue' ||
            event.value === 'rose'
          ) {
            settings.setAllahNameHighlightColor(
              event.value as MushafAllahNameHighlightColor,
            );
          }
          break;
        case 'setShowThemes':
          if (Boolean(event.value) !== settings.showThemes) {
            settings.toggleThemes();
          }
          break;
        case 'setWBWTranslation':
          if (Boolean(event.value) !== settings.wbwShowTranslation) {
            settings.toggleWBWTranslation();
          }
          break;
        case 'setWBWTransliteration':
          if (Boolean(event.value) !== settings.wbwShowTransliteration) {
            settings.toggleWBWTransliteration();
          }
          break;
        case 'setMushafRenderer':
          if (typeof event.value === 'string') {
            void chooseMushafRenderer(event.value as MushafRenderer);
          }
          break;
        case 'setRewayah':
          if (typeof event.value === 'string') {
            void chooseMushafRewayah(event.value as RewayahId);
          }
          break;
        case 'setShowRewayahDiffs':
          if (Boolean(event.value) !== settings.showRewayahDiffs) {
            settings.toggleRewayahDiffs();
          }
          break;
      }
    },
  );
  if (sub) readingOptionsSubInstalled = true;
}

export function showNativeReadingOptions(
  context: 'mushaf' | 'player' | 'settings' = 'mushaf',
): void {
  ensureReadingOptionsListener();
  const themeState = useThemeStore.getState();
  const settings = useMushafSettingsStore.getState();

  BayaanCore.presentNativeReadingOptions({
    context,
    viewMode: settings.viewMode,
    scrollDirection: settings.scrollDirection,
    pageLayout: settings.pageLayout,
    themeMode: themeState.themeMode,
    lightThemeId: settings.lightThemeId,
    darkThemeId: settings.darkThemeId,
    arabicTextWeight: settings.arabicTextWeight,
    arabicFontSize: settings.arabicFontSize,
    translationFontSize: settings.translationFontSize,
    transliterationFontSize: settings.transliterationFontSize,
    showTranslation: settings.showTranslation,
    showTransliteration: settings.showTransliteration,
    showWBW: settings.showWBW,
    showTajweed: settings.showTajweed,
    showAllahNameHighlight: settings.showAllahNameHighlight,
    allahNameHighlightColor: settings.allahNameHighlightColor,
    showThemes: settings.showThemes,
    wbwShowTranslation: settings.wbwShowTranslation,
    wbwShowTransliteration: settings.wbwShowTransliteration,
    mushafRenderer: settings.mushafRenderer,
    rewayah: settings.rewayah,
    showRewayahDiffs: settings.showRewayahDiffs,
    accentColor: themeState.theme.colors.primary,
    translationLabel: getTranslationName(settings.selectedTranslationId),
  });
}

// ============================================================================
// 2. Pure Native SwiftUI Listen Options Sheet & Native AVPlayer Audio Engine
// ============================================================================

let playerOptionsSubInstalled = false;
let nativeAudioStateSubInstalled = false;
let nativeMushafAudioActive = false;

export function isNativeMushafAudioActive(): boolean {
  return nativeMushafAudioActive;
}

function findServerUrlForRewayat(rewayatId: string): string {
  for (const r of RECITERS) {
    const rw = r.rewayat.find(item => item.id === rewayatId);
    if (rw?.server) return rw.server;
  }
  return '';
}

function ensureNativeAudioStateListener(): void {
  if (nativeAudioStateSubInstalled) return;
  const sub = BayaanCore.addNativeAudioStateListener(
    (event: NativeAudioStateEvent) => {
      const store = useMushafPlayerStore.getState();
      switch (event.type) {
        case 'state': {
          const st = event.playbackState;
          if (st === 'idle') {
            nativeMushafAudioActive = false;
            useMushafPlayerStore.setState({
              playbackState: 'idle',
              currentSurah: 0,
              currentAyah: 0,
              currentVerseKey: null,
              currentVerseKeys: [],
              currentUnitKeys: [],
              currentVerseLabel: null,
              basmalaIntroSurah: null,
              numberingMode: null,
            });
          } else if (st === 'loading' || st === 'playing' || st === 'paused') {
            nativeMushafAudioActive = true;
            const patch: Record<string, any> = {
              playbackState: st,
              timestampError: null,
            };
            if (typeof event.surah === 'number' && event.surah >= 1) {
              patch.currentSurah = event.surah;
            }
            if (typeof event.ayah === 'number' && event.ayah >= 1) {
              const s = event.surah ?? store.currentSurah ?? 1;
              const vk = `${s}:${event.ayah}`;
              patch.currentAyah = event.ayah;
              patch.currentVerseKey = vk;
              patch.currentVerseKeys = [vk];
              patch.currentUnitKeys = [vk];
              patch.currentVerseLabel = `${event.ayah}`;
            }
            useMushafPlayerStore.setState(patch);
          }
          break;
        }
        case 'ayah':
        case 'verse': {
          const s = event.surah ?? store.currentSurah ?? 1;
          const a = event.ayah ?? 1;
          const vk = event.verseKey ?? `${s}:${a}`;
          const page = digitalKhattDataService.initialized
            ? digitalKhattDataService.getPageForVerse(vk) || store.currentPage
            : store.currentPage;
          useMushafPlayerStore.setState({
            playbackState: 'playing',
            currentSurah: s,
            currentAyah: a,
            currentVerseKey: vk,
            currentVerseKeys: [vk],
            currentUnitKeys: [vk],
            currentVerseLabel: `${a}`,
            currentPage: page || store.currentPage,
            basmalaIntroSurah: null,
          });
          break;
        }
        case 'basmalaIntro': {
          const s = typeof event.surah === 'number' && event.surah > 0 ? event.surah : null;
          useMushafPlayerStore.setState({basmalaIntroSurah: s});
          break;
        }
        case 'error': {
          nativeMushafAudioActive = false;
          useMushafPlayerStore.setState({
            playbackState: 'idle',
            timestampError:
              (event as Record<string, any>).message ??
              event.error ??
              'Could not play audio for this surah.',
          });
          break;
        }
      }
    },
  );
  if (sub) nativeAudioStateSubInstalled = true;
}

export function startNativeMushafAudioFromStore(
  page: number,
  startVerseKey?: string | null,
): void {
  ensureNativeAudioStateListener();
  const store = useMushafPlayerStore.getState();
  const rewayatId = store.rewayatId;
  if (!rewayatId) return;
  const serverUrl = findServerUrlForRewayat(rewayatId);
  if (!serverUrl) {
    // Fallback to JS engine if server URL unavailable
    void store.startPlayback(page, startVerseKey ?? undefined);
    return;
  }

  let startSurah = store.rangeStart?.surah ?? 1;
  let startAyah = store.rangeStart?.ayah ?? 1;
  if (startVerseKey) {
    [startSurah, startAyah] = parseVerseKeyNumbers(startVerseKey);
  } else if (!store.rangeStart) {
    const keys = mushafVerseMapService.getOrderedVerseKeysForPage(page);
    if (keys.length > 0) {
      [startSurah, startAyah] = parseVerseKeyNumbers(keys[0]);
    }
  }

  nativeMushafAudioActive = true;
  useMushafPlayerStore.setState({
    playbackState: 'loading',
    currentPage: page,
    currentSurah: startSurah,
    currentAyah: startAyah,
    currentVerseKey: `${startSurah}:${startAyah}`,
    currentVerseKeys: [`${startSurah}:${startAyah}`],
    currentUnitKeys: [`${startSurah}:${startAyah}`],
    currentVerseLabel: `${startAyah}`,
    pendingStartVerseKey: null,
    timestampError: null,
  });

  BayaanCore.nativeAudioStart({
    rewayatId,
    reciterName: store.reciterName ?? '',
    serverUrl,
    surah: startSurah,
    startAyah,
    rangeStartSurah: store.rangeStart?.surah ?? null,
    rangeStartAyah: store.rangeStart?.ayah ?? null,
    rangeEndSurah: store.rangeEnd?.surah ?? null,
    rangeEndAyah: store.rangeEnd?.ayah ?? null,
    verseRepeat: store.verseRepeatCount,
    rangeRepeat: store.rangeRepeatCount,
    rate: store.rate,
  });
}

export function pauseNativeMushafAudio(): void {
  BayaanCore.nativeAudioPause();
  useMushafPlayerStore.getState().setPlaybackState('paused');
}

export function resumeNativeMushafAudio(): void {
  BayaanCore.nativeAudioResume();
  useMushafPlayerStore.getState().setPlaybackState('playing');
}

export function stopNativeMushafAudio(): void {
  nativeMushafAudioActive = false;
  BayaanCore.nativeAudioStop();
}

function ensurePlayerOptionsListener(): void {
  if (playerOptionsSubInstalled) return;
  const sub = BayaanCore.addNativePlayerOptionListener(
    (event: NativePlayerOptionEvent) => {
      const store = useMushafPlayerStore.getState();
      switch (event.type) {
        case 'selectReciter':
          if (
            typeof event.rewayatId === 'string' &&
            typeof event.reciterName === 'string'
          ) {
            store.setReciter(event.rewayatId, event.reciterName);
          }
          break;
        case 'setRate':
          if (typeof event.rate === 'number') {
            store.setRate(event.rate);
            if (nativeMushafAudioActive) {
              BayaanCore.nativeAudioSetRate(event.rate);
            }
          }
          break;
        case 'startPlayback': {
          const rewayatId = String(event.rewayatId ?? store.rewayatId ?? '');
          const reciterName = String(
            event.reciterName ?? store.reciterName ?? '',
          );
          if (!rewayatId) break;
          const startSurah = Number(event.startSurah ?? 1);
          const startAyah = Number(event.startAyah ?? 1);
          const endSurah = Number(event.endSurah ?? startSurah);
          const endAyah = Number(event.endAyah ?? startAyah);
          const verseRepeat = Number(event.verseRepeat ?? 1);
          const rangeRepeat = Number(event.rangeRepeat ?? 1);
          const rate = Number(event.rate ?? store.rate ?? 1.0);
          const page = Number(event.page ?? store.currentPage ?? 1);

          store.setReciter(rewayatId, reciterName);
          store.setRange(
            {surah: startSurah, ayah: startAyah},
            {surah: endSurah, ayah: endAyah},
          );
          store.setVerseRepeatCount(verseRepeat);
          store.setRangeRepeatCount(rangeRepeat);
          store.saveRepeatCounts(verseRepeat, rangeRepeat);
          store.setRate(rate);

          const serverUrl =
            (typeof event.serverUrl === 'string' && event.serverUrl) ||
            findServerUrlForRewayat(rewayatId);
          if (serverUrl) {
            ensureNativeAudioStateListener();
            nativeMushafAudioActive = true;
            useMushafPlayerStore.setState({
              playbackState: 'loading',
              currentPage: page,
              currentSurah: startSurah,
              currentAyah: startAyah,
              currentVerseKey: `${startSurah}:${startAyah}`,
              currentVerseKeys: [`${startSurah}:${startAyah}`],
              currentUnitKeys: [`${startSurah}:${startAyah}`],
              currentVerseLabel: `${startAyah}`,
              pendingStartVerseKey: null,
              timestampError: null,
            });
            BayaanCore.nativeAudioStart({
              rewayatId,
              reciterName,
              serverUrl,
              surah: startSurah,
              startAyah,
              rangeStartSurah: startSurah,
              rangeStartAyah: startAyah,
              rangeEndSurah: endSurah,
              rangeEndAyah: endAyah,
              verseRepeat,
              rangeRepeat,
              rate,
            });
          } else {
            void store.startPlayback(page, `${startSurah}:${startAyah}`);
          }
          break;
        }
      }
    },
  );
  if (sub) playerOptionsSubInstalled = true;
}

export async function showNativePlayerOptions(
  currentPage: number,
): Promise<void> {
  ensurePlayerOptionsListener();
  ensureNativeAudioStateListener();

  const store = useMushafPlayerStore.getState();
  if (store.availableReciters.length === 0) {
    await store.computeAvailableReciters();
  }
  const latest = useMushafPlayerStore.getState();
  const theme = useThemeStore.getState().theme;
  const favIds = new Set(
    useFavoriteRecitersStore.getState().favoriteReciters.map(r => r.id),
  );

  // Build lookup for arabicName & serverUrl from RECITERS
  const reciterMeta = new Map<
    string,
    {arabicName: string; serverUrl: string; imageUrl: string}
  >();
  for (const r of RECITERS) {
    for (const rw of r.rewayat) {
      reciterMeta.set(rw.id, {
        arabicName: '',
        serverUrl: rw.server ?? '',
        imageUrl: r.image_url ?? '',
      });
    }
  }

  const recitersPayload = latest.availableReciters.map(rec => {
    const meta = reciterMeta.get(rec.rewayatId);
    return {
      rewayatId: rec.rewayatId,
      reciterId: rec.reciterId,
      reciterName: rec.reciterName,
      arabicName: meta?.arabicName ?? '',
      imageUrl: rec.imageUrl ?? meta?.imageUrl ?? '',
      rewayahName: rec.rewayahName,
      style: rec.style,
      serverUrl: meta?.serverUrl ?? '',
      isFavorite: favIds.has(rec.reciterId),
    };
  });

  // Resolve default reciter if none selected yet
  let selectedRewayatId = latest.rewayatId;
  if (!selectedRewayatId) {
    const defaultRec = useReciterStore.getState().defaultReciter;
    for (const rw of defaultRec?.rewayat ?? []) {
      if (latest.availableReciters.some(a => a.rewayatId === rw.id)) {
        selectedRewayatId = rw.id;
        break;
      }
    }
    if (!selectedRewayatId && recitersPayload.length > 0) {
      selectedRewayatId = recitersPayload[0].rewayatId;
    }
  }

  const pageKeys = mushafVerseMapService.getOrderedVerseKeysForPage(currentPage);
  const firstPageKey = pageKeys[0] ?? '1:1';
  const lastPageKey = pageKeys[pageKeys.length - 1] ?? firstPageKey;
  const [pageStartSurah, pageStartAyah] = parseVerseKeyNumbers(firstPageKey);
  const [pageEndSurah, pageEndAyah] = parseVerseKeyNumbers(lastPageKey);

  let rangeStartSurah = latest.rangeStart?.surah ?? pageStartSurah;
  let rangeStartAyah = latest.rangeStart?.ayah ?? pageStartAyah;
  let rangeEndSurah = latest.rangeEnd?.surah ?? pageEndSurah;
  let rangeEndAyah = latest.rangeEnd?.ayah ?? pageEndAyah;

  if (latest.pendingStartVerseKey) {
    const [ps, pa] = parseVerseKeyNumbers(latest.pendingStartVerseKey);
    rangeStartSurah = ps;
    rangeStartAyah = pa;
    if (
      rangeEndSurah < ps ||
      (rangeEndSurah === ps && rangeEndAyah < pa)
    ) {
      rangeEndSurah = ps;
      rangeEndAyah = pa;
    }
  }

  const isActive = latest.playbackState !== 'idle';
  const currentVerseLabel =
    isActive && latest.currentSurah >= 1
      ? `${getSurahDisplayName(SURAHS[latest.currentSurah - 1])} ${latest.currentVerseLabel ?? latest.currentAyah}`
      : null;

  BayaanCore.presentNativePlayerOptions({
    currentPage,
    pageStartSurah,
    pageStartAyah,
    pageEndSurah,
    pageEndAyah,
    rangeStartSurah,
    rangeStartAyah,
    rangeEndSurah,
    rangeEndAyah,
    isActive,
    currentVerseLabel,
    selectedRewayatId,
    recentRewayatIds: latest.recentRewayatIds ?? [],
    reciters: recitersPayload,
    verseRepeat: latest.savedVerseRepeatCount ?? latest.verseRepeatCount ?? 1,
    rangeRepeat: latest.savedRangeRepeatCount ?? latest.rangeRepeatCount ?? 1,
    rate: latest.rate ?? 1.0,
    isDarkMode: theme.isDarkMode,
    textColor: theme.colors.text,
    textSecondary: theme.colors.textSecondary,
    textTertiary: theme.colors.textTertiary,
    borderColor: theme.colors.border,
    backgroundColor: theme.colors.background,
    cardColor: theme.colors.card,
    accentColor: theme.colors.primary,
  });
}

// ============================================================================
// 3. Pure Native Top-Right Share Page URL (`shareMushafPageNative`)
// ============================================================================

export function shareNativeMushafPage(page: number): void {
  const isDarkMode = useThemeStore.getState().theme.isDarkMode;
  BayaanCore.shareMushafPageNative(page, isDarkMode);
}

// ============================================================================
// 4. Pure Native SwiftUI Tilawa Recitation Sheets (all 5 sheets)
// ============================================================================

let recitationSheetSubInstalled = false;
let introResolver: ((allowed: boolean) => void) | null = null;
let activeMistakeMark: WordMark | null = null;
let activeMistakeHeld = false;
let activeSummaryFlags: Map<string, ShownFlag> = new Map();
let practiceStoreUnsub: (() => void) | null = null;
let whichAyahStoreUnsub: (() => void) | null = null;

function sheetThemePayload(): Record<string, any> {
  const theme = useThemeStore.getState().theme;
  const settings = useMushafSettingsStore.getState();
  return {
    isDarkMode: theme.isDarkMode,
    textColor: theme.colors.text,
    textSecondary: theme.colors.textSecondary,
    textTertiary: theme.colors.textTertiary,
    borderColor: theme.colors.border,
    backgroundColor: theme.colors.background,
    cardColor: theme.colors.card,
    accentColor: theme.colors.primary,
    rewayah: settings.rewayah,
  };
}

function ensureRecitationSheetListener(): void {
  if (recitationSheetSubInstalled) return;
  const sub = BayaanCore.addNativeRecitationSheetListener(
    (event: NativeRecitationSheetEvent) => {
      const sheet = String((event as Record<string, any>).sheet ?? '');
      switch (sheet) {
        case 'recitation-intro': {
          const resolve = introResolver;
          introResolver = null;
          resolve?.(event.type === 'allow');
          break;
        }
        case 'recitation-mistake': {
          const mark = activeMistakeMark;
          const releaseHold = () => {
            if (activeMistakeHeld) {
              activeMistakeHeld = false;
              releaseRecitationTracking();
              BayaanCore.tilawaReleaseSession();
            }
            activeMistakeMark = null;
          };
          if (event.type === 'listenAyah' && mark) {
            releaseHold();
            const key = `${mark.surah}:${mark.ayah}`;
            const page =
              (digitalKhattDataService.initialized
                ? digitalKhattDataService.getPageForVerse(key)
                : 0) || 1;
            const player = useMushafPlayerStore.getState();
            if (!player.rewayatId) {
              useMushafPlayerStore.setState({
                currentPage: page,
                pendingStartVerseKey: key,
              });
              void showNativePlayerOptions(page);
            } else {
              player.setRange(
                {surah: mark.surah, ayah: mark.ayah},
                {surah: mark.surah, ayah: mark.ayah},
              );
              player.setVerseRepeatCount(1);
              player.setRangeRepeatCount(1);
              startNativeMushafAudioFromStore(page, key);
            }
          } else if (event.type === 'dismissMark' && mark) {
            void dismissRecitationMark(mark);
            releaseHold();
          } else if (event.type === 'dismissed') {
            releaseHold();
          }
          break;
        }
        case 'recitation-summary': {
          if (event.type === 'showAyah') {
            const surah = Number(event.surah ?? 1);
            const ayah = Number(event.ayah ?? 1);
            const key = `${surah}:${ayah}`;
            const page =
              Number(event.page ?? 0) ||
              (digitalKhattDataService.initialized
                ? digitalKhattDataService.getPageForVerse(key)
                : 0) ||
              1;
            useMushafNavigationStore.getState().navigateTo({page, verseKey: key});
          } else if (event.type === 'retryAyah') {
            const surah = Number(event.surah ?? 1);
            const ayah = Number(event.ayah ?? 1);
            setTimeout(() => {
              showNativeRecitationPractice({
                expected: {surah, ayah, ayahEnd: ayah},
                mode: 'correction',
              });
            }, 260);
          } else if (event.type === 'dismissFlag') {
            const flagId = String(event.id ?? '');
            const flag = activeSummaryFlags.get(flagId);
            if (flag) {
              void recitationLogDatabase.dismiss(flag);
            }
          } else if (event.type === 'dismissed') {
            activeSummaryFlags.clear();
          }
          break;
        }
        case 'recitation-practice': {
          if (event.type === 'retryPractice') {
            const surah = Number(event.surah ?? 1);
            const ayah = Number(event.ayah ?? 1);
            const ayahEnd = Number(event.ayahEnd ?? ayah);
            void startPractice({
              expected: {surah, ayah, ayahEnd},
              mode: 'correction',
            });
          } else if (event.type === 'dismissed') {
            practiceStoreUnsub?.();
            practiceStoreUnsub = null;
            void stopPractice();
          }
          break;
        }
        case 'which-ayah': {
          if (event.type === 'allowDownload' || event.type === 'listenAgain') {
            void startAyahIdentify();
          } else if (
            event.type === 'openInMushaf' ||
            event.type === 'playFromHere'
          ) {
            whichAyahStoreUnsub?.();
            whichAyahStoreUnsub = null;
            void stopAyahIdentify();
            const surah = Number(event.surah ?? 1);
            const ayah = Number(event.ayah ?? 1);
            const key = `${surah}:${ayah}`;
            const page =
              Number(event.page ?? 0) ||
              (digitalKhattDataService.initialized
                ? digitalKhattDataService.getPageForVerse(key)
                : 0) ||
              1;
            router.push({
              pathname: '/mushaf',
              params: {
                surah: String(surah),
                ayah: String(ayah),
                page: String(page),
              },
            });
            if (event.type === 'playFromHere') {
              const player = useMushafPlayerStore.getState();
              if (!player.rewayatId) {
                useMushafPlayerStore.setState({
                  currentPage: page,
                  pendingStartVerseKey: key,
                });
                setTimeout(() => void showNativePlayerOptions(page), 320);
              } else {
                player.clearRange();
                player.setVerseRepeatCount(1);
                player.setRangeRepeatCount(1);
                setTimeout(
                  () => startNativeMushafAudioFromStore(page, key),
                  320,
                );
              }
            }
          } else if (event.type === 'dismissed') {
            whichAyahStoreUnsub?.();
            whichAyahStoreUnsub = null;
            void stopAyahIdentify();
          }
          break;
        }
      }
    },
  );
  if (sub) recitationSheetSubInstalled = true;
}

export function showNativeRecitationIntro(): Promise<boolean> {
  ensureRecitationSheetListener();
  return new Promise<boolean>(resolve => {
    introResolver = resolve;
    BayaanCore.presentNativeRecitationSheet('recitation-intro', {
      ...sheetThemePayload(),
      downloadMb: RECITATION_DOWNLOAD_MB,
    });
  });
}

export function showNativeRecitationMistake(mark: WordMark): void {
  ensureRecitationSheetListener();
  activeMistakeMark = mark;
  activeMistakeHeld = holdRecitationTracking();
  BayaanCore.tilawaHoldSession();

  const vk = `${mark.surah}:${mark.ayah}`;
  const page = digitalKhattDataService.initialized
    ? digitalKhattDataService.getPageForVerse(vk) || 1
    : 1;
  const surahObj = SURAHS[mark.surah - 1];
  BayaanCore.presentNativeRecitationSheet('recitation-mistake', {
    ...sheetThemePayload(),
    mark: {
      surah: mark.surah,
      ayah: mark.ayah,
      word: mark.word,
      totalWords: mark.totalWords,
      kind: mark.kind,
      status: mark.status,
      surahName: surahObj
        ? getSurahDisplayName(surahObj)
        : `Surah ${mark.surah}`,
      page,
    },
  });
}

export function showNativeRecitationSummary(summary: RecitationSummary): void {
  ensureRecitationSheetListener();
  const first = summary.ayat[0];
  const last = summary.ayat[summary.ayat.length - 1];
  let rangeLabel = '';
  if (first && last) {
    const s1 = SURAHS[first.surah - 1]
      ? getSurahDisplayName(SURAHS[first.surah - 1])
      : String(first.surah);
    const s2 = SURAHS[last.surah - 1]
      ? getSurahDisplayName(SURAHS[last.surah - 1])
      : String(last.surah);
    if (first.surah !== last.surah) {
      rangeLabel = `${s1} ${localizeDigits(first.ayah)} – ${s2} ${localizeDigits(last.ayah)}`;
    } else if (first.ayah === last.ayah) {
      rangeLabel = `${s1} ${localizeDigits(first.ayah)}`;
    } else {
      rangeLabel = `${s1} ${localizeDigits(first.ayah)}–${localizeDigits(last.ayah)}`;
    }
  }

  activeSummaryFlags.clear();
  const flagsPayload = (summary.flags ?? []).map((f, idx) => {
    const id = f.key ?? `flag-${idx}`;
    activeSummaryFlags.set(id, f);
    const page = digitalKhattDataService.initialized
      ? digitalKhattDataService.getPageForVerse(`${f.surah}:${f.ayah}`) || 1
      : 1;
    return {
      id,
      surah: f.surah,
      ayah: f.ayah,
      kind: f.kind,
      surahName: SURAHS[f.surah - 1]
        ? getSurahDisplayName(SURAHS[f.surah - 1])
        : `Surah ${f.surah}`,
      page,
    };
  });

  const marksPayload = (summary.marks ?? []).map(m => {
    const page = digitalKhattDataService.initialized
      ? digitalKhattDataService.getPageForVerse(`${m.surah}:${m.ayah}`) || 1
      : 1;
    return {
      surah: m.surah,
      ayah: m.ayah,
      word: m.word,
      totalWords: (m as {totalWords?: number}).totalWords ?? 0,
      kind: m.kind,
      status: m.status,
      surahName: SURAHS[m.surah - 1]
        ? getSurahDisplayName(SURAHS[m.surah - 1])
        : `Surah ${m.surah}`,
      page,
    };
  });

  BayaanCore.presentNativeRecitationSheet('recitation-summary', {
    ...sheetThemePayload(),
    rangeLabel,
    marks: marksPayload,
    flags: flagsPayload,
  });
}

export function showNativeRecitationPractice(target: PracticeTarget): void {
  ensureRecitationSheetListener();
  const passage = target.expected;
  if (!passage) return;
  const surah = passage.surah;
  const ayah = passage.ayah;
  const ayahEnd = passage.ayahEnd ?? ayah;
  const surahName = SURAHS[surah - 1]
    ? getSurahDisplayName(SURAHS[surah - 1])
    : `Surah ${surah}`;

  BayaanCore.presentNativeRecitationSheet('recitation-practice', {
    ...sheetThemePayload(),
    surah,
    ayah,
    ayahEnd,
    surahName,
    status: 'loading',
  });

  practiceStoreUnsub?.();
  practiceStoreUnsub = usePracticeStore.subscribe(st => {
    BayaanCore.updateNativeRecitationPractice({
      status: st.status,
      downloadPercent: Math.round((st.downloadProgress ?? 0) * 100),
      verdict: st.verdict?.outcome ?? '',
      errorMessage: st.error?.detail ?? '',
      flags: (st.verdict?.flags ?? []).map((f, idx) => ({
        id: (f as {key?: string}).key ?? `pf-${idx}`,
        surah: f.surah,
        ayah: f.ayah,
        kind: f.kind,
        surahName: SURAHS[f.surah - 1]
          ? getSurahDisplayName(SURAHS[f.surah - 1])
          : `Surah ${f.surah}`,
        page: digitalKhattDataService.initialized
          ? digitalKhattDataService.getPageForVerse(`${f.surah}:${f.ayah}`) || 1
          : 1,
      })),
    });
  });

  void startPractice(target);
}

export async function showNativeWhichAyah(): Promise<void> {
  ensureRecitationSheetListener();
  const needsDownload = await recitationModelNeedsDownload();

  BayaanCore.presentNativeRecitationSheet('which-ayah', {
    ...sheetThemePayload(),
    needsDownload,
    downloadMb: RECITATION_DOWNLOAD_MB,
    status: needsDownload ? 'intro' : 'loading',
  });

  whichAyahStoreUnsub?.();
  whichAyahStoreUnsub = useAyahIdentifyStore.subscribe(st => {
    const match = st.current ?? st.match;
    const surah = match?.surah;
    const ayah = match?.ayah;
    const page =
      match && digitalKhattDataService.initialized
        ? digitalKhattDataService.getPageForVerse(`${match.surah}:${match.ayah}`) ||
          1
        : 1;
    const twins = (st.twins ?? []).map(vk => {
      const [ts, ta] = parseVerseKeyNumbers(vk);
      return {
        surah: ts,
        ayah: ta,
        page: digitalKhattDataService.initialized
          ? digitalKhattDataService.getPageForVerse(vk) || 1
          : 1,
      };
    });
    BayaanCore.updateNativeWhichAyah({
      status: st.status,
      downloadPercent: Math.round((st.downloadProgress ?? 0) * 100),
      surah: surah ?? null,
      ayah: ayah ?? null,
      page,
      surahName:
        surah && SURAHS[surah - 1] ? getSurahDisplayName(SURAHS[surah - 1]) : '',
      micOn: st.micOn,
      errorKind: st.error?.code ?? '',
      errorMessage: st.error?.detail ?? '',
      twins,
    });
  });

  if (!needsDownload) {
    void startAyahIdentify();
  }
}

// ============================================================================
// 5. Pure Native SwiftUI Translations & Tafaseer Settings Screen
// ============================================================================

let translationsSettingsSubInstalled = false;
let transProgressUnsub: (() => void) | null = null;
let tafProgressUnsub: (() => void) | null = null;

function ensureTranslationsSettingsListener(): void {
  if (translationsSettingsSubInstalled) return;
  const sub = BayaanCore.addNativeTranslationsSettingsListener(
    (event: NativeTranslationsSettingsEvent) => {
      const id = event.identifier ?? '';
      switch (event.type) {
        case 'selectTranslation':
          if (id) {
            useMushafSettingsStore.getState().setSelectedTranslationId(id);
          }
          break;
        case 'selectTafseer':
          if (id) {
            useTafseerStore.getState().setSelectedTafseerId(id);
          }
          break;
        case 'downloadTranslation':
          if (id) {
            void useTranslationStore
              .getState()
              .downloadTranslation(id)
              .then(() => {
                BayaanCore.updateNativeTranslationsProgress(
                  'translation',
                  id,
                  100,
                  true,
                  false,
                );
              })
              .catch(() => {
                BayaanCore.updateNativeTranslationsProgress(
                  'translation',
                  id,
                  0,
                  false,
                  true,
                );
              });
          }
          break;
        case 'downloadTafseer':
          if (id) {
            void useTafseerStore
              .getState()
              .downloadTafseer(id)
              .then(() => {
                BayaanCore.updateNativeTranslationsProgress(
                  'tafseer',
                  id,
                  100,
                  true,
                  false,
                );
              })
              .catch(() => {
                BayaanCore.updateNativeTranslationsProgress(
                  'tafseer',
                  id,
                  0,
                  false,
                  true,
                );
              });
          }
          break;
        case 'deleteTranslation':
          if (id) {
            void useTranslationStore.getState().deleteTranslation(id);
            if (
              useMushafSettingsStore.getState().selectedTranslationId === id
            ) {
              useMushafSettingsStore
                .getState()
                .setSelectedTranslationId('saheeh');
            }
          }
          break;
        case 'deleteTafseer':
          if (id) {
            void useTafseerStore.getState().deleteTafseer(id);
          }
          break;
        case 'dismissed':
          transProgressUnsub?.();
          transProgressUnsub = null;
          tafProgressUnsub?.();
          tafProgressUnsub = null;
          break;
      }
    },
  );
  if (sub) translationsSettingsSubInstalled = true;
}

export async function showNativeTranslationsSettings(
  initialTab: 'translations' | 'tafseer' = 'translations',
): Promise<void> {
  ensureTranslationsSettingsListener();
  await Promise.all([
    useTranslationStore.getState().loadDownloadedMeta(),
    useTafseerStore.getState().loadDownloadedMeta(),
  ]);

  const theme = useThemeStore.getState().theme;
  const settings = useMushafSettingsStore.getState();
  const transStore = useTranslationStore.getState();
  const tafStore = useTafseerStore.getState();

  const downloadedTrans = new Set(
    transStore.downloadedMeta.map(m => m.identifier),
  );
  const downloadedTaf = new Set(tafStore.downloadedMeta.map(m => m.identifier));

  const availableTranslations = [
    {
      identifier: 'saheeh',
      name: 'Saheeh International',
      englishName: 'Saheeh International',
      language: 'en',
      languageDisplay: 'English',
      direction: 'ltr',
      isDownloaded: true,
    },
    {
      identifier: 'clear-quran',
      name: 'The Clear Quran',
      englishName: 'The Clear Quran',
      language: 'en',
      languageDisplay: 'English',
      direction: 'ltr',
      isDownloaded: true,
    },
    ...AVAILABLE_TRANSLATIONS.map(item => ({
      identifier: item.identifier,
      name: item.name,
      englishName: item.englishName,
      language: item.language,
      languageDisplay: item.language,
      direction: item.direction ?? 'ltr',
      isDownloaded: downloadedTrans.has(item.identifier),
    })),
  ];

  const availableTafaseer = AVAILABLE_TAFASEER.map(item => ({
    identifier: item.identifier,
    name: item.name,
    englishName: item.englishName,
    language: item.language,
    languageDisplay: item.language,
    direction: item.direction ?? 'ltr',
    isDownloaded: downloadedTaf.has(item.identifier),
  }));

  transProgressUnsub?.();
  transProgressUnsub = useTranslationStore.subscribe(st => {
    if (st.downloadingId) {
      BayaanCore.updateNativeTranslationsProgress(
        'translation',
        st.downloadingId,
        Math.round((st.downloadProgress ?? 0) * 100),
        false,
        false,
      );
    }
  });

  tafProgressUnsub?.();
  tafProgressUnsub = useTafseerStore.subscribe(st => {
    if (st.downloadingId) {
      BayaanCore.updateNativeTranslationsProgress(
        'tafseer',
        st.downloadingId,
        Math.round((st.downloadProgress ?? 0) * 100),
        false,
        false,
      );
    }
  });

  BayaanCore.presentNativeTranslationsSettings({
    initialTab,
    selectedTranslationId: settings.selectedTranslationId,
    selectedTafseerId: tafStore.selectedTafseerId,
    availableTranslations,
    availableTafaseer,
    isDarkMode: theme.isDarkMode,
    textColor: theme.colors.text,
    textSecondary: theme.colors.textSecondary,
    textTertiary: theme.colors.textTertiary,
    borderColor: theme.colors.border,
    backgroundColor: theme.colors.background,
    cardColor: theme.colors.card,
    accentColor: theme.colors.primary,
  });
}
