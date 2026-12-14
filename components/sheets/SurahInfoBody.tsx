// @ai-generated
import React from 'react';
import {ActivityIndicator, Text, View} from 'react-native';
import RenderHtml, {
  type MixedStyleRecord,
  type RenderHTMLProps,
} from 'react-native-render-html';
import {useTranslation} from 'react-i18next';

import {useChapterInfo} from '@/hooks/useChapterInfo';
import {useTheme} from '@/hooks/useTheme';
import {ScaledSheet, moderateScale} from '@/utils/scale';
import {Theme} from '@/utils/themeUtils';

interface SurahInfoBodyProps {
  surahId: number | undefined;
  contentWidth: number;
  tagsStyles: MixedStyleRecord;
  htmlProps: Partial<RenderHTMLProps>;
}

/**
 * The "About this surah" text: Quran Foundation's chapter info in the app
 * language when it can be had, else the bundled English text, with the
 * source it is credited to.
 */
export function SurahInfoBody({
  surahId,
  contentWidth,
  tagsStyles,
  htmlProps,
}: SurahInfoBodyProps) {
  const {theme} = useTheme();
  const styles = createStyles(theme);
  const {t} = useTranslation('sheets');
  const {info, loading} = useChapterInfo(surahId);

  if (!info) {
    return loading ? (
      <ActivityIndicator
        style={styles.loading}
        color={theme.colors.textSecondary}
        testID="surah-info-loading"
      />
    ) : null;
  }

  return (
    <View>
      <RenderHtml
        {...htmlProps}
        contentWidth={contentWidth}
        source={{html: `<div>${info.html}</div>`}}
        tagsStyles={tagsStyles}
      />
      {info.source ? (
        <Text style={styles.source}>
          {t('options.surahInfoSource', {source: info.source})}
        </Text>
      ) : null}
    </View>
  );
}

const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    loading: {
      marginVertical: moderateScale(24),
    },
    source: {
      marginTop: moderateScale(8),
      fontSize: moderateScale(12),
      fontFamily: 'Manrope-Medium',
      color: theme.colors.textSecondary,
    },
  });
