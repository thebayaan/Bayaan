// @ai-generated
import {availableKinds, makeQuestion, memorizedAyat} from '../quiz';
import {seededRandom} from '../random';
import {DEFAULT_HIFZ_PROFILE, type HifzProfile} from '../types';
import {fakeIndex} from '../__fixtures__/fakeIndex';

const index = fakeIndex([7, 12, 9]);
const profile = (p: Partial<HifzProfile>): HifzProfile => ({
  ...DEFAULT_HIFZ_PROFILE,
  ...p,
});

describe('quiz questions', () => {
  it('next never crosses into another surah', () => {
    const p = profile({memorizedSurahs: [1, 2]});
    for (let seed = 0; seed < 200; seed++) {
      const q = makeQuestion('next', p, index, seededRandom(seed))!;
      const [s, a] = q.prompt.verseKey.split(':').map(Number);
      expect(q.target.expected).toEqual({
        surah: s,
        ayah: a + 1,
        ayahEnd: a + 1,
      });
      expect(a + 1).toBeLessThanOrEqual(index.ayahCount(s));
    }
  });

  it('continue shows three words and asks for three ayat', () => {
    const q = makeQuestion(
      'continue',
      profile({memorizedSurahs: [2]}),
      index,
      seededRandom(3),
    )!;
    expect(q.prompt.words).toBe(3);
    const [s, a] = q.prompt.verseKey.split(':').map(Number);
    expect(q.target.expected).toEqual({surah: s, ayah: a, ayahEnd: a + 2});
    expect(q.answer).toHaveLength(3);
  });

  it('whichSurah listens for the opening of the surah', () => {
    const q = makeQuestion(
      'whichSurah',
      profile({memorizedSurahs: [3]}),
      index,
      seededRandom(1),
    )!;
    expect(q.target).toEqual({
      expected: null,
      mode: 'tracking',
      accept: ['3:1', '3:2'],
    });
    expect(Number(q.prompt.verseKey.split(':')[1])).toBeGreaterThanOrEqual(3);
  });

  it("bridge targets the next page's first ayah", () => {
    // Surah 2 sits on pages 3-5: 2:1-5, 2:6-10, 2:11-12.
    const q = makeQuestion(
      'bridge',
      profile({memorizedSurahs: [2]}),
      index,
      () => 0,
    )!;
    expect(q.prompt.verseKey).toBe('2:5');
    expect(q.answer).toEqual(['2:6']);
    expect(q.target.expected).toEqual({surah: 2, ayah: 6, ayahEnd: 6});
  });

  it('questions come only from memorised surahs', () => {
    const p = profile({memorizedSurahs: [3]});
    for (let seed = 0; seed < 100; seed++) {
      for (const kind of availableKinds(p, index)) {
        const q = makeQuestion(kind, p, index, seededRandom(seed))!;
        expect(q.prompt.verseKey.startsWith('3:')).toBe(true);
        q.answer.forEach(k => expect(k.startsWith('3:')).toBe(true));
      }
    }
  });

  it('counts the sabaq ayat already learnt as memorised', () => {
    const ayat = memorizedAyat(profile({sabaq: {surah: 2, ayah: 4}}), index);
    expect(ayat).toEqual([
      {surah: 2, ayah: 1},
      {surah: 2, ayah: 2},
      {surah: 2, ayah: 3},
    ]);
  });

  it('the same seed gives the same question', () => {
    const p = profile({memorizedSurahs: [1, 2, 3]});
    const a = makeQuestion('next', p, index, seededRandom(42));
    const b = makeQuestion('next', p, index, seededRandom(42));
    expect(a).toEqual(b);
  });

  it('nothing memorised gives no questions', () => {
    expect(availableKinds(DEFAULT_HIFZ_PROFILE, index)).toEqual([]);
  });
});
