// @ai-generated
/**
 * One Idempotency-Key per text the reader posts. The same text keeps its
 * key however often it is sent again, so the backend replays the first
 * attempt's result, or answers that it is still checking it, instead of
 * posting twice.
 *
 * A text whose outcome is unknown keeps its key for the rest of the app
 * session, in memory, by where it is posted (`scope`: a post's comments, an
 * ayah) and its text: editing it and coming back to the same text, or
 * leaving the form and writing the same text again, sends the same key.
 * The backend holds such a key for up to 10 minutes and keeps claims per
 * account, so another account sending it is a new write. A text that went
 * through, or a new text, gets a new key.
 */
import {useCallback, useMemo, useRef} from 'react';
import {newIdempotencyKey} from '@/services/reflections/reflectionInteractions';

/** Keys of texts whose outcome is unknown, by scope and text. */
const heldKeys = new Map<string, string>();

function heldId(scope: string, text: string): string {
  return `${scope}\u0000${text}`;
}

/** Forgets every held key (tests). */
export function forgetHeldIdempotencyKeys(): void {
  heldKeys.clear();
}

export function useIdempotencyKey(scope: string): {
  /** The key to send `text` with. */
  keyFor: (text: string) => string;
  /** The last text's outcome is unknown: it keeps its key for good. */
  hold: () => void;
  /** The last text went through: the next one gets a new key. */
  posted: () => void;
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
  const posted = useCallback(() => {
    if (current.current) heldKeys.delete(current.current.id);
    current.current = null;
  }, []);
  return useMemo(() => ({keyFor, hold, posted}), [keyFor, hold, posted]);
}
