// @ai-generated
// Qariah (TECH_DEBT #260, issue #896): keep Android screen readers out of the
// app behind the open full player.
//
// The full player (PlayerSurface) is a sibling of the root Stack, drawn over
// it. It sets `accessibilityViewIsModal`, but that prop is iOS only. On
// Android the screens and the mini player behind the open player stayed in
// the accessibility tree: on the Pixel 3, TalkBack put its first focus on a
// row of the reciter profile behind the player, and its next moves went to
// the screen behind, not to the player's controls (2026-11-14,
// vc4570). So while the player is open, the Stack's wrapper hides its
// descendants from accessibility on Android. iOS keeps the modal prop.
import React from 'react';
import {Platform, StyleSheet, View} from 'react-native';
import {Stack} from 'expo-router';
import {usePlayerStore} from '@/services/player/store/playerStore';

/**
 * The accessibility mode of the app behind the player: hidden while the full
 * player is open on Android, else unchanged.
 */
export function behindPlayerImportance(
  sheetMode: string,
  os: typeof Platform.OS,
): 'auto' | 'no-hide-descendants' {
  return os === 'android' && sheetMode === 'full'
    ? 'no-hide-descendants'
    : 'auto';
}

type StackProps = React.ComponentProps<typeof Stack>;

/** The root Stack, hidden from Android accessibility while the player is open. */
export function PlayerModalStack(props: StackProps) {
  const sheetMode = usePlayerStore(s => s.sheetMode);
  return (
    <View
      style={styles.fill}
      collapsable={false}
      importantForAccessibility={behindPlayerImportance(
        sheetMode,
        Platform.OS,
      )}>
      <Stack {...props} />
    </View>
  );
}

const styles = StyleSheet.create({
  fill: {flex: 1},
});
