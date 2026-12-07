// @ai-generated
import React from 'react';
import {Platform} from 'react-native';
import {SymbolView, type SFSymbol} from 'expo-symbols';
import {Ionicons} from '@expo/vector-icons';
import Color from 'color';
import {moderateScale} from '@/utils/scale';

/**
 * Apple Music's album-header action row, shared by the reciter page and the
 * Collection screens: 48pt circles and a 160 by 48pt pill, 14pt apart, on
 * one centred line. Raw points, not moderateScale, so they match Apple.
 * Colour roles: the pill is the solid, inverted button (text colour fill,
 * background colour label); circles are a quiet tint of the text colour,
 * with no border.
 */
export const ACTION_ROW = {
  circle: 48,
  pillWidth: 160,
  gap: 14,
  glyph: 20,
  pillGlyph: 17,
  pillFont: 17,
} as const;

export const actionCircleStyle = (text: string) => ({
  width: ACTION_ROW.circle,
  height: ACTION_ROW.circle,
  borderRadius: ACTION_ROW.circle / 2,
  backgroundColor: Color(text).alpha(0.1).toString(),
  alignItems: 'center' as const,
  justifyContent: 'center' as const,
});

export const actionPillStyle = (text: string) => ({
  minWidth: ACTION_ROW.pillWidth,
  height: ACTION_ROW.circle,
  borderRadius: ACTION_ROW.circle / 2,
  backgroundColor: text,
  flexDirection: 'row' as const,
  alignItems: 'center' as const,
  justifyContent: 'center' as const,
  gap: 6,
  paddingHorizontal: 20,
});

/** An SF Symbol on iOS, the matching Ionicon elsewhere. */
export function ActionGlyph({
  symbol,
  fallback,
  color,
  size = ACTION_ROW.glyph,
}: {
  symbol: SFSymbol;
  fallback: React.ComponentProps<typeof Ionicons>['name'];
  color: string;
  size?: number;
}) {
  const s = moderateScale(size);
  return Platform.OS === 'ios' ? (
    <SymbolView name={symbol} size={s} tintColor={color} weight="semibold" />
  ) : (
    <Ionicons name={fallback} size={s} color={color} />
  );
}
