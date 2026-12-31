import React, {useMemo, useCallback, useEffect, useState} from 'react';
import {
  ActivityIndicator, // @ai
  Alert,
  View,
  Text,
  StyleSheet,
  Pressable,
  type StyleProp, // @ai
  type ViewStyle, // @ai
} from 'react-native';
import {NativeSwitch} from '@/components/native/NativeSwitch'; // @ai
import {moderateScale, verticalScale} from '@/utils/scale';
import {useTheme} from '@/hooks/useTheme';
import {Theme} from '@/utils/themeUtils';
import Color from 'color';
import {WbwTextOptions} from '@/components/settings/WbwTextOptions'; // @ai
import {
  GROUPED_CARD_RADIUS,
  SETTINGS_ROW_INSET,
} from '@/components/settings/SettingsList'; // @ai
import {Feather} from '@expo/vector-icons';
import {
  MushafPagePillIcon,
  ListViewPillIcon,
  HorizontalScrollPillIcon,
  VerticalScrollPillIcon,
  BookLayoutPillIcon,
  FullscreenPillIcon,
} from '@/components/Icons';
import {useTajweedStore} from '@/store/tajweedStore';
import {adjustableStep} from '@/utils/adjustableStep'; // @ai
import {tajweedColors} from '@/constants/tajweedColors';
import FormattedTextRenderer from '@/components/utils/FormattedText';
import {LinearGradient} from 'expo-linear-gradient';
import SkiaVerseText from '@/components/player/v2/PlayerContent/QuranView/SkiaVerseText';
import {mushafPreloadService} from '@/services/mushaf/MushafPreloadService';
import {useMushafFontMgr} from '@/hooks/useMushafFontMgr';
import {digitalKhattDataService} from '@/services/mushaf/DigitalKhattDataService';
import type {SkTypefaceFontProvider} from '@shopify/react-native-skia';
import type {IndexedTajweedData} from '@/utils/tajweedLoader';
import {getReadingThemeById} from '@/constants/readingThemes';
import {
  ALLAH_NAME_HIGHLIGHT_OPTIONS,
  getAllahNameHighlightColorHex,
} from '@/constants/mushafAllahHighlight';
import {getRewayahShortLabel} from '@/utils/rewayahLabels';
import branding from '@/config/branding';
import {
  ALL_REWAYAH_IDS,
  getDescription,
  getLongLabel,
  hasDiffData,
  hasTextData,
  type RewayahWithDiffs,
} from '@/services/rewayah/RewayahIdentity';
import {getRewayahDiffLegend} from '@/components/sheets/rewayahDiffLegend'; // @ai
import {
  chooseMushafRenderer,
  chooseMushafRewayah,
} from '@/components/sheets/rewayahSelection'; // @ai
import {
  useMushafSettingsStore,
  getActualFontSize,
  getDisplayValue,
  DISPLAY_MIN,
  DISPLAY_MAX,
  REWAYAH_FALLBACK_RENDERER_LABEL, // @ai
  getDkFontFamily, // @ai
  type MushafRenderer,
  type MushafScrollDirection,
  type MushafArabicTextWeight,
  type MushafAllahNameHighlightColor,
  type RewayahId,
} from '@/store/mushafSettingsStore';
import {useRecitationTrackingStore} from '@/store/recitationTrackingStore';
import {useRecitationModelUpdateStore} from '@/store/recitationModelUpdateStore';
import {localizedReleaseNote} from '@/services/recitation/v1/compatibility';
import {RECITATION_AVAILABLE} from '@/services/recitation/recitationAvailability';
import {
  recitationModelOnPhone,
  removeRecitationModel,
} from '@/services/recitation/RecitationTrackingService';
import {recitationLogDatabase} from '@/services/recitation/RecitationLogDatabase';
import {recitationDownloadMb} from '@/constants/recitation';
import {formatNumber} from '@/i18n/format';
// @ai-start
import {flipX, latinLetterSpacing} from '@/utils/rtl';
import {useTranslation} from 'react-i18next';
import {localizeDigits} from '@/i18n/format';
// @ai-end

import {
  getRenderedTranslationName,
  getTranslationPlainText,
} from '@/utils/translationLookup';

// --- Pre-cache Translation/Transliteration Data --- //
interface TransliterationData {
  [key: string]: {
    t: string;
  };
}

// Pre-load data outside component
let transliterationDataCache: TransliterationData | null = null;

try {
  transliterationDataCache = require('@/data/transliteration.json');
  console.log('[MushafSettingsContent] Transliteration data pre-cached');
} catch (error) {
  console.error('[MushafSettingsContent] Error pre-caching data:', error);
}

/** Derives theme-appropriate tajweed colors from the canonical constants.
 *  Dark mode: lighten colors for readability on dark backgrounds.
 *  Light mode: use canonical colors directly. */
const getThemedTajweedColors = (
  isDarkMode: boolean,
): {[key: string]: string} => {
  if (!isDarkMode) return tajweedColors;
  const themed: {[key: string]: string} = {};
  for (const [rule, hex] of Object.entries(tajweedColors)) {
    try {
      themed[rule] = Color(hex).lighten(0.3).saturate(0.1).toString();
    } catch {
      themed[rule] = hex;
    }
  }
  return themed;
};

// Simplified segment structure for the sample text
interface TajweedSampleSegment {
  text: string;
  rule: string | null;
}

// --- Font option data ---
// @ai-start
interface FontOption {
  value: MushafRenderer;
  key: 'dkV1' | 'dkV2' | 'dk1441' | 'indopak' | 'qcfV2';
}
// @ai-end

// @ai-start
const FONT_OPTIONS: FontOption[] = [
  {value: 'dk_v1', key: 'dkV1'},
  {value: 'dk_v2', key: 'dkV2'},
  {value: 'dk_1441', key: 'dk1441'},
  {value: 'dk_indopak', key: 'indopak'},
  {value: 'qcf_v2', key: 'qcfV2'},
];
// @ai-end

// @ai-start
const TEXT_WEIGHT_OPTIONS: readonly MushafArabicTextWeight[] = [
  'normal',
  'medium',
  'bold',
];
// @ai-end

// Internal reusable component for font size control
interface FontSizeControlProps {
  label: string;
  currentActualSize: number;
  onChange: (newActualSize: number) => void;
  theme: Theme;
  styles: ReturnType<typeof createStyles>;
  sampleText?: string;
  processedSampleSegments?: TajweedSampleSegment[];
  sampleFontFamily?: string;
  showTajweed?: boolean;
  skiaFontMgr?: SkTypefaceFontProvider | null;
  skiaFontFamily?: string;
  skiaVerseKey?: string;
  skiaIndexedTajweedData?: IndexedTajweedData | null;
  skiaArabicTextWeight?: MushafArabicTextWeight;
  showAllahNameHighlight?: boolean;
  allahNameHighlightColor?: string;
}

