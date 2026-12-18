// @ai-generated
// Content state of the "Follow my recitation" Live Activity. Field names match
// RecitationActivityState.swift (identical copies in modules/bayaan-widgets/ios
// and targets/widgets/LiveActivity); both decode
// __fixtures__/recitationActivity.states.json.
import {isRecord} from './guards';

export interface RecitationActivityState {
  surahName: string; // already localized, as the app shows it
  surah: number;
  ayah: number;
  ayahCount: number; // ayat in the surah
  preview: string; // opening of the ayah, from the app's Hafs text
  recited: number; // ayat followed so far this take
  isPaused: boolean;
}

export function isRecitationActivityState(
  value: unknown,
): value is RecitationActivityState {
  return (
    isRecord(value) &&
    typeof value.surahName === 'string' &&
    Number.isInteger(value.surah) &&
    Number.isInteger(value.ayah) &&
    Number.isInteger(value.ayahCount) &&
    typeof value.preview === 'string' &&
    Number.isInteger(value.recited) &&
    typeof value.isPaused === 'boolean'
  );
}
