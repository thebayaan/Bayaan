/**
 * Sprint 14 — Listen-tab top grid (Qariah-only).
 *
 * Replaces the Sprint 13 stacked layout (BrowseAllHero + RandomRecitationHero
 * vertical) with a 3-tile grid per the Mod 1 hand sketch:
 *
 *   ┌──────────────┬─────────┐
 *   │ Reciters     │         │
 *   ├──────────────┤ Shuffle │
 *   │ Surahs       │         │
 *   └──────────────┴─────────┘
 *
 * - Left column: stacked Reciter pill (top) + Surah pill (bottom). Same
 *   dimensions. Each routes to the All-* browse screen for that domain.
 * - Right column: tall Shuffle pill spanning the full height. Wraps
 *   `RandomRecitationHero` with a height override so the existing logic
 *   (face mosaic / random-recitation play) is preserved.
 *
 * Drops the standalone "Explore by Surah" home row from S13 — the Surah
 * pill here is its replacement entry point. Both routes ultimately feed
 * `(a.home)/browse-all-surahs` (which then surfaces filtered reciters per
 * surah on tap).
 *
 * Rolled back (entirely) by setting `qariahListenTabTopGrid: false` —
 * `RecitersView` falls through to the upstream `RecitersHero`.
 */

import React, {useMemo} from 'react';
import {View, StyleSheet} from 'react-native';
import {moderateScale} from 'react-native-size-matters';
import {BrowseAllHero} from '@/components/hero/BrowseAllHero';
import {SurahPill} from '@/components/hero/SurahPill';
import {RandomRecitationHero} from '@/components/hero/RandomRecitationHero';

const PILL_HEIGHT = moderateScale(75);
const COLUMN_GAP = moderateScale(8);
const ROW_GAP = moderateScale(8);
const TOTAL_HEIGHT = PILL_HEIGHT * 2 + ROW_GAP;

export function ListenTabTopGrid() {
  const styles = useMemo(() => createStyles(), []);

  return (
    <View style={styles.container}>
      {/* Left column — stacked Reciter (top) + Surah (bottom) pills.
          flex: 2 keeps the left column wider than the Shuffle column,
          matching the Mod 1 sketch proportions while keeping the two
          left pills the same width as each other. */}
      <View style={styles.leftColumn}>
        <View style={styles.leftPill}>
          <BrowseAllHero />
        </View>
        <View style={styles.leftPillSpacer} />
        <View style={styles.leftPill}>
          <SurahPill />
        </View>
      </View>

      {/* Column gap */}
      <View style={styles.columnGap} />

      {/* Right column — tall Shuffle pill. RandomRecitationHero accepts a
          `style` prop that we override with the full-tile height; the
          component's container style merges {height} = full grid height.
          isCompact=false avoids the 75pt forced shrink it would otherwise
          apply. */}
      <View style={styles.rightColumn}>
        <RandomRecitationHero isCompact={false} style={styles.shufflePill} />
      </View>
    </View>
  );
}

const createStyles = () =>
  StyleSheet.create({
    container: {
      flexDirection: 'row',
      paddingHorizontal: moderateScale(16),
      height: TOTAL_HEIGHT,
    },
    leftColumn: {
      flex: 1,
      flexDirection: 'column',
    },
    leftPill: {
      height: PILL_HEIGHT,
    },
    leftPillSpacer: {
      height: ROW_GAP,
    },
    columnGap: {
      width: COLUMN_GAP,
    },
    // Sprint 14 user feedback — narrow the Shuffle rectangle to just fit
    // the literal "SHUFFLE" label (font size unchanged). 88pt comfortably
    // accommodates 13pt-bold-uppercase text with the inherited 14pt padding.
    rightColumn: {
      width: moderateScale(88),
    },
    shufflePill: {
      height: TOTAL_HEIGHT,
    },
  });
