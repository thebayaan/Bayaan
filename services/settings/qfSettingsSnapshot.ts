import {useSettings} from '@/hooks/useSettings';
import {getReadingThemeById} from '@/constants/readingThemes';
import {RECITERS} from '@/data/reciterData';
import {
  ALL_REWAYAH_IDS,
  hasTextData,
  type RewayahId,
} from '@/services/rewayah/RewayahIdentity';
import {
  digitalKhattDataService,
  isRewayahSwitchSuperseded,
} from '@/services/mushaf/DigitalKhattDataService';
import {usePlayerStore} from '@/services/player/store/playerStore';
import {currentTranslationSelection} from '@/services/translation/translationRemap';
import {useAdhkarSettingsStore} from '@/store/adhkarSettingsStore';
import {useAmbientStore} from '@/store/ambientStore';
import {useMushafPlayerStore} from '@/store/mushafPlayerStore';
import {
  getActualFontSize,
  getDisplayValue,
  isRendererCompatibleWithRewayah,
  useMushafSettingsStore,
} from '@/store/mushafSettingsStore';
import {useReciterStore} from '@/store/reciterStore';
import {
  isMinuteOfDay,
  reminderPreferences,
  useRemindersStore,
} from '@/store/remindersStore';
import {useTafseerStore} from '@/store/tafseerStore';
import {useThemeStore} from '@/store/themeStore';
import {useTranslationStore} from '@/store/translationStore';
import {BUNDLED_TRANSLATIONS} from '@/types/translation';
import {isWbwTranslationId} from '@/services/wbw/wbwEditions'; // @ai
import {AMBIENT_SOUNDS, type AmbientSoundType} from '@/types/ambient';
import type {
  PreferenceMutation,
  SettingsDocumentKey,
} from './bayaanSettingsApiClient';

export type SettingsDocuments = Record<
  SettingsDocumentKey,
  Record<string, unknown>
>;

const PLAYBACK_RATES = [0.25, 0.5, 0.75, 1, 1.25, 1.5, 1.75, 2];
const MUSHAF_RENDERERS = ['dk_v1', 'dk_v2', 'dk_indopak', 'qcf_v2'];
const VIEW_MODES = ['mushaf', 'list'];
const PAGE_LAYOUTS = ['fullscreen', 'book'];
const SCROLL_DIRECTIONS = ['horizontal', 'vertical'];
const TEXT_WEIGHTS = ['normal', 'medium', 'bold'];
const HIGHLIGHT_COLORS = ['gold', 'emerald', 'blue', 'rose'];

function isObject(value: unknown): value is Record<string, unknown> {
  return Boolean(value) && typeof value === 'object' && !Array.isArray(value);
}

function finiteBetween(
  value: unknown,
  minimum: number,
  maximum: number,
): value is number {
  return (
    typeof value === 'number' &&
    Number.isFinite(value) &&
    value >= minimum &&
    value <= maximum
  );
}

function enumValue<T extends string>(
  value: unknown,
  allowed: readonly T[],
): value is T {
  return typeof value === 'string' && allowed.includes(value as T);
}

function optionalString(value: unknown, max = 255): value is string | null {
  return (
    value === null ||
    (typeof value === 'string' && value.length > 0 && value.length <= max)
  );
}

function safeStringMap(value: unknown): Record<string, string> | undefined {
  if (!isObject(value) || Object.keys(value).length > 200) return undefined;
  const result: Record<string, string> = {};
  for (const [key, item] of Object.entries(value)) {
    if (key.length > 128 || typeof item !== 'string' || item.length > 128)
      return undefined;
    result[key] = item;
  }
  return result;
}

