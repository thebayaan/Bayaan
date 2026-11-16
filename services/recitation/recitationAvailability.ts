import {Platform} from 'react-native';
import {isFeatureEnabled} from '@/config/featureFlags';

/**
 * Listening to recitation is iOS only for now: it has not had a device pass on
 * Android, where RECORD_AUDIO is also left out until then (app.config.js).
 * Everything that needs the mic hides behind this.
 */
// @ai Qariah: the recitation flag hides it; Qariah ships no microphone permission (#291).
export const RECITATION_AVAILABLE =
  Platform.OS === 'ios' && isFeatureEnabled('recitation');
