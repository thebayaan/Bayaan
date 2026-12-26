// @ai-generated
import React from 'react';
import {StyleSheet} from 'react-native';
import TestRenderer, {act} from 'react-test-renderer';
import {SurahList, SurahListTableHeader} from '../components/SurahList';
import {SURAHS} from '@/data/surahData';

jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({
    theme: {colors: {text: '#000000', textSecondary: '#666666'}},
  }),
}));
jest.mock('react-i18next', () => ({
  useTranslation: () => ({t: (key: string) => key}),
}));
jest.mock('@/data/juzData', () => ({
  getJuzForSurah: (id: number) => (id < 3 ? 1 : 2),
}));
jest.mock('@/components/SurahItem', () => {
  const {Text} = jest.requireActual('react-native');
  return {
    SurahItem: ({
      item,
      tableColumns,
    }: {
      item: {id: number};
      tableColumns?: boolean;
    }) => (
      <Text testID="row">{`${item.id}:${
        tableColumns ? 'table' : 'phone'
      }`}</Text>
    ),
    SurahTableHeader: () => <Text testID="table-header">header</Text>,
  };
});
jest.mock('@/components/cards/SurahCard', () => {
  const {View} = jest.requireActual('react-native');
  return {
    SurahCard: ({id, style}: {id: number; style: unknown}) => (
      <View testID={`card-${id}`} style={style} />
    ),
  };
});

// FlashList 2.3 ships ES modules, which Jest does not transform. Inline mode
// renders no FlashList, so the module only has to load.
jest.mock('@shopify/flash-list', () => ({FlashList: () => null}));

const surahs = SURAHS.slice(0, 10);

// Defer or run inline batch expansion on demand so tests can verify both
// the initial batch (INITIAL_LIST_BATCH) and the full 114-surah expansion.
let mockDeferAfterInteractions = false;
let mockPendingAfterInteractions: Array<() => void> = [];
jest.mock('@/utils/afterInteractions', () => ({
  runAfterInteractions: (task: () => void) => {
    if (mockDeferAfterInteractions) {
      mockPendingAfterInteractions.push(task);
      return {
        cancel: () => {
          mockPendingAfterInteractions = mockPendingAfterInteractions.filter(
            fn => fn !== task,
          );
        },
      };
    }
    task();
    return {cancel: jest.fn()};
  },
}));

afterEach(() => {
  mockDeferAfterInteractions = false;
  mockPendingAfterInteractions = [];
});

function render(props: {
  viewMode: 'list' | 'card';
  tabletMargin?: number;
  hideTableHeader?: boolean;
  surahs?: typeof SURAHS;
  ranked?: boolean;
}) {
  const {surahs: listSurahs = surahs, ...rest} = props;
  let renderer!: TestRenderer.ReactTestRenderer;
  act(() => {
    renderer = TestRenderer.create(
      <SurahList
        inline
        surahs={listSurahs}
        onSurahPress={jest.fn()}
        reciterId="r"
        isLoved={() => false}
        isDownloaded={() => false}
        onOptionsPress={jest.fn()}
        sortOption="asc"
        getColorForSurah={() => '#cccccc'}
        {...rest}
      />,
    );
  });
  return renderer;
}

function layout(renderer: TestRenderer.ReactTestRenderer, width: number) {
  const container = renderer.root.find(
    n => typeof n.type === 'string' && typeof n.props.onLayout === 'function',
  );
  act(() => container.props.onLayout({nativeEvent: {layout: {width}}}));
}

const rows = (renderer: TestRenderer.ReactTestRenderer) =>
  renderer.root
    .findAll(n => n.props.testID === 'row' && typeof n.type !== 'string')
    .map(n => n.props.children as string);

const hasHeader = (renderer: TestRenderer.ReactTestRenderer) =>
  renderer.root.findAll(
    n => n.props.testID === 'table-header' && typeof n.type !== 'string',
  ).length > 0;

