// @ai-generated
/**
 * All reciters, three release bugs: the grid was sized from the window and
 * clipped beside the iPad sidebar; the "Ruwais and Rawh" card, which has no
 * canonical rewayah id, listed everyone; and Android had no sort or filter.
 */
import React from 'react';
import TestRenderer, {act} from 'react-test-renderer';
import type {Theme} from '@/utils/themeUtils';

const mockShowSheet = jest.fn();
const mockSetSort = jest.fn();
let mockView = 'list';

jest.mock('expo-router', () => ({
  useRouter: () => ({back: jest.fn(), push: jest.fn()}),
  useNavigation: () => ({setOptions: jest.fn()}),
}));
jest.mock('expo-router/react-navigation', () => ({useHeaderHeight: () => 0}));
jest.mock('@/hooks/usePlayerActions', () => ({
  usePlayerActions: () => ({updateQueue: jest.fn()}),
}));
jest.mock('@/services/player/store/recentlyPlayedStore', () => ({
  useRecentlyPlayedStore: () => jest.fn(),
}));
jest.mock('@/hooks/useSettings', () => {
  const state = {reciterPreferences: {}, setReciterPreference: jest.fn()};
  const useSettings = () => state;
  useSettings.getState = () => state;
  return {useSettings};
});
jest.mock('@/services/dataService', () => ({getSurahById: jest.fn()}));
jest.mock('@/utils/track', () => ({createTracksForReciter: jest.fn()}));
jest.mock('../ReciterBrowseItems', () => ({
  CARD_GAP: 8,
  ReciterPanelRow: () => null,
  ReciterCard: () => null,
}));
jest.mock('@shopify/flash-list', () => {
  const ReactModule = jest.requireActual('react');
  const FlashList = ReactModule.forwardRef(
    (
      props: {
        data: unknown[];
        ListHeaderComponent: React.ReactNode;
        renderItem: (info: {item: unknown}) => React.ReactNode;
      },
      _ref: unknown,
    ) =>
      ReactModule.createElement(
        ReactModule.Fragment,
        null,
        props.ListHeaderComponent,
        props.data.map((item, index) =>
          ReactModule.createElement(
            ReactModule.Fragment,
            {key: index},
            props.renderItem({item}),
          ),
        ),
      ),
  );
  return {FlashList};
});
jest.mock('@/data/reciterData', () => {
  const reciter = (id: string, rewayah: string) => ({
    id,
    name: id,
    date: null,
    image_url: null,
    rewayat: [
      {id: `${id}-1`, name: rewayah, style: 'murattal', surah_list: [1]},
    ],
  });
  return {
    RECITERS: [
      reciter('combined', "Rowis and Rawh A'n Yakoob Al Hadrami"),
      reciter('rawh', "Rawh A'n Ya'qub"),
      ...Array.from({length: 10}, (_, i) =>
        reciter(`hafs${i}`, "Hafs A'n Assem"),
      ),
    ],
  };
});
jest.mock('@/components/sheets/sheetControl', () => ({
  showSheet: (id: string, options: unknown) => mockShowSheet(id, options),
}));
jest.mock('@/services/player/store/playerStore', () => ({
  usePlayerStore: {getState: () => ({settings: {shuffle: false}})},
}));
jest.mock('@/utils/shareUtils', () => ({
  reciterShareUrl: jest.fn(),
  shareUrl: jest.fn(),
}));
jest.mock('@/services/player/store/downloadStore', () => ({
  useDownloadStore: (selector: (state: {downloads: unknown[]}) => unknown) =>
    selector({downloads: []}),
}));
jest.mock('@/store/collectionViewStore', () => ({
  useCollectionViewPref: () => ({
    view: mockView,
    sort: 'name',
    setView: jest.fn(),
    setSort: mockSetSort,
  }),
}));
jest.mock('@/components/native/NativeMenu', () => ({NativeMenu: () => null}));
jest.mock('@/components/native/nativeMenus', () => ({
  nativeMenusAvailable: false,
}));
jest.mock('@/components/search/SearchHeader', () => ({
  SearchHeader: () => null,
  useHideHeaderWhileSearching: () => undefined,
}));
jest.mock('@/components/search/SearchEmptyState', () => ({
  SearchEmptyState: () => null,
}));
jest.mock('@/components/TintedHeader', () => ({tintedHeaderRight: () => ({})}));
jest.mock('@/components/ActionIcons', () => ({SearchIcon: () => null}));
jest.mock('expo-symbols', () => ({SymbolView: () => null}));
jest.mock('@/components/collection/CollectionPanel', () => ({
  PANEL_MARGIN: 16,
  PANEL_ROW_PADDING: 18,
}));
jest.mock('@/components/settings/SettingsList', () => ({
  GROUPED_HEADER_GAP: 8,
  GROUPED_SECTION_GAP: 22,
  groupedHeaderStyle: () => ({}),
}));
jest.mock('../AlphabetRail', () => ({AlphabetRail: () => null}));
jest.mock('@/components/Header', () => ({
  __esModule: true,
  default: () => null,
}));
jest.mock('@/hooks/useFavoriteReciters', () => ({
  useFavoriteReciters: () => ({
    favoriteReciters: [],
    isFavoriteReciter: () => false,
    toggleFavorite: jest.fn(),
  }),
}));
jest.mock('@/hooks/useTabReciterPath', () => ({
  useReciterProfilePathname: () => '/(tabs)/(a.home)/reciter/[id]',
}));
jest.mock('@/hooks/useResponsive', () => ({
  useResponsive: () => ({isTablet: true}),
}));
jest.mock('@/hooks/useGlassProps', () => ({USE_GLASS: false}));
jest.mock('@/hooks/useBottomInset', () => ({useBottomInset: () => 0}));
jest.mock('react-native-safe-area-context', () => ({
  useSafeAreaInsets: () => ({top: 0, bottom: 0, left: 0, right: 0}),
}));
jest.mock('@expo/vector-icons', () => ({
  Feather: () => null,
  MaterialIcons: () => null,
}));

