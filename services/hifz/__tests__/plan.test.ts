// @ai-generated
import {todayPlan} from '../plan';
import {DEFAULT_HIFZ_PROFILE, type HifzProfile, type PageState} from '../types';
import {fakeIndex} from '../__fixtures__/fakeIndex';

// Surah 1: 20 ayat (pages 1-4), surah 2: 40 ayat (pages 5-12), surah 3: 10
// ayat (pages 13-14).
const index = fakeIndex([20, 40, 10]);
const now = new Date(2026, 0, 10, 12).getTime();
const DAY = 24 * 60 * 60 * 1000;

const profile = (p: Partial<HifzProfile>): HifzProfile => ({
  ...DEFAULT_HIFZ_PROFILE,
  ...p,
});

const state = (dueAt: number): PageState => ({
  level: 'fair',
  dueAt,
  lastAt: dueAt - DAY,
  intervalDays: 1,
});

describe('todayPlan', () => {
  it('an empty log plans the first sabaq and no manzil', () => {
    const plan = todayPlan(
      profile({sabaq: {surah: 1, ayah: 1}}),
      new Map(),
      index,
      now,
    );
    expect(plan.sabaq).toEqual({surah: 1, ayah: 1, ayahEnd: 5, page: 1});
    expect(plan.sabqi).toEqual([]);
    expect(plan.manzil).toEqual([]);
  });

  it('a fresh profile plans nothing', () => {
    expect(todayPlan(DEFAULT_HIFZ_PROFILE, new Map(), index, now)).toEqual({
      sabaq: null,
      sabqi: [],
      manzil: [],
    });
  });

  it('the sabaq stops at the end of its surah', () => {
    const plan = todayPlan(
      profile({sabaq: {surah: 3, ayah: 8}}),
      new Map(),
      index,
      now,
    );
    expect(plan.sabaq).toEqual({surah: 3, ayah: 8, ayahEnd: 10, page: 14});
  });

  it('sabqi takes the recent pages before the sabaq point', () => {
    const plan = todayPlan(
      profile({memorizedSurahs: [1], sabaq: {surah: 2, ayah: 31}}),
      new Map(),
      index,
      now,
    );
    // Pages 5-10 hold 2:1-30; the sabaq sits on page 11.
    expect(plan.sabaq?.page).toBe(11);
    expect(plan.sabqi).toEqual([6, 7, 8, 9, 10]);
  });

  it('manzil picks the most overdue memorised pages', () => {
    const states = new Map<number, PageState>([
      [1, state(now - 1 * DAY)],
      [2, state(now - 9 * DAY)],
      [3, state(now + 5 * DAY)],
      [4, state(now - 4 * DAY)],
    ]);
    const plan = todayPlan(
      profile({memorizedSurahs: [1], manzilPagesPerDay: 2}),
      states,
      index,
      now,
    );
    expect(plan.manzil).toEqual([2, 4]);
  });

  it('memorised pages never recited are due', () => {
    const plan = todayPlan(
      profile({memorizedSurahs: [3], manzilPagesPerDay: 5}),
      new Map(),
      index,
      now,
    );
    expect(plan.manzil).toEqual([13, 14]);
  });
});
