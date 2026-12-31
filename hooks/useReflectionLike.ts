// @ai-generated
/**
 * A reflection's heart: whether the signed-in reader likes it, the count to
 * show, and a toggle that updates at once and rolls back when QuranReflect
 * could not save it. Signed out, a tap asks the reader to sign in instead;
 * while the session is still being restored, the heart waits (`pending`).
 */
import {useCallback, useEffect} from 'react';
import {useTranslation} from 'react-i18next';
import {useBayaanAuthStore} from '@/store/bayaanAuthStore';
import type {QfReflectSurface} from '@/services/analytics/qf/qfEventCatalog';
import {qfReflectLike} from '@/services/analytics/qf/qfReflectEvents';
import {useReflectionInteractionsAvailable} from '@/hooks/useReflectionInteractionsAvailable';
import {ReflectActionError} from '@/services/reflections/reflectionInteractions';
import {
  reflectionLikes,
  shownLikeCount,
  useReflectionLikesStore,
} from '@/services/reflections/reflectionLikes';
import {
  isAuthPending,
  isSignedIn,
  promptReflectSignIn,
  showReflectActionFailure,
} from '@/services/reflections/reflectSignIn';

export interface ReflectionLike {
  liked: boolean;
  count: number;
  /** Whether liking is offered at all (the backend offers it). */
  available: boolean;
  /** The session is still being restored: the actions wait for it. */
  pending: boolean;
  toggle: () => void;
}

export function useReflectionLike(
  reflection: {id: string; likesCount: number; type?: 'reflection' | 'lesson'},
  /** Where the heart is, for the Quran Foundation like events. */
  surface: QfReflectSurface,
  /** False while the card is kept behind another list or screen. */
  inFront = true,
): ReflectionLike {
  const {t} = useTranslation('sheets');
  const available = useReflectionInteractionsAvailable();
  const status = useBayaanAuthStore(state => state.status);
  const signedIn = status === 'authenticated';
  const pending = status === 'initializing';
  const entry = useReflectionLikesStore(state => state.entries[reflection.id]);
  // A reset (another account) drops the liked state: ask again.
  const generation = useReflectionLikesStore(state => state.generation);
  const {id, type, likesCount} = reflection;

  // A card that leaves or is hidden drops its lookup if it was not sent yet,
  // and asks again when it is back and its state is still unknown.
  useEffect(() => {
    if (available && signedIn && inFront) return reflectionLikes.request(id);
    return undefined;
  }, [available, signedIn, inFront, id, generation]);

  const toggle = useCallback(() => {
    if (!available || isAuthPending()) return;
    if (!isSignedIn()) {
      promptReflectSignIn('signed_out').catch(() => undefined);
      return;
    }
    const likesState = useReflectionLikesStore.getState();
    const current = likesState.entries[id]?.liked;
    const tapGeneration = likesState.generation;
    const next = !(current ?? false);
    reflectionLikes.setLiked(id, next, likesCount).then(
      // Sent once QuranReflect saved the change, as Tadabbur does.
      saved => {
        if (saved) qfReflectLike(next, {id, type}, surface);
      },
      error => {
        // The tap's session ended (or lacked the scopes), and another
        // session is signed in now: nothing to sign in to.
        if (
          error instanceof ReflectActionError &&
          error.needsSignIn &&
          isSignedIn() &&
          useReflectionLikesStore.getState().generation !== tapGeneration
        ) {
          return;
        }
        showReflectActionFailure(error, t('reflectionActions.likeFailed'));
      },
    );
  }, [available, id, likesCount, type, surface, t]);

  return {
    liked: signedIn ? (entry?.liked ?? false) : false,
    count: signedIn ? shownLikeCount(likesCount, entry) : likesCount,
    available,
    pending,
    toggle,
  };
}
