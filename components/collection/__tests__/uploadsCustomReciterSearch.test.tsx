// @ai-generated
/**
 * A search result for a reciter the person added opens Uploads with their
 * name as the query. The catalogue does not know that name, so both upload
 * filters have to search it.
 */
import React from 'react';
import {FlatList, Text} from 'react-native';
import TestRenderer, {act} from 'react-test-renderer';
import UploadsScreen from '@/app/(tabs)/(c.collection)/collection/uploads';
import {CollectionSearchResults} from '../CollectionSearchResults';

const mockRecitations = [
  {
    id: 'u1',
    originalFilename: 'track01.mp3',
    customReciterId: 'c1',
    title: null,
    type: null,
    dateAdded: 1,
  },
  {
    id: 'u2',
    originalFilename: 'track02.mp3',
    title: null,
    type: null,
    dateAdded: 2,
  },
];
jest.mock('@/store/uploadsStore', () => ({
  useUploadsStore: (select?: (s: unknown) => unknown) => {
    const state = {
      recitations: mockRecitations,
      totalCount: 2,
      loadRecitations: () => undefined,
    };
    return select ? select(state) : state;
  },
  getCustomReciterName: (id: string) => (id === 'c1' ? 'Zubair Qasim' : null),
}));
jest.mock('@/services/dataService', () => ({
  getReciterByIdSync: () => undefined,
  getReciterName: () => null,
  getSurahById: () => undefined,
}));
jest.mock('expo-router', () => ({
  useRouter: () => ({push: jest.fn(), back: jest.fn()}),
  useLocalSearchParams: () => ({q: 'Zubair Qasim'}),
  useFocusEffect: () => undefined,
}));
jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({
    theme: {colors: {text: '#000000', background: '#ffffff'}, fonts: {}},
  }),
}));
jest.mock('react-native-safe-area-context', () => ({
  useSafeAreaInsets: () => ({top: 0, bottom: 0, left: 0, right: 0}),
}));
jest.mock('@expo/vector-icons', () => ({Feather: () => null}));

// The Collection home's other sources are empty.
jest.mock('@/hooks/useLoved', () => ({
  useLoved: () => ({lovedTracks: []}),
}));
jest.mock('@/hooks/usePlaylists', () => ({
  usePlaylists: () => ({playlists: []}),
}));
jest.mock('@/hooks/useCollectionPreviews', () => ({
  usePlaylistCovers: () => ({}),
}));
jest.mock('@/hooks/useFavoriteReciters', () => ({
  useFavoriteReciters: () => ({favoriteReciters: []}),
}));
jest.mock('@/services/player/store/downloadSelectors', () => ({
  useDownloads: () => [],
}));
jest.mock('@/services/verse-annotations/VerseAnnotationService', () => ({
  verseAnnotationService: {},
}));
jest.mock('@/components/collection/CollectionArt', () => ({
  CollectionPreview: () => null,
}));
jest.mock('@/components/ReciterImage', () => ({ReciterImage: () => null}));
jest.mock('@/components/search/SearchScopePills', () => ({
  SearchScopePills: () => null,
}));
jest.mock('@/components/search/SearchEmptyState', () => ({
  SearchEmptyState: () => null,
}));
jest.mock('@/components/search/SearchResultGroup', () => ({
  SearchResultGroup: ({children}: {children: React.ReactNode}) => children,
}));
jest.mock('@/components/settings/SettingsList', () => ({
  SETTINGS_ROW_INSET: 0,
}));

// The Uploads screen's chrome.
jest.mock('@/services/analytics/qf/qfAction', () => ({qfPlayAll: jest.fn()}));
jest.mock('@/components/ActionRow', () => ({ActionGlyph: () => null}));
jest.mock('@/components/ActionIcons', () => ({BackIcon: () => null}));
jest.mock('@/hooks/useGlassProps', () => ({USE_GLASS: false}));
jest.mock('@/components/sheets/sheetControl', () => ({showSheet: jest.fn()}));
jest.mock('@/hooks/usePlayerActions', () => ({
  usePlayerActions: () => ({}),
}));
jest.mock('@/utils/track', () => ({}));
jest.mock('@/utils/importAudio', () => ({}));
jest.mock('@/utils/confirmRemoveAllUploads', () => ({}));
jest.mock('@/services/player/store/playerStore', () => ({
  usePlayerStore: () => undefined,
}));
jest.mock('@/components/NowPlayingIndicator', () => ({}));
jest.mock('@/components/GradientText', () => ({}));
jest.mock('@/components/collection/CollectionStickyHeader', () => ({
  CollectionStickyHeader: () => null,
}));
jest.mock('@/hooks/useCollectionNativeHeader', () => ({
  useCollectionNativeHeader: () => undefined,
}));
jest.mock('@/components/collection/CollectionEmptyState', () => ({
  CollectionEmptyState: () => null,
}));
jest.mock('@/components/collection/CollectionPanel', () => ({
  PanelRow: () => null,
}));
jest.mock('@/hooks/useBottomInset', () => ({
  useLibraryListBottomPadding: () => 0,
}));
jest.mock('@/components/tablet/useIsStackRoot', () => ({
  useIsStackRoot: () => false,
}));
jest.mock('@/components/sheets/options/OptionsMenu', () => ({
  useNativeOptionsMenu: () => false,
}));
jest.mock('@/components/sheets/options/collectionOptions', () => ({}));
jest.mock('@/components/sheets/options/uploadOptions', () => ({}));
jest.mock('@/components/collection/CollectionScreenHeader', () => ({}));
jest.mock('@/components/search/SearchHeader', () => ({
  SearchHeader: () => null,
  useHideHeaderWhileSearching: () => undefined,
}));
jest.mock('@/components/collection/CollectionGridTile', () => ({
  GRID_PADDING: 0,
}));
jest.mock('@/store/collectionViewStore', () => ({
  useCollectionViewPref: () => ({sort: 'recent'}),
}));

function render(element: Parameters<typeof TestRenderer.create>[0]) {
  let renderer!: TestRenderer.ReactTestRenderer;
  act(() => {
    renderer = TestRenderer.create(element);
  });
  return renderer;
}

it('lists the uploads of a self-added reciter on the Uploads screen', () => {
  const renderer = render(<UploadsScreen />);

  const list = renderer.root.findAll(n => n.type === (FlatList as never))[0];
  expect(list.props.data.map((r: {id: string}) => r.id)).toEqual(['u1']);
});

it('finds them in the Collection search', () => {
  const renderer = render(<CollectionSearchResults query="Zubair Qasim" />);

  const titles = renderer.root
    .findAll(n => (n.type as unknown) === Text)
    .map(n => n.props.children);
  expect(titles).toEqual(['track01.mp3']);
});
