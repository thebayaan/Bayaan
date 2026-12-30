jest.mock('@react-native-async-storage/async-storage', () =>
  require('@react-native-async-storage/async-storage/jest/async-storage-mock'),
);
// tafseerStore imports contentSync, whose analytics and notices need native modules.
jest.mock('@/services/content/contentSync', () => ({
  getOfferedTafsirIds: async () => null,
  installContent: jest.fn(),
  removeContent: jest.fn(),
  isEngineManagingTafsir: () => false,
  isEngineManagingTranslations: () => false,
}));
// mockEngineTranslations: Bayaan's QF translations (true) or a fork's own
// provider (false, its ids are kept).
let mockEngineTranslations = false;
jest.mock('@/services/content/contentScope', () => ({
  isEngineManagingTranslations: () => mockEngineTranslations,
}));

jest.mock('@/services/player/store/playerStore', () => {
  const state = {
    settings: {repeatMode: 'none', shuffle: false, skipSilence: false},
  };
  return {
    usePlayerStore: {
      getState: () => state,
      setState: (patch: typeof state) => Object.assign(state, patch),
    },
  };
});

let mockDownloaded: {identifier: string}[] = [{identifier: 'ur.dummy'}];
jest.mock('@/store/translationStore', () => ({
  useTranslationStore: {
    getState: () => ({downloadedMeta: mockDownloaded}),
  },
}));

jest.mock('@/store/ambientStore', () => {
  const state = {
    currentSound: null,
    volume: 0.5,
    isEnabled: false,
    setVolume: (volume: number) => {
      state.volume = volume;
    },
  };
  return {
    useAmbientStore: {
      getState: () => state,
      setState: (patch: Partial<typeof state>) => Object.assign(state, patch),
    },
  };
});

jest.mock('@/store/mushafPlayerStore', () => {
  const state = {
    rewayatId: 'hafs',
    reciterName: 'Test reciter',
    rate: 1,
    savedVerseRepeatCount: 1,
    savedRangeRepeatCount: 1,
    setRate: (rate: number) => {
      state.rate = rate;
    },
  };
  return {
    useMushafPlayerStore: {
      getState: () => state,
      setState: (patch: Partial<typeof state>) => Object.assign(state, patch),
    },
  };
});

jest.mock('@/services/mushaf/DigitalKhattDataService', () => ({
  digitalKhattDataService: {
    initialized: true,
    rewayah: 'hafs',
    switchRewayah: jest.fn(async () => undefined),
  },
}));

import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {useThemeStore} from '@/store/themeStore';
import {REMINDER_DEFAULTS, useRemindersStore} from '@/store/remindersStore';
import {
  applyRemotePreferences,
  applySettingsDocuments,
  capturePreferenceMutations,
  captureSettingsDocuments,
  sanitizeRemoteDocument,
} from '../qfSettingsSnapshot';

