// @ai-generated
import {useEffect, useState} from 'react';
import {managedKinds} from '@/services/content/contentScope';
import type {ContentKind} from '@/types/content';

/** What a screen reads for a verse in the installed copies of its kinds. */
export interface InstalledReader<T> {
  /** The kinds it reads; one that Content Sync manages is enough to read. */
  kinds: readonly ContentKind[];
  onChange: (listener: () => void) => () => void;
  read: (verseKey: string) => Promise<T>;
  /** The answer when the copies cannot be read. */
  none: T;
}

/**
 * What `reader` (a constant, not made while rendering) finds for a verse,
 * read again when an installed copy changes. Undefined until read, and for
 * no verse. Reading never starts an install: Content Sync does that by itself.
 */
export function useInstalledContent<T>(
  reader: InstalledReader<T>,
  verseKey: string | null,
): T | undefined {
  const [found, setFound] = useState<{verseKey: string; value: T}>();
  useEffect(() => {
    const managed = managedKinds();
    if (!verseKey || !reader.kinds.some(kind => managed.includes(kind))) return;
    let generation = 0;
    function refresh(key: string) {
      const request = ++generation;
      reader
        .read(key)
        .catch(() => reader.none)
        .then(value => {
          if (generation === request) setFound({verseKey: key, value});
        });
    }
    const unsubscribe = reader.onChange(() => refresh(verseKey));
    refresh(verseKey);
    return () => {
      generation++;
      unsubscribe();
    };
  }, [verseKey, reader]);
  return found && found.verseKey === verseKey ? found.value : undefined;
}
