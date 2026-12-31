// @ai-generated
// Renderer gating for non-Hafs rewayat: IndoPak cannot draw their marks, so
// a non-Hafs rewayah always renders with a Madani DigitalKhatt font, and the
// persisted IndoPak + non-Hafs pair is migrated without touching the rewayah.
import AsyncStorage from '@react-native-async-storage/async-storage';
import {
  getDkFontFamily,
  isDigitalKhattRenderer,
  isRendererCompatibleWithRewayah,
  REWAYAH_FALLBACK_RENDERER,
  useMushafSettingsStore,
  type MushafRenderer,
} from '../mushafSettingsStore';
import {lineLayoutFor} from '@/services/mushaf/mushafLineLayout';

jest.mock('@react-native-async-storage/async-storage', () =>
  require('@react-native-async-storage/async-storage/jest/async-storage-mock'),
);

const reset = (
  mushafRenderer: MushafRenderer = 'dk_v1',
  rewayah: 'hafs' | 'warsh' = 'hafs',
): void => {
  useMushafSettingsStore.setState({
    mushafRenderer,
    rewayah,
    uthmaniFont: mushafRenderer === 'dk_v1' ? 'v1' : 'v2',
    showTajweed: true,
    showRewayahDiffs: true,
  });
};

const migrate = (state: Record<string, unknown>, version: number) => {
  const options = useMushafSettingsStore.persist.getOptions();
  if (!options.migrate) throw new Error('store has no migrate function');
  return options.migrate({...state}, version) as unknown as Record<
    string,
    unknown
  >;
};

describe('renderer helpers', () => {
  it('treats every font but IndoPak as able to show non-Hafs text', () => {
    expect(isRendererCompatibleWithRewayah('dk_v1', 'warsh')).toBe(true);
    expect(isRendererCompatibleWithRewayah('dk_v2', 'qalun')).toBe(true);
    expect(isRendererCompatibleWithRewayah('dk_indopak', 'warsh')).toBe(false);
    // @ai — Mushaf 1440 draws another rewayah in the Madani font.
    expect(isRendererCompatibleWithRewayah('qcf_v2', 'warsh')).toBe(true);
    for (const renderer of [
      'dk_v1',
      'dk_v2',
      'dk_indopak',
      'qcf_v2',
    ] as const) {
      expect(isRendererCompatibleWithRewayah(renderer, 'hafs')).toBe(true);
    }
  });

  it('never draws a text of its own with the IndoPak font', () => {
    // The IndoPak face draws only the IndoPak text of the mushaf page
    // (pageText); the Uthmani words are drawn in a Madani font.
    expect(getDkFontFamily('dk_indopak', 'hafs')).toBe('DigitalKhattV2');
    expect(getDkFontFamily('dk_indopak', 'warsh')).toBe('DigitalKhattV2');
    expect(getDkFontFamily('dk_indopak', 'al-bazzi')).toBe('DigitalKhattV2');
    expect(getDkFontFamily('dk_v1', 'warsh')).toBe('DigitalKhattV1');
    expect(getDkFontFamily('dk_v2', 'hafs')).toBe('DigitalKhattV2');
    expect(getDkFontFamily('qcf_v2', 'hafs')).toBe('DigitalKhattV2');
  });

  it('falls back to a Madani DigitalKhatt renderer', () => {
    expect(['dk_v1', 'dk_v2']).toContain(REWAYAH_FALLBACK_RENDERER);
  });
});

describe('setRewayah', () => {
  it('moves IndoPak to the fallback Madani font when a non-Hafs rewayah is chosen', () => {
    reset('dk_indopak', 'hafs');

    useMushafSettingsStore.getState().setRewayah('warsh');

    const state = useMushafSettingsStore.getState();
    expect(state.rewayah).toBe('warsh');
    expect(state.mushafRenderer).toBe(REWAYAH_FALLBACK_RENDERER);
    expect(state.uthmaniFont).toBe(
      REWAYAH_FALLBACK_RENDERER === 'dk_v1' ? 'v1' : 'v2',
    );
  });

  it('keeps IndoPak for Hafs', () => {
    reset('dk_indopak', 'hafs');

    useMushafSettingsStore.getState().setRewayah('hafs');

    expect(useMushafSettingsStore.getState().mushafRenderer).toBe('dk_indopak');
  });

  it('leaves Madani fonts alone', () => {
    reset('dk_v1', 'hafs');

    useMushafSettingsStore.getState().setRewayah('qalun');

    const state = useMushafSettingsStore.getState();
    expect(state.rewayah).toBe('qalun');
    expect(state.mushafRenderer).toBe('dk_v1');
    expect(state.uthmaniFont).toBe('v1');
  });

  // @ai-start
  it('accepts any rewayah under Mushaf 1440 and keeps the font', () => {
    reset('qcf_v2', 'hafs');

    useMushafSettingsStore.getState().setRewayah('warsh');

    const state = useMushafSettingsStore.getState();
    expect(state.rewayah).toBe('warsh');
    expect(state.mushafRenderer).toBe('qcf_v2');
    expect(state.uthmaniFont).toBe('v2');
  });
  // @ai-end
});

