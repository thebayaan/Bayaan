import React, {useCallback, useEffect, useMemo, useState} from 'react';
import {
  View,
  Text,
  Pressable,
  ActivityIndicator,
  LayoutAnimation,
  type LayoutChangeEvent,
} from 'react-native';
import {ScaledSheet, moderateScale, verticalScale} from '@/utils/scale';
import {useTheme} from '@/hooks/useTheme';
import {Theme} from '@/utils/themeUtils';
import {getAllahNameHighlightColorHex} from '@/constants/mushafAllahHighlight';
import {SheetScrollView} from './sheetGestures';
import {Feather} from '@expo/vector-icons';
import Color from 'color';
import {qulDataService} from '@/services/mushaf/QulDataService';
import {digitalKhattDataService} from '@/services/mushaf/DigitalKhattDataService';
import {getSimilarPhraseText} from '@/components/sheets/similarVersePhrase'; // @ai
import {similarVerseRef} from './verseUnitScreens'; // @ai
import {
  getDkFontFamily, // @ai
  useMushafSettingsStore,
  type RewayahId, // @ai
} from '@/store/mushafSettingsStore';
// @ai-start
import {getRewayahShortLabel} from '@/utils/rewayahLabels';
import {useRewayahVerseTexts} from '@/components/share/useRewayahVerseTexts';
// @ai-end
import {useTajweedStore} from '@/store/tajweedStore';
import {useMushafFontMgr} from '@/hooks/useMushafFontMgr';
import SkiaVerseText from '@/components/player/v2/PlayerContent/QuranView/SkiaVerseText';
import type {SimilarAyah, MutashabihatPhrase} from '@/types/qul';
// @ai-start
import {flipX, isRTL, latinLetterSpacing} from '@/utils/rtl';
import {useTranslation} from 'react-i18next';
import {getSurahDisplayName, localizeDigits} from '@/i18n/format';
// @ai-end
import {useQfContentTime, useSheetFront} from '@/hooks/useQfContentTime'; // @ai

const surahData = require('@/data/surahData.json') as Array<{
  id: number;
  name: string;
  name_arabic: string;
}>;

// @ai-start
function getSurahName(surahNumber: number): string {
  const surah = surahData.find(s => s.id === surahNumber);
  return surah ? getSurahDisplayName(surah) : '';
}
// @ai-end

function parseVerseKey(verseKey: string): {surah: number; ayah: number} {
  const [s, a] = verseKey.split(':');
  return {surah: parseInt(s, 10), ayah: parseInt(a, 10)};
}

function getVersePreview(verseKey: string, rewayah: RewayahId): string {
  return digitalKhattDataService.getVerseText(verseKey, rewayah); // @ai
}

interface SimilarVersesContentProps {
  verseKey: string;
  surahNumber: number;
  ayahNumber: number;
  section: 'similar' | 'phrases';
  // @ai-start
  /** Rewayah the verse actions sheet was opened for (a player track's, or
   *  the mushaf's): every snippet, preview and expanded match shows it. */
  rewayah: RewayahId;
  // @ai-end
  onDone: () => void;
  // @ai-start
  /** The sheet shows another rewayah: results are Hafs verses (QUL data is
   *  per Hafs verse), so their references read "Hafs 2:255". */
  hafsReferences?: boolean;
  /**
   * Opens a tapped result (a Hafs verse on `page`) in the mushaf. The sheet
   * does it: it has to close first, and it knows whether a reader is open.
   */
  onOpenVerse: (verseKey: string, page: number) => void;
  // @ai-end
}

