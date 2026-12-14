// @ai-generated
import {create} from 'zustand';
import {
  getOfferedContent,
  installContent,
  isEngineManagingWordByWord,
  type OfferedContent,
} from '@/services/content/contentSync';
import {idFromKey, kindForKey, keyFor} from '@/services/content/contentKeys';
import {
  wbwContentDbService,
  type WbwEdition,
} from '@/services/wbw/WbwContentDbService';
import {subscribeManifestLoaded} from '@/services/content/manifestEvents';
import {subscribeWbwDataVersion} from '@/services/wbw/useWbwDataVersion';
import {DEFAULT_WBW_TRANSLATION_ID} from '@/services/wbw/wbwEditions';
import {noteWordByWordUsed} from '@/services/wbw/wbwUsage';
import {useMushafSettingsStore} from './mushafSettingsStore';

// A meanings edition on this device, by QF id.
export interface InstalledWbwEdition {
  id: string;
  name: string;
  // English display name, as the install stored it ("Urdu").
  language: string;
}

/**
 * What the word-by-word meanings picker lists, not persisted: the editions
 * the cached manifest offers and the ones on this device. The choice itself
 * is mushafSettingsStore.wbwTranslationId, synced with the other settings.
 */
interface WbwEditionState {
  // Null until a manifest is known, or when the engine does not sync them.
  offered: OfferedContent[] | null;
  // Meanings editions installed on this device.
  installed: InstalledWbwEdition[];
  // The edition being downloaded for the picker, if any.
  installingId: string | null;
  // The edition whose download failed last, for the picker's message.
  failedId: string | null;
  load: () => Promise<void>;
  // Shows an edition: at once when it is on the device, else after its
  // download. A failed download leaves the selection where it was.
  choose: (id: string) => Promise<void>;
}

function meaningsEditions(editions: WbwEdition[]): InstalledWbwEdition[] {
  return editions
    .filter(edition => kindForKey(edition.key) === 'wbw_translation')
    .map(edition => ({
      id: idFromKey(edition.key),
      name: edition.name,
      language: edition.language,
    }));
}

async function readInstalled(): Promise<InstalledWbwEdition[]> {
  return meaningsEditions(
    await wbwContentDbService.getEditions().catch(() => []),
  );
}

// Numbers each read of the installed editions: a slower, older read must
// not overwrite a newer one (a choose() install, or a later reload).
let latestRead = 0;

export const useWbwEditionStore = create<WbwEditionState>()((set, get) => ({
  offered: null,
  installed: [],
  installingId: null,
  failedId: null,

  load: async () => {
    const read = ++latestRead;
    const offered = isEngineManagingWordByWord()
      ? await getOfferedContent('wbw_translation').catch(() => null)
      : null;
    const installed = await readInstalled();
    if (read === latestRead) set({offered, installed});
  },

  choose: async (id: string) => {
    if (get().installingId) return;
    const select = () => {
      useMushafSettingsStore.getState().setWbwTranslationId(id);
      // Picked: content sync installs the transliteration too, after this
      // edition rather than ahead of it.
      if (id !== DEFAULT_WBW_TRANSLATION_ID) noteWordByWordUsed();
    };
    if (
      id === DEFAULT_WBW_TRANSLATION_ID ||
      get().installed.some(edition => edition.id === id)
    ) {
      set({failedId: null});
      select();
      return;
    }
    set({installingId: id, failedId: null});
    try {
      await installContent(keyFor('wbw_translation', id));
      const read = ++latestRead;
      const installed = await readInstalled();
      if (read === latestRead) set({installed});
      select();
    } catch (error) {
      console.warn('[WbwEditionStore] install failed', error);
      set({failedId: id});
    } finally {
      set({installingId: null});
    }
  },
}));

// An install or withdrawal by content sync changes what the picker lists,
// and so does a manifest check offering other languages: reload on both.
// Overlapping reloads keep only the newest result (see load).
function reload(): void {
  useWbwEditionStore
    .getState()
    .load()
    .catch(() => undefined);
}
subscribeWbwDataVersion(reload);
subscribeManifestLoaded(reload);
