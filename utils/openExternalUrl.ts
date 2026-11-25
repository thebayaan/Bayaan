import {Alert, Linking} from 'react-native';
import * as Sentry from '@sentry/react-native';
import i18n from '@/i18n';

/**
 * Open an external URL safely.
 *
 * `Linking.openURL` returns a promise that REJECTS when the platform declines
 * to open the URL. Calling it bare from an `onPress` therefore produces an
 * unhandled promise rejection and the user sees nothing happen at all — that
 * is Sentry QARIAHV2-1Y ("Unable to open URL: https://quranreflect.com/posts/…",
 * production, iOS 26.6), first seen on 3.2.0+1705.
 *
 * Note this is NOT the `canOpenURL` trap Sprint 32 fixed for mailto — these are
 * plain https links, which `canOpenURL` would happily approve. The failure is at
 * open time, so the only correct handling is catching the rejection.
 *
 * We still report to Sentry so the underlying cause stays diagnosable, but as a
 * HANDLED exception with its own scope, so it no longer reads as a crash.
 *
 * Fire-and-forget by design: it handles its own failure, so it returns void
 * rather than a promise and callers can invoke it directly from `onPress`.
 */
export function openExternalUrl(
  url: string,
  destinationLabel: string = i18n.t('qariah:links.thisLink'),
): void {
  Linking.openURL(url).catch((error: unknown) => {
    Sentry.captureException(error, {
      tags: {scope: 'external-link'},
      extra: {url},
      level: 'warning',
      // #1077: a handled failure gets its own Sentry issue. With the default
      // grouping it joined QARIAHV2-1Y (the unhandled error), and the triage
      // read that issue as still open after the fix shipped.
      fingerprint: ['external-link-open-failed'],
    });
    Alert.alert(
      i18n.t('qariah:links.openFailedTitle'),
      i18n.t('qariah:links.openFailedBody', {destination: destinationLabel}),
    );
  });
}
