// @ai-generated
/**
 * Sends what the reader wrote, once per press, and says where it stands: a
 * reflection, a comment, a report, an edit. Every form sends through here,
 * so a race found in one of them is fixed for all.
 *
 *     idle → sending → sent | unconfirmed | failed
 *
 * With a `scope`, sending twice would post twice. The text then goes with an
 * Idempotency-Key, and when its outcome is unknown (no answer, the backend
 * failed upstream, or the first attempt is still being checked) it may be
 * posted already: it is `unconfirmed`, and the form locks it. Sending it
 * again keeps its key, so it can only replay the first attempt; being
 * refused then does not unlock it, as the first attempt may still have gone
 * through. Editing it asks first (`editAnyway`), and the same text keeps its
 * key even then. Once the backend says the outcome can no longer be told
 * (`final`), sending it again cannot tell more: it is refused here, and
 * editing starts with a new key.
 *
 * A text that was sent before the form opened, and may be posted, comes in as
 * `restored` (a draft saved on the device): it starts out unconfirmed.
 *
 * Without a `scope`, sending twice is harmless (a report counts once, an
 * edit saves the same text), so nothing locks and every error is a failure.
 *
 * Whose answer counts:
 * - Another account signed in since: nobody's. The write starts over for it,
 *   and the answer to what the previous account sent is dropped.
 * - `confirmPosted` was called since (a reload lists the text): the write no
 *   longer owns the form. A failure is dropped; a success still reaches
 *   `onSent`, with `open: false`.
 * - The form closed since: `onSent` and `onFailed` are still called, with
 *   `open: false`, and an unknown outcome is still shown. The key stays held,
 *   as the reader never saw the answer in the form.
 */
import {useCallback, useEffect, useMemo, useRef, useState} from 'react';
import {useLatestRequest} from '@/hooks/useLatestRequest';
import i18n from '@/i18n';
import {
  lastSignedInAccount,
  sameAccountSince,
  useAccountSwitch,
} from '@/services/reflections/accountSwitch';
import {
  ReflectActionError,
  writeMayHaveLanded,
} from '@/services/reflections/reflectionInteractions';
import {showToast} from '@/utils/toastUtils';
import {confirmEditUnconfirmed, writeOutcomeUnknown} from './draftGuards';
import {
  doubtHeldKey,
  forgetIdempotencyKey,
  heldKeyOf,
  holdIdempotencyKey,
  isKeyUncertain,
  isOlderThanSend,
  isRemovedSince,
  mayBePosted,
  namePost,
  startSend,
  watchOtherSends,
  type PostRef,
} from './idempotencyKeys';

/** A text that may be posted already. */
export interface UnconfirmedText {
  text: string;
  /** Its outcome can no longer be told: sending it again cannot help. */
  final: boolean;
}

/** An unconfirmed text of an earlier form, with the key it was sent with. */
export interface RestoredText extends UnconfirmedText {
  idempotencyKey: string;
  /** When it was first sent, epoch ms. */
  sentAt: number;
}

export type WriteState =
  | {phase: 'idle' | 'sent' | 'failed'; unconfirmed: null}
  /** `unconfirmed`: the text sent again, until its answer. */
  | {phase: 'sending'; unconfirmed: UnconfirmedText | null}
  | {phase: 'unconfirmed'; unconfirmed: UnconfirmedText};

export type WriteEvent =
  /** `again`: the unconfirmed text, when that is what is sent. */
  | {type: 'send'; again: UnconfirmedText | null}
  | {type: 'sent'}
  | {type: 'refused'}
  | {type: 'unknown'; text: string; final: boolean}
  /** Another account, or the reader edits an unconfirmed text. */
  | {type: 'reset'};

export const IDLE_WRITE: WriteState = {phase: 'idle', unconfirmed: null};

export function writeReducer(state: WriteState, event: WriteEvent): WriteState {
  switch (event.type) {
    case 'send':
      return {phase: 'sending', unconfirmed: event.again};
    case 'sent':
      return {phase: 'sent', unconfirmed: null};
    case 'refused':
      return state.unconfirmed
        ? {phase: 'unconfirmed', unconfirmed: state.unconfirmed}
        : {phase: 'failed', unconfirmed: null};
    case 'unknown':
      return {
        phase: 'unconfirmed',
        unconfirmed: {text: event.text, final: event.final},
      };
    case 'reset':
      return IDLE_WRITE;
  }
}

/** What the reader is told about a text that may be posted. */
export interface UnconfirmedMessages {
  title: string;
  maybeSent: string;
  /** The backend is still checking the first attempt. */
  stillChecking: string;
  outcomeUnknown: string;
}

