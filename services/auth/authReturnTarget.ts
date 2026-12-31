// @ai-generated
/**
 * Where the Android sign-in callback route goes when it is done.
 *
 * Android delivers the Quran ID redirect as a deep link, which opens the
 * callback route on top of the screen the reader was on. A sign-in started
 * from a screen (a QuranReflect action) marks itself here while it runs, so
 * the route goes back to that screen; any other sign-in (Settings, or a
 * cold start that lost the mark with the process) lands in Settings, as
 * before. iOS returns from the browser without the route.
 */
let inAppSignIns = 0;

/** Marks an in-app sign-in; call the returned function once it ends. */
export function beginInAppSignIn(): () => void {
  inAppSignIns += 1;
  let ended = false;
  return () => {
    if (ended) return;
    ended = true;
    inAppSignIns -= 1;
  };
}

/** Whether an in-app sign-in is running (the callback goes back to it). */
export function inAppSignInPending(): boolean {
  return inAppSignIns > 0;
}
