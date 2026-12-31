import React, {forwardRef, type ComponentRef} from 'react';
import {View, StyleSheet, ScrollView, type ScrollViewProps} from 'react-native';
import {useLocalSearchParams} from 'expo-router';
import {useTheme} from '@/hooks/useTheme';
import {MushafOptionsContent} from '@/components/mushaf-options/MushafOptionsContent'; // @ai
import type {OptionsCard} from '@/components/mushaf-options/readingLayout';

const VALID_CARDS = new Set<OptionsCard>([
  'text',
  'verse',
  'highlights',
  'words',
  'recitation',
]);

// @ai: the screen's scroll view sits under the large title, as on every
// settings screen.
const SettingsScrollView = forwardRef<
  ComponentRef<typeof ScrollView>,
  ScrollViewProps
>(function SettingsScrollView(props, ref) {
  return (
    <ScrollView
      ref={ref}
      {...props}
      contentInsetAdjustmentBehavior="automatic"
    />
  );
});

export default function MushafSettingsScreen() {
  const {theme} = useTheme();
  const {card} = useLocalSearchParams<{card?: string}>();
  const initialCard =
    typeof card === 'string' && VALID_CARDS.has(card as OptionsCard)
      ? (card as OptionsCard)
      : null;

  return (
    <View
      style={[
        styles.container,
        {
          backgroundColor: theme.colors.background,
        },
      ]}>
      {/* @ai: the same Reading options as the mushaf's sheet */}
      <MushafOptionsContent
        context="settings"
        ScrollComponent={SettingsScrollView}
        initialCard={initialCard}
      />
    </View>
  );
}

const styles = StyleSheet.create({
  container: {
    flex: 1,
  },
});
