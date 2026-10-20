import React, {useMemo, useState, useCallback} from 'react';
import {View, Text, Pressable} from 'react-native';
import {moderateScale} from 'react-native-size-matters';
import {ScaledSheet} from 'react-native-size-matters';
import {useTranslation} from 'react-i18next';
import {Theme} from '@/utils/themeUtils';
import {useTheme} from '@/hooks/useTheme';
import {ReciterImage} from '@/components/ReciterImage';
import {ReciterHeaderProps} from '@/components/reciter-profile/types';
import {Link} from 'expo-router';
import {USE_GLASS} from '@/hooks/useGlassProps';
import {Reciter} from '@/data/reciterData';
// @ai-start
import {getReciterDisplayName} from '@/i18n/format';
import {
  getCatalogRewayahLabel,
  getCountryDisplayName,
  getReciterBio,
  getTranslationLanguageName,
} from '@/i18n/qariahCatalog';
// @ai-end

/**
 * Bio paragraph length above which the "Read more" toggle appears.
 * 240 chars ~ 3 lines on most screens at the current type scale.
 */
const BIO_TRUNCATE_CHARS = 240;

function countUniqueSurahs(reciter: Reciter): number {
  const ids = new Set<number>();
  for (const rewayah of reciter.rewayat) {
    for (const id of rewayah.surah_list) {
      if (id != null) ids.add(id);
    }
  }
  return ids.size;
}

// @ai-start
export const ReciterHeader: React.FC<ReciterHeaderProps> = ({
  reciter,
  showSearch,
  insets,
}) => {
  const {theme} = useTheme();
  const {t} = useTranslation(['player', 'common', 'sheets', 'qariah']);
  const styles = createStyles(theme);

  const surahCount = useMemo(() => countUniqueSurahs(reciter), [reciter]);
  const rewayatCount = reciter.rewayat.length;
  const metaParts: string[] = [];
  if (surahCount > 0) {
    metaParts.push(t('reciterProfile.surahCount', {count: surahCount}));
  }
  if (rewayatCount > 0) {
    metaParts.push(t('reciterProfile.rewayatCount', {count: rewayatCount}));
  }

  // @ai-start Qariah (Sprint 6, Sprint 15 S15.5): recitations count,
  // narration tag line, country / translation chips and the bio, shown under
  // upstream's editorial header (#378). The text is in the qariah namespace.
  // Sprint 47 (Pass C): the catalog names, the country and the bio are in
  // Arabic when the app shows Arabic (i18n/qariahCatalog.ts).
  // Sprint 6 — surface post-filter recitations count + narration tag line.
  // Optional fields, hidden when missing.
  const recitationsCount = reciter.recitationsCount ?? null;
  const narrationLabels = reciter.rewayat
    .filter(r => Boolean(r.name))
    .map(r => getCatalogRewayahLabel(r));
  // Show narration tag line only if there's >1 narration to disambiguate.
  const narrationTagLine =
    narrationLabels.length > 1 ? narrationLabels.join(' · ') : null;

  // Sprint 15 (S15.5) — bio + country + translation surfaces.
  const countryValue = reciter.country?.trim() || null;
  const country = countryValue ? getCountryDisplayName(countryValue) : null;
  const translationValue = reciter.translation?.trim() || null;
  const translation = translationValue
    ? getTranslationLanguageName(translationValue)
    : null;
  const bioRaw = getReciterBio(reciter);

  // Bio expand/collapse toggle. Default collapsed; long bios truncate.
  const [bioExpanded, setBioExpanded] = useState(false);
  const handleToggleBio = useCallback(() => setBioExpanded(v => !v), []);
  const bioNeedsTruncation =
    bioRaw !== null && bioRaw.length > BIO_TRUNCATE_CHARS;
  const bioDisplayed = !bioRaw
    ? null
    : !bioNeedsTruncation || bioExpanded
      ? bioRaw
      : bioRaw.slice(0, BIO_TRUNCATE_CHARS).trimEnd() + '…';
  // @ai-end

  const topPadding = showSearch
    ? moderateScale(15)
    : USE_GLASS
      ? moderateScale(8)
      : insets.top + moderateScale(50);

  const image = (
    <View>
      <ReciterImage
        reciterName={reciter.name}
        imageUrl={reciter.image_url || undefined}
        style={styles.reciterImage}
        profileIconSize={moderateScale(24)}
      />
    </View>
  );

  return (
    <View style={[styles.container, {paddingTop: topPadding}]}>
      <View style={styles.metaRow}>
        {USE_GLASS ? (
          <Link.AppleZoomTarget>{image}</Link.AppleZoomTarget>
        ) : (
          image
        )}
        {metaParts.length > 0 ? (
          <Text style={styles.meta} numberOfLines={1}>
            {metaParts.join(' · ')}
          </Text>
        ) : null}
      </View>
      <Text style={styles.reciterName} numberOfLines={3}>
        {getReciterDisplayName(reciter)}
      </Text>
      {/* @ai-start Qariah (Sprint 6, Sprint 15 S15.5) */}
      {recitationsCount !== null && recitationsCount > 0 ? (
        <Text style={styles.reciterMeta} numberOfLines={1}>
          {t('qariah:reciter.recitations', {count: recitationsCount})}
        </Text>
      ) : null}
      {narrationTagLine ? (
        <Text style={styles.reciterNarrations} numberOfLines={1}>
          {narrationTagLine}
        </Text>
      ) : null}

      {(country || translation) && (
        <View style={styles.chipRow}>
          {country ? (
            <View style={styles.chip}>
              <Text style={styles.chipText} numberOfLines={1}>
                {country}
              </Text>
            </View>
          ) : null}
          {translation ? (
            <View style={styles.chipEmphasis}>
              <Text style={styles.chipEmphasisText} numberOfLines={1}>
                {t('qariah:reciter.translationChip', {language: translation})}
              </Text>
            </View>
          ) : null}
        </View>
      )}

      {/* Bio: collapsed by default; expand on tap when long. */}
      {bioDisplayed ? (
        <Pressable
          onPress={bioNeedsTruncation ? handleToggleBio : undefined}
          style={styles.bioContainer}
          accessibilityRole={bioNeedsTruncation ? 'button' : 'text'}
          accessibilityHint={
            bioNeedsTruncation
              ? bioExpanded
                ? t('qariah:reciter.collapseBio')
                : t('qariah:reciter.expandBio')
              : undefined
          }>
          <Text style={styles.bioText}>
            {bioDisplayed}
            {bioNeedsTruncation ? (
              <Text style={styles.bioToggle}>
                {'  '}
                {bioExpanded
                  ? t('common:actions.showLess')
                  : t('qariah:reciter.readMore')}
              </Text>
            ) : null}
          </Text>
        </Pressable>
      ) : null}
      {/* @ai-end */}
    </View>
  );
};
// @ai-end

