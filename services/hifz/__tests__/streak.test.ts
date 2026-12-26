// @ai-generated
import {ayatToday, streakDays} from '../streak';

const day = (n: number, hour = 12) => new Date(2026, 0, 1 + n, hour).getTime();
const on = (...days: number[]) => days.map(n => ({at: day(n), ayat: 3}));

describe('streak', () => {
  it('consecutive days count', () => {
    expect(streakDays(on(1, 2, 3, 4), day(4))).toBe(4);
  });

  it('today without a take yet keeps the run', () => {
    expect(streakDays(on(1, 2, 3), day(4))).toBe(3);
  });

  it('one missed day in a week is forgiven', () => {
    expect(streakDays(on(1, 2, 4, 5), day(5))).toBe(4);
  });

  it('two missed days end the streak', () => {
    expect(streakDays(on(1, 2, 4, 6, 7), day(7))).toBe(3);
  });

  it('missed days a week apart are both forgiven', () => {
    expect(streakDays(on(1, 3, 4, 5, 6, 7, 8, 9, 11), day(11))).toBe(9);
  });

  it('no takes is no streak', () => {
    expect(streakDays([], day(3))).toBe(0);
    expect(streakDays([{at: day(3), ayat: 0}], day(3))).toBe(0);
  });

  it("today's ayat sum only today's takes", () => {
    const takes = [
      {at: day(3, 0) + 1000, ayat: 4},
      {at: day(3, 23), ayat: 6},
      {at: day(2, 23), ayat: 50},
    ];
    expect(ayatToday(takes, day(3))).toBe(10);
  });
});
