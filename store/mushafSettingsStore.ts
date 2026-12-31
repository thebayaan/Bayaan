import {create} from 'zustand';
import {persist} from 'zustand/middleware';
import {persistStorage} from '@/utils/storage'; // @ai
import {currentTranslationSelection} from '@/services/translation/translationRemap';
import {DEFAULT_WBW_TRANSLATION_ID} from '@/services/wbw/wbwEditions'; // @ai
import {getReadingThemeById} from '@/constants/readingThemes';
import {defaultShowEnglishReadingAids} from '@/i18n/language'; // @ai
import {qfAction} from '@/services/analytics/qf/qfAction'; // @ai
import {
  migratePersistedId,
  type RewayahId,
} from '@/services/rewayah/RewayahIdentity';
import type {CancelMayCancel} from '@/services/recitation/secondLook/config';
import type {EngineChoice} from '@/services/recitation/engineHost';
import type {PageEdition} from '@/services/mushaf/mushafLineLayout'; // @ai
import {
  perLanguageReadingAids,
  type ReadingAidsByLanguage,
  type WithPersistedReadingAids,
} from '@/store/readingAidsByLanguage';
import {recentReadPageIn} from '@/utils/recentReadPage'; // @ai

// Re-exported for backward compat with existing imports across the app.
// RewayahIdentity is the canonical source; do not redefine the union here.
export type {RewayahId};

// Constants for font sizing
export const DISPLAY_MIN = 1;
export const DISPLAY_MAX = 10;
export const ACTUAL_MIN_FONT_SIZE = 10;
export const ACTUAL_FONT_STEP = 4;

// Calculate actual font size from display value (1-10)
export const getActualFontSize = (displayValue: number): number => {
  return ACTUAL_MIN_FONT_SIZE + (displayValue - 1) * ACTUAL_FONT_STEP;
};

// Calculate display value (1-10) from actual font size
export const getDisplayValue = (actualFontSize: number): number => {
  return Math.round(
    1 + (actualFontSize - ACTUAL_MIN_FONT_SIZE) / ACTUAL_FONT_STEP,
  );
};

// @ai 'dk_1441' (Madani 1441): the Madani 1421 typeface on the lines of the
// 1441H print (services/mushaf/mushafLineLayout.ts).
export type MushafRenderer =
  | 'dk_v1'
  | 'dk_v2'
  | 'dk_1441' // @ai
  | 'dk_indopak'
  | 'qcf_v2';

// @ai-start
// Renderer gating for non-Hafs rewayat.
//
// Mushaf 1440 (qcf_v2) draws the 1441H print's glyph pages, which exist for
// Hafs only. Every rewayah can be read under it: another rewayah's text is
// drawn with the Madani DigitalKhatt font (getDkFontFamily) on the same
// pages, and Mushaf 1440 stays the reader's choice, so Hafs returns to its
// glyphs.
// IndoPak cannot draw another rewayah: its font lacks marks every non-Hafs
// rewayah needs (the wasl dot U+06EC, the small waw U+06E5, U+06D7, U+06E0,
// U+06E7, ...), so about one word in seven would come from a fallback font.
// There the rewayah wins: choosing a non-Hafs rewayah while IndoPak is
// selected moves the renderer to a Madani DigitalKhatt font, and IndoPak
// cannot be chosen while a non-Hafs rewayah is active.
export const REWAYAH_FALLBACK_RENDERER: MushafRenderer = 'dk_v2';
/** User-facing name of REWAYAH_FALLBACK_RENDERER (matches the font picker). */
export const REWAYAH_FALLBACK_RENDERER_LABEL = 'Madani 1421';

/** Whether `renderer` can draw `rewayah` text without fallback glyphs. */
export function isRendererCompatibleWithRewayah(
  renderer: MushafRenderer,
  rewayah: RewayahId,
): boolean {
  return rewayah === 'hafs' || renderer !== 'dk_indopak';
}

/** The faces getDkFontFamily gives. The IndoPak face is not one: only the
 *  mushaf page draws it, for the IndoPak text (see below). */
export type DkFontFamily = 'DigitalKhattV1' | 'DigitalKhattV2';

