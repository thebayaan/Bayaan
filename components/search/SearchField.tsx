// @ai-generated
/**
 * The single shared search field used across every search surface on both
 * platforms (search-guidelines §2.2 B2/B3/B5, §2.3 U1/U4, §3.1).
 *
 * The only exception is the Search tab on iOS glass, which keeps native
 * `Stack.SearchBar` for the detached iOS 27 tab pill (U1b).
 *
 * Behaviour guarantees:
 *  - Local text state stays in sync with `value` so fast typing never jumps
 *    the cursor while a heavy list re-renders (B2).
 *  - `autoCorrect={false}`, `autoCapitalize="none"`, `returnKeyType="search"`,
 *    `keyboardAppearance` follows the theme (B3).
 *  - Clear (×) empties the text and keeps focus (B5).
 *  - Cancel empties, blurs, dismisses the keyboard, and leaves search mode (B5).
 *  - Always-visible fields omit `onCancel` and render no Cancel button (B5).
 *
 * Look (search bars direction A, "Match the capsule", Osman 2026-12-14): a
 * 44pt capsule shaped like Apple's native bar on the Search tab. On iOS 26
 * glass it is a glass capsule and Cancel is a round glass ✕ beside it; on
 * Android and older iOS it is a soft neutral capsule with a "Cancel" word.
 */
import React, {
  forwardRef,
  useCallback,
  useEffect,
  useImperativeHandle,
  useMemo,
  useRef,
  useState,
} from 'react';
import {
  Keyboard,
  Pressable,
  StyleProp,
  Text,
  TextInput,
  TextInputProps,
  View,
  ViewStyle,
  type TextInputInstance,
} from 'react-native';
import {Feather} from '@expo/vector-icons';
import Color from 'color';
import {useTranslation} from 'react-i18next';
import {GlassView} from 'expo-glass-effect';
import {useTheme} from '@/hooks/useTheme';
import {
  USE_GLASS,
  useGlassColorScheme,
  useGlassTint,
} from '@/hooks/useGlassProps';
import {moderateScale, ScaledSheet} from '@/utils/scale';
import type {Theme} from '@/utils/themeUtils';
import {SearchIcon} from '@/components/ActionIcons';

export interface SearchFieldProps
  extends Omit<
    TextInputProps,
    | 'value'
    | 'onChangeText'
    | 'style'
    | 'autoCorrect'
    | 'autoCapitalize'
    | 'returnKeyType'
    | 'keyboardAppearance'
    | 'clearButtonMode'
  > {
  value: string;
  onChangeText: (text: string) => void;
  /**
   * Present on header-button / modal search modes: shows a Cancel button and
   * defaults `autoFocus` to true. Always-visible fields omit this prop (B5).
   */
  onCancel?: () => void;
  /** Optional result count label below the field ("3 of 24 bookmarks", U4). */
  resultLabel?: string;
  /** Outer container style. */
  style?: StyleProp<ViewStyle>;
  /** Inner pill field style override (rare — e.g. zero horizontal margin). */
  fieldStyle?: StyleProp<ViewStyle>;
  /** Whether to autofocus on mount. Defaults to `Boolean(onCancel)`. */
  autoFocus?: boolean;
  /** Non-interactive preview mode (e.g. Mushaf browse bar tap target). */
  editable?: boolean;
  pointerEvents?: 'box-none' | 'none' | 'box-only' | 'auto';
}

