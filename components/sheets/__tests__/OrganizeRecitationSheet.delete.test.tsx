// @ai-generated
/**
 * Delete in an upload's Edit details sheet removes the audio file for good,
 * so it asks first. It used to delete on the first tap.
 */
import React, {act} from 'react';
import TestRenderer from 'react-test-renderer';
import {Text} from 'react-native';
import type {UploadedRecitation} from '@/types/uploads';

const mockDelete = jest.fn();
const mockConfirm = jest.fn();
const mockHide = jest.fn();

jest.mock('@/utils/confirmDestructive', () => ({
  confirmDestructive: (options: unknown) => mockConfirm(options),
}));
jest.mock('@/components/sheets/sheetControl', () => ({
  hideSheet: (id: string) => mockHide(id),
  showSheet: jest.fn(),
}));
jest.mock('react-native-safe-area-context', () => ({
  useSafeAreaInsets: () => ({top: 0, bottom: 0, left: 0, right: 0}),
  SafeAreaInsetsContext: jest.requireActual('react').createContext(null),
}));
jest.mock('@/hooks/useResponsive', () => ({
  useResponsive: () => ({isTablet: false}),
}));
jest.mock('@/components/sheets/AdaptiveActionSheet', () => {
  const ReactActual = jest.requireActual('react');
  const {View} = jest.requireActual('react-native');
  return {
    __esModule: true,
    default: ({children}: {children?: React.ReactNode}) =>
      ReactActual.createElement(View, null, children),
  };
});
jest.mock('@/components/sheets/SheetGestures', () => ({
  SheetScrollView: jest.requireActual('react-native').ScrollView,
  SheetFooter: jest.requireActual('react-native').View,
}));
jest.mock('@/components/search/SearchField', () => ({
  SearchField: () => null,
}));
jest.mock('@expo/vector-icons', () => ({Feather: () => null}));
jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({
    theme: {
      isDarkMode: false,
      colors: {
        text: '#111111',
        textSecondary: '#666666',
        background: '#ffffff',
      },
    },
  }),
}));
jest.mock('@/store/uploadsStore', () => ({
  useUploadsStore: () => ({
    updateTags: jest.fn(),
    deleteRecitation: mockDelete,
    customReciters: [],
    createCustomReciter: jest.fn(),
  }),
}));
jest.mock('@/services/dataService', () => ({
  getSurahById: () => undefined,
  getReciterName: () => null,
}));
jest.mock('@/utils/search/catalog', () => ({
  rankReciters: () => [],
  rankSurahs: () => [],
}));

import {OrganizeRecitationSheet} from '../OrganizeRecitationSheet';

const recitation = {
  id: 'upload-1',
  filePath: 'upload-1.mp3',
  originalFilename: 'recording.mp3',
  duration: 125,
  dateAdded: 0,
  type: null,
} as unknown as UploadedRecitation;

it('asks before deleting and only deletes once confirmed', async () => {
  let renderer!: TestRenderer.ReactTestRenderer;
  act(() => {
    renderer = TestRenderer.create(
      <OrganizeRecitationSheet
        sheetId="organize-recitation"
        payload={{recitation}}
      />,
    );
  });
  const deleteButton = renderer.root.find(
    node =>
      typeof node.props.onPress === 'function' &&
      node.findAll(
        child =>
          child.type === Text && child.props.children === 'Delete Recitation',
      ).length > 0,
  );

  act(() => deleteButton.props.onPress());

  expect(mockDelete).not.toHaveBeenCalled();
  expect(mockHide).not.toHaveBeenCalled();
  expect(mockConfirm).toHaveBeenCalledTimes(1);
  const {message, onConfirm, overModal} = mockConfirm.mock.calls[0][0];
  // The sheet is a modal on iPad, where the root dialog can't show over it.
  expect(overModal).toBe(true);
  expect(message).toContain('recording.mp3');

  await act(async () => {
    await onConfirm();
  });
  expect(mockDelete).toHaveBeenCalledWith('upload-1');
  expect(mockHide).toHaveBeenCalledWith('organize-recitation');
});
