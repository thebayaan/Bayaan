// @ai-generated
// Small pieces the Home tab's sections share: an SF Symbol with an Android
// fallback, Home's colours, a round reciter photo, a section title and a
// pressable that gives under the finger.
import React, {useSyncExternalStore} from 'react';
import {
  I18nManager,
  Platform,
  Pressable,
  StyleSheet,
  Text,
  View,
  type PressableProps,
  type StyleProp,
  type ViewStyle,
} from 'react-native';
import {Feather} from '@expo/vector-icons';
import {SymbolView, type SFSymbol} from 'expo-symbols';
import Animated, {
  useAnimatedStyle,
  useSharedValue,
  withSpring,
} from 'react-native-reanimated';
import Color from 'color';
import {useTheme} from '@/hooks/useTheme';
import {moderateScale} from '@/utils/scale';
import {ReciterImage} from '@/components/ReciterImage';
import {getRecitersVersion, type Reciter} from '@/data/reciterData';
import {useReciterStore} from '@/store/reciterStore';
import {
  groupedCardColor,
  groupedSeparatorColor,
} from '@/components/settings/SettingsList';

/**
 * Changes each time the reciter catalogue (a plain array that fills after
 * launch) is refilled, so lists read from it can be read again.
 */
export function useCatalogVersion(): number {
  return useSyncExternalStore(useReciterStore.subscribe, getRecitersVersion);
}

type FeatherName = React.ComponentProps<typeof Feather>['name'];

/** The symbols Home draws, with the Feather icon Android shows instead. */
export const HOME_SYMBOLS = {
  play: ['play.fill', 'play'],
  pause: ['pause.fill', 'pause'],
  chevron: ['chevron.forward', 'chevron-right'],
  sun: ['sun.max.fill', 'sun'],
  sunrise: ['sunrise.fill', 'sunrise'],
  sunset: ['sunset.fill', 'sunset'],
  moon: ['moon.stars.fill', 'moon'],
  sleep: ['moon.zzz.fill', 'moon'],
  crescent: ['moon.fill', 'moon'],
  book: ['book.closed.fill', 'book-open'],
  /** Read: an open book. */
  read: ['book', 'book-open'],
  /** The doors' outlined symbols, beside the Surahs tab's icon. */
  sunLine: ['sun.max', 'sun'],
  moonLine: ['moon', 'moon'],
  sleepLine: ['moon.zzz', 'moon'],
  library: ['books.vertical', 'book'],
  more: ['ellipsis', 'more-horizontal'],
  playlist: ['music.note.list', 'list'],
} as const satisfies Record<string, readonly [SFSymbol, FeatherName]>;

export type HomeSymbolName = keyof typeof HOME_SYMBOLS;

/** Feather icons that point along the reading direction. */
const MIRRORED: ReadonlySet<HomeSymbolName> = new Set(['chevron']);

export function HomeSymbol({
  name,
  size,
  color,
  weight = 'semibold',
}: {
  name: HomeSymbolName;
  size: number;
  color: string;
  weight?: 'regular' | 'medium' | 'semibold' | 'bold';
}) {
  const [symbol, fallback] = HOME_SYMBOLS[name];
  if (Platform.OS === 'ios') {
    return (
      <SymbolView name={symbol} size={size} tintColor={color} weight={weight} />
    );
  }
  return (
    <Feather
      name={fallback}
      size={size}
      color={color}
      style={
        I18nManager.isRTL && MIRRORED.has(name)
          ? {transform: [{scaleX: -1}]}
          : undefined
      }
    />
  );
}

/** A round reciter photo with a hairline, as on the Collection screens. */
export function ReciterAvatar({
  reciter,
  size,
  ring,
}: {
  reciter: Reciter;
  size: number;
  /** A ring in this colour instead of the hairline, for stacked faces. */
  ring?: string;
}) {
  const {theme} = useTheme();
  return (
    <View
      style={{
        width: size,
        height: size,
        borderRadius: size / 2,
        overflow: 'hidden',
        borderWidth: ring ? 2 : StyleSheet.hairlineWidth,
        borderColor: ring ?? groupedSeparatorColor(theme),
        backgroundColor: Color(theme.colors.text).alpha(0.06).string(),
      }}>
      <ReciterImage
        imageUrl={reciter.image_url ?? undefined}
        reciterName={reciter.name}
        style={styles.fill}
        profileIconSize={size * 0.4}
      />
    </View>
  );
}

