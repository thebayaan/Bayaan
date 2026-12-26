// @ai-generated
import React from 'react';
import {Pressable, Text, View} from 'react-native';
import {useTranslation} from 'react-i18next';
import {Feather} from '@expo/vector-icons';
import Color from 'color';
import {moderateScale} from '@/utils/scale';
import {DEFAULT_WBW_TRANSLATION_ID} from '@/services/wbw/wbwEditions';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import type {Theme} from '@/utils/themeUtils';
import {
  WbwLanguageAccordion,
  type WbwLanguageStyles,
} from './WbwLanguageAccordion';
import {useWbwLanguagePicker} from './useWbwLanguagePicker';

/**
 * The word-by-word text rows of Mushaf settings: meanings (named in the
 * language they show in) and transliteration on or off, then the meanings
 * language picker. The picker model is built once, for the label and the
 * accordion.
 */
export const WbwTextOptions: React.FC<{
  styles: WbwLanguageStyles;
  theme: Theme;
}> = ({styles, theme}) => {
  const {t} = useTranslation('settings');
  const language = useWbwLanguagePicker();
  const showMeanings = useMushafSettingsStore(s => s.wbwShowTranslation);
  const showTransliteration = useMushafSettingsStore(
    s => s.wbwShowTransliteration,
  );
  const toggleMeanings = useMushafSettingsStore(s => s.toggleWBWTranslation);
  const toggleTransliteration = useMushafSettingsStore(
    s => s.toggleWBWTransliteration,
  );
  const {picker} = language;
  const meaningsLabel =
    picker.activeId === DEFAULT_WBW_TRANSLATION_ID
      ? t('mushafSettings.englishMeanings')
      : t('mushafSettings.meaningsInLanguage', {language: picker.activeTitle});
  const check = Color(theme.colors.text).alpha(0.7).toString();

  return (
    <>
      <Pressable
        accessibilityRole="checkbox"
        accessibilityState={{checked: showMeanings}}
        style={({pressed}) => [
          styles.settingRow,
          pressed && styles.settingRowPressed,
        ]}
        onPress={toggleMeanings}>
        <Text style={styles.settingRowLabel}>{meaningsLabel}</Text>
        {showMeanings && (
          <Feather name="check" size={moderateScale(18)} color={check} />
        )}
      </Pressable>
      <View style={styles.divider} />
      <Pressable
        accessibilityRole="checkbox"
        accessibilityState={{checked: showTransliteration}}
        style={({pressed}) => [
          styles.settingRow,
          pressed && styles.settingRowPressed,
        ]}
        onPress={toggleTransliteration}>
        <Text style={styles.settingRowLabel}>
          {t('mushafSettings.transliteration')}
        </Text>
        {showTransliteration && (
          <Feather name="check" size={moderateScale(18)} color={check} />
        )}
      </Pressable>
      <WbwLanguageAccordion styles={styles} theme={theme} language={language} />
    </>
  );
};
