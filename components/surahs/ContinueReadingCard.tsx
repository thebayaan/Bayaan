// @ai-generated
import React from 'react';
import {Pressable, StyleSheet, Text, View} from 'react-native';
import {useRouter} from 'expo-router';
import {Feather} from '@expo/vector-icons';
import {useTranslation} from 'react-i18next';
import {useTheme} from '@/hooks/useTheme';
import {moderateScale} from '@/utils/scale';
import {juzOfPage} from '@/services/mushaf/pageEditions';
import {editionParams} from '@/utils/pageEditionParams';
import {getSurahDisplayName, localizeDigits} from '@/i18n/format';
import {latinLetterSpacing} from '@/utils/rtl';
import type {Surah} from '@/data/surahData';
import {useContinueReading} from '@/components/hero/ContinueReadingHero';
import {SurahCover} from '@/components/collection/CollectionArt';
import {
  PANEL_ART_GAP,
  PANEL_ART_RADIUS,
  PANEL_ART_SIZE,
  PANEL_MARGIN,
  PANEL_RADIUS,
  PANEL_ROW_PADDING,
  usePanelColor,
} from '@/components/collection/CollectionPanel';

const READ_BUTTON_SIZE = moderateScale(40);

/**
 * The Surahs tab's Continue reading card: one panel with the surah's cover,
 * its name and the page, opening the Mushaf where the reader left off.
 * Hidden until something has been read. Corners are
 * concentric: a 24pt panel with a 16pt inset holds 8pt artwork.
 */
export function ContinueReadingCard({
  onLongPress,
}: {
  onLongPress?: (surah: Surah) => void;
}) {
  const {theme} = useTheme();
  const {t} = useTranslation(['home', 'common']);
  const panel = usePanelColor();
  const {surah, page, edition, resumed} = useContinueReading();
  const router = useRouter();

  // Nothing read yet: no card at all (Osman, 2026-12-07).
  if (!resumed) return null;

  const label = t('hero.continueReading');
  const name = getSurahDisplayName(surah);
  const detail = page
    ? `${t('common:labels.pageNumber', {
        number: localizeDigits(page),
      })} · ${t('common:labels.juzNumber', {
        number: localizeDigits(juzOfPage(page, edition)),
      })}`
    : t('common:counts.ayahs', {count: surah.verses_count});

  return (
    // A plain Pressable, not <Link asChild>: Link's slot drops a function
    // style, which left the card with no background or margins.
    <Pressable
      onPress={() =>
        router.push({
          pathname: '/mushaf',
          params: page
            ? {page: page.toString(), ...editionParams(edition)}
            : {surah: surah.id.toString()},
        })
      }
      onLongPress={onLongPress ? () => onLongPress(surah) : undefined}
      delayLongPress={500}
      accessibilityRole="button"
      accessibilityLabel={`${label}, ${name}, ${detail}`}
      style={({pressed}) => [
        styles.card,
        {backgroundColor: panel},
        pressed && styles.pressed,
      ]}>
      <SurahCover
        surahId={surah.id}
        size={PANEL_ART_SIZE}
        radius={PANEL_ART_RADIUS}
      />
      <View style={styles.text} accessibilityElementsHidden>
        <Text
          style={[
            styles.label,
            {
              color: theme.colors.textSecondary,
              fontFamily: theme.fonts.bold,
            },
          ]}
          numberOfLines={1}>
          {label}
        </Text>
        <Text
          style={[
            styles.name,
            {color: theme.colors.text, fontFamily: theme.fonts.bold},
          ]}
          numberOfLines={1}>
          {name}
        </Text>
        <Text
          style={[
            styles.detail,
            {
              color: theme.colors.textSecondary,
              fontFamily: theme.fonts.medium,
            },
          ]}
          numberOfLines={1}>
          {detail}
        </Text>
      </View>
      <View
        style={[styles.readButton, {backgroundColor: theme.colors.text}]}
        accessibilityElementsHidden>
        <Feather
          name="book-open"
          size={moderateScale(17)}
          color={theme.colors.background}
        />
      </View>
    </Pressable>
  );
}

const styles = StyleSheet.create({
  card: {
    flexDirection: 'row',
    alignItems: 'center',
    marginHorizontal: PANEL_MARGIN,
    padding: PANEL_ROW_PADDING,
    borderRadius: PANEL_RADIUS,
    borderCurve: 'continuous',
    gap: PANEL_ART_GAP,
  },
  pressed: {opacity: 0.7},
  text: {flex: 1, minWidth: 0, gap: moderateScale(1)},
  label: {
    fontSize: moderateScale(10.5),
    letterSpacing: latinLetterSpacing(0.6),
  },
  name: {fontSize: moderateScale(16)},
  detail: {fontSize: moderateScale(12.5)},
  readButton: {
    width: READ_BUTTON_SIZE,
    height: READ_BUTTON_SIZE,
    borderRadius: READ_BUTTON_SIZE / 2,
    alignItems: 'center',
    justifyContent: 'center',
  },
});
