import React, {useState, useMemo, useCallback, useEffect} from 'react';
import {qfTafsirAction} from '@/services/analytics/qf/qfAction'; // @ai
import {View, Text, Pressable, ActivityIndicator} from 'react-native';
import {ScaledSheet, moderateScale, verticalScale} from '@/utils/scale';
import {useTheme} from '@/hooks/useTheme';
import {Theme} from '@/utils/themeUtils';
import Color from 'color';
import {Feather} from '@expo/vector-icons';
import {router} from 'expo-router';
import {SheetManager} from 'react-native-actions-sheet';
import {lightHaptics} from '@/utils/haptics';
import {usePlayerStore} from '@/services/player/store/playerStore';
import {StackedVolumesIcon} from '@/components/Icons';
import {quranData} from '@/services/quran/quranText'; // @ai
import {useTafseerStore} from '@/store/tafseerStore';
import SkiaVersePreview from '@/components/share/SkiaVersePreview';
import {
  tafseerDbService,
  type TafseerResult,
} from '@/services/tafseer/TafseerDbService';
import {TafseerHtmlRenderer} from './TafseerHtmlRenderer';
// @ai-start
import {flipX, latinLetterSpacing} from '@/utils/rtl';
import {useTranslation} from 'react-i18next';
import {localizeDigits} from '@/i18n/format';
import {compareTafaseer, getTafseerDisplayName} from '@/i18n/tafseer';
import {getEnglishLanguageDisplayName} from '@/i18n/languageNames';
import {
  distinctTafseerResults,
  hafsPagerPage,
  tafseerBadge,
  unitPagerPage,
  type UnitStart,
} from './verseUnitScreens';
// @ai-end
import {SheetFooter, SheetScrollView} from './sheetGestures';
import {useQfContentTime, useSheetFront} from '@/hooks/useQfContentTime'; // @ai

// ─── Build global verse array sorted by id (1–6236) ──────────────────────
interface GlobalVerse {
  id: number;
  surahNumber: number;
  ayahNumber: number;
  verseKey: string;
  arabicText: string;
}

const allVerses: GlobalVerse[] = Object.values(quranData())
  .map(v => ({
    id: v.id,
    surahNumber: v.surah_number,
    ayahNumber: v.ayah_number,
    verseKey: v.verse_key,
    arabicText: v.text,
  }))
  .sort((a, b) => a.id - b.id);

const TOTAL_VERSES = allVerses.length; // 6236

// Lookup: verse_key → global index
const verseKeyToIndex: Record<string, number> = {};
for (let i = 0; i < allVerses.length; i++) {
  verseKeyToIndex[allVerses[i].verseKey] = i;
}

/** The footer buttons' minimum height: the 44pt tap target. */
const NAV_BUTTON_MIN_HEIGHT = 44;

// ─── Component ────────────────────────────────────────────────────────────

interface TafseerContentProps {
  surahNumber: number;
  ayahNumber: number;
  rewayah?: import('@/store/mushafSettingsStore').RewayahId;
  // @ai-start
  /** Another rewayah: page through ITS verses (its numbering), starting at
   *  `unit`. Absent for Hafs, which pages the Hafs verses as before. */
  unitStart?: UnitStart;
  // @ai-end
  onBack: () => void;
}