export const SearchField = forwardRef<TextInputInstance, SearchFieldProps>(
  (
    {
      value,
      onChangeText,
      onCancel,
      placeholder,
      resultLabel,
      style,
      fieldStyle,
      autoFocus,
      editable = true,
      pointerEvents,
      accessibilityLabel,
      ...rest
    },
    forwardedRef,
  ) => {
    const {theme} = useTheme();
    const {t} = useTranslation('common');
    const styles = useMemo(() => createStyles(theme), [theme]);
    const inputRef = useRef<TextInputInstance>(null);

    useImperativeHandle(
      forwardedRef,
      () => inputRef.current as TextInputInstance,
      [],
    );

    // Local text state so fast typing never waits on the screen re-rendering.
    const [text, setText] = useState(value);
    useEffect(() => {
      setText(current => (current === value ? current : value));
    }, [value]);

    const handleChange = useCallback(
      (next: string) => {
        setText(next);
        onChangeText(next);
      },
      [onChangeText],
    );

    const handleClear = useCallback(() => {
      setText('');
      // @ai: the screen gets the empty query one tick later, in its own
      // commit. Clearing can mount a whole list at once (114 rows on a
      // reciter page), and that big commit can sit unmounted until the next
      // touch. Sharing it, the field stayed full and the next keystroke
      // brought the old text back. The small commit clears the field now.
      setTimeout(() => onChangeText(''), 0);
      // Clear empties the text and keeps focus (B5).
      inputRef.current?.focus();
    }, [onChangeText]);

    const handleCancel = useCallback(() => {
      setText('');
      onChangeText('');
      inputRef.current?.blur();
      Keyboard.dismiss();
      onCancel?.();
    }, [onChangeText, onCancel]);

    const resolvedPlaceholder = placeholder ?? t('actions.search');
    const shouldAutoFocus =
      autoFocus !== undefined ? autoFocus : Boolean(onCancel);

    return (
      <View style={style} pointerEvents={pointerEvents}>
        <View style={styles.searchRow}>
          <Capsule style={[styles.field, fieldStyle]}>
            <SearchIcon
              size={moderateScale(16)}
              color={theme.colors.textSecondary}
            />
            <TextInput
              ref={inputRef}
              autoFocus={editable ? shouldAutoFocus : false}
              editable={editable}
              value={text}
              onChangeText={handleChange}
              placeholder={resolvedPlaceholder}
              placeholderTextColor={theme.colors.textSecondary}
              style={styles.input}
              returnKeyType="search"
              autoCorrect={false}
              autoCapitalize="none"
              clearButtonMode="never"
              keyboardAppearance={theme.isDarkMode ? 'dark' : 'light'}
              accessibilityLabel={accessibilityLabel ?? resolvedPlaceholder}
              {...rest}
            />
            {editable && text.length > 0 ? (
              <Pressable
                onPress={handleClear}
                hitSlop={8}
                accessibilityRole="button"
                accessibilityLabel={t('actions.clear')}
                testID="search-field-clear">
                <Feather
                  name="x-circle"
                  size={moderateScale(16)}
                  color={theme.colors.textSecondary}
                />
              </Pressable>
            ) : null}
          </Capsule>
          {onCancel && USE_GLASS ? (
            <Capsule style={styles.closeCircle}>
              <Pressable
                onPress={handleCancel}
                hitSlop={4}
                style={styles.closePress}
                accessibilityRole="button"
                accessibilityLabel={t('actions.cancel')}
                testID="search-field-cancel">
                <Feather
                  name="x"
                  size={moderateScale(18)}
                  color={theme.colors.text}
                />
              </Pressable>
            </Capsule>
          ) : onCancel ? (
            <Pressable
              onPress={handleCancel}
              hitSlop={8}
              accessibilityRole="button"
              testID="search-field-cancel">
              <Text style={styles.cancel}>{t('actions.cancel')}</Text>
            </Pressable>
          ) : null}
        </View>
        {resultLabel ? (
          <Text style={styles.resultLabel}>{resultLabel}</Text>
        ) : null}
      </View>
    );
  },
);

SearchField.displayName = 'SearchField';

/** Height of the capsule and of the round ✕ beside it on glass. */
const CAPSULE_HEIGHT = 44;

/**
 * The capsule surface: native glass on iOS 26, otherwise a plain view that
 * takes the soft fill from `styles.field`.
 */
function Capsule({
  style,
  children,
}: {
  style: StyleProp<ViewStyle>;
  children: React.ReactNode;
}) {
  if (!USE_GLASS) return <View style={style}>{children}</View>;
  return <GlassCapsule style={style}>{children}</GlassCapsule>;
}

function GlassCapsule({
  style,
  children,
}: {
  style: StyleProp<ViewStyle>;
  children: React.ReactNode;
}) {
  const colorScheme = useGlassColorScheme();
  const tintColor = useGlassTint();
  return (
    <GlassView
      glassEffectStyle="regular"
      colorScheme={colorScheme}
      tintColor={tintColor}
      isInteractive
      style={[style, glassStyles.clearFill]}>
      {children}
    </GlassView>
  );
}

const glassStyles = {clearFill: {backgroundColor: 'transparent'}} as const;

const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    searchRow: {
      flexDirection: 'row',
      alignItems: 'center',
      gap: '10@ms',
    },
    field: {
      flex: 1,
      flexDirection: 'row',
      alignItems: 'center',
      gap: '8@ms',
      height: moderateScale(CAPSULE_HEIGHT),
      borderRadius: moderateScale(CAPSULE_HEIGHT) / 2,
      paddingHorizontal: '14@ms',
      backgroundColor: Color(theme.colors.text).alpha(0.07).string(),
    },
    closeCircle: {
      width: moderateScale(CAPSULE_HEIGHT),
      height: moderateScale(CAPSULE_HEIGHT),
      borderRadius: moderateScale(CAPSULE_HEIGHT) / 2,
      overflow: 'hidden',
    },
    closePress: {
      flex: 1,
      alignItems: 'center',
      justifyContent: 'center',
    },
    input: {
      flex: 1,
      fontSize: '15@ms',
      fontFamily: theme.fonts?.medium ?? 'Manrope-Medium',
      color: theme.colors.text,
      paddingVertical: 0,
      textAlignVertical: 'center',
    },
    cancel: {
      paddingStart: '4@ms',
      fontSize: '15@ms',
      fontFamily: theme.fonts?.semiBold ?? 'Manrope-SemiBold',
      color: theme.colors.text,
    },
    resultLabel: {
      fontSize: '12@ms',
      fontFamily: theme.fonts?.medium ?? 'Manrope-Medium',
      color: theme.colors.textSecondary,
      marginTop: '8@ms',
      marginStart: '4@ms',
    },
  });
