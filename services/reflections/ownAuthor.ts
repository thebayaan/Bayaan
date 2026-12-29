// @ai-generated
/**
 * The signed-in reader's own author key, so their own reflections offer no
 * Report (QuranReflect refuses a report on one's own post) and no Block.
 * Comments say `isOwn` themselves.
 *
 * Asked once per account, the first time a card shows a reflection with an
 * author key; after a failure, not again for a minute. Until it is known,
 * a reflection counts as someone else's. Signing out, or another account,
 * forgets it.
 */
import {useEffect} from 'react';
import {create} from 'zustand';
import {useReflectionInteractionsAvailable} from '@/hooks/useReflectionInteractionsAvailable';
import {useBayaanAuthStore} from '@/store/bayaanAuthStore';
import {
  reflectionInteractions,
  type ReflectionInteractions,
} from './reflectionInteractions';

const RETRY_AFTER_MS = 60_000;

interface OwnAuthorState {
  /** The account `key` was asked for; null while unknown. */
  account: string | null;
  key: string | null;
}

export const useOwnAuthorStore = create<OwnAuthorState>(() => ({
  account: null,
  key: null,
}));

function signedInAccount(): string | null {
  const {status, profile} = useBayaanAuthStore.getState();
  return status === 'authenticated' ? profile?.accountId ?? null : null;
}

export function createOwnAuthor(
  api: Pick<ReflectionInteractions, 'getOwnAuthorKey'>,
  now: () => number = Date.now,
): {ensure(account: string): void} {
  let asking: string | null = null;
  let failed: {account: string; at: number} | null = null;
  return {
    ensure(account) {
      if (useOwnAuthorStore.getState().account === account) return;
      if (asking === account) return;
      if (failed?.account === account && now() - failed.at < RETRY_AFTER_MS) {
        return;
      }
      asking = account;
      api
        .getOwnAuthorKey()
        .then(
          key => {
            if (signedInAccount() === account) {
              useOwnAuthorStore.setState({account, key});
            }
          },
          () => {
            failed = {account, at: now()};
          },
        )
        .finally(() => {
          if (asking === account) asking = null;
        });
    },
  };
}

export const ownAuthor = createOwnAuthor(reflectionInteractions);

useBayaanAuthStore.subscribe(state => {
  const account =
    state.status === 'authenticated' ? state.profile?.accountId ?? null : null;
  const known = useOwnAuthorStore.getState().account;
  if (known !== null && known !== account) {
    useOwnAuthorStore.setState({account: null, key: null});
  }
});

/** Whether the signed-in reader wrote a reflection by this author. */
export function useIsOwnReflection(author: {key?: string}): boolean {
  const available = useReflectionInteractionsAvailable();
  const account = useBayaanAuthStore(state =>
    state.status === 'authenticated' ? state.profile?.accountId ?? null : null,
  );
  const ownKey = useOwnAuthorStore(state =>
    account !== null && state.account === account ? state.key : null,
  );
  const {key} = author;
  useEffect(() => {
    if (available && account && key) ownAuthor.ensure(account);
  }, [available, account, key]);
  return Boolean(key && ownKey && key === ownKey);
}