// @ai-start
export const TafseerContent: React.FC<TafseerContentProps> = ({
  surahNumber,
  ayahNumber,
  rewayah,
  unitStart, // @ai
  onBack,
}) => {
  const {theme} = useTheme();
  const styles = useMemo(() => createStyles(theme), [theme]);
  const {t} = useTranslation(['sheets', 'common']);
  const downloadedMeta = useTafseerStore(s => s.downloadedMeta);
  const sortedTafaseer = useMemo(
    () => [...downloadedMeta].sort(compareTafaseer),
    [downloadedMeta],
  );
  const selectedTafseerId = useTafseerStore(s => s.selectedTafseerId);
  const setSelectedTafseerId = useTafseerStore(s => s.setSelectedTafseerId);

  const initialVerseKey = `${surahNumber}:${ayahNumber}`;
  // @ai-start
  const unitModel = unitStart?.model ?? null;
  const initialIndex = unitStart
    ? unitStart.unit.index
    : (verseKeyToIndex[initialVerseKey] ?? 0);
  const total = unitModel ? unitModel.units.length : TOTAL_VERSES;
  // @ai-end
  const [currentIndex, setCurrentIndex] = useState(initialIndex);
  // @ai-start
  // One passage per distinct tafsir entry of the page's Hafs verses (a Hafs
  // page has at most one, as before).
  const [tafseerResults, setTafseerResults] = useState<TafseerResult[]>([]);
  // @ai-end
  const [loading, setLoading] = useState(true);
  const [showSelector, setShowSelector] = useState(false);

  // @ai-start
  const page = useMemo(
    () =>
      unitModel
        ? unitPagerPage(
            unitModel,
            unitModel.units[Math.min(currentIndex, total - 1)],
            'tafsir',
          )
        : hafsPagerPage(allVerses[currentIndex].verseKey),
    [unitModel, currentIndex, total],
  );
  // @ai-end

  const activeTafseer = useMemo(
    () =>
      downloadedMeta.find(m => m.identifier === selectedTafseerId) ??
      downloadedMeta[0],
    [downloadedMeta, selectedTafseerId],
  );

  // Load tafseer text when verse or tafseer changes
  useEffect(() => {
    if (!activeTafseer) {
      setTafseerResults([]);
      setLoading(false);
      return;
    }

    let cancelled = false;
    setLoading(true);

    // @ai-start
    Promise.all(
      page.hafsKeys.map(hafsKey =>
        tafseerDbService.getTafseerForVerse(hafsKey, activeTafseer.identifier),
      ),
    )
      .then(results => {
        if (!cancelled) {
          setTafseerResults(distinctTafseerResults(results));
          setLoading(false);
        }
      })
      .catch(() => {
        if (!cancelled) {
          setTafseerResults([]);
          setLoading(false);
        }
      });
    // @ai-end

    return () => {
      cancelled = true;
    };
    // page.key changes exactly when page.hafsKeys can. @ai
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [page.key, activeTafseer]);

  // @ai-start
  // Reading time while a tafsir text is on screen (not while it loads).
  const tafsirId = activeTafseer ? Number(activeTafseer.identifier) : NaN;
  useQfContentTime(
    !loading && tafseerResults.length > 0 && Number.isInteger(tafsirId)
      ? {
          name: 'tafsir_reading_time',
          props: {
            ayah_key: page.hafsKeys[0],
            tafsir_resource_id: tafsirId,
            tafsir_language: activeTafseer?.language.trim().toLowerCase() ?? '',
          },
        }
      : null,
    useSheetFront(),
  );
  // @ai-end

  const isFirst = currentIndex === 0;
  const isLast = currentIndex === total - 1; // @ai

  const goToPrevious = useCallback(() => {
    setCurrentIndex(i => Math.max(0, i - 1));
  }, []);

  const goToNext = useCallback(() => {
    setCurrentIndex(i => Math.min(total - 1, i + 1)); // @ai
  }, [total]);

  const handleSelectTafseer = useCallback(
    (id: string) => {
      setSelectedTafseerId(id);
      setShowSelector(false);
      qfTafsirAction('tafsir_selected', id); // @ai
    },
    [setSelectedTafseerId],
  );

  const hasNoTafaseer = downloadedMeta.length === 0;

  return (
    <View style={styles.container}>
      {/* Scrollable verse content */}
      <SheetScrollView
        key={`${page.key}-${selectedTafseerId}`} // @ai
        style={styles.scrollContent}
        contentContainerStyle={styles.scrollInner}
        showsVerticalScrollIndicator={false}>
        {/* Verse badge */}
        <View style={styles.verseBadge}>
          <Text style={styles.verseBadgeText}>
            {localizeDigits(page.label)}
          </Text>
        </View>

        {/* Arabic text */}
        {/* @ai-start */}
        <SkiaVersePreview
          verseKey={page.previewVerseKey}
          text={page.previewText}
          rewayah={rewayah}
        />
        {/* @ai-end */}

        {/* Divider */}
        <View style={styles.divider} />

        {hasNoTafaseer ? (
          <Pressable
            style={styles.emptyState}
            onPress={() => {
              lightHaptics();
              SheetManager.hideAll();
              usePlayerStore.getState().setSheetMode('hidden');
              setTimeout(() => {
                router.push('/translations'); // @ai
              }, 300);
            }}>
            <StackedVolumesIcon
              size={moderateScale(32)}
              color={Color(theme.colors.text).alpha(0.2).toString()}
            />
            <Text style={styles.emptyStateTitle}>
              {t('tafseerContent.emptyTitle')}
            </Text>
            <Text style={styles.emptyStateText}>
              {t('tafseerContent.emptyMessage')}
            </Text>
          </Pressable>
        ) : (
          <>
            {/* Tafseer selector */}
            {downloadedMeta.length > 1 && (
              <Pressable
                style={styles.selectorButton}
                onPress={() => setShowSelector(!showSelector)}>
                <Text style={styles.selectorButtonText} numberOfLines={1}>
                  {activeTafseer
                    ? getTafseerDisplayName(activeTafseer)
                    : t('tafseerContent.select')}
                </Text>
                <Feather
                  name={showSelector ? 'chevron-up' : 'chevron-down'}
                  size={moderateScale(14)}
                  color={Color(theme.colors.text).alpha(0.5).toString()}
                />
              </Pressable>
            )}

            {/* Selector dropdown */}
            {showSelector && (
              <View style={styles.selectorDropdown}>
                {sortedTafaseer.map(meta => {
                  const isActive = meta.identifier === selectedTafseerId;
                  return (
                    <Pressable
                      key={meta.identifier}
                      style={({pressed}) => [
                        styles.selectorOption,
                        pressed && styles.selectorOptionPressed,
                      ]}
                      onPress={() => handleSelectTafseer(meta.identifier)}>
                      <View style={styles.selectorOptionContent}>
                        <Text
                          style={[
                            styles.selectorOptionName,
                            isActive && styles.selectorOptionNameActive,
                          ]}
                          numberOfLines={1}>
                          {getTafseerDisplayName(meta)}
                        </Text>
                        <Text
                          style={styles.selectorOptionNative}
                          numberOfLines={1}>
                          {getEnglishLanguageDisplayName(meta.language)}
                        </Text>
                      </View>
                      {isActive && (
                        <Feather
                          name="check"
                          size={moderateScale(14)}
                          color={theme.colors.text}
                        />
                      )}
                    </Pressable>
                  );
                })}
              </View>
            )}

            {/* Tafseer label */}
            {activeTafseer && downloadedMeta.length === 1 && (
              <Text style={styles.tafseerLabel}>
                {getTafseerDisplayName(activeTafseer).toUpperCase()}
              </Text>
            )}

            {/* Tafseer text */}
            {loading ? (
              <View style={styles.loadingContainer}>
                <ActivityIndicator size="small" color={theme.colors.text} />
              </View>
            ) : tafseerResults.length > 0 ? (
              // @ai-start
              <>
                {tafseerResults.map(result => {
                  const badge = tafseerBadge(
                    result,
                    page,
                    tafseerResults.length,
                  );
                  return (
                    <React.Fragment
                      key={`${result.surahNumber}:${result.fromAyah}-${result.toAyah}`}>
                      {badge !== null && (
                        <Text style={styles.rangeBadge}>{badge}</Text>
                      )}
                      <TafseerHtmlRenderer
                        html={result.text}
                        isRtl={activeTafseer?.direction === 'rtl'}
                        theme={theme}
                      />
                    </React.Fragment>
                  );
                })}
                {/* A Hafs verse the rewayah divides: its whole tafsir, noted. */}
                {page.notes.map(note => (
                  <Text key={note} style={styles.sharedNote}>
                    {note}
                  </Text>
                ))}
              </>
            ) : (
              // @ai-end
              <Text style={styles.noTafseer}>
                {t('tafseerContent.notAvailable')}
              </Text>
            )}
          </>
        )}
      </SheetScrollView>

      {/* Footer — Prev / Next; the sheet never drags from it */}
      <SheetFooter style={styles.footer}>
        <Pressable
          onPress={goToPrevious}
          disabled={isFirst}
          style={({pressed}) => [
            styles.navButton,
            isFirst && styles.navButtonDisabled,
            pressed && !isFirst && {opacity: 0.6},
          ]}>
          <Feather
            name="chevron-left"
            size={moderateScale(18)}
            color={
              isFirst
                ? Color(theme.colors.text).alpha(0.2).toString()
                : theme.colors.text
            }
            style={flipX}
          />
          <Text
            style={[
              styles.navButtonText,
              isFirst && styles.navButtonTextDisabled,
            ]}>
            {t('translationContent.prev')}
          </Text>
        </Pressable>

        <Text style={styles.footerCounter}>{localizeDigits(page.label)}</Text>

        <Pressable
          onPress={goToNext}
          disabled={isLast}
          style={({pressed}) => [
            styles.navButton,
            isLast && styles.navButtonDisabled,
            pressed && !isLast && {opacity: 0.6},
          ]}>
          <Text
            style={[
              styles.navButtonText,
              isLast && styles.navButtonTextDisabled,
            ]}>
            {t('common:actions.next')}
          </Text>
          <Feather
            name="chevron-right"
            size={moderateScale(18)}
            color={
              isLast
                ? Color(theme.colors.text).alpha(0.2).toString()
                : theme.colors.text
            }
            style={flipX}
          />
        </Pressable>
      </SheetFooter>
    </View>
  );
};
// @ai-end

// ─── Styles ───────────────────────────────────────────────────────────────

// @ai-start
const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    container: {
      flex: 1,
    },
    // Scroll content
    scrollContent: {
      flex: 1,
    },
    scrollInner: {
      paddingTop: verticalScale(16),
      paddingBottom: verticalScale(24),
    },
    verseBadge: {
      alignSelf: 'center',
      backgroundColor: Color(theme.colors.text).alpha(0.05).toString(),
      borderRadius: moderateScale(8),
      paddingHorizontal: moderateScale(12),
      paddingVertical: moderateScale(4),
      marginBottom: verticalScale(14),
    },
    verseBadgeText: {
      fontSize: moderateScale(11.5),
      fontFamily: 'Manrope-SemiBold',
      color: Color(theme.colors.textSecondary).alpha(0.7).toString(),
      letterSpacing: latinLetterSpacing(0.3),
    },
    divider: {
      height: 1,
      backgroundColor: Color(theme.colors.text).alpha(0.06).toString(),
      marginVertical: verticalScale(12),
    },
    // Empty state
    emptyState: {
      alignItems: 'center',
      paddingVertical: verticalScale(24),
      gap: moderateScale(8),
    },
    emptyStateTitle: {
      fontSize: moderateScale(15),
      fontFamily: 'Manrope-SemiBold',
      color: Color(theme.colors.text).alpha(0.7).toString(),
      marginTop: verticalScale(4),
    },
    emptyStateText: {
      fontSize: moderateScale(12.5),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.textTertiary,
      textAlign: 'center',
      lineHeight: moderateScale(18),
      paddingHorizontal: moderateScale(16),
    },
    // Tafseer selector
    selectorButton: {
      flexDirection: 'row',
      alignItems: 'center',
      justifyContent: 'space-between',
      backgroundColor: Color(theme.colors.text).alpha(0.04).toString(),
      borderRadius: moderateScale(10),
      borderWidth: 1,
      borderColor: Color(theme.colors.text).alpha(0.06).toString(),
      paddingHorizontal: moderateScale(14),
      paddingVertical: moderateScale(10),
      marginBottom: verticalScale(12),
    },
    selectorButtonText: {
      flex: 1,
      fontSize: moderateScale(13),
      fontFamily: 'Manrope-SemiBold',
      color: Color(theme.colors.text).alpha(0.85).toString(),
      marginRight: moderateScale(8),
    },
    selectorDropdown: {
      backgroundColor: Color(theme.colors.text).alpha(0.04).toString(),
      borderRadius: moderateScale(12),
      borderWidth: 1,
      borderColor: Color(theme.colors.text).alpha(0.06).toString(),
      marginBottom: verticalScale(12),
      overflow: 'hidden',
    },
    selectorOption: {
      flexDirection: 'row',
      alignItems: 'center',
      paddingVertical: moderateScale(10),
      paddingHorizontal: moderateScale(14),
    },
    selectorOptionPressed: {
      backgroundColor: Color(theme.colors.text).alpha(0.06).toString(),
    },
    selectorOptionContent: {
      flex: 1,
      marginRight: moderateScale(8),
    },
    selectorOptionName: {
      fontSize: moderateScale(13),
      fontFamily: 'Manrope-Medium',
      color: Color(theme.colors.text).alpha(0.85).toString(),
    },
    selectorOptionNameActive: {
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
    },
    selectorOptionNative: {
      fontSize: moderateScale(11),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.textTertiary,
      marginTop: verticalScale(1),
    },
    // Tafseer label
    tafseerLabel: {
      fontSize: moderateScale(10.5),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.textTertiary,
      letterSpacing: latinLetterSpacing(1.2),
      textTransform: 'uppercase',
      marginBottom: verticalScale(6),
    },
    rangeBadge: {
      fontSize: moderateScale(10.5),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.textTertiary,
      letterSpacing: latinLetterSpacing(1.2),
      marginBottom: verticalScale(8),
    },
    noTafseer: {
      fontSize: moderateScale(14),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.textTertiary,
    },
    // @ai-start
    sharedNote: {
      fontSize: moderateScale(12),
      fontFamily: 'Manrope-Medium',
      color: theme.colors.textTertiary,
      lineHeight: moderateScale(18),
      marginTop: verticalScale(8),
    },
    // @ai-end
    loadingContainer: {
      paddingVertical: verticalScale(20),
      alignItems: 'center',
    },
    // Footer: 44pt buttons with room above and below, inside the sheet's own
    // bottom padding (and the safe-area inset the sheet adds under it).
    footer: {
      flexDirection: 'row',
      alignItems: 'center',
      justifyContent: 'space-between',
      gap: moderateScale(8),
      paddingHorizontal: moderateScale(16),
      paddingTop: verticalScale(12),
      paddingBottom: verticalScale(18),
      borderTopWidth: 1,
      borderTopColor: Color(theme.colors.text).alpha(0.06).toString(),
    },
    navButton: {
      flexDirection: 'row',
      alignItems: 'center',
      justifyContent: 'center',
      minHeight: NAV_BUTTON_MIN_HEIGHT,
      minWidth: NAV_BUTTON_MIN_HEIGHT,
      paddingHorizontal: moderateScale(14),
      borderRadius: moderateScale(12),
      backgroundColor: Color(theme.colors.text).alpha(0.04).toString(),
      borderWidth: 1,
      borderColor: Color(theme.colors.text).alpha(0.06).toString(),
      gap: moderateScale(4),
    },
    navButtonDisabled: {
      opacity: 0.4,
    },
    navButtonText: {
      fontSize: moderateScale(14),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
    },
    navButtonTextDisabled: {
      color: Color(theme.colors.text).alpha(0.3).toString(),
    },
    footerCounter: {
      fontSize: moderateScale(12.5),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.textTertiary,
      letterSpacing: latinLetterSpacing(0.3),
    },
  });
// @ai-end
