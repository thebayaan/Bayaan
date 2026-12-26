import React, {useCallback, useRef, useState} from 'react';
import {Alert, Pressable, Text, View} from 'react-native';
import {ScaledSheet, moderateScale} from '@/utils/scale';
import Color from 'color';
import {useTheme} from '@/hooks/useTheme';
import {waitUntil} from '@/utils/waitUntil';
import {useTranslation} from 'react-i18next';
import i18n from '@/i18n';
import {bayaanAuthConfig} from '@/config/bayaanAuth';
import {
  BayaanAuthError,
  bayaanAuthService,
} from '@/services/auth/bayaanAuthService';
import {useBayaanAuthStore} from '@/store/bayaanAuthStore';
import type {Theme} from '@/utils/themeUtils';
import {QfSyncStatusRow} from './QfSyncStatusRow';
import {qfSyncLifecycle} from '@/services/sync/qfSyncLifecycle';
import {purgeAccountLibrary} from '@/services/library/qfAccountLibrary';
import {qfSettingsSyncLifecycle} from '@/services/settings/qfSettingsSyncLifecycle';
import {qfSyncDatabaseService} from '@/services/sync/qfSyncDatabaseService';
import {qfAnalytics} from '@/services/analytics/qf';
import {guarded} from '@/services/analytics/qf/guarded';
import {qfActivityDayTracker} from '@/services/sync/qfActivityDayTracker';
// @ai-start
import {QuranIdMark} from './quran-id/QuranIdMark';
import {SignInWithQuranIdButton} from './quran-id/SignInWithQuranIdButton';

// Side of the Quran ID mark beside the card title.
const MARK_SIZE = 20;
// @ai-end

// How long sign-out waits for queued edits to reach QF before purging.
const SIGN_OUT_FLUSH_MS = 5_000;
// Its own budget: the flush above may have used all of its own.
const SIGN_OUT_PURGE_MS = 5_000; // @ai

// Resolves true only when the user accepts losing changes not yet synced.
function confirmUnsyncedSignOut(count: number): Promise<boolean> {
  return new Promise(resolve => {
    Alert.alert(
      i18n.t('settings:qfAccount.unsyncedTitle'),
      i18n.t('settings:qfAccount.unsyncedMessage', {count}),
      [
        {
          text: i18n.t('common:actions.cancel'),
          style: 'cancel',
          onPress: () => resolve(false),
        },
        {
          text: i18n.t('settings:qfAccount.signOut'),
          style: 'destructive',
          onPress: () => resolve(true),
        },
      ],
      {cancelable: true, onDismiss: () => resolve(false)},
    );
  });
}

