// @ai-generated
import React, {
  useCallback,
  useEffect,
  useMemo,
  useRef,
  useState,
  type ComponentRef,
} from 'react';
import {
  Platform,
  Pressable,
  ScrollView as RNScrollView,
  StyleSheet,
  Text,
  View,
  type LayoutChangeEvent,
  type NativeScrollEvent,
  type NativeSyntheticEvent,
  type ScrollViewProps,
} from 'react-native';
import Animated, {
  useAnimatedStyle,
  useReducedMotion,
  useSharedValue,
  withTiming,
} from 'react-native-reanimated';
import {runOnJS} from 'react-native-worklets';
import {Feather} from '@expo/vector-icons';
import {useTranslation} from 'react-i18next';
import {useBottomInset} from '@/hooks/useBottomInset';
import {useTheme} from '@/hooks/useTheme';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {hideSheet} from '@/components/sheets/sheetControl';
import {useSheetBottomPadding} from '@/components/sheets/useSheetBottomPadding';
import {isRTL} from '@/utils/rtl';
import {moderateScale} from '@/utils/scale';
import type {Theme} from '@/utils/themeUtils';
import {FallbackBanner} from './FallbackBanner';
import {HighlightsCard} from './HighlightsCard';
import {MushafTextRow, MushafTextScreen} from './MushafTextScreen';
import {RecitationCard} from './RecitationCard';
import {TextCard} from './TextCard';
import {LayoutSection, ThemeSection, ViewSection} from './TopSections';
import {UnderVerseCard, WordDetailsCard} from './WordCards';
import {
  EASE_OUT,
  FADE_MS,
  LoopsActiveContext,
  PUSH_MS,
  ThemeCrossfade,
} from './motion';
import {
  OptionsSurfaceContext,
  PAGE_INSET,
  SECTION_GAP,
  textAlpha,
  useOptionStyles,
} from './optionStyles';
import {toggleCard, type OptionsCard} from './readingLayout';
import {useSheetGrowth} from './useSheetGrowth';

export type MushafOptionsContext = 'mushaf' | 'player' | 'settings';

/** Space under the last card on the Settings page. */
const SETTINGS_BOTTOM_PADDING = moderateScale(40);

/** Scrolled at most this far, the options count as at their top. */
export const NEAR_TOP = moderateScale(48);

/**
 * The Reading options: View, Layout and Theme always showing, then folded
 * cards (one open at a time) and a row that pushes the Mushaf text screen.
 * Opening a card or the screen grows the sheet to its large height. From
 * the player, View and Layout are hidden and the sheet starts at Theme.
 * In Settings it is a full page under the screen's own title: no header,
 * and white cards in light mode as in the Settings list.
 * Fills its parent: the sheet, the iPad popover or the Settings screen.
 */