export function captureSettingsDocuments(): SettingsDocuments {
  const theme = useThemeStore.getState();
  const mushaf = useMushafSettingsStore.getState();
  const adhkar = useAdhkarSettingsStore.getState();
  const ambient = useAmbientStore.getState();
  const reciter = useReciterStore.getState();
  const mushafPlayer = useMushafPlayerStore.getState();
  const player = usePlayerStore.getState();
  const settings = useSettings.getState();

  return {
    appearance: {
      themeMode: theme.themeMode,
    },
    mushaf: {
      showTranslation: mushaf.showTranslation,
      showTransliteration: mushaf.showTransliteration,
      showThemes: mushaf.showThemes,
      showWBW: mushaf.showWBW,
      wbwShowTranslation: mushaf.wbwShowTranslation,
      wbwShowTransliteration: mushaf.wbwShowTransliteration,
      pageLayout: mushaf.pageLayout,
      transliterationFontSize: mushaf.transliterationFontSize,
      arabicTextWeight: mushaf.arabicTextWeight,
      showAllahNameHighlight: mushaf.showAllahNameHighlight,
      allahNameHighlightColor: mushaf.allahNameHighlightColor,
      arabicFontFamily: mushaf.arabicFontFamily,
      uthmaniFont: mushaf.uthmaniFont,
      mushafRenderer: mushaf.mushafRenderer,
      viewMode: mushaf.viewMode,
      scrollDirection: mushaf.scrollDirection,
      lightThemeId: mushaf.lightThemeId,
      darkThemeId: mushaf.darkThemeId,
      rewayah: mushaf.rewayah,
      showRewayahDiffs: mushaf.showRewayahDiffs,
      showCommunityReflections: mushaf.showCommunityReflections,
      // Already a current id: the store's persist migration remapped any
      // saved before the switch, and incoming ones are remapped below.
      selectedTranslationId: mushaf.selectedTranslationId,
      // The BFF allowlist takes it (bayaan-backend ships first). @ai
      wbwTranslationId: mushaf.wbwTranslationId, // @ai
      // @ai-start
      // Memorisation practice choices. The recitation history stays on the
      // phone (Settings promises it), and the engine is device state.
      recitationHideText: mushaf.recitationHideText,
      recitationCheckMistakes: mushaf.recitationCheckMistakes,
      recitationMistakeHaptics: mushaf.recitationMistakeHaptics,
      // @ai-end
    },
    audio: {
      defaultReciterId: reciter.defaultReciter.id || null,
      askEveryTime: settings.askEveryTime,
      defaultReciterSelection: settings.defaultReciterSelection,
      reciterPreferences: settings.reciterPreferences,
      mushafRewayatId: mushafPlayer.rewayatId,
      mushafReciterName: mushafPlayer.reciterName,
      // The repeat choice saved in the play options, not the counts of the
      // playback running now (which a verse's one-off Repeat also sets).
      verseRepeatCount: mushafPlayer.savedVerseRepeatCount,
      rangeRepeatCount: mushafPlayer.savedRangeRepeatCount,
      repeatMode: player.settings.repeatMode,
      shuffle: player.settings.shuffle,
      skipSilence: player.settings.skipSilence,
      ambientSound: ambient.currentSound,
      ambientVolume: ambient.volume,
    },
    adhkar: {
      showTranslation: adhkar.showTranslation,
      showTransliteration: adhkar.showTransliteration,
      arabicFontSize: adhkar.arabicFontSize,
      translationFontSize: adhkar.translationFontSize,
      transliterationFontSize: adhkar.transliterationFontSize,
    },
    browsing: {
      browseViewMode: settings.browseViewMode,
      browseSortOption: settings.browseSortOption,
      reciterProfileViewMode: settings.reciterProfileViewMode,
      reciterProfileSortOption: settings.reciterProfileSortOption,
    },
    // Which reminders are on and their local clock times. The notification
    // permission is per device and isn't here.
    reminders: {...reminderPreferences()},
  };
}

