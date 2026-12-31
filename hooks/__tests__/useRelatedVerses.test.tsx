// @ai-generated
import React, {act} from 'react';
import TestRenderer from 'react-test-renderer';

const mockHas = jest.fn<Promise<boolean>, [string]>();
let mockListeners: (() => void)[] = [];
jest.mock('@/services/content/relatedVersesInstaller', () => ({
  hasRelatedVerses: (key: string) => mockHas(key),
  getRelatedVerses: jest.fn(),
  onRelatedVersesChange: (listener: () => void) => {
    mockListeners.push(listener);
    return () => {
      mockListeners = mockListeners.filter(item => item !== listener);
    };
  },
}));
let mockKinds: string[] = [];
jest.mock('@/services/content/contentScope', () => ({
  managedKinds: () => mockKinds,
}));

import {useHasRelatedVerses} from '../useRelatedVerses';

declare const global: {IS_REACT_ACT_ENVIRONMENT?: boolean};
global.IS_REACT_ACT_ENVIRONMENT = true;

let value: boolean | undefined;
function Probe({verseKey}: {verseKey: string | null}) {
  value = useHasRelatedVerses(verseKey);
  return null;
}
let renderer: TestRenderer.ReactTestRenderer;
async function show(verseKey: string | null) {
  await act(async () => {
    if (renderer) renderer.update(<Probe verseKey={verseKey} />);
    else renderer = TestRenderer.create(<Probe verseKey={verseKey} />);
  });
}

beforeEach(() => {
  mockKinds = ['related_verses'];
  mockHas.mockReset();
});

it('follows the verse, the installed copy and failed reads', async () => {
  mockHas.mockImplementation(async key => key === '2:255');
  await show('2:255');
  expect(value).toBe(true);
  await show('1:1');
  expect(value).toBe(false);

  // An install while the sheet is open.
  mockHas.mockResolvedValue(true);
  await act(async () => mockListeners.forEach(listener => listener()));
  expect(value).toBe(true);

  // No verse: nothing is read, and the last answer is not kept.
  mockHas.mockClear();
  await show(null);
  expect(value).toBe(false);
  expect(mockHas).not.toHaveBeenCalled();
  expect(mockListeners).toHaveLength(0);

  mockHas.mockRejectedValue(new Error('disk'));
  await show('2:3');
  expect(value).toBe(false);
});

it('never shows a slow answer for an earlier verse', async () => {
  let answer: (found: boolean) => void = () => undefined;
  mockHas.mockImplementationOnce(
    () => new Promise(resolve => (answer = resolve)),
  );
  await show('2:4');
  mockHas.mockResolvedValue(false);
  await show('2:5');
  await act(async () => answer(true));
  expect(value).toBe(false);
});

it('reads nothing where the app does not manage related verses', async () => {
  mockKinds = [];
  await show('2:6');
  expect(value).toBe(false);
  expect(mockHas).not.toHaveBeenCalled();
});
