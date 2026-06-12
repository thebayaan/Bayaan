import {create} from 'zustand';
import {persist, createJSONStorage} from 'zustand/middleware';
import AsyncStorage from '@react-native-async-storage/async-storage';

/**
 * S33.2 + fast-follow — background-playback health state.
 *
 * The audio pipeline calls `recordKill` when it observes an INVOLUNTARY
 * background stop: a prior-launch mid-playback process death (the MMKV
 * playback sentinel, consumed in `app/_layout.tsx`) or a silent player death
 * caught on foreground (`ExpoAudioProvider`). That is the OEM
 * battery-restriction path (Samsung "Sleeping apps" → the system stops the
 * media foreground service "due to app idle" — see
 * planning/background-audio-kill-diagnosis-2026-06-10.md).
 *
 * `useBackgroundPlaybackPrompt` turns this into a BOUNDED battery-unrestrict
 * prompt: the first kill prompts immediately; after that only a NEW kill at
 * least 7 days after the last prompt re-prompts, capped at 3 showings ever.
 * Android exposes no API to read whether the user actually set Battery usage
 * to "Unrestricted" (react-native-device-info v14 dropped the check), so a
 * recurring kill IS the "still broken" signal. Android-only in practice.
 */
interface BackgroundPlaybackState {
  /** Last time an involuntary background stop was detected (ms epoch). */
  lastKillAt: number | null;
  /** Last time the battery-unrestrict prompt was shown (ms epoch). */
  lastPromptAt: number | null;
  /** Total times the prompt has been shown. */
  promptCount: number;
  recordKill: () => void;
  recordPromptShown: () => void;
}

export const useBackgroundPlaybackStore = create<BackgroundPlaybackState>()(
  persist(
    set => ({
      lastKillAt: null,
      lastPromptAt: null,
      promptCount: 0,
      recordKill: () => set({lastKillAt: Date.now()}),
      recordPromptShown: () =>
        set(s => ({lastPromptAt: Date.now(), promptCount: s.promptCount + 1})),
    }),
    {
      name: 'background-playback',
      storage: createJSONStorage(() => AsyncStorage),
      version: 1,
      // v0 (build 1301) persisted `{stopDetected, promptDismissed}` booleans.
      // Map a dismissed prompt to "shown once just now" so upgrading users are
      // not immediately re-prompted — they re-qualify only via a NEW kill
      // landing ≥7 days after the upgrade.
      migrate: (persisted, version) => {
        if (version === 0) {
          const old = persisted as {
            stopDetected?: boolean;
            promptDismissed?: boolean;
          };
          const now = Date.now();
          return {
            lastKillAt: old.stopDetected ? now : null,
            lastPromptAt: old.promptDismissed ? now : null,
            promptCount: old.promptDismissed ? 1 : 0,
          } as BackgroundPlaybackState;
        }
        return persisted as BackgroundPlaybackState;
      },
    },
  ),
);
