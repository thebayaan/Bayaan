import {
  ALL_V1_ERROR_CLASSES,
  buildPronunciationConfig,
  errorClassToMarkKind,
  explainMark,
  isPronunciationClass,
  isTajweedClass,
  isTashkeelClass,
  markCategoryOf,
  MEMORIZATION_CLASSES,
  TAJWEED_CLASSES,
  TASHKEEL_CLASSES,
} from '../pronunciation';

describe('Tilawa v5 pronunciation grouping (Tashkeel Beta / Tajweed Alpha)', () => {
  it('partitions all 23 Tilawa v5 error classes cleanly', () => {
    expect(MEMORIZATION_CLASSES).toEqual([
      'wrong_word',
      'omitted_word',
      'added_word',
      'skipped_passage',
    ]);
    expect(TASHKEEL_CLASSES).toEqual([
      'short_vowel',
      'long_vowel',
      'vowel_length',
      'missing_shadda',
    ]);
    expect(TAJWEED_CLASSES).toHaveLength(15);
    expect(TAJWEED_CLASSES).toContain('madd_natural');
    expect(TAJWEED_CLASSES).toContain('ghunna');
    expect(TAJWEED_CLASSES).toContain('qalqalah');
    expect(TAJWEED_CLASSES).toContain('tafkheem');
    expect(TAJWEED_CLASSES).toContain('consonant_ain_hamza');
    expect(ALL_V1_ERROR_CLASSES.size).toBe(23);
  });

  it('builds Tilawa SessionPolicy.pronunciation from Tashkeel & Tajweed toggles', () => {
    expect(buildPronunciationConfig({tashkeel: false, tajweed: false})).toBe(
      false,
    );
    expect(buildPronunciationConfig({tashkeel: true, tajweed: false})).toEqual({
      classes: [...TASHKEEL_CLASSES],
    });
    expect(buildPronunciationConfig({tashkeel: false, tajweed: true})).toEqual({
      classes: [...TAJWEED_CLASSES],
    });
    expect(buildPronunciationConfig({tashkeel: true, tajweed: true})).toEqual({
      classes: [...TASHKEEL_CLASSES, ...TAJWEED_CLASSES],
    });
  });

  it('maps error classes to mark kinds and categories', () => {
    expect(errorClassToMarkKind('wrong_word')).toBe('wrong');
    expect(errorClassToMarkKind('omitted_word')).toBe('missed');
    expect(errorClassToMarkKind('skipped_passage')).toBe('missed');
    expect(errorClassToMarkKind('added_word')).toBe('added');
    expect(errorClassToMarkKind('short_vowel')).toBe('tashkeel');
    expect(errorClassToMarkKind('missing_shadda')).toBe('tashkeel');
    expect(errorClassToMarkKind('ghunna')).toBe('tajweed');
    expect(errorClassToMarkKind('consonant_qaf_kaf')).toBe('tajweed');

    expect(isTashkeelClass('short_vowel')).toBe(true);
    expect(isTajweedClass('short_vowel')).toBe(false);
    expect(isTajweedClass('qalqalah')).toBe(true);
    expect(isPronunciationClass('wrong_word')).toBe(false);
    expect(isPronunciationClass('short_vowel')).toBe(true);
    expect(markCategoryOf('wrong_word')).toBe('memorization');
    expect(markCategoryOf('vowel_length')).toBe('tashkeel');
    expect(markCategoryOf('madd_natural')).toBe('tajweed');
  });

  it('explains tashkeel (Beta) and tajweed (Alpha) marks, including short_vowel omission', () => {
    expect(
      explainMark({
        kind: 'wrong',
        status: 'mistake',
        errorClass: 'wrong_word',
      }),
    ).toBeNull();
    expect(
      explainMark({
        kind: 'tashkeel',
        status: 'corrected',
        errorClass: 'short_vowel',
      }),
    ).toBeNull();

    expect(
      explainMark({
        kind: 'tashkeel',
        status: 'mistake',
        errorClass: 'short_vowel',
        expected: 'kataba',
        observed: 'kutiba',
      }),
    ).toEqual({
      labelKey: 'recitationMistake.classes.short_vowel.label',
      textKey: 'recitationMistake.classes.short_vowel.text',
      badge: 'beta',
    });

    // 2.5.1 internal short vowel omission rule: expected.length === observed.length + 1
    expect(
      explainMark({
        kind: 'tashkeel',
        status: 'mistake',
        errorClass: 'short_vowel',
        expected: 'kataba',
        observed: 'katba',
      }),
    ).toEqual({
      labelKey: 'recitationMistake.classes.short_vowel.label',
      textKey: 'recitationMistake.classes.short_vowel.omittedText',
      badge: 'beta',
    });

    expect(
      explainMark({
        kind: 'tajweed',
        status: 'mistake',
        errorClass: 'madd_natural',
        madd: {held: 1, expected: {min: 4, max: 5}, direction: 'short', rule: 'muttasil'},
      }),
    ).toEqual({
      labelKey: 'recitationMistake.classes.madd_natural.label',
      textKey: 'recitationMistake.classes.madd_natural.text',
      badge: 'alpha',
      madd: {held: 1, expected: {min: 4, max: 5}, direction: 'short', rule: 'muttasil'},
    });
  });
});
