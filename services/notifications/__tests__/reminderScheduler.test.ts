// @ai-generated
const mockScheduled: {
  identifier: string;
  content: {data?: Record<string, unknown>};
}[] = [];
const mockPermission = {
  granted: true,
  status: 'granted',
  canAskAgain: true,
};
const mockScheduleNotificationAsync = jest.fn(
  async (request: {
    identifier: string;
    content: {data?: Record<string, unknown>};
  }) => {
    mockScheduled.push({
      identifier: request.identifier,
      content: request.content,
    });
    return request.identifier;
  },
);
const mockCancel = jest.fn(async (identifier: string) => {
  const index = mockScheduled.findIndex(item => item.identifier === identifier);
  if (index >= 0) mockScheduled.splice(index, 1);
});
const mockRequestPermissions = jest.fn();

jest.mock('expo-notifications', () => ({
  getPermissionsAsync: jest.fn(async () => mockPermission),
  requestPermissionsAsync: (...args: unknown[]) =>
    mockRequestPermissions(...args),
  getAllScheduledNotificationsAsync: jest.fn(async () => [...mockScheduled]),
  scheduleNotificationAsync: (request: never) =>
    mockScheduleNotificationAsync(request),
  cancelScheduledNotificationAsync: (identifier: string) =>
    mockCancel(identifier),
  setNotificationChannelAsync: jest.fn(async () => null),
  AndroidImportance: {DEFAULT: 3},
  IosAuthorizationStatus: {PROVISIONAL: 3, EPHEMERAL: 4},
  SchedulableTriggerInputTypes: {DATE: 'date'},
}));
jest.mock('@/services/analytics/LocalAggregationStore', () => ({
  localAggregationStore: {getToday: () => '', getDailyAggregate: () => null},
}));

import {syncReminders} from '../reminderScheduler';
import {
  REMINDER_DEFAULTS,
  type ReminderPreferences,
} from '@/store/remindersStore';

const NOW = new Date(2026, 11, 16, 9, 0);

function deps(preferences: ReminderPreferences, readToday = false) {
  return {
    now: () => NOW,
    readToday: () => readToday,
    preferences: () => preferences,
  };
}

describe('syncReminders', () => {
  beforeEach(() => {
    mockScheduled.length = 0;
    mockScheduleNotificationAsync.mockClear();
    mockCancel.mockClear();
    Object.assign(mockPermission, {
      granted: true,
      status: 'granted',
      canAskAgain: true,
    });
  });

  it('schedules the plan once and leaves matching reminders alone', async () => {
    const daily = {...REMINDER_DEFAULTS, dailyEnabled: true};
    await syncReminders(deps(daily));
    expect(mockScheduleNotificationAsync).toHaveBeenCalledTimes(30);
    mockScheduleNotificationAsync.mockClear();

    await syncReminders(deps(daily));
    expect(mockScheduleNotificationAsync).not.toHaveBeenCalled();
    expect(mockCancel).not.toHaveBeenCalled();
  });

  it("drops today's reminder after reading, and reschedules a changed time", async () => {
    const daily = {...REMINDER_DEFAULTS, dailyEnabled: true};
    await syncReminders(deps(daily));
    await syncReminders(deps(daily, true));
    expect(mockCancel).toHaveBeenCalledTimes(1);
    expect(mockScheduled).toHaveLength(29);

    mockCancel.mockClear();
    await syncReminders(deps({...daily, dailyMinutes: 21 * 60}, true));
    expect(mockCancel).toHaveBeenCalledTimes(29);
    expect(mockScheduled).toHaveLength(29);
  });

  it('clears its reminders, and never asks, without permission', async () => {
    await syncReminders(deps({...REMINDER_DEFAULTS, kahfEnabled: true}));
    expect(mockScheduled).toHaveLength(5);
    mockScheduled.push({identifier: 'someone-else', content: {}});

    Object.assign(mockPermission, {
      granted: false,
      status: 'denied',
      canAskAgain: false,
    });
    await syncReminders(deps({...REMINDER_DEFAULTS, kahfEnabled: true}));
    expect(mockScheduled.map(item => item.identifier)).toEqual([
      'someone-else',
    ]);
    expect(mockRequestPermissions).not.toHaveBeenCalled();
  });
});
