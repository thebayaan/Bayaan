import React, {useState, useCallback} from 'react';
import {
  View,
  Text,
  Pressable,
  StyleSheet,
  Platform,
  Dimensions,
  Keyboard,
  ViewStyle,
} from 'react-native';
import {ScaledSheet, moderateScale} from '@/utils/scale';
import {useTheme} from '@/hooks/useTheme';
import {Theme} from '@/utils/themeUtils';
import {PlaylistIcon} from '@/components/Icons';
import {Input} from '@/components/Input';
import {SheetProps} from 'react-native-actions-sheet';
import ActionSheet from '@/components/sheets/AdaptiveActionSheet';
import {SheetScrollView} from './SheetGestures';
import Color from 'color';
import {LinearGradient} from 'expo-linear-gradient';
// @ai-start
import {latinLetterSpacing} from '@/utils/rtl';
import {useTranslation} from 'react-i18next';
import {useSheetBottomPadding} from '@/components/sheets/useSheetBottomPadding'; // @ai
import {useNativeSheetKeyboardHeight} from '@/components/sheets/useNativeSheetKeyboardHeight'; // @ai
import {hideSheet} from '@/components/sheets/sheetControl'; // @ai
// @ai-end

const SCREEN_HEIGHT = Dimensions.get('window').height;

// Predefined color options
export const PLAYLIST_COLORS = [
  '#6366F1', // Indigo
  '#8B5CF6', // Purple
  '#EC4899', // Pink
  '#EF4444', // Red
  '#F97316', // Orange
  '#EAB308', // Yellow
  '#22C55E', // Green
  '#06B6D4', // Cyan
  '#3B82F6', // Blue
  '#84CC16', // Lime
  '#F59E0B', // Amber
  '#10B981', // Emerald
];

// @ai-start
export const CreatePlaylistSheet = (props: SheetProps<'create-playlist'>) => {
  const {theme} = useTheme();
  const sheetBottomPadding = useSheetBottomPadding(moderateScale(40)); // @ai
  // Sized to its content, the scroll view can't flex into the sheet. @ai
  const fittingContent = useNativeSheetKeyboardHeight();
  const styles = createStyles(theme);
  const {t} = useTranslation(['sheets', 'common']);

  const payload = props.payload;
  const existingColors = payload?.existingColors ?? [];
  const isEditMode = payload?.isEditMode ?? false;
  const initialName = payload?.initialName ?? '';
  const initialColor = payload?.initialColor;

  const [playlistName, setPlaylistName] = useState(initialName);

  // Generate a stable preview color
  const [previewColor] = useState<string>(() => {
    if (isEditMode && initialColor) {
      return initialColor;
    }
    const unusedColors = PLAYLIST_COLORS.filter(
      color => !existingColors.includes(color),
    );
    const availableColors =
      unusedColors.length > 0 ? unusedColors : PLAYLIST_COLORS;
    return availableColors[Math.floor(Math.random() * availableColors.length)];
  });

  const handleCreate = useCallback(async () => {
    if (playlistName.trim()) {
      Keyboard.dismiss();
      await hideSheet('create-playlist', {
        payload: {
          name: playlistName.trim(),
          color: previewColor,
        },
      });
    }
  }, [playlistName, previewColor]);

  const handleClose = useCallback(() => {
    Keyboard.dismiss();
    hideSheet('create-playlist');
  }, []);

  return (
    <ActionSheet
      id={props.sheetId}
      containerStyle={styles.sheetContainer}
      indicatorStyle={styles.indicator}
      gestureEnabled={true}
      keyboardHandlerEnabled={true}>
      {/* Header */}
      <View style={styles.headerContainer}>
        <Pressable onPress={handleClose} style={styles.headerButton}>
          <Text style={styles.cancelText}>{t('common:actions.cancel')}</Text>
        </Pressable>
        <Text style={styles.headerTitle}>
          {isEditMode
            ? t('createPlaylist.editTitle')
            : t('createPlaylist.title')}
        </Text>
        <Pressable
          onPress={handleCreate}
          style={[
            styles.headerButton,
            {opacity: playlistName.trim() ? 1 : 0.4},
          ]}
          disabled={!playlistName.trim()}>
          <Text style={styles.saveText}>{t('common:actions.save')}</Text>
        </Pressable>
      </View>

      <SheetScrollView
        style={fittingContent ? undefined : styles.scrollView}
        showsVerticalScrollIndicator={false}
        keyboardShouldPersistTaps="handled"
        contentContainerStyle={[
          styles.contentContainer,
          {paddingBottom: sheetBottomPadding},
        ]}>
        {/* Hero Preview Card */}
        <View style={styles.heroSection}>
          <LinearGradient
            colors={[
              Color(previewColor).alpha(0.2).toString(),
              Color(previewColor).alpha(0.05).toString(),
            ]}
            start={{x: 0, y: 0}}
            end={{x: 1, y: 1}}
            style={styles.heroGradient}>
            <View
              style={[
                styles.heroIconContainer,
                {
                  backgroundColor: Color(previewColor).alpha(0.2).toString(),
                  shadowColor: previewColor,
                },
              ]}>
              <View
                style={[
                  styles.heroIconInner,
                  {
                    backgroundColor: Color(previewColor).alpha(0.15).toString(),
                  },
                ]}>
                <PlaylistIcon color={previewColor} size={moderateScale(30)} />
              </View>
            </View>
            <Text style={styles.heroTitle} numberOfLines={2}>
              {playlistName || t('createPlaylist.previewName')}
            </Text>
          </LinearGradient>
        </View>

        {/* Input Section */}
        <Input
          label={t('createPlaylist.nameLabel')}
          showIcon
          iconName="edit-3"
          placeholder={t('createPlaylist.namePlaceholder')}
          value={playlistName}
          onChangeText={setPlaylistName}
          maxLength={50}
          showCharacterCount
          autoFocus
          autoCapitalize="none"
          autoCorrect={false}
          spellCheck={false}
          containerStyle={styles.inputSection as ViewStyle}
        />
      </SheetScrollView>
    </ActionSheet>
  );
};
// @ai-end

