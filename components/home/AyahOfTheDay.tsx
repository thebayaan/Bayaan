// @ai-generated
// Ayah of the day, as the widget has it: the same pick for the date
// (useAyahOfTheDay, which the backend can feed later), drawn in Digital
// Khatt like the Mushaf, with the Saheeh International translation.
// The card opens the ayah in the Mushaf; its button plays it with the
// default reciter, from that ayah, as the widget's button does.
import React, {useMemo, useState} from 'react';
import {StyleSheet, Text, View} from 'react-native';
import {useRouter} from 'expo-router';
import {useTranslation} from 'react-i18next';
import * as Haptics from 'expo-haptics';
import {moderateScale} from '@/utils/scale';
import {SURAHS} from '@/data/surahData';
import {getSurahDisplayName, localizeDigits} from '@/i18n/format';
import {currentLanguageConfig} from '@/i18n/language';
import {useAyahOfTheDay} from '@/hooks/useAyahOfTheDay';
import {getBundledTranslation} from '@/utils/translationLookup';
import {stripTranslationMarkup} from '@/utils/translationMarkup';
import {useRewayahVerseTexts} from '@/components/share/useRewayahVerseTexts';
import SkiaVerseText from '@/components/player/v2/PlayerContent/QuranView/SkiaVerseText';
import {useMushafFontMgr} from '@/hooks/useMushafFontMgr';
import {getAllahNameHighlightColorHex} from '@/constants/mushafAllahHighlight';
import {
  getDkFontFamily,
  useMushafSettingsStore,
} from '@/store/mushafSettingsStore';
import {useTheme} from '@/hooks/useTheme';
import {
  PANEL_RADIUS,
  PANEL_ROW_PADDING,
} from '@/components/collection/CollectionPanel';
import {
  HOME_MARGIN,
  HomeSymbol,
  PressScale,
  SECTION_TOP,
  ignoreHaptics,
  useHomeColors,
} from './homeKit';

const PLAY = moderateScale(42);
// The list's words are Hafs, as in the widget.
const REWAYAH = 'hafs';

/** Long ayat get a smaller size, so a card stays a card. */
function fontSizeFor(text: string): number {
  const words = text.split(' ').length;
  if (words <= 8) return moderateScale(32);
  if (words <= 14) return moderateScale(27);
  return moderateScale(23);
}

function AyahText({verseKey}: {verseKey: string}) {
  const {theme} = useTheme();
  const [width, setWidth] = useState(0);
  const fontMgr = useMushafFontMgr();
  const mushafRenderer = useMushafSettingsStore(s => s.mushafRenderer);
  const arabicTextWeight = useMushafSettingsStore(s => s.arabicTextWeight);
  const showAllahNameHighlight = useMushafSettingsStore(
    s => s.showAllahNameHighlight,
  );
  const highlightSetting = useMushafSettingsStore(
    s => s.allahNameHighlightColor,
  );
  const allahNameHighlightColor = useMemo(
    () => getAllahNameHighlightColorHex(highlightSetting, theme.isDarkMode),
    [highlightSetting, theme.isDarkMode],
  );
  const verseTexts = useRewayahVerseTexts([verseKey], REWAYAH);
  const text =
    verseTexts.status === 'ready' ? verseTexts.texts.filter(Boolean)[0] : '';

  return (
    <View
      collapsable={false}
      style={styles.ayah}
      onLayout={e => setWidth(e.nativeEvent.layout.width)}>
      {fontMgr && text && width > 0 ? (
        <SkiaVerseText
          text={text}
          fontMgr={fontMgr}
          fontFamily={getDkFontFamily(mushafRenderer, REWAYAH)}
          fontSize={fontSizeFor(text)}
          textColor={theme.colors.text}
          showTajweed={false}
          width={width}
          indexedTajweedData={null}
          arabicTextWeight={arabicTextWeight}
          showAllahNameHighlight={showAllahNameHighlight}
          allahNameHighlightColor={allahNameHighlightColor}
          textAlign="center"
        />
      ) : null}
    </View>
  );
}

