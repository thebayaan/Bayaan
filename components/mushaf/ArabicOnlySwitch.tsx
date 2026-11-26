// @ai-generated
// Qariah (#680): one clearly labelled switch for the Arabic text alone, at the
// top of the Mushaf settings sheet. A TestFlight tester could not find how to
// see the Arabic only. Before, the verse Translation switch was halfway down
// the sheet, under a word-by-word "Translation" checkbox that changes nothing
// in the verse text.
//
// The switch hides the translation, the transliteration and word by word
// together. It applies where the app shows these aids: the reader's list view
// and the full player. Turning it off gives back the aids that the user had
// before (store/arabicOnlyStore.ts keeps them, persisted). The reader's page
// view always shows the Arabic text only, so there the switch is on and
// disabled, and a line under it says why; "View Type" below it changes the
// view.
//
// iOS (#1058): use NativeSwitch (a SwiftUI toggle), like the other switches
// of the sheet. React Native's iOS Switch (RCTSwitchComponentView, RN 0.86 to
// 0.88) sends a UISwitch change that UIKit defers after a drag without a null
// check of its event emitter. When the sheet unmounts the switch first, the
// app crashes (EXC_BAD_ACCESS at 0x30 in EventEmitter::dispatchEvent).
// Android keeps the React Native switch, which has no such crash.
import React from 'react';
import {
  Platform,
  Switch,
  Text,
  View,
  type ColorValue,
  type StyleProp,
  type TextStyle,
  type ViewStyle,
} from 'react-native';
import {useTranslation} from 'react-i18next';
import {NativeSwitch} from '@/components/native/NativeSwitch';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {useArabicOnlyStore, type ReadingAids} from '@/store/arabicOnlyStore';

export type {ReadingAids};

const NO_AIDS: ReadingAids = {
  showTranslation: false,
  showTransliteration: false,
  showWBW: false,
};

/** When nothing is saved: the translation, the reading aid of the English UI. */
const FALLBACK_AIDS: Partial<ReadingAids> = {showTranslation: true};

/** True when no reading aid shows: the text is Arabic only. */
export function showsArabicOnly(aids: ReadingAids): boolean {
  return !aids.showTranslation && !aids.showTransliteration && !aids.showWBW;
}

function currentAids(): ReadingAids {
  const {showTranslation, showTransliteration, showWBW} =
    useMushafSettingsStore.getState();
  return {showTranslation, showTransliteration, showWBW};
}

function restoreAids(saved: ReadingAids | null): void {
  useMushafSettingsStore.setState(
    saved && !showsArabicOnly(saved) ? saved : FALLBACK_AIDS,
  );
}

// TECH_DEBT #373: a tap before the saved set hydrates. A save made then is
// lost: the stored `savedAids` wins zustand's merge, and the #457 replay adds
// no key. So until the read comes back, the switch changes the aids at once
// and keeps the user's last choice here; the hydration then applies it once.
let pendingOn: boolean | null = null;
let pendingAids: ReadingAids | null = null;
let stopWaiting: (() => void) | null = null;

function applyPending(): void {
  stopWaiting?.();
  stopWaiting = null;
  const on = pendingOn;
  const aids = pendingAids;
  pendingOn = null;
  pendingAids = null;
  const store = useArabicOnlyStore.getState();
  if (on === true) {
    if (aids) store.setSavedAids(aids);
  } else if (on === false) {
    // The aids from before this session's first tap, else the saved set.
    restoreAids(aids ?? store.savedAids);
    store.setSavedAids(null);
  }
}

/**
 * On: save the aids that show now, then hide them all. Off: give back the
 * saved aids. When nothing is saved (or the saved set shows no aid), show the
 * translation, so that "off" always shows a reading aid.
 */
export function setArabicOnly(on: boolean): void {
  const {persist} = useArabicOnlyStore;
  if (!persist.hasHydrated()) {
    if (on) {
      const aids = currentAids();
      // Keep the first set that shows an aid: a second tap finds none.
      if (!pendingAids && !showsArabicOnly(aids)) pendingAids = aids;
      useMushafSettingsStore.setState(NO_AIDS);
    } else {
      // Show the aids now, also when the read never comes back.
      restoreAids(pendingAids ?? useArabicOnlyStore.getState().savedAids);
    }
    pendingOn = on;
    stopWaiting ??= persist.onFinishHydration(applyPending);
    return;
  }
  const saved = useArabicOnlyStore.getState();
  if (on) {
    const aids = currentAids();
    // Already Arabic only: keep the set that is saved from before.
    if (!showsArabicOnly(aids)) saved.setSavedAids(aids);
    useMushafSettingsStore.setState(NO_AIDS);
    return;
  }
  restoreAids(saved.savedAids);
  saved.setSavedAids(null);
}

/** The styles of the sheet (MushafSettingsContent), so the card matches. */
export interface ArabicOnlySwitchStyles {
  card: StyleProp<ViewStyle>;
  optionRow: StyleProp<ViewStyle>;
  optionLabel: StyleProp<TextStyle>;
  switchStyle: StyleProp<ViewStyle>;
  helperText: StyleProp<TextStyle>;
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
  const pageViewHelp = t('mushafSettings.arabicOnlyPageView');

  return (
    <View style={styles.card}>
      <View style={styles.optionRow}>
        <Text style={styles.optionLabel}>{label}</Text>
        {Platform.OS === 'ios' ? (
          <NativeSwitch
            accessibilityLabel={label}
            accessibilityHint={pageView ? pageViewHelp : undefined}
            testID="mushaf-arabic-only-switch"
            value={value}
            disabled={pageView}
            onValueChange={setArabicOnly}
            style={styles.switchStyle}
          />
        ) : (
          <Switch
            accessibilityLabel={label}
            accessibilityHint={pageView ? pageViewHelp : undefined}
            testID="mushaf-arabic-only-switch"
            trackColor={trackColor}
            thumbColor="#FFFFFF"
            ios_backgroundColor={trackColor.false}
            value={value}
            disabled={pageView}
            onValueChange={setArabicOnly}
            style={styles.switchStyle}
          />
        )}
      </View>
      {pageView && (
        <Text
          style={styles.helperText}
          testID="mushaf-arabic-only-page-view-help">
          {pageViewHelp}
        </Text>
      )}
    </View>
  );
};
