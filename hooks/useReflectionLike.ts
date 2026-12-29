// @ai-generated
/**
 * A reflection's heart: whether the signed-in reader likes it, the count to
 * show, and a toggle that updates at once and rolls back when QuranReflect
 * could not save it. Signed out, a tap asks the reader to sign in instead.
 */
import {useCallback, useEffect} from 'react';
import {useTranslation} from 'react-i18next';
import {useBayaanAuthStore} from '@/store/bayaanAuthStore';
import type {QfReflectSurface} from '@/services/analytics/qf/qfEventCatalog';
import {qfReflectLike} from '@/services/analytics/qf/qfReflectEvents';
import {reflectionInteractionsAvailable} from '@/services/reflections/reflectionInteractions';
import {
  reflectionLikes,
  shownLikeCount,
  useReflectionLikesStore,
} from '@/services/reflections/reflectionLikes';
import {
  isSignedIn,
  promptReflectSignIn,
  showReflectActionFailure,
} from '@/services/reflections/reflectSignIn';

export interface ReflectionLike {
  liked: boolean;
  count: number;
  /** Whether liking is offered at all (a backend and Quran ID sign-in). */
  available: boolean;
  toggle: () => void;
}

export function useReflectionLike(
  reflection: {id: string; likesCount: number; type?: 'reflection' | 'lesson'},
  /** Where the heart is, for the Quran Foundation like events. */
  surface: QfReflectSurface,
): ReflectionLike {
  const {t} = useTranslation('sheets');
  const available = reflectionInteractionsAvailable();
  const signedIn = useBayaanAuthStore(
    state => state.status === 'authenticated',
  );
  const entry = useReflectionLikesStore(state => state.entries[reflection.id]);
  const {id, type} = reflection;

  useEffect(() => {
    if (available && signedIn) reflectionLikes.request(id);
  }, [available, signedIn, id]);

  const toggle = useCallback(() => {
    if (!available) return;
    if (!isSignedIn()) {
      promptReflectSignIn('signed_out').catch(() => undefined);
      return;
    }
    const current = useReflectionLikesStore.getState().entries[id]?.liked;
    const next = !(current ?? false);
    reflectionLikes.setLiked(id, next).then(
      // Sent once QuranReflect saved it, as Tadabbur does.
      () => qfReflectLike(next, {id, type}, surface),
      error =>
        showReflectActionFailure(error, t('reflectionActions.likeFailed')),
    );
  }, [available, id, type, surface, t]);

  return {
    liked: signedIn ? entry?.liked ?? false : false,
    count: signedIn
      ? shownLikeCount(reflection.likesCount, entry)
      : reflection.likesCount,
    available,
    toggle,
  };
}
