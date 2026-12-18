// @ai-generated
import React, {useState} from 'react';
import {View, type LayoutChangeEvent} from 'react-native';
import SkiaVerseText from '@/components/player/v2/PlayerContent/QuranView/SkiaVerseText';
import {useMushafFontMgr} from '@/hooks/useMushafFontMgr';
import {useRewayahWords} from '@/hooks/useRewayahWords';
import {useTheme} from '@/hooks/useTheme';
import {
  getDkFontFamily,
  useMushafSettingsStore,
} from '@/store/mushafSettingsStore';
import {moderateScale} from '@/utils/scale';

/**
 * An ayah from the app's own Hafs text, or only its first `words` words (a
 * quiz prompt). Never typed by hand: the words come from Digital Khatt.
 */
export function HifzVerse({
  verseKey,
  words,
}: {
  verseKey: string;
  words?: number;
}): React.JSX.Element {
  const {theme} = useTheme();
  const fontMgr = useMushafFontMgr();
  const mushafRenderer = useMushafSettingsStore(s => s.mushafRenderer);
  const arabicTextWeight = useMushafSettingsStore(s => s.arabicTextWeight);
  const {words: all, status} = useRewayahWords(verseKey, 'hafs');
  const [width, setWidth] = useState(0);
  const onLayout = (e: LayoutChangeEvent) =>
    setWidth(Math.floor(e.nativeEvent.layout.width));
  const shown =
    words !== undefined && status === 'ready' ? all.slice(0, words) : undefined;
  return (
    <View onLayout={onLayout}>
      {fontMgr && width > 0 && status === 'ready' ? (
        <SkiaVerseText
          verseKey={verseKey}
          words={shown}
          rewayah="hafs"
          fontMgr={fontMgr}
          fontFamily={getDkFontFamily(mushafRenderer, 'hafs')}
          fontSize={moderateScale(22)}
          textColor={theme.colors.text}
          showTajweed={false}
          width={width}
          indexedTajweedData={null}
          arabicTextWeight={arabicTextWeight}
          textAlign="center"
        />
      ) : null}
    </View>
  );
}
