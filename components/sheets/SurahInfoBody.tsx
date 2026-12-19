// @ai-generated
import React, {useMemo} from 'react';
import {Text, View} from 'react-native';
import RenderHtml, {
  defaultSystemFonts,
  type MixedStyleRecord,
  type RenderHTMLProps,
} from 'react-native-render-html';
import {useTranslation} from 'react-i18next';

import {useChapterInfo} from '@/hooks/useChapterInfo';
import {useQfContentTime, useSheetFront} from '@/hooks/useQfContentTime';
import {useTheme} from '@/hooks/useTheme';
import {appDirection} from '@/utils/rtl';
import {useSheetWidth} from './AdaptiveActionSheet';
import {ScaledSheet, moderateScale} from '@/utils/scale';

const renderHtmlDefaultProps: Partial<RenderHTMLProps> = {
  enableExperimentalMarginCollapsing: true,
  enableExperimentalGhostLinesPrevention: true,
  enableExperimentalBRCollapsing: true,
  allowedStyles: [],
  enableCSSInlineProcessing: true,
  systemFonts: [
    ...defaultSystemFonts,
    'Manrope-Regular',
    'Manrope-Medium',
    'Manrope-Bold',
    'ScheherazadeNew-Regular',
  ],
  baseStyle: {
    color: 'inherit',
    fontSize: 'inherit',
    fontFamily: 'Manrope-Regular',
  },
  renderersProps: {
    ul: {enableExperimentalRtl: true},
    ol: {enableExperimentalRtl: true},
  },
};

interface SurahInfoBodyProps {
  surahId: number;
  contentWidth?: number;
}

export function SurahInfoBody({surahId, contentWidth}: SurahInfoBodyProps) {
  const width = useSheetWidth();
  const {theme} = useTheme();
  const {t} = useTranslation('sheets');
  const info = useChapterInfo(surahId);
  const direction = info?.direction;
  const tagsStyles = useMemo<MixedStyleRecord>(() => {
    const rtl = direction === 'rtl';
    // React Native mirrors left and right in an RTL app layout, so the list
    // indent, like textAlign below, follows the content against the app.
    const start = direction === appDirection;
    const list = {
      marginBottom: moderateScale(16),
      paddingLeft: start ? moderateScale(16) : 0,
      paddingRight: start ? 0 : moderateScale(16),
    };
    return {
      div: {
        color: theme.colors.text,
        fontSize: moderateScale(rtl ? 18 : 16),
        fontFamily: rtl ? 'ScheherazadeNew-Regular' : 'Manrope-Regular',
        lineHeight: moderateScale(rtl ? 34 : 24),
        writingDirection: direction,
        // React Native mirrors left and right in an RTL app layout.
        textAlign: direction === appDirection ? 'left' : 'right',
      },
      p: {marginBottom: moderateScale(16)},
      a: {color: theme.colors.primary, textDecorationLine: 'underline'},
      li: {marginBottom: moderateScale(8)},
      ul: list,
      ol: list,
    };
  }, [direction, theme.colors.text, theme.colors.primary]);

  // Reading time while the introduction shows, in the sheet it is in.
  useQfContentTime(
    info
      ? {
          name: 'surah_info_reading_time',
          props: {
            surah_number: surahId,
            language: (info.language ?? 'English').toLowerCase(),
          },
        }
      : null,
    useSheetFront(),
  );

  if (!info) return null;

  return (
    <View>
      <RenderHtml
        {...renderHtmlDefaultProps}
        contentWidth={contentWidth ?? width - moderateScale(72)}
        source={{html: `<div dir="${info.direction}">${info.text}</div>`}}
        tagsStyles={tagsStyles}
      />
      {info.source ? (
        <Text style={[styles.source, {color: theme.colors.textSecondary}]}>
          {t('options.surahInfoSource', {source: info.source})}
        </Text>
      ) : null}
    </View>
  );
}

const styles = ScaledSheet.create({
  source: {
    marginTop: moderateScale(8),
    fontSize: moderateScale(12),
    fontFamily: 'Manrope-Medium',
  },
});
