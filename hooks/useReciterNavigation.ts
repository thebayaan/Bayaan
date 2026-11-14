import {useCallback} from 'react';
import {usePathname, useSegments} from 'expo-router';
import {
  reciterProfilePathname,
  reciterTabStack,
} from '@/hooks/useTabReciterPath'; // @ai
import {usePlayerStore} from '@/services/player/store/playerStore';
// @ai-start
import {
  currentTabGroup,
  currentTabLeafRoute,
  leaveRootScreens,
  openFromTabs,
} from '@/services/navigation/openFromTabs';
// @ai-end

export const useReciterNavigation = () => {
  const pathname = usePathname();
  const segments = useSegments(); // @ai
  const setSheetMode = usePlayerStore(state => state.setSheetMode);

  const navigateToReciterProfile = useCallback(
    (reciterId: string) => {
      // Hide the player sheet first
      setSheetMode('hidden');

      // Skip navigation if already on this reciter's profile
      const alreadyOnReciter = pathname.endsWith(`/reciter/${reciterId}`);
      if (alreadyOnReciter) return;

      // Navigate after a short delay to allow the sheet to close
      setTimeout(() => {
        // @ai-start
        // Open it in the tab the user is on: the one under the Mushaf when
        // the player or a sheet is over it, falling back to `segments` if the
        // container is not ready yet. If that tab is already showing this
        // reciter under a root screen, just pop the root screen instead of
        // pushing a duplicate profile on top of itself. Otherwise openFromTabs
        // closes any root screen first; pushed from it, the profile would land
        // in a second copy of the tabs with no way back.
        const tab = currentTabGroup();
        const tabSegments = tab ? ['(tabs)', tab] : segments;
        const targetTab = reciterTabStack(tabSegments);
        const leaf = currentTabLeafRoute();
        if (
          leaf &&
          leaf.tab === targetTab &&
          leaf.route.name === 'reciter/[id]' &&
          leaf.route.params?.id != null &&
          String(leaf.route.params.id) === reciterId
        ) {
          leaveRootScreens();
          return;
        }
        openFromTabs({
          pathname: reciterProfilePathname(tabSegments),
          params: {id: reciterId},
        });
        // @ai-end
      }, 300); // Delay for bottom sheet animation
    },
    [pathname, segments, setSheetMode],
  );

  return {navigateToReciterProfile};
};
