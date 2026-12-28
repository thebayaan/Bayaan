import React from 'react';
import {Text} from 'react-native';
import TestRenderer, {act} from 'react-test-renderer';
import type {SheetProps} from 'react-native-actions-sheet';
import type {RecitationSummary} from '@/store/recitationTrackingStore';

// Strings come from the app's English resources (test-utils/setupI18n.ts).

jest.mock('@expo/vector-icons', () => ({Feather: () => null}));
jest.mock('@/components/sheets/AdaptiveActionSheet', () => {
  const {View: MockView} = jest.requireActual('react-native');
  return {
    __esModule: true,
    default: ({children}: {children: React.ReactNode}) => (
      <MockView testID="sheet">{children}</MockView>
    ),
  };
});
jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({
    theme: {
      colors: {text: '#111111', textSecondary: '#555555', background: '#fff'},
      isDarkMode: false,
    },
  }),
}));
const mockLog = {dismiss: jest.fn(async (_flag: unknown) => undefined)};
jest.mock('@/services/recitation/RecitationLogDatabase', () => ({
  recitationLogDatabase: {dismiss: (flag: unknown) => mockLog.dismiss(flag)},
}));
const mockNavigate = jest.fn();
// @ai-start
const mockReader = {open: true};
const mockPush = jest.fn();
jest.mock('expo-router', () => ({
  router: {push: (to: unknown) => mockPush(to)},
  // @ai-end
}));
jest.mock('@/store/mushafNavigationStore', () => ({
  isReaderOpen: () => mockReader.open, // @ai
  useMushafNavigationStore: {
    getState: () => ({navigateTo: mockNavigate}),
  },
}));
jest.mock('@/services/mushaf/DigitalKhattDataService', () => ({
  digitalKhattDataService: {getPageForVerse: () => 293},
}));
const mockSheets = {show: jest.fn()};
jest.mock('react-native-actions-sheet', () => ({
  SheetManager: {
    hide: jest.fn(async () => undefined),
    show: (id: string, options: unknown) => mockSheets.show(id, options),
  },
}));

jest.mock('@/components/sheets/SheetGestures', () => {
  const {ScrollView: MockScrollView, View: MockView} =
    jest.requireActual('react-native');
  return {
    SheetScrollView: MockScrollView,
    SheetFooter: (props: object) => (
      <MockView {...props} testID="sheet-footer" />
    ),
  };
});

import {RecitationSummarySheet} from '../RecitationSummarySheet';

const SUMMARY: RecitationSummary = {
  takeId: 'take-1',
  startedAt: 0,
  endedAt: 60_000,
  ayat: [
    {surah: 18, ayah: 3},
    {surah: 18, ayah: 4},
    {surah: 18, ayah: 6},
  ],
  flags: [
    {
      kind: 'skippedAyah',
      surah: 18,
      ayah: 5,
      word: 0,
      key: 'skippedAyah:18:5:0',
    },
    {
      kind: 'skippedWord',
      surah: 18,
      ayah: 6,
      word: 2,
      key: 'skippedWord:18:6:2',
    },
  ],
  marks: [],
};

