// @ai-generated
import React, {act} from 'react';
import TestRenderer from 'react-test-renderer';

const mockHas = jest.fn<Promise<boolean>, [string]>();
const mockGet = jest.fn();
let mockListener: (() => void) | null = null;
jest.mock('@/services/content/mutashabihatInstaller', () => ({
  hasSharedPhrases: (key: string) => mockHas(key),
  getSharedPhrases: (key: string) => mockGet(key),
  onMutashabihatChange: (listener: () => void) => {
    mockListener = listener;
    return () => (mockListener = null);
  },
}));
const mockHasPairs = jest.fn<Promise<boolean>, [string]>();
const mockGetPairs = jest.fn();
let mockPairsListener: (() => void) | null = null;
jest.mock('@/services/content/similarWordingInstaller', () => ({
  hasSimilarWording: (key: string) => mockHasPairs(key),
  getSimilarWording: (key: string) => mockGetPairs(key),
  onSimilarWordingChange: (listener: () => void) => {
    mockPairsListener = listener;
    return () => (mockPairsListener = null);
  },
}));
let mockKinds: string[] = [];
jest.mock('@/services/content/contentScope', () => ({
  managedKinds: () => mockKinds,
}));

import {
  useHasSharedPhrases,
  useSharedPhrases,
  type SharedWording,
} from '../useSharedPhrases';

declare const global: {IS_REACT_ACT_ENVIRONMENT?: boolean};
global.IS_REACT_ACT_ENVIRONMENT = true;

let value: boolean | undefined;
function Probe({verseKey}: {verseKey: string | null}) {
  value = useHasSharedPhrases(verseKey);
  return null;
}

let shared: SharedWording | undefined;
function ListProbe() {
  shared = useSharedPhrases('2:3');
  return null;
}

beforeEach(() => {
  mockKinds = ['mutashabihat', 'similar_wording'];
  mockHas.mockResolvedValue(false);
  mockHasPairs.mockResolvedValue(false);
  mockGet.mockResolvedValue({phrases: [], sources: []});
  mockGetPairs.mockResolvedValue({pairs: [], sources: []});
});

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

it('reads the similar verses where the app manages only those', async () => {
  mockKinds = ['similar_wording'];
  mockHasPairs.mockResolvedValue(true);
  await act(async () => {
    TestRenderer.create(<Probe verseKey="2:3" />);
  });
  expect(value).toBe(true);
});

it('has something for a verse with only similar verses, and after their install', async () => {
  let renderer: TestRenderer.ReactTestRenderer | undefined;
  await act(async () => {
    renderer = TestRenderer.create(<Probe verseKey="2:3" />);
  });
  expect(value).toBe(false);
  mockHasPairs.mockResolvedValue(true);
  await act(async () => mockPairsListener?.());
  expect(value).toBe(true);
  // Phrases that cannot be read do not hide the similar verses.
  mockHas.mockRejectedValue(new Error('disk'));
  await act(async () => mockListener?.());
  expect(value).toBe(true);
  act(() => renderer?.unmount());
  expect([mockListener, mockPairsListener]).toEqual([null, null]);
});

it('reads both lists, credits a source once, and does without one that fails', async () => {
  const phrases = [{key: 'p'}];
  const pairs = [{key: 's'}];
  mockGet.mockResolvedValue({phrases, sources: ['Quran Foundation']});
  mockGetPairs.mockResolvedValue({pairs, sources: ['Quran Foundation']});
  await act(async () => {
    TestRenderer.create(<ListProbe />);
  });
  expect(shared).toEqual({phrases, pairs, sources: ['Quran Foundation']});
  mockGet.mockRejectedValue(new Error('disk'));
  await act(async () => mockListener?.());
  expect(shared).toEqual({phrases: [], pairs, sources: ['Quran Foundation']});
  mockGet.mockResolvedValue({phrases, sources: ['Quran Foundation']});
  mockGetPairs.mockRejectedValue(new Error('disk'));
  await act(async () => mockPairsListener?.());
  expect(shared).toEqual({phrases, pairs: [], sources: ['Quran Foundation']});
});
