// @ai-generated
// Today's ayah for Home, the widgets' pick (services/ayahOfTheDay). It
// moves on at midnight and when the app comes back to the front.
import {useEffect, useState} from 'react';
import {AppState} from 'react-native';
import {localDayNumber} from '@/modules/bayaan-widgets/src/dayMath';
import {pickDailyAyah, type DailyAyah} from '@/services/ayahOfTheDay';

/** Today's local day number, moved on at midnight and when the app returns. */
function useLocalDay(): number {
  const [day, setDay] = useState(() => localDayNumber(new Date()));
  useEffect(() => {
    const now = new Date();
    const midnight = new Date(now);
    midnight.setHours(24, 0, 1, 0);
    const timer = setTimeout(
      () => setDay(localDayNumber(new Date())),
      midnight.getTime() - now.getTime(),
    );
    const sub = AppState.addEventListener('change', state => {
      if (state === 'active') setDay(localDayNumber(new Date()));
    });
    return () => {
      clearTimeout(timer);
      sub.remove();
    };
  }, [day]);
  return day;
}

export function useAyahOfTheDay(): DailyAyah | null {
  // The day number only makes this render again when the date changes;
  // the pick itself is a lookup.
  useLocalDay();
  return pickDailyAyah(new Date());
}
