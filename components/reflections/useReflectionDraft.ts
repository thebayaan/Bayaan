// @ai-generated
/**
 * The signed-in reader's draft of a reflection on one verse, saved on the
 * device as they type (reflectionDraftsStore).
 */
import {useCallback, useMemo} from 'react';
import {
  currentAccount,
  useCurrentAccount,
} from '@/services/reflections/accountSwitch';
import {writeMayHaveLanded} from '@/services/reflections/reflectionInteractions';
import {
  useReflectionDraftsStore,
  type SentDraft,
} from '@/store/reflectionDraftsStore';
import {writeOutcomeUnknown} from './draftGuards';
import type {RestoredText} from './useGuardedWrite';

/**
 * The backend remembers an Idempotency-Key for 7 days, and a text sent again
 * later would be posted again. A day's margin for a phone's clock.
 */
const KEY_REMEMBERED_MS = 6 * 24 * 60 * 60 * 1000;

function draftOf(accountId: string, verseKey: string) {
  return useReflectionDraftsStore.getState().drafts[accountId]?.[verseKey];
}

/** The reader threw the draft away. */
export function discardReflectionDraft(verseKey: string): void {
  const accountId = currentAccount();
  if (accountId === null) return;
  useReflectionDraftsStore.getState().remove(accountId, verseKey);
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
  const before = draftOf(accountId, verseKey)?.sent ?? null;
  const sent: SentDraft = before?.key === key ? before : {key, at: Date.now()};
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
      final: final === true || Date.now() - at > KEY_REMEMBERED_MS,
      idempotencyKey: key,
    };
  }, [draft]);
  return {text: draft?.text ?? '', setText, restored, post};
}
