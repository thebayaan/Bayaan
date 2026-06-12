import {create} from 'zustand';
import {persist, createJSONStorage} from 'zustand/middleware';
import AsyncStorage from '@react-native-async-storage/async-storage';

/**
 * S33.2 — background-playback health flags.
 *
 * `ExpoAudioProvider` trips `stopDetected` when it observes an INVOLUNTARY
 * background stop: audio was playing, the app was backgrounded, and on return
 * the player is no longer playing despite no user pause/stop. That is the OEM
 * battery-restriction path (Samsung "Sleeping apps" → the system stops the
 * media foreground service "due to app idle" while the PROCESS survives — see
 * planning/background-audio-kill-diagnosis-2026-06-10.md). It is distinct from
 * a whole-process kill, which the MMKV playback sentinel already catches.
 *
 * `useBackgroundPlaybackPrompt` reads `stopDetected` to offer a one-time
 * "set Battery usage to Unrestricted" guide, then sets `promptDismissed` so it
 * never nags. Android-only in practice.
 */
interface BackgroundPlaybackState {
  /** An involuntary background stop has been observed at least once. */
  stopDetected: boolean;
  /** The battery-unrestrict prompt has been shown + actioned/dismissed. */
  promptDismissed: boolean;
  markStopDetected: () => void;
  dismissPrompt: () => void;
}

export const useBackgroundPlaybackStore = create<BackgroundPlaybackState>()(
  persist(
    set => ({
      stopDetected: false,
      promptDismissed: false,
      markStopDetected: () => set({stopDetected: true}),
      dismissPrompt: () => set({promptDismissed: true}),
    }),
    {
      name: 'background-playback',
      storage: createJSONStorage(() => AsyncStorage),
    },
  ),
);
