import React from 'react';
import {Text} from 'react-native';
import TestRenderer, {act} from 'react-test-renderer';
import type {SheetProps} from 'react-native-actions-sheet';
import type {WordMark} from '@/services/recitation/wordMarks';

// Strings come from the app's English resources (test-utils/setupI18n.ts).

jest.mock('@/components/sheets/AdaptiveActionSheet', () => {
  const {View: MockView} = jest.requireActual('react-native');
  return {
    __esModule: true,
    default: ({children}: {children: React.ReactNode}) => (
      <MockView testID="sheet">{children}</MockView>
    ),
    useSheetWidth: () => 390,
  };
});
jest.mock(
  '@/components/player/v2/PlayerContent/QuranView/SkiaVerseText',
  () => ({__esModule: true, default: () => null}),
);
let mockFontMgr: object | null = null;
jest.mock('@/hooks/useMushafFontMgr', () => ({
  useMushafFontMgr: () => mockFontMgr,
}));
jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({
    theme: {
      colors: {text: '#111111', textSecondary: '#555555', background: '#fff'},
      isDarkMode: false,
    },
  }),
}));
jest.mock('@/store/mushafSettingsStore', () => ({
  useMushafSettingsStore: (select: (s: object) => unknown) =>
    select({mushafRenderer: 'dk_v1', arabicTextWeight: 'normal'}),
  getDkFontFamily: () => 'dk',
}));
jest.mock('@/services/mushaf/DigitalKhattDataService', () => ({
  digitalKhattDataService: {
    getVerseWords: () =>
      [1, 2, 3, 4].map(p => ({
        verseKey: '67:12',
        wordPositionInVerse: p,
        text: 'w',
      })),
    getVerseText: (key: string, rewayah: string) => `text of ${key} ${rewayah}`,
    getPageForVerse: () => 563,
  },
}));
const mockService = {
  hold: jest.fn(() => true),
  release: jest.fn(),
  dismiss: jest.fn(async (_mark: unknown) => undefined),
};
jest.mock('@/services/recitation/RecitationTrackingService', () => ({
  holdRecitationTracking: () => mockService.hold(),
  releaseRecitationTracking: () => mockService.release(),
  dismissRecitationMark: (mark: unknown) => mockService.dismiss(mark),
}));
const mockPlayer = {
  rewayatId: 'r1' as string | null,
  setRange: jest.fn(),
  setVerseRepeatCount: jest.fn(),
  setRangeRepeatCount: jest.fn(),
  startPlayback: jest.fn(async () => undefined),
};
jest.mock('@/store/mushafPlayerStore', () => ({
  useMushafPlayerStore: {getState: () => mockPlayer, setState: jest.fn()},
}));
jest.mock('react-native-actions-sheet', () => ({
  SheetManager: {hide: jest.fn(async () => undefined), show: jest.fn()},
}));
jest.mock('@/components/sheets/SheetGestures', () => {
  const {View: MockView} = jest.requireActual('react-native');
  return {
    SheetFooter: (props: object) => (
      <MockView {...props} testID="sheet-footer" />
    ),
  };
});

import {RecitationMistakeSheet} from '../RecitationMistakeSheet';

const MARK: WordMark = {
  surah: 67,
  ayah: 12,
  word: 2,
  totalWords: 4,
  kind: 'missed',
  status: 'mistake',
  since: 0,
};

async function render(mark: WordMark) {
  let renderer!: TestRenderer.ReactTestRenderer;
  await act(async () => {
    renderer = TestRenderer.create(
      <RecitationMistakeSheet
        {...({
          sheetId: 'recitation-mistake',
          payload: {mark},
        } as unknown as SheetProps<'recitation-mistake'>)}
      />,
    );
  });
  return renderer;
}

function texts(r: TestRenderer.ReactTestRenderer): string[] {
  return r.root
    .findAll(n => (n.type as unknown) === Text)
    .map(n => [n.props.children].flat().join(''));
}

function button(r: TestRenderer.ReactTestRenderer, label: string) {
  return r.root.find(
    n =>
      typeof n.props.onPress === 'function' &&
      n.props.accessibilityRole === 'button' &&
      n
        .findAll(m => (m.type as unknown) === Text)
        .some(m => [m.props.children].flat().join('') === label),
  );
}

/** Whether a SheetFooter holds `node`, keeping the sheet's drag off it. */
function inSheetFooter(node: TestRenderer.ReactTestInstance): boolean {
  for (let n: TestRenderer.ReactTestInstance | null = node; n; n = n.parent) {
    if (n.props.testID === 'sheet-footer') return true;
  }
  return false;
}

