import {useBayaanAuthStore} from '@/store/bayaanAuthStore';
import {useQfSyncStore} from '@/store/qfSyncStore';

/**
 * True once auth restoration has settled and the sync lifecycle has installed
 * the matching account scope. Per-account values (the last-read page) read
 * before then would be the guest's, so the launch restore of the reader waits
 * for it.
 */
export function useAccountScopeSettled(): boolean {
  const status = useBayaanAuthStore(state => state.status);
  const accountId = useBayaanAuthStore(
    state => state.profile?.accountId ?? null,
  );
  const activeAccountId = useQfSyncStore(state => state.activeAccountId);
  if (status === 'initializing' || status === 'signing_in') return false;
  const expectedAccountId = status === 'authenticated' ? accountId : null;
  return activeAccountId === expectedAccountId;
}
