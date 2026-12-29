// @ai-generated
/**
 * One Idempotency-Key per text the reader posts. The same text keeps its
 * key however often it is sent again, so the backend replays the first
 * attempt's result, or answers that it is still checking it, instead of
 * posting twice.
 *
 * A text whose outcome is unknown keeps its key for the rest of the app
 * session, in memory, by the account sending it, where it is posted
 * (`scope`: a post's comments, an ayah) and its text: editing it and coming
 * back to the same text, or leaving the form and writing the same text
 * again, sends the same key. The backend holds such a key per account too
 * and never writes with it again. A text that went through,
 * a new text, or a text released after the backend said its outcome can no
 * longer be told (`release`), gets a new key.
 */
import {useCallback, useMemo, useRef} from 'react';
import {lastSignedInAccount} from '@/services/reflections/accountSwitch';
import {newIdempotencyKey} from '@/services/reflections/reflectionInteractions';

/** Keys of texts whose outcome is unknown, by account, scope and text. */
const heldKeys = new Map<string, string>();

/**
 * Keys whose text went through or was released: an earlier send of the same
 * key that fails late must not bring them back.
 */
const settledKeys = new Set<string>();

function heldId(scope: string, text: string): string {
  return [lastSignedInAccount() ?? '', scope, text].join('\u0000');
}

/** Forgets every held key (tests). */
export function forgetHeldIdempotencyKeys(): void {
  heldKeys.clear();
  settledKeys.clear();
}

export function useIdempotencyKey(scope: string): {
  /** The key to send `text` with. */
  keyFor: (text: string) => string;
  /** The last text's outcome is unknown: it keeps its key for good. */
  hold: () => void;
  /**
   * `hold` for the text last given a key, for when its answer comes: it
   * still holds that text's key after the form closed, another account
   * signed in or another text got a key, unless that key was settled
   * since (`posted`, `release`).
   */
  holdLater: () => () => void;
  /** The last text went through: the next one gets a new key. */
  posted: () => void;
  /**
   * The reader chose to write the last text again although it may be
   * posted (`outcome_unknown`): its key is dropped, and the next send of
   * any text, the same one included, gets a new key.
   */
  release: () => void;
} {
  const current = useRef<{id: string; key: string} | null>(null);
  const scopeRef = useRef(scope);
  scopeRef.current = scope;
  const keyFor = useCallback((text: string) => {
    const id = heldId(scopeRef.current, text);
    if (current.current?.id !== id) {
      current.current = {id, key: heldKeys.get(id) ?? newIdempotencyKey()};
    }
    return current.current.key;
  }, []);
  const hold = useCallback(() => {
    if (current.current) heldKeys.set(current.current.id, current.current.key);
  }, []);
  const holdLater = useCallback(() => {
    const sent = current.current;
    return () => {
      if (sent && !settledKeys.has(sent.key)) heldKeys.set(sent.id, sent.key);
    };
  }, []);
  const posted = useCallback(() => {
    if (current.current) {
      heldKeys.delete(current.current.id);
      settledKeys.add(current.current.key);
    }
    current.current = null;
  }, []);
  return useMemo(
    () => ({keyFor, hold, holdLater, posted, release: posted}),
    [keyFor, hold, holdLater, posted],
  );
}