const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    container: {
      alignItems: 'flex-start',
      paddingHorizontal: moderateScale(20),
      paddingBottom: moderateScale(4),
      backgroundColor: theme.colors.background,
    },
    metaRow: {
      flexDirection: 'row',
      alignItems: 'center',
      gap: moderateScale(10),
    },
    reciterImage: {
      width: moderateScale(48),
      height: moderateScale(48),
      borderRadius: moderateScale(12),
    },
    meta: {
      flexShrink: 1,
      fontSize: moderateScale(12),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.textSecondary,
    },
    reciterName: {
      fontSize: moderateScale(32),
      fontFamily: 'Manrope-ExtraBold',
      color: theme.colors.text,
      lineHeight: moderateScale(38),
      letterSpacing: -0.5,
      marginTop: moderateScale(14),
    },
    // @ai-start Qariah (Sprint 6, Sprint 15 S15.5). Start-aligned to follow
    // upstream's editorial header (#378); the Qariah rows were centred before.
    reciterMeta: {
      fontSize: moderateScale(13),
      fontFamily: 'Manrope-Medium',
      color: theme.colors.textSecondary ?? theme.colors.text,
      opacity: 0.7,
      marginTop: moderateScale(4),
      lineHeight: moderateScale(18),
    },
    reciterNarrations: {
      fontSize: moderateScale(12),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.textSecondary ?? theme.colors.text,
      opacity: 0.55,
      marginTop: moderateScale(2),
      lineHeight: moderateScale(16),
    },
    chipRow: {
      flexDirection: 'row',
      flexWrap: 'wrap',
      justifyContent: 'flex-start',
      gap: moderateScale(6),
      marginTop: moderateScale(10),
    },
    chip: {
      paddingHorizontal: moderateScale(10),
      paddingVertical: moderateScale(4),
      borderRadius: moderateScale(12),
      backgroundColor: theme.colors.card ?? 'rgba(0,0,0,0.06)',
    },
    chipText: {
      fontSize: moderateScale(11),
      fontFamily: 'Manrope-Medium',
      color: theme.colors.text,
      opacity: 0.75,
    },
    chipEmphasis: {
      paddingHorizontal: moderateScale(10),
      paddingVertical: moderateScale(4),
      borderRadius: moderateScale(12),
      backgroundColor: theme.colors.primary
        ? `${theme.colors.primary}22`
        : 'rgba(0,128,128,0.12)',
      borderWidth: 1,
      borderColor: theme.colors.primary
        ? `${theme.colors.primary}55`
        : 'rgba(0,128,128,0.3)',
    },
    chipEmphasisText: {
      fontSize: moderateScale(11),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.primary ?? theme.colors.text,
    },
    bioContainer: {
      marginTop: moderateScale(12),
    },
    bioText: {
      fontSize: moderateScale(13),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.text,
      opacity: 0.78,
      lineHeight: moderateScale(19),
    },
    bioToggle: {
      fontSize: moderateScale(13),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.primary ?? theme.colors.text,
      opacity: 1,
    },
    // @ai-end
  });
