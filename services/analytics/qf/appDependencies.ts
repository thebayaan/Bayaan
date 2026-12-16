import {Platform} from 'react-native';
import * as Crypto from 'expo-crypto';
import {createMMKV} from 'react-native-mmkv';
import branding from '@/config/branding';
import {bayaanAuthConfig} from '@/config/bayaanAuth';
import i18n from '@/i18n';
import {getBayaanSession} from '@/services/auth/bayaanSessionStorage';
import {mushafVerseMapService} from '@/services/mushaf/MushafVerseMapService';
import {usePlayerStore} from '@/services/player/store/playerStore';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {readVersionInfo} from '@/utils/appVersion';
import {getIsTablet} from '@/utils/responsive';
import type {AnalyticsDependencies} from './index';
import {readQfAnalyticsConfig} from './qfAnalyticsConfig';
import {MAX_RANDOM} from './qfIdentity';
import {createQfTransport} from './qfTransport';

function buildId(): string {
  const info = readVersionInfo();
  if (!info) return 'dev';
  const hash = info.gitHash ? `.${info.gitHash.slice(0, 7)}` : '';
  return `${info.semanticVersion}+${info.buildNumber}${hash}`;
}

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
      buildId: buildId(),
      urlScheme: branding.urlScheme,
      now: Date.now,
      randomInt,
      uuid: () => Crypto.randomUUID(),
    },
    reader: {
      getVerseKeysForPage: page =>
        mushafVerseMapService.getOrderedVerseKeysForPage(page),
      getSettings() {
        const settings = useMushafSettingsStore.getState();
        return {
          readingMode:
            settings.viewMode === 'list' ? 'verse-by-verse' : 'arabic',
          rewayahId: settings.rewayah,
          mushafRenderer: settings.mushafRenderer,
        };
      },
    },
    getPlaybackRate: () => usePlayerStore.getState().playback.rate,
  };
}