/**
 * Skia font family for drawing `rewayah` text under the user's renderer.
 * Surfaces that can show a rewayah other than the active mushaf one (a
 * reciter's rewayah in the player, a bookmark saved in another rewayah) must
 * use this rather than mapping the renderer directly.
 * qcf_v2 has no DigitalKhatt face of its own: its pages draw another
 * rewayah, and every DigitalKhatt surface its text, in Madani 1421.
 * IndoPak: the IndoPak face draws DigitalKhatt's IndoPak text, which only the
 * mushaf page shows (it picks its face from
 * DigitalKhattDataService.pageText); every surface this serves shows the
 * Uthmani words, in Madani 1421. So the rewayah changes no face now; it is
 * kept for the callers, which name the rewayah of the text they show.
 */
export function getDkFontFamily(
  renderer: MushafRenderer,
  _rewayah: RewayahId,
): DkFontFamily {
  if (renderer === 'dk_v1') return 'DigitalKhattV1';
  return 'DigitalKhattV2';
}

const uthmaniFontForRenderer = (renderer: MushafRenderer): 'v1' | 'v2' =>
  renderer === 'dk_v1' ? 'v1' : 'v2';

/** Whether `renderer` draws its pages with a DigitalKhatt font (every font
 *  but Mushaf 1440, whose Hafs pages are the print's glyphs). */
export function isDigitalKhattRenderer(renderer: MushafRenderer): boolean {
  return renderer !== 'qcf_v2';
}
// @ai-end

export type MushafPageLayout = 'fullscreen' | 'book';
export type MushafViewMode = 'mushaf' | 'list';
export type MushafScrollDirection = 'horizontal' | 'vertical';
export type MushafArabicTextWeight = 'normal' | 'medium' | 'bold';
export type MushafAllahNameHighlightColor =
  | 'gold'
  | 'emerald'
  | 'blue'
  | 'rose';
export interface RecentRead {
  surahId: number;
  page: number;
  timestamp: number;
  // @ai-start
  /** The edition `page` numbers; none: 'madani' (every entry from before
   *  page editions, and every Madani entry). */
  edition?: PageEdition;
  // @ai-end
}

// @ai-start
/** A Recent reads entry. Only an IndoPak page names its edition, so a Madani
 *  entry keeps the three keys it was always saved with. */
const recentEntry = (
  surahId: number,
  page: number,
  edition: PageEdition,
): RecentRead => {
  const entry: RecentRead = {surahId, page, timestamp: Date.now()};
  if (edition === 'indopak') entry.edition = edition;
  return entry;
};
// @ai-end

/**
 * The English reading aids: the verse translation and transliteration of
 * the player and the list view, and the word-by-word meanings and
 * transliteration. Their fields hold this session's UI language's values;
 * each language keeps its own (store/readingAidsByLanguage).
 */
const MUSHAF_READING_AIDS = [
  'showTranslation',
  'showTransliteration',
  'wbwShowTranslation',
  'wbwShowTransliteration',
] as const;
type MushafReadingAid = (typeof MUSHAF_READING_AIDS)[number];
const readingAids = perLanguageReadingAids(MUSHAF_READING_AIDS);

interface MushafSettingsState {
  // Display settings (the translation and transliteration are reading aids:
  // MUSHAF_READING_AIDS)
  showTranslation: boolean;
  showTransliteration: boolean;
  showTajweed: boolean;
  showThemes: boolean;

  // RFC-018 — inline community reflections under each ayah. Opt-in,
  // default off. The toggle row only renders when branding supplies
  // `communityReflectionsProvider` (Bayaan: QuranReflect).
  showCommunityReflections: boolean;
  // Memorisation: while following the reader's recitation, ghost the page
  // text and reveal words as they are recited.
  recitationHideText: boolean;
  // While following the reader's recitation: mark missed and wrong words
  // as they recite, optional Tashkeel (Beta) & Tajweed (Alpha) checks, and a
  // short vibration on each one.
  recitationCheckMistakes: boolean;
  recitationCheckTashkeel: boolean;
  recitationCheckTajweed: boolean;
  recitationMistakeHaptics: boolean;
  /**
   * What the cancel step may cancel, chosen on the hidden spike screen. Null until
   * then: secondLook/config.ts says.
   */
  recitationCancelMayCancel: CancelMayCancel | null;
  /**
   * The follower for Follow my recitation: 'v1' (Tilawa 1.0, each of its marks
   * checked before it shows; the default) or 'v0' (Tilawa 0.4), chosen on the
   * hidden spike screen.
   */
  recitationEngine: EngineChoice;

