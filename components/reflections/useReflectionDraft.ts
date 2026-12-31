// @ai-generated
/**
 * The signed-in reader's draft of a reflection on one verse, saved on the
 * device as they type (reflectionDraftsStore).
 */
import {useCallback, useEffect, useMemo} from 'react';
import {
  currentAccount,
  lastSignedInAccount,
  useCurrentAccount,
} from '@/services/reflections/accountSwitch';
import {writeMayHaveLanded} from '@/services/reflections/reflectionInteractions';
import {
  useReflectionDraftsStore,
  type SentDraft,
} from '@/store/reflectionDraftsStore';
import {writeOutcomeUnknown} from './draftGuards';
import {forgetIdempotencyKey, holdIdempotencyKey} from './idempotencyKeys';
import type {RestoredText, UnconfirmedText} from './useGuardedWrite';

/**
 * The backend remembers an Idempotency-Key for 7 days, and a text sent again
 * later would be posted again. A day's margin for a phone's clock.
 */
const KEY_REMEMBERED_MS = 6 * 24 * 60 * 60 * 1000;

function isKeyRemembered(sentAt: number): boolean {
  return Date.now() - sentAt <= KEY_REMEMBERED_MS;
}

/** Where a reflection is posted, for its Idempotency-Key. */
export function reflectionScope(verseKey: string): string {
  return `reflection:${verseKey}`;
}

function draftOf(accountId: string, verseKey: string) {
  return useReflectionDraftsStore.getState().drafts[accountId]?.[verseKey];
}

/**
 * The reader threw the draft away. Also once their session ended: the form
 * still shows them a text that may be posted.
 */
export function discardReflectionDraft(verseKey: string): void {
  const accountId = lastSignedInAccount();
  if (accountId === null) return;
  useReflectionDraftsStore.getState().remove(accountId, verseKey);
}

/**
 * The reader deleted or rewrote the reflection they posted with this text.
 * No key replays it any more, a saved draft's included: the same text can be
 * posted anew.
 */
export function forgetPostedReflection(verseKey: string, text: string): void {
  forgetIdempotencyKey(reflectionScope(verseKey), text);
  const accountId = currentAccount();
  if (accountId === null) return;
  useReflectionDraftsStore.getState().forgetPosted(accountId, verseKey, text);
}

/**
 * Posts the draft with `post`, keeping on the device what is known about it:
 * that it may be posted from before it is sent, until the answer. It follows
 * the account that sent it, whoever is signed in by then, and also when the
 * form is closed. A draft that was discarded or changed meanwhile is left
 * alone.
 */
async function postDraft<Result>(
  verseKey: string,
  key: string,
  post: () => Promise<Result>,
): Promise<Result> {
  const accountId = currentAccount();
  if (accountId === null) return post();
  const {markSent, remove} = useReflectionDraftsStore.getState();
  const draft = draftOf(accountId, verseKey);
  const before = draft?.sent ?? null;
  // Sent before with this key: the backend counts from the first time.
  const first = [before, draft?.earlier].find(
    item => item?.key === key && isKeyRemembered(item.at),
  );
  const sent: SentDraft = {key, at: first?.at ?? Date.now()};
  markSent(accountId, verseKey, sent);
  const isStillSent = () => draftOf(accountId, verseKey)?.sent?.key === key;
  try {
    const result = await post();
    if (isStillSent()) remove(accountId, verseKey);
    return result;
  } catch (error) {
    if (isStillSent()) {
      if (!writeMayHaveLanded(error)) {
        // Refused: not posted now. A first attempt may still have been.
        markSent(accountId, verseKey, before);
      } else if (writeOutcomeUnknown(error)) {
        markSent(accountId, verseKey, {...sent, final: true});
      }
    }
    throw error;
  }
}

export function useReflectionDraft(verseKey: string): {
  text: string;
  setText: (text: string) => void;
  /** The reader edits a text that may be posted. */
  unlock: (sent: UnconfirmedText) => void;
  /** The text when it was sent before and may be posted; null otherwise. */
  restored: RestoredText | null;
  post: <Result>(key: string, post: () => Promise<Result>) => Promise<Result>;
} {
  const accountId = useCurrentAccount();
  const draft = useReflectionDraftsStore(state =>
    accountId === null ? undefined : state.drafts[accountId]?.[verseKey],
  );
  const setText = useCallback(
    (text: string) => {
      if (accountId === null) return;
      useReflectionDraftsStore.getState().write(accountId, verseKey, text);
    },
    [accountId, verseKey],
  );
  const unlock = useCallback(
    (sent: UnconfirmedText) => {
      if (accountId === null) return;
      useReflectionDraftsStore.getState().unlock(accountId, verseKey, sent);
    },
    [accountId, verseKey],
  );
  const earlier = draft?.earlier;
  useEffect(() => {
    if (!earlier || !isKeyRemembered(earlier.at)) return;
    holdIdempotencyKey(reflectionScope(verseKey), earlier.text, earlier.key);
  }, [earlier, verseKey]);
  const post = useCallback(
    <Result>(key: string, send: () => Promise<Result>) =>
      postDraft(verseKey, key, send),
    [verseKey],
  );
  const restored = useMemo(() => {
    if (!draft?.sent) return null;
    const {key, at, final} = draft.sent;
    return {
      text: draft.text.trim(),
      final: final === true || !isKeyRemembered(at),
      idempotencyKey: key,
    };
  }, [draft]);
  return {text: draft?.text ?? '', setText, unlock, restored, post};
}