beforeEach(() => {
  jest.clearAllMocks();
  mockPlayer.rewayatId = 'r1';
  mockFontMgr = null;
});

describe('RecitationMistakeSheet', () => {
  it('says what may have happened, and where', async () => {
    const r = await render(MARK);
    expect(texts(r)).toContain('You may have missed this word.');
    // The engine's word 2 is the ayah's 3rd word.
    expect(texts(r)).toContain('Al-Mulk · ayah 12 · word 3');
  });

  describe('an added mark', () => {
    const ADDED: WordMark = {...MARK, kind: 'added'};

    it('says an extra word may have been heard, before which word', async () => {
      const r = await render(ADDED);
      expect(texts(r)).toContain('An extra word may have been heard here.');
      expect(texts(r)).toContain('Al-Mulk · ayah 12 · before word 3');
      expect(texts(r)).not.toContain('Al-Mulk · ayah 12 · word 3');
    });

    it('can be dismissed, by its own kind', async () => {
      const r = await render(ADDED);
      await act(async () => {
        await button(r, 'I read it correctly').props.onPress();
      });
      expect(mockService.dismiss).toHaveBeenCalledWith(ADDED);
    });
  });

  it('a screen reader can read the ayah, drawn on a canvas, from the official text', async () => {
    mockFontMgr = {};
    const r = await render(MARK);
    expect(
      r.root.findAll(n => n.props.accessibilityLabel === 'text of 67:12 hafs')
        .length,
    ).toBeGreaterThan(0);
  });

  it('holds the recitation while open and lets it go when closed', async () => {
    const r = await render(MARK);
    expect(mockService.hold).toHaveBeenCalledTimes(1);
    act(() => r.unmount());
    expect(mockService.release).toHaveBeenCalledTimes(1);
  });

  it('"I read it correctly" removes the mark', async () => {
    const r = await render(MARK);
    await act(async () => {
      await button(r, 'I read it correctly').props.onPress();
    });
    expect(mockService.dismiss).toHaveBeenCalledWith(MARK);
  });

  it('Listen plays just this ayah with the mushaf reciter', async () => {
    const r = await render(MARK);
    await act(async () => {
      await button(r, 'Listen to this ayah').props.onPress();
    });
    expect(mockPlayer.setRange).toHaveBeenCalledWith(
      {surah: 67, ayah: 12},
      {surah: 67, ayah: 12},
    );
    expect(mockPlayer.startPlayback).toHaveBeenCalledWith(563, '67:12');
  });

  it('a corrected word says so, with nothing to dismiss', async () => {
    const r = await render({...MARK, status: 'corrected'});
    expect(texts(r)).toContain('You went back and recited it correctly.');
    expect(texts(r)).not.toContain('I read it correctly');
  });

  it('keeps the sheet drag off its buttons', async () => {
    const r = await render(MARK);
    for (const label of [
      'Listen to this ayah',
      'I read it correctly',
      'Continue',
    ]) {
      expect(inSheetFooter(button(r, label))).toBe(true);
    }
  });

  describe('Tashkeel (Beta) and Tajweed (Alpha) marks', () => {
    it('shows the Beta badge and plain-language description for short_vowel substitution', async () => {
      const r = await render({
        ...MARK,
        kind: 'tashkeel',
        errorClass: 'short_vowel',
        expected: 'kataba',
        observed: 'kutiba',
      });
      expect(texts(r)).toContain('Vowel (Harakah) · Beta');
      expect(texts(r)).toContain('A short vowel sounded different on this word.');
    });

    it('uses the omission wording when an internal short vowel was dropped', async () => {
      const r = await render({
        ...MARK,
        kind: 'tashkeel',
        errorClass: 'short_vowel',
        expected: 'kataba',
        observed: 'katba',
      });
      expect(texts(r)).toContain('Vowel (Harakah) · Beta');
      expect(texts(r)).toContain('A short vowel inside this word sounded missing.');
    });

    it('shows the Alpha badge and plain-language description for tajweed classes', async () => {
      const r = await render({
        ...MARK,
        kind: 'tajweed',
        errorClass: 'madd_natural',
        madd: {held: 1, expected: {min: 4, max: 5}, direction: 'short', rule: 'muttasil'},
      });
      expect(texts(r)).toContain('Madd · Alpha');
      expect(texts(r)).toContain(
        'This stretch (madd) sounded shorter than required.',
      );
    });
  });
});
