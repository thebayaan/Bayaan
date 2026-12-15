// @ai-generated
/** Whether IndoPak's own lines wait for the IndoPak words
 *  (DigitalKhattDataService.isPageTextPending). False for stand-ins without
 *  the member. */
import {useSyncExternalStore} from 'react';
import {subscribeToServing} from '@/hooks/useServedPageEdition';
import {digitalKhattDataService} from '@/services/mushaf/DigitalKhattDataService';

export function isPageTextPending(): boolean {
  return digitalKhattDataService?.isPageTextPending === true;
}

export function usePageTextPending(): boolean {
  return useSyncExternalStore(subscribeToServing, isPageTextPending);
}
