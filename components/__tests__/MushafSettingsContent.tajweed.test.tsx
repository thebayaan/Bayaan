// @ai-generated
/**
 * What the Tajweed Coloring toggle of Mushaf settings says it does. The
 * colours are Hafs rules: they are not drawn for another rewayah, nor on the
 * IndoPak pages, which draw DigitalKhatt's IndoPak text (the rules are mapped
 * onto the Uthmani words). The toggle says so under its label, in both
 * languages, instead of "Highlight rules with colors".
 */
import React, {act} from 'react';
import TestRenderer from 'react-test-renderer';
import {Text} from 'react-native';
import i18n from 'i18next';

jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({
    theme: {
      isDarkMode: false,
      typography: {smallSize: 12},
      colors: {
        text: '#111111',
        textSecondary: '#666666',
        textTertiary: '#999999',
        background: '#ffffff',
        backgroundSecondary: '#f5f5f5',
        card: '#ffffff',
        border: '#dddddd',
        primary: '#0a7d5a',
      },
    },
    themeMode: 'light',
  }),
}));
jest.mock('@/hooks/useMushafFontMgr', () => ({useMushafFontMgr: () => null}));
jest.mock('@/services/mushaf/MushafPreloadService', () => ({
  mushafPreloadService: {initialized: false},
}));
jest.mock('@/services/mushaf/DigitalKhattDataService', () => ({
  digitalKhattDataService: {initialized: false},
}));
jest.mock(
  '@/components/player/v2/PlayerContent/QuranView/SkiaVerseText',
  () => ({__esModule: true, default: () => null}),
);
jest.mock('@/components/Icons', () => new Proxy({}, {get: () => () => null}));
jest.mock('@expo/vector-icons', () => ({Feather: () => null}));
jest.mock('@/services/recitation/recitationAvailability', () => ({
  RECITATION_AVAILABLE: false,
}));
jest.mock('@/services/recitation/RecitationTrackingService', () => ({
  recitationModelOnPhone: jest.fn(async () => false),
  removeRecitationModel: jest.fn(async () => undefined),
}));
jest.mock('@/services/recitation/RecitationLogDatabase', () => ({
  recitationLogDatabase: {},
}));
jest.mock('@/components/sheets/rewayahSelection', () => ({
  chooseMushafRenderer: jest.fn(async () => undefined),
  chooseMushafRewayah: jest.fn(async () => undefined),
}));

import {MushafSettingsContent} from '../MushafSettingsContent';
import {getRewayahShortLabel} from '@/utils/rewayahLabels';
import {
  useMushafSettingsStore,
  type MushafRenderer,
  type RewayahId,
} from '@/store/mushafSettingsStore';

declare const global: {IS_REACT_ACT_ENVIRONMENT?: boolean};
global.IS_REACT_ACT_ENVIRONMENT = true;

let renderer: TestRenderer.ReactTestRenderer | null = null;

afterEach(async () => {
  act(() => renderer?.unmount());
  renderer = null;
  await i18n.changeLanguage('en');
});

/** The line under the Tajweed Coloring label. */
function tajweedNote(
  mushafRenderer: MushafRenderer,
  rewayah: RewayahId,
): string {
  useMushafSettingsStore.setState({
    viewMode: 'mushaf',
    mushafRenderer,
    rewayah,
  });
  act(() => {
    renderer = TestRenderer.create(<MushafSettingsContent context="mushaf" />);
  });
  if (!renderer) throw new Error('nothing rendered');
  const texts = renderer.root
    .findAll(n => (n.type as unknown) === Text)
    .map(n =>
      [n.props.children]
        .flat(Infinity)
        .filter((c): c is string => typeof c === 'string')
        .join(''),
    );
  const label = texts.indexOf(
    i18n.t('settings:mushafSettings.tajweedColoring'),
  );
  expect(label).toBeGreaterThanOrEqual(0);
  return texts[label + 1];
}

it.each([
  ['en', 'Not shown on IndoPak pages.'],
  ['ar', 'لا يُعرض في صفحات الخط الهندي الباكستاني.'],
])(
  'says the colours are not shown on IndoPak pages (%s)',
  async (language, note) => {
    await i18n.changeLanguage(language);
    expect(tajweedNote('dk_indopak', 'hafs')).toBe(note);
  },
);

it('describes the colours under the other Hafs fonts', () => {
  for (const mushafRenderer of ['dk_v1', 'dk_v2', 'qcf_v2'] as const) {
    expect(tajweedNote(mushafRenderer, 'hafs')).toBe(
      'Highlight rules with colors',
    );
    act(() => renderer?.unmount());
  }
});

it('says Hafs only for another rewayah', () => {
  expect(tajweedNote('dk_v2', 'warsh')).toBe(
    i18n.t('settings:mushafSettings.hafsOnlyTajweed', {
      rewayah: getRewayahShortLabel('warsh'),
    }),
  );
});
