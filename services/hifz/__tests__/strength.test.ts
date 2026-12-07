// @ai-generated
import {DAY_MS} from '../days';
import {pageStrength} from '../strength';

// Noon local time on consecutive days keeps day maths away from midnight.
const day = (n: number) => new Date(2026, 0, 1 + n, 12).getTime();

describe('pageStrength', () => {
  it('a page never recited is unseen', () => {
    expect(pageStrength([], day(0))).toEqual({
      level: 'unseen',
      dueAt: 0,
      lastAt: null,
      intervalDays: 0,
    });
  });

  it('a clean take on a new day doubles the interval', () => {
    const takes = [0, 1, 3, 7].map(n => ({at: day(n), clean: true}));
    const state = pageStrength(takes, day(7));
    expect(state.intervalDays).toBe(8);
    expect(state.level).toBe('strong');
    expect(state.lastAt).toBe(day(7));
  });

  it('two clean takes on the same day count once', () => {
    const takes = [
      {at: day(0), clean: true},
      {at: day(0) + 60_000, clean: true},
    ];
    expect(pageStrength(takes, day(0)).intervalDays).toBe(1);
  });

  it('flags reset the interval', () => {
    const takes = [0, 1, 3].map(n => ({at: day(n), clean: true}));
    takes.push({at: day(7), clean: false});
    const state = pageStrength(takes, day(7));
    expect(state.intervalDays).toBe(1);
    expect(state.level).toBe('weak');
  });

  it('the interval stops at 30 days', () => {
    const takes = [0, 1, 3, 7, 15, 31, 61, 91].map(n => ({
      at: day(n),
      clean: true,
    }));
    expect(pageStrength(takes, day(91)).intervalDays).toBe(30);
  });

  it('a page left far past its due date turns weak', () => {
    const takes = [0, 1, 3].map(n => ({at: day(n), clean: true}));
    const state = pageStrength(takes, day(3));
    expect(state.level).toBe('strong');
    expect(pageStrength(takes, state.dueAt + 5 * DAY_MS).level).toBe('weak');
  });
});
