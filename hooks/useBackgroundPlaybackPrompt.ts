import {useEffect, useRef} from 'react';
import {Alert, Linking, Platform} from 'react-native';
import {useBackgroundPlaybackStore} from '@/store/backgroundPlaybackStore';

/**
 * S33.2 — one-time "keep audio playing in the background" prompt.
 *
 * Shown only to users who actually hit an OEM background-audio kill: the audio
 * pipeline trips `stopDetected` in `backgroundPlaybackStore` from either the
 * reliably-caught process-death path (`playback-killed-in-background`, consumed
 * in `app/_layout.tsx`) or the silent player-death path (`ExpoAudioProvider`).
 * Guides them to set the app's Battery usage to "Unrestricted" via the system
 * app-settings page — the cross-OEM fix covering both AOSP Doze and Samsung's
 * "Sleeping apps" behaviour (the reproduced root cause; see
 * planning/background-audio-kill-diagnosis-2026-06-10.md).
 *
 * Subscribes to the store reactively, so it fires whether the flag is hydrated
 * from a prior session (persisted) or set live this session — no AppState-
 * listener ordering race. Never nags: dismissing or opening settings both set
 * `promptDismissed`, and `shownRef` guards within a session. Android-only.
 */
export function useBackgroundPlaybackPrompt(): void {
  const shownRef = useRef(false);
  const stopDetected = useBackgroundPlaybackStore(s => s.stopDetected);
  const promptDismissed = useBackgroundPlaybackStore(s => s.promptDismissed);

  useEffect(() => {
    if (Platform.OS !== 'android') return;
    if (shownRef.current) return;
    if (!stopDetected || promptDismissed) return;

    shownRef.current = true;
    Alert.alert(
      'Keep audio playing in the background',
      'On some phones the system stops Qariah’s audio when the screen is ' +
        'off or the app is in the background. To fix it, open Settings and set ' +
        'Qariah’s Battery usage to “Unrestricted”.',
      [
        {
          text: 'Not now',
          style: 'cancel',
          onPress: () => useBackgroundPlaybackStore.getState().dismissPrompt(),
        },
        {
          text: 'Open Settings',
          onPress: () => {
            useBackgroundPlaybackStore.getState().dismissPrompt();
            void Linking.openSettings();
          },
        },
      ],
    );
  }, [stopDetected, promptDismissed]);
}