export function capturePreferenceMutations(): PreferenceMutation[] {
  const mushaf = useMushafSettingsStore.getState();
  const tafseer = useTafseerStore.getState();
  const mushafPlayer = useMushafPlayerStore.getState();
  const playbackRate = PLAYBACK_RATES.includes(mushafPlayer.rate)
    ? mushafPlayer.rate
    : 1;

  return [
    {
      group: 'quranReaderStyles',
      key: 'quranTextFontScale',
      value: Math.max(1, Math.min(10, getDisplayValue(mushaf.arabicFontSize))),
    },
    {
      group: 'quranReaderStyles',
      key: 'translationFontScale',
      value: Math.max(
        1,
        Math.min(10, getDisplayValue(mushaf.translationFontSize)),
      ),
    },
    {
      group: 'quranReaderStyles',
      key: 'showTajweedRules',
      value: mushaf.showTajweed,
    },
    {
      group: 'tafsirs',
      key: 'selectedTafsirs',
      value: tafseer.selectedTafseerId ? [tafseer.selectedTafseerId] : [],
    },
    {
      group: 'audio',
      key: 'playbackRate',
      value: playbackRate,
    },
  ];
}

export function applyRemotePreferences(
  preferences: Record<string, unknown>,
): void {
  const styles = isObject(preferences.quranReaderStyles)
    ? preferences.quranReaderStyles
    : {};
  const mushafPatch: Record<string, unknown> = {};
  if (
    finiteBetween(styles.quranTextFontScale, 1, 10) &&
    Number.isInteger(styles.quranTextFontScale)
  ) {
    mushafPatch.arabicFontSize = getActualFontSize(styles.quranTextFontScale);
  }
  if (
    finiteBetween(styles.translationFontScale, 1, 10) &&
    Number.isInteger(styles.translationFontScale)
  ) {
    mushafPatch.translationFontSize = getActualFontSize(
      styles.translationFontScale,
    );
  }
  if (typeof styles.showTajweedRules === 'boolean') {
    // Mushaf 1440 draws Tajweed too, so the preference applies as it is.
    mushafPatch.showTajweed = styles.showTajweedRules;
  }

  if (Object.keys(mushafPatch).length > 0) {
    useMushafSettingsStore.setState(mushafPatch);
  }

  const tafsirs = isObject(preferences.tafsirs) ? preferences.tafsirs : {};
  if (
    Array.isArray(tafsirs.selectedTafsirs) &&
    tafsirs.selectedTafsirs.length <= 10 &&
    tafsirs.selectedTafsirs.every(item => typeof item === 'string')
  ) {
    useTafseerStore.setState({
      selectedTafseerId: tafsirs.selectedTafsirs[0] ?? null,
    });
  }

  const audio = isObject(preferences.audio) ? preferences.audio : {};
  if (
    typeof audio.playbackRate === 'number' &&
    PLAYBACK_RATES.includes(audio.playbackRate)
  ) {
    useMushafPlayerStore.getState().setRate(audio.playbackRate);
  }
}