// @ai-start
const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    sheetContainer: {
      backgroundColor: theme.colors.background,
      borderTopLeftRadius: moderateScale(20),
      borderTopRightRadius: moderateScale(20),
      paddingTop: moderateScale(8),
      height: SCREEN_HEIGHT * 0.6,
      borderTopWidth: StyleSheet.hairlineWidth,
      borderLeftWidth: StyleSheet.hairlineWidth,
      borderRightWidth: StyleSheet.hairlineWidth,
      borderColor: Color(theme.colors.text).alpha(0.08).toString(),
    },
    indicator: {
      backgroundColor: Color(theme.colors.text).alpha(0.3).toString(),
      width: moderateScale(40),
      height: 2.5,
    },
    headerContainer: {
      flexDirection: 'row',
      alignItems: 'center',
      justifyContent: 'space-between',
      paddingHorizontal: moderateScale(20),
      paddingVertical: moderateScale(16),
      borderBottomWidth: 1,
      borderBottomColor: Color(theme.colors.text).alpha(0.06).toString(),
    },
    headerButton: {
      minWidth: moderateScale(60),
    },
    headerTitle: {
      fontSize: moderateScale(18),
      fontFamily: 'Manrope-Bold',
      color: theme.colors.text,
    },
    cancelText: {
      fontSize: moderateScale(15),
      fontFamily: 'Manrope-Medium',
      color: theme.colors.textSecondary,
    },
    saveText: {
      fontSize: moderateScale(15),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
      textAlign: 'right',
    },
    scrollView: {
      flex: 1,
    },
    contentContainer: {
      paddingHorizontal: moderateScale(20),
      paddingBottom: moderateScale(40),
    },
    heroSection: {
      marginTop: moderateScale(16),
      marginBottom: moderateScale(20),
      borderRadius: moderateScale(16),
      overflow: 'hidden',
      ...Platform.select({
        ios: {
          shadowColor: '#000',
          shadowOffset: {width: 0, height: 4},
          shadowOpacity: 0.08,
          shadowRadius: 8,
        },
        android: {
          elevation: 3,
        },
      }),
    },
    heroGradient: {
      paddingVertical: moderateScale(20),
      paddingHorizontal: moderateScale(20),
      alignItems: 'center',
    },
    heroIconContainer: {
      width: moderateScale(64),
      height: moderateScale(64),
      borderRadius: moderateScale(32),
      justifyContent: 'center',
      alignItems: 'center',
      marginBottom: moderateScale(12),
      ...Platform.select({
        ios: {
          shadowOffset: {width: 0, height: 4},
          shadowOpacity: 0.15,
          shadowRadius: 8,
        },
        android: {
          elevation: 4,
        },
      }),
    },
    heroIconInner: {
      width: moderateScale(56),
      height: moderateScale(56),
      borderRadius: moderateScale(28),
      justifyContent: 'center',
      alignItems: 'center',
    },
    heroTitle: {
      fontSize: moderateScale(17),
      fontFamily: 'Manrope-Bold',
      color: theme.colors.text,
      textAlign: 'center',
      marginBottom: moderateScale(8),
      letterSpacing: latinLetterSpacing(-0.3),
      minHeight: moderateScale(22),
    },
    inputSection: {
      marginBottom: 0,
    },
  });
// @ai-end
