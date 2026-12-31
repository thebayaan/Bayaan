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
  doubtHeldKey,
  forgetIdempotencyKey,
  heldKeyOf,
  holdIdempotencyKey,
  isKeyRemembered,
  isRemovedSince,
  type PostRef,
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
 * it could be posted twice. The id tells them apart once an answer named it,
 * and the time it was posted before that. When the clocks are too close to
 * tell, the reader is asked before the text goes out again, also after a
 * restart: its key could only report the removed one as sent.
 */
export function forgetPostedReflection(
  verseKey: string,
  posted: PostRef & {body: string},
): void {
  const text = posted.body.trim();
  const scope = reflectionScope(verseKey);
  const accountId = currentAccount();
  if (accountId === null) return;
  const {doubtEarlier, forgetEarlier, markSent, remove} =
    useReflectionDraftsStore.getState();
  const draft = draftOf(accountId, verseKey);
  const sent = draft?.text.trim() === text ? draft.sent : undefined;
  const earlier = draft?.earlier?.text === text ? draft.earlier : undefined;
  // Not held yet when the form was not open since the app started.
  const saved = sent ?? earlier;
  if (saved) holdIdempotencyKey(scope, text, saved);
  const held = heldKeyOf(scope, text);
  if (!held) return;
  const age = held.at - Date.parse(posted.createdAt);
  const isThisOne = held.made === posted.id;
  const isAnother = held.made === null ? !(age <= CLOCK_MARGIN_MS) : !isThisOne;
  if (held.open && isAnother) return;
  doubtHeldKey(held, posted);
  if (held.open && !isThisOne && age > 0) {
    if (sent) markSent(accountId, verseKey, {...sent, final: true});
    if (earlier) doubtEarlier(accountId, verseKey);
    return;
  }
  forgetIdempotencyKey(scope, text);
  if (sent) remove(accountId, verseKey);
  else if (earlier) forgetEarlier(accountId, verseKey);
}

/**
 * Posts the draft with `post`, keeping on the device what is known about it:
 * that it may be posted from before it is sent, until the answer. It follows
 * the account that sent it, whoever is signed in by then, and also when the
 * form is closed. A draft that was discarded or changed meanwhile is left
 * alone.
 */
async function postDraft<Result extends {id: string | null}>(
  verseKey: string,
  key: string,
  post: () => Promise<Result>,
): Promise<Result> {
  const accountId = currentAccount();
  if (accountId === null) return post();
  const {markSent, remove} = useReflectionDraftsStore.getState();
  const draft = draftOf(accountId, verseKey);
  const before = draft?.sent ?? null;
  const held = heldKeyOf(reflectionScope(verseKey), draft?.text.trim() ?? '');
  // The backend counts from the first time the key was sent.
  const sent: SentDraft = {key, at: held?.at ?? Date.now()};
  markSent(accountId, verseKey, sent);
  const stillSent = () => {
    const now = draftOf(accountId, verseKey)?.sent;
    return now?.key === key ? now : null;
  };
  try {
    const result = await post();
    // Unless it reports a reflection the reader removed meanwhile.
    if (stillSent() && !(held && isRemovedSince(held, result.id))) {
      remove(accountId, verseKey);
    }
    return result;
  } catch (error) {
    const now = stillSent();
    if (now) {
      if (!writeMayHaveLanded(error)) {
        // Refused: not posted now. A first attempt may still have been, and
        // its outcome may have become unknown for good meanwhile.
        markSent(accountId, verseKey, before && {...before, final: now.final});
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
  post: <Result extends {id: string | null}>(
    key: string,
    post: () => Promise<Result>,
  ) => Promise<Result>;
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
    holdIdempotencyKey(reflectionScope(verseKey), earlier.text, earlier);
  }, [earlier, verseKey]);
  const post = useCallback(
    <Result extends {id: string | null}>(
      key: string,
      send: () => Promise<Result>,
    ) => postDraft(verseKey, key, send),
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
