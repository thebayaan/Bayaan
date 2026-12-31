import {useCallback, useEffect, useRef} from 'react';
import {hideSheet} from '@/components/sheets/sheetControl';
import {useQfSyncStore} from '@/store/qfSyncStore';

export function useAnnotationSheetScope(
  sheetId: 'verse-actions' | 'verse-note',
) {
  const scopeRevision = useQfSyncStore(state => state.scopeRevision);
  const accountId = useQfSyncStore(state => state.activeAccountId);
  const original = useRef({scopeRevision, accountId});
  const isScopeCurrent = useCallback(() => {
    const current = useQfSyncStore.getState();
    return (
      current.scopeRevision === original.current.scopeRevision &&
      current.activeAccountId === original.current.accountId
    );
  }, []);
  const scopeIsCurrent = isScopeCurrent();
  useEffect(() => {
    if (!scopeIsCurrent) hideSheet(sheetId).catch(() => undefined);
  }, [scopeIsCurrent, sheetId]);
  return {isScopeCurrent, scopeIsCurrent};
}
