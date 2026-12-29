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
import {useBayaanAuthStore} from '@/store/bayaanAuthStore';
import {showToast} from '@/utils/toastUtils';
import {ReflectActionError} from './reflectionInteractions';

export type SignInReason = 'signed_out' | 'scope_required';

/** Outcomes that are not failures: a cancel, or a newer attempt won. */
function quietCode(error: unknown): boolean {
  return (
    error instanceof BayaanAuthError &&
    (error.code === 'access_denied' || error.code === 'superseded')
  );
}

/**
 * Signs in with Quran ID; resolves true once signed in. A reader already
 * signed in keeps the current session until the new one exists, so a cancel
 * changes nothing; the replaced session is then signed out on the backend.
 */
export async function signInWithQuranId(): Promise<boolean> {
  const auth = useBayaanAuthStore.getState();
  if (auth.status === 'authenticated') {
    const previous = await getBayaanSession().catch(() => null);
    try {
      const session = await bayaanAuthService.signIn();
      useBayaanAuthStore.getState().setAuthenticated(session.profile);
      if (previous && previous.token !== session.token) {
        new BayaanBffClient(bayaanAuthConfig.apiUrl)
          .logout(previous.token)
          .catch(() => undefined);
      }
      return true;
    } catch (error) {
      if (!quietCode(error)) {
        showToast(
          i18n.t('settings:qfAccount.signInFailed'),
          undefined,
          'error',
        );
      }
      return false;
    }
  }
  const attempt = auth.setSigningIn();
  try {
    const session = await bayaanAuthService.signIn();
    useBayaanAuthStore.getState().setAuthenticated(session.profile, attempt);
    return true;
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

/** Asks the reader to sign in (again); resolves true once signed in. */
export function promptReflectSignIn(reason: SignInReason): Promise<boolean> {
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
  const message =
    error instanceof ReflectActionError
      ? error.code === 'network'
        ? i18n.t('sheets:reflectionActions.offline')
        : error.code === 'rate_limited'
        ? i18n.t('sheets:reflectionActions.rateLimited')
        : error.code === 'forbidden'
        ? i18n.t('sheets:reflectionActions.notAllowed')
        : undefined
      : undefined;
  showToast(failedTitle, message, 'error');
}

/** Whether the reader is signed in, as the app currently believes. */
export function isSignedIn(): boolean {
  return useBayaanAuthStore.getState().status === 'authenticated';
}
