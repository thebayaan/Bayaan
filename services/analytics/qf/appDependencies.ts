import {Platform} from 'react-native';
import * as Crypto from 'expo-crypto';
import {createMMKV} from 'react-native-mmkv';
import branding from '@/config/branding';
import {bayaanAuthConfig} from '@/config/bayaanAuth';
import i18n from '@/i18n';
import {getBayaanSession} from '@/services/auth/bayaanSessionStorage';
import {usePlayerStore} from '@/services/player/store/playerStore';
import {readVersionInfo} from '@/utils/appVersion';
import {getIsTablet} from '@/utils/responsive';
import type {AnalyticsDependencies} from './index';
import {analyticsBuildId, readQfAnalyticsConfig} from './qfAnalyticsConfig';
import {listeningRangeOf} from './listeningRange'; // @ai
import {MAX_RANDOM} from './qfIdentity';
import {readerDependencies} from './qfReaderDependencies'; // @ai
import {createQfTransport} from './qfTransport';

function device(): string | undefined {
  if (Platform.OS !== 'ios' && Platform.OS !== 'android') return undefined;
  return `${Platform.OS}/${getIsTablet() ? 'tablet' : 'mobile'}`;
}

function randomInt(): number {
  const bytes = Crypto.getRandomBytes(4);
  const value = new DataView(bytes.buffer, bytes.byteOffset, 4).getUint32(0);
  return (value % MAX_RANDOM) + 1;
}

export function createAnalyticsDependencies(): AnalyticsDependencies | null {
  const config = readQfAnalyticsConfig(
    {
      EXPO_PUBLIC_BAYAAN_QF_ANALYTICS_ENABLED:
        process.env.EXPO_PUBLIC_BAYAAN_QF_ANALYTICS_ENABLED,
      EXPO_PUBLIC_ANALYTICS_ENABLED: process.env.EXPO_PUBLIC_ANALYTICS_ENABLED,
      EXPO_PUBLIC_BAYAAN_API_KEY: process.env.EXPO_PUBLIC_BAYAAN_API_KEY,
    },
    bayaanAuthConfig.apiUrl,
  );
  if (!config.enabled) return null;
  const buildId = analyticsBuildId(readVersionInfo(), __DEV__);
  if (!buildId) return null;
  return {
    client: {
      storage: createMMKV({id: 'qf-analytics'}),
      transport: createQfTransport({apiUrl: config.apiUrl, getDevice: device}),
      apiKey: config.apiKey,
      async getSession() {
        const stored = await getBayaanSession();
        if (!stored || stored.expiresAt <= Date.now()) return null;
        return {token: stored.token, accountId: stored.profile.accountId};
      },
      getLocale: () => i18n.language || 'en',
      buildId,
      urlScheme: branding.urlScheme,
      now: Date.now,
      randomInt,
      uuid: () => Crypto.randomUUID(),
    },
    reader: readerDependencies, // @ai
    rangeOf: listeningRangeOf, // @ai
    getPlaybackRate: () => usePlayerStore.getState().playback.rate,
    // @ai-start
    // The mushaf reader's audio bar; its store is loaded on first use.
    getMushafPlaybackRate: () =>
      (
        require('@/store/mushafPlayerStore') as typeof import('@/store/mushafPlayerStore')
      ).useMushafPlayerStore.getState().rate,
    // @ai-end
  };
}