// @ai-start
export const SimilarVersesContent: React.FC<SimilarVersesContentProps> = ({
  verseKey,
  surahNumber,
  ayahNumber,
  section,
  rewayah, // @ai
  onDone,
  hafsReferences = false, // @ai
  onOpenVerse, // @ai
}) => {
  const {theme} = useTheme();
  const styles = useMemo(() => createStyles(theme), [theme]);
  const {t} = useTranslation(['sheets', 'common']);

  const mushafRenderer = useMushafSettingsStore(s => s.mushafRenderer);
  const arabicTextWeight = useMushafSettingsStore(s => s.arabicTextWeight);
  const showAllahNameHighlight = useMushafSettingsStore(
    s => s.showAllahNameHighlight,
  );
  const allahNameHighlightColorSetting = useMushafSettingsStore(
    s => s.allahNameHighlightColor,
  );
  const showTajweed = useMushafSettingsStore(s => s.showTajweed);
  const allahNameHighlightColor = useMemo(
    () =>
      getAllahNameHighlightColorHex(
        allahNameHighlightColorSetting,
        theme.isDarkMode,
      ),
    [allahNameHighlightColorSetting, theme.isDarkMode],
  );
  const indexedTajweedData = useTajweedStore(s => s.indexedTajweedData);
  const fontMgr = useMushafFontMgr();
  // @ai-start
  // Snippets, previews and expanded matches show `rewayah`, read from that
  // rewayah's words (loaded on demand), never the mushaf's text in another
  // rewayah's sheet. QUL similarity data uses Hafs keys and word positions,
  // which every rewayah words DB keeps (Release 1 slot model). Readiness is
  // per rewayah, so the sheet's own verse is enough to track it.
  const fontFamily = getDkFontFamily(mushafRenderer, rewayah);
  const rewayahLabel = getRewayahShortLabel(rewayah);
  const readinessKeys = useMemo(() => [verseKey], [verseKey]);
  const rewayahText = useRewayahVerseTexts(readinessKeys, rewayah);
  const textReady = rewayahText.status === 'ready';
  // @ai-end
  const [contentWidth, setContentWidth] = useState(0);

  const handleContentLayout = useCallback((e: LayoutChangeEvent) => {
    setContentWidth(e.nativeEvent.layout.width);
  }, []);

  const skiaReady = !!fontMgr && contentWidth > 0;

  const [loading, setLoading] = useState(true);
  const [mutashabihat, setMutashabihat] = useState<MutashabihatPhrase[]>([]);
  const [similarAyahs, setSimilarAyahs] = useState<SimilarAyah[]>([]);
  const [expandedVerses, setExpandedVerses] = useState<Set<string>>(new Set());
  const [expandedPhrases, setExpandedPhrases] = useState<Set<number>>(
    new Set(),
  );
  const [showAllSimilar, setShowAllSimilar] = useState(false);

  const toggleVerse = useCallback((vk: string) => {
    LayoutAnimation.configureNext(LayoutAnimation.Presets.easeInEaseOut);
    setExpandedVerses(prev => {
      const next = new Set(prev);
      next.has(vk) ? next.delete(vk) : next.add(vk);
      return next;
    });
  }, []);

  const togglePhraseExpand = useCallback((phraseId: number) => {
    LayoutAnimation.configureNext(LayoutAnimation.Presets.easeInEaseOut);
    setExpandedPhrases(prev => {
      const next = new Set(prev);
      next.has(phraseId) ? next.delete(phraseId) : next.add(phraseId);
      return next;
    });
  }, []);

  const toggleShowAllSimilar = useCallback(() => {
    LayoutAnimation.configureNext(LayoutAnimation.Presets.easeInEaseOut);
    setShowAllSimilar(prev => !prev);
  }, []);

  useEffect(() => {
    if (!verseKey) return;
    let cancelled = false;

    (async () => {
      const [mData, sData] = await Promise.all([
        section !== 'similar'
          ? qulDataService.getMutashabihatForVerse(verseKey)
          : Promise.resolve([]),
        section !== 'phrases'
          ? qulDataService.getSimilarAyahs(verseKey)
          : Promise.resolve([]),
      ]);
      if (cancelled) return;
      setMutashabihat(mData);
      setSimilarAyahs(sData);
      setLoading(false);
    })();

    return () => {
      cancelled = true;
    };
  }, [verseKey, section]);

  // @ai-start
  // Reading time while the list (shared phrases or similar wording) shows.
  const listed =
    section === 'phrases' ? mutashabihat.length : similarAyahs.length;
  useQfContentTime(
    !loading && listed > 0
      ? {
          name: 'similar_verses_reading_time',
          props: {
            ayah_key: verseKey,
            list: section === 'phrases' ? 'shared_phrases' : 'similar_wording',
          },
        }
      : null,
    useSheetFront(),
  );
  // @ai-end

  const handleVersePress = (targetVerseKey: string) => {
    const page = digitalKhattDataService.getPageForVerse(targetVerseKey);
    if (!page) return;
    onOpenVerse(targetVerseKey, page); // @ai
  };

  if (loading) {
    return (
      <ActivityIndicator
        size="small"
        color={theme.colors.textSecondary}
        style={{marginVertical: verticalScale(40)}}
      />
    );
  }

  return (
    <SheetScrollView
      style={styles.scrollContent}
      showsVerticalScrollIndicator={false}
      onLayout={handleContentLayout}>
      {/* @ai-start */}
      {!textReady && (
        <View style={styles.textNotice}>
          {rewayahText.status === 'loading' ? (
            <>
              <ActivityIndicator
                size="small"
                color={theme.colors.textSecondary}
              />
              <Text style={styles.textNoticeText}>
                {t('verseActions.loadingText', {rewayah: rewayahLabel})}
              </Text>
            </>
          ) : (
            <>
              <Text style={styles.textNoticeText}>
                {t('verseActions.loadFailed', {rewayah: rewayahLabel})}
              </Text>
              <Pressable
                onPress={rewayahText.retry}
                accessibilityRole="button"
                hitSlop={8}
                style={({pressed}) => [
                  styles.retryButton,
                  pressed && styles.retryButtonPressed,
                ]}>
                <Text style={styles.retryButtonText}>
                  {t('common:actions.tryAgain')}
                </Text>
              </Pressable>
            </>
          )}
        </View>
      )}
      {/* @ai-end */}
      {mutashabihat.length > 0 && (
        <View style={styles.section}>
          <Text style={styles.sectionLabel}>{t('similar.sharedPhrases')}</Text>

          {mutashabihat.map(phrase => {
            // @ai-start
            const phraseText = textReady
              ? getSimilarPhraseText(
                  phrase.sourceVerse,
                  phrase.sourceWordRange[0],
                  phrase.sourceWordRange[1],
                  rewayah,
                )
              : '';
            // @ai-end
            const otherMatches = phrase.matches.filter(
              m => m.verseKey !== verseKey,
            );
            if (otherMatches.length === 0) return null;
            return (
              <View key={phrase.phraseId} style={styles.phraseCard}>
                {phraseText && skiaReady ? (
                  <View style={styles.skiaArabicWrap}>
                    <SkiaVerseText
                      text={phraseText}
                      fontMgr={fontMgr!}
                      fontFamily={fontFamily}
                      fontSize={moderateScale(18)}
                      textColor={theme.colors.text}
                      showTajweed={false}
                      width={contentWidth - moderateScale(28)}
                      indexedTajweedData={null}
                      arabicTextWeight={arabicTextWeight}
                      showAllahNameHighlight={showAllahNameHighlight}
                      allahNameHighlightColor={allahNameHighlightColor}
                    />
                  </View>
                ) : null}
                <Text style={styles.phraseCount}>
                  {t('similar.foundIn', {count: phrase.totalOccurrences})}
                </Text>
                {(expandedPhrases.has(phrase.phraseId)
                  ? otherMatches
                  : otherMatches.slice(0, 10)
                ).map(match => {
                  const parsed = parseVerseKey(match.verseKey);
                  const matchSurahName = getSurahName(parsed.surah);
                  const isVerseExpanded = expandedVerses.has(match.verseKey);
                  return (
                    <View key={match.verseKey}>
                      <Pressable
                        style={({pressed}) => [
                          styles.matchRow,
                          pressed && styles.matchRowPressed,
                        ]}
                        onPress={() => toggleVerse(match.verseKey)}>
                        <Feather
                          name={isVerseExpanded ? 'chevron-up' : 'chevron-down'}
                          size={moderateScale(14)}
                          color={theme.colors.textSecondary}
                        />
                        <Text style={styles.matchRef}>
                          {localizeDigits(
                            similarVerseRef(match.verseKey, hafsReferences),
                          )}
                        </Text>
                        <Text style={styles.matchSurah}>{matchSurahName}</Text>
                      </Pressable>
                      {isVerseExpanded && (
                        <View style={styles.matchExpanded}>
                          {skiaReady && (
                            <View style={styles.skiaVerseWrap}>
                              <SkiaVerseText
                                verseKey={match.verseKey}
                                rewayah={rewayah} // @ai
                                fontMgr={fontMgr!}
                                fontFamily={fontFamily}
                                fontSize={moderateScale(18)}
                                textColor={theme.colors.text}
                                showTajweed={showTajweed}
                                width={contentWidth - moderateScale(36)}
                                indexedTajweedData={indexedTajweedData}
                                arabicTextWeight={arabicTextWeight}
                                showAllahNameHighlight={showAllahNameHighlight}
                                allahNameHighlightColor={
                                  allahNameHighlightColor
                                }
                              />
                            </View>
                          )}
                          <Pressable
                            style={({pressed}) => [
                              styles.goToVerse,
                              pressed && styles.goToVersePressed,
                            ]}
                            onPress={() => handleVersePress(match.verseKey)}>
                            <Text style={styles.goToVerseText}>
                              {t('similar.goToVerse')}
                            </Text>
                            <Feather
                              name="arrow-right"
                              size={moderateScale(14)}
                              color={theme.colors.text}
                              style={flipX}
                            />
                          </Pressable>
                        </View>
                      )}
                    </View>
                  );
                })}
                {otherMatches.length > 10 && (
                  <Pressable
                    onPress={() => togglePhraseExpand(phrase.phraseId)}>
                    <Text style={styles.moreText}>
                      {expandedPhrases.has(phrase.phraseId)
                        ? t('common:actions.showLess')
                        : t('similar.more', {
                            count: otherMatches.length - 10,
                          })}
                    </Text>
                  </Pressable>
                )}
              </View>
            );
          })}
        </View>
      )}

      {similarAyahs.length > 0 && (
        <View style={styles.section}>
          <Text style={styles.sectionLabel}>{t('similar.similarWording')}</Text>

          {(showAllSimilar ? similarAyahs : similarAyahs.slice(0, 20)).map(
            similar => {
              const parsed = parseVerseKey(similar.matchedVerseKey);
              const matchSurahName = getSurahName(parsed.surah);
              // @ai-start
              const preview = textReady
                ? getVersePreview(similar.matchedVerseKey, rewayah)
                : '';
              // @ai-end
              return (
                <Pressable
                  key={similar.matchedVerseKey}
                  style={({pressed}) => [
                    styles.similarCard,
                    pressed && styles.similarCardPressed,
                  ]}
                  onPress={() => handleVersePress(similar.matchedVerseKey)}>
                  <View style={styles.similarHeader}>
                    <Text style={styles.similarRef}>
                      {/* @ai: Hafs references prefixed in another rewayah */}
                      {`${similarVerseRef(similar.matchedVerseKey, hafsReferences)} · ${matchSurahName}`}
                    </Text>
                  </View>
                  {preview && skiaReady ? (
                    <SkiaVerseText
                      text={preview}
                      fontMgr={fontMgr!}
                      fontFamily={fontFamily}
                      fontSize={moderateScale(16)}
                      textColor={theme.colors.textSecondary}
                      showTajweed={false}
                      width={contentWidth - moderateScale(28)}
                      indexedTajweedData={null}
                      arabicTextWeight={arabicTextWeight}
                      showAllahNameHighlight={showAllahNameHighlight}
                      allahNameHighlightColor={allahNameHighlightColor}
                    />
                  ) : null}
                </Pressable>
              );
            },
          )}
          {similarAyahs.length > 20 && (
            <Pressable onPress={toggleShowAllSimilar}>
              <Text style={styles.moreText}>
                {showAllSimilar
                  ? t('common:actions.showLess')
                  : t('similar.more', {count: similarAyahs.length - 20})}
              </Text>
            </Pressable>
          )}
        </View>
      )}

      {mutashabihat.length === 0 && similarAyahs.length === 0 && (
        <Text style={styles.emptyText}>{t('similar.empty')}</Text>
      )}
    </SheetScrollView>
  );
};
// @ai-end

