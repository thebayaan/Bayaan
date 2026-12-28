// @ai-generated
/**
 * Collection → Downloads: "Play all" queued in the store's order (oldest
 * first) while the list showed newest first. It now queues what is on
 * screen. The route lives in app/, so its test lives here.
 */
import React from 'react';
import TestRenderer, {act} from 'react-test-renderer';
import type {DownloadedSurah} from '@/services/player/store/downloadStore';

const download = (
  reciterId: string,
  surahId: string,
  downloadDate: number,
): DownloadedSurah => ({
  reciterId,
  surahId,
  rewayatId: 'rw1',
  filePath: `/${reciterId}-${surahId}.mp3`,
  fileSize: 1,
  downloadDate,
  status: 'completed',
});

// Stored oldest first; the newest belongs to b, the next to a.
const mockDownloads = [
  download('a', '1', 1),
  download('b', '2', 2),
  download('a', '3', 3),
  download('b', '4', 4),
];
const mockUpdateQueue = jest.fn<Promise<void>, [string[], number]>();
const mockShowSheet = jest.fn();
let mockGrouping = 'surah';

jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({
    theme: {
      colors: {text: '#111111', textSecondary: '#555555', background: '#fff'},
      fonts: {},
    },
  }),
}));
jest.mock('@/hooks/useGlassProps', () => ({USE_GLASS: false}));
jest.mock('@/hooks/useBottomInset', () => ({
  useLibraryListBottomPadding: () => 0,
}));
jest.mock('@/hooks/useCollectionNativeHeader', () => ({
  useCollectionNativeHeader: () => undefined,
}));
jest.mock('@/hooks/usePlayerActions', () => ({
  usePlayerActions: () => ({
    updateQueue: mockUpdateQueue,
    addToQueue: jest.fn(),
    play: jest.fn(),
  }),
}));
jest.mock('@/services/analytics/qf/qfAction', () => ({qfPlayAll: jest.fn()}));
jest.mock('expo-router', () => ({
  useRouter: () => ({back: jest.fn(), push: jest.fn()}),
  useLocalSearchParams: () => ({}),
}));
jest.mock('react-native-safe-area-context', () => ({
  useSafeAreaInsets: () => ({top: 0, bottom: 0, left: 0, right: 0}),
}));
jest.mock('@/services/dataService', () => ({
  getReciterByIdSync: (id: string) => ({id, name: id, rewayat: []}),
  getSurahById: (id: number) => ({id, name: `Surah ${id}`}),
}));
jest.mock('@/services/player/store/downloadSelectors', () => ({
  useDownloads: () => mockDownloads,
  useDownloadActions: () => ({
    removeDownload: jest.fn(),
    clearAllDownloads: jest.fn(),
  }),
}));
jest.mock('@/store/collectionViewStore', () => ({
  useCollectionViewPref: () => ({view: 'list', sort: 'recent'}),
  useCollectionViewStore: (
    selector: (state: Record<string, unknown>) => unknown,
  ) =>
    selector({
      downloadsGrouping: mockGrouping,
      setDownloadsGrouping: jest.fn(),
    }),
}));
jest.mock('@/utils/track', () => ({
  createDownloadedTrack: (_r: unknown, _s: unknown, filePath: string) =>
    filePath,
}));
jest.mock('@/i18n/format', () => ({
  getReciterDisplayName: (r: {name: string}) => r.name,
  getSurahDisplayName: (s: {name: string}) => s.name,
  localizeDigits: (value: unknown) => String(value),
}));
jest.mock('@/components/sheets/sheetControl', () => ({
  showSheet: (id: string, options: unknown) => mockShowSheet(id, options),
}));
jest.mock('@/components/collection/CollectionScreenHeader', () => ({
  CollectionScreenHeader: () => null,
  CollectionHeaderActions: () => null,
}));
jest.mock('@/components/collection/CollectionEmptyState', () => ({
  CollectionEmptyState: () => null,
}));
jest.mock('@/components/collection/CollectionStickyHeader', () => ({
  CollectionStickyHeader: () => null,
}));
jest.mock('@/components/collection/CollectionPanel', () => ({
  PanelRow: () => null,
}));
jest.mock('@/components/collection/CollectionArt', () => ({
  SurahCover: () => null,
}));
jest.mock('@/components/collection/CollectionGridTile', () => ({
  CollectionGridTile: () => null,
  useGridTileWidth: () => 100,
  usePaneWidth: () => ({}),
}));
jest.mock('@/components/TrackItem', () => ({TrackItem: () => null}));
jest.mock('@/components/ReciterImage', () => ({ReciterImage: () => null}));
jest.mock('@/components/ActionRow', () => ({ActionGlyph: () => null}));
jest.mock('@/components/ActionIcons', () => ({BackIcon: () => null}));
jest.mock('@/components/Icons', () => ({PlayIcon: () => null}));
jest.mock('@/components/tablet/useIsStackRoot', () => ({
  useIsStackRoot: () => true,
}));
jest.mock('@/components/native/NativeSegmentedControl', () => ({
  NativeSegmentedControl: () => null,
}));
jest.mock('@/components/search/SearchHeader', () => ({
  SearchHeader: () => null,
  useHideHeaderWhileSearching: () => undefined,
}));
jest.mock('@/components/search/SearchEmptyState', () => ({
  SearchEmptyState: () => null,
}));
jest.mock('@/components/sheets/options/OptionsMenu', () => ({
  useNativeOptionsMenu: () => false,
}));
jest.mock('@/components/sheets/options/collectionOptions', () => ({
  CollectionOptionsMenu: () => null,
}));
jest.mock('@/components/sheets/options/downloadOptions', () => ({
  DownloadOptionsMenu: () => null,
}));
jest.mock('@expo/vector-icons', () => ({Feather: () => null}));

import DownloadsScreen from '@/app/(tabs)/(c.collection)/collection/downloads';

jest.setTimeout(30000);

function render() {
  let tree!: TestRenderer.ReactTestRenderer;
  act(() => {
    tree = TestRenderer.create(<DownloadsScreen />);
  });
  return tree;
}

const list = (tree: TestRenderer.ReactTestRenderer) =>
  tree.root.find(node => Array.isArray(node.props.data));

async function playAll(tree: TestRenderer.ReactTestRenderer) {
  await act(async () => {
    await list(tree).props.ListHeaderComponent.props.primary.onPress();
  });
}

beforeEach(() => {
  jest.clearAllMocks();
});

it('plays all surahs newest first, as listed', async () => {
  mockGrouping = 'surah';
  const tree = render();
  await playAll(tree);

  expect(mockUpdateQueue).toHaveBeenCalledWith(
    ['/b-4.mp3', '/a-3.mp3', '/b-2.mp3', '/a-1.mp3'],
    0,
  );
  act(() => tree.unmount());
});

it('plays reciter by reciter when grouped, and one reciter in order', async () => {
  mockGrouping = 'reciter';
  const tree = render();
  await playAll(tree);

  expect(mockUpdateQueue).toHaveBeenLastCalledWith(
    ['/b-4.mp3', '/b-2.mp3', '/a-3.mp3', '/a-1.mp3'],
    0,
  );

  // Long press on the first reciter's heading, then its Play all.
  const {data, renderItem} = list(tree).props;
  act(() => renderItem({item: data[0], index: 0}).props.onLongPress());
  await act(async () => {
    await mockShowSheet.mock.calls[0][1].payload.options[0].onPress();
  });
  expect(mockUpdateQueue).toHaveBeenLastCalledWith(['/b-4.mp3', '/b-2.mp3'], 0);
  act(() => tree.unmount());
});
