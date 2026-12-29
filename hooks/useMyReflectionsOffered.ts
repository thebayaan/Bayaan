// @ai-generated
/**
 * Whether Settings offers My reflections: the reader is signed in with Quran
 * ID, and QuranReflect actions are on (useReflectionInteractionsAvailable).
 *
 * The app learns that they are on from a reflections page. A reader who
 * opens Settings first has loaded none, so the reader's own author key is
 * asked for: an answer says the same (ownAuthor).
 */
import {useEffect} from 'react';
import {useReflectionInteractionsAvailable} from '@/hooks/useReflectionInteractionsAvailable';
import {useCurrentAccount} from '@/services/reflections/accountSwitch';
import {ownAuthor} from '@/services/reflections/ownAuthor';
import {useReflectCapabilityStore} from '@/services/reflections/reflectionCapability';
import {reflectionInteractionsAvailable} from '@/services/reflections/reflectionInteractions';

export function useMyReflectionsOffered(): boolean {
  const available = useReflectionInteractionsAvailable();
  const account = useCurrentAccount();
  const unknown = useReflectCapabilityStore(
    state => state.offered === null && !state.off,
  );
  useEffect(() => {
    if (unknown && account && reflectionInteractionsAvailable()) {
      ownAuthor.ensure(account);
    }
  }, [unknown, account]);
  return account !== null && available;
}
