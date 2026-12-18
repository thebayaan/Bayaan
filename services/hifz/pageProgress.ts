// @ai-generated
import {toShownFlag} from '@/services/recitation/flags';
import type {TakeRecord} from '@/services/recitation/take';
import {pageStrength, type PageTake} from './strength';
import type {PageState, QuranIndex} from './types';

// From the recitation log to page states. Only takes from memory count: a
// memorisation take (text hidden) or a practice take (retry, quiz, trainer).
// Reading along with the text shown is not revision.

export function countsAsRevision(take: TakeRecord): boolean {
  return (
    take.purpose === 'practice' || (take.purpose === 'follow' && take.hidden)
  );
}

/** For each page a take touched, whether it was clean there. */
export function pagesOfTake(
  take: TakeRecord,
  index: QuranIndex,
  dismissed: ReadonlySet<string>,
): Map<number, boolean> {
  const pages = new Map<number, boolean>();
  const touch = (surah: number, ayah: number, clean: boolean) => {
    const page = index.pageOf(surah, ayah);
    if (page === undefined) return;
    pages.set(page, (pages.get(page) ?? true) && clean);
  };
  for (const a of take.ayat) touch(a.surah, a.ayah, true);
  for (const flag of take.flags) {
    const shown = toShownFlag(flag);
    if (shown && !dismissed.has(shown.key)) touch(flag.surah, flag.ayah, false);
  }
  for (const peek of take.peeks) touch(peek.surah, peek.ayah, false);
  for (const word of take.words ?? []) {
    if (word.result === 'mistake') touch(word.surah, word.ayah, false);
  }
  return pages;
}

/** Every page's state, from all of the log's takes. */
export function pageStates(
  takes: readonly TakeRecord[],
  index: QuranIndex,
  dismissed: ReadonlySet<string>,
  now: number,
): Map<number, PageState> {
  const byPage = new Map<number, PageTake[]>();
  for (const take of takes) {
    if (!countsAsRevision(take)) continue;
    for (const [page, clean] of pagesOfTake(take, index, dismissed)) {
      const list = byPage.get(page) ?? [];
      list.push({at: take.startedAt, clean});
      byPage.set(page, list);
    }
  }
  const states = new Map<number, PageState>();
  for (const [page, list] of byPage) states.set(page, pageStrength(list, now));
  return states;
}
