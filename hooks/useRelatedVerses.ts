// @ai-generated
import {useEffect, useState} from 'react';
import {managedKinds} from '@/services/content/contentScope';
import {
  getRelatedVerses,
  hasRelatedVerses,
  onRelatedVersesChange,
  type RelatedVerses,
} from '@/services/content/relatedVersesInstaller';

/**
 * What `read` finds for a verse in the installed copy, read again when that
 * copy changes. Undefined until read, and for no verse. Reading never starts
 * an install: Content Sync installs related verses by itself.
 */
function useInstalled<T>(
  verseKey: string | null,
  read: (verseKey: string) => Promise<T>,
  none: T,
): T | undefined {
  const [found, setFound] = useState<{verseKey: string; value: T}>();
  useEffect(() => {
    if (!verseKey || !managedKinds().includes('related_verses')) return;
    let generation = 0;
    function refresh(key: string) {
      const request = ++generation;
      read(key)
        .catch(() => none)
        .then(value => {
          if (generation === request) setFound({verseKey: key, value});
        });
    }
    const unsubscribe = onRelatedVersesChange(() => refresh(verseKey));
    refresh(verseKey);
    return () => {
      generation++;
      unsubscribe();
    };
  }, [verseKey, read, none]);
  return found && found.verseKey === verseKey ? found.value : undefined;
}

/** Whether the verse (a Hafs key) has related verses on this device. */
export function useHasRelatedVerses(verseKey: string | null): boolean {
  return useInstalled(verseKey, hasRelatedVerses, false) ?? false;
}

const NONE: RelatedVerses = {topics: [], sources: []};
const readRelatedVerses = (verseKey: string) => getRelatedVerses(verseKey);

/** The verse's related verses, undefined while they are read. */
export function useRelatedVerses(verseKey: string): RelatedVerses | undefined {
  return useInstalled(verseKey, readRelatedVerses, NONE);
}
