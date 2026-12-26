// @ai-generated
import type {useRouter} from 'expo-router';
import i18n from '@/i18n';
import {useHifzStore} from '@/store/hifzStore';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {showToast} from '@/utils/toastUtils';
import {quranIndex} from './quranIndex';
import type {AyahRef} from './types';

/**
 * Opens the Mushaf to recite a page from memory: the text is hidden, and the
 * reader taps the mic to start following.
 * @param page - A Madani page
 * @param from - The ayah to recite from, when not the page's first. The page
 *   of another edition that holds it opens.
 */
export function openPageFromMemory(
  router: ReturnType<typeof useRouter>,
  page: number,
  from: AyahRef | undefined = quranIndex().ayatOn(page)[0],
): void {
  const {rewayah, recitationHideText, viewMode} =
    useMushafSettingsStore.getState();
  if (rewayah !== 'hafs') {
    // No mic over another rewayah, so there is nothing to hide the text for.
    showToast(
      i18n.t('home:hifz.hafsOnly.title'),
      i18n.t('home:hifz.hafsOnly.body'),
      'none',
    );
  } else {
    // Kept until the Mushaf closes, a visit cut short by the app included.
    if (!useHifzStore.getState().memoryVisit) {
      useHifzStore.setState({
        memoryVisit: {recitationHideText, viewMode},
      });
    }
    // Only page view hides the text.
    useMushafSettingsStore.setState({
      recitationHideText: true,
      viewMode: 'mushaf',
    });
  }
  router.push({
    pathname: '/mushaf',
    params: {
      page: String(page),
      ...(from ? {surah: String(from.surah), ayah: String(from.ayah)} : {}),
    },
  });
}

/** The Mushaf closed: a visit from memory leaves the settings as it found them. */
export function endMemoryVisit(): void {
  const before = useHifzStore.getState().memoryVisit;
  if (!before) return;
  useHifzStore.setState({memoryVisit: null});
  useMushafSettingsStore.setState(before);
}
