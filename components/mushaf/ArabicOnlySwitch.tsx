// @ai-generated
// Qariah (#680): one clearly labelled switch for the Arabic text alone, at the
// top of the Mushaf settings sheet. A TestFlight tester could not find how to
// see the Arabic only. Before, the verse Translation switch was halfway down
// the sheet, under a word-by-word "Translation" checkbox that changes nothing
// in the verse text.
//
// The switch hides the translation, the transliteration and word by word
// together. It applies where the app shows these aids: the reader's list view
// and the full player. The reader's page view always shows the Arabic text
// only, so there the switch is on and disabled; "View Type" below it changes
// the view.
import React from 'react';
import {
  Switch,
  Text,
  View,
  type ColorValue,
  type StyleProp,
  type TextStyle,
  type ViewStyle,
} from 'react-native';
import {useTranslation} from 'react-i18next';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';

/** The reading aids that the switch hides. */
export interface ReadingAids {
  showTranslation: boolean;
  showTransliteration: boolean;
  showWBW: boolean;
}

/** True when no reading aid shows: the text is Arabic only. */
export function showsArabicOnly(aids: ReadingAids): boolean {
  return !aids.showTranslation && !aids.showTransliteration && !aids.showWBW;
}

/**
 * On: hide every reading aid. Off: show the translation again (the reading
 * aid that English readers get by default). The other aids stay off; their
 * own controls are lower in the sheet.
 */
export function setArabicOnly(on: boolean): void {
  useMushafSettingsStore.setState(
    on
      ? {showTranslation: false, showTransliteration: false, showWBW: false}
      : {showTranslation: true},
  );
}

/** The styles of the sheet (MushafSettingsContent), so the card matches. */
export interface ArabicOnlySwitchStyles {
  card: StyleProp<ViewStyle>;
  optionRow: StyleProp<ViewStyle>;
  optionLabel: StyleProp<TextStyle>;
  switchStyle: StyleProp<ViewStyle>;
}

interface ArabicOnlySwitchProps {
  /** Where the sheet opened: the reader, the full player, or Settings. */
  context?: 'mushaf' | 'player';
  styles: ArabicOnlySwitchStyles;
  trackColor: {false: ColorValue; true: ColorValue};
}

export const ArabicOnlySwitch: React.FC<ArabicOnlySwitchProps> = ({
  context,
  styles,
  trackColor,
}) => {
  const {t} = useTranslation('qariah');
  const showTranslation = useMushafSettingsStore(s => s.showTranslation);
  const showTransliteration = useMushafSettingsStore(
    s => s.showTransliteration,
  );
  const showWBW = useMushafSettingsStore(s => s.showWBW);
  const viewMode = useMushafSettingsStore(s => s.viewMode);

  // The reader's page view never shows a reading aid.
  const pageView = context === 'mushaf' && viewMode === 'mushaf';
  const value =
    pageView ||
    showsArabicOnly({showTranslation, showTransliteration, showWBW});
  const label = t('mushafSettings.arabicOnly');

  return (
    <View style={styles.card}>
      <View style={styles.optionRow}>
        <Text style={styles.optionLabel}>{label}</Text>
        <Switch
          accessibilityLabel={label}
          testID="mushaf-arabic-only-switch"
          trackColor={trackColor}
          thumbColor="#FFFFFF"
          ios_backgroundColor={trackColor.false}
          value={value}
          disabled={pageView}
          onValueChange={setArabicOnly}
          style={styles.switchStyle}
        />
      </View>
    </View>
  );
};