export function QfAccountCard() {
  const {theme} = useTheme();
  const {t} = useTranslation('settings');
  const styles = createStyles(theme);
  const {status, profile, errorCode, setSigningIn, setSignedOut, setError} =
    useBayaanAuthStore();

  const signIn = useCallback(async () => {
    const attempt = setSigningIn();
    try {
      const session = await bayaanAuthService.signIn();
      useBayaanAuthStore.getState().setAuthenticated(session.profile, attempt);
    } catch (error) {
      const code =
        error instanceof BayaanAuthError ? error.code : 'sign_in_failed';
      // @ai-start
      // Cancel on the consent screen or closing the browser is a normal
      // outcome: stay signed out with the button, and show no error.
      if (code === 'access_denied') {
        setSignedOut(attempt);
        return;
      }
      // @ai-end
      setError(code, attempt);
    }
  }, [setError, setSignedOut, setSigningIn]);

  const runSignOut = useCallback(async () => {
    const {authAttempt, profile: original} = useBayaanAuthStore.getState();
    const accountId = original?.accountId;
    const deadline = Date.now() + SIGN_OUT_FLUSH_MS;
    // Only warn about edits still queued after the bounded sync wait.
    qfSyncLifecycle.requestSync();
    await waitUntil(
      deadline,
      qfSyncLifecycle.waitForIdle(),
      qfActivityDayTracker.flush(),
    );
    // Expiry still needs the original account's cleanup; a new login wins.
    const superseded = (owner = authAttempt) => {
      const current = useBayaanAuthStore.getState();
      return (
        current.authAttempt !== owner && current.status === 'authenticated'
      );
    };
    if (superseded()) return;
    if (accountId) {
      const unsynced = (
        await qfSyncDatabaseService.getOutboxEntries(accountId).catch(() => [])
      ).length;
      if (superseded()) return;
      if (unsynced > 0 && !(await confirmUnsyncedSignOut(unsynced))) return;
    }
    if (superseded()) return;
    guarded(qfAnalytics.checkpointAll); // @ai
    qfAnalytics.track('sign_out', {method: 'quran_foundation'});
    const attempt = useBayaanAuthStore.getState().invalidateAttempt();
    // Only the network waits inside the stops can expire, not local cleanup.
    await Promise.allSettled([
      qfSyncLifecycle.stop(deadline),
      qfSettingsSyncLifecycle.stop(true, deadline),
      waitUntil(deadline, qfAnalytics.flush()),
    ]);
    if (superseded(attempt)) return;
    // @ai-start
    // With analytics off, the account's undelivered events can be purged
    // only while its session is valid. Returns at once with analytics on.
    await waitUntil(Date.now() + SIGN_OUT_PURGE_MS, qfAnalytics.purgeAccount());
    if (superseded(attempt)) return;
    // @ai-end
    if (accountId) qfActivityDayTracker.clearAccount(accountId);
    try {
      await bayaanAuthService.logout();
    } catch {
      // Logout attempts local cleanup even when remote revocation is offline.
      // Do not leak its rejection from a native press handler.
    }
    try {
      // Like Quran.com web, a signed-out account leaves no copy on a shared
      // device; the next sign-in pulls it again.
      if (accountId) {
        await qfSyncDatabaseService.purgeAccountData(accountId);
      }
    } catch (error) {
      console.error('[QfAccountCard] Account data purge failed:', error);
    }
    try {
      if (accountId) await purgeAccountLibrary(accountId);
    } catch (error) {
      console.error('[QfAccountCard] Library purge failed:', error);
    } finally {
      setSignedOut(attempt);
    }
  }, [setSignedOut]);

  const signOutInFlight = useRef(false);
  const [signingOut, setSigningOut] = useState(false);
  const signOut = useCallback(async () => {
    // Also block presses before the disabled state renders.
    if (signOutInFlight.current) return;
    signOutInFlight.current = true;
    setSigningOut(true);
    try {
      await runSignOut();
    } finally {
      signOutInFlight.current = false;
      setSigningOut(false);
    }
  }, [runSignOut]);

  // @ai-start
  // The kit allows the mark alone only beside the words "Quran ID".
  const header = (
    <View style={styles.header}>
      <QuranIdMark size={MARK_SIZE} />
      <Text style={styles.title}>{t('qfAccount.title')}</Text>
    </View>
  );
  // @ai-end

  if (!bayaanAuthConfig.qfSyncEnabled) {
    return (
      <View style={styles.card}>
        {header}
        <Text style={styles.description}>{t('qfAccount.notEnabled')}</Text>
        <QfSyncStatusRow />
      </View>
    );
  }

  return (
    <View style={styles.card}>
      {header}
      {status === 'authenticated' && profile ? (
        <>
          <Text style={styles.description}>
            {profile.email
              ? t('qfAccount.signedInAs', {email: profile.email})
              : t('qfAccount.signedIn')}
          </Text>
          <QfSyncStatusRow />
          <Pressable
            style={styles.button}
            onPress={signOut}
            disabled={signingOut}>
            <Text style={styles.buttonText}>{t('qfAccount.signOut')}</Text>
          </Pressable>
        </>
      ) : (
        <>
          <Text style={styles.description}>{t('qfAccount.signInPrompt')}</Text>
          <QfSyncStatusRow />
          {status === 'error' && errorCode ? (
            <Text style={styles.error}>{t('qfAccount.signInFailed')}</Text>
          ) : null}
          <SignInWithQuranIdButton
            size="md"
            onPress={signIn}
            loading={status === 'signing_in'}
          />
        </>
      )}
    </View>
  );
}

const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    card: {
      backgroundColor: Color(theme.colors.text).alpha(0.04).toString(),
      borderRadius: moderateScale(14),
      borderWidth: 1,
      borderColor: Color(theme.colors.text).alpha(0.06).toString(),
      padding: moderateScale(14),
    },
    header: {
      flexDirection: 'row',
      alignItems: 'center',
      gap: moderateScale(8),
    },
    title: {
      flexShrink: 1,
      fontSize: moderateScale(14),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
    },
    description: {
      marginTop: moderateScale(4),
      fontSize: moderateScale(11.5),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.textSecondary,
      lineHeight: moderateScale(17),
    },
    error: {
      marginTop: moderateScale(8),
      fontSize: moderateScale(11),
      fontFamily: 'Manrope-Medium',
      color: theme.colors.error,
    },
    button: {
      marginTop: moderateScale(12),
      alignItems: 'center',
      justifyContent: 'center',
      minHeight: moderateScale(38),
      borderRadius: moderateScale(12),
      backgroundColor: theme.colors.text,
    },
    buttonText: {
      fontSize: moderateScale(12.5),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.background,
    },
  });
