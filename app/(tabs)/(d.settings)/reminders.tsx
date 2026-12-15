// @ai-generated
import React, {useMemo} from 'react';
import {ScrollView, Text, View} from 'react-native';
import {useTranslation} from 'react-i18next';
import {ReminderSettingsList} from '@/components/reminders/ReminderSettingsList';
import {useTheme} from '@/hooks/useTheme';
import {ScaledSheet, moderateScale} from '@/utils/scale';
import type {Theme} from '@/utils/themeUtils';

export default function RemindersScreen() {
  const {theme} = useTheme();
  const {t} = useTranslation('settings');
  const styles = useMemo(() => createStyles(theme), [theme]);
  return (
    <View style={styles.container}>
      <ScrollView
        contentContainerStyle={styles.scrollContent}
        contentInsetAdjustmentBehavior="automatic"
        showsVerticalScrollIndicator={false}>
        <Text style={styles.subtitle}>{t('reminders.subtitle')}</Text>
        <ReminderSettingsList />
        <Text style={styles.footnote}>{t('reminders.footnote')}</Text>
      </ScrollView>
    </View>
  );
}

const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    container: {
      flex: 1,
      backgroundColor: theme.colors.background,
    },
    scrollContent: {
      paddingHorizontal: moderateScale(16),
      paddingBottom: moderateScale(160),
    },
    subtitle: {
      textAlign: 'left',
      fontSize: moderateScale(11.5),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.textTertiary,
      marginBottom: moderateScale(24),
      lineHeight: moderateScale(18),
    },
    footnote: {
      textAlign: 'left',
      fontSize: moderateScale(11),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.textTertiary,
      marginTop: moderateScale(8),
      lineHeight: moderateScale(16),
    },
  });
