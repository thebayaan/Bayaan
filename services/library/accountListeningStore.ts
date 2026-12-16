// @ai-generated
import {create} from 'zustand';
import type {ListeningDays} from './qfListeningDays';

/**
 * An account's listening days from its other devices (the
 * `progress/listening` document as last synced), for "On repeat". Kept in
 * memory only: qfListeningSync fills it from the account's per-account copy.
 * "On repeat" uses the days only while `accountId` is the signed-in account
 * (see listeningDaysForDisplay), so another account never sees them.
 */
export interface AccountListeningState {
  accountId: string | null;
  days: ListeningDays | null;
}

export const useAccountListeningStore = create<AccountListeningState>(() => ({
  accountId: null,
  days: null,
}));
