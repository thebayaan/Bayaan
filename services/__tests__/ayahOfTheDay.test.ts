// @ai-generated
import {SURAHS} from '@/data/surahData';
import {localDayNumber} from '@/modules/bayaan-widgets/src/dayMath';
import {
  dailyAyahSource,
  parseVerseKey,
  pickDailyAyah,
} from '@/services/ayahOfTheDay';

describe('ayah of the day', () => {
  it('picks what the widgets pick for a date', () => {
    const list = dailyAyahSource().keys;
    const date = new Date(2026, 11, 18, 9, 30); // a Friday morning
    const expected = list[localDayNumber(date) % list.length];
    expect(pickDailyAyah(date)?.verseKey).toBe(expected);
  });

  it('keeps the same ayah all day and moves on at midnight', () => {
    const morning = pickDailyAyah(new Date(2026, 11, 18, 0, 0, 1));
    const night = pickDailyAyah(new Date(2026, 11, 18, 23, 59, 59));
    const next = pickDailyAyah(new Date(2026, 11, 19, 0, 0, 1));
    expect(night).toEqual(morning);
    expect(next).not.toEqual(morning);
  });

  it('only lists ayat that exist', () => {
    for (const key of dailyAyahSource().keys) {
      const ayah = parseVerseKey(key);
      expect(ayah).not.toBeNull();
      const surah = ayah ? SURAHS[ayah.surahId - 1] : undefined;
      expect(ayah?.ayah).toBeLessThanOrEqual(surah?.verses_count ?? 0);
    }
  });

  it('reads a verse key and refuses anything else', () => {
    expect(parseVerseKey('18:10')).toEqual({
      verseKey: '18:10',
      surahId: 18,
      ayah: 10,
    });
    for (const bad of ['', '18', '0:1', '115:1', '2:0', '2:x', ' 2:1']) {
      expect(parseVerseKey(bad)).toBeNull();
    }
    expect(parseVerseKey(undefined)).toBeNull();
  });

  it('gives a pinned date its ayah, and other days the pick from the list', () => {
    const source = {
      keys: ['1:1', '2:255', '112:1'],
      pinned: [{date: '2026-12-18', key: '18:10'}],
    };
    expect(pickDailyAyah(new Date(2026, 11, 18, 21, 0), source)?.verseKey).toBe(
      '18:10',
    );
    const other = new Date(2026, 11, 19, 9, 0);
    expect(pickDailyAyah(other, source)?.verseKey).toBe(
      source.keys[localDayNumber(other) % source.keys.length],
    );
  });

  it('ignores a pin it cannot read', () => {
    const date = new Date(2026, 11, 18, 9, 0);
    const keys = ['1:1', '2:255', '112:1'];
    expect(
      pickDailyAyah(date, {keys, pinned: [{date: '2026-12-18', key: 'x'}]}),
    ).toEqual(pickDailyAyah(date, {keys}));
  });

  it('gives nothing for an empty list', () => {
    expect(pickDailyAyah(new Date(), {keys: []})).toBeNull();
  });
});
