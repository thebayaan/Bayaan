// @ai-generated
import {
  baselineWithoutUnsyncedNewFields,
  isUntouchedNewField,
  NEWLY_SYNCED_DEFAULTS,
  withNewFieldDefaults,
} from '@/services/settings/qfSettingsNewFields';
import {
  RECITATION_PRACTICE_DEFAULTS,
  useMushafSettingsStore,
} from '@/store/mushafSettingsStore';

describe('newly synced settings fields', () => {
  it("reads the mushaf defaults from the store's own defaults", () => {
    const defaults = {
      showCommunityReflections: false,
      recitationHideText: false,
      recitationCheckMistakes: true,
      recitationMistakeHaptics: true,
      wbwTranslationId: '59',
    };
    expect(NEWLY_SYNCED_DEFAULTS.mushaf).toEqual(defaults);
    expect(useMushafSettingsStore.getInitialState()).toMatchObject(defaults);
  });

  it('treats a default the baseline lacks as untouched', () => {
    const old = {showTranslation: true};
    expect(
      isUntouchedNewField('mushaf', old, {
        path: ['recitationHideText'],
        value: false,
      }),
    ).toBe(true);
    // A non-default value is a real choice.
    expect(
      isUntouchedNewField('mushaf', old, {
        path: ['recitationHideText'],
        value: true,
      }),
    ).toBe(false);
    // Once in the baseline, the field is like any other.
    expect(
      isUntouchedNewField(
        'mushaf',
        {...old, recitationHideText: true},
        {path: ['recitationHideText'], value: false},
      ),
    ).toBe(false);
    // Other fields and documents are never affected.
    expect(
      isUntouchedNewField('mushaf', old, {
        path: ['showTranslation'],
        value: false,
      }),
    ).toBe(false);
    expect(
      isUntouchedNewField(
        'audio',
        {},
        {path: ['recitationHideText'], value: false},
      ),
    ).toBe(false);
  });

  it('leaves a non-default value the document lacks out of the baseline', () => {
    const baseline = {
      showTranslation: true,
      recitationHideText: true,
      recitationCheckMistakes: true,
    };
    expect(
      baselineWithoutUnsyncedNewFields('mushaf', baseline, {
        showTranslation: true,
      }),
    ).toEqual({showTranslation: true, recitationCheckMistakes: true});
    // A document that has the field keeps it in the baseline.
    expect(
      baselineWithoutUnsyncedNewFields('mushaf', baseline, {
        showTranslation: true,
        recitationHideText: true,
      }),
    ).toEqual(baseline);
    expect(baselineWithoutUnsyncedNewFields('audio', baseline, {})).toBe(
      baseline,
    );
  });
});

describe('withNewFieldDefaults', () => {
  it('fills a newly synced field a restored document lacks', () => {
    expect(
      withNewFieldDefaults({
        mushaf: {showTranslation: false, recitationCheckMistakes: false},
        audio: {shuffle: true},
      }),
    ).toEqual({
      mushaf: {
        showCommunityReflections: false,
        ...RECITATION_PRACTICE_DEFAULTS,
        wbwTranslationId: '59',
        showTranslation: false,
        recitationCheckMistakes: false,
      },
      audio: {shuffle: true},
    });
  });

  it('leaves out a document that is not restored', () => {
    expect(withNewFieldDefaults({audio: {shuffle: true}})).toEqual({
      audio: {shuffle: true},
    });
  });
});