// @ai-start
const FontSizeControl: React.FC<FontSizeControlProps> = ({
  label,
  currentActualSize,
  onChange,
  theme,
  styles,
  sampleText,
  processedSampleSegments,
  sampleFontFamily,
  showTajweed,
  skiaFontMgr,
  skiaFontFamily,
  skiaVerseKey,
  skiaIndexedTajweedData,
  skiaArabicTextWeight = 'normal',
  showAllahNameHighlight = false,
  allahNameHighlightColor,
}) => {
  const {t} = useTranslation('settings');
  const themedColors = useMemo(
    () => getThemedTajweedColors(theme.isDarkMode),
    [theme.isDarkMode],
  );

  const useSkia = !!skiaFontMgr && !!skiaFontFamily;
  const [sampleWidth, setSampleWidth] = useState(0);
  const handleSampleLayout = useCallback(
    (e: {nativeEvent: {layout: {width: number}}}) => {
      setSampleWidth(e.nativeEvent.layout.width);
    },
    [],
  );

  const currentDisplayValue = getDisplayValue(currentActualSize);

  const handleDecrement = () => {
    const newDisplayValue = Math.max(DISPLAY_MIN, currentDisplayValue - 1);
    const newActualSize = getActualFontSize(newDisplayValue);
    onChange(newActualSize);
  };

  const handleIncrement = () => {
    const newDisplayValue = Math.min(DISPLAY_MAX, currentDisplayValue + 1);
    const newActualSize = getActualFontSize(newDisplayValue);
    onChange(newActualSize);
  };

  const isQPC = sampleFontFamily === 'Uthmani';
  const isArabic = isQPC;

  const memoizedSampleText = React.useMemo(() => {
    const sampleBaseStyle = {
      fontSize: moderateScale(currentActualSize),
      color: theme.colors.text,
      fontFamily: sampleFontFamily || 'Manrope-Regular',
    };

    if (useSkia && skiaVerseKey && sampleWidth > 0) {
      return (
        <SkiaVerseText
          verseKey={skiaVerseKey}
          fontMgr={skiaFontMgr!}
          fontFamily={skiaFontFamily!}
          fontSize={moderateScale(currentActualSize)}
          textColor={theme.colors.text}
          showTajweed={showTajweed ?? false}
          width={sampleWidth}
          indexedTajweedData={skiaIndexedTajweedData ?? null}
          arabicTextWeight={skiaArabicTextWeight}
          showAllahNameHighlight={showAllahNameHighlight}
          allahNameHighlightColor={allahNameHighlightColor}
        />
      );
    } else if (isQPC && processedSampleSegments) {
      return (
        <Text
          style={[
            styles.sampleTextBase,
            styles.arabicSampleText,
            sampleBaseStyle,
          ]}>
          {processedSampleSegments.map((segment, index) => {
            const color =
              showTajweed && segment.rule
                ? themedColors[segment.rule] || theme.colors.text
                : theme.colors.text;
            return (
              <Text key={`sample-${index}`} style={{color}}>
                {segment.text}
              </Text>
            );
          })}
        </Text>
      );
    } else if (!isArabic && sampleText) {
      return (
        <FormattedTextRenderer text={sampleText} baseStyle={sampleBaseStyle} />
      );
    } else {
      return (
        <Text style={sampleBaseStyle}>{t('mushafSettings.loadingSample')}</Text>
      );
    }
  }, [
    currentActualSize,
    theme.colors.text,
    sampleFontFamily,
    useSkia,
    skiaVerseKey,
    skiaFontMgr,
    skiaFontFamily,
    skiaIndexedTajweedData,
    skiaArabicTextWeight,
    showAllahNameHighlight,
    allahNameHighlightColor,
    sampleWidth,
    isQPC,
    processedSampleSegments,
    sampleText,
    isArabic,
    styles.sampleTextBase,
    styles.arabicSampleText,
    showTajweed,
    themedColors,
    t,
  ]);

  return (
    <View>
      <View style={styles.fontSizeControlRow}>
        <Text style={styles.optionLabel}>{label}</Text>
        {/* @ai-start */}
        {/* One adjustable control for VoiceOver/TalkBack: swipe up or down
            to change the size, instead of two unlabeled +/- buttons. */}
        <View
          style={styles.fontSizeAdjuster}
          accessible
          accessibilityRole="adjustable"
          accessibilityLabel={label}
          accessibilityValue={{
            min: DISPLAY_MIN,
            max: DISPLAY_MAX,
            now: currentDisplayValue,
            text: localizeDigits(currentDisplayValue),
          }}
          accessibilityActions={[{name: 'increment'}, {name: 'decrement'}]}
          onAccessibilityAction={e => {
            const next = adjustableStep(
              e.nativeEvent.actionName,
              currentDisplayValue,
              DISPLAY_MIN,
              DISPLAY_MAX,
            );
            if (next !== null) onChange(getActualFontSize(next));
          }}>
          {/* @ai-end */}
          <Pressable
            onPress={handleDecrement}
            hitSlop={10}
            disabled={currentDisplayValue <= DISPLAY_MIN}
            style={({pressed}) => [
              styles.fontSizeButton,
              currentDisplayValue <= DISPLAY_MIN &&
                styles.fontSizeButtonDisabled,
              pressed && styles.fontSizeButtonPressed,
            ]}>
            <Feather
              name="minus"
              size={moderateScale(16)}
              color={
                currentDisplayValue <= DISPLAY_MIN
                  ? Color(theme.colors.textSecondary).alpha(0.3).toString()
                  : theme.colors.text
              }
            />
          </Pressable>
          <Text style={styles.fontSizeValue}>
            {localizeDigits(currentDisplayValue)}
          </Text>
          <Pressable
            onPress={handleIncrement}
            hitSlop={10}
            disabled={currentDisplayValue >= DISPLAY_MAX}
            style={({pressed}) => [
              styles.fontSizeButton,
              currentDisplayValue >= DISPLAY_MAX &&
                styles.fontSizeButtonDisabled,
              pressed && styles.fontSizeButtonPressed,
            ]}>
            <Feather
              name="plus"
              size={moderateScale(16)}
              color={
                currentDisplayValue >= DISPLAY_MAX
                  ? Color(theme.colors.textSecondary).alpha(0.3).toString()
                  : theme.colors.text
              }
            />
          </Pressable>
        </View>
      </View>
      <View
        onLayout={useSkia ? handleSampleLayout : undefined}
        style={[
          styles.sampleTextContainer,
          isArabic && styles.arabicSampleTextContainer,
        ]}>
        {memoizedSampleText}
      </View>
    </View>
  );
};
// @ai-end

// Custom TajweedToggle component
interface TajweedToggleProps {
  value: boolean;
  onValueChange: () => void;
  theme: Theme;
  disabled?: boolean;
}

// @ai-start
const TajweedToggle: React.FC<TajweedToggleProps> = ({
  value,
  onValueChange,
  theme,
  disabled = false,
}) => {
  const {t} = useTranslation('settings');
  const themedColors = useMemo(
    () => getThemedTajweedColors(theme.isDarkMode),
    [theme.isDarkMode],
  );

  const coloredGradient = React.useMemo(
    () =>
      [
        themedColors.madda_necessary,
        themedColors.madda_obligatory_mottasel,
        themedColors.madda_permissible,
        themedColors.madda_normal,
        themedColors.ghunnah,
        themedColors.qalaqah,
        themedColors.idgham_mutajanisayn,
      ] as const,
    [themedColors],
  );

  const monochromeGradient = React.useMemo(
    () =>
      [
        Color(theme.colors.textSecondary).alpha(0.2).toString(),
        Color(theme.colors.textSecondary).alpha(0.1).toString(),
      ] as const,
    [theme.colors.textSecondary],
  );

  const gradientColors =
    !disabled && value ? coloredGradient : monochromeGradient;

  const toggleStyle = {
    flexDirection: 'row',
    alignItems: 'center',
    backgroundColor: Color(theme.colors.text).alpha(0.04).toString(),
    borderRadius: moderateScale(16),
    padding: moderateScale(4),
    paddingHorizontal: moderateScale(8),
    overflow: 'hidden',
    opacity: disabled ? 0.5 : 1,
  } as const;

  const barStyle = {
    height: moderateScale(8),
    width: moderateScale(50),
    borderRadius: moderateScale(4),
    marginRight: moderateScale(6),
  } as const;

  const textContainerStyle = {
    minWidth: moderateScale(30),
    alignItems: 'center' as const,
  };

  const textStyle = {
    fontSize: moderateScale(13),
    fontFamily: 'Manrope-SemiBold',
    color: !disabled && value ? theme.colors.text : theme.colors.textSecondary,
  } as const;

  return (
    <Pressable
      onPress={onValueChange}
      style={toggleStyle}
      disabled={disabled}
      accessibilityRole="switch" // @ai
      accessibilityLabel={t('mushafSettings.tajweedColoring')} // @ai
      accessibilityState={{checked: !disabled && value, disabled}}>
      <LinearGradient
        colors={
          gradientColors.length >= 2
            ? gradientColors
            : [theme.colors.text, theme.colors.text]
        }
        start={{x: 0, y: 0}}
        end={{x: 1, y: 0}}
        style={barStyle}
      />
      <View style={textContainerStyle}>
        <Text style={textStyle}>
          {!disabled && value
            ? t('mushafSettings.on')
            : t('mushafSettings.off')}
        </Text>
      </View>
    </Pressable>
  );
};
// @ai-end

interface TextWeightControlProps {
  value: MushafArabicTextWeight;
  onChange: (value: MushafArabicTextWeight) => void;
  styles: ReturnType<typeof createStyles>;
  theme: Theme;
}

// @ai-start
const TextWeightControl: React.FC<TextWeightControlProps> = ({
  value,
  onChange,
  styles,
  theme,
}) => {
  const {t} = useTranslation('settings');
  return (
    <View style={styles.card}>
      {TEXT_WEIGHT_OPTIONS.map((option, idx) => {
        const isSelected = value === option;
        return (
          <React.Fragment key={option}>
            {idx > 0 && <View style={styles.divider} />}
            <Pressable
              style={[styles.radioRow]}
              onPress={() => onChange(option)}
              accessibilityRole="radio" // @ai
              accessibilityState={{checked: isSelected}}>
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
                  {t(`mushafSettings.weights.${option}.label`)}
                </Text>
                <Text style={styles.radioDescription}>
                  {t(`mushafSettings.weights.${option}.description`)}
                </Text>
              </View>
              {isSelected && (
                <Feather
                  name="check"
                  size={moderateScale(18)}
                  color={Color(theme.colors.text).alpha(0.7).toString()}
                />
              )}
            </Pressable>
          </React.Fragment>
        );
      })}
    </View>
  );
};
// @ai-end

interface RecitationModelControlProps {
  styles: ReturnType<typeof createStyles>;
  theme: Theme;
}

