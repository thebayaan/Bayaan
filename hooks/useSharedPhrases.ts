// @ai-generated
import {
  getSharedPhrases,
  hasSharedPhrases,
  onMutashabihatChange,
  type SharedPhrases,
} from '@/services/content/mutashabihatInstaller';
import {useInstalledContent, type InstalledReader} from './useInstalledContent';

const HAS_PHRASES: InstalledReader<boolean> = {
  kind: 'mutashabihat',
  onChange: onMutashabihatChange,
  read: hasSharedPhrases,
  none: false,
};

const PHRASES: InstalledReader<SharedPhrases> = {
  kind: 'mutashabihat',
  onChange: onMutashabihatChange,
  read: getSharedPhrases,
  none: {phrases: [], sources: []},
};

/** Whether the verse (a Hafs key) shares a phrase with others, on this device. */
export function useHasSharedPhrases(verseKey: string | null): boolean {
  return useInstalledContent(HAS_PHRASES, verseKey) ?? false;
}

/** The verse's shared phrases, undefined while they are read. */
export function useSharedPhrases(verseKey: string): SharedPhrases | undefined {
  return useInstalledContent(PHRASES, verseKey);
}