  // Word-by-word settings (the meanings and transliteration are reading
  // aids: MUSHAF_READING_AIDS)
  showWBW: boolean;
  wbwShowTranslation: boolean;
  wbwShowTransliteration: boolean;
  /** The reading aids the other UI languages saved. */
  readingAidsInOtherLanguages: ReadingAidsByLanguage<MushafReadingAid>;

  // Mushaf page layout
  pageLayout: MushafPageLayout;

  // Font sizes (actual values in points)
  arabicFontSize: number;
  translationFontSize: number;
  transliterationFontSize: number;
  arabicTextWeight: MushafArabicTextWeight;
  showAllahNameHighlight: boolean;
  allahNameHighlightColor: MushafAllahNameHighlightColor;

  // Font family (legacy — kept for backward compatibility)
  arabicFontFamily: 'Uthmani';
  uthmaniFont: 'v1' | 'v2';

  // Mushaf renderer selection
  mushafRenderer: MushafRenderer;

  // View mode (mushaf pages vs list view)
  viewMode: MushafViewMode;

  // Scroll direction (horizontal paging vs vertical continuous scroll)
  scrollDirection: MushafScrollDirection;

  // Recently read positions (last 10, chain-based — not deduplicated by surahId)
  recentPages: RecentRead[];

  // Active translation (bundled or downloaded remote)
  selectedTranslationId: string;

  // Word-by-word meanings edition: a QF word_by_word_translations id. @ai
  wbwTranslationId: string; // @ai

  // Reading theme (mushaf-only, does not affect global app theme)
  lightThemeId: string;
  darkThemeId: string;

  // Rewayah (qiraat transmission) selection
  rewayah: RewayahId;
  showRewayahDiffs: boolean;
  // @ai-start
  /**
   * The saved rewayah that could not be loaded at startup while Hafs is shown
   * in its place (DigitalKhattDataService's startup fallback), else null.
   * `rewayah` always names the text on screen, so it is 'hafs' meanwhile.
   * Never persisted; while it is set, this saved rewayah (not the Hafs shown)
   * is what gets persisted, so the next launch tries it again.
   */
  rewayahFallbackFrom: RewayahId | null;
  // @ai-end

  // Actions
  toggleTranslation: () => void;
  toggleTransliteration: () => void;
  toggleTajweed: () => void;
  toggleThemes: () => void;
  toggleCommunityReflections: () => void;
  toggleRecitationHideText: () => void;
  toggleRecitationCheckMistakes: () => void;
  toggleRecitationCheckTashkeel: () => void;
  toggleRecitationCheckTajweed: () => void;
  toggleRecitationMistakeHaptics: () => void;
  setRecitationCancelMayCancel: (choice: CancelMayCancel) => void;
  setRecitationEngine: (choice: EngineChoice) => void;
  toggleWBW: () => void;
  toggleWBWTranslation: () => void;
  toggleWBWTransliteration: () => void;
  toggleAllahNameHighlight: () => void;
  setArabicFontSize: (size: number) => void;
  setTranslationFontSize: (size: number) => void;
  setTransliterationFontSize: (size: number) => void;
  setArabicTextWeight: (weight: MushafArabicTextWeight) => void;
  setAllahNameHighlightColor: (color: MushafAllahNameHighlightColor) => void;
  setArabicFontFamily: (font: 'Uthmani') => void;
  setUthmaniFont: (font: 'v1' | 'v2') => void;
  setMushafRenderer: (renderer: MushafRenderer) => void;
  setPageLayout: (layout: MushafPageLayout) => void;
  setViewMode: (mode: MushafViewMode) => void;
  setScrollDirection: (direction: MushafScrollDirection) => void;
  // @ai-start
  // `edition`: the edition `page` numbers ('madani' when not given).
  updateActiveChain: (
    surahId: number,
    page: number,
    edition?: PageEdition,
  ) => void;
  startNewChain: (surahId: number, page: number, edition?: PageEdition) => void;
  // @ai-end
  resumeChain: (index: number) => void;
  clearRecentPages: () => void;
  setSelectedTranslationId: (id: string) => void;
  setWbwTranslationId: (id: string) => void; // @ai
  setReadingTheme: (themeId: string) => void;
  setRewayah: (rewayah: RewayahId) => void;
  toggleRewayahDiffs: () => void;
  // @ai-start
  /**
   * Records that the saved rewayah `from` failed to load and that Hafs is
   * shown in its place: names Hafs and keeps `from` (persisted instead of
   * Hafs) in one update.
   */
  startRewayahFallback: (from: RewayahId) => void;
  /** Ends a startup fallback, making Hafs the saved rewayah. */
  clearRewayahFallback: () => void;
  // @ai-end
}

