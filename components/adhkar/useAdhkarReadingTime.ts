// @ai-generated
import {useQfContentTime, useScreenFront} from '@/hooks/useQfContentTime';
import {useAdhkarSettingsStore} from '@/store/adhkarSettingsStore';
import type {Dhikr} from '@/types/adhkar';

/**
 * Reading time on an adhkar reader screen (`adhkar_reading_time`): the
 * dhikr on screen, while the screen is focused and nothing covers it.
 * `category`: the list's Bayaan ID, or `saved`. The adhkar translation is
 * English, shown with the Arabic unless the person turned it off.
 */
export function useAdhkarReadingTime(
  dhikr: Dhikr | null,
  category: string | undefined,
): void {
  const showTranslation = useAdhkarSettingsStore(s => s.showTranslation);
  useQfContentTime(
    dhikr && category
      ? {
          name: 'adhkar_reading_time',
          props: {
            dhikr_id: dhikr.id,
            category,
            language:
              showTranslation && dhikr.translation ? 'english' : 'arabic',
          },
        }
      : null,
    useScreenFront(),
  );
}
