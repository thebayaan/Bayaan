// @ai-generated
/**
 * The signed-in reader's own author key, so their own reflections offer no
 * Report (QuranReflect refuses a report on one's own post) and no Block.
 * Comments say `isOwn` themselves.
 *
 * Asked once per account, the first time a card shows a reflection with an
 * author key, or Settings opens before any reflection loaded
 * (useMyReflectionsOffered); after a failure, not again for a minute. Until
 * it is known, a signed-in reader's own-ness of a reflection is unknown
 * (null): it may be their own, so it offers no Block (Report stays:
 * QuranReflect refuses one on one's own post). Once the backend is known to
 * have the actions off, the key is never asked, so it stays unknown. Signing
 * out, or another account, forgets it.
 */
import {useEffect} from 'react';
import {create} from 'zustand';
import {useReflectionInteractionsAvailable} from '@/hooks/useReflectionInteractionsAvailable';
import {useBayaanAuthStore} from '@/store/bayaanAuthStore';
import {useReflectionBlocksStore} from '@/store/reflectionBlocksStore';
import {recordInteractionsOffered} from './reflectionCapability';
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
  return status === 'authenticated' ? (profile?.accountId ?? null) : null;
}

export function createOwnAuthor(
  api: Pick<ReflectionInteractions, 'getOwnAuthorKey'>,
  now: () => number = () => Date.now(),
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
            // Where the actions are off, this route answers so instead.
            recordInteractionsOffered(true);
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
    state.status === 'authenticated'
      ? (state.profile?.accountId ?? null)
      : null;
  const known = useOwnAuthorStore.getState().account;
  if (known !== null && known !== account) {
    useOwnAuthorStore.setState({account: null, key: null});
  }
});

/**
 * Someone else can have blocked the reader on this phone before blocks
 * belonged to an account, and that list moves to the first one that signs in.
 * Their own reflections
 * are not hidden from them, here or, once it synced, on their other devices.
 */
function unblockSelf(): void {
  const {account, key} = useOwnAuthorStore.getState();
  const {owner, blocked, unblock} = useReflectionBlocksStore.getState();
  if (key === null || owner !== account) return;
  const own = blocked.find(entry => entry.key === key);
  if (own) unblock(own);
}
useOwnAuthorStore.subscribe(unblockSelf);
useReflectionBlocksStore.subscribe(unblockSelf);

/**
 * Whether the signed-in reader wrote a reflection by this author: true,
 * false, or null while the reader's own key is not known (it may be).
 * Signed out, or for an author without a key, false.
 */
export function useIsOwnReflection(author: {key?: string}): boolean | null {
  const available = useReflectionInteractionsAvailable();
  const account = useBayaanAuthStore(state =>
    state.status === 'authenticated'
      ? (state.profile?.accountId ?? null)
      : null,
  );
  const known = useOwnAuthorStore(
    state => account !== null && state.account === account,
  );
  const ownKey = useOwnAuthorStore(state => state.key);
  const {key} = author;
  useEffect(() => {
    if (available && account && key) ownAuthor.ensure(account);
  }, [available, account, key]);
  if (!account || !key) return false;
  if (!known) return null;
  return ownKey !== null && key === ownKey;
}