/** Up to three overlapping reciter photos. */
export function ReciterFaces({
  reciters,
  size,
  ring,
}: {
  reciters: Reciter[];
  size: number;
  ring: string;
}) {
  return (
    <View style={styles.row}>
      {reciters.slice(0, 3).map((reciter, i) => (
        <View
          key={reciter.id}
          style={{marginStart: i === 0 ? 0 : -size * 0.32, zIndex: 3 - i}}>
          <ReciterAvatar reciter={reciter} size={size} ring={ring} />
        </View>
      ))}
    </View>
  );
}

/** Haptics are a nicety: a device without them just stays still. */
export function ignoreHaptics(): void {
  // Nothing to do.
}

const PRESS_SPRING = {damping: 18, stiffness: 420, mass: 0.5};

const AnimatedPressable = Animated.createAnimatedComponent(Pressable);

/** A Pressable that settles in a little while it is held. */
export function PressScale({
  style,
  children,
  scaleTo = 0.97,
  ...rest
}: Omit<PressableProps, 'style' | 'children'> & {
  style?: StyleProp<ViewStyle>;
  children: React.ReactNode;
  scaleTo?: number;
}) {
  const scale = useSharedValue(1);
  const animated = useAnimatedStyle(() => ({
    transform: [{scale: scale.value}],
  }));
  return (
    <AnimatedPressable
      {...rest}
      style={[style, animated]}
      onPressIn={e => {
        scale.value = withSpring(scaleTo, PRESS_SPRING);
        rest.onPressIn?.(e);
      }}
      onPressOut={e => {
        scale.value = withSpring(1, PRESS_SPRING);
        rest.onPressOut?.(e);
      }}>
      {children}
    </AnimatedPressable>
  );
}

/** Space above a section title, and from the title to its content. */
export const SECTION_TOP = moderateScale(30);
export const SECTION_TITLE_GAP = moderateScale(13);
export const HOME_MARGIN = moderateScale(16);

/**
 * Home's colours, from the theme: secondary text, the solid card the
 * Settings panels use, the faint fill of a round button and of a chip.
 */
export function useHomeColors() {
  const {theme} = useTheme();
  return {
    text: theme.colors.text,
    secondary: theme.isDarkMode
      ? 'rgba(255,255,255,0.58)'
      : theme.colors.textTertiary,
    card: groupedCardColor(theme),
    circle: Color(theme.colors.text).alpha(0.1).string(),
    chip: Color(theme.colors.text).alpha(0.07).string(),
    background: theme.colors.background,
  };
}

/** A section's title, as the shelves Home has them, with an optional action. */
export function HomeSectionTitle({
  title,
  action,
  onAction,
}: {
  title: string;
  action?: string;
  onAction?: () => void;
}) {
  const colors = useHomeColors();
  return (
    <View style={styles.sectionHeader}>
      <Text
        accessibilityRole="header"
        style={[styles.sectionTitle, {color: colors.text}]}
        numberOfLines={1}>
        {title}
      </Text>
      {action && onAction ? (
        <Pressable
          onPress={onAction}
          hitSlop={{top: 12, bottom: 12, left: 16, right: 8}}
          accessibilityRole="button">
          <Text style={[styles.actionText, {color: colors.secondary}]}>
            {action}
          </Text>
        </Pressable>
      ) : null}
    </View>
  );
}

/** Secondary text colour on a panel. */
export function secondaryText(text: string, dark: boolean): string {
  return Color(text)
    .alpha(dark ? 0.6 : 0.55)
    .string();
}

const styles = StyleSheet.create({
  fill: {
    width: '100%',
    height: '100%',
  },
  row: {
    flexDirection: 'row',
    alignItems: 'center',
  },
  sectionHeader: {
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'space-between',
    paddingHorizontal: HOME_MARGIN,
    marginTop: SECTION_TOP,
    marginBottom: SECTION_TITLE_GAP,
    gap: moderateScale(12),
  },
  sectionTitle: {
    flexShrink: 1,
    fontFamily: 'Manrope-SemiBold',
    fontSize: moderateScale(18),
    textAlign: 'left',
  },
  actionText: {
    fontFamily: 'Manrope-Medium',
    fontSize: moderateScale(13),
  },
});
