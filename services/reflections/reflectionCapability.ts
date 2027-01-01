// @ai-generated
/**
 * Whether the Bayaan backend offers QuranReflect likes, comments, writing
 * and reports (`/v1/qf/reflect`) on this deployment. The app builds with
 * them, but the backend turns them on separately
 * (QF_REFLECT_INTERACTIONS_ENABLED), so the app offers them only once the
 * backend says so:
 *
 * - Every reflections page (`GET /v1/qf/reflections`) says it in
 *   `data.interactions`; the newest answer counts. Until one arrived, and
 *   from a backend that does not send it, the actions stay hidden. The
 *   reader's own author key says so too, where Settings asked for it first
 *   (ownAuthor.ts).
 * - An action answered with 503 QF_REFLECT_DISABLED, or a 404 without
 *   QuranReflect's "not found" code (a backend without these routes), turns
 *   them off for the rest of the session, whatever later pages say.
 *
 * Kept in memory for the session only; it has no dependencies, so the
 * provider and the client can both report to it.
 */
import {create} from 'zustand';

interface ReflectCapabilityState {
  /** The newest answer about them; null before the first. */
  offered: boolean | null;
  /** An action found them off: hidden until the app starts again. */
  off: boolean;
}

export const useReflectCapabilityStore = create<ReflectCapabilityState>(() => ({
  offered: null,
  off: false,
}));

/** A reflections page, or an answered action route, said whether it does. */
export function recordInteractionsOffered(offered: boolean): void {
  if (useReflectCapabilityStore.getState().offered !== offered) {
    useReflectCapabilityStore.setState({offered});
  }
}

/** An action found them off on this backend: hide them for the session. */
export function turnInteractionsOff(): void {
  if (!useReflectCapabilityStore.getState().off) {
    useReflectCapabilityStore.setState({off: true});
  }
}

/** Whether the backend offers the actions, as far as the app knows. */
export function interactionsOffered(
  state: ReflectCapabilityState = useReflectCapabilityStore.getState(),
): boolean {
  return state.offered === true && !state.off;
}
