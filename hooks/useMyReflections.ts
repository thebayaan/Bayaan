// @ai-generated
/**
 * The signed-in reader's own QuranReflect reflections, for the My
 * reflections page: loaded page by page, refreshed on a pull, and updated in
 * place when one is edited or deleted, so the list keeps its scroll
 * position. It is also asked for quietly when the reader comes back to the
 * page or to the app: they may have written or edited one elsewhere, and an
 * edit started from an old copy would overwrite that.
 *
 * It starts over when the reader signs in, out, or as another account; an
 * answer to anything asked before that is dropped. So is a page on its way
 * when a reflection is edited or deleted: it may show it as it was.
 */
import {useCallback, useEffect, useRef, useState} from 'react';
import {useTranslation} from 'react-i18next';
import {useAppForeground} from '@/hooks/useAppForeground';
import {useScreenFocusEffect} from '@/hooks/useScreenFocusEffect';
import {useCurrentAccount} from '@/services/reflections/accountSwitch';
import {
  MY_REFLECTIONS_PAGE_SIZE,
  ReflectActionError,
  reflectionInteractions,
  type MyReflection,
  type MyReflectionsPage,
} from '@/services/reflections/reflectionInteractions';
import {
  showReflectActionFailure,
  type SignInReason,
} from '@/services/reflections/reflectSignIn';
import {useBayaanAuthStore} from '@/store/bayaanAuthStore';

type MyReflectionsState =
  | {kind: 'loading'}
  | {kind: 'signIn'; reason: SignInReason}
  | {kind: 'error'}
  | {
      kind: 'ready';
      reflections: MyReflection[];
      /**
       * How many of the newest ones the loaded pages covered. One deleted
       * since moved the rest up, so it no longer counts.
       */
      covered: number;
      more: boolean;
    };

function firstPage(result: MyReflectionsPage): MyReflectionsState {
  return {
    kind: 'ready',
    reflections: result.reflections,
    covered: MY_REFLECTIONS_PAGE_SIZE,
    more: result.pages > 1,
  };
}

/**
 * The first page asked for again. When it holds the same ones, they are
 * updated in place, so a longer list keeps its pages and scroll position.
 */
function refreshed(
  previous: MyReflectionsState,
  result: MyReflectionsPage,
): MyReflectionsState {
  if (previous.kind !== 'ready') return previous;
  const listed = previous.reflections;
  const fresh = result.reflections;
  const same =
    fresh.every((item, index) => listed[index]?.id === item.id) &&
    (result.pages > 1 || fresh.length === listed.length);
  return same
    ? {...previous, reflections: [...fresh, ...listed.slice(fresh.length)]}
    : firstPage(result);
}

export function useMyReflections() {
  const {t} = useTranslation('settings');
  const account = useCurrentAccount();
  const restoring = useBayaanAuthStore(
    store => store.status === 'initializing',
  );
  const [state, setState] = useState<MyReflectionsState>({kind: 'loading'});
  const [attempt, setAttempt] = useState(0);
  /** The refresh or "Show more" running, one at a time. */
  const [busy, setBusy] = useState<'refresh' | 'more' | null>(null);
  const running = useRef<object | null>(null);
  /** The quiet refresh running; anything the reader does ends it. */
  const quiet = useRef<object | null>(null);
  const drop = useCallback(() => {
    running.current = null;
    quiet.current = null;
    setBusy(null);
  }, []);

  useEffect(() => {
    if (!restoring && account === null) {
      setState({kind: 'signIn', reason: 'signed_out'});
      return;
    }
    setState({kind: 'loading'});
    if (restoring) return;
    let current = true;
    reflectionInteractions.getMyReflections(1).then(
      result => {
        if (current) setState(firstPage(result));
      },
      error => {
        if (!current) return;
        setState(
          error instanceof ReflectActionError && error.needsSignIn
            ? {kind: 'signIn', reason: error.code as SignInReason}
            : {kind: 'error'},
        );
      },
    );
    return () => {
      current = false;
      drop();
    };
  }, [account, restoring, attempt, drop]);

  const reload = useCallback(() => setAttempt(value => value + 1), []);

  /** Asks for a page while the list stays; a failure leaves it as it was. */
  const ask = useCallback(
    async (
      kind: 'refresh' | 'more',
      page: number,
      show: (result: MyReflectionsPage) => void,
    ) => {
      const request = {};
      running.current = request;
      quiet.current = null;
      setBusy(kind);
      try {
        const result = await reflectionInteractions.getMyReflections(page);
        if (running.current === request) show(result);
      } catch (error) {
        if (running.current === request) {
          showReflectActionFailure(error, t('myReflections.loadFailed'));
        }
      } finally {
        if (running.current === request) drop();
      }
    },
    [drop, t],
  );

  const refresh = useCallback(
    () => ask('refresh', 1, result => setState(firstPage(result))),
    [ask],
  );

  const stateRef = useRef(state);
  stateRef.current = state;
  const foreground = useAppForeground();
  useScreenFocusEffect(
    useCallback(() => {
      if (!foreground || running.current) return;
      if (stateRef.current.kind === 'error') reload();
      // Opening the page loads it already.
      if (stateRef.current.kind !== 'ready') return;
      const request = {};
      quiet.current = request;
      reflectionInteractions.getMyReflections(1).then(
        result => {
          if (quiet.current !== request) return;
          quiet.current = null;
          setState(previous => refreshed(previous, result));
        },
        // Nobody asked for it: the list stays as it is.
        () => undefined,
      );
    }, [foreground, reload]),
  );

  const next =
    state.kind === 'ready'
      ? Math.floor(state.covered / MY_REFLECTIONS_PAGE_SIZE) + 1
      : 1;
  const loadMore = useCallback(() => {
    if (running.current) return;
    ask('more', next, result =>
      setState(previous => {
        if (previous.kind !== 'ready') return previous;
        const listed = new Set(previous.reflections.map(item => item.id));
        return {
          kind: 'ready',
          reflections: [
            ...previous.reflections,
            ...result.reflections.filter(item => !listed.has(item.id)),
          ],
          covered: next * MY_REFLECTIONS_PAGE_SIZE,
          more: next < result.pages,
        };
      }),
    );
  }, [ask, next]);

  /** `saved` is what QuranReflect holds now, or null when unread. */
  const showSaved = useCallback(
    (saved: MyReflection | null) => {
      if (!saved) {
        refresh();
        return;
      }
      drop();
      setState(previous =>
        previous.kind === 'ready'
          ? {
              ...previous,
              reflections: previous.reflections.map(item =>
                item.id === saved.id ? saved : item,
              ),
            }
          : previous,
      );
    },
    [drop, refresh],
  );

  const showDeleted = useCallback(
    (id: string) => {
      drop();
      setState(previous =>
        // A refresh may have left it out already.
        previous.kind === 'ready' &&
        previous.reflections.some(item => item.id === id)
          ? {
              ...previous,
              reflections: previous.reflections.filter(item => item.id !== id),
              covered: Math.max(previous.covered - 1, 0),
            }
          : previous,
      );
    },
    [drop],
  );

  return {
    state,
    hasMore: state.kind === 'ready' && state.more,
    refreshing: busy === 'refresh',
    loadingMore: busy === 'more',
    reload,
    refresh,
    loadMore,
    showSaved,
    showDeleted,
  };
}