describe('setMushafRenderer', () => {
  it('refuses IndoPak while a non-Hafs rewayah is active, without touching the rewayah', () => {
    reset('dk_v2', 'warsh');

    useMushafSettingsStore.getState().setMushafRenderer('dk_indopak');

    const state = useMushafSettingsStore.getState();
    expect(state.mushafRenderer).toBe('dk_v2');
    expect(state.rewayah).toBe('warsh');
  });

  it('allows IndoPak for Hafs', () => {
    reset('dk_v1', 'hafs');

    useMushafSettingsStore.getState().setMushafRenderer('dk_indopak');

    const state = useMushafSettingsStore.getState();
    expect(state.mushafRenderer).toBe('dk_indopak');
    expect(state.uthmaniFont).toBe('v2');
  });

  // @ai-start
  it('chooses Mushaf 1440 without touching tajweed, differences or the rewayah', () => {
    for (const rewayah of ['hafs', 'warsh'] as const) {
      reset('dk_v2', rewayah);
      useMushafSettingsStore.setState({showTajweed: false});

      useMushafSettingsStore.getState().setMushafRenderer('qcf_v2');

      const state = useMushafSettingsStore.getState();
      expect(state.mushafRenderer).toBe('qcf_v2');
      expect(state.rewayah).toBe(rewayah);
      expect(state.showTajweed).toBe(false);
      expect(state.showRewayahDiffs).toBe(true);
      expect(state.uthmaniFont).toBe('v2');
    }
  });

  it('lets Show differences be toggled under Mushaf 1440', () => {
    reset('qcf_v2', 'warsh');
    useMushafSettingsStore.getState().toggleRewayahDiffs();
    expect(useMushafSettingsStore.getState().showRewayahDiffs).toBe(false);
    useMushafSettingsStore.getState().toggleRewayahDiffs();
    expect(useMushafSettingsStore.getState().showRewayahDiffs).toBe(true);
  });
  // @ai-end

  it('maps Madani 1405 to the v1 font and the others to v2', () => {
    reset('dk_v2', 'hafs');
    useMushafSettingsStore.getState().setMushafRenderer('dk_v1');
    expect(useMushafSettingsStore.getState().uthmaniFont).toBe('v1');
    useMushafSettingsStore.getState().setMushafRenderer('dk_v2');
    expect(useMushafSettingsStore.getState().uthmaniFont).toBe('v2');
  });
});

describe('persist migration v18', () => {
  it('moves a persisted IndoPak + non-Hafs pair to the fallback font and keeps the rewayah', () => {
    const migrated = migrate(
      {mushafRenderer: 'dk_indopak', uthmaniFont: 'v2', rewayah: 'warsh'},
      17,
    );
    expect(migrated.rewayah).toBe('warsh');
    expect(migrated.mushafRenderer).toBe(REWAYAH_FALLBACK_RENDERER);
  });

  it('leaves IndoPak + Hafs and Madani + non-Hafs untouched', () => {
    expect(
      migrate({mushafRenderer: 'dk_indopak', rewayah: 'hafs'}, 17)
        .mushafRenderer,
    ).toBe('dk_indopak');
    expect(
      migrate({mushafRenderer: 'dk_v1', rewayah: 'qalun'}, 17).mushafRenderer,
    ).toBe('dk_v1');
  });

  it('runs after the slug migration for very old states', () => {
    const migrated = migrate(
      {
        mushafRenderer: 'dk_indopak',
        uthmaniFont: 'v2',
        rewayah: 'qaloon',
        arabicTextWeight: 'normal',
      },
      14,
    );
    expect(migrated.rewayah).toBe('qalun');
    expect(migrated.mushafRenderer).toBe(REWAYAH_FALLBACK_RENDERER);
  });

  it('does not re-run for states already at v18', () => {
    const migrated = migrate(
      {mushafRenderer: 'dk_indopak', rewayah: 'warsh'},
      18,
    );
    expect(migrated.mushafRenderer).toBe('dk_indopak');
  });

  it('applies on rehydration from storage', async () => {
    await AsyncStorage.setItem(
      'mushaf-settings',
      JSON.stringify({
        state: {
          mushafRenderer: 'dk_indopak',
          uthmaniFont: 'v2',
          rewayah: 'al-duri-abi-amr',
          showRewayahDiffs: true,
        },
        version: 17,
      }),
    );

    await useMushafSettingsStore.persist.rehydrate();

    const state = useMushafSettingsStore.getState();
    expect(state.rewayah).toBe('al-duri-abi-amr');
    expect(state.mushafRenderer).toBe(REWAYAH_FALLBACK_RENDERER);
  });
});