export function sanitizeRemoteDocument(
  key: SettingsDocumentKey,
  value: Record<string, unknown>,
): Record<string, unknown> {
  const result: Record<string, unknown> = {};
  const boolean = (name: string) => {
    if (typeof value[name] === 'boolean') result[name] = value[name];
  };
  const number = (name: string, min: number, max: number) => {
    if (finiteBetween(value[name], min, max)) result[name] = value[name];
  };
  const enumeration = (name: string, allowed: readonly string[]) => {
    if (enumValue(value[name], allowed)) result[name] = value[name];
  };

  if (key === 'appearance') {
    enumeration('themeMode', ['system', 'light', 'dark']);
  } else if (key === 'mushaf') {
    [
      'showTranslation',
      'showTransliteration',
      'showThemes',
      'showWBW',
      'wbwShowTranslation',
      'wbwShowTransliteration',
      'showAllahNameHighlight',
      'showRewayahDiffs',
      'showCommunityReflections',
      'recitationHideText', // @ai
      'recitationCheckMistakes', // @ai
      'recitationMistakeHaptics', // @ai
    ].forEach(boolean);
    enumeration('pageLayout', PAGE_LAYOUTS);
    number('transliterationFontSize', 10, 46);
    enumeration('arabicTextWeight', TEXT_WEIGHTS);
    enumeration('allahNameHighlightColor', HIGHLIGHT_COLORS);
    enumeration('arabicFontFamily', ['Uthmani']);
    enumeration('uthmaniFont', ['v1', 'v2']);
    enumeration('mushafRenderer', MUSHAF_RENDERERS);
    enumeration('viewMode', VIEW_MODES);
    enumeration('scrollDirection', SCROLL_DIRECTIONS);
    if (
      typeof value.lightThemeId === 'string' &&
      getReadingThemeById(value.lightThemeId)?.mode === 'light'
    ) {
      result.lightThemeId = value.lightThemeId;
    }
    if (
      typeof value.darkThemeId === 'string' &&
      getReadingThemeById(value.darkThemeId)?.mode === 'dark'
    ) {
      result.darkThemeId = value.darkThemeId;
    }
    // Taxonomy identity is broader than this build's actual text capability.
    // Omit unsupported cloud readings from the projection, not the raw record.
    if (
      enumValue(value.rewayah, ALL_REWAYAH_IDS) &&
      hasTextData(value.rewayah)
    ) {
      result.rewayah = value.rewayah;
    }
    if (
      typeof value.selectedTranslationId === 'string' &&
      value.selectedTranslationId.length > 0 &&
      value.selectedTranslationId.length <= 255
    ) {
      // A device that has not migrated may still send an AlQuranCloud id or
      // "saheeh": project it to the id this device uses.
      result.selectedTranslationId = currentTranslationSelection(
        value.selectedTranslationId,
      );
    }
    // Kept even when this device has no copy: content sync installs the
    // chosen edition, and the bundled English shows until then. @ai
    if (isWbwTranslationId(value.wbwTranslationId))
      result.wbwTranslationId = value.wbwTranslationId; // @ai
  } else if (key === 'audio') {
    if (optionalString(value.defaultReciterId, 128))
      result.defaultReciterId = value.defaultReciterId;
    boolean('askEveryTime');
    if (optionalString(value.defaultReciterSelection, 128)) {
      result.defaultReciterSelection = value.defaultReciterSelection;
    }
    const reciterPreferences = safeStringMap(value.reciterPreferences);
    if (reciterPreferences) result.reciterPreferences = reciterPreferences;
    if (optionalString(value.mushafRewayatId, 128))
      result.mushafRewayatId = value.mushafRewayatId;
    if (optionalString(value.mushafReciterName, 255))
      result.mushafReciterName = value.mushafReciterName;
    number('verseRepeatCount', 0, 100);
    number('rangeRepeatCount', 0, 100);
    enumeration('repeatMode', ['none', 'queue', 'track']);
    boolean('shuffle');
    boolean('skipSilence');
    if (
      value.ambientSound === null ||
      (typeof value.ambientSound === 'string' &&
        value.ambientSound in AMBIENT_SOUNDS)
    ) {
      result.ambientSound = value.ambientSound;
    }
    number('ambientVolume', 0, 1);
  } else if (key === 'adhkar') {
    boolean('showTranslation');
    boolean('showTransliteration');
    number('arabicFontSize', 10, 46);
    number('translationFontSize', 10, 46);
    number('transliterationFontSize', 10, 46);
  } else if (key === 'reminders') {
    boolean('dailyEnabled');
    boolean('kahfEnabled');
    if (isMinuteOfDay(value.dailyMinutes))
      result.dailyMinutes = value.dailyMinutes;
    if (isMinuteOfDay(value.kahfMinutes))
      result.kahfMinutes = value.kahfMinutes;
  } else {
    enumeration('browseViewMode', ['card', 'list']);
    enumeration('browseSortOption', ['asc', 'desc', 'revelation']);
    enumeration('reciterProfileViewMode', ['card', 'list']);
    enumeration('reciterProfileSortOption', ['asc', 'desc', 'revelation']);
  }
  return result;
}

