// @ai-generated
import {create} from 'zustand';
import type {IdentifiedAyah, IdentifyErrorCode} from './ayahIdentifyStore';

/**
 * The top card of a quick "Which ayah?" (from the iOS control, Siri or the
 * bayaan://which-ayah link): listening, then the ayah found while the app
 * opens it in the Mushaf, or why nothing was found.
 */
export type QuickIdentifyCard =
  | {phase: 'off'}
  | {phase: 'listening'; downloading: number | null}
  | {phase: 'found'; ayah: IdentifiedAyah; twins: number}
  | {
      phase: 'failed';
      reason: 'notFound' | 'stopped' | IdentifyErrorCode;
    };

/** Written only by quickIdentify.ts. */
export const useQuickIdentifyStore = create<QuickIdentifyCard>(() => ({
  phase: 'off',
}));
