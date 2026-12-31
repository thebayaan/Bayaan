// @ai-generated
/**
 * The sign-in prompt for QuranReflect actions. Liking, commenting, writing
 * and reporting act as the reader, so a signed-out reader is asked to sign
 * in with Quran ID, and a reader whose session predates the `post` and
 * `comment` scopes is asked to sign in again (QF_REFLECT_SCOPE_REQUIRED),
 * instead of the action just failing.
 */
import {Alert} from 'react-native';
import i18n from '@/i18n';
import branding from '@/config/branding';
import {
  BayaanAuthError,
  bayaanAuthService,
} from '@/services/auth/bayaanAuthService';
import {beginInAppSignIn} from '@/services/auth/authReturnTarget';
import {renewSession, signInEndedQuietly} from '@/services/auth/sessionRenewal';
import {useBayaanAuthStore} from '@/store/bayaanAuthStore';
import {showToast} from '@/utils/toastUtils';
import {ReflectActionError} from './reflectionInteractions';
import {resetReflectionLikes} from './reflectionLikes';

export type SignInReason = 'signed_out' | 'scope_required';

/**
 * Signs in with Quran ID; resolves true once signed in. Like Settings, it
 * owns an auth attempt, which the Android callback route shares, so neither
 * supersedes the other and the route can finish. It marks itself as an
 * in-app sign-in, so that route returns to this screen, not Settings.
 *
 * A reader already signed in renews their session instead (sessionRenewal):
 * they stay signed in if it is cancelled, and it must be the same account.
 */
export async function signInWithQuranId(): Promise<boolean> {
  const auth = useBayaanAuthStore.getState();
  // Still restoring the session: it may be signed in already.
  if (auth.status === 'initializing') return false;
  const ended = beginInAppSignIn();
  try {
    if (auth.status === 'authenticated' && auth.profile) {
      const renewed = await renewSession(auth.profile.accountId, options =>
        bayaanAuthService.signIn(options),
      );
      // A new session (e.g. with the new scopes) asks for likes again.
      if (renewed) resetReflectionLikes();
      return renewed;
    }
    return await signInSignedOut();
  } finally {
    ended();
  }
}

async function signInSignedOut(): Promise<boolean> {
  const attempt = useBayaanAuthStore.getState().setSigningIn();
  try {
    const session = await bayaanAuthService.signIn();
    useBayaanAuthStore.getState().setAuthenticated(session.profile, attempt);
    return useBayaanAuthStore.getState().authAttempt === attempt;
  } catch (error) {
    const code =
      error instanceof BayaanAuthError ? error.code : 'sign_in_failed';
    if (signInEndedQuietly(code)) {
      useBayaanAuthStore.getState().setSignedOut(attempt);
      return false;
    }
    useBayaanAuthStore.getState().setError(code, attempt);
    showToast(i18n.t('settings:qfAccount.signInFailed'), undefined, 'error');
    return false;
  }
}

/**
 * Asks the reader to sign in (again); resolves true once signed in. Not
 * while the session is still being restored: it may be signed in already.
 */
export function promptReflectSignIn(reason: SignInReason): Promise<boolean> {
  if (isAuthPending()) return Promise.resolve(false);
  const again = reason === 'scope_required';
  return new Promise(resolve => {
    Alert.alert(
      i18n.t(
        again
          ? 'sheets:reflectionActions.signInAgainTitle'
          : 'sheets:reflectionActions.signInTitle',
      ),
      i18n.t(
        again
          ? 'sheets:reflectionActions.signInAgainMessage'
          : 'sheets:reflectionActions.signInMessage',
        {appName: branding.appName},
      ),
      [
        {
          text: i18n.t('sheets:reflectionActions.notNow'),
          style: 'cancel',
          onPress: () => resolve(false),
        },
        {
          text: i18n.t('sheets:reflectionActions.signIn'),
          onPress: () => {
            signInWithQuranId().then(resolve, () => resolve(false));
          },
        },
      ],
      {cancelable: true, onDismiss: () => resolve(false)},
    );
  });
}

/** When to try again: writing has hourly limits, so it can be long. */
function rateLimitedMessage(retryAfterMs: number | null): string {
  return retryAfterMs === null
    ? i18n.t('sheets:reflectionActions.rateLimited')
    : i18n.t('sheets:reflectionActions.rateLimitedFor', {
        count: Math.ceil(retryAfterMs / 60_000),
      });
}

/**
 * Shows a failed action: the sign-in prompt when signing in can fix it,
 * else a toast with `failedTitle`.
 */
export function showReflectActionFailure(
  error: unknown,
  failedTitle: string,
): void {
  if (error instanceof ReflectActionError && error.needsSignIn) {
    promptReflectSignIn(error.code as SignInReason).catch(() => undefined);
    return;
  }
  if (error instanceof ReflectActionError && error.code === 'in_progress') {
    // Not a failure: the first attempt is still being saved.
    showToast(
      i18n.t('sheets:reflectionActions.stillSendingTitle'),
      i18n.t('sheets:reflectionActions.stillSendingMessage'),
      'none',
    );
    return;
  }
  const message =
    error instanceof ReflectActionError
      ? error.code === 'network'
        ? i18n.t('sheets:reflectionActions.offline')
        : error.code === 'timeout'
          ? i18n.t('sheets:reflectionActions.timedOut')
          : error.code === 'rate_limited'
            ? rateLimitedMessage(error.retryAfterMs)
            : error.code === 'forbidden'
              ? i18n.t('sheets:reflectionActions.notAllowed')
              : error.code === 'disabled'
                ? i18n.t('sheets:reflectionActions.actionsOff')
                : undefined
      : undefined;
  showToast(failedTitle, message, 'error');
}

/** Whether the reader is signed in, as the app currently believes. */
export function isSignedIn(): boolean {
  return useBayaanAuthStore.getState().status === 'authenticated';
}

/** The session is still being restored at startup: actions wait for it. */
export function isAuthPending(): boolean {
  return useBayaanAuthStore.getState().status === 'initializing';
}
