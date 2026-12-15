// @ai-generated
import React, {useMemo} from 'react';
import {
  Pressable,
  StyleSheet,
  Text,
  View,
  type StyleProp,
  type ViewStyle,
} from 'react-native';
import {useRouter} from 'expo-router';
import {Feather} from '@expo/vector-icons';
import Color from 'color';
import {useTranslation} from 'react-i18next';
import {useTheme} from '@/hooks/useTheme';
import {moderateScale, ScaledSheet} from '@/utils/scale';
// @ai-start
import {
  GROUPED_CARD_RADIUS,
  GROUPED_HEADER_GAP,
  GROUPED_SECTION_GAP,
  SETTINGS_ROW_INSET,
  groupedCardColor,
  groupedHeaderStyle,
  groupedSeparatorColor,
} from '@/components/settings/SettingsList';
// @ai-end
import {Theme} from '@/utils/themeUtils';
import {flipX} from '@/utils/rtl';
import {SearchField} from '@/components/search/SearchField'; // @ai
// @ai-start: the + is a glass circle beside the glass search capsule
import {GlassView} from 'expo-glass-effect';
import {
  USE_GLASS,
  useGlassColorScheme,
  useGlassTint,
} from '@/hooks/useGlassProps';
// @ai-end
import type {CollectionCategory} from '@/components/collection/TabletCollectionHome';
import {
  CollectionPreview,
  type CollectionCategoryId,
  type CollectionPreviewData,
} from '@/components/collection/CollectionArt';

/** A category row on the phone Collection tab: the shared category plus a
 *  live summary of what's inside and the newest thing in it, drawn in
 *  place of an icon. */
export interface CollectionHomeCategory extends CollectionCategory {
  summary?: string;
  previewData?: CollectionPreviewData;
}

/** How the rows are grouped, in the same way as the Reading sheet's sections. */
const GROUPS: Array<{key: 'listening' | 'reading' | 'yours'; ids: string[]}> = [
  {key: 'listening', ids: ['loved', 'playlists', 'downloads']},
  {key: 'reading', ids: ['bookmarks', 'notes']},
  {key: 'yours', ids: ['reciters', 'uploads']},
];

interface CollectionHomeListProps {
  categories: CollectionHomeCategory[];
  onAdd: () => void;
  /** The live search field, shown in place of the pill while searching. */
  search?: React.ReactNode;
  /** Shown instead of the categories while searching. */
  results?: React.ReactNode;
  /** Searching: the field replaces the pill and the + button. */
  searching?: boolean;
  /** Tapping the search pill. */
  onStartSearch?: () => void;
}

/**
 * The Collection tab on phones: a search pill with an add button, then the
 * categories grouped under grey labels (Listening, Reading, Yours), each
 * group in one rounded card. Each row keeps today's tinted icon and says
 * what's inside instead of only how many items there are.
 */
// @ai: the preview capsule never edits
function ignoreText(_text: string): void {
  return undefined;
}

