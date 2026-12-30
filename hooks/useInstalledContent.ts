// @ai-generated
import {useEffect, useState} from 'react';
import {managedKinds} from '@/services/content/contentScope';
import type {ContentKind} from '@/types/content';

/** What a screen reads for a verse in the installed copy of one kind. */
export interface InstalledReader<T> {
  kind: ContentKind;
  onChange: (listener: () => void) => () => void;
  read: (verseKey: string) => Promise<T>;
  /** The answer when the copy cannot be read. */
  none: T;
}

/**
 * What `reader` (a constant, not made while rendering) finds for a verse,
 * read again when the installed copy changes. Undefined until read, and for
 * no verse. Reading never starts an install: Content Sync does that by itself.
 */
export function useInstalledContent<T>(
  reader: InstalledReader<T>,
  verseKey: string | null,
): T | undefined {
  const [found, setFound] = useState<{verseKey: string; value: T}>();
  useEffect(() => {
    if (!verseKey || !managedKinds().includes(reader.kind)) return;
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
