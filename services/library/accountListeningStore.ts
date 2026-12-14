// @ai-generated
import {create} from 'zustand';
import type {ListeningDays} from './qfListeningDays';

/**
 * The signed-in account's listening days from its other devices (the
 * `progress/listening` document as last synced), for "On repeat". Kept in
 * memory only: qfListeningSync fills it from its per-account copy and clears
 * it when the account signs out, so another account never sees it.
 */
export interface AccountListeningState {
  accountId: string | null;
  days: ListeningDays | null;
}

export const useAccountListeningStore = create<AccountListeningState>(() => ({
  accountId: null,
  days: null,
}));