// Follow my recitation is always on; this shows the downloaded model's
// state, surfaces Cloud OTA updates when available, and lets the user remove
// the model to free space.
const RecitationModelControl: React.FC<RecitationModelControlProps> = ({
  styles,
  theme,
}) => {
  const {t, i18n} = useTranslation(['settings', 'common']);
  const status = useRecitationTrackingStore(s => s.status);
  const progress = useRecitationTrackingStore(s => s.downloadProgress);
  const [downloaded, setDownloaded] = useState<boolean | null>(null);
  const follower = useMushafSettingsStore(s => s.recitationEngine);
  const [sizeMb, setSizeMb] = useState(recitationDownloadMb(follower));
  const installedVersion = useRecitationModelUpdateStore(
    s => s.installedVersion,
  );
  const availableUpdate = useRecitationModelUpdateStore(s => s.availableUpdate);
  const updateStatus = useRecitationModelUpdateStore(s => s.updateStatus);
  const updateProgress = useRecitationModelUpdateStore(s => s.updateProgress);
  const checkForUpdate = useRecitationModelUpdateStore(s => s.checkForUpdate);
  const refreshInstalledState = useRecitationModelUpdateStore(
    s => s.refreshInstalledState,
  );
  const applyUpdate = useRecitationModelUpdateStore(s => s.applyUpdate);
  const size = formatNumber(sizeMb);

  const isUpdating =
    updateStatus === 'downloading' ||
    updateStatus === 'verifying' ||
    updateStatus === 'applying';
  const busyTaking = status === 'listening' || status === 'paused';

  useEffect(() => {
    let cancelled = false;
    recitationModelOnPhone(follower).then(onPhone => {
      if (cancelled) return;
      setDownloaded(onPhone.downloaded);
      setSizeMb(onPhone.sizeMb);
    });
    if (follower === 'v1') {
      void checkForUpdate({force: true});
    }
    return () => {
      cancelled = true;
    };
  }, [status, follower, updateStatus, checkForUpdate]);

  function confirmRemove(): void {
    Alert.alert(
      t('mushafSettings.recitation.removeTitle'),
      t('mushafSettings.recitation.removeMessage', {size}),
      [
        {text: t('common:actions.cancel'), style: 'cancel'},
        {
          text: t('common:actions.remove'),
          style: 'destructive',
          onPress: () => {
            removeRecitationModel().then(() => {
              setDownloaded(false);
              setSizeMb(recitationDownloadMb(follower));
              void refreshInstalledState();
            });
          },
        },
      ],
    );
  }

  const modelLabel =
    status === 'downloading'
      ? t('mushafSettings.recitation.modelDownloading', {
          percent: localizeDigits(Math.round(progress * 100)),
        })
      : updateStatus === 'downloading'
        ? t('mushafSettings.recitation.modelDownloading', {
            percent: localizeDigits(Math.round(updateProgress * 100)),
          })
        : updateStatus === 'verifying'
          ? t('mushafSettings.recitation.modelVerifying')
          : updateStatus === 'applying'
            ? t('mushafSettings.recitation.modelApplying')
            : downloaded
              ? follower === 'v1' && installedVersion
                ? t('mushafSettings.recitation.modelDownloadedWithVersion', {
                    version: installedVersion,
                    size,
                  })
                : t('mushafSettings.recitation.modelDownloaded', {size})
              : t('mushafSettings.recitation.modelNotDownloaded', {size});

  const showUpdateRow =
    follower === 'v1' && downloaded === true && availableUpdate !== null;
  const updateNote = showUpdateRow
    ? localizedReleaseNote(availableUpdate.releaseNotes, i18n.language)
    : null;

  return (
    <View style={styles.card}>
      <View style={styles.optionRow}>
        <Text style={styles.optionLabel}>
          {t('mushafSettings.recitation.modelLabel')}
        </Text>
        <View style={styles.recitationModelState}>
          {(status === 'downloading' || isUpdating) && (
            <ActivityIndicator size="small" color={theme.colors.text} />
          )}
          <Text style={styles.recitationModelLabel}>{modelLabel}</Text>
          {downloaded && status !== 'downloading' && !isUpdating && (
            <Pressable
              onPress={confirmRemove}
              hitSlop={8}
              accessibilityRole="button"
              accessibilityLabel={t('mushafSettings.recitation.removeModel')}>
              <Feather
                name="minus-circle"
                size={moderateScale(18)}
                color={Color(theme.colors.text).alpha(0.6).toString()}
              />
            </Pressable>
          )}
        </View>
      </View>
      <Text style={styles.helperText}>
        {t('mushafSettings.recitation.modelHelper')}
      </Text>
      {showUpdateRow && (
        <>
          <View style={styles.divider} />
          <View style={styles.recitationUpdateRow}>
            <View style={styles.recitationUpdateInfo}>
              <Text style={styles.optionLabel}>
                {t('mushafSettings.recitation.updateAvailableTitle', {
                  version: availableUpdate.targetVersion,
                })}
              </Text>
              {updateNote ? (
                <Text
                  style={styles.recitationUpdateNote}
                  numberOfLines={2}>
                  {updateNote}
                </Text>
              ) : null}
              {updateStatus === 'error' ? (
                <Text style={styles.recitationUpdateError}>
                  {t('mushafSettings.recitation.updateFailed')}
                </Text>
              ) : (
                <Text style={styles.recitationModelLabel}>
                  {t('mushafSettings.recitation.updateSize', {
                    size: formatNumber(availableUpdate.downloadMb),
                  })}
                </Text>
              )}
            </View>
            <Pressable
              onPress={() => void applyUpdate()}
              disabled={isUpdating || busyTaking}
              style={[
                styles.recitationUpdateButton,
                (isUpdating || busyTaking) &&
                  styles.recitationUpdateButtonDisabled,
              ]}
              accessibilityRole="button">
              <Text style={styles.recitationUpdateButtonText}>
                {updateStatus === 'error'
                  ? t('mushafSettings.recitation.retryUpdate')
                  : t('mushafSettings.recitation.updateNow')}
              </Text>
            </Pressable>
          </View>
        </>
      )}
      <RecitationHistoryRow styles={styles} />
    </View>
  );
};

// The recitation log (services/recitation/RecitationLogDatabase) can be
// cleared here; it never leaves the phone.
const RecitationHistoryRow: React.FC<{
  styles: ReturnType<typeof createStyles>;
}> = ({styles}) => {
  const {t} = useTranslation(['settings', 'common']);

  function confirmClear(): void {
    Alert.alert(
      t('mushafSettings.recitation.historyConfirmTitle'),
      t('mushafSettings.recitation.historyConfirmMessage'),
      [
        {text: t('common:actions.cancel'), style: 'cancel'},
        {
          text: t('common:actions.clear'),
          style: 'destructive',
          onPress: () => {
            recitationLogDatabase.clearHistory().catch(error => {
              console.warn('[recitation] could not clear the history', error);
            });
          },
        },
      ],
    );
  }

  return (
    <>
      <View style={styles.optionRow}>
        <Text style={styles.optionLabel}>
          {t('mushafSettings.recitation.historyLabel')}
        </Text>
        <Pressable
          onPress={confirmClear}
          hitSlop={8}
          accessibilityRole="button">
          <Text style={styles.recitationModelLabel}>
            {t('common:actions.clear')}
          </Text>
        </Pressable>
      </View>
      <Text style={styles.helperText}>
        {t('mushafSettings.recitation.historyHelper')}
      </Text>
    </>
  );
};

interface AllahNameColorControlProps {
  value: MushafAllahNameHighlightColor;
  onChange: (value: MushafAllahNameHighlightColor) => void;
  styles: ReturnType<typeof createStyles>;
  theme: Theme;
}

const AllahNameColorControl: React.FC<AllahNameColorControlProps> = ({
  value,
  onChange,
  styles,
  theme,
}) => (
  <View style={styles.colorPickerRow}>
    {ALLAH_NAME_HIGHLIGHT_OPTIONS.map(option => {
      const color = theme.isDarkMode ? option.dark : option.light;
      const isActive = value === option.id;
      return (
        <Pressable
          key={option.id}
          style={[
            styles.colorSwatch,
            {backgroundColor: color},
            isActive && styles.colorSwatchActive,
          ]}
          onPress={() => onChange(option.id)}
          accessibilityRole="radio" // @ai
          accessibilityLabel={option.label} // @ai
          accessibilityState={{checked: isActive}}>
          {isActive ? (
            <Feather
              name="check"
              size={moderateScale(16)}
              color={Color('#111111')
                .alpha(theme.isDarkMode ? 0.9 : 0.75)
                .toString()}
            />
          ) : null}
        </Pressable>
      );
    })}
  </View>
);

interface MushafSettingsContentProps {
  containerStyle?: object;
  showTitle?: boolean;
  context?: 'mushaf' | 'player';
  onOpenThemePicker?: () => void;
  /** What the content sits on: a Settings page or a sheet. @ai */
  surface?: 'page' | 'sheet';
}