/** The saved settings: the reading aids under each UI language's code. */
type PersistedMushafSettings = WithPersistedReadingAids<
  Omit<MushafSettingsState, 'rewayahFallbackFrom'>,
  MushafReadingAid
>;

export const DEFAULT_SHOW_COMMUNITY_REFLECTIONS = false;

// @ai-start
/** The memorisation practice choices' defaults (also read by settings sync). */
export const RECITATION_PRACTICE_DEFAULTS = {
  recitationHideText: false,
  recitationCheckMistakes: true,
  recitationMistakeHaptics: true,
} as const;
// @ai-end

// @ai-start
function qfSettingChanged(
  setting:
    | 'translation'
    | 'transliteration'
    | 'tajweed'
    | 'inline_reflections'
    | 'word_by_word',
  on: boolean,
): void {
  qfAction('display_setting_changed', {setting, value: on ? 'on' : 'off'});
}
// @ai-end

export const useMushafSettingsStore = create<MushafSettingsState>()(
  persist(
    (set, get) => ({
      // Default values
      showTranslation: defaultShowEnglishReadingAids, // @ai
      showTransliteration: false,
      showTajweed: false,
      showThemes: false,
      showCommunityReflections: DEFAULT_SHOW_COMMUNITY_REFLECTIONS,
      ...RECITATION_PRACTICE_DEFAULTS, // @ai
      recitationCheckTashkeel: false,
      recitationCheckTajweed: false,
      recitationCancelMayCancel: null,
      recitationEngine: 'v1',
      showWBW: false,
      wbwShowTranslation: defaultShowEnglishReadingAids, // @ai
      wbwShowTransliteration: false,
      readingAidsInOtherLanguages: {},
      arabicFontSize: getActualFontSize(5), // Default: middle of scale
      translationFontSize: getActualFontSize(3),
      transliterationFontSize: getActualFontSize(3),
      arabicTextWeight: 'normal' as MushafArabicTextWeight,
      showAllahNameHighlight: false,
      allahNameHighlightColor: 'gold' as MushafAllahNameHighlightColor,
      arabicFontFamily: 'Uthmani', // Default font
      uthmaniFont: 'v1', // Default to V1
      mushafRenderer: 'dk_v1' as MushafRenderer, // Default to DK V1 (Madani 1405)
      viewMode: 'mushaf' as MushafViewMode,
      scrollDirection: 'horizontal' as MushafScrollDirection,
      pageLayout: 'book' as MushafPageLayout, // Default to book page view
      recentPages: [],
      selectedTranslationId: 'clear-quran',
      wbwTranslationId: DEFAULT_WBW_TRANSLATION_ID, // @ai
      lightThemeId: 'default',
      darkThemeId: 'dark-default',
      rewayah: 'hafs' as RewayahId,
      showRewayahDiffs: true,
      rewayahFallbackFrom: null, // @ai

      // Actions
      // @ai-start
      // The reader's display toggles, each a Quran Foundation action (sync
      // writes these fields with setState, so only a person's tap sends).
      toggleTranslation: () => {
        set(state => ({showTranslation: !state.showTranslation}));
        qfSettingChanged('translation', get().showTranslation);
      },
      toggleTransliteration: () => {
        set(state => ({showTransliteration: !state.showTransliteration}));
        qfSettingChanged('transliteration', get().showTransliteration);
      },
      toggleTajweed: () => {
        set(state => ({showTajweed: !state.showTajweed}));
        qfSettingChanged('tajweed', get().showTajweed);
      },
      // @ai-end
      toggleThemes: () => set(state => ({showThemes: !state.showThemes})),
      // @ai-start
      toggleCommunityReflections: () => {
        set(state => ({
          showCommunityReflections: !state.showCommunityReflections,
        }));
        qfSettingChanged('inline_reflections', get().showCommunityReflections);
      },
      // @ai-end
      toggleRecitationHideText: () =>
        set(state => ({recitationHideText: !state.recitationHideText})),
      toggleRecitationCheckMistakes: () =>
        set(state => ({
          recitationCheckMistakes: !state.recitationCheckMistakes,
        })),
      toggleRecitationCheckTashkeel: () =>
        set(state => ({
          recitationCheckTashkeel: !state.recitationCheckTashkeel,
        })),
      toggleRecitationCheckTajweed: () =>
        set(state => ({
          recitationCheckTajweed: !state.recitationCheckTajweed,
        })),
      toggleRecitationMistakeHaptics: () =>
        set(state => ({
          recitationMistakeHaptics: !state.recitationMistakeHaptics,
        })),
      setRecitationCancelMayCancel: (choice: CancelMayCancel) =>
        set({recitationCancelMayCancel: choice}),
      setRecitationEngine: (choice: EngineChoice) =>
        set({recitationEngine: choice}),
      // @ai-start
      toggleWBW: () => {
        set(state => ({showWBW: !state.showWBW}));
        qfSettingChanged('word_by_word', get().showWBW);
      },
      // @ai-end
      toggleWBWTranslation: () =>
        set(state => ({wbwShowTranslation: !state.wbwShowTranslation})),
      toggleWBWTransliteration: () =>
        set(state => ({wbwShowTransliteration: !state.wbwShowTransliteration})),
      toggleAllahNameHighlight: () =>
        set(state => ({showAllahNameHighlight: !state.showAllahNameHighlight})),
      setArabicFontSize: (size: number) => set({arabicFontSize: size}),
      setTranslationFontSize: (size: number) =>
        set({translationFontSize: size}),
      setTransliterationFontSize: (size: number) =>
        set({transliterationFontSize: size}),
      setArabicTextWeight: (weight: MushafArabicTextWeight) =>
        set({arabicTextWeight: weight}),
      setAllahNameHighlightColor: (color: MushafAllahNameHighlightColor) =>
        set({allahNameHighlightColor: color}),
      setArabicFontFamily: (font: 'Uthmani') => set({arabicFontFamily: font}),
      setUthmaniFont: (font: 'v1' | 'v2') => set({uthmaniFont: font}),
      // @ai-start
      setMushafRenderer: (renderer: MushafRenderer) =>
        set(state => {
          // IndoPak cannot draw non-Hafs text, and the rewayah is never
          // changed from here: the DigitalKhatt data service would keep the
          // old rewayah's words under a Hafs label. The settings UI disables
          // IndoPak for another rewayah; this keeps the pair valid for any
          // other caller.
          if (renderer === 'dk_indopak' && state.rewayah !== 'hafs') {
            return state;
          }
          return {
            mushafRenderer: renderer,
            arabicFontFamily: 'Uthmani',
            uthmaniFont: uthmaniFontForRenderer(renderer),
            // A font that cannot draw the saved rewayah (IndoPak) ends a
            // startup fallback: Hafs becomes the saved choice, so the
            // persisted pair stays valid.
            rewayahFallbackFrom:
              state.rewayahFallbackFrom &&
              isRendererCompatibleWithRewayah(
                renderer,
                state.rewayahFallbackFrom,
              )
                ? state.rewayahFallbackFrom
                : null,
          };
        }),
      // @ai-end
      setPageLayout: (layout: MushafPageLayout) => set({pageLayout: layout}),
      // @ai-start
      setViewMode: (mode: MushafViewMode) => {
        const changed = get().viewMode !== mode;
        set({viewMode: mode});
        if (changed)
          qfAction('mushaf_view_changed', {
            reading_mode: mode === 'list' ? 'verse-by-verse' : 'arabic',
          });
      },
      // @ai-end
      setScrollDirection: (direction: MushafScrollDirection) =>
        set({scrollDirection: direction}),
      // @ai-start
      updateActiveChain: (
        surahId: number,
        page: number,
        edition: PageEdition = 'madani',
      ) =>
        set(state => {
          const updated = [...state.recentPages];
          const head = recentEntry(surahId, page, edition);
          if (updated.length === 0) {
            updated.push(head);
          } else {
            updated[0] = head;
          }
          return {recentPages: updated};
        }),
      startNewChain: (
        surahId: number,
        page: number,
        edition: PageEdition = 'madani',
      ) =>
        set(state => {
          // A jump to the page the active chain is already on is not a new
          // place: it used to add a second chip for the same page (jump to
          // a verse on the page you are reading, or to the surah that
          // starts on it). An entry of the other page edition is compared
          // by its page converted to `edition`.
          const at = state.recentPages.findIndex(
            read => recentReadPageIn(read, edition) === page,
          );
          if (at === 0) return state;
          // An older chain on that very page comes back to the front
          // instead of getting an identical chip beside it.
          const others =
            at > 0
              ? state.recentPages.filter((_, index) => index !== at)
              : state.recentPages;
          const head = recentEntry(surahId, page, edition);
          return {recentPages: [head, ...others].slice(0, 10)};
        }),
      // @ai-end
      resumeChain: (index: number) =>
        set(state => {
          if (index <= 0 || index >= state.recentPages.length) return state;
          const updated = [...state.recentPages];
          const [entry] = updated.splice(index, 1);
          updated.unshift({...entry, timestamp: Date.now()});
          return {recentPages: updated};
        }),
      clearRecentPages: () => set({recentPages: []}),
      setSelectedTranslationId: (id: string) =>
        set({selectedTranslationId: id}),
      setWbwTranslationId: (id: string) => set({wbwTranslationId: id}), // @ai
      setReadingTheme: (themeId: string) =>
        set(state => {
          const rt = getReadingThemeById(themeId);
          if (!rt) return state;
          return rt.mode === 'light'
            ? {lightThemeId: themeId}
            : {darkThemeId: themeId};
        }),
      // @ai-start
      setRewayah: (rewayah: RewayahId) =>
        set(state => {
          // Showing a non-Hafs rewayah ends a startup fallback (the text on
          // screen is a rewayah the reader chose again); showing Hafs is
          // what the fallback itself does, so it leaves it in place.
          const fallback =
            rewayah === 'hafs' ? {} : {rewayahFallbackFrom: null};
          // Callers switch the DigitalKhatt data service before writing the
          // store, so the rewayah is always accepted here and the renderer
          // follows it (see REWAYAH_FALLBACK_RENDERER).
          if (!isRendererCompatibleWithRewayah(state.mushafRenderer, rewayah)) {
            return {
              rewayah,
              mushafRenderer: REWAYAH_FALLBACK_RENDERER,
              uthmaniFont: uthmaniFontForRenderer(REWAYAH_FALLBACK_RENDERER),
              ...fallback,
            };
          }
          return {rewayah, ...fallback};
        }),
      // @ai-end
      toggleRewayahDiffs: () =>
        set(state => ({showRewayahDiffs: !state.showRewayahDiffs})),
      // @ai-start
      startRewayahFallback: (from: RewayahId) =>
        set(state =>
          // A Hafs failure has nothing to fall back to, so it is never a
          // fallback. The data service calls this from its Hafs commit, so
          // labels and the notice name the Hafs on screen in the same
          // update.
          from === 'hafs'
            ? state
            : {rewayah: 'hafs', rewayahFallbackFrom: from},
        ),
      clearRewayahFallback: () => set({rewayahFallbackFrom: null}),
      // @ai-end
    }),
    {
      name: 'mushaf-settings',
      storage: persistStorage(), // @ai
      version: 23,
      // @ai-start
      // A startup fallback lasts one session: persist the reader's saved
      // rewayah rather than the Hafs shown in its place, and never the
      // fallback marker itself.
      partialize: (state): PersistedMushafSettings => {
        const {rewayahFallbackFrom, ...rest} = state;
        const persisted = readingAids.toPersisted(rest);
        return rewayahFallbackFrom
          ? {...persisted, rewayah: rewayahFallbackFrom}
          : persisted;
      },
      // @ai-end
      // The reading aids load from what this session's UI language saved.
      merge: (persisted, current) => readingAids.merge(persisted, current),
      migrate: (persistedState: unknown, version: number) => {
        const state: Record<string, unknown> =
          typeof persistedState === 'object' && persistedState !== null
            ? (persistedState as Record<string, unknown>)
            : {};
        if (version === 0) {
          // Migrate 'QPC' -> 'Uthmani'
          if (state.arabicFontFamily === 'QPC') {
            state.arabicFontFamily = 'Uthmani';
          }
        }
        if (version < 2) {
          state.uthmaniFont = 'v2';
        }
        if (version < 3) {
          // Derive mushafRenderer from legacy fields
          if (state.uthmaniFont === 'v1') {
            state.mushafRenderer = 'dk_v1';
          } else {
            state.mushafRenderer = 'dk_v2';
          }
          // Migrate any old Indopak users to Uthmani
          if (state.arabicFontFamily === 'Indopak') {
            state.arabicFontFamily = 'Uthmani';
          }
        }
        if (version < 4) {
          state.recentPages = [];
        }
        if (version < 5) {
          // lastScreenWasMushaf & lastReadPage moved to MMKV — drop stale keys
          delete state.lastScreenWasMushaf;
          delete state.lastReadPage;
        }
        if (version < 6) {
          // The retired bundled Saheeh; version 20 below moves it on.
          state.selectedTranslationId = 'saheeh';
        }
        if (version < 7) {
          state.viewMode = 'mushaf';
        }
        if (version < 8) {
          // Word by Word's meanings and transliteration stay unsaved, so
          // each UI language starts them from its own default (version 22).
          state.showWBW = false;
        }
        if (version < 9) {
          // Migrate viewMode: 'reading' → 'list', add scrollDirection
          if (state.viewMode === 'reading') {
            state.viewMode = 'list';
          }
          state.scrollDirection = 'horizontal';
        }
        if (version < 10) {
          state.showThemes = false;
        }
        if (version < 11) {
          state.lightThemeId = 'default';
          state.darkThemeId = 'dark-default';
        }
        if (version < 12) {
          state.rewayah = 'hafs';
          state.showRewayahDiffs = true;
        }
        if (
          version < 13 ||
          !['normal', 'medium', 'bold'].includes(
            state.arabicTextWeight as string,
          )
        ) {
          state.arabicTextWeight = 'normal';
        }
        if (version < 14) {
          state.showAllahNameHighlight = false;
          state.allahNameHighlightColor = 'gold';
        }
        if (version < 15) {
          state.rewayah = migratePersistedId(
            typeof state.rewayah === 'string' ? state.rewayah : 'hafs',
          );
        }
        if (version < 16 && state.mushafRenderer === 'qcf_v2') {
          state.showTajweed = false;
          state.rewayah = 'hafs';
          state.showRewayahDiffs = false;
        }
        if (version < 17) {
          // RFC-018 — new opt-in inline community reflections, default off.
          state.showCommunityReflections = false;
        }
        // @ai-start
        if (
          version < 18 &&
          state.mushafRenderer === 'dk_indopak' &&
          typeof state.rewayah === 'string' &&
          state.rewayah !== 'hafs'
        ) {
          // IndoPak + a non-Hafs rewayah drew thousands of fallback glyphs.
          // Keep the rewayah the reader chose (the text is what matters; the
          // data service loads it from this value at startup) and move only
          // the font.
          state.mushafRenderer = REWAYAH_FALLBACK_RENDERER;
          state.uthmaniFont = uthmaniFontForRenderer(REWAYAH_FALLBACK_RENDERER);
        }
        // @ai-end
        // @ai-start
        if (version < 19 && state.mushafRenderer === 'qcf_v2') {
          state.showTajweed = true;
        }
        // @ai-end
        if (version < 20) {
          // Recitation follow-along: the mic is always on (the old toggle
          // is dropped) and hide text starts off.
          delete state.showRecitationTracking;
          state.recitationHideText = false;
        }
        // @ai-start
        if (version < 21 && state.mushafRenderer === 'qcf_v2') {
          // Mushaf 1440 no longer pins Hafs: 'Show differences' was forced
          // off under it, not chosen, so it returns to its default.
          state.showRewayahDiffs = true;
        }
        // @ai-end
        if (version < 22) {
          // One value of each reading aid served every UI language, so an
          // install that had them on in English showed English beside the
          // Arabic text once it ran in Arabic. Each language keeps its own
          // now: the saved values become English's, and in Arabic every
          // English reading aid starts off.
          readingAids.moveSingleValuesToEnglish(state);
        }
        if (version < 23 && typeof state.selectedTranslationId === 'string') {
          // Translations moved to QF ids and the bundled Saheeh retired (spec
          // 4.7): "saheeh" becomes QF 20 (the engine installs it) and an
          // AlQuranCloud id its QF id, or Clear Quran for a fork. Runs at
          // hydration, before content sync; a lost write keeps the old
          // version, so it runs again. Version 23, not 20: develop took 20 to
          // 22 for recitation and reading aids while this was on the QF
          // branch, and the remap is idempotent, so pre-live installs that
          // already ran it at 20 are unchanged.
          state.selectedTranslationId = currentTranslationSelection(
            state.selectedTranslationId,
          );
        }
        return state as unknown as PersistedMushafSettings;
      },
    },
  ),
);