import BrowseReciters from '../BrowseReciters';
import {CARD_GAP, ReciterCard, ReciterPanelRow} from '../ReciterBrowseItems';
import {moderateScale} from '@/utils/scale';

const theme = {
  colors: {text: '#000000', textSecondary: '#666666', background: '#ffffff'},
} as unknown as Theme;

function render(
  props: Partial<React.ComponentProps<typeof BrowseReciters>> = {},
) {
  let tree!: TestRenderer.ReactTestRenderer;
  act(() => {
    tree = TestRenderer.create(
      <BrowseReciters theme={theme} onBack={jest.fn()} {...props} />,
    );
  });
  return tree;
}

const items = (tree: TestRenderer.ReactTestRenderer, type: unknown) =>
  tree.root.findAll(node => (node.type as unknown) === type);

const listed = (tree: TestRenderer.ReactTestRenderer) =>
  items(tree, ReciterPanelRow)
    .map(row => row.props.reciter.id)
    .sort();

const byLabel = (tree: TestRenderer.ReactTestRenderer, label: string) =>
  tree.root.find(
    node =>
      node.props.accessibilityLabel === label &&
      typeof node.props.onPress === 'function',
  );

beforeEach(() => {
  jest.clearAllMocks();
  mockView = 'list';
});

it('sizes the grid from the pane, not the window', () => {
  mockView = 'grid';
  const tree = render();
  const paneWidth = 500; // The test window is wider than this.
  act(() => {
    tree.root
      .find(node => typeof node.props.onLayout === 'function')
      .props.onLayout({nativeEvent: {layout: {width: paneWidth}}});
  });

  const cards = items(tree, ReciterCard);
  const row = cards[0].parent!.findAll(
    node => (node.type as unknown) === ReciterCard,
  );
  const used =
    row.length * cards[0].props.width +
    (row.length - 1) * CARD_GAP +
    moderateScale(24) * 2;
  expect(row.length).toBeGreaterThanOrEqual(3);
  expect(used).toBeLessThanOrEqual(paneWidth + 0.01);
});

it('lists only the combined recordings from the Ruwais and Rawh card', () => {
  const tree = render({
    initialTeacher: "Ya'qub",
    initialStudent: 'Ruwais and Rawh',
  });
  expect(listed(tree)).toEqual(['combined']);
});

it('offers the sort and filter entries in a sheet without native menus', () => {
  const tree = render();
  act(() => byLabel(tree, 'View and sort').props.onPress());

  expect(mockShowSheet).toHaveBeenCalledWith('view-menu', expect.anything());
  const {entries, onSelect} = mockShowSheet.mock.calls[0][1].payload;
  expect(
    entries.flatMap((group: {items: {id: string}[]}) =>
      group.items.map(item => item.id),
    ),
  ).toEqual([
    'view:cards',
    'view:list',
    'sort:name',
    'sort:recent',
    'show:complete',
    'show:downloaded',
  ]);
  act(() => onSelect('sort:recent'));
  expect(mockSetSort).toHaveBeenCalledWith('recent');
});
