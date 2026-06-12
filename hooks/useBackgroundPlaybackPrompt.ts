import {useEffect, useRef} from 'react';
import {Alert, Linking, Platform} from 'react-native';
import {useBackgroundPlaybackStore} from '@/store/backgroundPlaybackStore';
import branding from '@/config/branding';

/** Re-prompt only after a NEW kill at least this long after the last prompt. */
const REPROMPT_COOLDOWN_MS = 7 * 24 * 60 * 60 * 1000;
/** Never show the kill-triggered prompt more than this many times, ever. */
const MAX_PROMPTS = 3;

/**
 * The battery-unrestrict guidance, shared by the kill-triggered prompt below
 * and the Settings → Audio & Playback → Background Playback row (always
 * discoverable there, independent of the prompt's bounds).
 */
export function showBackgroundPlaybackGuide(): void {
  Alert.alert(
    'Keep audio playing in the background',
    `On some phones the system stops ${branding.appName}’s audio when the ` +
      'screen is off or the app is in the background. To fix it, open ' +
      `Settings and set ${branding.appName}’s Battery usage to “Unrestricted”.`,
    [
      {text: 'Not now', style: 'cancel'},
      {text: 'Open Settings', onPress: () => void Linking.openSettings()},
    ],
  );
}

/**
 * S33.2 + fast-follow — kill-triggered "keep audio playing in the background"
 * prompt. Shown only to users who actually hit an OEM background-audio kill:
 * the audio pipeline records kills in `backgroundPlaybackStore` from the
 * reliably-caught process-death path (`playback-killed-in-background`,
 * consumed in `app/_layout.tsx`) and the best-effort silent player-death path
 * (`ExpoAudioProvider`). Root cause + repro:
 * planning/background-audio-kill-diagnosis-2026-06-10.md.
 *
 * BOUNDED, not one-shot: the first kill prompts immediately; afterwards only
 * a NEW kill (later than the last prompt) AND ≥7 days of cooldown re-prompts
 * — recurring kills are the only available "the user didn't (or couldn't) fix
 * it" signal, since Android exposes no API to read the app's restriction
 * state. Hard cap of 3 showings ever, so it can never become a nag. The
 * Settings → Background Playback row stays available past the cap.
 *
 * Subscribes to the store reactively, so it fires whether the kill was
 * hydrated from a prior session (persisted) or recorded live this session —
 * no AppState-listener ordering race. `shownRef` guards once-per-session.
 * Android-only.
 */
export function useBackgroundPlaybackPrompt(): void {
  const shownRef = useRef(false);
  const lastKillAt = useBackgroundPlaybackStore(s => s.lastKillAt);
  const lastPromptAt = useBackgroundPlaybackStore(s => s.lastPromptAt);
  const promptCount = useBackgroundPlaybackStore(s => s.promptCount);

  useEffect(() => {
    if (Platform.OS !== 'android') return;
    if (shownRef.current) return;
    if (lastKillAt == null || promptCount >= MAX_PROMPTS) return;
    if (promptCount > 0) {
      const promptedAt = lastPromptAt ?? 0;
      const isNewKill = lastKillAt > promptedAt;
      const cooledDown = Date.now() - promptedAt >= REPROMPT_COOLDOWN_MS;
      if (!isNewKill || !cooledDown) return;
    }

    shownRef.current = true;
    // Record at display time (not on button press) so a dismissal-by-any-path
    // still counts against the cooldown + cap.
    useBackgroundPlaybackStore.getState().recordPromptShown();
    showBackgroundPlaybackGuide();
  }, [lastKillAt, lastPromptAt, promptCount]);
}
