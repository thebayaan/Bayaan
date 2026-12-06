import {create} from 'zustand';
import {persist} from 'zustand/middleware';
import {persistStorage} from '@/utils/storage'; // @ai
import type {DownloadedTafseerMeta} from '@/types/tafseer';
import {tafseerApiService} from '@/services/tafseer/TafseerApiService';
import {tafseerDbService} from '@/services/tafseer/TafseerDbService';
import {AVAILABLE_TAFASEER} from '@/data/availableTafaseer';
import {currentLanguage, type AppLanguage} from '@/i18n/language'; // @ai
import {SOURCE_LANGUAGE, getLanguageConfig} from '@/i18n/languages'; // @ai
import {BUNDLED_TAFSEER_ID} from '@/i18n/recommendedContent'; // @ai

// @ai-start
/**
 * Whether a tafseer edition's language matches the user's UI language
 * (comparing both BCP-47 code and the English language name Quran.com uses).
 */
function isNativeTafseerLanguage(
  editionLanguage: string,
  language: AppLanguage | undefined,
): boolean {
  if (!language) return false;
  const config = getLanguageConfig(language);
  if (!config) return false;
  const normalized = editionLanguage.trim().toLowerCase();
  return (
    normalized === language || normalized === config.englishName.toLowerCase()
  );
}

/**
 * Whether a freshly downloaded tafseer should automatically become active.
 *
 * Bundled English Ibn Kathir (`'169'`) stays the startup default so offline
 * Tafseer works out of the box across every locale. When a non-English reader
 * (e.g. Arabic, Urdu, Bengali, Russian) is still on that bundled English
 * fallback and downloads a tafseer in their own UI language, switch straight
 * to it instead of requiring a second manual tap.
 */
export function shouldAutoSelectDownloadedTafseer(
  currentSelectedId: string | null,
  downloadedEditionLanguage: string,
  language: AppLanguage = currentLanguage,
): boolean {
  if (!currentSelectedId) {
    return true;
  }
  if (!language || language === SOURCE_LANGUAGE) {
    return false;
  }
  return (
    currentSelectedId === BUNDLED_TAFSEER_ID &&
    isNativeTafseerLanguage(downloadedEditionLanguage, language)
  );
}
// @ai-end

interface TafseerStoreState {
  // Metadata for downloaded tafaseer (synced from SQLite)
  downloadedMeta: DownloadedTafseerMeta[];
  // Active tafseer selection
  selectedTafseerId: string | null;
  // Download state
  downloadingId: string | null;
  downloadProgress: number;

  // Actions
  downloadTafseer: (editionId: string) => Promise<void>;
  deleteTafseer: (editionId: string) => Promise<void>;
  loadDownloadedMeta: () => Promise<void>;
  setSelectedTafseerId: (id: string | null) => void;
}

export const useTafseerStore = create<TafseerStoreState>()(
  persist(
    (set, get) => ({
      downloadedMeta: [],
      selectedTafseerId: '169',
      downloadingId: null,
      downloadProgress: 0,

      downloadTafseer: async (editionId: string) => {
        const {downloadingId} = get();
        if (downloadingId) return; // Already downloading

        set({downloadingId: editionId, downloadProgress: 0});

        try {
          // Pass the static edition entry when available so the provider
          // can skip its internal editions-list lookup (RFC-009 v2 review).
          const staticEdition = AVAILABLE_TAFASEER.find(
            e => e.identifier === editionId,
          );
          const {edition, verses} = await tafseerApiService.fetchFullTafseer(
            editionId,
            progress => set({downloadProgress: progress}),
            staticEdition,
          );

          await tafseerDbService.saveTafseer(
            edition.identifier,
            edition.name,
            edition.englishName,
            edition.language,
            edition.direction,
            verses,
          );

          // Refresh downloaded metadata
          const meta = await tafseerDbService.getDownloadedTafaseer();
          set({downloadedMeta: meta, downloadingId: null, downloadProgress: 0});

          // Auto-select if no tafseer is selected, or when a non-English
          // reader still on the bundled English fallback ('169') downloads a
          // tafseer in their own UI language.
          const {selectedTafseerId} = get();
          if (
            shouldAutoSelectDownloadedTafseer(
              selectedTafseerId,
              edition.language,
            )
          ) {
            set({selectedTafseerId: edition.identifier});
          }
        } catch (error) {
          console.warn('[TafseerStore] Download failed:', editionId, error);
          set({downloadingId: null, downloadProgress: 0});
          throw error;
        }
      },

      deleteTafseer: async (editionId: string) => {
        try {
          await tafseerDbService.deleteTafseer(editionId);
          const meta = await tafseerDbService.getDownloadedTafaseer();
          set({downloadedMeta: meta});

          // If we deleted the selected tafseer, prefer another downloaded
          // tafseer in the reader's language before falling back to the first
          // remaining edition or null.
          const {selectedTafseerId} = get();
          if (selectedTafseerId === editionId) {
            const preferred = meta.find(m =>
              isNativeTafseerLanguage(m.language, currentLanguage),
            );
            set({
              selectedTafseerId:
                preferred?.identifier ??
                (meta.length > 0 ? meta[0].identifier : null),
            });
          }
        } catch (error) {
          console.warn('[TafseerStore] Delete failed:', editionId, error);
        }
      },

      loadDownloadedMeta: async () => {
        try {
          const meta = await tafseerDbService.getDownloadedTafaseer();
          set({downloadedMeta: meta});
        } catch (error) {
          console.warn('[TafseerStore] Failed to load downloaded meta:', error);
        }
      },

      setSelectedTafseerId: (id: string | null) => {
        set({selectedTafseerId: id});
      },
    }),
    {
      name: 'tafseer-store',
      storage: persistStorage(), // @ai
      version: 3,
      // Only persist selected tafseer
      partialize: state => ({
        selectedTafseerId: state.selectedTafseerId,
      }),
      migrate: (persistedState: unknown, version: number) => {
        const state = persistedState as {selectedTafseerId?: string | null};
        if (version < 3) {
          // Existing users had null — default to bundled Ibn Kathir
          return {
            ...state,
            selectedTafseerId: state.selectedTafseerId || '169',
          };
        }
        return state;
      },
    },
  ),
);
