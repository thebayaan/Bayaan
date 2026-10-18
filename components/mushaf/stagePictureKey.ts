// @ai — the picture key of the rotation stage (TECH_DEBT #272).
//
// A turn back to portrait waits until the new page has painted, and the
// snapshot of a phone-landscape page holds only the top lines of the page.
// When the paint is slow (a busy JS thread, a slow device), the cover then
// showed those lines over an empty page. So when a turn leaves portrait, the
// native stage also keeps a snapshot of the whole portrait page. The next
// turn back to portrait puts it under the turn's snapshot, but only when the
// picture key is the same as when the stage took it: the same page, and no
// change in any store that the page renderers read
// (stagePictureSources.ts names them).
import {useEffect, useState} from 'react';

export type PictureSource = (onChange: () => void) => () => void;

type Subscribable<T> = {
  subscribe: (listener: (state: T, prev: T) => void) => () => void;
};

/**
 * True when a field of `state` other than a function or an `ignore` field is
 * not the same as in `prev`. A store `set` that writes the same values still
 * notifies, so this compares the fields.
 */
export function pictureFieldsChanged<T extends object>(
  state: T,
  prev: T,
  ignore: readonly string[] = [],
): boolean {
  return Object.keys(state).some(key => {
    if (ignore.includes(key)) return false;
    const value = (state as Record<string, unknown>)[key];
    if (typeof value === 'function') return false;
    return !Object.is(value, (prev as Record<string, unknown>)[key]);
  });
}

/** A picture source: a store whose fields other than `ignore` change. */
export function pictureFieldsOf<T extends object>(
  store: Subscribable<T>,
  ignore: readonly string[] = [],
): PictureSource {
  return onChange =>
    store.subscribe((state, prev) => {
      if (pictureFieldsChanged(state, prev, ignore)) onChange();
    });
}

/** The number of picture changes since the stage mounted. */
export function usePictureRevision(sources: readonly PictureSource[]): number {
  const [revision, setRevision] = useState(0);
  useEffect(() => {
    const unsubscribes = sources.map(subscribe =>
      subscribe(() => setRevision(r => r + 1)),
    );
    return () => unsubscribes.forEach(unsubscribe => unsubscribe());
  }, [sources]);
  return revision;
}

/**
 * The key of what the stage shows. Only the horizontal Mushaf pager has one:
 * the reflow modes (list, continuous) lay out another picture in each
 * orientation, so no portrait picture can stand in for them.
 */
export function stagePictureKey(
  paged: boolean,
  page: number,
  revision: number,
): string | null {
  return paged ? `page-${page}:rev-${revision}` : null;
}
