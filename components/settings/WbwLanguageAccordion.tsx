// @ai-generated
import React, {useState} from 'react';
import {
  ActivityIndicator,
  Pressable,
  Text,
  View,
  type TextStyle,
  type ViewStyle,
} from 'react-native';
import {useTranslation} from 'react-i18next';
import {Feather} from '@expo/vector-icons';
import Color from 'color';
import {moderateScale} from '@/utils/scale';
import type {Theme} from '@/utils/themeUtils';
import type {WbwLanguagePickerState} from './useWbwLanguagePicker';

type ViewKey =
  | 'settingRow'
  | 'radioRow'
  | 'radioRowDisabled'
  | 'radioCircle'
  | 'radioCircleSelected'
  | 'radioCircleFill'
  | 'radioTextContainer'
  | 'divider';
type OptionalViewKey = 'settingRowPressed' | 'radioRowPressed';
type TextKey =
  | 'settingRowLabel'
  | 'radioLabel'
  | 'radioLabelSelected'
  | 'radioDescription'
  | 'accordionHeaderEyebrow'
  | 'accordionHeaderTitle';

export type WbwLanguageStyles = Readonly<
  Record<ViewKey, ViewStyle> &
    Partial<Record<OptionalViewKey, ViewStyle>> &
    Record<TextKey, TextStyle>
>;

/**
 * The word-by-word meanings language: the bundled English and the editions
 * content sync offers. Shown only when more than English is on offer.
 */
export const WbwLanguageAccordion: React.FC<{
  styles: WbwLanguageStyles;
  theme: Theme;
  language: WbwLanguagePickerState;
}> = ({styles, theme, language}) => {
  const {t} = useTranslation('settings');
  const [expanded, setExpanded] = useState(false);
  const {picker, installingId, failedId, choose} = language;
  if (picker.rows.length < 2) return null;
  const failed = picker.rows.find(row => row.id === failedId);
  const muted = Color(theme.colors.text).alpha(0.4).toString();

  return (
    <>
      <View style={styles.divider} />
      <Pressable
        style={({pressed}) => [
          styles.settingRow,
          pressed && styles.settingRowPressed,
        ]}
        accessibilityRole="button"
        accessibilityState={{expanded}}
        accessibilityLabel={t(
          expanded
            ? 'mushafSettings.wbwLanguageCollapseLabel'
            : 'mushafSettings.wbwLanguageExpandLabel',
          {name: picker.activeTitle},
        )}
        onPress={() => setExpanded(value => !value)}>
        <View style={styles.radioTextContainer}>
          <Text style={styles.accordionHeaderEyebrow}>
            {t('mushafSettings.wbwLanguage')}
          </Text>
          <Text style={styles.accordionHeaderTitle}>{picker.activeTitle}</Text>
        </View>
        <Feather
          name={expanded ? 'chevron-up' : 'chevron-down'}
          size={moderateScale(18)}
          color={muted}
        />
      </Pressable>
      {expanded &&
        picker.rows.map(row => {
          const isSelected = row.id === picker.activeId;
          const isInstalling = row.id === installingId;
          return (
            <React.Fragment key={row.id}>
              <View style={styles.divider} />
              <Pressable
                style={({pressed}) => [
                  styles.radioRow,
                  pressed && styles.radioRowPressed,
                  installingId !== null && !isInstalling
                    ? styles.radioRowDisabled
                    : null,
                ]}
                accessibilityRole="radio"
                accessibilityState={{
                  checked: isSelected,
                  busy: isInstalling,
                  disabled: installingId !== null,
                }}
                disabled={installingId !== null}
                onPress={() => choose(row.id)}>
                <View
                  style={[
                    styles.radioCircle,
                    isSelected && styles.radioCircleSelected,
                  ]}>
                  {isSelected && <View style={styles.radioCircleFill} />}
                </View>
                <View style={styles.radioTextContainer}>
                  <Text
                    style={[
                      styles.radioLabel,
                      isSelected && styles.radioLabelSelected,
                    ]}>
                    {row.title}
                  </Text>
                  {(isInstalling || row.subtitle) && (
                    <Text style={styles.radioDescription}>
                      {isInstalling
                        ? t('mushafSettings.wbwLanguageDownloading')
                        : row.subtitle}
                    </Text>
                  )}
                </View>
                {isInstalling && (
                  <ActivityIndicator size="small" color={muted} />
                )}
              </Pressable>
            </React.Fragment>
          );
        })}
      {expanded && failed && (
        <Text style={styles.radioDescription} accessibilityLiveRegion="polite">
          {t('mushafSettings.wbwLanguageFailed', {name: failed.title})}
        </Text>
      )}
    </>
  );
};
