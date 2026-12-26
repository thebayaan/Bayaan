// @ai-generated
/**
 * What covers the screen now, for the reading timers: the action sheets
 * open (react-native-actions-sheet) and the full player.
 *
 * react-native-actions-sheet is required on first use, not imported at the
 * top: it loads react-native-reanimated and the worklets native runtime,
 * which the analytics layer must not pull in at module load (Jest suites
 * that import the analytics dependencies have no worklets runtime). The
 * player store is required on first use as well: it loads expo-audio.
 * `require` is module-cached.
 */

/** IDs of the open action sheets, the top one last; empty if unknown. */
export function sheetStackIds(): string[] {
  try {
    const {getSheetStack} =
      require('react-native-actions-sheet') as typeof import('react-native-actions-sheet');
    return getSheetStack().map(entry => entry.id);
  } catch {
    return [];
  }
}

export function fullPlayerOpen(): boolean {
  try {
    const {usePlayerStore} =
      require('@/services/player/store/playerStore') as typeof import('@/services/player/store/playerStore');
    return usePlayerStore.getState().sheetMode === 'full';
  } catch {
    return false;
  }
}

/** The sheet is the top one: its content is in front. */
export function sheetInFront(sheetId: string): boolean {
  const ids = sheetStackIds();
  return ids.length > 0 && ids[ids.length - 1] === sheetId;
}

/** Nothing covers a navigation screen: no sheet, no full player. */
export function screenUncovered(): boolean {
  return sheetStackIds().length === 0 && !fullPlayerOpen();
}

/** The full player's own content is in front: no sheet over it. */
export function playerInFront(): boolean {
  return fullPlayerOpen() && sheetStackIds().length === 0;
}
