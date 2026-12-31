// @ai-generated
import type {SharedWording} from '@/hooks/useSharedPhrases';
import {sharedPhraseRows} from '../sharedPhraseRows';

const ranges = [{from: 1, to: 2}];
const SHARED: SharedWording = {
  phrases: [
    {key: 'a', ranges, verseCount: 2, verses: [{verseKey: '8:3', ranges}]},
    {
      key: 'b',
      ranges,
      verseCount: 3,
      verses: [
        {verseKey: '8:3', ranges},
        {verseKey: '22:35', ranges},
      ],
    },
  ],
  pairs: [],
  sources: ['The source'],
};

const keys = (...toggled: string[]) =>
  sharedPhraseRows(SHARED, new Set(toggled)).map(row => row.key);

it('opens the first phrase, and the others when they are tapped', () => {
  expect(keys()).toEqual(['a', 'a:8:3', 'b', 'source:The source']);
  expect(keys('b')).toEqual([
    'a',
    'a:8:3',
    'b',
    'b:8:3',
    'b:22:35',
    'source:The source',
  ]);
  expect(keys('a')).toEqual(['a', 'b', 'source:The source']);
});

it('says which phrases are open', () => {
  const open = sharedPhraseRows(SHARED, new Set()).flatMap(row =>
    row.type === 'phrase' ? [row.expanded] : [],
  );
  expect(open).toEqual([true, false]);
});

it('lists the similar verses under the phrases, or alone, before the credit', () => {
  const none = {differences: [], askedDifferences: []};
  const pairs = [
    {key: 'x', verseKey: '20:70', ranges, ...none},
    {key: 'y', verseKey: '26:48', ranges, ...none},
  ];
  const rows = (shared: SharedWording) =>
    sharedPhraseRows(shared, new Set()).map(row => row.key);
  const similar = ['similar', 'x', 'y', 'source:The source'];
  expect(rows({...SHARED, pairs})).toEqual(['a', 'a:8:3', 'b', ...similar]);
  expect(rows({...SHARED, phrases: [], pairs})).toEqual(similar);
});