export function AyahOfTheDay() {
  const {t} = useTranslation(['home', 'reader']);
  const router = useRouter();
  const colors = useHomeColors();
  const today = useAyahOfTheDay();
  const surah = today ? SURAHS[today.surahId - 1] : undefined;
  if (!today || !surah) return null;
  const {verseKey, surahId, ayah} = today;
  const reference = t('reader:verseLabel', {
    surah: getSurahDisplayName(surah),
    surahNumber: localizeDigits(surahId),
    ayah: localizeDigits(ayah),
  });
  // Readers of Arabic read the ayah itself; others get Saheeh International.
  const translation = currentLanguageConfig.understandsArabic
    ? ''
    : stripTranslationMarkup(getBundledTranslation(verseKey, 'saheeh'));

  const open = () => {
    Haptics.selectionAsync().catch(ignoreHaptics);
    router.push({
      pathname: '/mushaf',
      params: {surah: String(surahId), ayah: String(ayah)},
    });
  };
  const play = () => {
    Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Medium).catch(
      ignoreHaptics,
    );
    const {handleWidgetCommand} =
      require('@/services/widgets/handleWidgetCommand') as typeof import('@/services/widgets/handleWidgetCommand');
    handleWidgetCommand({
      type: 'playTrack',
      surahId,
      reciterId: null,
      rewayatId: null,
      ayah,
    }).catch(error => console.error('Ayah of the day: could not play', error));
  };

  return (
    <PressScale
      onPress={open}
      scaleTo={0.98}
      accessibilityRole="button"
      accessibilityLabel={[t('aotd.title'), reference, translation]
        .filter(Boolean)
        .join('. ')}
      style={[styles.card, {backgroundColor: colors.card}]}>
      <View style={styles.header}>
        <Text
          style={[styles.label, {color: colors.secondary}]}
          numberOfLines={1}>
          {t('aotd.title')}
        </Text>
        <Text
          style={[styles.reference, {color: colors.secondary}]}
          numberOfLines={1}>
          {reference}
        </Text>
      </View>
      <AyahText verseKey={verseKey} />
      <View style={styles.footer}>
        <Text
          style={[styles.translation, {color: colors.text}]}
          numberOfLines={6}>
          {translation || t('aotd.listenLine')}
        </Text>
        <PressScale
          onPress={play}
          hitSlop={4}
          scaleTo={0.92}
          accessibilityRole="button"
          accessibilityLabel={t('aotd.listen')}
          style={[styles.play, {backgroundColor: colors.circle}]}>
          <HomeSymbol
            name="play"
            size={moderateScale(15)}
            color={colors.text}
            weight="bold"
          />
        </PressScale>
      </View>
    </PressScale>
  );
}

const styles = StyleSheet.create({
  card: {
    marginTop: SECTION_TOP,
    marginHorizontal: HOME_MARGIN,
    padding: PANEL_ROW_PADDING,
    borderRadius: PANEL_RADIUS,
    borderCurve: 'continuous',
  },
  header: {
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'space-between',
    gap: moderateScale(12),
  },
  label: {
    flexShrink: 1,
    fontFamily: 'Manrope-SemiBold',
    fontSize: moderateScale(12.5),
    textAlign: 'left',
  },
  reference: {
    fontFamily: 'Manrope-Medium',
    fontSize: moderateScale(12.5),
  },
  ayah: {
    marginTop: moderateScale(14),
    marginBottom: moderateScale(10),
    direction: 'rtl',
  },
  footer: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: moderateScale(12),
  },
  translation: {
    flex: 1,
    minWidth: 0,
    fontFamily: 'Manrope-Medium',
    fontSize: moderateScale(14.5),
    lineHeight: moderateScale(20),
    textAlign: 'left',
  },
  play: {
    width: PLAY,
    height: PLAY,
    borderRadius: PLAY / 2,
    alignItems: 'center',
    justifyContent: 'center',
  },
});
