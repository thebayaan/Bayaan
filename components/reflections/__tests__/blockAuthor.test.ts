// @ai-generated
/** "Block this user" when the saved lists could not be read at start. */
jest.mock('@react-native-async-storage/async-storage', () =>
  require('@react-native-async-storage/async-storage/jest/async-storage-mock'),
);
jest.mock('@/utils/toastUtils', () => ({showToast: jest.fn()}));

import AsyncStorage from '@react-native-async-storage/async-storage';
import {Alert} from 'react-native';
import '@/i18n';
import {useReflectionBlocksStore} from '@/store/reflectionBlocksStore';
import {showToast} from '@/utils/toastUtils';
import {confirmBlockAuthor} from '../blockAuthor';

const author = {key: 'k', handle: 'aisha', name: 'Aisha'};
const blocked = () => useReflectionBlocksStore.getState().blocked;

function pressBlock(): Promise<boolean> {
  const alert = jest.spyOn(Alert, 'alert').mockImplementation(() => undefined);
  const result = confirmBlockAuthor(author);
  alert.mock.calls[0][2]!.find(b => b.style === 'destructive')!.onPress!();
  alert.mockRestore();
  return result;
}

it('says so and blocks nobody while they can not be read, and blocks once they can', async () => {
  const log = jest.spyOn(console, 'error').mockImplementation();
  const read = jest.mocked(AsyncStorage.getItem);
  read.mockRejectedValueOnce(new Error('locked'));
  await useReflectionBlocksStore.persist.rehydrate();

  read.mockRejectedValueOnce(new Error('locked'));
  expect(await pressBlock()).toBe(false);
  expect(blocked()).toEqual([]);
  expect(showToast).toHaveBeenLastCalledWith(
    "Couldn't block. Please try again.",
    undefined,
    'error',
  );

  expect(await pressBlock()).toBe(true);
  expect(blocked()).toMatchObject([author]);
  expect(showToast).toHaveBeenLastCalledWith('Aisha is blocked');
  log.mockRestore();
});
