// @ai-generated
/**
 * The signed-in reader's own QuranReflect reflections, for the My
 * reflections page: loaded page by page, refreshed on a pull, and updated in
 * place when one is edited or deleted, so the list keeps its scroll
 * position.
 *
 * It starts over when the reader signs in, out, or as another account; an
 * answer to anything asked before that is dropped. So is a page on its way
 * when a reflection is edited or deleted: it may show it as it was.
 */
import {useCallback, useEffect, useRef, useState} from 'react';
import {useTranslation} from 'react-i18next';
import {useCurrentAccount} from '@/services/reflections/accountSwitch';
import {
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
      /** The last page loaded. */
      page: number;
      /** The page "Show more" asks for. */
      next: number;
      pages: number;
    };

function firstPage(result: MyReflectionsPage): MyReflectionsState {
  return {kind: 'ready', ...result, page: 1, next: 2};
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
  const drop = useCallback(() => {
    running.current = null;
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

  const next = state.kind === 'ready' ? state.next : 1;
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
          page: next,
          next: next + 1,
          pages: result.pages,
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
        previous.kind === 'ready'
          ? {
              ...previous,
              reflections: previous.reflections.filter(item => item.id !== id),
              // The rest moved up: the next page's first one is now on the
              // last page loaded, so that page is asked for again.
              next:
                previous.page < previous.pages ? previous.page : previous.next,
            }
          : previous,
      );
    },
    [drop],
  );

  return {
    state,
    hasMore: state.kind === 'ready' && state.next <= state.pages,
    refreshing: busy === 'refresh',
    loadingMore: busy === 'more',
    reload,
    refresh,
    loadMore,
    showSaved,
    showDeleted,
  };
}
