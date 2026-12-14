// @ai-generated
import {wbwContentDbService} from '@/services/wbw/WbwContentDbService';
import {DEFAULT_WBW_TRANSLATION_ID} from '@/services/wbw/wbwEditions';
import type {ContentInstaller, ContentMeta} from '@/types/content';
import {idFromKey} from './contentKeys';
import {resolveEditionMeta} from './editionMeta';
import {parseWbwSnapshot} from './wbwSnapshot';

type WbwDb = Pick<
  typeof wbwContentDbService,
  'saveEdition' | 'deleteEdition' | 'getEditions'
>;

// The app state a word-by-word install touches, supplied by the caller so
// this module does not import the settings store or the reader's service.
export interface WbwHost {
  // The reader's word-by-word meanings edition (a QF id).
  selectedWbwTranslationId: () => string;
  // Moves that selection (a withdrawn edition falls back to English).
  setSelectedWbwTranslationId: (id: string) => void;
  // Shows the installed editions in the reader.
  reloadWordByWord: () => Promise<void>;
}

export function createWbwInstaller(deps: {
  kind: 'wbw_translation' | 'wbw_transliteration';
  host: WbwHost;
  db?: WbwDb;
}): ContentInstaller {
  const {kind, host} = deps;
  const db = deps.db ?? wbwContentDbService;
  return {
    kind,
    supportsSchemaVersion: version => version === 1,
    async install(key, envelope, meta: ContentMeta | undefined) {
      // Parse before touching SQLite so a parser failure leaves the old rows alone.
      const words = parseWbwSnapshot(envelope.snapshot);
      const existing = (await db.getEditions()).find(item => item.key === key);
      const {name, language, direction} = resolveEditionMeta(
        meta,
        [
          existing && {
            name: existing.name,
            language: existing.language,
            direction: existing.direction === 'rtl' ? 'rtl' : 'ltr',
          },
        ],
        `Word by word ${idFromKey(key)}`,
      );
      try {
        await db.saveEdition({key, name, language, direction}, words);
      } finally {
        // On failure too: the reader re-reads what the database now holds.
        await host.reloadWordByWord();
      }
      return {name};
    },
    async remove(key) {
      await db.deleteEdition(key);
      await host.reloadWordByWord();
    },
    async onWithdrawn(key) {
      // The engine already removed the rows; the bundled English shows again.
      if (kind !== 'wbw_translation') return;
      if (host.selectedWbwTranslationId() !== idFromKey(key)) return;
      host.setSelectedWbwTranslationId(DEFAULT_WBW_TRANSLATION_ID);
    },
  };
}
