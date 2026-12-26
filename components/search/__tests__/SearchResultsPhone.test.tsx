// @ai-generated
/** The phone results' Go to rows and their empty state. */
import React from 'react';
import {Text} from 'react-native';
import TestRenderer, {act} from 'react-test-renderer';
import {SearchResultsPhone} from '../SearchResultsPhone';
import type {GoToItem} from '../goTo';

jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({
    theme: {colors: {text: '#000000'}, fonts: {}},
  }),
}));
jest.mock('@/components/collection/CollectionArt', () => ({
  CollectionPreview: () => null,
  SurahCover: () => null,
}));
jest.mock('@/components/search/AdhkarArt', () => ({AdhkarArt: () => null}));
jest.mock('@/components/ReciterImage', () => ({ReciterImage: () => null}));
jest.mock('@/components/collection/CollectionPanel', () => ({
  PanelRow: ({children}: {children: React.ReactNode}) => children,
  usePanelColor: () => '#ffffff',
}));
jest.mock('@/components/collection/CollectionEmptyState', () => ({
  CollectionEmptyPanel: (props: Record<string, unknown>) =>
    jest.requireActual('react').createElement('EmptyPanel', props),
}));
jest.mock('@/components/settings/SettingsList', () => ({
  groupedHeaderStyle: () => ({}),
}));
jest.mock('@/components/search/SearchScopePills', () => ({
  SearchScopePills: () => null,
}));
jest.mock('@/components/search/quran/QuranResultRowView', () => ({
  QuranResultRowView: () => null,
}));
jest.mock('@/components/LoadingIndicator', () => ({
  LoadingIndicator: () => null,
}));
jest.mock('@/hooks/useAppWideSearch', () => ({uploadTitle: () => ''}));
jest.mock('@expo/vector-icons', () => ({Feather: () => null}));
let mockRecitationAvailable = true;
jest.mock('@/services/recitation/recitationAvailability', () => ({
  get RECITATION_AVAILABLE() {
    return mockRecitationAvailable;
  },
}));

function render(goTo: GoToItem[], onGoTo = jest.fn()) {
  let renderer!: TestRenderer.ReactTestRenderer;
  act(() => {
    renderer = TestRenderer.create(
      <SearchResultsPhone
        query="q"
        catalogue={[]}
        quranRows={[]}
        quranRowAction={{
          onVersePress: jest.fn(),
          onRootPress: jest.fn(),
          onLemmaPress: jest.fn(),
          onShowMore: jest.fn(),
        }}
        rootRows={false}
        adhkar={[]}
        uploads={[]}
        goTo={goTo}
        pending={false}
        quranQuery={false}
        onResultPress={jest.fn()}
        onSurahLongPress={jest.fn()}
        onGoTo={onGoTo}
        onAdhkarPress={jest.fn()}
        onUploadPress={jest.fn()}
        onRecite={jest.fn()}
        bottomPadding={0}
      />,
    );
  });
  return renderer;
}

const texts = (renderer: TestRenderer.ReactTestRenderer) =>
  renderer.root
    .findAll(n => (n.type as unknown) === Text)
    .map(n => n.props.children as string);

const target = {verseKey: '2:255'} as never;

it('lists each reference as a Go to row, not "Nothing matches"', () => {
  const onGoTo = jest.fn();
  const range = {
    kind: 'range' as const,
    startSurah: 2,
    startAyah: 255,
    endSurah: 2,
    endAyah: 257,
    startTarget: target,
    endTarget: target,
  };
  const renderer = render(
    [
      {key: 'page', ref: {kind: 'page', page: 42}},
      {key: 'juz', ref: {kind: 'juz', juz: 30, page: 582}},
      {key: 'range', ref: range},
    ],
    onGoTo,
  );

  expect(texts(renderer)).toEqual(
    expect.arrayContaining([
      'Go to Page 42',
      "Go to Juz 'Amma",
      'Page 582',
      'Go to 2:255–257',
      'Al-Baqarah',
    ]),
  );
  expect(
    renderer.root.findAll(n => n.type === ('EmptyPanel' as never)),
  ).toEqual([]);

  const row = renderer.root.find(
    n => n.props.accessibilityLabel === 'Go to Page 42' && !!n.props.onPress,
  );
  act(() => row.props.onPress());
  expect(onGoTo).toHaveBeenCalledWith({kind: 'page', page: 42});
});

it('says nothing matches without a reference', () => {
  const renderer = render([]);

  expect(
    renderer.root.findAll(n => n.type === ('EmptyPanel' as never)),
  ).toHaveLength(1);
});

it.each([true, false])(
  'offers to recite only where recitation works (%s)',
  available => {
    mockRecitationAvailable = available;
    const panel = render([]).root.find(n => n.type === ('EmptyPanel' as never));

    expect(!!panel.props.link).toBe(available);
  },
);
