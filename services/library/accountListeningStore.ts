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

// @ai-start
interface AuthSnapshot {
  status: string;
  profile: {accountId: string} | null;
}

/**
 * Stops showing an account's days the moment it is no longer the signed-in
 * one: explicit sign-out, a revoked or expired session, or another account
 * signing in. Covers every sign-out path, not just the Settings button.
 */
export function clearAccountListeningOnSignOut(authStore: {
  getState(): AuthSnapshot;
  subscribe(listener: (state: AuthSnapshot) => void): () => void;
}): () => void {
  const check = (auth: AuthSnapshot) => {
    const shown = useAccountListeningStore.getState().accountId;
    if (shown === null) return;
    const signedOut = auth.status === 'signed_out' || auth.status === 'error';
    const otherAccount =
      auth.status === 'authenticated' && auth.profile?.accountId !== shown;
    if (signedOut || otherAccount) {
      useAccountListeningStore.setState({accountId: null, days: null});
    }
  };
  check(authStore.getState());
  return authStore.subscribe(check);
}
// @ai-end