async function render(
  summary: RecitationSummary,
): Promise<TestRenderer.ReactTestRenderer> {
  let renderer!: TestRenderer.ReactTestRenderer;
  await act(async () => {
    renderer = TestRenderer.create(
      <RecitationSummarySheet
        {...({
          sheetId: 'recitation-summary',
          payload: {summary},
        } as unknown as SheetProps<'recitation-summary'>)}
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

function buttons(r: TestRenderer.ReactTestRenderer, label: string) {
  return r.root.findAll(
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

// @ai-start
beforeEach(() => {
  jest.clearAllMocks();
  mockReader.open = true;
  // @ai-end
});

describe('RecitationSummarySheet', () => {
  it('shows the ayat recited and each possible slip in its own words', async () => {
    const r = await render(SUMMARY);
    const shown = texts(r);
    expect(shown).toContain('Al-Kahf · ayat 3–6');
    expect(shown).toContain('You may have skipped this ayah.');
    expect(shown).toContain('A word here may have been skipped.');
    expect(shown).toContain(
      'These are possible slips the phone heard. Tashkeel (Beta) and Tajweed (Alpha) are experimental; a teacher is always the authority.',
    );
  });

  it('says so when there is nothing to check', async () => {
    const r = await render({...SUMMARY, flags: []});
    expect(texts(r)).toContain('Nothing to check this time.');
  });

  it('I read it correctly removes the row and remembers it', async () => {
    const r = await render(SUMMARY);
    await act(async () => {
      await buttons(r, 'I read it correctly')[0].props.onPress();
    });
    expect(mockLog.dismiss).toHaveBeenCalledWith(SUMMARY.flags[0]);
    expect(texts(r)).not.toContain('You may have skipped this ayah.');
    expect(texts(r)).toContain('A word here may have been skipped.');
  });

  it('Show opens the ayah in the mushaf', async () => {
    const r = await render(SUMMARY);
    await act(async () => {
      await buttons(r, 'Show')[1].props.onPress();
    });
    expect(mockNavigate).toHaveBeenCalledWith({page: 293, verseKey: '18:6'});
  });

  // @ai-start
  it('Show opens the mushaf when no reader is open', async () => {
    mockReader.open = false;
    const r = await render(SUMMARY);
    await act(async () => {
      await buttons(r, 'Show')[1].props.onPress();
    });
    expect(mockPush).toHaveBeenCalledWith({
      pathname: '/mushaf',
      params: {surah: '18', ayah: '6'},
    });
    expect(mockNavigate).not.toHaveBeenCalled();
  });

  it('offers no Retry for marks a practice take cannot check', async () => {
    const r = await render({
      ...SUMMARY,
      flags: [],
      marks: [
        {surah: 18, ayah: 3, word: 2, kind: 'added', status: 'mistake'},
        {surah: 18, ayah: 3, word: 3, kind: 'tashkeel', status: 'mistake'},
        {surah: 18, ayah: 3, word: 4, kind: 'tajweed', status: 'mistake'},
      ],
    });
    expect(buttons(r, 'Show')).toHaveLength(3);
    expect(buttons(r, 'Retry')).toHaveLength(0);
    // @ai-end
  });

  it('Retry opens a practice take on that ayah', async () => {
    const r = await render(SUMMARY);
    await act(async () => {
      await buttons(r, 'Retry')[0].props.onPress();
    });
    expect(mockSheets.show).toHaveBeenCalledWith('recitation-practice', {
      payload: {
        target: expect.objectContaining({
          expected: {surah: 18, ayah: 5, ayahEnd: 5},
          mode: 'correction',
        }),
      },
    });
  });

  it('lists the words marked while reciting, and the ones corrected', async () => {
    const r = await render({
      ...SUMMARY,
      flags: [],
      marks: [
        {surah: 18, ayah: 3, word: 2, kind: 'missed', status: 'mistake'},
        {surah: 18, ayah: 4, word: 5, kind: 'wrong', status: 'corrected'},
      ],
    });
    const shown = texts(r);
    expect(shown).not.toContain('Nothing to check this time.');
    expect(shown).toContain('Al-Kahf · ayah 3 · word 2');
    expect(shown).toContain('You may have missed this word.');
    expect(shown).toContain('Al-Kahf · ayah 4 · word 5');
    expect(shown).toContain('You went back and recited it correctly.');
  });

  it('lists an added mark in its own words, beside a red one on the same word', async () => {
    const r = await render({
      ...SUMMARY,
      flags: [],
      marks: [
        {surah: 18, ayah: 3, word: 2, kind: 'wrong', status: 'mistake'},
        {surah: 18, ayah: 3, word: 2, kind: 'added', status: 'mistake'},
      ],
    });
    expect(texts(r)).toContain('An extra word may have been heard here.');
    expect(texts(r)).toContain('You may have said a different word here.');
    expect(texts(r)).toContain('Al-Kahf · ayah 3 · word 2');
    expect(texts(r)).toContain('Al-Kahf · ayah 3 · before word 2');
  });

  it("a row's buttons say which word or ayah they are for", async () => {
    const r = await render({
      ...SUMMARY,
      flags: SUMMARY.flags.slice(0, 1),
      marks: [
        {surah: 18, ayah: 3, word: 2, kind: 'wrong', status: 'mistake'},
        {surah: 18, ayah: 4, word: 5, kind: 'added', status: 'mistake'},
      ],
    });
    const labels = (label: string) =>
      buttons(r, label).map(b => b.props.accessibilityLabel);
    expect(labels('Show')).toEqual([
      'Show, Al-Kahf · ayah 3 · word 2',
      'Show, Al-Kahf · ayah 4 · before word 5',
      'Show, Al-Kahf · ayah 5',
    ]);
    expect(labels('Retry')[0]).toBe('Retry, Al-Kahf · ayah 3 · word 2');
    expect(labels('I read it correctly')).toEqual([
      'I read it correctly, Al-Kahf · ayah 5',
    ]);
  });

  it('Show on a marked word opens its ayah in the mushaf', async () => {
    const r = await render({
      ...SUMMARY,
      flags: [],
      marks: [{surah: 18, ayah: 3, word: 2, kind: 'wrong', status: 'mistake'}],
    });
    await act(async () => {
      await buttons(r, 'Show')[0].props.onPress();
    });
    expect(mockNavigate).toHaveBeenCalledWith({page: 293, verseKey: '18:3'});
  });

  it('lists Tashkeel (Beta) and Tajweed (Alpha) marks with class badges and explanations', async () => {
    const r = await render({
      ...SUMMARY,
      flags: [],
      marks: [
        {
          surah: 18,
          ayah: 3,
          word: 2,
          kind: 'tashkeel',
          status: 'mistake',
          errorClass: 'missing_shadda',
        },
        {
          surah: 18,
          ayah: 4,
          word: 5,
          kind: 'tajweed',
          status: 'mistake',
          errorClass: 'ghunna',
        },
      ],
    });
    const shown = texts(r);
    expect(shown).toContain('Shadda · Beta');
    // @ai-start
    expect(shown).toContain(
      'A doubled letter (shadda) sounded shortened here.',
      // @ai-end
    );
    expect(shown).toContain('Ghunna · Alpha');
    expect(shown).toContain(
      'Hold the nasal sound (ghunna) a little longer here.',
    );
  });

  it('keeps the sheet drag off Done, and the list scrolling from the rows', async () => {
    const r = await render({
      ...SUMMARY,
      marks: [{surah: 18, ayah: 3, word: 2, kind: 'wrong', status: 'mistake'}],
    });
    const [done] = buttons(r, 'Done');
    expect(inSheetFooter(done)).toBe(true);
    for (const label of ['Show', 'Retry', 'I read it correctly']) {
      const rowButtons = buttons(r, label);
      expect(rowButtons.length).toBeGreaterThan(0);
      expect(rowButtons.map(inSheetFooter)).not.toContain(true);
    }
  });
});