// @ai-start
export const MushafSettingsContent: React.FC<MushafSettingsContentProps> = ({
  containerStyle,
  showTitle = true,
  context,
  onOpenThemePicker,
  surface = 'page',
}) => {
  const {theme, themeMode} = useTheme();
  const {t} = useTranslation('settings');
  const styles = useMemo(
    () => createStyles(theme, surface === 'sheet'),
    [theme, surface],
  );
  const {indexedTajweedData, isLoading: isTajweedLoading} = useTajweedStore();

  const {
    showTranslation,
    showTransliteration,
    showTajweed,
    arabicFontSize,
    translationFontSize,
    transliterationFontSize,
    arabicTextWeight,
    showAllahNameHighlight,
    allahNameHighlightColor,
    toggleTranslation,
    toggleTransliteration,
    toggleTajweed,
    setArabicFontSize,
    setTranslationFontSize,
    setTransliterationFontSize,
    setArabicTextWeight,
    mushafRenderer,
    pageLayout,
    setPageLayout,
    viewMode,
    setViewMode,
    scrollDirection,
    setScrollDirection,
    showWBW,
    showThemes,
    showCommunityReflections,
    toggleWBW,
    toggleAllahNameHighlight,
    toggleThemes,
    toggleCommunityReflections,
    recitationCheckMistakes,
    recitationCheckTashkeel,
    recitationCheckTajweed,
    recitationMistakeHaptics,
    toggleRecitationCheckMistakes,
    toggleRecitationCheckTashkeel,
    toggleRecitationCheckTajweed,
    toggleRecitationMistakeHaptics,
    lightThemeId,
    darkThemeId,
    rewayah,
    showRewayahDiffs,
    toggleRewayahDiffs,
    setAllahNameHighlightColor,
    selectedTranslationId,
  } = useMushafSettingsStore();

  const verseKey = '1:1';
  const isQCF1440 = mushafRenderer === 'qcf_v2';
  const hafsOnlyFontDescription = t('mushafSettings.hafsOnlyFont', {
    rewayah: getRewayahShortLabel(rewayah),
  }); // @ai
  // @ai-start
  // Tajweed colors are Hafs rules and are never drawn on another rewayah's
  // text, so the toggle only applies while reading Hafs.
  const hafsOnlyTajweedDescription = t('mushafSettings.hafsOnlyTajweed', {
    rewayah: getRewayahShortLabel(rewayah),
  });
  // @ai-end
  const allahNameHighlightHex = getAllahNameHighlightColorHex(
    allahNameHighlightColor,
    theme.isDarkMode,
  );

  // The sample is the Uthmani words: in Madani 1421 under IndoPak too.
  const dkFontFamily = getDkFontFamily(mushafRenderer, rewayah); // @ai
  const subscribedFontMgr = useMushafFontMgr();
  const fontMgr =
    mushafPreloadService.initialized && digitalKhattDataService.initialized
      ? subscribedFontMgr
      : null;

  // The shown edition's 1:1 as plain text; the bundled Clear Quran until a
  // downloaded edition is loaded.
  const actualTranslationText = useMemo(
    () =>
      getTranslationPlainText(verseKey, selectedTranslationId) ||
      t('mushafSettings.translationError'),
    [selectedTranslationId, t],
  );

  const actualTransliterationText = useMemo(
    () =>
      transliterationDataCache?.[verseKey]?.t ||
      t('mushafSettings.transliterationError'),
    [t],
  );

  const flatVerseSegments = useMemo(() => {
    if (isTajweedLoading || !indexedTajweedData?.[verseKey]) return undefined;
    const verseWords = indexedTajweedData[verseKey];
    return verseWords.flatMap((wordData, wordIndex) => {
      const segments = wordData.segments.map(segment => ({
        text: segment.text,
        rule: segment.rule,
      }));
      if (wordIndex < verseWords.length - 1) {
        segments.push({text: ' ', rule: null});
      }
      return segments;
    });
  }, [indexedTajweedData, verseKey, isTajweedLoading]);

  // @ai-start
  // chooseMushafRenderer (rewayahSelection.ts) refuses IndoPak for another
  // rewayah (its row is disabled too); every other font takes any rewayah.
  const handleFontSelect = useCallback(async (value: MushafRenderer) => {
    await chooseMushafRenderer(value);
  }, []);
  // @ai-end

  // @ai-start
  // Loads the new words DB before the store changes (so React re-renders with
  // the right text and layout in place), ignores taps a newer tap overtook,
  // and on a failure keeps the store on the rewayah the data service still
  // serves and says so (components/sheets/rewayahSelection.ts). Rewayat
  // without bundled text are refused there too.
  const handleRewayahSelect = useCallback(async (value: RewayahId) => {
    await chooseMushafRewayah(value);
  }, []);
  // @ai-end

  return (
    <View style={[styles.container, containerStyle]}>
      {showTitle && (
        <Text style={styles.title}>{t('mushafSettings.title')}</Text>
      )}
      {/* @ai-start */}
      <RewayahFallbackBanner />
      {/* @ai-end */}

      {/* VIEW TYPE Section (hidden from player context) */}
      {context !== 'player' && (
        <>
          <Text style={styles.sectionHeader}>
            {t('mushafSettings.viewTypeHeader')}
          </Text>
          <View style={styles.card}>
            <Pressable
              style={[styles.settingRow]}
              onPress={() => setViewMode('mushaf')}
              accessibilityRole="radio" // @ai
              accessibilityState={{checked: viewMode === 'mushaf'}}>
              <MushafPagePillIcon
                size={moderateScale(20)}
                color={Color(theme.colors.text).alpha(0.7).toString()}
              />
              <Text style={styles.settingRowLabel}>
                {t('mushafSettings.viewMushaf')}
              </Text>
              {viewMode === 'mushaf' && (
                <Feather
                  name="check"
                  size={moderateScale(18)}
                  color={Color(theme.colors.text).alpha(0.7).toString()}
                />
              )}
            </Pressable>
            <View style={styles.divider} />
            <Pressable
              style={[styles.settingRow]}
              onPress={() => setViewMode('list')}
              accessibilityRole="radio" // @ai
              accessibilityState={{checked: viewMode === 'list'}}>
              <ListViewPillIcon
                size={moderateScale(20)}
                color={Color(theme.colors.text).alpha(0.7).toString()}
              />
              <Text style={styles.settingRowLabel}>
                {t('mushafSettings.viewList')}
              </Text>
              {viewMode === 'list' && (
                <Feather
                  name="check"
                  size={moderateScale(18)}
                  color={Color(theme.colors.text).alpha(0.7).toString()}
                />
              )}
            </Pressable>
          </View>

          <Text style={styles.sectionHeader}>
            {t('mushafSettings.scrollDirectionHeader')}
          </Text>
          <View style={styles.card}>
            <Pressable
              style={[styles.settingRow]}
              onPress={() => setScrollDirection('horizontal')}
              accessibilityRole="radio" // @ai
              accessibilityState={{checked: scrollDirection === 'horizontal'}}>
              <HorizontalScrollPillIcon
                size={moderateScale(20)}
                color={Color(theme.colors.text).alpha(0.7).toString()}
              />
              <Text style={styles.settingRowLabel}>
                {t('mushafSettings.horizontal')}
              </Text>
              {scrollDirection === 'horizontal' && (
                <Feather
                  name="check"
                  size={moderateScale(18)}
                  color={Color(theme.colors.text).alpha(0.7).toString()}
                />
              )}
            </Pressable>
            <View style={styles.divider} />
            <Pressable
              style={[styles.settingRow]}
              onPress={() => setScrollDirection('vertical')}
              accessibilityRole="radio" // @ai
              accessibilityState={{checked: scrollDirection === 'vertical'}}>
              <VerticalScrollPillIcon
                size={moderateScale(20)}
                color={Color(theme.colors.text).alpha(0.7).toString()}
              />
              <Text style={styles.settingRowLabel}>
                {t('mushafSettings.vertical')}
              </Text>
              {scrollDirection === 'vertical' && (
                <Feather
                  name="check"
                  size={moderateScale(18)}
                  color={Color(theme.colors.text).alpha(0.7).toString()}
                />
              )}
            </Pressable>
          </View>

          {/* PAGE DESIGN: only in mushaf view + horizontal */}
          {viewMode === 'mushaf' && scrollDirection === 'horizontal' && (
            <>
              <Text style={styles.sectionHeader}>
                {t('mushafSettings.pageDesignHeader')}
              </Text>
              <View style={styles.card}>
                <Pressable
                  style={[styles.settingRow]}
                  onPress={() => setPageLayout('fullscreen')}
                  accessibilityRole="radio" // @ai
                  accessibilityState={{checked: pageLayout === 'fullscreen'}}>
                  <FullscreenPillIcon
                    size={moderateScale(20)}
                    color={Color(theme.colors.text).alpha(0.7).toString()}
                  />
                  <Text style={styles.settingRowLabel}>
                    {t('mushafSettings.fullscreen')}
                  </Text>
                  {pageLayout === 'fullscreen' && (
                    <Feather
                      name="check"
                      size={moderateScale(18)}
                      color={Color(theme.colors.text).alpha(0.7).toString()}
                    />
                  )}
                </Pressable>
                <View style={styles.divider} />
                <Pressable
                  style={[styles.settingRow]}
                  onPress={() => setPageLayout('book')}
                  accessibilityRole="radio" // @ai
                  accessibilityState={{checked: pageLayout === 'book'}}>
                  <BookLayoutPillIcon
                    size={moderateScale(20)}
                    color={Color(theme.colors.text).alpha(0.7).toString()}
                  />
                  <Text style={styles.settingRowLabel}>
                    {t('mushafSettings.book')}
                  </Text>
                  {pageLayout === 'book' && (
                    <Feather
                      name="check"
                      size={moderateScale(18)}
                      color={Color(theme.colors.text).alpha(0.7).toString()}
                    />
                  )}
                </Pressable>
              </View>
            </>
          )}
        </>
      )}

      {/* READING THEME Section */}
      <Text style={styles.sectionHeader}>
        {t('mushafSettings.readingThemeHeader')}
      </Text>
      <View style={styles.card}>
        <Pressable style={[styles.settingRow]} onPress={onOpenThemePicker}>
          <Text style={styles.settingRowLabel}>
            {themeMode === 'system'
              ? t('mushafSettings.system')
              : (getReadingThemeById(
                  themeMode === 'light' ? lightThemeId : darkThemeId,
                )?.name ?? t('mushafSettings.system'))}
          </Text>
          <Feather
            name="chevron-right"
            size={moderateScale(18)}
            color={Color(theme.colors.text).alpha(0.2).toString()}
            style={flipX}
          />
        </Pressable>
      </View>

      {/* Word-by-word preferences also apply to the verse and word sheets. */}
      <Text style={styles.sectionHeader}>
        {t('mushafSettings.wordByWordHeader')}
      </Text>
      <View style={styles.card}>
        {context !== 'player' && viewMode === 'list' && (
          <>
            <View style={styles.optionRow}>
              <Text style={styles.optionLabel}>
                {t('mushafSettings.wordByWord')}
              </Text>
              <NativeSwitch
                onValueChange={toggleWBW}
                value={showWBW}
                style={styles.switchStyle}
              />
            </View>
            <View style={styles.divider} />
          </>
        )}
        {/* Meanings and transliteration rows, and the meanings language. @ai */}
        <WbwTextOptions styles={styles} theme={theme} />
      </View>

      {/* Translation/Transliteration Section (shown in player context OR list view mode) */}
      {(context !== 'mushaf' || viewMode === 'list') && (
        <>
          <View style={styles.card}>
            <FontSizeControl
              label={t('mushafSettings.arabicFontSize')}
              currentActualSize={arabicFontSize}
              onChange={setArabicFontSize}
              theme={theme}
              styles={styles}
              processedSampleSegments={flatVerseSegments}
              sampleFontFamily={'Uthmani'}
              showTajweed={showTajweed}
              skiaFontMgr={fontMgr}
              skiaFontFamily={dkFontFamily}
              skiaVerseKey={verseKey}
              skiaIndexedTajweedData={indexedTajweedData}
              skiaArabicTextWeight={arabicTextWeight}
              showAllahNameHighlight={showAllahNameHighlight}
              allahNameHighlightColor={allahNameHighlightHex}
            />
          </View>

          <View style={styles.card}>
            <View style={styles.optionRow}>
              <Text style={styles.optionLabel}>
                {t('mushafSettings.transliteration')}
              </Text>
              <NativeSwitch
                onValueChange={toggleTransliteration}
                value={showTransliteration}
                style={styles.switchStyle}
              />
            </View>
            {showTransliteration && (
              <>
                <View style={styles.divider} />
                <FontSizeControl
                  label={t('mushafSettings.fontSize')}
                  currentActualSize={transliterationFontSize}
                  onChange={setTransliterationFontSize}
                  theme={theme}
                  styles={styles}
                  sampleText={actualTransliterationText}
                  sampleFontFamily="Manrope-Regular"
                />
              </>
            )}
          </View>

          <View style={styles.card}>
            <View style={styles.optionRow}>
              <Text style={styles.optionLabel}>
                {t('mushafSettings.translation')}
              </Text>
              <NativeSwitch
                onValueChange={toggleTranslation}
                value={showTranslation}
                style={styles.switchStyle}
              />
            </View>
            <Text style={styles.helperText}>
              {t('mushafSettings.translationSource', {
                name: getRenderedTranslationName(selectedTranslationId),
              })}
            </Text>
            {showTranslation && (
              <>
                <View style={styles.divider} />
                <FontSizeControl
                  label={t('mushafSettings.fontSize')}
                  currentActualSize={translationFontSize}
                  onChange={setTranslationFontSize}
                  theme={theme}
                  styles={styles}
                  sampleText={actualTranslationText}
                  sampleFontFamily="Manrope-Regular"
                />
              </>
            )}
          </View>
        </>
      )}

      {/* TEXT THICKNESS Section */}
      <Text style={styles.sectionHeader}>
        {t('mushafSettings.textThicknessHeader')}
      </Text>
      <TextWeightControl
        value={arabicTextWeight}
        onChange={setArabicTextWeight}
        styles={styles}
        theme={theme}
      />

      <Text style={styles.sectionHeader}>
        {t('mushafSettings.divineNamesHeader')}
      </Text>
      <View style={styles.card}>
        <View style={styles.optionRow}>
          <Text style={styles.optionLabel}>
            {t('mushafSettings.highlightAllah')}
          </Text>
          <NativeSwitch
            onValueChange={toggleAllahNameHighlight}
            value={showAllahNameHighlight}
            style={styles.switchStyle}
          />
        </View>
        <Text style={styles.helperText}>
          {t('mushafSettings.highlightAllahHelper')}
        </Text>
        {showAllahNameHighlight && (
          <>
            <View style={styles.divider} />
            <AllahNameColorControl
              value={allahNameHighlightColor}
              onChange={setAllahNameHighlightColor}
              styles={styles}
              theme={theme}
            />
          </>
        )}
      </View>

      {/* THEMES Section */}
      <View style={styles.card}>
        <View style={styles.optionRow}>
          <Text style={styles.optionLabel}>
            {t('mushafSettings.thematicHighlighting')}
          </Text>
          <NativeSwitch
            onValueChange={toggleThemes}
            value={showThemes}
            style={styles.switchStyle}
          />
        </View>
        <Text style={styles.helperText}>
          {t('mushafSettings.thematicHelper')}
        </Text>
      </View>

      {/* RFC-018 — COMMUNITY REFLECTIONS toggle. Gated on BOTH the provider and
          the inline render slot: the helper text promises the under-each-ayah
          display, which only `ayahCommunityReflectionsComponent` provides. A
          fork that ships only a provider (action-sheet surface, no inline slot)
          gets no toggle whose description does nothing. Bayaan wires both
          (QuranReflect, see config/branding.js). */}
      {branding.communityReflectionsProvider != null &&
        branding.ayahCommunityReflectionsComponent != null && (
          <View style={styles.card}>
            <View style={styles.optionRow}>
              <Text style={styles.optionLabel}>
                {t('mushafSettings.communityReflections')}
              </Text>
              <NativeSwitch
                onValueChange={toggleCommunityReflections}
                value={showCommunityReflections}
                style={styles.switchStyle}
              />
            </View>
            <Text style={styles.helperText}>
              {t('mushafSettings.communityReflectionsHelper')}
            </Text>
          </View>
        )}

      {RECITATION_AVAILABLE && context !== 'player' && (
        <>
          <Text style={styles.sectionHeader}>
            {t('mushafSettings.recitationHeader')}
          </Text>
          <View style={styles.card}>
            <View style={styles.optionRow}>
              <Text style={styles.optionLabel}>
                {t('mushafSettings.recitation.checkLabel')}
              </Text>
              <NativeSwitch
                onValueChange={toggleRecitationCheckMistakes}
                value={recitationCheckMistakes}
                style={styles.switchStyle}
              />
            </View>
            <Text style={styles.helperText}>
              {t('mushafSettings.recitation.checkHelper')}
            </Text>
            {recitationCheckMistakes && (
              <>
                <View style={styles.divider} />
                <View style={styles.optionRow}>
                  <View style={styles.optionLabelWithBadge}>
                    <Text style={styles.optionLabel}>
                      {t('mushafSettings.recitation.tashkeelLabel')}
                    </Text>
                    <View
                      style={[
                        styles.stabilityBadge,
                        styles.stabilityBadgeBeta,
                      ]}>
                      <Text
                        style={[
                          styles.stabilityBadgeText,
                          styles.stabilityBadgeBetaText,
                        ]}>
                        {t('mushafSettings.recitation.betaBadge')}
                      </Text>
                    </View>
                  </View>
                  <NativeSwitch
                    onValueChange={toggleRecitationCheckTashkeel}
                    value={recitationCheckTashkeel}
                    style={styles.switchStyle}
                  />
                </View>
                <Text style={styles.helperText}>
                  {t('mushafSettings.recitation.tashkeelHelper')}
                </Text>

                <View style={styles.divider} />
                <View style={styles.optionRow}>
                  <View style={styles.optionLabelWithBadge}>
                    <Text style={styles.optionLabel}>
                      {t('mushafSettings.recitation.tajweedLabel')}
                    </Text>
                    <View
                      style={[
                        styles.stabilityBadge,
                        styles.stabilityBadgeAlpha,
                      ]}>
                      <Text
                        style={[
                          styles.stabilityBadgeText,
                          styles.stabilityBadgeAlphaText,
                        ]}>
                        {t('mushafSettings.recitation.alphaBadge')}
                      </Text>
                    </View>
                  </View>
                  <NativeSwitch
                    onValueChange={toggleRecitationCheckTajweed}
                    value={recitationCheckTajweed}
                    style={styles.switchStyle}
                  />
                </View>
                <Text style={styles.helperText}>
                  {t('mushafSettings.recitation.tajweedHelper')}
                </Text>

                <View style={styles.divider} />
                <View style={styles.optionRow}>
                  <Text style={styles.optionLabel}>
                    {t('mushafSettings.recitation.hapticsLabel')}
                  </Text>
                  <NativeSwitch
                    onValueChange={toggleRecitationMistakeHaptics}
                    value={recitationMistakeHaptics}
                    style={styles.switchStyle}
                  />
                </View>
              </>
            )}
          </View>
          <RecitationModelControl styles={styles} theme={theme} />
        </>
      )}

      {/* FONT Section */}
      <Text style={styles.sectionHeader}>{t('mushafSettings.fontHeader')}</Text>
      <View style={styles.card}>
        {/* Tajweed Toggle */}
        <View style={styles.tajweedOptionRow}>
          <View style={styles.tajweedLabelContainer}>
            <Text style={styles.tajweedLabel}>
              {t('mushafSettings.tajweedColoring')}
            </Text>
            <Text style={styles.tajweedSubLabel}>
              {rewayah !== 'hafs'
                ? hafsOnlyTajweedDescription // @ai
                : // @ai-start
                  // The IndoPak pages draw DigitalKhatt's IndoPak text, which
                  // the Hafs tajweed rules are not mapped onto (pageOverlays:
                  // isTajweedEnabled). Lists, the player and word study keep
                  // the colours: they draw the Uthmani words.
                  mushafRenderer === 'dk_indopak'
                  ? t('mushafSettings.indopakNoTajweed')
                  : // @ai-end
                    t('mushafSettings.tajweedDescription')}
            </Text>
          </View>
          <TajweedToggle
            value={showTajweed}
            onValueChange={toggleTajweed}
            theme={theme}
          />
        </View>
        <View style={styles.divider} />
      </View>
      <View style={styles.card}>
        {FONT_OPTIONS.map((option, idx) => {
          const isSelected = mushafRenderer === option.value;
          // IndoPak's font lacks marks every non-Hafs rewayah uses, so it is
          // offered for Hafs only. Mushaf 1440 takes any rewayah (another
          // rewayah's text is drawn in Madani 1421).
          const isHafsOnly =
            option.value === 'dk_indopak' && rewayah !== 'hafs'; // @ai
          return (
            <React.Fragment key={option.value}>
              {idx > 0 && <View style={styles.divider} />}
              <Pressable
                style={[
                  styles.radioRow,
                  isHafsOnly && styles.radioRowDisabled, // @ai
                ]}
                disabled={isHafsOnly} // @ai
                accessibilityRole="radio" // @ai
                accessibilityState={{
                  selected: isSelected,
                  disabled: isHafsOnly,
                }} // @ai
                onPress={() => handleFontSelect(option.value)}>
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
                    {t(`mushafSettings.fonts.${option.key}.label`)}
                  </Text>
                  <Text style={styles.radioDescription}>
                    {isHafsOnly
                      ? hafsOnlyFontDescription
                      : t(`mushafSettings.fonts.${option.key}.description`)}
                  </Text>
                </View>
              </Pressable>
            </React.Fragment>
          );
        })}
      </View>

      {/* REWAYAH Section; picker collapses by default behind the currently
          selected rewayah; the diff toggle sits above it so it's reachable
          without scrolling past 20 radio options. */}
      <Text style={styles.sectionHeader}>
        {t('mushafSettings.rewayahHeader')}
      </Text>
      {hasDiffData(rewayah) && (
        <RewayahDiffCard
          rewayah={rewayah}
          showRewayahDiffs={showRewayahDiffs}
          toggleRewayahDiffs={toggleRewayahDiffs}
          styles={styles}
          theme={theme}
        />
      )}
      {/* @ai-start */}
      {mushafRenderer === 'dk_indopak' && (
        <Text style={styles.helperText}>
          {t('mushafSettings.indopakHafsOnly', {
            font: REWAYAH_FALLBACK_RENDERER_LABEL,
          })}
        </Text>
      )}
      {isQCF1440 && (
        <Text style={styles.helperText}>
          {t('mushafSettings.qcfOtherRewayat', {
            font: t('mushafSettings.fonts.dkV2.label'),
          })}
        </Text>
      )}
      {/* @ai-end */}
      <RewayahAccordion
        selectedId={rewayah}
        onSelect={handleRewayahSelect}
        styles={styles}
        theme={theme}
      />
    </View>
  );
};
// @ai-end

