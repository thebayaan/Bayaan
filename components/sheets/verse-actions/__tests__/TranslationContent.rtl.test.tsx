// @ai-generated
/**
 * Per-translation RTL in an LTR UI (`en`): an Urdu/Arabic downloaded
 * translation renders RTL (`writingDirection: 'rtl'`, `textAlign: 'right'`)
 * both as a secondary translation and when switched to active, while bundled
 * English translations stay LTR (`writingDirection: 'ltr'`, `textAlign: 'left'`).
 */
import React, {act} from 'react';
import TestRenderer from 'react-test-renderer';
import {StyleSheet, Text} from 'react-native';

jest.mock('../sheetGestures');
jest.mock('expo-localization', () => ({
  getLocales: () => [{languageCode: 'en'}],
}));
jest.mock('@/components/share/SkiaVersePreview', () => ({
  __esModule: true,
  default: () => null,
}));
jest.mock('@expo/vector-icons', () => ({Feather: () => null}));
jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({
    theme: {
      isDarkMode: false,
      colors: {
        text: '#111111',
        textSecondary: '#666666',
        textTertiary: '#888888',
        background: '#ffffff',
        card: '#ffffff',
      },
    },
    isDarkMode: false,
  }),
}));
jest.mock('@/services/translation/TranslationDbService', () => ({
  translationDbService: {
    getTranslation: jest.fn(async (_key: string, id: string) =>
      id === 'ur.jalandhry'
        ? 'شروع اللہ کے نام سے جو بڑا مہربان نہایت رحم والا ہے'
        : `${id}@verse`,
    ),
  },
}));
jest.mock('@/services/analytics/AnalyticsService', () => ({
  analyticsService: new Proxy({}, {get: () => () => undefined}),
}));
jest.mock('@/services/mushaf/DigitalKhattDataService', () => ({
  digitalKhattDataService: {
    rewayah: 'hafs',
    initialized: true,
    isRewayahReady: () => true,
    getRewayahLoadState: () => 'ready',
    getVerseText: (key: string) => `TEXT-${key}`,
    getVerseWords: () => [],
    getPageForVerse: () => 1,
    subscribeCacheChanges: () => () => undefined,
    getCacheVersion: () => 0,
    retainRewayah: () => () => undefined,
    ensureRewayahLoaded: jest.fn(async () => undefined),
  },
  getRewayahDataIdentityKey: (r: string) => `${r}@test`,
}));
jest.mock('@/services/mushaf/RewayahVerseUnitsService', () => ({
  rewayahVerseUnitsService: jest
    .requireActual('@/services/mushaf/__fixtures__/verseUnitsServiceStub')
    .verseUnitsServiceStub({peek: () => null, status: () => 'error'}),
}));

import {TranslationContent} from '../TranslationContent';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {useTranslationStore} from '@/store/translationStore';
import {registerRemoteTranslationName} from '@/utils/translationLookup';

declare const global: {IS_REACT_ACT_ENVIRONMENT?: boolean};
global.IS_REACT_ACT_ENVIRONMENT = true;

const URDU_TEXT = 'شروع اللہ کے نام سے جو بڑا مہربان نہایت رحم والا ہے';

let renderer: TestRenderer.ReactTestRenderer | null = null;

function root(): TestRenderer.ReactTestInstance {
  if (!renderer) throw new Error('nothing rendered');
  return renderer.root;
}

function findTextContaining(substring: string): TestRenderer.ReactTestInstance {
  return root().find(
    n =>
      (n.type as unknown) === Text &&
      typeof n.props.children === 'string' &&
      n.props.children.includes(substring),
  );
}

beforeEach(() => {
  useMushafSettingsStore.setState({
    rewayah: 'hafs',
    selectedTranslationId: 'saheeh',
  });
  useTranslationStore.setState({
    downloadedMeta: [
      {
        identifier: 'ur.jalandhry',
        name: 'جالندہری',
        englishName: 'Jalandhry',
        language: 'ur',
        direction: 'rtl',
        downloadedAt: 0,
        verseCount: 6236,
      },
    ],
  });
  registerRemoteTranslationName('ur.jalandhry', 'Jalandhry');
});

afterEach(() => {
  act(() => renderer?.unmount());
  renderer = null;
});

async function open() {
  await act(async () => {
    renderer = TestRenderer.create(
      <TranslationContent
        surahNumber={1}
        ayahNumber={1}
        rewayah="hafs"
        onBack={() => undefined}
      />,
    );
  });
  for (let i = 0; i < 3; i++) {
    await act(async () => {
      await Promise.resolve();
    });
  }
}

it('sets Urdu RTL translation to right-aligned RTL while keeping English LTR in an LTR UI', async () => {
  await open();

  const enStyle = StyleSheet.flatten(
    findTextContaining('In the name of').props.style,
  );
  expect(enStyle.writingDirection).toBe('ltr');
  expect(enStyle.textAlign).toBe('left');

  const urStyle = StyleSheet.flatten(findTextContaining(URDU_TEXT).props.style);
  expect(urStyle.writingDirection).toBe('rtl');
  expect(urStyle.textAlign).toBe('right');
});

it('keeps Urdu RTL alignment when switched to the active translation', async () => {
  useMushafSettingsStore.setState({
    rewayah: 'hafs',
    selectedTranslationId: 'ur.jalandhry',
  });
  await open();

  const activeUrStyle = StyleSheet.flatten(
    findTextContaining(URDU_TEXT).props.style,
  );
  expect(activeUrStyle.writingDirection).toBe('rtl');
  expect(activeUrStyle.textAlign).toBe('right');

  const secondaryEnStyle = StyleSheet.flatten(
    findTextContaining('In the name of').props.style,
  );
  expect(secondaryEnStyle.writingDirection).toBe('ltr');
  expect(secondaryEnStyle.textAlign).toBe('left');
});
