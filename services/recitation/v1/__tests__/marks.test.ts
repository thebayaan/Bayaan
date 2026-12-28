import {
  checkingV1,
  emptyV1Book,
  noteV1Mark,
  noteV1Place,
  shownV1,
  type V1Book,
} from '../marks';
import type {V1Mark} from '../types';

const mark = (over: Partial<V1Mark>): V1Mark => ({
  id: 'm1',
  state: 'suspected',
  errorClass: 'wrong_word',
  surah: 1,
  ayah: 1,
  word: 2,
  totalWords: 4,
  audioTime: 3,
  confidence: 0.8,
  ...over,
});

const counts = () => 4;

/** Suspected then confirmed directly (matching tilawa.dev). */
function confirm(book: V1Book, m: Partial<V1Mark>): V1Book {
  book = noteV1Mark(book, mark({...m, state: 'suspected'})).book;
  return noteV1Mark(book, mark({...m, state: 'confirmed'})).book;
}

describe('v1 marks (Tilawa v5 direct confirmation)', () => {
  it('a suspicion shows nothing', () => {
    const {book, toCheck, shownNow} = noteV1Mark(emptyV1Book(), mark({}));
    expect(toCheck).toBeNull();
    expect(shownNow).toBe(false);
    expect(shownV1(book, counts).marks).toEqual([]);
  });

  it('a confirmed mark shows immediately without waiting for secondLook', () => {
    const {book, toCheck, shownNow} = noteV1Mark(
      emptyV1Book(),
      mark({state: 'confirmed'}),
    );
    expect(toCheck).toBeNull();
    expect(shownNow).toBe(true);
    expect(checkingV1(book)).toEqual([]);
    expect(shownV1(book, counts).marks).toEqual([
      {
        surah: 1,
        ayah: 1,
        word: 2,
        totalWords: 4,
        kind: 'wrong',
        status: 'mistake',
        since: 3000,
        errorClass: 'wrong_word',
      },
    ]);
  });

  it('maps omitted_word, tashkeel, and tajweed classes with metadata intact', () => {
    let book = confirm(emptyV1Book(), {
      id: 'm1',
      errorClass: 'omitted_word',
      word: 0,
    });
    book = confirm(book, {
      id: 'm2',
      errorClass: 'short_vowel',
      word: 1,
      expected: 'kataba',
      observed: 'katba',
    });
    book = confirm(book, {
      id: 'm3',
      errorClass: 'madd_natural',
      word: 2,
      // @ai-start
      madd: {
        held: 1,
        expected: {min: 4, max: 5},
        direction: 'short',
        rule: 'muttasil',
        // @ai-end
      },
    });
    expect(shownV1(book, counts).marks).toEqual([
      expect.objectContaining({
        word: 0,
        kind: 'missed',
        errorClass: 'omitted_word',
      }),
      expect.objectContaining({
        word: 1,
        kind: 'tashkeel',
        errorClass: 'short_vowel',
        expected: 'kataba',
        observed: 'katba',
      }),
      expect.objectContaining({
        word: 2,
        kind: 'tajweed',
        errorClass: 'madd_natural',
        // @ai-start
        madd: {
          held: 1,
          expected: {min: 4, max: 5},
          direction: 'short',
          rule: 'muttasil',
          // @ai-end
        },
      }),
    ]);
  });

  it('prioritizes memorization > tashkeel > tajweed on the same word', () => {
    let book = confirm(emptyV1Book(), {
      id: 't1',
      errorClass: 'ghunna',
      word: 1,
    });
    expect(shownV1(book, counts).marks[0].kind).toBe('tajweed');

    book = confirm(book, {
      id: 'h1',
      errorClass: 'short_vowel',
      word: 1,
    });
    expect(shownV1(book, counts).marks[0].kind).toBe('tashkeel');

    book = confirm(book, {
      id: 'w1',
      errorClass: 'wrong_word',
      word: 1,
    });
    expect(shownV1(book, counts).marks[0].kind).toBe('wrong');

    // A later tajweed mark does not downgrade memorization
    book = confirm(book, {
      id: 't2',
      errorClass: 'qalqalah',
      word: 1,
    });
    expect(shownV1(book, counts).marks[0].kind).toBe('wrong');
  });

  it('a self-correction turns a shown mark corrected and drops a suspected mark', () => {
    const shown = confirm(emptyV1Book(), {});
    const corrected = noteV1Mark(shown, mark({state: 'resolved'})).book;
    expect(shownV1(corrected, counts).marks[0].status).toBe('corrected');

    // @ai-start
    const suspected = noteV1Mark(
      emptyV1Book(),
      mark({state: 'suspected'}),
    ).book;
    // @ai-end
    const dropped = noteV1Mark(suspected, mark({state: 'resolved'})).book;
    expect(dropped.get('m1')?.status).toBe('dropped');
    expect(shownV1(dropped, counts).marks).toEqual([]);
  });

  it('an uncertain suspected mark is dropped', () => {
    // @ai-start
    const suspected = noteV1Mark(
      emptyV1Book(),
      mark({state: 'suspected'}),
    ).book;
    // @ai-end
    const book = noteV1Mark(suspected, mark({state: 'uncertain'})).book;
    expect(book.get('m1')?.status).toBe('dropped');
  });

  it('a confirmed state seen twice signals shownNow only once', () => {
    const first = noteV1Mark(emptyV1Book(), mark({state: 'confirmed'}));
    expect(first.shownNow).toBe(true);
    const second = noteV1Mark(first.book, mark({state: 'confirmed'}));
    expect(second.shownNow).toBe(false);
  });

  describe('the restart rule', () => {
    it('corrects wrong, tashkeel, and tajweed marks once the reader goes back before them and reads past them', () => {
      // @ai-start
      let book = confirm(emptyV1Book(), {
        id: 'm1',
        errorClass: 'wrong_word',
        word: 2,
        // @ai-end
      });
      book = confirm(book, {id: 'm2', errorClass: 'short_vowel', word: 1});
      book = confirm(book, {id: 'm3', errorClass: 'ghunna', word: 1});
      book = noteV1Place(book, {surah: 1, ayah: 1, word: 3});
      expect(book.get('m1')?.status).toBe('shown');
      book = noteV1Place(book, {surah: 1, ayah: 1, word: 0});
      book = noteV1Place(book, {surah: 1, ayah: 1, word: 3});
      expect(book.get('m1')?.status).toBe('corrected');
      expect(book.get('m2')?.status).toBe('corrected');
      expect(book.get('m3')?.status).toBe('corrected');
    });

    it('keeps a mark when a newer mark stands on the same word', () => {
      let book = confirm(emptyV1Book(), {});
      book = noteV1Place(book, {surah: 1, ayah: 1, word: 0});
      book = confirm(book, {id: 'm2', audioTime: 9});
      book = noteV1Place(book, {surah: 1, ayah: 1, word: 3});
      expect(book.get('m1')?.status).toBe('shown');
      expect(shownV1(book, counts).marks).toHaveLength(1);
    });

    it('leaves added words alone', () => {
      let book = confirm(emptyV1Book(), {errorClass: 'added_word'});
      book = noteV1Place(book, {surah: 1, ayah: 1, word: 0});
      book = noteV1Place(book, {surah: 1, ayah: 1, word: 3});
      expect(book.get('m1')?.status).toBe('shown');
    });
  });
});

