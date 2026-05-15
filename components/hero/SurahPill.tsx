/**
 * Sprint 14 — Surah pill (Qariah-only).
 *
 * Compact 75pt-height pill that routes to `(a.home)/browse-all-surahs`
 * (Mod 2 grid). Mirrors the `BrowseAllHero` shape (label + title + chevron)
 * but renders a surah-glyph mosaic background instead of reciter faces.
 *
 * Used by `ListenTabTopGrid` as the bottom-left tile.
 */

import React, {useMemo} from 'react';
import {View, Text, StyleSheet, Pressable} from 'react-native';
import {Link} from 'expo-router';
import {useTheme} from '@/hooks/useTheme';
import {moderateScale} from 'react-native-size-matters';
import Animated, {
  useSharedValue,
  useAnimatedStyle,
  withSpring,
} from 'react-native-reanimated';
import Svg, {Path} from 'react-native-svg';
import {SESSION_SEED, pickHeroTheme} from '@/components/hero/heroThemes';
import {Theme} from '@/utils/themeUtils';
import {SURAHS} from '@/data/surahData';
import {surahGlyphMap} from '@/utils/surahGlyphMap';
import Color from 'color';

const CARD_HEIGHT = moderateScale(75);
const GLYPH_COUNT = 8; // how many small glyphs to scatter as decoration

interface SurahPillProps {
  style?: object;
}

export function SurahPill({style}: SurahPillProps) {
  const {theme} = useTheme();
  // Pick a complementary theme — offset SESSION_SEED so it doesn't always
  // match BrowseAllHero's choice. Visual variety reads as intentional.
  const heroTheme = useMemo(() => pickHeroTheme(SESSION_SEED + 7), []);
  const isDark = theme.isDarkMode;

  const bg = isDark ? heroTheme.bg[0] : heroTheme.bgLight[0];
  const accentDim = isDark ? heroTheme.accentDim : heroTheme.accentDark;
  const accentLight = isDark ? heroTheme.accentLight : heroTheme.accentDark;
  const glyphColor = Color(
    isDark ? heroTheme.accentLight : heroTheme.accentDark,
  )
    .alpha(isDark ? 0.1 : 0.14)
    .toString();
  const chevronColor = isDark ? heroTheme.accent : heroTheme.accentDark;

  // Pre-pick decorative glyph IDs (deterministic per session for stability).
  const glyphIds = useMemo(() => {
    const ids: number[] = [];
    let s = SESSION_SEED + 31;
    for (let i = 0; i < GLYPH_COUNT; i++) {
      s = (s * 16807 + 11) % 2147483647;
      ids.push(((s & 0x7fffffff) % SURAHS.length) + 1);
    }
    return ids;
  }, []);

  const scale = useSharedValue(1);
  const pressAnimStyle = useAnimatedStyle(() => ({
    transform: [{scale: scale.value}],
  }));
  const handlePressIn = () => {
    scale.value = withSpring(0.98, {damping: 20, stiffness: 400, mass: 0.5});
  };
  const handlePressOut = () => {
    scale.value = withSpring(1, {damping: 20, stiffness: 400, mass: 0.5});
  };

  const styles = useMemo(() => createStyles(theme), [theme]);

  return (
    <Animated.View style={[styles.container, pressAnimStyle, style]}>
      <Link href="/(tabs)/(a.home)/browse-all-surahs" asChild>
        <Pressable
          onPressIn={handlePressIn}
          onPressOut={handlePressOut}
          style={{flex: 1}}>
          {/* Solid background */}
          <View style={[StyleSheet.absoluteFill, {backgroundColor: bg}]} />

          {/* Decorative scattered surah glyphs.
           * Sprint 14 code-review fix — use moderateScale pixel positions
           * instead of percentage strings on <Text>. Percentage values for
           * `left`/`top` on absolutely-positioned <Text> are undocumented
           * RN behavior and lean on @types/react-native version specifics.
           * The pill is a known 75pt-tall container so pixel math is fine. */}
          <View style={styles.glyphLayer} pointerEvents="none">
            {glyphIds.map((id, i) => (
              <Text
                key={i}
                style={[
                  styles.glyph,
                  {
                    color: glyphColor,
                    left: moderateScale(8 + ((i * 22) % 140)),
                    top: moderateScale(4 + ((i * 13) % 38)),
                    fontSize: moderateScale(18 + (i % 3) * 4),
                  },
                ]}>
                {surahGlyphMap[id]}
              </Text>
            ))}
          </View>

          {/* Content */}
          <View style={styles.content}>
            <View style={styles.textContainer}>
              <Text style={[styles.label, {color: accentDim}]}>BROWSE</Text>
              <Text style={[styles.title, {color: accentLight}]}>
                Every Surah
              </Text>
            </View>
            <View style={styles.chevron}>
              <Svg
                width={moderateScale(16)}
                height={moderateScale(16)}
                viewBox="0 0 24 24">
                <Path
                  d="M9 6l6 6-6 6"
                  stroke={chevronColor}
                  strokeWidth={2.5}
                  strokeLinecap="round"
                  strokeLinejoin="round"
                  fill="none"
                />
              </Svg>
            </View>
          </View>
        </Pressable>
      </Link>
    </Animated.View>
  );
}

const createStyles = (_theme: Theme) =>
  StyleSheet.create({
    container: {
      height: CARD_HEIGHT,
      borderRadius: moderateScale(20),
      overflow: 'hidden',
    },
    glyphLayer: {
      ...StyleSheet.absoluteFillObject,
      overflow: 'hidden',
    },
    glyph: {
      position: 'absolute',
      fontFamily: 'SurahNames',
    },
    content: {
      flex: 1,
      flexDirection: 'row',
      alignItems: 'center',
      paddingHorizontal: moderateScale(14),
      paddingVertical: moderateScale(8),
    },
    textContainer: {
      flex: 1,
      justifyContent: 'center',
    },
    label: {
      fontFamily: 'Manrope-Bold',
      fontSize: moderateScale(9),
      letterSpacing: 0.5,
      marginBottom: moderateScale(2),
    },
    title: {
      fontFamily: 'Manrope-SemiBold',
      fontSize: moderateScale(13),
    },
    chevron: {
      marginLeft: moderateScale(8),
    },
  });
