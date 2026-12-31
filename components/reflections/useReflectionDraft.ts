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
import {
  doubtIdempotencyKey,
  forgetIdempotencyKey,
  holdIdempotencyKey,
  isKeyRemembered,
} from './idempotencyKeys';
import type {RestoredText, UnconfirmedText} from './useGuardedWrite';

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

/** How far a phone's clock may be ahead of QuranReflect's. */
const CLOCK_MARGIN_MS = 10 * 60 * 1000;

/**
 * The reader deleted or rewrote their reflection `posted` on this verse: its
 * text can be posted anew. When it is the one a saved draft was sent as, the
 * draft was posted, so it goes too. An older one with the same text says
 * nothing about the one sent since: that keeps its key and stays locked, or
 * it could be posted twice. When the clocks are too close to tell, the
 * draft's outcome is unknown for good: sending it again could report the
 * removed one as sent.
 */
export function forgetPostedReflection(
  verseKey: string,
  posted: {body: string; createdAt: string},
): void {
  const text = posted.body.trim();
  const accountId = currentAccount();
  const draft = accountId === null ? undefined : draftOf(accountId, verseKey);
  const isDraft = draft?.sent !== undefined && draft.text.trim() === text;
  const sent = isDraft
    ? draft.sent
    : draft?.earlier?.text === text
      ? draft.earlier
      : undefined;
  const {markSent, remove, forgetEarlier} = useReflectionDraftsStore.getState();
  if (accountId !== null && sent) {
    const age = sent.at - Date.parse(posted.createdAt);
    if (!(age <= CLOCK_MARGIN_MS)) return;
    if (age > 0) {
      const scope = reflectionScope(verseKey);
      holdIdempotencyKey(scope, text, sent.key, sent.at);
      doubtIdempotencyKey(scope, text);
      if (isDraft) markSent(accountId, verseKey, {...sent, final: true});
      return;
    }
  }
  forgetIdempotencyKey(reflectionScope(verseKey), text);
  if (accountId === null || !sent) return;
  if (isDraft) remove(accountId, verseKey);
  else forgetEarlier(accountId, verseKey);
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
  const first = [before, draft?.earlier].find(item => item?.key === key);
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
    if (!earlier) return;
    const {text, key, at} = earlier;
    holdIdempotencyKey(reflectionScope(verseKey), text, key, at);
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
      sentAt: at,
    };
  }, [draft]);
  return {text: draft?.text ?? '', setText, unlock, restored, post};
}
