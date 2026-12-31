// @ai-generated
import type {RelatedVerses} from '@/services/content/relatedVersesInstaller';
import {
  RELATED_PAGE_SIZE,
  relatedVerseRef,
  relatedVerseRows,
} from '../relatedVerseRows';

const spans = (count: number) =>
  Array.from({length: count}, (_, i) => ({surah: 2, from: i + 1, to: i + 1}));

const related = (counts: number[]): RelatedVerses => ({
  topics: [
    {
      key: 'topic',
      name: 'Allah',
      sections: counts.map((count, i) => ({
        key: `s${i}`,
        heading: i ? `Heading ${i}` : null,
        spans: spans(count),
      })),
    },
  ],
  sources: ['The source'],
});

const types = (rows: ReturnType<typeof relatedVerseRows>) =>
  rows.map(row => row.type);

it('lists the topic, its headings, their verses and the source', () => {
  const rows = relatedVerseRows(related([1, 2]), new Set());
  expect(types(rows)).toEqual([
    'topic',
    'verse',
    'heading',
    'verse',
    'verse',
    'source',
  ]);
  expect(new Set(rows.map(row => row.key)).size).toBe(rows.length);
});

it('shows the first 20 of each heading, and the rest once asked for', () => {
  const data = related([RELATED_PAGE_SIZE, 35]);
  const closed = relatedVerseRows(data, new Set());
  expect(types(closed).filter(type => type === 'verse')).toHaveLength(40);
  expect(closed.filter(row => row.type === 'more')).toEqual([
    {type: 'more', key: 's1:more', section: 's1', hidden: 15, expanded: false},
  ]);
  const open = relatedVerseRows(data, new Set(['s1']));
  expect(types(open).filter(type => type === 'verse')).toHaveLength(55);
  expect(open.find(row => row.type === 'more')).toMatchObject({expanded: true});
});

it('names a verse, a range, and a Hafs reference in another rewayah', () => {
  expect(relatedVerseRef({surah: 2, from: 40, to: 40}, false)).toBe('2:40');
  expect(relatedVerseRef({surah: 2, from: 40, to: 41}, false)).toBe('2:40-41');
  expect(relatedVerseRef({surah: 2, from: 40, to: 41}, true)).toBe(
    'Hafs 2:40-41',
  );
});
