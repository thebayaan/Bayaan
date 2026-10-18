// @ai — the stores that change the picture of a Mushaf page (TECH_DEBT #272;
// see stagePictureKey.ts). main.tsx gives them to the rotation stage.
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {useThemeStore} from '@/store/themeStore';
import {useMushafVerseSelectionStore} from '@/store/mushafVerseSelectionStore';
import {useVerseAnnotationsStore} from '@/store/verseAnnotationsStore';
import {useTajweedStore} from '@/store/tajweedStore';
import {useMushafPlayerStore} from '@/store/mushafPlayerStore';
import {selectPlaybackBandId} from './skia/playbackBand';
import {pictureFieldsOf, type PictureSource} from './stagePictureKey';

/**
 * The reader settings (layout, renderer, rewayah, reading themes, text
 * options), the app theme, the verse selection, the bookmarks and
 * highlights, the tajweed data, and the verse that the player follows.
 * Fields that change with no change to a page are left out: the recent pages
 * (each page view writes them) and the load state of the annotations. A
 * player change that keeps the same verse (a position tick) does not count.
 */
export const PICTURE_SOURCES: readonly PictureSource[] = [
  pictureFieldsOf(useMushafSettingsStore, ['recentPages']),
  pictureFieldsOf(useThemeStore),
  pictureFieldsOf(useMushafVerseSelectionStore),
  pictureFieldsOf(useVerseAnnotationsStore, ['loading', 'loadedSurahs']),
  pictureFieldsOf(useTajweedStore),
  onChange =>
    useMushafPlayerStore.subscribe((state, prev) => {
      if (selectPlaybackBandId(state) !== selectPlaybackBandId(prev)) {
        onChange();
      }
    }),
];
