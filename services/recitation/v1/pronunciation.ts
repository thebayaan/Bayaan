import type {
  ErrorClass,
  MaddDetail,
  MemorizationErrorClass,
  PronunciationConfig,
  PronunciationErrorClass,
} from '@tilawa/core-v1';
import type {MarkKind} from '../wordMarks';

/** Memorization classes emitted when "Check my recitation" is on. */
export const MEMORIZATION_CLASSES: readonly MemorizationErrorClass[] = [
  'wrong_word',
  'omitted_word',
  'added_word',
  'skipped_passage',
] as const;

/**
 * Tashkeel (Beta): harakat (short/long vowels, vowel length) and shadda.
 * Opt-in toggle (`recitationCheckTashkeel`), default off.
 */
export const TASHKEEL_CLASSES: readonly PronunciationErrorClass[] = [
  'short_vowel',
  'long_vowel',
  'vowel_length',
  'missing_shadda',
] as const;

/**
 * Tajweed (Alpha): madd, ghunna, qalqalah, tafkheem, and all 11 makharij
 * consonant articulation pairs. Opt-in toggle (`recitationCheckTajweed`),
 * default off.
 */
export const TAJWEED_CLASSES: readonly PronunciationErrorClass[] = [
  'madd_natural',
  'ghunna',
  'qalqalah',
  'tafkheem',
  'consonant_h_ha',
  'consonant_ain_hamza',
  'consonant_sad_sin',
  'consonant_dad_dal',
  'consonant_ta_ta',
  'consonant_qaf_kaf',
  'consonant_dhal_zay',
  'consonant_tha_sin',
  'consonant_zha_dhal',
  'consonant_kha_ha',
  'consonant_shin_sin',
] as const;

export const ALL_V1_ERROR_CLASSES: ReadonlySet<string> = new Set<ErrorClass>([
  ...MEMORIZATION_CLASSES,
  ...TASHKEEL_CLASSES,
  ...TAJWEED_CLASSES,
]);

const TASHKEEL_SET: ReadonlySet<string> = new Set(TASHKEEL_CLASSES);
const TAJWEED_SET: ReadonlySet<string> = new Set(TAJWEED_CLASSES);

export type V1MarkCategory = 'memorization' | 'tashkeel' | 'tajweed';

export function isTashkeelClass(errorClass: string): boolean {
  return TASHKEEL_SET.has(errorClass);
}

export function isTajweedClass(errorClass: string): boolean {
  return TAJWEED_SET.has(errorClass);
}

export function isPronunciationClass(errorClass: string): boolean {
  return TASHKEEL_SET.has(errorClass) || TAJWEED_SET.has(errorClass);
}

export function markCategoryOf(errorClass: ErrorClass): V1MarkCategory {
  if (TASHKEEL_SET.has(errorClass)) return 'tashkeel';
  if (TAJWEED_SET.has(errorClass)) return 'tajweed';
  return 'memorization';
}

export function errorClassToMarkKind(errorClass: ErrorClass): MarkKind {
  switch (errorClass) {
    case 'wrong_word':
      return 'wrong';
    case 'omitted_word':
    case 'skipped_passage':
      return 'missed';
    case 'added_word':
      return 'added';
    default:
      return isTashkeelClass(errorClass) ? 'tashkeel' : 'tajweed';
  }
}

export interface PronunciationToggleOptions {
  tashkeel: boolean;
  tajweed: boolean;
}

/**
 * Builds Tilawa v5's `SessionPolicy.pronunciation` config from the app's
 * Tashkeel (Beta) and Tajweed (Alpha) toggles. Returns `false` when both are
 * off so the V5 word verifier does not run.
 */
export function buildPronunciationConfig(
  options: PronunciationToggleOptions,
): false | PronunciationConfig {
  const classes: PronunciationErrorClass[] = [];
  if (options.tashkeel) classes.push(...TASHKEEL_CLASSES);
  if (options.tajweed) classes.push(...TAJWEED_CLASSES);
  if (classes.length === 0) return false;
  return {classes};
}

export type SheetPronunciationLabelKey =
  `recitationMistake.classes.${PronunciationErrorClass}.label`;

export type SheetPronunciationTextKey =
  | `recitationMistake.classes.${PronunciationErrorClass}.text`
  | 'recitationMistake.classes.short_vowel.omittedText';

export interface MarkExplanationRef {
  /** Strongly-typed i18n key in the `sheets` namespace for the short title / label. */
  labelKey: SheetPronunciationLabelKey;
  /** Strongly-typed i18n key in the `sheets` namespace for the plain-language explanation. */
  textKey: SheetPronunciationTextKey;
  /** Stability badge for opt-in pronunciation/tajweed classes, or null for memorization. */
  badge: 'beta' | 'alpha' | null;
  /** Optional madd measurement detail when `errorClass === 'madd_natural'`. */
  madd?: MaddDetail;
}

/**
 * Resolves the `sheets` i18n keys and stability badge for a word mark.
 * Matches `tilawa.dev`'s `EXPLAIN` + `noteText` (including the 2.5.1 internal
 * short-vowel omission wording when `expected.length === observed.length + 1`).
 */
export function explainMark(mark: {
  kind: MarkKind;
  status: 'mistake' | 'corrected' | string;
  errorClass?: ErrorClass;
  expected?: string;
  observed?: string;
  madd?: MaddDetail;
}): MarkExplanationRef | null {
  if (mark.status === 'corrected') return null;
  if (!mark.errorClass || !isPronunciationClass(mark.errorClass)) return null;
  const pronClass = mark.errorClass as PronunciationErrorClass;
  const badge = isTashkeelClass(pronClass) ? 'beta' : 'alpha';
  const isShortVowelOmission =
    pronClass === 'short_vowel' &&
    typeof mark.expected === 'string' &&
    typeof mark.observed === 'string' &&
    mark.expected.length === mark.observed.length + 1;
  return {
    labelKey: `recitationMistake.classes.${pronClass}.label`,
    textKey: isShortVowelOmission
      ? 'recitationMistake.classes.short_vowel.omittedText'
      : `recitationMistake.classes.${pronClass}.text`,
    badge,
    ...(mark.madd ? {madd: mark.madd} : {}),
  };
}