describe('SurahList on iPad', () => {
  it('keeps phone rows without a tablet margin', () => {
    const renderer = render({viewMode: 'list'});
    expect(hasHeader(renderer)).toBe(false);
    expect(rows(renderer).every(r => r.endsWith(':phone'))).toBe(true);
  });

  it('shows the table on a wide pane', () => {
    const renderer = render({viewMode: 'list', tabletMargin: 32});
    layout(renderer, 944);
    expect(hasHeader(renderer)).toBe(true);
    expect(rows(renderer)).toHaveLength(10);
    expect(rows(renderer).every(r => r.endsWith(':table'))).toBe(true);
  });

  it('keeps plain rows on a narrow pane such as the iPad mini', () => {
    const renderer = render({viewMode: 'list', tabletMargin: 24});
    layout(renderer, 656);
    expect(hasHeader(renderer)).toBe(false);
    expect(rows(renderer).every(r => r.endsWith(':phone'))).toBe(true);
  });

  it('flows cards into equal columns that fit the pane', () => {
    const renderer = render({viewMode: 'card', tabletMargin: 32});
    layout(renderer, 944);
    const widths = renderer.root
      .findAll(
        n =>
          typeof n.type === 'string' &&
          String(n.props.testID ?? '').startsWith('card-'),
      )
      .map(n => StyleSheet.flatten(n.props.style).width as number);
    expect(widths).toHaveLength(10);
    expect(new Set(widths).size).toBe(1);
    // Whole points, so rounding to the pixel grid never wraps a row early.
    expect(Number.isInteger(widths[0])).toBe(true);
    // More than the phone's two columns.
    expect(widths[0]).toBeLessThan((944 - 64) / 3);
  });

  it('leaves the header to the screen when it pins its own', () => {
    const renderer = render({
      viewMode: 'list',
      tabletMargin: 32,
      hideTableHeader: true,
    });
    layout(renderer, 944);
    expect(hasHeader(renderer)).toBe(false);
    expect(rows(renderer).every(r => r.endsWith(':table'))).toBe(true);
  });

  it('lines the pinned header up with the list rows', () => {
    let renderer!: TestRenderer.ReactTestRenderer;
    act(() => {
      renderer = TestRenderer.create(<SurahListTableHeader margin={32} />);
    });
    expect(hasHeader(renderer)).toBe(true);
    const list = render({viewMode: 'list', tabletMargin: 32});
    const listPadding = StyleSheet.flatten(
      list.root.find(
        n =>
          typeof n.type === 'string' && typeof n.props.onLayout === 'function',
      ).props.style,
    ).paddingHorizontal;
    const headerPadding = StyleSheet.flatten(
      renderer.root.findAll(n => typeof n.type === 'string')[0].props.style,
    ).paddingHorizontal;
    expect(headerPadding).toBe(listPadding);
  });

  it('draws all 114 surahs on iPad once the deferred inline batch expands (#529)', () => {
    mockDeferAfterInteractions = true;
    const renderer = render({
      viewMode: 'list',
      tabletMargin: 32,
      surahs: SURAHS,
    });
    layout(renderer, 944);

    // Initial batch (INITIAL_LIST_BATCH = 20 items: 2 Juz headers + 18 surahs with the test Juz mock).
    const firstBatch = rows(renderer);
    expect(firstBatch).toHaveLength(18);
    expect(firstBatch[0]).toBe('1:table');

    expect(mockPendingAfterInteractions).toHaveLength(1);
    act(() => {
      mockPendingAfterInteractions.forEach(task => task());
    });

    const allRows = rows(renderer);
    expect(allRows).toHaveLength(114);
    expect(allRows[0]).toBe('1:table');
    expect(allRows[11]).toBe('12:table');
    expect(allRows[113]).toBe('114:table');
    expect(allRows.every(r => r.endsWith(':table'))).toBe(true);
  });
});

describe('SurahList under a search', () => {
  // The test juzData: surahs 1 and 2 are in Juz 1, the rest in Juz 2.
  const ranked = [SURAHS[0], SURAHS[4], SURAHS[1]];
  const juzHeaders = (renderer: TestRenderer.ReactTestRenderer) =>
    renderer.root.findAll(
      n =>
        typeof n.type === 'string' &&
        n.props.children === 'common:labels.juzNumber',
    );

  it.each([undefined, 24])(
    'has no Juz headers over ranked results (margin %s)',
    tabletMargin => {
      const renderer = render({
        viewMode: 'list',
        surahs: ranked,
        tabletMargin,
        ranked: true,
      });

      expect(juzHeaders(renderer)).toHaveLength(0);
      expect(rows(renderer).map(r => r.split(':')[0])).toEqual(['1', '5', '2']);
    },
  );

  it('keeps them for the list in mushaf order', () => {
    const renderer = render({viewMode: 'list'});

    expect(juzHeaders(renderer)).toHaveLength(2);
  });
});