describe('QF settings snapshot mapping', () => {
  const originalThemeMode = useThemeStore.getState().themeMode;
  const originalTranslationId =
    useMushafSettingsStore.getState().selectedTranslationId;

  afterEach(() => {
    useThemeStore.getState().setThemeMode(originalThemeMode);
    useMushafSettingsStore
      .getState()
      .setSelectedTranslationId(originalTranslationId);
  });

  test('keeps non-lossless theme and translation identifiers in App State', () => {
    useThemeStore.getState().setThemeMode('dark');
    useMushafSettingsStore.getState().setSelectedTranslationId('clear-quran');

    const documents = captureSettingsDocuments();
    const preferences = capturePreferenceMutations();

    expect(documents.appearance.themeMode).toBe('dark');
    expect(documents.mushaf.selectedTranslationId).toBe('clear-quran');
    expect(preferences.some(item => item.group === 'theme')).toBe(false);
    expect(
      preferences.some(
        item =>
          item.group === 'reading' && item.key === 'selectedReadingTranslation',
      ),
    ).toBe(false);
  });

  // @ai-start
  test('ignores a thematic highlighting value saved by an older version', async () => {
    const mushaf = {showThemes: true, showWBW: true};
    expect(sanitizeRemoteDocument('mushaf', mushaf)).toEqual({showWBW: true});

    const applied = await applySettingsDocuments({mushaf});
    expect(useMushafSettingsStore.getState()).not.toHaveProperty('showThemes');
    expect(useMushafSettingsStore.getState().showWBW).toBe(true);
    expect(applied.mushaf).not.toHaveProperty('showThemes');
    useMushafSettingsStore.setState({showWBW: false});
  });
  // @ai-end

  test('syncs the Community reflections toggle', async () => {
    useMushafSettingsStore.setState({showCommunityReflections: true});
    expect(captureSettingsDocuments().mushaf.showCommunityReflections).toBe(
      true,
    );

    await applySettingsDocuments({mushaf: {showCommunityReflections: false}});
    expect(useMushafSettingsStore.getState().showCommunityReflections).toBe(
      false,
    );
    expect(
      sanitizeRemoteDocument('mushaf', {showCommunityReflections: 'yes'}),
    ).toEqual({});
  });

  test('keeps a usable local translation until a cloud edition is downloaded', async () => {
    useMushafSettingsStore.getState().setSelectedTranslationId('saheeh');
    await applySettingsDocuments({
      mushaf: {selectedTranslationId: 'ur.not-downloaded'},
    });
    expect(useMushafSettingsStore.getState().selectedTranslationId).toBe(
      'saheeh',
    );
    await applySettingsDocuments({mushaf: {selectedTranslationId: 'ur.dummy'}});
    expect(useMushafSettingsStore.getState().selectedTranslationId).toBe(
      'ur.dummy',
    );
    await applySettingsDocuments({
      mushaf: {selectedTranslationId: 'clear-quran'},
    });
    expect(useMushafSettingsStore.getState().selectedTranslationId).toBe(
      'clear-quran',
    );
  });

  test('does not apply incompatible QF preference identifiers', async () => {
    useThemeStore.getState().setThemeMode('light');
    useMushafSettingsStore.getState().setSelectedTranslationId('saheeh');

    applyRemotePreferences({
      theme: {type: 'sepia'},
      reading: {selectedReadingTranslation: '131'},
    });

    expect(useThemeStore.getState().themeMode).toBe('light');
    expect(useMushafSettingsStore.getState().selectedTranslationId).toBe(
      'saheeh',
    );

    await applySettingsDocuments({
      appearance: {themeMode: 'dark'},
      mushaf: {selectedTranslationId: 'clear-quran'},
    });
    expect(useThemeStore.getState().themeMode).toBe('dark');
    expect(useMushafSettingsStore.getState().selectedTranslationId).toBe(
      'clear-quran',
    );
  });

  // @ai-start
  test('syncs the reminder choices and clock times, nothing else', async () => {
    try {
      useRemindersStore.setState({dailyEnabled: true, dailyMinutes: 21 * 60});
      expect(captureSettingsDocuments().reminders).toEqual({
        ...REMINDER_DEFAULTS,
        dailyEnabled: true,
        dailyMinutes: 21 * 60,
      });

      expect(
        sanitizeRemoteDocument('reminders', {
          dailyEnabled: 'yes',
          dailyMinutes: 1440,
          kahfEnabled: true,
          kahfMinutes: 9 * 60 + 30,
          permission: 'granted',
        }),
      ).toEqual({kahfEnabled: true, kahfMinutes: 9 * 60 + 30});
      expect(
        sanitizeRemoteDocument('reminders', {
          dailyMinutes: 12.5,
          kahfMinutes: -1,
        }),
      ).toEqual({});

      await applySettingsDocuments({
        reminders: {kahfEnabled: true, kahfMinutes: 600, dailyMinutes: 'x'},
      });
      expect(useRemindersStore.getState()).toMatchObject({
        dailyEnabled: true,
        dailyMinutes: 21 * 60,
        kahfEnabled: true,
        kahfMinutes: 600,
      });
    } finally {
      useRemindersStore.setState({...REMINDER_DEFAULTS});
    }
  });

  test('always writes the word-by-word edition, English included', () => {
    useMushafSettingsStore.getState().setWbwTranslationId('59');
    expect(captureSettingsDocuments().mushaf.wbwTranslationId).toBe('59');
  });

  test('syncs the word-by-word meanings edition, even one not on this device', async () => {
    useMushafSettingsStore.getState().setWbwTranslationId('104');
    expect(captureSettingsDocuments().mushaf.wbwTranslationId).toBe('104');

    await applySettingsDocuments({mushaf: {wbwTranslationId: '806'}});
    expect(useMushafSettingsStore.getState().wbwTranslationId).toBe('806');

    for (const bad of [806, '', 'en', '0', '1'.repeat(10)]) {
      expect(
        sanitizeRemoteDocument('mushaf', {wbwTranslationId: bad}),
      ).not.toHaveProperty('wbwTranslationId');
    }
    useMushafSettingsStore.getState().setWbwTranslationId('59');
  });
  // @ai-end

  // @ai-start
  test('syncs the memorisation practice choices, not the recitation engine', async () => {
    const initial = useMushafSettingsStore.getState();
    const restore = {
      recitationHideText: initial.recitationHideText,
      recitationCheckMistakes: initial.recitationCheckMistakes,
      recitationMistakeHaptics: initial.recitationMistakeHaptics,
      recitationEngine: initial.recitationEngine,
    };
    try {
      useMushafSettingsStore.setState({
        recitationHideText: true,
        recitationCheckMistakes: false,
        recitationMistakeHaptics: false,
      });
      const mushaf = captureSettingsDocuments().mushaf;
      expect(mushaf).toMatchObject({
        recitationHideText: true,
        recitationCheckMistakes: false,
        recitationMistakeHaptics: false,
      });
      expect(mushaf).not.toHaveProperty('recitationEngine');
      expect(mushaf).not.toHaveProperty('recitationCancelMayCancel');

      expect(
        sanitizeRemoteDocument('mushaf', {
          recitationHideText: 'yes',
          recitationCheckMistakes: true,
          recitationEngine: 'v0',
        }),
      ).toEqual({recitationCheckMistakes: true});

      await applySettingsDocuments({
        mushaf: {
          recitationHideText: false,
          recitationCheckMistakes: true,
          recitationMistakeHaptics: true,
          recitationEngine: 'v0',
        },
      });
      expect(useMushafSettingsStore.getState()).toMatchObject({
        recitationHideText: false,
        recitationCheckMistakes: true,
        recitationMistakeHaptics: true,
        recitationEngine: restore.recitationEngine,
      });
    } finally {
      useMushafSettingsStore.setState(restore);
    }
  });
  // @ai-end

  describe('translation ids from before QF translations (spec 4.7)', () => {
    afterEach(() => {
      mockEngineTranslations = false;
      mockDownloaded = [{identifier: 'ur.dummy'}];
    });

    test('remote AlQuranCloud ids and saheeh map to the ids this device uses', () => {
      mockEngineTranslations = true;
      const project = (id: string) =>
        sanitizeRemoteDocument('mushaf', {selectedTranslationId: id})
          .selectedTranslationId;
      expect(project('en.pickthall')).toBe('19');
      expect(project('saheeh')).toBe('20');
      expect(project('en.asad')).toBe('clear-quran');
      expect(project('20')).toBe('20');
      expect(project('clear-quran')).toBe('clear-quran');
    });

    test('a fork keeps its provider ids; only saheeh moves to Clear Quran', () => {
      const project = (id: string) =>
        sanitizeRemoteDocument('mushaf', {selectedTranslationId: id})
          .selectedTranslationId;
      expect(project('en.pickthall')).toBe('en.pickthall');
      expect(project('saheeh')).toBe('clear-quran');
    });

    test('applies a remote AlQuranCloud id as its downloaded QF edition', async () => {
      mockEngineTranslations = true;
      mockDownloaded = [{identifier: '19'}];
      useMushafSettingsStore.getState().setSelectedTranslationId('clear-quran');
      await applySettingsDocuments({
        mushaf: {selectedTranslationId: 'en.pickthall'},
      });
      expect(useMushafSettingsStore.getState().selectedTranslationId).toBe(
        '19',
      );
    });

    test('never uploads an old id: the persist migration remapped it first', async () => {
      mockEngineTranslations = true;
      const migrate = useMushafSettingsStore.persist.getOptions().migrate;
      if (!migrate) throw new Error('mushaf settings migration is missing');
      for (const [saved, uploaded] of [
        ['saheeh', '20'],
        ['en.itani', 'clear-quran'],
      ]) {
        const state = (await migrate({selectedTranslationId: saved}, 19)) as {
          selectedTranslationId: string;
        };
        useMushafSettingsStore
          .getState()
          .setSelectedTranslationId(state.selectedTranslationId);
        expect(captureSettingsDocuments().mushaf.selectedTranslationId).toBe(
          uploaded,
        );
      }
    });
  });
});