export function MushafOptionsContent({
  context = 'mushaf',
  ScrollComponent = RNScrollView,
  onClose,
  onGrow,
  onShrink,
  crossfadeBackground = false,
  initialCard = null,
}: {
  context?: MushafOptionsContext;
  /** The sheet passes its own ScrollView so drags scroll before closing. */
  ScrollComponent?: React.ComponentType<ScrollViewProps>;
  /** Closes the surface; the sheet's own hide by default. */
  onClose?: () => void;
  /** Snaps the React Native sheet to its top point. */
  onGrow?: () => void;
  /** Snaps the React Native sheet back to its opening point. */
  onShrink?: () => void;
  /** Fade the sheet's own background on a theme change (no native sheet). */
  crossfadeBackground?: boolean;
  /** Optional card to start expanded (e.g. from a deep link). */
  initialCard?: OptionsCard | null;
}): React.JSX.Element {
  const styles = useOptionStyles();
  const {theme} = useTheme();
  const local = useMemo(() => createStyles(theme), [theme]);
  const {t} = useTranslation('sheets');
  const reduceMotion = useReducedMotion();
  const viewMode = useMushafSettingsStore(s => s.viewMode);
  const fromPlayer = context === 'player';
  const inSettings = context === 'settings';
  // The player reads verse by verse, as the List view does.
  const listLike = fromPlayer || viewMode === 'list';

  const [openCard, setOpenCard] = useState<OptionsCard | null>(initialCard);
  const [pushed, setPushed] = useState(false);
  const [pushMounted, setPushMounted] = useState(false);
  const scrollRef = useRef<ComponentRef<typeof RNScrollView>>(null);

  useEffect(() => {
    if (initialCard) setOpenCard(initialCard);
  }, [initialCard]);

  useEffect(() => {
    if (initialCard === 'recitation') {
      const t1 = setTimeout(() => {
        scrollRef.current?.scrollToEnd({animated: false});
      }, 150);
      const t2 = setTimeout(() => {
        scrollRef.current?.scrollToEnd({animated: false});
      }, 650);
      return () => {
        clearTimeout(t1);
        clearTimeout(t2);
      };
    }
  }, [initialCard]);
  // Where the options are scrolled to: the sheet only drops back to its
  // opening height when the last card closes near the top.
  const scrollY = useRef(0);
  const onScroll = useCallback(
    (event: NativeSyntheticEvent<NativeScrollEvent>) => {
      scrollY.current = event.nativeEvent.contentOffset.y;
    },
    [],
  );
  const canShrink = useCallback(() => scrollY.current <= NEAR_TOP, []);
  useSheetGrowth({
    grow: openCard !== null || pushed,
    canShrink,
    onGrow,
    onShrink,
  });

  // The cards the current view no longer shows cannot stay open.
  useEffect(() => {
    if (!listLike && openCard === 'verse') setOpenCard(null);
  }, [listLike, openCard]);

  const sheetBottomPadding = useSheetBottomPadding(
    moderateScale(18),
    SECTION_GAP,
  );
  // Android's tab bar and mini player float over the Settings screen, and
  // nothing insets the scroll view for them: the last row would sit under them.
  const tabBarInset = useBottomInset();
  const settingsBottomPadding =
    Platform.OS === 'android'
      ? tabBarInset + moderateScale(16)
      : SETTINGS_BOTTOM_PADDING;
  const bottomPadding = inSettings ? settingsBottomPadding : sheetBottomPadding;
  const toggle = useCallback(
    (card: OptionsCard) => () => setOpenCard(open => toggleCard(open, card)),
    [],
  );
  const close = useCallback(() => {
    if (onClose) onClose();
    else hideSheet('mushaf-layout');
  }, [onClose]);

  // The Mushaf text screen slides in over the options; the options slide
  // a little the other way and fade. Under Reduce Motion they cross-fade.
  const push = useSharedValue(0);
  const width = useSharedValue(0);
  const direction = isRTL ? -1 : 1;
  const openScreen = useCallback(() => {
    setPushMounted(true);
    setPushed(true);
  }, []);
  const closeScreen = useCallback(() => setPushed(false), []);
  useEffect(() => {
    if (!pushMounted) return;
    push.value = withTiming(
      pushed ? 1 : 0,
      {duration: reduceMotion ? FADE_MS : PUSH_MS, easing: EASE_OUT},
      finished => {
        if (finished && !pushed) runOnJS(setPushMounted)(false);
      },
    );
  }, [pushed, pushMounted, reduceMotion, push]);
  const mainStyle = useAnimatedStyle(() => ({
    opacity: 1 - push.value,
    transform: [
      {
        translateX: reduceMotion
          ? 0
          : -0.3 * width.value * push.value * direction,
      },
    ],
  }));
  const screenStyle = useAnimatedStyle(() => ({
    opacity: reduceMotion ? push.value : 1,
    transform: [
      {
        translateX: reduceMotion
          ? 0
          : (1 - push.value) * width.value * direction,
      },
    ],
  }));
  const onBodyLayout = (event: LayoutChangeEvent): void => {
    width.value = event.nativeEvent.layout.width;
  };

  return (
    <OptionsSurfaceContext.Provider value={inSettings ? 'page' : 'sheet'}>
      <View style={local.root}>
        {inSettings ? null : (
          <View style={local.header}>
            <Text style={styles.sheetTitle} accessibilityRole="header">
              {t('mushafOptions.title')}
            </Text>
            <Pressable
              onPress={close}
              style={({pressed}) => [
                local.close,
                pressed && local.closePressed,
              ]}
              accessibilityRole="button"
              accessibilityLabel={t('mushafOptions.close')}
              hitSlop={8}
              testID="mushaf-options-close">
              <Feather
                name="x"
                size={moderateScale(16)}
                color={theme.colors.text}
              />
            </Pressable>
          </View>
        )}
        <View style={local.body} onLayout={onBodyLayout}>
          <Animated.View
            style={[StyleSheet.absoluteFill, mainStyle]}
            pointerEvents={pushed ? 'none' : 'auto'}
            accessibilityElementsHidden={pushed}
            importantForAccessibility={pushed ? 'no-hide-descendants' : 'auto'}>
            <LoopsActiveContext.Provider value={!pushed}>
              <ScrollComponent
                // @ts-expect-error ScrollComponent may be a forwardRef or function wrapper
                ref={scrollRef}
                style={local.scroll}
                showsVerticalScrollIndicator={false}
                onScroll={onScroll}
                scrollEventThrottle={32}
                contentContainerStyle={[
                  local.content,
                  {paddingBottom: bottomPadding},
                ]}>
                <FallbackBanner />
                {fromPlayer ? null : (
                  <>
                    <ViewSection />
                    <LayoutSection />
                  </>
                )}
                <ThemeSection />
                <TextCard
                  open={openCard === 'text'}
                  onToggle={toggle('text')}
                  listLike={listLike}
                />
                {listLike ? (
                  <UnderVerseCard
                    open={openCard === 'verse'}
                    onToggle={toggle('verse')}
                  />
                ) : null}
                <HighlightsCard
                  open={openCard === 'highlights'}
                  onToggle={toggle('highlights')}
                  listLike={listLike}
                />
                <WordDetailsCard
                  open={openCard === 'words'}
                  onToggle={toggle('words')}
                />
                {fromPlayer ? null : (
                  <RecitationCard
                    open={openCard === 'recitation'}
                    onToggle={toggle('recitation')}
                  />
                )}
                <MushafTextRow onPress={openScreen} />
              </ScrollComponent>
            </LoopsActiveContext.Provider>
          </Animated.View>
          {pushMounted ? (
            <Animated.View style={[StyleSheet.absoluteFill, screenStyle]}>
              <MushafTextScreen
                onBack={closeScreen}
                ScrollComponent={ScrollComponent}
                bottomPadding={bottomPadding}
              />
            </Animated.View>
          ) : null}
        </View>
        {crossfadeBackground ? (
          <ThemeCrossfade color={theme.colors.background} />
        ) : null}
      </View>
    </OptionsSurfaceContext.Provider>
  );
}

function createStyles(theme: Theme) {
  return StyleSheet.create({
    root: {
      flex: 1,
    },
    header: {
      flexDirection: 'row',
      alignItems: 'center',
      justifyContent: 'space-between',
      paddingStart: PAGE_INSET + moderateScale(6),
      paddingEnd: PAGE_INSET,
      paddingTop: moderateScale(4),
      paddingBottom: moderateScale(12),
    },
    close: {
      width: moderateScale(32),
      height: moderateScale(32),
      borderRadius: moderateScale(16),
      alignItems: 'center',
      justifyContent: 'center',
      backgroundColor: textAlpha(theme, 0.07),
    },
    closePressed: {
      backgroundColor: textAlpha(theme, 0.13),
    },
    body: {
      flex: 1,
      overflow: 'hidden',
    },
    scroll: {
      flex: 1,
    },
    content: {
      paddingHorizontal: PAGE_INSET,
      paddingTop: moderateScale(4),
    },
  });
}
