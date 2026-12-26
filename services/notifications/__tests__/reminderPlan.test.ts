// @ai-generated
import {
  DAILY_DAYS_AHEAD,
  FRIDAYS_AHEAD,
  formatMinutes,
  planReminders,
  REMINDER_ID_PREFIX,
} from '../reminderPlan';
import {REMINDER_DEFAULTS} from '@/store/remindersStore';

// Wednesday 2026-12-16, 09:00 local time.
const WEDNESDAY_MORNING = new Date(2026, 11, 16, 9, 0);

function stamp(date: Date): string {
  return `${date.getFullYear()}-${date.getMonth() + 1}-${date.getDate()} ${formatMinutes(
    date.getHours() * 60 + date.getMinutes(),
  )}`;
}

describe('planReminders', () => {
  it('plans nothing while every reminder is off', () => {
    expect(planReminders(REMINDER_DEFAULTS, WEDNESDAY_MORNING, false)).toEqual(
      [],
    );
  });

  it('plans a month of daily reminders at the chosen local time', () => {
    const plan = planReminders(
      {...REMINDER_DEFAULTS, dailyEnabled: true, dailyMinutes: 20 * 60},
      WEDNESDAY_MORNING,
      false,
    );
    expect(plan).toHaveLength(DAILY_DAYS_AHEAD);
    expect(plan.every(item => item.kind === 'daily')).toBe(true);
    expect(stamp(plan[0].date)).toBe('2026-12-16 20:00');
    expect(stamp(plan[1].date)).toBe('2026-12-17 20:00');
    // Across the new year, still 8 PM local.
    expect(stamp(plan[29].date)).toBe('2027-1-14 20:00');
    expect(new Set(plan.map(item => item.identifier)).size).toBe(plan.length);
    expect(
      plan.every(item => item.identifier.startsWith(REMINDER_ID_PREFIX)),
    ).toBe(true);
  });

  it("skips today once you've read, and a time that has passed", () => {
    const daily = {
      ...REMINDER_DEFAULTS,
      dailyEnabled: true,
      dailyMinutes: 20 * 60,
    };
    const afterReading = planReminders(daily, WEDNESDAY_MORNING, true);
    expect(stamp(afterReading[0].date)).toBe('2026-12-17 20:00');
    expect(afterReading).toHaveLength(DAILY_DAYS_AHEAD - 1);

    const lateEvening = planReminders(
      daily,
      new Date(2026, 11, 16, 21, 0),
      false,
    );
    expect(stamp(lateEvening[0].date)).toBe('2026-12-17 20:00');
  });

  it('plans the next Fridays for Al-Kahf, read or not', () => {
    const kahf = {
      ...REMINDER_DEFAULTS,
      kahfEnabled: true,
      kahfMinutes: 10 * 60,
    };
    const plan = planReminders(kahf, WEDNESDAY_MORNING, true);
    expect(plan).toHaveLength(FRIDAYS_AHEAD);
    expect(plan.map(item => stamp(item.date))).toEqual([
      '2026-12-18 10:00',
      '2026-12-25 10:00',
      '2027-1-1 10:00',
      '2027-1-8 10:00',
      '2027-1-15 10:00',
    ]);
    expect(plan.every(item => item.date.getDay() === 5)).toBe(true);
  });

  it("moves to next Friday once this Friday's time has passed", () => {
    const kahf = {
      ...REMINDER_DEFAULTS,
      kahfEnabled: true,
      kahfMinutes: 10 * 60,
    };
    const fridayNoon = new Date(2026, 11, 18, 12, 0);
    const plan = planReminders(kahf, fridayNoon, false);
    expect(plan).toHaveLength(FRIDAYS_AHEAD);
    expect(stamp(plan[0].date)).toBe('2026-12-25 10:00');
    expect(
      stamp(planReminders(kahf, new Date(2026, 11, 18, 8, 0), false)[0].date),
    ).toBe('2026-12-18 10:00');
  });

  it('stays under the 64 notifications iOS keeps per app', () => {
    const plan = planReminders(
      {
        dailyEnabled: true,
        dailyMinutes: 0,
        kahfEnabled: true,
        kahfMinutes: 1439,
      },
      new Date(2026, 11, 16, 0, 0, 30),
      false,
    );
    expect(plan.length).toBeLessThanOrEqual(64);
  });
});
