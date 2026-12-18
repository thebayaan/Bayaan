// @ai-generated
// Content state of the "Which Ayah?" Live Activity. Field names match
// WhichAyahActivityState.swift (identical copies in modules/bayaan-widgets/ios
// and targets/widgets/LiveActivity); both decode
// __fixtures__/whichAyahActivity.states.json.
import {isRecord} from './guards';

export type WhichAyahActivityPhase =
  | 'listening'
  | 'found'
  | 'notFound'
  | 'openApp';

export interface WhichAyahActivityState {
  phase: WhichAyahActivityPhase;
  surahName: string; // already localized; empty until found
  surah: number;
  ayah: number;
  preview: string; // opening of the ayah, from the app's Hafs text
  twins: number; // other places with exactly the same words
}

const PHASES: readonly string[] = ['listening', 'found', 'notFound', 'openApp'];

export function isWhichAyahActivityState(
  value: unknown,
): value is WhichAyahActivityState {
  return (
    isRecord(value) &&
    typeof value.phase === 'string' &&
    PHASES.includes(value.phase) &&
    typeof value.surahName === 'string' &&
    Number.isInteger(value.surah) &&
    Number.isInteger(value.ayah) &&
    typeof value.preview === 'string' &&
    Number.isInteger(value.twins)
  );
}
