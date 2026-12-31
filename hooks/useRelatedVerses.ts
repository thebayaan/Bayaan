// @ai-generated
import {
  getRelatedVerses,
  hasRelatedVerses,
  onRelatedVersesChange,
  type RelatedVerses,
} from '@/services/content/relatedVersesInstaller';
import {useInstalledContent, type InstalledReader} from './useInstalledContent';

const HAS_RELATED: InstalledReader<boolean> = {
  kinds: ['related_verses'],
  onChange: onRelatedVersesChange,
  read: hasRelatedVerses,
  none: false,
};

const RELATED: InstalledReader<RelatedVerses> = {
  kinds: ['related_verses'],
  onChange: onRelatedVersesChange,
  read: verseKey => getRelatedVerses(verseKey),
  none: {topics: [], sources: []},
};

/** Whether the verse (a Hafs key) has related verses on this device. */
export function useHasRelatedVerses(verseKey: string | null): boolean {
  return useInstalledContent(HAS_RELATED, verseKey) ?? false;
}

/** The verse's related verses, undefined while they are read. */
export function useRelatedVerses(verseKey: string): RelatedVerses | undefined {
  return useInstalledContent(RELATED, verseKey);
}