// @ai-start
interface RewayahFallbackBannerProps {
  style?: StyleProp<ViewStyle>;
}

/**
 * Shown while Hafs stands in for a saved rewayah that could not be loaded at
 * startup (settings store `rewayahFallbackFrom`): says so and offers a retry
 * or keeping Hafs. Renders nothing otherwise. Self-contained, so a screen
 * other than these settings (the mushaf) can show it too.
 */
export const RewayahFallbackBanner: React.FC<RewayahFallbackBannerProps> = ({
  style,
}) => {
  const {theme} = useTheme();
  const {t} = useTranslation('settings');
  const styles = useMemo(() => createFallbackBannerStyles(theme), [theme]);
  const failedRewayah = useMushafSettingsStore(s => s.rewayahFallbackFrom);
  const [busy, setBusy] = useState(false);

  const choose = useCallback(
    async (value: RewayahId) => {
      if (busy) return;
      setBusy(true);
      try {
        await chooseMushafRewayah(value);
      } finally {
        setBusy(false);
      }
    },
    [busy],
  );

  if (!failedRewayah) return null;
  const label = getRewayahShortLabel(failedRewayah);
  return (
    <View style={[styles.banner, style]} accessibilityRole="alert">
      <View style={styles.titleRow}>
        <Feather
          name="alert-circle"
          size={moderateScale(16)}
          color={Color(theme.colors.text).alpha(0.75).toString()}
        />
        <Text style={styles.title}>
          {t('mushafSettings.fallback.title', {rewayah: label})}
        </Text>
      </View>
      <Text style={styles.body}>
        {t('mushafSettings.fallback.body', {rewayah: label})}
      </Text>
      <View style={styles.actions}>
        <Pressable
          onPress={() => choose(failedRewayah)}
          disabled={busy}
          accessibilityRole="button"
          accessibilityLabel={t('mushafSettings.fallback.retryLabel', {
            rewayah: label,
          })}
          accessibilityState={{disabled: busy, busy}}
          hitSlop={6}
          style={({pressed}) => [
            styles.button,
            styles.primaryButton,
            (pressed || busy) && styles.buttonPressed,
          ]}>
          {busy ? (
            <ActivityIndicator
              size="small"
              color={theme.colors.textSecondary}
            />
          ) : (
            <Text style={styles.buttonText}>
              {t('mushafSettings.fallback.retry')}
            </Text>
          )}
        </Pressable>
        <Pressable
          onPress={() => choose('hafs')}
          disabled={busy}
          accessibilityRole="button"
          accessibilityLabel={t('mushafSettings.fallback.keepLabel')}
          accessibilityState={{disabled: busy}}
          hitSlop={6}
          style={({pressed}) => [
            styles.button,
            pressed && styles.buttonPressed,
          ]}>
          <Text style={styles.buttonText}>
            {t('mushafSettings.fallback.keep')}
          </Text>
        </Pressable>
      </View>
    </View>
  );
};

