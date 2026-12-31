// @ai-generated
/** Settings → Blocked users: how an author is named, also without a name. */
jest.mock('@react-native-async-storage/async-storage', () =>
  require('@react-native-async-storage/async-storage/jest/async-storage-mock'),
);
jest.mock('@/utils/toastUtils', () => ({showToast: jest.fn()}));

import React from 'react';
import {Text} from 'react-native';
import TestRenderer, {act} from 'react-test-renderer';
import '@/i18n';
import BlockedUsersScreen from '@/app/(tabs)/(d.settings)/blocked-users';
import {useReflectionBlocksStore} from '@/store/reflectionBlocksStore';
import {showToast} from '@/utils/toastUtils';

it('names a synced author by name only, and one without a name by username or a label', async () => {
  await useReflectionBlocksStore.persist.rehydrate();
  useReflectionBlocksStore.setState({
    owner: 'account-1',
    blocked: [
      {key: 'a', handle: 'aisha_k', name: 'Aisha', blockedAt: 4},
      {key: 'b', handle: '', name: 'Yusuf', blockedAt: 3},
      {key: 'c', handle: 'maryam', name: '', blockedAt: 2},
      {key: 'd', handle: '', name: '', blockedAt: 1},
    ],
  });
  let tree!: TestRenderer.ReactTestRenderer;
  act(() => {
    tree = TestRenderer.create(<BlockedUsersScreen />);
  });
  const shown = tree.root
    .findAll(node => node.type === Text)
    .map(node => [node.props.children].flat().join(''))
    .filter(text => text !== 'Unblock');
  expect(shown.slice(1)).toEqual([
    'Aisha',
    '@aisha_k',
    'Yusuf',
    'maryam',
    'QuranReflect author',
  ]);
  const unblock = tree.root.findAll(
    node =>
      node.props.accessibilityLabel === 'Unblock QuranReflect author' &&
      typeof node.props.onPress === 'function',
  )[0];
  act(() => unblock.props.onPress());
  expect(showToast).toHaveBeenCalledWith('QuranReflect author is unblocked');
  act(() => tree.unmount());
});
