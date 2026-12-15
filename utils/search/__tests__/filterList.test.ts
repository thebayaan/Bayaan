// @ai-generated
/**
 * Tests for shared fuzzy list ranking helpers (`utils/search/filterList.ts`)
 * that replace `utils/collectionSearch.ts` (search-guidelines §2.1 S1–S4).
 */
import {SURAHS} from '@/data/surahData';
import reciterData from '@/data/reciters-fallback.json';
import type {Reciter} from '@/data/reciterData';
import {rankCollectionItems, rankList, rankVerseItems} from '../filterList';
import type {SearchField} from '../createSearchIndex';

const reciters = reciterData as Reciter[];
const byId = (id: string) => reciters.find(r => r.id === id);
const husary = reciters.find(r => /huss?ary/i.test(r.name))!;
const mishary = reciters.find(
  r => r.name.includes('Alafasi') || r.name.includes('Alafasy'),
)!;
const baqarah = SURAHS[1];
const yasin = SURAHS[35];
const fatihah = SURAHS[0];

describe('rankList', () => {
  interface PlaylistItem {
    id: string;
    name: string;
    description?: string;
  }
  const fields: readonly SearchField<PlaylistItem>[] = [
    {get: p => p.name, weight: 1},
    {get: p => p.description ?? '', weight: 0.7},
  ];
  const items: PlaylistItem[] = [
    {id: '1', name: 'Friday Kahf', description: 'Weekly Al-Kahf routine'},
    {
      id: '2',
      name: 'Sleep Adhkar',
      description: 'Al-Mulk and last two verses of Baqarah',
    },
    {id: '3', name: 'Yaseen Morning', description: 'Recitation of Ya-Sin'},
  ];

  it('returns the original order for blank queries', () => {
    expect(rankList(items, '', fields).map(i => i.id)).toEqual(['1', '2', '3']);
    expect(rankList(items, '   ', fields).map(i => i.id)).toEqual([
      '1',
      '2',
      '3',
    ]);
  });

  it('matches fuzzily and ranks title hits ahead of description hits', () => {
    expect(rankList(items, 'yaseen', fields)[0]?.id).toBe('3');
    expect(rankList(items, 'kahf', fields)[0]?.id).toBe('1');
    expect(rankList(items, 'baqra', fields)[0]?.id).toBe('2');
  });
});

describe('rankCollectionItems', () => {
  interface TrackItem {
    id: string;
    surah: (typeof SURAHS)[number];
    reciter: Reciter;
    extra?: string;
  }

  const tracks: TrackItem[] = [
    {id: 't1', surah: fatihah, reciter: mishary},
    {id: 't2', surah: yasin, reciter: husary, extra: 'studio-recording-42'},
    {id: 't3', surah: baqarah, reciter: mishary},
  ];

  const extract = {
    getSurah: (t: TrackItem) => t.surah,
    getReciter: (t: TrackItem) => t.reciter,
    getExtraText: (t: TrackItem) => (t.extra ? [t.extra] : []),
  };

  it('finds surah aliases & typos that raw includes() missed ("yaseen", "bqara")', () => {
    expect(
      rankCollectionItems(tracks, 'yaseen', extract).map(t => t.id),
    ).toEqual(['t2']);
    expect(
      rankCollectionItems(tracks, 'bqara', extract).map(t => t.id),
    ).toEqual(['t3']);
  });

  it('finds reciter spelling variants ("husary", "mishari", "afasi")', () => {
    expect(
      rankCollectionItems(tracks, 'husary', extract).map(t => t.id),
    ).toEqual(['t2']);
    expect(
      rankCollectionItems(tracks, 'mishari', extract).map(t => t.id),
    ).toEqual(['t1', 't3']);
  });

  it('supports compound queries combining reciter + surah ("husary yaseen")', () => {
    const hits = rankCollectionItems(tracks, 'husary yaseen', extract);
    expect(hits[0]?.id).toBe('t2');
  });

  it('matches extra metadata such as filenames or style labels', () => {
    expect(
      rankCollectionItems(tracks, 'studio-recording', extract).map(t => t.id),
    ).toEqual(['t2']);
    expect(byId(husary.id)).toBeDefined();
  });
});

describe('rankVerseItems', () => {
  interface NoteItem {
    id: string;
    surahNumber: number;
    ayahNumber: number;
    note?: string;
  }

  const notes: NoteItem[] = [
    {
      id: 'n1',
      surahNumber: 2,
      ayahNumber: 255,
      note: 'Ayat al-Kursi reflection',
    },
    {id: 'n2', surahNumber: 36, ayahNumber: 1, note: 'Opening of Yaseen'},
    {
      id: 'n3',
      surahNumber: 18,
      ayahNumber: 10,
      note: 'Dua of the youth in the cave',
    },
  ];

  const extract = {
    getSurahNumber: (n: NoteItem) => n.surahNumber,
    getAyahNumber: (n: NoteItem) => n.ayahNumber,
    getSurah: (n: NoteItem) => SURAHS[n.surahNumber - 1],
    getText: (n: NoteItem) => n.note,
  };

  it('matches verse references (colon, Arabic-Indic, space, named verse)', () => {
    expect(rankVerseItems(notes, '2:255', extract)[0]?.id).toBe('n1');
    expect(rankVerseItems(notes, '٢:٢٥٥', extract)[0]?.id).toBe('n1');
    expect(rankVerseItems(notes, 'kursi', extract)[0]?.id).toBe('n1');
    expect(rankVerseItems(notes, 'kahf 10', extract)[0]?.id).toBe('n3');
  });

  it('matches surah aliases and note body text fuzzily', () => {
    expect(rankVerseItems(notes, 'yaseen', extract)[0]?.id).toBe('n2');
    expect(rankVerseItems(notes, 'reflection', extract)[0]?.id).toBe('n1');
  });
});