// @ai-start
describe('persist migration v21', () => {
  it('turns Show differences back on for Mushaf 1440, which forced it off', () => {
    expect(
      migrate({mushafRenderer: 'qcf_v2', showRewayahDiffs: false}, 20)
        .showRewayahDiffs,
    ).toBe(true);
    expect(
      migrate({mushafRenderer: 'dk_v1', showRewayahDiffs: false}, 20)
        .showRewayahDiffs,
    ).toBe(false);
    expect(
      migrate({mushafRenderer: 'qcf_v2', showRewayahDiffs: false}, 21)
        .showRewayahDiffs,
    ).toBe(false);
  });
});
// @ai-end

describe('Madani 1441 (dk_1441)', () => {
  // The rewayat with bundled text (DigitalKhattDataService.REWAYAH_DATA).
  const REWAYAT = [
    'hafs',
    'shubah',
    'al-bazzi',
    'qunbul',
    'warsh',
    'qalun',
    'al-duri-abi-amr',
    'al-susi',
  ] as const;

  it('draws every rewayah in the Madani 1421 typeface', () => {
    for (const rewayah of REWAYAT) {
      expect(isRendererCompatibleWithRewayah('dk_1441', rewayah)).toBe(true);
      expect(getDkFontFamily('dk_1441', rewayah)).toBe('DigitalKhattV2');
    }
  });

  it('is chosen like Madani 1421, the rewayah untouched', () => {
    for (const rewayah of ['hafs', 'warsh'] as const) {
      reset('dk_v1', rewayah);

      useMushafSettingsStore.getState().setMushafRenderer('dk_1441');

      const state = useMushafSettingsStore.getState();
      expect(state.mushafRenderer).toBe('dk_1441');
      expect(state.uthmaniFont).toBe('v2');
      expect(state.rewayah).toBe(rewayah);
    }
  });

  it('keeps the font when another rewayah is chosen', () => {
    reset('dk_1441', 'hafs');

    useMushafSettingsStore.getState().setRewayah('al-susi');

    const state = useMushafSettingsStore.getState();
    expect(state.rewayah).toBe('al-susi');
    expect(state.mushafRenderer).toBe('dk_1441');
  });

  it('is not where a rewayah falls back to', () => {
    expect(REWAYAH_FALLBACK_RENDERER).toBe('dk_v2');
  });

  it("sets the pages on the 1441H print's lines for Madani 1441, on IndoPak's own for IndoPak with Hafs, on Madani 1421's for Madani 1421 and for IndoPak with another rewayah, and on the 1421H lines otherwise", () => {
    const renderers: MushafRenderer[] = [
      'dk_v1',
      'dk_v2',
      'dk_1441',
      'dk_indopak',
      'qcf_v2',
    ];
    expect(renderers.map(renderer => lineLayoutFor(renderer, 'hafs'))).toEqual([
      '1421',
      // Madani 1421: the 1421H lines with the one word its reference pages
      // move (mushafLineLayout.ts).
      '1421r',
      '1441',
      // IndoPak's own 610 pages, for Hafs only.
      'indopak',
      // Mushaf 1440 draws the print itself; its DigitalKhatt side (another
      // rewayah's text, the word map) stays on the 1421H lines.
      '1421',
    ]);
    // IndoPak with another rewayah: the store moves to Madani 1421.
    expect(lineLayoutFor('dk_indopak', 'warsh')).toBe('1421r');
    expect(lineLayoutFor(undefined, 'hafs')).toBe('1421');
  });

  it('draws its pages with a DigitalKhatt font, as every font but Mushaf 1440 does', () => {
    expect(isDigitalKhattRenderer('dk_1441')).toBe(true);
    expect(isDigitalKhattRenderer('dk_v1')).toBe(true);
    expect(isDigitalKhattRenderer('dk_v2')).toBe(true);
    expect(isDigitalKhattRenderer('dk_indopak')).toBe(true);
    expect(isDigitalKhattRenderer('qcf_v2')).toBe(false);
  });

  it('is kept when the saved settings hydrate', async () => {
    reset('dk_v1', 'hafs');
    await AsyncStorage.setItem(
      'mushaf-settings',
      JSON.stringify({
        state: {mushafRenderer: 'dk_1441', uthmaniFont: 'v2', rewayah: 'qalun'},
        version: 22,
      }),
    );

    await useMushafSettingsStore.persist.rehydrate();

    const state = useMushafSettingsStore.getState();
    expect(state.mushafRenderer).toBe('dk_1441');
    expect(state.rewayah).toBe('qalun');
  });
});