interface WriteOptions<Result> {
  send: (text: string, idempotencyKey: string) => Promise<Result>;
  /** `open`: the form is still there, and this answer is still its own. */
  onSent: (result: Result, sent: {text: string; open: boolean}) => void;
  onFailed: (error: unknown, failed: {open: boolean}) => void;
}

export type GuardedWriteOptions<Result> = WriteOptions<Result> &
  (
    | {
        /** Where the text is posted, for its Idempotency-Key. */
        scope: string;
        messages: UnconfirmedMessages;
        restored?: RestoredText | null;
        /** The posts listed now, to tell an older one from the one sent. */
        listed?: () => readonly PostRef[] | null;
        /** The post an answer reports, when it names one. */
        postedId?: (result: Result) => string | null;
        /** The reader chose to edit this unconfirmed text. */
        onEdit?: (unconfirmed: UnconfirmedText) => void;
      }
    | {
        scope?: undefined;
        messages?: undefined;
        restored?: undefined;
        listed?: undefined;
        postedId?: undefined;
        onEdit?: undefined;
      }
  );

export interface GuardedWrite {
  phase: WriteState['phase'];
  sending: boolean;
  /** The text that may be posted, which the form locks; null when none. */
  unconfirmed: UnconfirmedText | null;
  /** Sends `text`, unless a send runs or its outcome is unknown for good. */
  send: (text: string) => Promise<void>;
  /** Asks, then unlocks the unconfirmed text for editing. */
  editAnyway: () => void;
  /** The unconfirmed text turned out to be posted (a reload lists it). */
  confirmPosted: () => void;
  /**
   * The reader removed or rewrote `post`, a post of theirs with this text: it
   * can be posted anew. Not when it is another one than the text sent since;
   * and when that is unclear, the reader is asked before the text goes out.
   * `accountId`: whose it was, when another account may have signed in since.
   */
  forgetPosted: (
    text: string,
    post: PostRef,
    accountId?: string | null,
  ) => void;
}

function showUnconfirmed(error: unknown, messages: UnconfirmedMessages): void {
  if (writeOutcomeUnknown(error)) {
    showToast(messages.title, messages.outcomeUnknown, 'error');
  } else if (
    error instanceof ReflectActionError &&
    error.code === 'in_progress'
  ) {
    showToast(
      i18n.t('sheets:reflectionActions.stillSendingTitle'),
      messages.stillChecking,
      'none',
    );
  } else {
    showToast(messages.title, messages.maybeSent, 'error');
  }
}

