import React from 'react';
import {View, Text, StyleSheet} from 'react-native';
import {verticalScale} from '@/utils/scale';
import {Canvas} from '@shopify/react-native-skia';
import SkiaSurahHeader from '@/components/mushaf/skia/SkiaSurahHeader';
import {mushafPreloadService} from '@/services/mushaf/MushafPreloadService';
import {useMushafFontMgr} from '@/hooks/useMushafFontMgr';
import {getSharedSurahDividerFont} from '@/utils/skiaDividerFontCache';
// @ai-start
import {useTranslation} from 'react-i18next';
import {getSurahDisplayName} from '@/i18n/format';
// @ai-end

const NAME_SCALE = 0.32;
const DIVIDER_PADDING_V = verticalScale(4);

const fallbackSurahNames: Record<number, string> = {};
// @ai-start
(
  require('@/data/surahData.json') as Array<{
    id: number;
    name: string;
    name_arabic: string;
  }>
).forEach(s => {
  fallbackSurahNames[s.id] = getSurahDisplayName(s);
});
// @ai-end

function getOrBuildDividerFont(width: number) {
  return getSharedSurahDividerFont(
    mushafPreloadService.quranCommonTypeface,
    width,
    NAME_SCALE,
  );
}

export function computeDividerTotalHeight(width: number): number {
  const cache = getOrBuildDividerFont(width);
  return cache ? cache.divHeight + 2 * DIVIDER_PADDING_V : 0;
}

interface SurahDividerProps {
  width: number;
  surahNumber: number;
  textColor: string;
  nameColor: string;
  variant?: 'withIcon' | 'withoutIcon';
}

// @ai-start
const SurahDivider: React.FC<SurahDividerProps> = ({
  width,
  surahNumber,
  textColor,
  nameColor,
  variant = 'withIcon',
}) => {
  // Subscribe to the preloaded fontMgr instead of running a parallel
  // `useFonts` call that races at first-mount.
  const nameFontMgr = useMushafFontMgr();
  const {t} = useTranslation(['player', 'common']);

  const scaledDividerFont = getOrBuildDividerFont(width);

  // Skia rendering path — delegates to shared SkiaSurahHeader
  if (scaledDividerFont && nameFontMgr && width > 0) {
    return (
      <View style={styles.container}>
        <Canvas
          style={{
            width,
            height: scaledDividerFont.divHeight,
          }}>
          <SkiaSurahHeader
            dividerFont={scaledDividerFont.dividerFont}
            fontMgr={nameFontMgr}
            nameFontSize={scaledDividerFont.nameFontSize}
            surahNumber={surahNumber}
            yPos={0}
            pageWidth={width}
            dividerColor={textColor}
            nameColor={nameColor}
            lineHeight={scaledDividerFont.divHeight}
            variant={variant}
          />
        </Canvas>
      </View>
    );
  }

  // Text-based fallback (fonts not loaded yet)
  return (
    <View style={styles.container}>
      <Text style={[styles.fallbackText, {color: nameColor}]}>
        {fallbackSurahNames[surahNumber] ||
          t('common:labels.surahNumber', {number: surahNumber})}
      </Text>
    </View>
  );
};
// @ai-end

const styles = StyleSheet.create({
  container: {
    width: '100%',
    paddingVertical: DIVIDER_PADDING_V,
    alignItems: 'center',
    justifyContent: 'center',
  },
  fallbackText: {
    textAlign: 'center',
    fontSize: 20,
    fontWeight: '600',
  },
});

export default React.memo(SurahDivider);
