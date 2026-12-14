// @ai-generated
import {create} from 'zustand';
import {
  getOfferedContent,
  installContent,
  isEngineManagingWordByWord,
  type OfferedContent,
} from '@/services/content/contentSync';
import {idFromKey, keyFor} from '@/services/content/contentKeys';
import {wbwContentDbService} from '@/services/wbw/WbwContentDbService';
import {DEFAULT_WBW_TRANSLATION_ID} from '@/services/wbw/wbwEditions';
import {useMushafSettingsStore} from './mushafSettingsStore';

/**
 * What the word-by-word meanings picker lists, not persisted: the editions
 * the cached manifest offers and the ones on this device. The choice itself
 * is mushafSettingsStore.wbwTranslationId, synced with the other settings.
 */
interface WbwEditionState {
  // Null until a manifest is known, or when the engine does not sync them.
  offered: OfferedContent[] | null;
  // Meanings editions installed on this device (QF ids).
  installedIds: ReadonlySet<string>;
  // The edition being downloaded for the picker, if any.
  installingId: string | null;
  // The edition whose download failed last, for the picker's message.
  failedId: string | null;
  load: () => Promise<void>;
  // Shows an edition: at once when it is on the device, else after its
  // download. A failed download leaves the selection where it was.
  choose: (id: string) => Promise<void>;
}

async function readInstalledIds(): Promise<ReadonlySet<string>> {
  const editions = await wbwContentDbService.getEditions().catch(() => []);
  return new Set(
    editions
      .filter(edition => edition.key.startsWith(keyFor('wbw_translation', '')))
      .map(edition => idFromKey(edition.key)),
  );
}

export const useWbwEditionStore = create<WbwEditionState>()((set, get) => ({
  offered: null,
  installedIds: new Set(),
  installingId: null,
  failedId: null,

  load: async () => {
    const offered = isEngineManagingWordByWord()
      ? await getOfferedContent('wbw_translation').catch(() => null)
      : null;
    set({offered, installedIds: await readInstalledIds()});
  },

  choose: async (id: string) => {
    if (get().installingId) return;
    const select = () =>
      useMushafSettingsStore.getState().setWbwTranslationId(id);
    if (id === DEFAULT_WBW_TRANSLATION_ID || get().installedIds.has(id)) {
      set({failedId: null});
      select();
      return;
    }
    set({installingId: id, failedId: null});
    try {
      await installContent(keyFor('wbw_translation', id));
      set({installedIds: await readInstalledIds()});
      select();
    } catch (error) {
      console.warn('[WbwEditionStore] install failed', error);
      set({failedId: id});
    } finally {
      set({installingId: null});
    }
  },
}));