const createFallbackBannerStyles = (theme: Theme) =>
  StyleSheet.create({
    banner: {
      backgroundColor: Color(theme.colors.text).alpha(0.06).toString(),
      borderWidth: 1,
      borderColor: Color(theme.colors.text).alpha(0.12).toString(),
      borderRadius: moderateScale(14),
      paddingHorizontal: moderateScale(14),
      paddingVertical: verticalScale(12),
      marginBottom: verticalScale(16),
      gap: verticalScale(6),
    },
    titleRow: {
      flexDirection: 'row',
      alignItems: 'center',
      gap: moderateScale(8),
    },
    title: {
      flex: 1,
      fontSize: moderateScale(13.5),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
    },
    body: {
      fontSize: moderateScale(12),
      fontFamily: 'Manrope-Regular',
      color: Color(theme.colors.text).alpha(0.7).toString(),
      lineHeight: moderateScale(17),
    },
    actions: {
      flexDirection: 'row',
      gap: moderateScale(10),
      marginTop: verticalScale(4),
    },
    button: {
      minWidth: moderateScale(88),
      minHeight: moderateScale(30),
      alignItems: 'center',
      justifyContent: 'center',
      paddingHorizontal: moderateScale(14),
      paddingVertical: verticalScale(6),
      borderRadius: moderateScale(8),
      backgroundColor: Color(theme.colors.text).alpha(0.05).toString(),
    },
    primaryButton: {
      backgroundColor: Color(theme.colors.text).alpha(0.12).toString(),
    },
    buttonPressed: {
      opacity: 0.7,
    },
    buttonText: {
      fontSize: moderateScale(12.5),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
    },
  });
