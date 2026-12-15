import {useEffect, useState} from 'react';
import {useBayaanAuthStore} from '@/store/bayaanAuthStore';
import {useQfSyncStore} from '@/store/qfSyncStore';

/**
 * How long the launch restore waits for the account scope. Auth restoration
 * is a local SecureStore read, so it normally settles at once; a SecureStore
 * failure keeps auth initializing until the app is next active, and the
 * splash must not wait for that.
 */
export const ACCOUNT_SCOPE_WAIT_MS = 3000;

/**
 * True once auth restoration has settled and the sync lifecycle has installed
 * the matching account scope, or once ACCOUNT_SCOPE_WAIT_MS has passed.
 * Per-account values (the last-read page) read before then would be the
 * guest's, so the launch restore of the reader waits for it.
 */
export function useAccountScopeSettled(): boolean {
  const status = useBayaanAuthStore(state => state.status);
  const accountId = useBayaanAuthStore(
    state => state.profile?.accountId ?? null,
  );
  const activeAccountId = useQfSyncStore(state => state.activeAccountId);
  const [waitExpired, setWaitExpired] = useState(false);
  useEffect(() => {
    const timer = setTimeout(() => setWaitExpired(true), ACCOUNT_SCOPE_WAIT_MS);
    return () => clearTimeout(timer);
  }, []);
  if (waitExpired) return true;
  if (status === 'initializing' || status === 'signing_in') return false;
  const expectedAccountId = status === 'authenticated' ? accountId : null;
  return activeAccountId === expectedAccountId;
}
