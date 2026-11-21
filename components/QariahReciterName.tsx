// @ai-generated
// Qariah (#920, TECH_DEBT #402, option B): a qariah name on one line that
// keeps a trailing Arabic honorific whole. The name and the honorific are two
// texts in one row: the name cuts with "…", the honorific does not shrink.
// The era note does not show on the name line. A name with no honorific
// renders as one Text, exactly as before. Approved mock:
// planning/ux/920-honorific-name/decision.md.
import React, {useMemo} from 'react';
import {
  StyleSheet,
  Text,
  View,
  type StyleProp,
  type TextStyle,
  type ViewStyle,
} from 'react-native';
import {splitQariahName} from '@/utils/qariahNameParts';

/** The Plex Sans Arabic SemiBold font that i18n/fonts.ts registers in both UI languages. */
export const HONORIFIC_FONT_FAMILY = 'IBMPlexSansArabic-SemiBold';

/** Style keys that place the line, not the glyphs: they go on the row. */
const LAYOUT_KEYS = [
  'width',
  'minWidth',
  'maxWidth',
  'margin',
  'marginTop',
  'marginBottom',
  'marginLeft',
  'marginRight',
  'marginStart',
  'marginEnd',
  'marginHorizontal',
  'marginVertical',
  'alignSelf',
  'flex',
  'flexShrink',
  'flexGrow',
] as const;

interface QariahReciterNameProps {
  /** The full display name (`getReciterDisplayName`). */
  name: string;
  /** The text style of the name line, as the card used it before. */
  style?: StyleProp<TextStyle>;
  /**
   * True when the name line is not inside an accessible control: the row is
   * then one accessibility element with the full name. Inside a control the
   * control's label names the qariah.
   */
  ownElement?: boolean;
  testID?: string;
}

export function QariahReciterName({
  name,
  style,
  ownElement = false,
  testID,
}: QariahReciterNameProps) {
  const parts = useMemo(() => splitQariahName(name), [name]);
  const split = useMemo(() => {
    if (!parts.honorific) return null;
    const flat: Record<string, unknown> = {
      ...(StyleSheet.flatten(style) ?? {}),
    };
    const row: Record<string, unknown> = {};
    for (const key of LAYOUT_KEYS) {
      if (key in flat) {
        row[key] = flat[key];
        delete flat[key];
      }
    }
    const centred = flat.textAlign === 'center';
    delete flat.textAlign;
    return {
      row: [
        styles.row,
        centred && styles.centred,
        row as ViewStyle,
      ] as StyleProp<ViewStyle>,
      text: flat as TextStyle,
    };
  }, [parts.honorific, style]);

  if (!split) {
    return (
      <Text style={style} numberOfLines={1} testID={testID}>
        {name}
      </Text>
    );
  }

  return (
    <View
      style={split.row}
      testID={testID}
      accessible={ownElement || undefined}
      accessibilityRole={ownElement ? 'text' : undefined}
      accessibilityLabel={ownElement ? name : undefined}>
      <Text style={[split.text, styles.base]} numberOfLines={1}>
        {parts.base}
      </Text>
      <Text
        style={[split.text, styles.honorific]}
        numberOfLines={1}
        testID="qariah-name-honorific">
        {parts.honorific}
      </Text>
    </View>
  );
}

const styles = StyleSheet.create({
  row: {
    flexDirection: 'row',
    alignItems: 'baseline',
    gap: 4,
    minWidth: 0,
    flexShrink: 1,
  },
  centred: {
    justifyContent: 'center',
  },
  base: {
    flexShrink: 1,
  },
  honorific: {
    flexShrink: 0,
    fontFamily: HONORIFIC_FONT_FAMILY,
    letterSpacing: 0,
  },
});
