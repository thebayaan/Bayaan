// @ai-generated
import React from 'react';
import {View} from 'react-native';
import {QuranIdArt} from './QuranIdArtworkView';

interface QuranIdMarkProps {
  /** Side length in points. */
  size: number;
}

/**
 * The Quran ID mark from the partner kit. Use it only where the words
 * "Quran ID" appear beside it; it is decorative, so screen readers skip it.
 */
export const QuranIdMark: React.FC<QuranIdMarkProps> = ({size}) => (
  <View
    accessibilityElementsHidden
    importantForAccessibility="no-hide-descendants"
    testID="quran-id-mark">
    <QuranIdArt art="mark" height={size} />
  </View>
);
