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
import {bayaanAuthConfig} from '@/config/bayaanAuth';
import {
  BayaanAuthError,
  bayaanAuthService,
} from '@/services/auth/bayaanAuthService';
import {BayaanBffClient} from '@/services/auth/bayaanBffClient';
import {getBayaanSession} from '@/services/auth/bayaanSessionStorage';
import {beginInAppSignIn} from '@/services/auth/authReturnTarget';
import {useBayaanAuthStore} from '@/store/bayaanAuthStore';
import {showToast} from '@/utils/toastUtils';
import {ReflectActionError} from './reflectionInteractions';
import {resetReflectionLikes} from './reflectionLikes';

export type SignInReason = 'signed_out' | 'scope_required';

/** Outcomes that are not failures: a cancel, or a newer attempt won. */
function quietCode(error: unknown): boolean {
  return (
    error instanceof BayaanAuthError &&
    (error.code === 'access_denied' || error.code === 'superseded')
  );
}

/**
 * Signs in with Quran ID; resolves true once signed in. Like Settings, it
 * owns an auth attempt, which the Android callback route shares, so neither
 * supersedes the other and the route can finish. It marks itself as an
 * in-app sign-in, so that route returns to this screen, not Settings.
 *
 * A reader already signed in keeps the current session until the new one
 * exists, so a cancel changes nothing; the replaced session is then signed
 * out on the backend. That new session must be the same account: Quran ID
 * may still be signed in as someone else in the browser, and switching
 * accounts here would skip the sign-out that clears the old account's data.
 * Another account is refused before anything is saved.
 */
export async function signInWithQuranId(): Promise<boolean> {
  const auth = useBayaanAuthStore.getState();
  // Still restoring the session: it may be signed in already.
  if (auth.status === 'initializing') return false;
  const ended = beginInAppSignIn();
  try {
    if (auth.status === 'authenticated' && auth.profile) {
      return await renewSession(auth.profile.accountId);
    }
    return await signInSignedOut();
  } finally {
    ended();
  }
}

async function renewSession(accountId: string): Promise<boolean> {
  const previous = await getBayaanSession().catch(() => null);
  // Own an attempt without leaving the signed-in state the reader is in.
  const attempt = useBayaanAuthStore.getState().invalidateAttempt();
  try {
    const session = await bayaanAuthService.signIn({keepAccountId: accountId});
    const auth = useBayaanAuthStore.getState();
    auth.setAuthenticated(session.profile, attempt);
    if (useBayaanAuthStore.getState().authAttempt !== attempt) return false;
    if (previous && previous.token !== session.token) {
      new BayaanBffClient(bayaanAuthConfig.apiUrl)
        .logout(previous.token)
        .catch(() => undefined);
    }
    // A new session (e.g. with the new scopes) asks for likes again.
    resetReflectionLikes();
    return true;
  } catch (error) {
    if (error instanceof BayaanAuthError && error.code === 'account_mismatch') {
      Alert.alert(
        i18n.t('sheets:reflectionActions.accountMismatchTitle'),
        i18n.t('sheets:reflectionActions.accountMismatchMessage'),
      );
    } else if (!quietCode(error)) {
      showToast(i18n.t('settings:qfAccount.signInFailed'), undefined, 'error');
    }
    return false;
  }
}

async function signInSignedOut(): Promise<boolean> {
  const attempt = useBayaanAuthStore.getState().setSigningIn();
  try {
    const session = await bayaanAuthService.signIn();
    useBayaanAuthStore.getState().setAuthenticated(session.profile, attempt);
    return useBayaanAuthStore.getState().authAttempt === attempt;
  } catch (error) {
    if (quietCode(error)) {
      useBayaanAuthStore.getState().setSignedOut(attempt);
      return false;
    }
    useBayaanAuthStore
      .getState()
      .setError(
        error instanceof BayaanAuthError ? error.code : 'sign_in_failed',
        attempt,
      );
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
        ? i18n.t('sheets:reflectionActions.rateLimited')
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
