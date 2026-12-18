// @ai-generated
import {shownFlags} from '@/services/recitation/flags';
import type {TakeRecord} from '@/services/recitation/take';
import type {RecitationSummary} from '@/store/recitationTrackingStore';

/** A logged take as the after-take summary sheet shows it. */
export function summaryOfTake(
  take: TakeRecord,
  dismissed: ReadonlySet<string>,
): RecitationSummary {
  const marks = (take.words ?? []).flatMap(w =>
    (w.result === 'mistake' || w.result === 'corrected') && w.kind
      ? [
          {
            surah: w.surah,
            ayah: w.ayah,
            word: w.word,
            kind: w.kind,
            status: w.result,
          } as const,
        ]
      : [],
  );
  return {
    takeId: take.id,
    startedAt: take.startedAt,
    endedAt: take.endedAt,
    ayat: take.ayat.map(({surah, ayah}) => ({surah, ayah})),
    flags: shownFlags(take.flags, dismissed),
    marks,
  };
}
