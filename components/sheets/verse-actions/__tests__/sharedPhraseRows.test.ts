// @ai-generated
import type {SharedPhrases} from '@/services/content/mutashabihatInstaller';
import {sharedPhraseRows} from '../sharedPhraseRows';

const ranges = [{from: 1, to: 2}];
const SHARED: SharedPhrases = {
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
