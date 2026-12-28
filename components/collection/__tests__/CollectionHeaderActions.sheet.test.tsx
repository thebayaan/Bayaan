// @ai-generated
/**
 * Without native menus (Android) the Collection screens had no view or sort
 * menu at all, so Playlists was stuck as a grid. The same entries now open
 * as a sheet.
 */
import React from 'react';
import {Text} from 'react-native';
import TestRenderer, {act} from 'react-test-renderer';

const mockShowSheet = jest.fn();
const mockHideSheet = jest.fn(async () => undefined);
const mockSetView = jest.fn();

jest.mock('@/components/sheets/sheetControl', () => ({
  showSheet: (id: string, options: unknown) => mockShowSheet(id, options),
  hideSheet: () => mockHideSheet(),
}));
jest.mock('@/components/sheets/AdaptiveActionSheet', () => ({
  __esModule: true,
  default: ({children}: {children?: React.ReactNode}) => children,
}));
jest.mock('@/components/sheets/useSheetBottomPadding', () => ({
  useSheetBottomPadding: () => 0,
}));
jest.mock('@/components/native/NativeMenu', () => ({NativeMenu: () => null}));
jest.mock('@/components/native/nativeMenus', () => ({
  nativeMenusAvailable: false,
}));
jest.mock('@/components/collection/CollectionArt', () => ({
  CollectionPreview: () => null,
}));
jest.mock('@/components/ActionRow', () => ({
  ACTION_ROW: {gap: 8, pillFont: 14},
  actionCircleStyle: () => ({}),
  actionPillStyle: () => ({}),
}));
jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({
    theme: {
      colors: {text: '#111111', textSecondary: '#555555', background: '#fff'},
      fonts: {},
    },
  }),
}));
jest.mock('@/hooks/useGlassProps', () => ({USE_GLASS: false}));
jest.mock('@/store/collectionViewStore', () => ({
  COLLECTION_HAS_VIEW: {playlists: true},
  COLLECTION_SORTS: {playlists: ['updated', 'title']},
  useCollectionViewPref: () => ({
    view: 'grid',
    sort: 'updated',
    setView: mockSetView,
    setSort: jest.fn(),
  }),
}));
jest.mock('expo-symbols', () => ({SymbolView: () => null}));
jest.mock('@expo/vector-icons', () => ({
  Feather: () => null,
  MaterialIcons: () => null,
}));

import {CollectionHeaderActions} from '../CollectionScreenHeader';
import {ViewMenuSheet} from '@/components/sheets/ViewMenuSheet';

it('opens the view and sort entries in a sheet and applies the pick', async () => {
  let header!: TestRenderer.ReactTestRenderer;
  act(() => {
    header = TestRenderer.create(
      <CollectionHeaderActions screen="playlists" />,
    );
  });
  act(() => {
    header.root
      .find(
        node =>
          node.props.accessibilityLabel === 'View and sort' &&
          typeof node.props.onPress === 'function',
      )
      .props.onPress();
  });
  expect(mockShowSheet).toHaveBeenCalledWith('view-menu', expect.anything());
  const {payload} = mockShowSheet.mock.calls[0][1];

  let sheet!: TestRenderer.ReactTestRenderer;
  act(() => {
    sheet = TestRenderer.create(
      <ViewMenuSheet sheetId="view-menu" payload={payload} />,
    );
  });
  const row = (label: string) =>
    sheet.root.find(
      node =>
        typeof node.props.onPress === 'function' &&
        node.findAll(
          child => child.type === Text && child.props.children === label,
        ).length > 0,
    );
  expect(row('Grid').props.accessibilityState).toEqual({selected: true});

  await act(async () => {
    await row('List').props.onPress();
  });
  expect(mockHideSheet).toHaveBeenCalled();
  expect(mockSetView).toHaveBeenCalledWith('list');
});