// @ai-end

interface RewayahAccordionProps {
  selectedId: RewayahId;
  onSelect: (id: RewayahId) => void;
  styles: ReturnType<typeof createStyles>;
  theme: Theme;
  disabled?: boolean;
}

// @ai-start
const RewayahAccordion: React.FC<RewayahAccordionProps> = ({
  selectedId,
  onSelect,
  styles,
  theme,
  disabled = false,
}) => {
  const {t} = useTranslation('settings');
  const [expanded, setExpanded] = useState(false);

  return (
    <View style={styles.card}>
      <Pressable
        style={[styles.settingRow, disabled && styles.radioRowDisabled]}
        accessibilityRole="button"
        accessibilityState={{expanded, disabled}}
        accessibilityLabel={
          expanded
            ? t('mushafSettings.rewayahCollapseLabel', {
                name: getLongLabel(selectedId),
              })
            : t('mushafSettings.rewayahExpandLabel', {
                name: getLongLabel(selectedId),
              })
        }
        disabled={disabled}
        onPress={() => setExpanded(e => !e)}>
        <View style={styles.radioTextContainer}>
          <Text style={styles.accordionHeaderEyebrow}>
            {t('mushafSettings.currentlyReading')}
          </Text>
          <Text style={styles.accordionHeaderTitle}>
            {getLongLabel(selectedId)}
          </Text>
        </View>
        <Feather
          name={expanded ? 'chevron-up' : 'chevron-down'}
          size={moderateScale(18)}
          color={Color(theme.colors.text).alpha(0.4).toString()}
        />
      </Pressable>
      {expanded && (
        <>
          <View style={styles.divider} />
          {AVAILABLE_REWAYAH_IDS.map((id, idx) => {
            const isSelected = selectedId === id;
            return (
              <React.Fragment key={id}>
                {idx > 0 && <View style={styles.divider} />}
                <Pressable
                  style={[styles.radioRow]}
                  onPress={() => onSelect(id)}>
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
                      {getLongLabel(id)}
                    </Text>
                    <Text style={styles.radioDescription}>
                      {getDescription(id)}
                    </Text>
                  </View>
                </Pressable>
              </React.Fragment>
            );
          })}
          <View style={styles.divider} />
          <Text style={styles.accordionSubHeader}>
            {t('mushafSettings.previewUnavailableHeader')}
          </Text>
          {UNAVAILABLE_REWAYAH_IDS.map((id, idx) => (
            <React.Fragment key={id}>
              {idx > 0 && <View style={styles.divider} />}
              <View
                style={[styles.radioRow, styles.radioRowDisabled]}
                accessibilityRole="text"
                accessibilityLabel={t(
                  'mushafSettings.previewUnavailableLabel',
                  {
                    name: getLongLabel(id),
                  },
                )}>
                <View style={styles.radioCircle} />
                <View style={styles.radioTextContainer}>
                  <Text style={[styles.radioLabel, styles.radioLabelDisabled]}>
                    {getLongLabel(id)}
                  </Text>
                  <Text style={styles.radioDescription}>
                    {getDescription(id)}
                  </Text>
                </View>
              </View>
            </React.Fragment>
          ))}
        </>
      )}
    </View>
  );
};
// @ai-end

interface RewayahDiffCardProps {
  rewayah: RewayahWithDiffs;
  showRewayahDiffs: boolean;
  toggleRewayahDiffs: () => void;
  styles: ReturnType<typeof createStyles>;
  theme: Theme;
}

// @ai-start
const RewayahDiffCard: React.FC<RewayahDiffCardProps> = ({
  rewayah,
  showRewayahDiffs,
  toggleRewayahDiffs,
  styles,
  theme,
}) => {
  const {t} = useTranslation('settings');
  const [showLegend, setShowLegend] = useState(false);
  const legend = useMemo(() => getRewayahDiffLegend(rewayah), [rewayah]); // @ai

  return (
    <View style={styles.card}>
      <View style={styles.optionRow}>
        <Text style={styles.optionLabel}>
          {t('mushafSettings.showDifferences')}
        </Text>
        <NativeSwitch
          onValueChange={toggleRewayahDiffs}
          value={showRewayahDiffs}
          style={styles.switchStyle}
        />
      </View>
      <Text style={styles.helperText}>
        {t(`mushafSettings.legendV2.summary.${legend.summaryKey}`)}
      </Text>
      {/* @ai-start */}
      {legend.entries.length > 0 && <View style={styles.divider} />}
      {legend.entries.length > 0 && (
        <Pressable
          style={[styles.settingRow]}
          onPress={() => setShowLegend(!showLegend)}>
          <Feather
            name="info"
            size={moderateScale(16)}
            color={Color(theme.colors.text).alpha(0.7).toString()}
          />
          <Text style={styles.settingRowLabel}>
            {t('mushafSettings.colorLegend')}
          </Text>
          <Feather
            name={showLegend ? 'chevron-up' : 'chevron-down'}
            size={moderateScale(18)}
            color={Color(theme.colors.text).alpha(0.4).toString()}
          />
        </Pressable>
      )}
      {/* @ai-end */}
      {showLegend && legend.entries.length > 0 && (
        <>
          <View style={styles.divider} />
          <View style={styles.legendContainer}>
            {legend.entries.map((entry, idx) => (
              <React.Fragment key={entry.key}>
                {idx > 0 && <View style={styles.legendDivider} />}
                <View style={styles.legendRow}>
                  <View
                    style={[
                      styles.legendSwatch,
                      entry.isBackground
                        ? styles.legendSwatchBlock
                        : styles.legendSwatchDot,
                      {backgroundColor: entry.color},
                    ]}
                  />
                  <View style={styles.legendTextContainer}>
                    <Text style={styles.legendLabel}>
                      {t(`mushafSettings.legendV2.labels.${entry.key}`)}
                    </Text>
                    <Text style={styles.legendDescription}>
                      {t(
                        `mushafSettings.legendV2.descriptions.${entry.descriptionKey}`,
                      )}
                    </Text>
                  </View>
                </View>
              </React.Fragment>
            ))}
          </View>
        </>
      )}
    </View>
  );
};
// @ai-end

// The mushaf-settings picker is generated from ALL_REWAYAH_IDS. IDs with
// bundled DK text data render in the top section and are selectable; the
// remaining taxonomy-only entries render below under a "Text preview not
// yet available" subheading, dimmed and not tappable; they advertise the
// full catalog without letting the user pick one that would throw from
// DigitalKhattDataService.requireRewayahAssets. Labels and descriptions
// come from RewayahIdentity so all copy has one source of truth.
const AVAILABLE_REWAYAH_IDS: readonly RewayahId[] =
  ALL_REWAYAH_IDS.filter(hasTextData);
const UNAVAILABLE_REWAYAH_IDS: readonly RewayahId[] = ALL_REWAYAH_IDS.filter(
  id => !hasTextData(id),
);

