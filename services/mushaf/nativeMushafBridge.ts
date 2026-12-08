import {Platform} from 'react-native';
import {router} from 'expo-router';
import {
  BayaanCore,
  isBayaanCoreAvailable,
  resolveRustMushafScript,
  type NativeMushafSearchActionEvent,
  type NativeVerseActionEvent,
} from '@/modules/bayaan-core';
import type {SheetProps} from 'react-native-actions-sheet';
import {SURAHS} from '@/data/surahData';
import {getSurahDisplayName} from '@/i18n/format';
import {useThemeStore} from '@/store/themeStore';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {useVerseAnnotationsStore} from '@/store/verseAnnotationsStore';
import {useMushafVerseSelectionStore} from '@/store/mushafVerseSelectionStore';
import {useVerseSelectionStore} from '@/store/verseSelectionStore';
import {useMushafPlayerStore} from '@/store/mushafPlayerStore';
import {useMushafNavigationStore} from '@/store/mushafNavigationStore';
import {useMushafWordFlashStore} from '@/store/mushafWordFlashStore';
import {usePlayerStore} from '@/services/player/store/playerStore';
import {digitalKhattDataService} from '@/services/mushaf/DigitalKhattDataService';
import {verseAnnotationService} from '@/services/verse-annotations/VerseAnnotationService';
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
        void showSheet('mushaf-player-options', {
          payload: {currentPage: page},
        });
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
      mushafStore.startPlayback(page, firstKey);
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
      usePlayerStore.getState().setSheetMode('hidden');
      setTimeout(() => {
        router.push('/translations');
      }, 250);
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