// @ai-start
describe('a skipped passage', () => {
  const skipped = (resumedAt: {surah: number; ayah: number; word: number}) =>
    shownV1(
      confirm(emptyV1Book(), {
        errorClass: 'skipped_passage',
        surah: 2,
        ayah: 3,
        word: 0,
        resumedAt,
      }),
      counts,
    );

  it('reports whole ayat as skipped, with no word marks', () => {
    expect(skipped({surah: 2, ayah: 5, word: 0})).toEqual({
      marks: [],
      skippedAyat: ['2:3', '2:4'],
    });
  });

  it('drops the skip once the reader goes back and recites it', () => {
    const at = {
      errorClass: 'skipped_passage' as const,
      surah: 2,
      ayah: 3,
      word: 0,
      resumedAt: {surah: 2, ayah: 4, word: 0},
    };
    const book = confirm(emptyV1Book(), at);
    const {book: after} = noteV1Mark(book, mark({...at, state: 'resolved'}));
    expect(shownV1(after, counts)).toEqual({marks: [], skippedAyat: []});
  });

  it('marks the words of an ayah only partly left out', () => {
    const shown = skipped({surah: 2, ayah: 4, word: 2});
    expect(shown.skippedAyat).toEqual(['2:3']);
    expect(shown.marks.map(m => `${m.ayah}:${m.word}`)).toEqual(['4:0', '4:1']);
    // @ai-end
  });
});
