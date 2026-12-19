import React, {useMemo} from 'react';
import {View, Text, StyleSheet} from 'react-native';
import {ScaledSheet, moderateScale, verticalScale} from '@/utils/scale';
import {useTheme} from '@/hooks/useTheme';
import {Theme} from '@/utils/themeUtils';
import Color from 'color';
import {themeDataService} from '@/services/mushaf/ThemeDataService';
import {currentLanguageConfig} from '@/i18n/language';
// @ai-start
import {useTranslation} from 'react-i18next';
import {getSurahDisplayName, localizeDigits} from '@/i18n/format';
import {rewayahThemePassage, type UnitStart} from './verseUnitScreens';
// @ai-end
import {SheetScrollView} from './sheetGestures';
import {useQfContentTime, useSheetFront} from '@/hooks/useQfContentTime'; // @ai

const surahData = require('@/data/surahData.json');

// ─── Component ────────────────────────────────────────────────────────────

interface ThemeContentProps {
  surahNumber: number;
  ayahNumber: number;
  // @ai-start
  /** Another rewayah's verse: its theme is the theme of the first Hafs
   *  verse holding its words, and the passage is told in the rewayah's
   *  numbering. Absent for Hafs (unchanged). */
  unitStart?: UnitStart;
  // @ai-end
  onBack: () => void;
}

// @ai-start
export const ThemeContent: React.FC<ThemeContentProps> = ({
  surahNumber,
  ayahNumber,
  unitStart, // @ai
  onBack,
}) => {
  const {theme} = useTheme();
  const styles = useMemo(() => createStyles(theme), [theme]);
  const {t} = useTranslation(['sheets', 'common']);

  // Themes are keyed by Hafs verses. @ai
  const verseKey = unitStart
    ? unitStart.unit.hafsKeys[0]
    : `${surahNumber}:${ayahNumber}`;
  const themeInfo = themeDataService.getThemeForVerse(verseKey);
  // @ai-start
  // Reading time while a theme shows; the passage in Hafs keys.
  useQfContentTime(
    themeInfo
      ? {
          name: 'themes_reading_time',
          props: {
            ayah_key: verseKey,
            passage: `${themeInfo.surah}:${themeInfo.ayahFrom}-${themeInfo.surah}:${themeInfo.ayahTo}`,
          },
        }
      : null,
    useSheetFront(),
  );
  // @ai-end

  if (!themeInfo) {
    return (
      <View style={styles.container}>
        <SheetScrollView
          style={styles.scrollContent}
          contentContainerStyle={styles.scrollInner}
          showsVerticalScrollIndicator={false}>
          <Text style={styles.emptyText}>{t('themeContent.empty')}</Text>
        </SheetScrollView>
      </View>
    );
  }

  // The Arabic title where the language shows Arabic content; the English one
  // otherwise, and for a passage with no Arabic title.
  const themeTitle =
    currentLanguageConfig.bilingualContent === 'ar' && themeInfo.themeAr
      ? themeInfo.themeAr
      : themeInfo.theme;

  const surah = surahData.find(
    (s: {id: number; name: string; name_arabic: string}) =>
      s.id === themeInfo.surah,
  );
  const surahName = surah
    ? getSurahDisplayName(surah)
    : t('common:labels.surahNumber', {number: themeInfo.surah});
  // @ai-start
  // Another rewayah: the rewayah verses holding the passage's words (never
  // Hafs numbers under the rewayah's name).
  const rewayahPassage = unitStart
    ? rewayahThemePassage(
        unitStart.model,
        themeInfo.surah,
        themeInfo.ayahFrom,
        themeInfo.ayahTo,
      )
    : null;
  const passageRange = localizeDigits(
    unitStart
      ? (rewayahPassage?.range ?? '')
      : `${themeInfo.surah}:${themeInfo.ayahFrom} \u2013 ${themeInfo.surah}:${themeInfo.ayahTo}`,
  );
  const verseCount = unitStart
    ? (rewayahPassage?.count ?? 0)
    : themeInfo.ayahTo - themeInfo.ayahFrom + 1;
  // @ai-end

  return (
    <View style={styles.container}>
      <SheetScrollView
        style={styles.scrollContent}
        contentContainerStyle={styles.scrollInner}
        showsVerticalScrollIndicator={false}>
        {/* Theme name */}
        <Text style={styles.themeName}>{themeTitle}</Text>

        {/* Info card */}
        <View style={styles.card}>
          {/* Surah name row */}
          <View style={styles.infoRow}>
            <Text style={styles.infoLabel}>{t('common:terms.surah')}</Text>
            <Text style={styles.infoValue}>{surahName}</Text>
          </View>

          <View style={styles.divider} />

          {/* Passage range row */}
          <View style={styles.infoRow}>
            <Text style={styles.infoLabel}>{t('themeContent.passage')}</Text>
            <Text style={styles.infoValue}>{passageRange}</Text>
          </View>

          <View style={styles.divider} />

          {/* Verse count row */}
          <View style={styles.infoRow}>
            <Text style={styles.infoLabel}>{t('themeContent.verses')}</Text>
            <Text style={styles.infoValue}>{localizeDigits(verseCount)}</Text>
          </View>
        </View>
      </SheetScrollView>
    </View>
  );
};
// @ai-end

// ─── Styles ───────────────────────────────────────────────────────────────

const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    container: {
      flex: 1,
    },
    scrollContent: {
      flex: 1,
    },
    scrollInner: {
      paddingTop: verticalScale(16),
      paddingBottom: verticalScale(24),
    },
    emptyText: {
      fontSize: moderateScale(14),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.textTertiary,
      textAlign: 'center',
      paddingVertical: verticalScale(24),
    },
    themeName: {
      fontSize: moderateScale(17),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
      marginBottom: verticalScale(16),
    },
    card: {
      backgroundColor: Color(theme.colors.text).alpha(0.04).toString(),
      borderWidth: 1,
      borderColor: Color(theme.colors.text).alpha(0.06).toString(),
      borderRadius: moderateScale(14),
      overflow: 'hidden',
    },
    infoRow: {
      flexDirection: 'row',
      alignItems: 'center',
      justifyContent: 'space-between',
      paddingVertical: moderateScale(12),
      paddingHorizontal: moderateScale(14),
    },
    infoLabel: {
      fontSize: moderateScale(13.5),
      fontFamily: 'Manrope-Medium',
      color: theme.colors.textTertiary,
    },
    infoValue: {
      fontSize: moderateScale(13.5),
      fontFamily: 'Manrope-SemiBold',
      color: Color(theme.colors.text).alpha(0.85).toString(),
    },
    divider: {
      height: StyleSheet.hairlineWidth,
      backgroundColor: Color(theme.colors.text).alpha(0.06).toString(),
      marginHorizontal: moderateScale(14),
    },
  });
