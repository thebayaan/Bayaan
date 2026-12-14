// @ai-generated
/**
 * The reader follows the meanings edition chosen in settings even when the
 * word-by-word database has not opened (startup opens it later, lazily).
 */
const mockSetTranslationEdition = jest.fn<void, [string]>();
jest.mock('../WBWDataService', () => ({
  wbwDataService: {
    setTranslationEdition: (id: string) => mockSetTranslationEdition(id),
    initialize: jest.fn(async () => {
      throw new Error('not opened');
    }),
  },
}));

import {followSelectedWbwEdition} from '../selectedWbwEdition';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';

it('follows the selection without an opened database, once', () => {
  useMushafSettingsStore.setState({wbwTranslationId: '104'});
  followSelectedWbwEdition();
  followSelectedWbwEdition();
  expect(mockSetTranslationEdition.mock.calls).toEqual([['104']]);
  useMushafSettingsStore.getState().setWbwTranslationId('1011');
  expect(mockSetTranslationEdition).toHaveBeenLastCalledWith('1011');
  expect(mockSetTranslationEdition).toHaveBeenCalledTimes(2);
});
