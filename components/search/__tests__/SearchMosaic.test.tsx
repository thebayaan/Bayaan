// @ai-generated
/**
 * Your uploads lives in the Library tab. Opened from Search before Library
 * was ever visited, it needs withAnchor, or the Library stack holds only
 * Uploads and the tab has no home to go back to.
 */
import React from 'react';
import TestRenderer, {act} from 'react-test-renderer';
import {SearchMosaic} from '../SearchMosaic';

const mockPush = jest.fn();
jest.mock('expo-router', () => ({
  useRouter: () => ({push: mockPush}),
}));
jest.mock('@/hooks/useAdhkarStack', () => ({
  useAdhkarRoot: () => '/(tabs)/(b.search)/adhkar',
}));
jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({theme: {colors: {text: '#000000'}, fonts: {}}}),
}));
jest.mock('@/data/systemPlaylists', () => ({getAllSystemPlaylists: () => []}));
jest.mock('@/components/collection/CollectionArt', () => ({
  CollectionPreview: () => null,
  SurahMosaic: () => null,
}));
jest.mock('@/components/collection/CollectionGridTile', () => ({
  CollectionGridTile: (props: Record<string, unknown>) =>
    jest.requireActual('react').createElement('Tile', props),
  GRID_GAP: 0,
  GRID_PADDING: 0,
  useGridTileWidth: () => 100,
}));
jest.mock('@/components/collection/CollectionPanel', () => ({
  PANEL_RADIUS: 0,
  PANEL_ROW_PADDING: 0,
  usePanelColor: () => '#ffffff',
}));
jest.mock('@/components/search/AdhkarArt', () => ({AdhkarArt: () => null}));
jest.mock('../ReciteCard', () => ({
  ReciteTile: () => null,
  openReciteToSearch: jest.fn(),
}));
jest.mock('@/components/sheets/sheetControl', () => ({showSheet: jest.fn()}));
jest.mock('@/services/dataService', () => ({getAllReciters: async () => []}));
jest.mock('@/services/adhkar/AdhkarService', () => ({
  adhkarService: {getAllSuperCategories: async () => []},
}));
jest.mock('@/store/uploadsStore', () => ({
  useUploadsStore: (select: (s: unknown) => unknown) =>
    select({recitations: [], loading: false}),
}));
jest.mock('@expo/vector-icons', () => ({Feather: () => null}));

it('opens Your uploads with the Library home under it', async () => {
  let renderer!: TestRenderer.ReactTestRenderer;
  await act(async () => {
    renderer = TestRenderer.create(<SearchMosaic />);
  });
  const tile = renderer.root
    .findAll(n => (n.type as unknown) === 'Tile')
    .find(n => n.props.title === 'Your uploads')!;

  act(() => tile.props.onPress());

  expect(mockPush).toHaveBeenCalledWith(
    '/(tabs)/(c.collection)/collection/uploads',
    {withAnchor: true},
  );
});