export function CollectionHomeList({
  categories,
  onAdd,
  search,
  results,
  searching,
  onStartSearch,
}: CollectionHomeListProps) {
  const {theme} = useTheme();
  const styles = useMemo(() => createStyles(theme), [theme]);
  const router = useRouter();
  const {t} = useTranslation(['collection', 'common']);

  const byId = useMemo(
    () => new Map(categories.map(c => [c.id, c])),
    [categories],
  );

  return (
    <View style={styles.root}>
      {/* A search pill sits where the title was; tapping it opens search
          (the field, the category pills and the results). */}
      {searching ? (
        search
      ) : (
        <View style={styles.titleRow}>
          {/* @ai: the same capsule as every search field, as a tap target */}
          <Pressable
            onPress={onStartSearch}
            accessibilityRole="search"
            accessibilityLabel={t('collectionScreen.search.placeholder')}
            style={({pressed}) => [
              styles.searchPill,
              pressed && styles.pressed,
            ]}>
            <SearchField
              value=""
              onChangeText={ignoreText}
              editable={false}
              pointerEvents="none"
              placeholder={t('collectionScreen.search.placeholder')}
            />
          </Pressable>
          <AddButtonSurface style={styles.addButton}>
            <Pressable
              onPress={onAdd}
              hitSlop={6}
              style={({pressed}) => [
                styles.addPress,
                pressed && styles.pressed,
              ]}
              accessibilityRole="button"
              accessibilityLabel={t('collectionScreen.addToCollection')}>
              <Feather
                name="plus"
                size={moderateScale(19)}
                color={theme.colors.text}
              />
            </Pressable>
          </AddButtonSurface>
        </View>
      )}

      {searching ? results : null}

      {searching
        ? null
        : GROUPS.map(group => {
            const rows = group.ids
              .map(id => byId.get(id))
              .filter((c): c is CollectionHomeCategory => Boolean(c));
            if (rows.length === 0) return null;
            return (
              <View key={group.key} style={styles.section}>
                <Text style={styles.sectionLabel} accessibilityRole="header">
                  {t(`collectionScreen.groups.${group.key}`)}
                </Text>
                <View style={styles.card}>
                  {rows.map((category, index) => {
                    const isEmpty = category.count === 0;
                    const subtitle = isEmpty
                      ? category.emptyText
                      : (category.summary ??
                        t('collectionScreen.itemsCount', {
                          count: category.count,
                        }));
                    return (
                      <View key={category.id}>
                        {index > 0 ? <View style={styles.separator} /> : null}
                        <Pressable
                          onPress={() => router.push(category.route as never)}
                          accessibilityRole="button"
                          accessibilityLabel={`${category.label}, ${subtitle}`}
                          style={[styles.row]}>
                          <CollectionPreview
                            category={category.id as CollectionCategoryId}
                            data={
                              isEmpty ? null : (category.previewData ?? null)
                            }
                            size={moderateScale(38)}
                            // @ai: the card's 24 less the 16pt gap
                            radius={moderateScale(8)}
                          />
                          <View style={styles.text}>
                            <Text style={styles.label} numberOfLines={1}>
                              {category.label}
                            </Text>
                            <Text style={styles.subtitle} numberOfLines={1}>
                              {subtitle}
                            </Text>
                          </View>
                          <Feather
                            name="chevron-right"
                            size={moderateScale(18)}
                            color={Color(theme.colors.text)
                              .alpha(0.35)
                              .string()}
                            style={flipX}
                          />
                        </Pressable>
                      </View>
                    );
                  })}
                </View>
              </View>
            );
          })}
    </View>
  );
}

const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    root: {
      paddingHorizontal: '16@ms',
      gap: GROUPED_SECTION_GAP, // @ai: as Settings
    },
    titleRow: {
      flexDirection: 'row',
      alignItems: 'center',
      gap: '10@ms',
    },
    searchPill: {flex: 1}, // @ai
    // @ai: as tall as the search capsule beside it
    addButton: {
      width: '44@ms',
      height: '44@ms',
      borderRadius: '22@ms',
      alignItems: 'center',
      justifyContent: 'center',
      overflow: 'hidden',
      backgroundColor: USE_GLASS
        ? 'transparent'
        : Color(theme.colors.text).alpha(0.07).string(),
    },
    addPress: {
      flex: 1,
      alignSelf: 'stretch',
      alignItems: 'center',
      justifyContent: 'center',
    },
    pressed: {opacity: 0.6},
    // @ai-start: the Settings grouped-list look
    section: {gap: GROUPED_HEADER_GAP},
    sectionLabel: {
      ...groupedHeaderStyle(theme),
      marginStart: SETTINGS_ROW_INSET,
    },
    card: {
      borderRadius: GROUPED_CARD_RADIUS,
      borderCurve: 'continuous', // @ai
      overflow: 'hidden',
      backgroundColor: groupedCardColor(theme),
      // 16pt above the first thumbnail and below the last, as at the side.
      paddingVertical: '5@ms',
    },
    // @ai-end
    row: {
      flexDirection: 'row',
      alignItems: 'center',
      gap: '12@ms',
      minHeight: '60@ms',
      paddingVertical: '9@ms',
      paddingHorizontal: SETTINGS_ROW_INSET, // @ai
    },
    text: {flex: 1, minWidth: 0},
    label: {
      fontFamily: theme.fonts.semiBold,
      fontSize: '15@ms',
      color: theme.colors.text,
    },
    subtitle: {
      fontFamily: theme.fonts.regular,
      fontSize: '12@ms',
      color: theme.colors.textSecondary,
      marginTop: '1@ms',
    },
    separator: {
      height: StyleSheet.hairlineWidth, // @ai
      marginStart: '66@ms', // @ai: at the title (16 + 38 + 12)
      marginEnd: SETTINGS_ROW_INSET, // @ai
      backgroundColor: groupedSeparatorColor(theme), // @ai
    },
  });

// @ai-start
/** The + button's circle: native glass on iOS 26, a soft fill elsewhere. */
function AddButtonSurface({
  style,
  children,
}: {
  style: StyleProp<ViewStyle>;
  children: React.ReactNode;
}) {
  if (!USE_GLASS) return <View style={style}>{children}</View>;
  return <GlassAddSurface style={style}>{children}</GlassAddSurface>;
}

function GlassAddSurface({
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
      style={style}>
      {children}
    </GlassView>
  );
}
// @ai-end
