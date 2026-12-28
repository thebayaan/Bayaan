// @ai-generated
/**
 * Without native menus (Android) the ••• on a reciter's downloads did
 * nothing: the header left the press to a menu that draws nothing there.
 */
import React from 'react';
import TestRenderer, {act} from 'react-test-renderer';

const mockShowSheet = jest.fn();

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
    addToQueue: jest.fn(),
    updateQueue: jest.fn(),
    toggleShuffle: jest.fn(),
  }),
}));
jest.mock('expo-router', () => ({
  useRouter: () => ({back: jest.fn(), push: jest.fn()}),
}));
jest.mock('react-native-safe-area-context', () => ({
  useSafeAreaInsets: () => ({top: 0, bottom: 0, left: 0, right: 0}),
}));
jest.mock('@/services/dataService', () => ({
  getReciterByIdSync: (id: string) => ({id, name: id, rewayat: []}),
  getSurahById: (id: number) => ({id, name: `Surah ${id}`}),
}));
jest.mock('@/services/player/store/downloadSelectors', () => ({
  useDownloads: () => [],
  useDownloadActions: () => ({removeDownload: jest.fn()}),
}));
jest.mock('@/services/player/store/recentlyPlayedStore', () => ({
  useRecentlyPlayedStore: () => jest.fn(),
}));
jest.mock('@/services/player/store/playerStore', () => ({
  usePlayerStore: () => false,
}));
jest.mock('@/services/rewayah/RewayahIdentity', () => ({
  getDisplayLabelFromName: (name: string) => name,
}));
jest.mock('@/utils/track', () => ({createDownloadedTrack: jest.fn()}));
jest.mock('@/i18n/format', () => ({
  getReciterDisplayName: (reciter: {name: string}) => reciter.name,
}));
jest.mock('@/components/sheets/sheetControl', () => ({
  showSheet: (id: string, options: unknown) => mockShowSheet(id, options),
}));
jest.mock('@/components/SurahItem', () => ({SurahItem: () => null}));
jest.mock('@/components/ReciterImage', () => ({ReciterImage: () => null}));
jest.mock('@/components/ActionIcons', () => ({BackIcon: () => null}));
jest.mock('@/components/Icons', () => ({
  PlayIcon: () => null,
  ShuffleIcon: () => null,
}));
jest.mock('@/components/collection/CollectionStickyHeader', () => ({
  CollectionStickyHeader: () => null,
}));
jest.mock('@/components/sheets/options/OptionsMenu', () => ({
  useNativeOptionsMenu: () => false,
}));
// As the real one does without native menus: an element that draws nothing.
jest.mock('@/components/sheets/options/collectionOptions', () => ({
  CollectionOptionsMenu: () => null,
}));
jest.mock('@/components/sheets/options/downloadOptions', () => ({
  DownloadOptionsMenu: () => null,
}));
jest.mock('@expo/vector-icons', () => ({Feather: () => null}));

import {ReciterDownloadsList} from '../ReciterDownloadsList';
import {Feather} from '@expo/vector-icons';

jest.setTimeout(30000);

it('opens the options sheet from the ••• button', () => {
  let tree!: TestRenderer.ReactTestRenderer;
  act(() => {
    tree = TestRenderer.create(<ReciterDownloadsList reciterId="r1" />);
  });
  let button = tree.root.find(
    node =>
      (node.type as unknown) === Feather &&
      node.props.name === 'more-horizontal',
  ).parent!;
  while (!('onPress' in button.props)) button = button.parent!;

  act(() => button.props.onPress());

  expect(mockShowSheet).toHaveBeenCalledWith(
    'collection-options',
    expect.anything(),
  );
  act(() => tree.unmount());
});
