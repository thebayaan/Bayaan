// @ai-generated
/**
 * Shared Hafs word-by-word grid for verse-sheet screens (WordStudyContent and
 * WBWContent). Reads the reader's mushaf font, tajweed, Allah-name highlight
 * and Digital Khatt readiness settings once, and remounts WBWVerseView when
 * the Hafs words finish loading into the side cache.
 */
import React, {useMemo, useSyncExternalStore} from 'react';
import type {SkTypefaceFontProvider} from '@shopify/react-native-skia';
import {WBWVerseView} from '@/components/player/v2/PlayerContent/QuranView/WBWVerseView';
import {getAllahNameHighlightColorHex} from '@/constants/mushafAllahHighlight';
import {useMushafFontMgr} from '@/hooks/useMushafFontMgr';
import {useTheme} from '@/hooks/useTheme';
import {digitalKhattDataService} from '@/services/mushaf/DigitalKhattDataService';
import {mushafPreloadService} from '@/services/mushaf/MushafPreloadService';
import {
  getDkFontFamily,
  useMushafSettingsStore,
  type RewayahId,
} from '@/store/mushafSettingsStore';
import {useTajweedStore} from '@/store/tajweedStore';

export interface HafsWordGridProps {
  verseKey: string;
  wordRange?: {first: number; last: number};
  rewayah?: RewayahId;
  showTranslation?: boolean;
  showTransliteration?: boolean;
  onWordPress: (position: number) => void;
  selectedWordPosition: number | null;
  /**
   * Forwarded to WBWVerseView. Omitting `onTap` makes a plain tap select the
   * word directly (Word Study); passing `onTap` keeps long-press selection
   * (WBWContent passes a no-op).
   */
  onTap?: () => void;
  /**
   * Optional pre-resolved Skia font manager from a caller that already reads
   * it (e.g. WordStudyContent, which also hands it to WordCard).
   */
  fontMgr?: SkTypefaceFontProvider | null;
}

export const HafsWordGrid: React.FC<HafsWordGridProps> = ({
  verseKey,
  wordRange,
  rewayah,
  showTranslation = false,
  showTransliteration = false,
  onWordPress,
  selectedWordPosition,
  onTap,
  fontMgr: fontMgrProp,
}) => {
  const {theme} = useTheme();
  const mushafRenderer = useMushafSettingsStore(s => s.mushafRenderer);
  const arabicFontSize = useMushafSettingsStore(s => s.arabicFontSize);
  const arabicTextWeight = useMushafSettingsStore(s => s.arabicTextWeight);
  const showTajweed = useMushafSettingsStore(s => s.showTajweed);
  const showAllahNameHighlight = useMushafSettingsStore(
    s => s.showAllahNameHighlight,
  );
  const allahNameHighlightColorSetting = useMushafSettingsStore(
    s => s.allahNameHighlightColor,
  );
  const allahNameHighlightColor = useMemo(
    () =>
      getAllahNameHighlightColorHex(
        allahNameHighlightColorSetting,
        theme.isDarkMode,
      ),
    [allahNameHighlightColorSetting, theme.isDarkMode],
  );
  const indexedTajweedData = useTajweedStore(s => s.indexedTajweedData);

  // The grid always draws Hafs words (word-by-word and i'rab data are
  // Hafs-aligned). Remount WBWVerseView once Hafs arrives in the side cache.
  const hafsWordsReady = useSyncExternalStore(
    digitalKhattDataService.subscribeCacheChanges,
    () => digitalKhattDataService.isRewayahReady('hafs'),
  );
  const subscribedFontMgr = useMushafFontMgr();
  const isDK =
    mushafPreloadService.initialized && digitalKhattDataService.initialized;
  const fontMgr =
    fontMgrProp !== undefined ? fontMgrProp : isDK ? subscribedFontMgr : null;

  return (
    <WBWVerseView
      key={`${verseKey}:${hafsWordsReady ? 'ready' : 'loading'}`}
      verseKey={verseKey}
      wordRange={wordRange}
      rewayah={rewayah}
      textColor={theme.colors.text}
      arabicFontSize={arabicFontSize}
      dkFontFamily={getDkFontFamily(mushafRenderer, 'hafs')}
      fontMgr={fontMgr}
      showTranslation={showTranslation}
      showTransliteration={showTransliteration}
      onWordPress={onWordPress}
      selectedWordPosition={selectedWordPosition}
      showTajweed={showTajweed}
      indexedTajweedData={indexedTajweedData}
      arabicTextWeight={arabicTextWeight}
      showAllahNameHighlight={showAllahNameHighlight}
      allahNameHighlightColor={allahNameHighlightColor}
      onTap={onTap}
    />
  );
};
