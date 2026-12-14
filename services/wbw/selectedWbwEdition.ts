// @ai-generated
/**
 * Keeps the word-by-word reader on the meanings edition chosen in settings:
 * once at startup and on every change, including the saved settings
 * arriving from storage or from another device.
 */
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {wbwDataService} from './WBWDataService';

let following = false;

export function followSelectedWbwEdition(): void {
  if (following) return;
  following = true;
  useMushafSettingsStore.subscribe((state, previous) => {
    if (state.wbwTranslationId !== previous.wbwTranslationId)
      wbwDataService.setTranslationEdition(state.wbwTranslationId);
  });
  wbwDataService.setTranslationEdition(
    useMushafSettingsStore.getState().wbwTranslationId,
  );
}
