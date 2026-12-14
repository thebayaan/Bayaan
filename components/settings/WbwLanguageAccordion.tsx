// @ai-generated
import React, {useEffect, useMemo, useState} from 'react';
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
import {currentLanguage} from '@/i18n/language';
import i18n from '@/i18n';
import {decimalSeparator} from '@/i18n/format';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {useWbwEditionStore} from '@/store/wbwEditionStore';
import {buildWbwLanguagePicker} from '@/store/wbwLanguagePicker';
import type {Theme} from '@/utils/themeUtils';

type ViewKey =
  | 'settingRow'
  | 'settingRowPressed'
  | 'radioRow'
  | 'radioRowPressed'
  | 'radioRowDisabled'
  | 'radioCircle'
  | 'radioCircleSelected'
  | 'radioCircleFill'
  | 'radioTextContainer'
  | 'divider';
type TextKey =
  | 'radioLabel'
  | 'radioLabelSelected'
  | 'radioDescription'
  | 'accordionHeaderEyebrow'
  | 'accordionHeaderTitle';

// A download size in megabytes, as the downloads screens write it (without
// storageService, which loads native device modules).
function formatSize(bytes: number): string {
  const megabytes = Math.max(0.1, Math.round(bytes / 104_857.6) / 10);
  return i18n.t('content:units.mb', {
    value: String(megabytes).replace('.', decimalSeparator()),
  });
}

export type WbwLanguageStyles = Readonly<
  Record<ViewKey, ViewStyle> & Record<TextKey, TextStyle>
>;

/** The word-by-word meanings edition shown now, its language named in the UI language. */
export function useActiveWbwLanguage(): {id: string; title: string} {
  const selectedId = useMushafSettingsStore(s => s.wbwTranslationId);
  const offered = useWbwEditionStore(s => s.offered);
  const installedIds = useWbwEditionStore(s => s.installedIds);
  const picker = useMemo(
    () =>
      buildWbwLanguagePicker({
        offered,
        installedIds,
        selectedId,
        uiLanguage: currentLanguage,
        formatSize,
      }),
    [offered, installedIds, selectedId],
  );
  return {id: picker.activeId, title: picker.activeTitle};
}

/**
 * The word-by-word meanings language: the bundled English and the editions
 * content sync offers. Shown only when more than English is on offer.
 */
export const WbwLanguageAccordion: React.FC<{
  styles: WbwLanguageStyles;
  theme: Theme;
}> = ({styles, theme}) => {
  const {t} = useTranslation('settings');
  const [expanded, setExpanded] = useState(false);
  const selectedId = useMushafSettingsStore(s => s.wbwTranslationId);
  const {offered, installedIds, installingId, failedId, load, choose} =
    useWbwEditionStore();

  useEffect(() => {
    load().catch(() => undefined);
  }, [load]);

  const picker = useMemo(
    () =>
      buildWbwLanguagePicker({
        offered,
        installedIds,
        selectedId,
        uiLanguage: currentLanguage,
        formatSize,
      }),
    [offered, installedIds, selectedId],
  );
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
