// @ai-generated
import React, {useMemo, useSyncExternalStore} from 'react';
import {StyleSheet, View} from 'react-native';
import {getMicLevels, subscribeMicLevels} from '@/services/recitation/micLevel';

/**
 * The recitation as it comes in: one bar per 100 ms, newest at the
 * trailing edge beside a playhead, older bars fading out.
 */
export function LiveWaveform({
  height,
  color,
}: {
  height: number;
  color: string;
}): React.JSX.Element {
  const levels = useSyncExternalStore(
    subscribeMicLevels,
    getMicLevels,
    getMicLevels,
  );
  const n = levels.length;
  return (
    <View
      style={[styles.row, {height}]}
      accessibilityElementsHidden
      importantForAccessibility="no-hide-descendants">
      {levels.map((level, i) => (
        <View key={i} style={styles.slot}>
          <View
            style={[
              styles.bar,
              {
                height: Math.max(3, height * (0.06 + 0.94 * level)),
                backgroundColor: color,
                opacity: 0.3 + (0.7 * (i + 1)) / n,
              },
            ]}
          />
        </View>
      ))}
      <View style={[styles.playhead, {backgroundColor: color}]} />
    </View>
  );
}

/** The same bars at rest, as artwork: the Recite card on the Search tab. */
export function WaveDecoration({
  bars,
  height,
  color,
  seed = 7,
}: {
  bars: number;
  height: number;
  color: string;
  seed?: number;
}): React.JSX.Element {
  const heights = useMemo(() => {
    let x = seed;
    const random = () => {
      x = (x * 16807) % 2147483647;
      return x / 2147483647;
    };
    return Array.from({length: bars}, (_, i) => {
      const envelope = 0.35 + 0.65 * Math.abs(Math.sin(i * 0.33));
      return Math.max(3, height * (0.18 + 0.82 * random() * envelope));
    });
  }, [bars, height, seed]);
  return (
    <View
      style={[styles.row, {height}]}
      accessibilityElementsHidden
      importantForAccessibility="no-hide-descendants">
      {heights.map((h, i) => (
        <View key={i} style={styles.slot}>
          <View style={[styles.bar, {height: h, backgroundColor: color}]} />
        </View>
      ))}
    </View>
  );
}

const styles = StyleSheet.create({
  row: {
    flexDirection: 'row',
    alignItems: 'center',
  },
  slot: {
    flex: 1,
    alignItems: 'center',
  },
  bar: {
    width: '60%',
    borderRadius: 2,
  },
  playhead: {
    width: 2,
    alignSelf: 'stretch',
    borderRadius: 1,
    marginStart: 2,
  },
});
