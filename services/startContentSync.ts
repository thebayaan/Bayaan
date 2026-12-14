import {
  initContentSync,
  type ContentSyncHost,
} from '@/services/content/contentSync';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {useTranslationStore} from '@/store/translationStore';
import {wbwDataService} from '@/services/wbw/WBWDataService'; // @ai
import {noteWordByWordUsed} from '@/services/wbw/wbwUsage'; // @ai

// The app state content sync reads, wired here so contentSync itself does
// not import the stores.
const host: ContentSyncHost = {
  selectedTranslationId: () =>
    useMushafSettingsStore.getState().selectedTranslationId,
  setSelectedTranslationId: id =>
    useMushafSettingsStore.getState().setSelectedTranslationId(id),
  reloadTranslations: () => useTranslationStore.getState().loadDownloadedMeta(),
  // @ai-start
  selectedWbwTranslationId: () =>
    useMushafSettingsStore.getState().wbwTranslationId,
  setSelectedWbwTranslationId: id =>
    useMushafSettingsStore.getState().setWbwTranslationId(id),
  reloadWordByWord: () => wbwDataService.reloadSynced(),
  wordByWordInUse: () => useMushafSettingsStore.getState().showWBW,
  // @ai-end
};

// @ai-start
// Turning word-by-word mode on counts as using it: its editions install now.
let followingWordByWordMode = false;
function followWordByWordMode(): void {
  if (followingWordByWordMode) return;
  followingWordByWordMode = true;
  useMushafSettingsStore.subscribe((state, previous) => {
    if (state.showWBW && !previous.showWBW) noteWordByWordUsed();
  });
}
// @ai-end

/**
 * Starts content sync once app initialization (including the tafseer DB) has
 * completed. Fire-and-forget: failures are logged and never block the splash.
 */
export function startContentSyncAfterInit(
  initPromise: Promise<unknown>,
): Promise<void> {
  return initPromise.then(
    () => {
      followWordByWordMode(); // @ai
      return initContentSync(host).catch((error: unknown) => {
        console.warn('[ContentSync] init failed', error);
      });
    },
    (error: unknown) => {
      console.warn('[ContentSync] not started: app init failed', error);
    },
  );
}
