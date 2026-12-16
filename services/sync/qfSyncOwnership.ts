import {withRetryableQfSyncTransaction} from './qfSqliteRetry';
import type {
  QfSyncSqliteExecutor,
  QfSyncTransactionDatabase,
} from './qfSyncTransaction';

export interface QfSyncWriteScope {
  accountId: string;
  isCurrent?: () => boolean;
}

// The lifecycle ignores errors from a superseded epoch. Throwing also unwinds
// nested recovery pulls and rolls back any open transaction.
export function assertSyncCurrent(isCurrent?: () => boolean): void {
  if (isCurrent && !isCurrent()) throw new Error('Stale sync run');
}

export function withSyncWrite(
  connection: QfSyncTransactionDatabase,
  isCurrent: (() => boolean) | undefined,
  task: (db: QfSyncSqliteExecutor) => Promise<void>,
): Promise<void> {
  return withRetryableQfSyncTransaction(connection, async db => {
    // Acquiring the connection or transaction may have outlasted stop().
    assertSyncCurrent(isCurrent);
    await task(db);
    assertSyncCurrent(isCurrent);
  });
}
