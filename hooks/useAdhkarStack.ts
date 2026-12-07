// @ai-generated
import {useSegments} from 'expo-router';

/** Tab stacks that declare the adhkar screens. */
export type AdhkarTabStack = '(a.home)' | '(b.search)';

/**
 * The adhkar route root in the tab the user is on, so a dua opened from
 * Search stays in Search (back returns to the results) instead of jumping
 * to Home. Other tabs fall back to Home.
 */
export function adhkarRoot(
  segments: readonly string[],
): `/(tabs)/${AdhkarTabStack}/adhkar` {
  const tab = segments[0] === '(tabs)' ? segments[1] : undefined;
  return tab === '(b.search)'
    ? '/(tabs)/(b.search)/adhkar'
    : '/(tabs)/(a.home)/adhkar';
}

export function useAdhkarRoot(): `/(tabs)/${AdhkarTabStack}/adhkar` {
  return adhkarRoot(useSegments());
}
