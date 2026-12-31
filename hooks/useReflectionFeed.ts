// @ai-generated
/**
 * One list of the Community Reflections popup: an ayah's reflections, its
 * lessons, or everything a provider without `listByType` returns. Each list
 * loads, pages and fails on its own, and starts over when the ayah or the
 * app's language changes.
 *
 * The reader opened the popup (or pressed Try again or Show more), so every
 * request skips the pause the provider keeps for the passive inline cards.
 */
import {useCallback, useEffect, useMemo, useRef, useState} from 'react';
import branding from '@/config/branding';
import {
  isFinalReflectionsFailure,
  type CommunityReflection,
  type CommunityReflectionsPage,
  type CommunityReflectionType,
} from '@/types/CommunityReflection';
import {
  isAuthorBlocked,
  useReflectionBlocksStore,
} from '@/store/reflectionBlocksStore';

export type ReflectionFeedState =
  | {kind: 'loading'}
  /** `final`: asking again cannot help. */
  | {kind: 'error'; final: boolean}
  | {
      kind: 'loaded';
      reflections: CommunityReflection[];
      /** The last page loaded. */
      page: number;
      more: boolean;
      /** The language the provider chose for page 1. */
      language?: string;
      /** The next page: not asked for, on its way, or failed. */
      next: 'idle' | 'loading' | 'failed' | 'unavailable';
    };

export interface ReflectionFeed {
  state: ReflectionFeedState;
  /** The posts to list: not those of authors blocked on this device. */
  shown: CommunityReflection[];
  retry: () => void;
  loadMore: () => void;
}

const REFRESH = {refresh: true};

export function useReflectionFeed({
  surahNumber,
  ayahNumber,
  language,
  type,
  enabled = true,
}: {
  surahNumber: number;
  ayahNumber: number;
  language: string;
  /** Only posts of this type, for a provider with `listByType`. */
  type?: CommunityReflectionType;
  /** False until the list is first shown: nothing is asked for before. */
  enabled?: boolean;
}): ReflectionFeed {
  const [state, setState] = useState<ReflectionFeedState>({kind: 'loading'});
  const [attempt, setAttempt] = useState(0);
  /** The "Show more" request running. */
  const moreRequest = useRef<object | null>(null);

  const load = useCallback(
    (page: number, locale = language): Promise<CommunityReflectionsPage> => {
      const provider = branding.communityReflectionsProvider;
      // A fork without a provider never reaches the popup (its row is
      // gated), but stay defensive.
      if (!provider) return Promise.resolve({reflections: [], more: false});
      if (type && provider.listByType) {
        return provider.listByType(
          surahNumber,
          ayahNumber,
          type,
          page,
          locale,
          REFRESH,
        );
      }
      return provider(surahNumber, ayahNumber, locale, REFRESH).then(
        reflections => ({reflections, more: false}),
      );
    },
    [surahNumber, ayahNumber, language, type],
  );

  useEffect(() => {
    if (!enabled) return;
    let current = true;
    setState({kind: 'loading'});
    load(1).then(
      result => {
        if (current) {
          setState({kind: 'loaded', ...result, page: 1, next: 'idle'});
        }
      },
      (cause: unknown) => {
        if (current) {
          setState({kind: 'error', final: isFinalReflectionsFailure(cause)});
        }
      },
    );
    return () => {
      current = false;
      moreRequest.current = null;
    };
  }, [load, enabled, attempt]);

  const retry = useCallback(() => setAttempt(value => value + 1), []);

  const loadMore = useCallback(() => {
    if (state.kind !== 'loaded' || !state.more || moreRequest.current) return;
    const request = {};
    const page = state.page + 1;
    moreRequest.current = request;
    setState({...state, next: 'loading'});
    const settle = (next: ReflectionFeedState) => {
      if (moreRequest.current !== request) return;
      moreRequest.current = null;
      setState(next);
    };
    // In page 1's language, even if the ayah now has posts in another one.
    load(page, state.language).then(
      result => {
        // The order can change between two pages: list a post once.
        const listed = new Set(state.reflections.map(post => post.id));
        settle({
          ...state,
          reflections: [
            ...state.reflections,
            ...result.reflections.filter(post => !listed.has(post.id)),
          ],
          page,
          more: result.more,
          next: 'idle',
        });
      },
      (cause: unknown) =>
        settle({
          ...state,
          next: isFinalReflectionsFailure(cause) ? 'unavailable' : 'failed',
        }),
    );
  }, [load, state]);

  const blocked = useReflectionBlocksStore(store => store.blocked);
  const shown = useMemo(
    () =>
      state.kind === 'loaded'
        ? state.reflections.filter(
            post => !isAuthorBlocked(blocked, post.author),
          )
        : [],
    [blocked, state],
  );

  return {state, shown, retry, loadMore};
}
