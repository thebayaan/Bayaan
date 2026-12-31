// @ai-generated
/**
 * Says whether an answer still counts, for a view that asks more than once.
 * Starting a request takes the place of the one before it, and `drop` ends
 * it without a new one (the list was reloaded, another account signed in):
 * the answer to a request that no longer counts must change nothing.
 *
 * The running request is held in a ref, so `isRunning` also blocks a second
 * press that comes before the first one renders. Unmounting does not drop
 * it: a view whose answers must not count then calls `drop` itself.
 */
import {useMemo, useRef} from 'react';

export interface LatestRequest {
  /** Starts a request; the result says whether it is still the latest. */
  start: () => () => boolean;
  /** Ends the running request: once it is answered, or to ignore it. */
  drop: () => void;
  isRunning: () => boolean;
}

export function useLatestRequest(): LatestRequest {
  const running = useRef<object | null>(null);
  return useMemo(
    () => ({
      start: () => {
        const request = {};
        running.current = request;
        return () => running.current === request;
      },
      drop: () => {
        running.current = null;
      },
      isRunning: () => running.current !== null,
    }),
    [],
  );
}
