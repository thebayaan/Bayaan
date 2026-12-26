import {Skia, type SkFont, type SkTypeface} from '@shopify/react-native-skia';
import {SURAH_DIVIDER_CHAR} from '@/constants/surahNameGlyphs';
import {LruMap} from './lruMap';

const REFERENCE_SIZE = 100;
const MAX_DIVIDER_FONT_ENTRIES = 6;

interface CachedDividerFont {
  dividerFont: SkFont;
  scaledSize: number;
  divHeight: number;
}

export interface SharedSurahDividerFont {
  dividerFont: SkFont;
  nameFontSize: number;
  divHeight: number;
}

let nextTypefaceId = 1;
const typefaceIds = new WeakMap<object, number>();

function getTypefaceId(typeface: SkTypeface): number {
  const key = typeface as unknown as object;
  let id = typefaceIds.get(key);
  if (id === undefined) {
    id = nextTypefaceId++;
    typefaceIds.set(key, id);
  }
  return id;
}

// Intentionally does NOT explicitly `.dispose()` evicted `SkFont` entries:
// callers retain `dividerFont` inside React `useMemo` across mounted surfaces
// (e.g. Player SurahDivider behind Mushaf, or iPad Split View resize ticks),
// so disposing on cache eviction during render would risk use-after-dispose.
// `SkFont` is a tiny (~64 B) wrapper referencing the immortal
// `quranCommonTypeface` and is safely finalized by JS GC once unreferenced.
const dividerFontCache = new LruMap<string, CachedDividerFont>(
  MAX_DIVIDER_FONT_ENTRIES,
);

/**
 * Returns a shared, bounded-cache `SkFont` sized so the surah ornament glyph
 * (`\uE000`) fits `width`. Disposes the temporary measurement `refFont`
 * immediately so mounted pages do not allocate or leak a new `SkFont` per page
 * turn.
 */
export function getSharedSurahDividerFont(
  qcTypeface: SkTypeface | null,
  width: number,
  nameScale = 0.4,
): SharedSurahDividerFont | null {
  if (!qcTypeface || !Number.isFinite(width) || width <= 0) {
    return null;
  }

  const roundedWidth = Math.round(width * 100);
  const key = `${getTypefaceId(qcTypeface)}:${roundedWidth}`;
  let entry = dividerFontCache.get(key);
  if (!entry) {
    const refFont = Skia.Font(qcTypeface, REFERENCE_SIZE);
    let measuredW = 1;
    try {
      const ids = refFont.getGlyphIDs(SURAH_DIVIDER_CHAR);
      const widths = refFont.getGlyphWidths(ids);
      measuredW = widths[0] || 1;
    } finally {
      refFont?.dispose?.();
    }

    const scaledSize = (width / measuredW) * REFERENCE_SIZE;
    const dividerFont = Skia.Font(qcTypeface, scaledSize);
    const metrics = dividerFont.getMetrics?.();
    const divHeight = metrics ? Math.abs(metrics.ascent) + metrics.descent : 0;
    entry = {dividerFont, scaledSize, divHeight};
    dividerFontCache.set(key, entry);
  }

  return {
    dividerFont: entry.dividerFont,
    nameFontSize: entry.scaledSize * nameScale,
    divHeight: entry.divHeight,
  };
}

/**
 * Clears the shared divider font cache. Intended for tests.
 */
export function clearSharedSurahDividerFontCache(): void {
  dividerFontCache.clear();
}

export function getSharedSurahDividerFontCacheSize(): number {
  return dividerFontCache.size;
}
