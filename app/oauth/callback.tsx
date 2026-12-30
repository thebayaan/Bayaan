import React, {useEffect, useRef} from 'react';
import {Alert, Text, View} from 'react-native';
import * as Linking from 'expo-linking';
import {useRouter} from 'expo-router';
import {useTranslation} from 'react-i18next';
import {
  BayaanAuthError,
  bayaanAuthService,
} from '@/services/auth/bayaanAuthService';
import {inAppSignInPending} from '@/services/auth/authReturnTarget'; // @ai
import i18n from '@/i18n'; // @ai
import {useBayaanAuthStore} from '@/store/bayaanAuthStore';
import {showToast} from '@/utils/toastUtils'; // @ai

const CALLBACK_URL_WAIT_MS = 2_000;

// A failed callback must not disturb an existing session: any app or web page
// can open bayaan://oauth/callback, so a forged or stale link would otherwise
// drop a signed-in user into guest scope until restart.
function reportCallbackFailure(code: string, attempt: number): void {
  const auth = useBayaanAuthStore.getState();
  if (auth.status === 'authenticated') return;
  // @ai-start
  // The user pressed Cancel on the consent screen: back to Settings, still
  // signed out, with no error message.
  if (code === 'access_denied') {
    auth.setSignedOut(attempt);
    return;
  }
  // @ai-end
  auth.setError(code, attempt);
}

// @ai-start
/**
 * A sign-in that took over the reader's session, or its restore at startup,
 * failed: often a renewal the app was restarted during (Android can kill it
 * while the browser is open). The session they still have is put back;
 * without one, the failure is reported. They are told only of a sign-in they
 * started (`accepted`) and did not cancel: a used or forged link that opened
 * the app is none.
 */
async function putSessionBack(
  code: string,
  attempt: number,
  accepted: boolean,
) {
  const stored = await bayaanAuthService.storedSession().catch(() => null);
  const auth = useBayaanAuthStore.getState();
  if (attempt !== auth.authAttempt) return;
  if (!stored) {
    reportCallbackFailure(code, attempt);
    return;
  }
  // Restored, not signed in: `signing_in` to `authenticated` is counted as a
  // sign-in (qfAnalytics).
  auth.setAuthenticated(stored.profile, auth.setInitializing());
  if (accepted && code !== 'access_denied' && code !== 'superseded')
    showToast(i18n.t('settings:qfAccount.signInFailed'), undefined, 'error');
}
// @ai-end

export default function OAuthCallbackScreen() {
  const router = useRouter();
  const {t} = useTranslation('settings');
  const currentUrl = Linking.useLinkingURL();
  const callbackHandled = useRef(false);

  useEffect(() => {
    if (callbackHandled.current) {
      return;
    }

    const auth = useBayaanAuthStore.getState();
    // @ai: whether this callback superseded a session or its restore. Never
    // after a sign-out: what is still stored then is not to be signed in.
    let tookOver = Boolean(currentUrl) && auth.status === 'initializing';
    let accepted = false; // @ai: it answers a sign-in started on this device.
    let attempt = tookOver
      ? auth.setSigningIn() // Cold-start callback supersedes startup restore.
      : auth.authAttempt;

    if (!currentUrl) {
      const timeout = setTimeout(() => {
        if (attempt !== useBayaanAuthStore.getState().authAttempt) return;
        callbackHandled.current = true;
        reportCallbackFailure('malformed_callback', attempt);
        router.replace('/(tabs)/(d.settings)');
      }, CALLBACK_URL_WAIT_MS);

      return () => clearTimeout(timeout);
    }

    callbackHandled.current = true;

    // @ai-start
    // A sign-in started from a screen (a QuranReflect action) owns the
    // attempt this route shares, and returns to that screen; Settings and
    // cold starts land in Settings.
    const inApp = inAppSignInPending();
    const finish = () => {
      if (inApp && router.canGoBack()) router.back();
      else router.replace('/(tabs)/(d.settings)');
    };
    // @ai-end

    bayaanAuthService
      .handleCallbackUrl(currentUrl, () => {
        accepted = true; // @ai
        const current = useBayaanAuthStore.getState();
        if (
          !inApp && // @ai: the in-app sign-in already owns this attempt
          attempt === current.authAttempt &&
          current.status !== 'signing_in'
        ) {
          tookOver = current.status === 'authenticated'; // @ai
          // Only a verified pending state may supersede optimistic restore.
          attempt = current.setSigningIn();
        }
      })
      .then(session => {
        if (attempt !== useBayaanAuthStore.getState().authAttempt) return;
        useBayaanAuthStore
          .getState()
          .setAuthenticated(session.profile, attempt);
        finish(); // @ai
      })
      .catch(error => {
        if (attempt !== useBayaanAuthStore.getState().authAttempt) return;
        // @ai-start
        let code =
          error instanceof BayaanAuthError ? error.code : 'auth_failed';
        // The in-app sign-in that started a renewal tells the reader itself.
        if (!inApp && code === 'account_mismatch') {
          // That session was revoked and never saved. Told here, it needs no
          // error on top.
          Alert.alert(
            i18n.t('sheets:reflectionActions.accountMismatchTitle'),
            i18n.t('sheets:reflectionActions.accountMismatchMessage'),
          );
          code = 'access_denied';
        }
        if (tookOver) {
          putSessionBack(code, attempt, accepted).finally(finish);
          return;
        }
        reportCallbackFailure(code, attempt);
        finish();
        // @ai-end
      });
  }, [currentUrl, router]);

  return (
    <View style={{flex: 1, alignItems: 'center', justifyContent: 'center'}}>
      <Text>{t('qfAccount.completingSignIn')}</Text>
    </View>
  );
}
