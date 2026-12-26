// @ai-generated
import type {useRouter} from 'expo-router';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';

/**
 * Opens the Mushaf at a page to recite it from memory: the text is hidden,
 * and the reader taps the mic to start following.
 */
export function openPageFromMemory(
  router: ReturnType<typeof useRouter>,
  page: number,
): void {
  useMushafSettingsStore.setState({recitationHideText: true});
  router.push({pathname: '/mushaf', params: {page: String(page)}});
}