// @ai-start
const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    scrollContent: {
      flexShrink: 1,
      maxHeight: verticalScale(450),
    },
    section: {
      marginBottom: verticalScale(16),
    },
    // @ai-start
    textNotice: {
      alignItems: 'center',
      gap: moderateScale(8),
      paddingVertical: moderateScale(12),
      marginBottom: verticalScale(12),
      borderRadius: moderateScale(12),
      backgroundColor: Color(theme.colors.text).alpha(0.04).toString(),
    },
    textNoticeText: {
      fontSize: moderateScale(13),
      fontFamily: 'Manrope-Medium',
      color: Color(theme.colors.text).alpha(0.6).toString(),
      textAlign: 'center',
    },
    retryButton: {
      paddingHorizontal: moderateScale(14),
      paddingVertical: verticalScale(6),
      borderRadius: moderateScale(8),
      backgroundColor: Color(theme.colors.text).alpha(0.08).toString(),
    },
    retryButtonPressed: {
      opacity: 0.7,
    },
    retryButtonText: {
      fontSize: moderateScale(13),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
    },
    // @ai-end
    sectionLabel: {
      fontSize: moderateScale(10),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.textTertiary,
      letterSpacing: latinLetterSpacing(1.2),
      marginBottom: moderateScale(6),
      marginLeft: moderateScale(2),
    },
    phraseCard: {
      backgroundColor: Color(theme.colors.text).alpha(0.04).toString(),
      borderRadius: moderateScale(12),
      borderWidth: 1,
      borderColor: Color(theme.colors.text).alpha(0.06).toString(),
      padding: moderateScale(14),
      marginBottom: moderateScale(10),
    },
    skiaArabicWrap: {
      alignItems: isRTL ? 'flex-start' : 'flex-end',
      marginBottom: moderateScale(8),
    },
    phraseCount: {
      fontSize: moderateScale(11),
      fontFamily: 'Manrope-Medium',
      color: theme.colors.textTertiary,
      marginBottom: moderateScale(6),
    },
    matchRow: {
      flexDirection: 'row',
      alignItems: 'center',
      paddingVertical: moderateScale(8),
      paddingHorizontal: moderateScale(4),
      borderRadius: moderateScale(8),
    },
    matchRowPressed: {
      backgroundColor: Color(theme.colors.text).alpha(0.06).toString(),
    },
    matchRef: {
      fontSize: moderateScale(13),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
      marginLeft: moderateScale(6),
      minWidth: moderateScale(50),
    },
    matchSurah: {
      fontSize: moderateScale(12),
      fontFamily: 'Manrope-Regular',
      color: Color(theme.colors.textSecondary).alpha(0.7).toString(),
      marginLeft: moderateScale(8),
    },
    matchExpanded: {
      paddingHorizontal: moderateScale(8),
      paddingBottom: moderateScale(10),
      borderTopWidth: 1,
      borderTopColor: Color(theme.colors.text).alpha(0.05).toString(),
      marginHorizontal: moderateScale(4),
    },
    skiaVerseWrap: {
      marginTop: moderateScale(8),
      marginBottom: moderateScale(8),
    },
    goToVerse: {
      flexDirection: 'row',
      alignItems: 'center',
      alignSelf: 'flex-end',
      gap: moderateScale(4),
      paddingVertical: moderateScale(4),
      paddingHorizontal: moderateScale(8),
      borderRadius: moderateScale(6),
    },
    goToVersePressed: {
      backgroundColor: Color(theme.colors.text).alpha(0.08).toString(),
    },
    goToVerseText: {
      fontSize: moderateScale(12),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
    },
    moreText: {
      fontSize: moderateScale(12),
      fontFamily: 'Manrope-Medium',
      color: theme.colors.textTertiary,
      textAlign: 'center',
      marginTop: moderateScale(4),
    },
    similarCard: {
      backgroundColor: Color(theme.colors.text).alpha(0.04).toString(),
      borderRadius: moderateScale(12),
      borderWidth: 1,
      borderColor: Color(theme.colors.text).alpha(0.06).toString(),
      padding: moderateScale(14),
      marginBottom: moderateScale(8),
    },
    similarCardPressed: {
      backgroundColor: Color(theme.colors.text).alpha(0.08).toString(),
    },
    similarHeader: {
      flexDirection: 'row',
      justifyContent: 'space-between',
      alignItems: 'center',
      marginBottom: moderateScale(6),
    },
    similarRef: {
      fontSize: moderateScale(13),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
      flex: 1,
    },
    similarScore: {
      fontSize: moderateScale(12),
      fontFamily: 'Manrope-Bold',
      color: theme.colors.text,
      marginLeft: moderateScale(8),
    },
    emptyText: {
      fontSize: moderateScale(14),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.textTertiary,
      textAlign: 'center',
      marginTop: verticalScale(30),
    },
  });
// @ai-end
