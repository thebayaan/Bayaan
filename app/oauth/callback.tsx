import React, {useEffect, useRef} from 'react';
import {Text, View} from 'react-native';
import * as Linking from 'expo-linking';
import {useRouter} from 'expo-router';
import {useTranslation} from 'react-i18next';
import {
  BayaanAuthError,
  bayaanAuthService,
} from '@/services/auth/bayaanAuthService';
import {inAppSignInPending} from '@/services/auth/authReturnTarget'; // @ai
import {useBayaanAuthStore} from '@/store/bayaanAuthStore';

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
    let attempt =
      currentUrl && auth.status === 'initializing'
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
        const current = useBayaanAuthStore.getState();
        if (
          !inApp && // @ai: the in-app sign-in already owns this attempt
          attempt === current.authAttempt &&
          current.status !== 'signing_in'
        ) {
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
        reportCallbackFailure(
          error instanceof BayaanAuthError ? error.code : 'auth_failed',
          attempt,
        );
        finish(); // @ai
      });
  }, [currentUrl, router]);

  return (
    <View style={{flex: 1, alignItems: 'center', justifyContent: 'center'}}>
      <Text>{t('qfAccount.completingSignIn')}</Text>
    </View>
  );
}
