// @ai-generated
import {create} from 'zustand';
import {persist} from 'zustand/middleware';
import {persistStorage} from '@/utils/storage';

const STORAGE_KEY = 'reminders-store';
const MINUTES_PER_DAY = 24 * 60;

/**
 * The reminder choices. Times are local clock times in minutes after
 * midnight, so 8 PM stays 8 PM after a time-zone change. These sync through
 * `settings/reminders`; whether the phone allows notifications is per device
 * and lives in the OS, never here.
 */
export interface ReminderPreferences {
  /** A daily reading reminder. */
  dailyEnabled: boolean;
  dailyMinutes: number;
  /** Surat Al-Kahf on Fridays. */
  kahfEnabled: boolean;
  kahfMinutes: number;
}

export const REMINDER_DEFAULTS: Readonly<ReminderPreferences> = Object.freeze({
  dailyEnabled: false,
  dailyMinutes: 20 * 60,
  kahfEnabled: false,
  kahfMinutes: 10 * 60,
});

export function isMinuteOfDay(value: unknown): value is number {
  return (
    typeof value === 'number' &&
    Number.isInteger(value) &&
    value >= 0 &&
    value < MINUTES_PER_DAY
  );
}

interface RemindersState extends ReminderPreferences {
  setDailyEnabled: (enabled: boolean) => void;
  setDailyMinutes: (minutes: number) => void;
  setKahfEnabled: (enabled: boolean) => void;
  setKahfMinutes: (minutes: number) => void;
}

export const useRemindersStore = create<RemindersState>()(
  persist(
    set => ({
      ...REMINDER_DEFAULTS,
      setDailyEnabled: dailyEnabled => set({dailyEnabled}),
      setDailyMinutes: minutes => {
        if (isMinuteOfDay(minutes)) set({dailyMinutes: minutes});
      },
      setKahfEnabled: kahfEnabled => set({kahfEnabled}),
      setKahfMinutes: minutes => {
        if (isMinuteOfDay(minutes)) set({kahfMinutes: minutes});
      },
    }),
    {
      name: STORAGE_KEY,
      storage: persistStorage(),
      version: 1,
      partialize: state => ({
        dailyEnabled: state.dailyEnabled,
        dailyMinutes: state.dailyMinutes,
        kahfEnabled: state.kahfEnabled,
        kahfMinutes: state.kahfMinutes,
      }),
    },
  ),
);

export function reminderPreferences(
  state: ReminderPreferences = useRemindersStore.getState(),
): ReminderPreferences {
  return {
    dailyEnabled: state.dailyEnabled,
    dailyMinutes: state.dailyMinutes,
    kahfEnabled: state.kahfEnabled,
    kahfMinutes: state.kahfMinutes,
  };
}

export function anyReminderEnabled(state: ReminderPreferences): boolean {
  return state.dailyEnabled || state.kahfEnabled;
}
