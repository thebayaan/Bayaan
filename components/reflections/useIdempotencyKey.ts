// @ai-generated
/**
 * One Idempotency-Key per text the reader posts. The same text keeps its
 * key however often it is sent again (after a timeout, say), so the backend
 * replays the first attempt's result instead of posting twice. A changed
 * text, or a post that went through, starts a new key.
 */
import {useCallback, useMemo, useRef} from 'react';
import {newIdempotencyKey} from '@/services/reflections/reflectionInteractions';

export function useIdempotencyKey(): {
  /** The key to send `text` with. */
  keyFor: (text: string) => string;
  /** The text was posted: the next one gets a new key. */
  posted: () => void;
} {
  const current = useRef<{text: string; key: string} | null>(null);
  const keyFor = useCallback((text: string) => {
    if (current.current?.text !== text) {
      current.current = {text, key: newIdempotencyKey()};
    }
    return current.current.key;
  }, []);
  const posted = useCallback(() => {
    current.current = null;
  }, []);
  return useMemo(() => ({keyFor, posted}), [keyFor, posted]);
}
