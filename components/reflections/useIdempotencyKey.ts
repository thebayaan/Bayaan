// @ai-generated
/**
 * One Idempotency-Key per text the reader posts. The same text keeps its
 * key however often it is sent again, so the backend replays the first
 * attempt's result, or answers that it is still checking it, instead of
 * posting twice.
 *
 * A text keeps its key from the moment it is sent, for the rest of the app
 * session, in memory, by the account sending it, where it is posted
 * (`scope`: a post's comments, an ayah) and its text: sending it again
 * after an edit back to it, or from a form opened again while the first
 * send still runs, uses the same key. The backend holds such a key per
 * account too and never writes with it twice; after a refusal it lets the
 * same key write again.
 *
 * A new text gets a new key, and so does a text the reader saw go through
 * (`posted`) or released after the backend said its outcome can no longer be
 * told (`release`), or whose comment the reader deleted (`forget`). One that
 * went through after its form closed keeps its key, on purpose: the reader
 * never saw it, and sending it again shows that result. So the same text is
 * not posted a second time there even when the reader means to; telling the
 * two apart is not worth the risk of posting twice by accident.
 */
import {useCallback, useEffect, useMemo, useRef} from 'react';
import {lastSignedInAccount} from '@/services/reflections/accountSwitch';
import {newIdempotencyKey} from '@/services/reflections/reflectionInteractions';

/** Keys of texts sent and not settled, by account, scope and text. */
const heldKeys = new Map<string, string>();

function heldId(scope: string, text: string): string {
  return [lastSignedInAccount() ?? '', scope, text].join('\u0000');
}

/**
 * The reader deleted or rewrote what they posted with this text: no key
 * replays it any more, so the same text can be posted anew.
 */
export function forgetHeldKey(scope: string, text: string): void {
  heldKeys.delete(heldId(scope, text));
}

/** Where a reflection is posted: the ayah it is about, e.g. "2:255". */
export function reflectionScope(verseKey: string): string {
  return `reflection:${verseKey}`;
}

/** Forgets every held key (tests). */
export function forgetHeldIdempotencyKeys(): void {
  heldKeys.clear();
}

export function useIdempotencyKey(scope: string): {
  /** The key to send `text` with; it is held from now on. */
  keyFor: (text: string) => string;
  /** The last text went through: the next one gets a new key. */
  posted: () => void;
  /**
   * The reader chose to write the last text again although it may be
   * posted (`outcome_unknown`): its key is dropped, and the next send of
   * any text, the same one included, gets a new key.
   */
  release: () => void;
  /** The reader deleted their comment with this text: it can be posted anew. */
  forget: (text: string) => void;
} {
  const lastId = useRef<string | null>(null);
  const scopeRef = useRef(scope);
  scopeRef.current = scope;
  const mounted = useRef(true);
  useEffect(() => {
    mounted.current = true;
    return () => {
      mounted.current = false;
    };
  }, []);
  const keyFor = useCallback((text: string) => {
    const id = heldId(scopeRef.current, text);
    lastId.current = id;
    const key = heldKeys.get(id) ?? newIdempotencyKey();
    heldKeys.set(id, key);
    return key;
  }, []);
  const settle = useCallback(() => {
    if (!mounted.current || lastId.current === null) return;
    heldKeys.delete(lastId.current);
    lastId.current = null;
  }, []);
  const forget = useCallback((text: string) => {
    forgetHeldKey(scopeRef.current, text);
  }, []);
  return useMemo(
    () => ({keyFor, posted: settle, release: settle, forget}),
    [keyFor, settle, forget],
  );
}