export async function applySettingsDocuments(
  documents: Partial<SettingsDocuments>,
  isCurrent: () => boolean = () => true,
): Promise<SettingsDocuments> {
  const mushafPatch = documents.mushaf
    ? sanitizeRemoteDocument('mushaf', documents.mushaf)
    : undefined;
  const checkCurrent = () => {
    if (!isCurrent()) throw new Error('Settings application superseded');
  };
  checkCurrent();
  if (mushafPatch) {
    const state = useMushafSettingsStore.getState();
    const rewayah = (mushafPatch.rewayah ?? state.rewayah) as RewayahId;
    if (
      rewayah !== state.rewayah ||
      rewayah !== digitalKhattDataService.rewayah ||
      !digitalKhattDataService.initialized
    ) {
      const original = state.rewayah;
      // The cache commit itself moves the store to the rewayah it serves
      // (setRewayah), and a renderer that can't draw it to the Madani
      // fallback. Those steps are expected; any other change is a manual edit.
      const committed: Record<string, unknown> = {rewayah: original};
      if (!isRendererCompatibleWithRewayah(state.mushafRenderer, rewayah)) {
        committed.mushafRenderer = state.mushafRenderer;
        committed.uthmaniFont = state.uthmaniFont;
      }
      const snapshot = () => {
        const docs = captureSettingsDocuments();
        const mushaf =
          docs.mushaf.rewayah === rewayah
            ? {...docs.mushaf, ...committed}
            : docs.mushaf;
        return JSON.stringify([
          {...docs, mushaf},
          capturePreferenceMutations(),
        ]);
      };
      const before = snapshot();
      const stillCurrent = () => isCurrent() && before === snapshot();
      // No document is published until the cache is usable. The guard also
      // protects manual edits made while remote store notifications are muted.
      try {
        await digitalKhattDataService.switchRewayah(rewayah);
      } catch (error) {
        // A newer manual switch overtook this one and keeps its own cache.
        if (isRewayahSwitchSuperseded(error)) {
          throw new Error('Settings application superseded');
        }
        throw error;
      }
      if (!stillCurrent()) {
        // An account/manual edit can invalidate the tiny gap between the
        // service's guarded cache commit and this promise continuation. Restore
        // the reading shown before this application, unless a queued manual
        // switch supersedes it in turn. Never publish this obsolete document.
        const selected = useMushafSettingsStore.getState().rewayah;
        await digitalKhattDataService
          .switchRewayah(selected === rewayah ? original : selected)
          .catch(() => undefined);
        throw new Error('Settings application superseded');
      }
    }
  }
  checkCurrent();
  if (documents.appearance) {
    const patch = sanitizeRemoteDocument('appearance', documents.appearance);
    if (typeof patch.themeMode === 'string') {
      useThemeStore.getState().setThemeMode(patch.themeMode as never);
    }
  }
  if (documents.mushaf) {
    const patch = mushafPatch!;
    // The store's own setters keep the pair valid, as in the reader's
    // settings: the rewayah wins, and a renderer that can't draw it (IndoPak
    // draws Hafs only) moves to the Madani fallback.
    if (typeof patch.rewayah === 'string') {
      useMushafSettingsStore.getState().setRewayah(patch.rewayah as RewayahId);
    }
    if (typeof patch.mushafRenderer === 'string') {
      useMushafSettingsStore
        .getState()
        .setMushafRenderer(patch.mushafRenderer as never);
      delete patch.mushafRenderer;
    }
    const translationId = patch.selectedTranslationId;
    if (
      typeof translationId === 'string' &&
      !Object.hasOwn(BUNDLED_TRANSLATIONS, translationId) &&
      !useTranslationStore
        .getState()
        .downloadedMeta.some(edition => edition.identifier === translationId)
    ) {
      // Downloads are device-local. Keep the usable local selection without
      // changing raw cloud identity; the coordinator records this projection
      // as baseline, so a fallback is not uploaded as a user preference edit.
      delete patch.selectedTranslationId;
    }
    useMushafSettingsStore.setState(patch);
  }
  if (documents.audio) {
    const patch = sanitizeRemoteDocument('audio', documents.audio);
    const defaultReciterId = patch.defaultReciterId;
    if (typeof defaultReciterId === 'string') {
      const reciter = RECITERS.find(item => item.id === defaultReciterId);
      if (reciter) useReciterStore.getState().setDefaultReciter(reciter);
    }
    useSettings.setState({
      ...(typeof patch.askEveryTime === 'boolean'
        ? {askEveryTime: patch.askEveryTime}
        : {}),
      ...(optionalString(patch.defaultReciterSelection, 128)
        ? {defaultReciterSelection: patch.defaultReciterSelection}
        : {}),
      ...(isObject(patch.reciterPreferences)
        ? {
            reciterPreferences: patch.reciterPreferences as Record<
              string,
              string
            >,
          }
        : {}),
    });
    useMushafPlayerStore.setState({
      ...(optionalString(patch.mushafRewayatId, 128)
        ? {rewayatId: patch.mushafRewayatId}
        : {}),
      ...(optionalString(patch.mushafReciterName, 255)
        ? {reciterName: patch.mushafReciterName}
        : {}),
      ...(typeof patch.verseRepeatCount === 'number'
        ? {savedVerseRepeatCount: patch.verseRepeatCount}
        : {}),
      ...(typeof patch.rangeRepeatCount === 'number'
        ? {savedRangeRepeatCount: patch.rangeRepeatCount}
        : {}),
    });
    const currentPlayer = usePlayerStore.getState();
    usePlayerStore.setState({
      settings: {
        ...currentPlayer.settings,
        ...(typeof patch.repeatMode === 'string'
          ? {repeatMode: patch.repeatMode as never}
          : {}),
        ...(typeof patch.shuffle === 'boolean' ? {shuffle: patch.shuffle} : {}),
        ...(typeof patch.skipSilence === 'boolean'
          ? {skipSilence: patch.skipSilence}
          : {}),
      },
    });
    const ambient = useAmbientStore.getState();
    if (typeof patch.ambientVolume === 'number') {
      ambient.setVolume(patch.ambientVolume);
    }
    if (patch.ambientSound === null) {
      if (ambient.isEnabled) ambient.setEnabled(false);
      useAmbientStore.setState({currentSound: null});
    } else if (
      typeof patch.ambientSound === 'string' &&
      patch.ambientSound !== ambient.currentSound
    ) {
      if (ambient.isEnabled) {
        ambient.setSound(patch.ambientSound as AmbientSoundType);
      } else {
        // Syncing a preference must not start ambient playback on an idle
        // device. The next explicit enable action loads the selected sound.
        useAmbientStore.setState({
          currentSound: patch.ambientSound as AmbientSoundType,
        });
      }
    }
  }
  if (documents.adhkar) {
    useAdhkarSettingsStore.setState(
      sanitizeRemoteDocument('adhkar', documents.adhkar),
    );
  }
  if (documents.browsing) {
    useSettings.setState(
      sanitizeRemoteDocument('browsing', documents.browsing),
    );
  }
  if (documents.reminders) {
    // Scheduling follows the store (ReminderNotificationsBridge), and never
    // asks for permission: Settings shows how to allow notifications here.
    useRemindersStore.setState(
      sanitizeRemoteDocument('reminders', documents.reminders),
    );
  }
  // Return the exact applied projection, before a caller's await can yield
  // to another manual edit. Such edits must not become cloud baselines.
  return captureSettingsDocuments();
}
