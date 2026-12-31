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
  sameAccountSince,
  useAccountSwitch,
} from '@/services/reflections/accountSwitch';
import {
  ReflectActionError,
  writeMayHaveLanded,
} from '@/services/reflections/reflectionInteractions';
import {showToast} from '@/utils/toastUtils';
import {confirmEditUnconfirmed, writeOutcomeUnknown} from './draftGuards';
import {forgetIdempotencyKey, idempotencyKeyFor} from './idempotencyKeys';

/** A text that may be posted already. */
export interface UnconfirmedText {
  text: string;
  /** Its outcome can no longer be told: sending it again cannot help. */
  final: boolean;
}

export type WriteState =
  | {phase: 'idle' | 'sent' | 'failed'; unconfirmed: null}
  /** `unconfirmed`: the text sent again, until its answer. */
  | {phase: 'sending'; unconfirmed: UnconfirmedText | null}
  | {phase: 'unconfirmed'; unconfirmed: UnconfirmedText};

export type WriteEvent =
  | {type: 'send'}
  | {type: 'sent'}
  | {type: 'refused'}
  | {type: 'unknown'; text: string; final: boolean}
  /** Another account, or the reader edits an unconfirmed text. */
  | {type: 'reset'};

export const IDLE_WRITE: WriteState = {phase: 'idle', unconfirmed: null};

export function writeReducer(state: WriteState, event: WriteEvent): WriteState {
  switch (event.type) {
    case 'send':
      return {phase: 'sending', unconfirmed: state.unconfirmed};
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
      }
    | {scope?: undefined; messages?: undefined}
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

  const send = useCallback(
    async (text: string) => {
      if (request.isRunning() || current.current.unconfirmed?.final) return;
      // Those of this press: a form can be given another post meanwhile.
      const {
        scope,
        messages,
        send: write,
        onSent,
        onFailed,
      } = latestOptions.current;
      const isLatest = request.start();
      const sameAccount = sameAccountSince();
      dispatch({type: 'send'});
      let result: Result;
      try {
        result = await write(
          text,
          scope === undefined ? '' : idempotencyKeyFor(scope, text),
        );
      } catch (error) {
        if (!sameAccount() || !isLatest()) return;
        request.drop();
        if (scope !== undefined && writeMayHaveLanded(error)) {
          dispatch({type: 'unknown', text, final: writeOutcomeUnknown(error)});
          showUnconfirmed(error, messages);
        } else {
          dispatch({type: 'refused'});
          onFailed(error, {open: mounted.current});
        }
        return;
      }
      if (!sameAccount()) return;
      const open = isLatest() && mounted.current;
      if (isLatest()) {
        request.drop();
        if (open && scope !== undefined) forgetIdempotencyKey(scope, text);
        dispatch({type: 'sent'});
      }
      onSent(result, {text, open});
    },
    [dispatch, request],
  );

  const editAnyway = useCallback(() => {
    const asked = current.current.unconfirmed;
    if (!asked) return;
    confirmEditUnconfirmed(() => {
      // Answered, or another account's, while the question was open.
      const now = current.current;
      if (now.phase !== 'unconfirmed' || now.unconfirmed !== asked) return;
      const {scope} = latestOptions.current;
      // The same text keeps its key: only an edited one is new. Once the
      // outcome can no longer be told, the key is dropped: the reader chose
      // to write it again.
      if (asked.final && scope !== undefined) {
        forgetIdempotencyKey(scope, asked.text);
      }
      dispatch({type: 'reset'});
    }, asked.final);
  }, [dispatch]);

  const confirmPosted = useCallback(() => {
    const {scope} = latestOptions.current;
    const posted = current.current.unconfirmed;
    if (posted && scope !== undefined) forgetIdempotencyKey(scope, posted.text);
    // A "Send again" still running no longer owns the form.
    request.drop();
    dispatch({type: 'reset'});
  }, [dispatch, request]);

  return useMemo(
    () => ({
      phase: state.phase,
      sending: state.phase === 'sending',
      unconfirmed: state.unconfirmed,
      send,
      editAnyway,
      confirmPosted,
    }),
    [confirmPosted, editAnyway, send, state],
  );
}
