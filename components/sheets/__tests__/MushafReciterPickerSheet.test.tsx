// @ai-generated
/**
 * The Mushaf reciter picker's Favorites group lists the rewayat of the
 * reciters favourited in the app (services/player/store).
 */
import React from 'react';
import TestRenderer, {act} from 'react-test-renderer';
import type {SheetProps} from 'react-native-actions-sheet';

let mockFavoriteIds: readonly string[] | undefined;

jest.mock('react-native-actions-sheet', () => ({
  SheetManager: {hide: jest.fn()},
}));
jest.mock('@/components/reciter-picker/ReciterPickerSheet', () => ({
  ReciterPickerSheet: (props: {favoriteIds?: readonly string[]}) => {
    mockFavoriteIds = props.favoriteIds;
    return null;
  },
}));
jest.mock('@/store/mushafPlayerStore', () => {
  const state = {
    availableReciters: ['a', 'b'].map(id => ({
      rewayatId: `${id}-hafs`,
      reciterId: id,
      reciterName: `Reciter ${id}`,
      imageUrl: null,
      rewayahName: 'Hafs',
      style: 'murattal',
    })),
    recentRewayatIds: [],
    rewayatId: null,
  };
  return {
    useMushafPlayerStore: (select: (s: typeof state) => unknown) =>
      select(state),
  };
});

import {MushafReciterPickerSheet} from '../MushafReciterPickerSheet';
import {useFavoriteRecitersStore} from '@/services/player/store/favoriteRecitersStore';

it('groups the favourited reciters', () => {
  useFavoriteRecitersStore.setState({favoriteReciterIds: ['b']});
  let renderer!: TestRenderer.ReactTestRenderer;
  act(() => {
    renderer = TestRenderer.create(
      <MushafReciterPickerSheet
        {...({
          sheetId: 'mushaf-reciter-picker',
        } as SheetProps<'mushaf-reciter-picker'>)}
      />,
    );
  });
  expect(mockFavoriteIds).toEqual(['b-hafs']);
  act(() => renderer.unmount());
});
