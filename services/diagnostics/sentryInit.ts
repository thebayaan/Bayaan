// @ai TECH_DEBT #287: the one Sentry.init of the process, for both JS roots.
//
// Sentry.init used to run only at the module scope of `app/_layout.tsx`, the
// phone root. Android Auto starts the headless car root (`CarRoot`, which
// `entry.ts` registers) when the phone app is not open, and that process never
// loads `app/_layout.tsx`: its boot breadcrumbs, `slow-cold-start` and
// `boot_hook` reports were lost. Now `entry.ts` calls initSentry() before it
// registers the car root, and `app/_layout.tsx` calls it where the block was.
// The first call initializes; later calls do nothing.
//
// The options block is upstream's, moved verbatim from `app/_layout.tsx`, with
// Qariah's options spread last (TECH_DEBT #243). Upstream has the same gap.

import * as Sentry from '@sentry/react-native';
import Constants from 'expo-constants';
import {
  qariahSentryOptions,
  initQariahSentryScope,
} from '@/services/diagnostics/qariahSentryOptions';

let initialized = false;

// Narrows the `any`-typed expoConfig.extra.version without an `as` cast.
function isVersionInfo(
  value: unknown,
): value is {semanticVersion: string; buildNumber: string | number} {
  if (value == null || typeof value !== 'object') return false;
  const v = value as Record<string, unknown>;
  return (
    typeof v.semanticVersion === 'string' &&
    (typeof v.buildNumber === 'string' || typeof v.buildNumber === 'number')
  );
}

/** Initializes Sentry once per process. Off when `EXPO_PUBLIC_ANALYTICS_ENABLED` is 'false'. */
export function initSentry(): void {
  if (initialized) return;
  initialized = true;
  const analyticsEnabled =
    process.env.EXPO_PUBLIC_ANALYTICS_ENABLED !== 'false';
  if (!analyticsEnabled) return;

  // Explicit release + dist tagging. Android events were landing with no
  // release (`release: None`), so crashes/ANRs couldn't be tied to a build.
  // Derive both from the build-time version injected into
  // expoConfig.extra.version by scripts/generate-version.js — reliable on both
  // platforms, unlike Sentry's native auto-detection. `undefined` is a safe
  // no-op (Sentry falls back to auto-detect), so a missing manifest can't
  // regress the current behavior.
  const rawVersion: unknown = Constants.expoConfig?.extra?.version;
  const versionInfo = isVersionInfo(rawVersion) ? rawVersion : undefined;
  const appId =
    Constants.expoConfig?.ios?.bundleIdentifier ??
    Constants.expoConfig?.android?.package;
  // Require appId too — without it the template literal would stringify
  // `undefined` into the release name (e.g. "undefined@2.2.1+935"). Falling
  // back to an undefined release is the safe no-op (Sentry auto-detects).
  const sentryRelease =
    versionInfo != null && appId != null
      ? `${appId}@${versionInfo.semanticVersion}+${versionInfo.buildNumber}`
      : undefined;
  const sentryDist =
    versionInfo?.buildNumber != null
      ? String(versionInfo.buildNumber)
      : undefined;

  Sentry.init({
    dsn: process.env.EXPO_PUBLIC_SENTRY_DSN ?? '',
    tracesSampleRate: 0.2,
    enableAutoSessionTracking: true,
    release: sentryRelease,
    dist: sentryDist,
    // Qariah: the Qariah options win (services/diagnostics/qariahSentryOptions.ts).
    ...qariahSentryOptions(),
  });
  initQariahSentryScope();
}
