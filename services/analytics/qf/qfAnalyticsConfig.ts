// @ai-generated
/**
 * Whether this build sends Quran Foundation analytics. All of these must
 * hold; the user's opt-out (Settings → Privacy) is checked separately, at
 * run time:
 *
 * - `EXPO_PUBLIC_BAYAAN_QF_ANALYTICS_ENABLED` is not `false`
 * - `EXPO_PUBLIC_ANALYTICS_ENABLED` is not `false` (the global analytics
 *   kill switch)
 * - a Bayaan API is configured (`branding.qfBffBase` or
 *   `EXPO_PUBLIC_BAYAAN_API_URL`) with `EXPO_PUBLIC_BAYAAN_API_KEY`, the
 *   credential of guest events. Forks without them send nothing.
 */
export interface QfAnalyticsConfig {
  enabled: boolean;
  apiUrl: string;
  apiKey: string;
}

/** Missing release metadata disables collection rather than mislabelling it. */
export function analyticsBuildId(
  info: import('@/utils/appVersion').BuildVersionInfo | undefined,
  development: boolean,
): string | null {
  if (!info?.semanticVersion.trim() || !String(info.buildNumber).trim())
    return development ? 'dev' : null;
  const hash = info.gitHash ? `.${info.gitHash.slice(0, 7)}` : '';
  return `${info.semanticVersion}+${info.buildNumber}${hash}`;
}

export interface QfAnalyticsEnv {
  EXPO_PUBLIC_BAYAAN_QF_ANALYTICS_ENABLED?: string;
  EXPO_PUBLIC_ANALYTICS_ENABLED?: string;
  EXPO_PUBLIC_BAYAAN_API_KEY?: string;
}

export function readQfAnalyticsConfig(
  env: QfAnalyticsEnv,
  apiUrl: string,
): QfAnalyticsConfig {
  const url = apiUrl.trim();
  const apiKey = env.EXPO_PUBLIC_BAYAAN_API_KEY?.trim() ?? '';
  const enabled =
    env.EXPO_PUBLIC_BAYAAN_QF_ANALYTICS_ENABLED?.trim().toLowerCase() !==
      'false' &&
    env.EXPO_PUBLIC_ANALYTICS_ENABLED?.trim().toLowerCase() !== 'false' &&
    url !== '' &&
    apiKey !== '';
  return enabled
    ? {enabled, apiUrl: url, apiKey}
    : {enabled, apiUrl: '', apiKey: ''};
}