// @ai-start
const createStyles = (theme: Theme, onSheet: boolean) =>
  StyleSheet.create({
    container: {
      padding: moderateScale(16),
    },
    // @ai-start: the shared Settings card and header (SettingsList)
    // A white card disappears on a light sheet; a sheet gets a faint tint.
    card: {
      backgroundColor: theme.isDarkMode
        ? Color('#ffffff').alpha(0.07).toString()
        : onSheet
          ? Color(theme.colors.text).alpha(0.05).toString()
          : '#ffffff',
      borderRadius: GROUPED_CARD_RADIUS,
      borderCurve: 'continuous',
      paddingHorizontal: SETTINGS_ROW_INSET,
      overflow: 'hidden',
      marginBottom: moderateScale(22),
    },
    sectionHeader: {
      textAlign: 'left',
      fontSize: theme.typography.smallSize,
      fontFamily: 'Manrope-SemiBold',
      color: Color(theme.colors.text).alpha(0.55).toString(),
      marginBottom: moderateScale(8),
      marginStart: moderateScale(18),
    },
    // @ai-end
    sectionSubHeader: {
      fontSize: moderateScale(11.5),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.textTertiary,
      marginBottom: verticalScale(8),
      marginLeft: moderateScale(4),
    },
    optionRow: {
      flexDirection: 'row',
      justifyContent: 'space-between',
      alignItems: 'center',
      paddingVertical: verticalScale(8),
    },
    recitationModelState: {
      flexDirection: 'row',
      alignItems: 'center',
      gap: moderateScale(8),
    },
    recitationModelLabel: {
      fontSize: moderateScale(12),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.textSecondary,
    },
    recitationUpdateRow: {
      flexDirection: 'row',
      alignItems: 'center',
      justifyContent: 'space-between',
      gap: moderateScale(12),
      paddingVertical: verticalScale(10),
    },
    recitationUpdateInfo: {
      flex: 1,
      gap: verticalScale(2),
    },
    recitationUpdateNote: {
      fontSize: moderateScale(12),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.textSecondary,
      lineHeight: moderateScale(17),
    },
    recitationUpdateError: {
      fontSize: moderateScale(12),
      fontFamily: 'Manrope-Regular',
      color: '#D93829',
    },
    recitationUpdateButton: {
      backgroundColor: theme.colors.text,
      paddingHorizontal: moderateScale(12),
      paddingVertical: verticalScale(7),
      borderRadius: moderateScale(10),
    },
    recitationUpdateButtonDisabled: {
      opacity: 0.45,
    },
    recitationUpdateButtonText: {
      fontSize: moderateScale(12.5),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.background,
    },
    optionLabel: {
      fontSize: theme.typography.mediumSize, // @ai
      fontFamily: 'Manrope-SemiBold', // @ai
      color: theme.colors.text, // @ai
      marginRight: moderateScale(10),
    },
    divider: {
      height: StyleSheet.hairlineWidth,
      backgroundColor: Color(theme.colors.text).alpha(0.14).toString(), // @ai
    },
    switchStyle: {
      transform: [{scaleX: 0.8}, {scaleY: 0.8}],
    },
    fontSizeControlRow: {
      flexDirection: 'row',
      justifyContent: 'space-between',
      alignItems: 'center',
      paddingVertical: verticalScale(8),
    },
    fontSizeAdjuster: {
      flexDirection: 'row',
      alignItems: 'center',
      gap: moderateScale(8),
    },
    fontSizeButton: {
      width: moderateScale(32),
      height: moderateScale(32),
      borderRadius: moderateScale(16),
      backgroundColor: Color(theme.colors.text).alpha(0.04).toString(),
      borderWidth: 1,
      borderColor: Color(theme.colors.text).alpha(0.06).toString(),
      alignItems: 'center',
      justifyContent: 'center',
    },
    fontSizeButtonDisabled: {
      opacity: 0.4,
    },
    fontSizeButtonPressed: {
      backgroundColor: Color(theme.colors.text).alpha(0.08).toString(),
    },
    fontSizeValue: {
      fontSize: moderateScale(13),
      fontFamily: 'Manrope-Medium',
      color: theme.colors.text,
      minWidth: moderateScale(24),
      textAlign: 'center',
    },
    sampleTextContainer: {
      marginTop: verticalScale(5),
      paddingVertical: verticalScale(10),
      paddingHorizontal: moderateScale(8),
      borderRadius: moderateScale(6),
      overflow: 'hidden',
      opacity: 0.8,
    },
    sampleTextBase: {},
    arabicSampleTextContainer: {
      alignItems: 'flex-end',
    },
    arabicSampleText: {
      textAlign: 'right',
      writingDirection: 'rtl',
    },
    title: {
      fontSize: moderateScale(20),
      fontFamily: 'Manrope-Bold',
      color: theme.colors.text,
      marginBottom: verticalScale(16),
      textAlign: 'center',
    },
    helperText: {
      fontSize: moderateScale(11.5),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.textTertiary,
      marginTop: verticalScale(4),
      marginBottom: verticalScale(8),
      paddingHorizontal: moderateScale(16),
    },
    colorPickerRow: {
      flexDirection: 'row',
      alignItems: 'center',
      gap: moderateScale(10),
      paddingVertical: verticalScale(10),
      paddingHorizontal: moderateScale(14),
      marginHorizontal: -moderateScale(14),
    },
    colorSwatch: {
      width: moderateScale(28),
      height: moderateScale(28),
      borderRadius: moderateScale(14),
      alignItems: 'center',
      justifyContent: 'center',
      borderWidth: 1.5,
      borderColor: Color(theme.colors.text).alpha(0.12).toString(),
    },
    colorSwatchActive: {
      borderColor: Color(theme.colors.text)
        .alpha(theme.isDarkMode ? 0.9 : 0.75)
        .toString(),
      transform: [{scale: 1.04}],
    },
    tajweedOptionRow: {
      flexDirection: 'row',
      justifyContent: 'space-between',
      alignItems: 'center',
      paddingVertical: verticalScale(10),
    },
    tajweedLabelContainer: {
      flex: 1,
    },
    tajweedLabel: {
      fontSize: moderateScale(13.5),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
    },
    tajweedSubLabel: {
      fontSize: moderateScale(11),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.textTertiary,
      marginTop: verticalScale(2),
    },
    optionLabelWithBadge: {
      flexDirection: 'row',
      alignItems: 'center',
      gap: moderateScale(6),
      flexShrink: 1,
    },
    stabilityBadge: {
      paddingHorizontal: moderateScale(6),
      paddingVertical: verticalScale(1.5),
      borderRadius: moderateScale(6),
    },
    stabilityBadgeBeta: {
      backgroundColor: theme.isDarkMode
        ? 'rgba(251, 191, 36, 0.16)'
        : 'rgba(180, 83, 9, 0.12)',
    },
    stabilityBadgeAlpha: {
      backgroundColor: theme.isDarkMode
        ? 'rgba(96, 165, 250, 0.16)'
        : 'rgba(29, 78, 216, 0.11)',
    },
    stabilityBadgeText: {
      fontSize: moderateScale(10),
      fontFamily: 'Manrope-Bold',
      letterSpacing: 0.4,
      textTransform: 'uppercase',
    },
    stabilityBadgeBetaText: {
      color: theme.isDarkMode ? '#FBBF24' : '#B45309',
    },
    stabilityBadgeAlphaText: {
      color: theme.isDarkMode ? '#60A5FA' : '#1D4ED8',
    },

    // --- Radio card styles ---
    radioRow: {
      flexDirection: 'row',
      alignItems: 'center',
      minHeight: moderateScale(52), // @ai
      paddingVertical: verticalScale(12),
      paddingHorizontal: moderateScale(18),
      marginHorizontal: -moderateScale(18),
    },
    radioRowDisabled: {
      opacity: 0.45,
    },
    radioCircle: {
      width: moderateScale(20),
      height: moderateScale(20),
      borderRadius: moderateScale(10),
      borderWidth: 1.5,
      borderColor: Color(theme.colors.text).alpha(0.2).toString(),
      alignItems: 'center',
      justifyContent: 'center',
      marginRight: moderateScale(12),
    },
    radioCircleSelected: {
      borderColor: theme.colors.text,
    },
    radioCircleFill: {
      width: moderateScale(10),
      height: moderateScale(10),
      borderRadius: moderateScale(5),
      backgroundColor: theme.colors.text,
    },
    radioTextContainer: {
      flex: 1,
    },
    radioLabel: {
      fontSize: theme.typography.mediumSize, // @ai
      fontFamily: 'Manrope-SemiBold', // @ai
      color: theme.colors.text, // @ai
    },
    radioLabelSelected: {
      color: theme.colors.text,
    },
    radioLabelDisabled: {
      color: Color(theme.colors.text).alpha(0.6).toString(),
    },
    radioDescription: {
      fontSize: moderateScale(11),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.textTertiary,
      marginTop: verticalScale(1),
    },

    // --- Setting row styles (card list with checkmarks) ---
    settingRow: {
      flexDirection: 'row',
      alignItems: 'center',
      paddingVertical: verticalScale(12),
      paddingHorizontal: moderateScale(14),
      marginHorizontal: -moderateScale(14),
      gap: moderateScale(12),
    },
    settingRowLabel: {
      flex: 1,
      fontSize: moderateScale(13.5),
      fontFamily: 'Manrope-Medium',
      color: Color(theme.colors.text).alpha(0.85).toString(),
    },

    // --- Rewayah accordion styles ---
    accordionHeaderEyebrow: {
      fontSize: moderateScale(10.5),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.textTertiary,
      letterSpacing: latinLetterSpacing(1.2),
      textTransform: 'uppercase',
      marginBottom: verticalScale(2),
    },
    accordionHeaderTitle: {
      fontSize: moderateScale(14),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
    },
    accordionSubHeader: {
      fontSize: moderateScale(10.5),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.textTertiary,
      letterSpacing: latinLetterSpacing(1.2),
      textTransform: 'uppercase',
      paddingTop: verticalScale(12),
      paddingBottom: verticalScale(6),
    },

    // --- Rewayah legend styles ---
    legendContainer: {
      paddingVertical: verticalScale(6),
    },
    legendRow: {
      flexDirection: 'row',
      alignItems: 'center',
      paddingVertical: verticalScale(8),
      gap: moderateScale(12),
    },
    legendDivider: {
      height: StyleSheet.hairlineWidth,
      backgroundColor: Color(theme.colors.text).alpha(0.04).toString(),
      marginLeft: moderateScale(28),
    },
    legendSwatch: {
      alignItems: 'center',
      justifyContent: 'center',
    },
    legendSwatchDot: {
      width: moderateScale(16),
      height: moderateScale(16),
      borderRadius: moderateScale(8),
    },
    legendSwatchBlock: {
      width: moderateScale(20),
      height: moderateScale(14),
      borderRadius: moderateScale(3),
    },
    legendTextContainer: {
      flex: 1,
    },
    legendLabel: {
      fontSize: moderateScale(12.5),
      fontFamily: 'Manrope-SemiBold',
      color: Color(theme.colors.text).alpha(0.85).toString(),
    },
    legendDescription: {
      fontSize: moderateScale(11),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.textTertiary,
      marginTop: verticalScale(1),
    },
  });
// @ai-end
