// @ai-generated
import React, {act} from 'react';
import TestRenderer from 'react-test-renderer';

const mockHas = jest.fn<Promise<boolean>, [string]>();
let mockListener: (() => void) | null = null;
jest.mock('@/services/content/mutashabihatInstaller', () => ({
  hasSharedPhrases: (key: string) => mockHas(key),
  getSharedPhrases: jest.fn(),
  onMutashabihatChange: (listener: () => void) => {
    mockListener = listener;
    return () => (mockListener = null);
  },
}));
let mockKinds: string[] = [];
jest.mock('@/services/content/contentScope', () => ({
  managedKinds: () => mockKinds,
}));

import {useHasSharedPhrases} from '../useSharedPhrases';

declare const global: {IS_REACT_ACT_ENVIRONMENT?: boolean};
global.IS_REACT_ACT_ENVIRONMENT = true;

let value: boolean | undefined;
function Probe({verseKey}: {verseKey: string | null}) {
  value = useHasSharedPhrases(verseKey);
  return null;
}

// How a read follows the verse and the copy is tested with useRelatedVerses:
// both use useInstalledContent.
it('reads shared phrases where the app manages them, and after an install', async () => {
  mockKinds = ['related_verses'];
  mockHas.mockResolvedValue(false);
  await act(async () => {
    TestRenderer.create(<Probe verseKey="2:3" />);
  });
  expect(value).toBe(false);
  expect(mockHas).not.toHaveBeenCalled();

  mockKinds = ['mutashabihat'];
  await act(async () => {
    TestRenderer.create(<Probe verseKey="2:3" />);
  });
  expect(mockHas).toHaveBeenCalledWith('2:3');
  expect(value).toBe(false);
  mockHas.mockResolvedValue(true);
  await act(async () => mockListener?.());
  expect(value).toBe(true);
});
