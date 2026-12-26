// @ai-generated
import React from 'react';
import Svg, {Path} from 'react-native-svg';
import {QURAN_ID_ART, type QuranIdArtKey} from './quranIdArt';

interface QuranIdArtProps {
  art: QuranIdArtKey;
  /** Rendered height in points; the width follows the artwork's aspect ratio. */
  height: number;
}

/**
 * Draws one piece of partner-kit artwork exactly as supplied. Decorative:
 * the control around it carries the accessible name.
 */
export const QuranIdArt: React.FC<QuranIdArtProps> = ({art, height}) => {
  const artwork = QURAN_ID_ART[art];
  const width = (height * artwork.width) / artwork.height;
  return (
    <Svg
      width={width}
      height={height}
      viewBox={artwork.viewBox}
      fill="none"
      accessible={false}
      importantForAccessibility="no-hide-descendants"
      pointerEvents="none">
      {artwork.paths.map((path, index) => (
        <Path key={index} {...path} />
      ))}
    </Svg>
  );
};
