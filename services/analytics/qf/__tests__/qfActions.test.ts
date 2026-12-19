// @ai-generated
const mockTrack = jest.fn();
jest.mock('../index', () => ({qfAnalytics: {track: mockTrack}}));
jest.mock('../qfReaderDependencies', () => ({
  translationActionFields: (id: string) => ({
    bayaan_translation_id: id,
    translations: [20],
  }),
}));

import {
  qfAction,
  qfAyahKey,
  qfPlayAll,
  qfTafsirAction,
  qfTranslationAction,
} from '../qfAction';
import {createQfSearch, quranSearchFound} from '../qfSearch';

beforeEach(() => mockTrack.mockReset());

const sent = () => mockTrack.mock.calls.map(([name, props]) => ({name, props}));

describe('qfAction', () => {
  it('sends through the facade', () => {
    qfAction('verse_copied', {ayah_key: '2:255'});
    expect(sent()).toEqual([
      {name: 'verse_copied', props: {ayah_key: '2:255'}},
    ]);
  });

  it('never lets an analytics failure reach the action', () => {
    mockTrack.mockImplementation(() => {
      throw new Error('boom');
    });
    expect(() => qfAction('verse_copied', {ayah_key: '1:1'})).not.toThrow();
  });

  it('trims a part-verse anchor to its Hafs verse', () => {
    expect(qfAyahKey('1:7:1')).toBe('1:7');
    expect(qfAyahKey('2:255')).toBe('2:255');
  });

  it('sends tafsir actions only for numeric Quran Foundation IDs', () => {
    qfTafsirAction('tafsir_selected', '169');
    qfTafsirAction('tafsir_selected', 'ibn-kathir-ur');
    expect(sent()).toEqual([
      {name: 'tafsir_selected', props: {tafsir_resource_id: 169}},
    ]);
  });

  it('sends translation actions with both IDs', () => {
    qfTranslationAction('translation_downloaded', 'saheeh');
    expect(sent()).toEqual([
      {
        name: 'translation_downloaded',
        props: {bayaan_translation_id: 'saheeh', translations: [20]},
      },
    ]);
  });

  it('sends play all only for a list with tracks', () => {
    qfPlayAll('playlist', 0, false);
    qfPlayAll('loved', 12, true);
    expect(sent()).toEqual([
      {
        name: 'play_all',
        props: {source: 'loved', track_count: 12, shuffle: true},
      },
    ]);
  });
});

describe('search events', () => {
  it('sends one search per finished search, when a result opens', () => {
    const search = createQfSearch('search_tab');
    search.update('b', ['surahs'], 40);
    search.update('baqa', ['surahs', 'reciters'], 3);
    search.update('baqara', ['surahs', 'reciters'], 1);
    search.opened('surah', '2');
    expect(sent()).toEqual([
      {
        name: 'search_query',
        props: {
          query: 'baqara',
          searched: ['reciters', 'surahs'],
          results_count: 1,
          search_location: 'search_tab',
        },
      },
      {
        name: 'search_result_opened',
        props: {
          result_type: 'surah',
          item_id: '2',
          search_location: 'search_tab',
        },
      },
    ]);
  });

  it('sends the search once when the person leaves, and not again', () => {
    const search = createQfSearch('mushaf');
    search.update('  ' + 'x'.repeat(150) + '  ', ['verses'], 0);
    search.left();
    search.left();
    expect(sent()).toHaveLength(1);
    expect(sent()[0].props.query).toHaveLength(100);
  });

  it('does not resend a search for a second result of the same text', () => {
    const search = createQfSearch('mushaf');
    search.update('2:255', ['verses'], 1);
    search.opened('verse', '2:255');
    search.update('2:255', ['verses'], 1);
    search.opened('verse', '2:255');
    expect(sent().map(e => e.name)).toEqual([
      'search_query',
      'search_result_opened',
      'search_result_opened',
    ]);
  });

  it('sends the earlier search when the box is cleared', () => {
    const search = createQfSearch('search_tab');
    search.update('rahman', ['surahs'], 1);
    search.update('', ['surahs'], 0);
    search.left();
    expect(sent().map(e => e.props.query)).toEqual(['rahman']);
  });

  it('counts the ayahs a Quran search found', () => {
    expect(quranSearchFound({status: 'idle'})).toEqual({
      searched: null,
      count: 0,
    });
    expect(
      quranSearchFound({
        status: 'done',
        outcome: {kind: 'text', result: {hits: [1, 2, 3]}},
      }),
    ).toEqual({searched: 'verses', count: 3});
    expect(
      quranSearchFound({
        status: 'done',
        outcome: {kind: 'root', result: {hits: () => [1, 2]}},
      }),
    ).toEqual({searched: 'roots', count: 2});
  });
});
