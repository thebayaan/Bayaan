// @ai-generated
/**
 * Whether Settings offers My reflections: the reader is signed in with Quran
 * ID, and QuranReflect actions are on (useReflectionInteractionsAvailable).
 */
import {useReflectionInteractionsAvailable} from '@/hooks/useReflectionInteractionsAvailable';
import {useCurrentAccount} from '@/services/reflections/accountSwitch';

export function useMyReflectionsOffered(): boolean {
  const available = useReflectionInteractionsAvailable();
  return useCurrentAccount() !== null && available;
}