export function useGuardedWrite<Result>(
  options: GuardedWriteOptions<Result>,
): GuardedWrite {
  const latestOptions = useRef(options);
  latestOptions.current = options;
  const request = useLatestRequest();
  const [state, setState] = useState<WriteState>(IDLE_WRITE);
  // Written with every event, so an answer reads where the write stands now
  // and not where it stood when it last rendered.
  const current = useRef(state);
  const dispatch = useCallback((event: WriteEvent) => {
    current.current = writeReducer(current.current, event);
    setState(current.current);
  }, []);
  const mounted = useRef(true);
  useEffect(() => {
    mounted.current = true;
    return () => {
      mounted.current = false;
    };
  }, []);
  // The previous account's text is not this one's to send, least of all one
  // that may already be posted.
  useAccountSwitch(() => {
    request.drop();
    dispatch({type: 'reset'});
  });

  // Until this form sends something itself, a text sent before it opened is
  // the unconfirmed one.
  const {scope: ownScope, restored = null} = options;
  const unconfirmedNow = useCallback(
    () =>
      current.current.phase === 'idle'
        ? (latestOptions.current.restored ?? null)
        : current.current.unconfirmed,
    [],
  );
  useEffect(() => {
    if (!restored || ownScope === undefined) return;
    holdIdempotencyKey(ownScope, restored.text, {
      key: restored.idempotencyKey,
      at: restored.sentAt,
    });
  }, [ownScope, restored]);

  const send = useCallback(
    async (text: string) => {
      const again = unconfirmedNow();
      if (request.isRunning() || again?.final) return;
      // Those of this press: a form can be given another post meanwhile.
      const {
        scope,
        messages,
        send: write,
        listed,
        postedId,
        onSent,
        onFailed,
      } = latestOptions.current;
      if (scope !== undefined && isKeyUncertain(scope, text)) {
        dispatch({type: 'unknown', text, final: true});
        showToast(messages.title, messages.outcomeUnknown, 'error');
        return;
      }
      const isLatest = request.start();
      const sameAccount = sameAccountSince();
      dispatch({type: 'send', again});
      const sending =
        scope === undefined ? null : startSend(scope, text, listed?.() ?? null);
      const othersMayPost = sending && watchOtherSends(sending.held);
      let result: Result;
      try {
        result = await write(text, sending?.held.key ?? '');
      } catch (error) {
        const mayHaveLanded = writeMayHaveLanded(error);
        const locked = othersMayPost?.() ?? false;
        sending?.settle(mayHaveLanded);
        if (!sameAccount() || !isLatest()) return;
        request.drop();
        if (scope !== undefined && mayHaveLanded) {
          const final =
            writeOutcomeUnknown(error) || isKeyUncertain(scope, text);
          dispatch({type: 'unknown', text, final});
          showUnconfirmed(error, messages);
        } else {
          // Refused, but another send of this text may have posted it.
          dispatch(
            locked && scope !== undefined
              ? {type: 'unknown', text, final: isKeyUncertain(scope, text)}
              : {type: 'refused'},
          );
          onFailed(error, {open: mounted.current});
        }
        return;
      }
      sending?.settle(true);
      const id = postedId?.(result) ?? null;
      if (sending && scope !== undefined && isRemovedSince(sending.held, id)) {
        // The answer reports a post the reader removed meanwhile.
        if (!sameAccount() || !isLatest()) return;
        request.drop();
        dispatch({type: 'unknown', text, final: true});
        if (messages) {
          showToast(messages.title, messages.outcomeUnknown, 'error');
        }
        return;
      }
      if (sending && id !== null) namePost(sending.held, id);
      if (!sameAccount()) return;
      const open = isLatest() && mounted.current;
      if (isLatest()) {
        request.drop();
        if (open && scope !== undefined) forgetIdempotencyKey(scope, text);
        dispatch({type: 'sent'});
      }
      onSent(result, {text, open});
    },
    [dispatch, request, unconfirmedNow],
  );

  const editAnyway = useCallback(() => {
    const asked = unconfirmedNow();
    if (!asked) return;
    const {scope: askedScope} = latestOptions.current;
    const final =
      asked.final ||
      (askedScope !== undefined && isKeyUncertain(askedScope, asked.text));
    confirmEditUnconfirmed(() => {
      // Answered, or another account's, while the question was open.
      if (request.isRunning() || unconfirmedNow() !== asked) return;
      const {scope, onEdit} = latestOptions.current;
      // The same text keeps its key: only an edited one is new. Once the
      // outcome can no longer be told, the key is dropped: the reader chose
      // to write it again.
      if (final && scope !== undefined) {
        forgetIdempotencyKey(scope, asked.text);
      }
      onEdit?.({...asked, final});
      dispatch({type: 'reset'});
    }, final);
  }, [dispatch, request, unconfirmedNow]);

  const confirmPosted = useCallback(() => {
    const {scope} = latestOptions.current;
    const posted = unconfirmedNow();
    if (posted && scope !== undefined) forgetIdempotencyKey(scope, posted.text);
    // A "Send again" still running no longer owns the form.
    request.drop();
    dispatch({type: 'reset'});
  }, [dispatch, request, unconfirmedNow]);

  const forgetPosted = useCallback(
    (text: string, post: PostRef, accountId = lastSignedInAccount()) => {
      const {scope} = latestOptions.current;
      const held =
        scope === undefined ? undefined : heldKeyOf(scope, text, accountId);
      if (scope === undefined || !held) return;
      if (!mayBePosted(held) || held.made === post.id) {
        // A send still running with this key reports the removed post.
        doubtHeldKey(held, post);
        forgetIdempotencyKey(scope, text, accountId);
        return;
      }
      if (held.made !== null || isOlderThanSend(held, post)) return;
      doubtHeldKey(held, post);
      if (
        accountId === lastSignedInAccount() &&
        !request.isRunning() &&
        unconfirmedNow()?.text === text
      ) {
        dispatch({type: 'unknown', text, final: true});
      }
    },
    [dispatch, request, unconfirmedNow],
  );

  const unconfirmed = state.phase === 'idle' ? restored : state.unconfirmed;
  return useMemo(
    () => ({
      phase: state.phase,
      sending: state.phase === 'sending',
      unconfirmed,
      send,
      editAnyway,
      confirmPosted,
      forgetPosted,
    }),
    [confirmPosted, editAnyway, forgetPosted, send, state.phase, unconfirmed],
  );
}
