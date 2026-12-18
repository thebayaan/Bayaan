import {useMemo, useRef} from 'react';
import type {DKLine} from '@/services/mushaf/DigitalKhattDataService';
import {digitalKhattDataService} from '@/services/mushaf/DigitalKhattDataService';
import {getLineWordSpans} from '@/services/mushaf/lineWordSpans';
import type {MarkKind} from '@/services/recitation/wordMarks';
import {useRecitationTrackingStore} from '@/store/recitationTrackingStore';
import {dkWordPosition} from './recitedWord';

type LineColorMap = Map<number, string> | null;

const FIELD_SEPARATOR = '|';
const KEY_SEPARATOR = ',';

/** The colour of a word marked as a memorization mistake while reciting. */
export function mistakeColor(isDarkMode: boolean): string {
  return isDarkMode ? '#FF6B6B' : '#D32F2F';
}

/** The colour of a word marked with a Tashkeel (Beta) note while reciting. */
export function tashkeelColor(isDarkMode: boolean): string {
  return isDarkMode ? '#FBBF24' : '#B45309';
}

/** The colour of a word marked with a Tajweed (Alpha) note while reciting. */
export function tajweedColor(isDarkMode: boolean): string {
  return isDarkMode ? '#60A5FA' : '#1D4ED8';
}

/** Resolves the mushaf ink / underline colour for a given recitation mark kind. */
export function markColorForKind(kind: MarkKind, isDarkMode: boolean): string {
  if (kind === 'tashkeel') return tashkeelColor(isDarkMode);
  if (kind === 'tajweed') return tajweedColor(isDarkMode);
  return mistakeColor(isDarkMode);
}

/**
 * Live mistakes on a Digital Khatt page: the letters of each word marked as
 * a mistake are drawn in its mark colour (red for memorization, amber for
 * Tashkeel Beta, blue for Tajweed Alpha), through SkiaLine's per-character
 * colours, during the take and after it until the next one. Applied over
 * `base` (hidden text, Allah-name colours), so a missed word shows even while
 * the text is hidden. Lines without a mistake keep their map. An added mark
 * colours no letters: both words around it were read correctly.
 */
export function useRecitationMarkColors(
  pageLines: readonly DKLine[],
  base: readonly LineColorMap[] | null,
  isDarkMode: boolean,
): readonly LineColorMap[] | null {
  // Comparable id of the mistakes; '' when there are none. Marks stay after
  // the take ends, until the next one.
  const mistakesId = useRecitationTrackingStore(s =>
    s.marks
      .filter(m => m.status === 'mistake' && m.kind !== 'added')
      .map(m =>
        [`${m.surah}:${m.ayah}`, m.word, m.totalWords, m.kind].join(
          FIELD_SEPARATOR,
        ),
      )
      .join(KEY_SEPARATOR),
  );
  const cache = useRef(new Map<number, {sig: string; map: LineColorMap}>());
  const cachedBase = useRef(base);

  return useMemo(() => {
    if (!mistakesId) {
      cache.current.clear();
      return base;
    }
    if (cachedBase.current !== base) {
      cache.current.clear();
      cachedBase.current = base;
    }
    // Digital Khatt word positions -> colour, per verse.
    const wanted = new Map<string, Map<number, string>>();
    for (const entry of mistakesId.split(KEY_SEPARATOR)) {
      const [verseKey, word, total, kind] = entry.split(FIELD_SEPARATOR);
      const position = dkWordPosition(
        digitalKhattDataService.getVerseWords(verseKey),
        Number(word),
        Number(total),
      );
      if (position === null) continue;
      const map = wanted.get(verseKey) ?? new Map<number, string>();
      map.set(position, markColorForKind(kind as MarkKind, isDarkMode));
      wanted.set(verseKey, map);
    }
    const out: LineColorMap[] = [];
    for (let lineIndex = 0; lineIndex < pageLines.length; lineIndex++) {
      const baseMap = base?.[lineIndex] ?? null;
      const spans = getLineWordSpans(
        pageLines[lineIndex],
        digitalKhattDataService,
      )
        .map(span => ({
          span,
          color: wanted
            .get(span.info.verseKey)
            ?.get(span.info.wordPositionInVerse),
        }))
        .filter(
          (item): item is {span: typeof item.span; color: string} =>
            item.span.wordEnd >= item.span.start && item.color !== undefined,
        );
      if (spans.length === 0) {
        out.push(baseMap);
        continue;
      }
      const sig = spans
        .map(({span, color}) => `${span.start}-${span.wordEnd}:${color}`)
        .join(',');
      const cached = cache.current.get(lineIndex);
      if (cached && cached.sig === sig) {
        out.push(cached.map);
        continue;
      }
      const map: Map<number, string> = new Map(baseMap ?? []);
      for (const {span, color} of spans) {
        for (let i = span.start; i <= span.wordEnd; i++) map.set(i, color);
      }
      cache.current.set(lineIndex, {sig, map});
      out.push(map);
    }
    return out;
  }, [mistakesId, base, pageLines, isDarkMode]);
}
