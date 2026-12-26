import React, {useState, useMemo, useCallback} from 'react';
// @ai-start
import {
  trackShareOutcome,
  trackVerseShareClicked,
} from '@/services/analytics/qf/qfShare';
// @ai-end
import {
  View,
  Text,
  Pressable,
  Share,
  useWindowDimensions,
  ActivityIndicator,
  PixelRatio,
} from 'react-native';
import {NativeSwitch} from '@/components/native/NativeSwitch'; // @ai
import {ScaledSheet, moderateScale, verticalScale} from '@/utils/scale';
import {useTheme} from '@/hooks/useTheme';
import {Theme} from '@/utils/themeUtils';
import {Feather} from '@expo/vector-icons';
import Color from 'color';
import * as Sharing from 'expo-sharing';
import {useCanvasRef} from '@shopify/react-native-skia';
import {mushafPreloadService} from '@/services/mushaf/MushafPreloadService';
import {useMushafFontMgr} from '@/hooks/useMushafFontMgr';
import ShareCardPreview from '@/components/share/ShareCardPreview';
import {captureShareCard} from '@/components/share/captureShareCard';
import {lightHaptics} from '@/utils/haptics';
import {
  getDkFontFamily, // @ai
  useMushafSettingsStore,
} from '@/store/mushafSettingsStore';
import {SheetManager} from 'react-native-actions-sheet';
import {SheetFooter, SheetScrollView} from './sheetGestures';
import {loadPlainTranslations} from '@/services/translation/plainTranslations'; // @ai
import {
  anchorShareUrl, // @ai
  verseShareUrl,
  shareUrl as nativeShareUrl,
} from '@/utils/shareUtils';
import {getRewayahShortLabel} from '@/utils/rewayahLabels';
// @ai-start
import {showToast} from '@/utils/toastUtils';
import {
  formatQuranCitation,
  hasNoOwnText,
  joinVerseTexts,
  noOwnTextMessage,
} from '@/components/share/rewayahVerseText';
import {
  joinTranslationParts,
  resolveSelectionTexts,
  selectionPlaybackKeys, // @ai
  selectionTranslationParts,
  type ReadyVerseSelection,
  type VerseSelectionRequest,
} from '@/components/share/rewayahVerseSelection';
import {
  useRequireSelection,
  useSelectionVerseTexts,
  useVerseSelection,
} from '@/components/share/useVerseSelection';
// @ai-end
import type {RewayahId} from '@/store/mushafSettingsStore';
// @ai-start
import {useTranslation} from 'react-i18next';
import {getSurahDisplayName} from '@/i18n/format';
// @ai-end

// @ai-start
const surahData = require('@/data/surahData.json') as Array<{
  id: number;
  name: string;
  name_arabic: string;
}>;
// @ai-end

const NO_KEYS: readonly string[] = []; // @ai

interface ShareContentProps {
  verseKey: string;
  surahNumber: number;
  ayahNumber: number;
  verseKeys?: string[];
  // @ai-start
  /**
   * The selected verses in `rewayah`'s own numbering (verse-units contract
   * 4.1). verseKey / surahNumber / ayahNumber / verseKeys keep their Hafs
   * meaning; without unitKeys another rewayah shares its verses holding
   * those Hafs verses. Text, card, translation, reference and link all
   * follow these verses (see components/share/rewayahVerseSelection.ts).
   */
  unitKeys?: readonly string[];
  // @ai-end
  rewayah?: RewayahId;
  onDone: () => void;
}

// @ai-start
export const ShareContent: React.FC<ShareContentProps> = ({
  verseKey,
  surahNumber,
  ayahNumber,
  verseKeys: verseKeysProp,
  unitKeys, // @ai
  rewayah: rewayahProp,
  onDone,
}) => {
  const {theme, isDarkMode} = useTheme();
  const styles = useMemo(() => createStyles(theme), [theme]);
  const {t} = useTranslation(['sheets', 'common']); // @ai
  const {width: screenWidth} = useWindowDimensions();
  const captureCanvasRef = useCanvasRef();

  const [showWatermark, setShowWatermark] = useState(true);
  const [showBasmallah, setShowBasmallah] = useState(false);
  const [isCapturing, setIsCapturing] = useState(false);
  // @ai-start
  const [isPreparingText, setIsPreparingText] = useState(false);
  // @ai-end
  const fontMgr = useMushafFontMgr();
  const quranCommonTypeface = mushafPreloadService.quranCommonTypeface;

  const mushafRenderer = useMushafSettingsStore(s => s.mushafRenderer);
  const selectedTranslationId = useMushafSettingsStore(
    s => s.selectedTranslationId,
  );
  const mushafRewayah = useMushafSettingsStore(s => s.rewayah);
  const rewayah: RewayahId = rewayahProp ?? mushafRewayah;
  const rewayahLabel = getRewayahShortLabel(rewayah);
  // @ai-start
  const fontFamily = getDkFontFamily(mushafRenderer, rewayah);

  // The verses to share, in the rewayah's own numbering (decision 3): the
  // unit keys, or the rewayah verses holding the Hafs verses. Hafs: the Hafs
  // keys, exactly as before.
  const selectionRequest = useMemo<VerseSelectionRequest>(
    () => ({
      rewayah,
      verseKey,
      surahNumber,
      ayahNumber,
      verseKeys: verseKeysProp,
      unitKeys,
    }),
    [rewayah, verseKey, surahNumber, ayahNumber, verseKeysProp, unitKeys],
  );
  const selection = useVerseSelection(selectionRequest);
  const requireSelection = useRequireSelection(selection, selectionRequest);
  // The share card groups the selected verses by surah (surah numbers are
  // the same in every numbering).
  const verseKeys = selection.status === 'ready' ? selection.keys : NO_KEYS;

  // The card and the shared text use this rewayah's words only: each
  // selected verse exactly as the mushaf shows it, with its own marker.
  // While they load (a reciter's rewayah that is not the active mushaf one)
  // the preview shows a spinner; if they cannot be loaded the sheet says so
  // instead of substituting Hafs.
  const verseTexts = useSelectionVerseTexts(selection);
  // The card needs words to draw; a selection with no words of its own in
  // this rewayah gets an explanation instead.
  const cardTexts =
    verseTexts.status === 'ready' && !hasNoOwnText(verseTexts.texts)
      ? verseTexts.texts
      : null;
  // @ai-end

  const previewWidth = screenWidth - moderateScale(48);
  const captureLogicalWidth = 1080 / PixelRatio.get();

  // @ai-start
  // Translation and reference of the shared verses. Translations are
  // Hafs-aligned (verse-units contract 4.6): every Hafs verse the selection
  // reads, once, with a note under a Hafs verse the rewayah divides. The
  // reference is in the selection's own numbering ("Al-Fatihah 1:6"). Hafs:
  // the selected verses' translations and Hafs reference, as before. A
  // verse link opens one verse (the URL scheme has no ranges), so the
  // message sent with it cites that verse (linkRefText), not the whole
  // selection.
  const shareRefs = useCallback((ready: ReadyVerseSelection) => {
    const surah = surahData.find(s => s.id === ready.surahNumber);
    const surahName = surah ? getSurahDisplayName(surah) : '';
    return {
      verseRefText: `${surahName} ${ready.label}`,
      linkRefText: `${surahName} ${ready.linkLabel}`,
    };
  }, []);
  // Plain text, without the stored footnote markers. A downloaded
  // translation that is not in memory yet (right after launch) is read from
  // its database instead of being left out of the message.
  const shareTranslation = useCallback(
    async (ready: ReadyVerseSelection) => {
      const parts = selectionTranslationParts(ready);
      return joinTranslationParts(
        parts,
        await loadPlainTranslations(
          parts.map(part => part.hafsKey),
          selectedTranslationId,
        ),
      );
    },
    [selectedTranslationId],
  );
  // @ai-end

  const handleShareAsImage = useCallback(async () => {
    if (isCapturing || !cardTexts) return; // @ai
    setIsCapturing(true);
    lightHaptics();

    try {
      const uri = await captureShareCard(captureCanvasRef);
      trackVerseShareClicked(verseKey, 'image'); // @ai: no outcome reported
      await Sharing.shareAsync(uri, {
        mimeType: 'image/png',
        UTI: 'public.png',
      });
    } catch (error) {
      console.warn('[ShareContent] Image capture failed:', error);
    } finally {
      setIsCapturing(false);
    }
  }, [isCapturing, captureCanvasRef, cardTexts, verseKey]); // @ai

  // @ai-start
  const handleShareAsText = useCallback(async () => {
    if (isPreparingText) return;
    lightHaptics();
    setIsPreparingText(true);
    try {
      // @ai-start
      // Waits (bounded) for another rewayah's verse units and words while
      // they load; says why when they cannot be named.
      const ready = await requireSelection('shared');
      if (!ready) return;
      const result =
        ready === selection && verseTexts.status === 'ready'
          ? verseTexts
          : await resolveSelectionTexts(ready);
      const {verseRefText} = shareRefs(ready);
      const translation = await shareTranslation(ready);
      // @ai-end
      if (result.status !== 'ready') {
        showToast(
          t('selectionFailure.loadFailed', {rewayah: rewayahLabel}), // @ai
          t('selectionFailure.nothingDoneRetry.shared'), // @ai
          'error',
        );
        return;
      }
      if (hasNoOwnText(result.texts)) {
        showToast(
          t('selectionFailure.nothingToShare'), // @ai
          noOwnTextMessage(result.rewayah),
          'error',
        );
        return;
      }
      // The layout shared before Release 1, so Hafs text is shared byte for
      // byte as before: the translation paragraph stays (empty) when there
      // is no translation.
      const message = [
        joinVerseTexts(result.texts),
        translation,
        `-- ${formatQuranCitation(verseRefText, result.rewayah)}`,
      ].join('\n\n');
      // @ai-start
      const qfShare = trackVerseShareClicked(
        selectionPlaybackKeys(ready).firstHafsKey,
        'text',
      );
      trackShareOutcome(qfShare, await Share.share({message}));
      // @ai-end
      SheetManager.hideAll();
    } finally {
      setIsPreparingText(false);
    }
  }, [
    isPreparingText,
    requireSelection, // @ai
    selection, // @ai
    verseTexts,
    shareRefs, // @ai
    shareTranslation, // @ai
    rewayahLabel,
  ]);

  const handleShareLink = useCallback(async () => {
    lightHaptics();
    // @ai-start
    const ready = await requireSelection('shared');
    if (!ready) return;
    // The link carries the rewayah and the page renders its own text, so no
    // local text is needed here. The web reader behind verseShareUrl
    // resolves Hafs verses only (it checks the ayah against the Hafs verse
    // count and ignores the rewayah's numbering), so the link names the Hafs
    // verse holding the first selected verse's first word (Hafs: the
    // payload's verse, as before), plus word=W when the verse starts inside
    // it (anchorShareUrl: the exact rewayah verse); the message cites the
    // verse in its own numbering.
    const theme = isDarkMode ? 'dark' : 'light';
    const url =
      anchorShareUrl(ready.anchors[0]?.key ?? '', theme, rewayah) ??
      verseShareUrl(
        ready.linkVerse.surah,
        ready.linkVerse.ayah,
        theme,
        rewayah,
      );
    await nativeShareUrl(
      url,
      formatQuranCitation(shareRefs(ready).linkRefText, rewayah),
    );
    // @ai-end
    SheetManager.hideAll();
  }, [requireSelection, shareRefs, isDarkMode, rewayah]); // @ai
  // @ai-end

  if (!fontMgr) return null;

  return (
    <SheetScrollView showsVerticalScrollIndicator={false}>
      {/* Visible preview */}
      <View style={styles.previewContent}>
        {/* @ai-start */}
        {cardTexts ? (
          <ShareCardPreview
            verseKeys={verseKeys}
            verseTexts={cardTexts}
            isDarkMode={isDarkMode}
            showWatermark={showWatermark}
            showBasmallah={showBasmallah}
            fontMgr={fontMgr}
            quranCommonTypeface={quranCommonTypeface}
            fontFamily={fontFamily}
            width={previewWidth}
            rewayah={verseTexts.rewayah}
          />
        ) : (
          <View style={[styles.previewPlaceholder, {width: previewWidth}]}>
            {verseTexts.status === 'loading' ? (
              <>
                <ActivityIndicator
                  size="small"
                  color={theme.colors.textSecondary}
                />
                <Text style={styles.previewPlaceholderText}>
                  {t('verseActions.loadingText', {rewayah: rewayahLabel})}
                </Text>
              </>
            ) : verseTexts.status === 'ready' ? (
              <Text style={styles.previewPlaceholderText}>
                {noOwnTextMessage(verseTexts.rewayah)}
              </Text>
            ) : (
              <>
                <Text style={styles.previewPlaceholderText}>
                  {t('verseActions.loadFailed', {rewayah: rewayahLabel})}
                </Text>
                <Pressable
                  onPress={verseTexts.retry}
                  accessibilityRole="button"
                  hitSlop={8}
                  style={({pressed}) => [
                    styles.retryButton,
                    pressed && {opacity: 0.7},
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
      </View>

      {/* Hidden capture canvas */}
      {/* @ai-start */}
      {cardTexts && (
        <View style={styles.hiddenCanvas} pointerEvents="none">
          <ShareCardPreview
            canvasRef={captureCanvasRef}
            verseKeys={verseKeys}
            verseTexts={cardTexts}
            isDarkMode={isDarkMode}
            showWatermark={showWatermark}
            showBasmallah={showBasmallah}
            fontMgr={fontMgr}
            quranCommonTypeface={quranCommonTypeface}
            fontFamily={fontFamily}
            width={captureLogicalWidth}
            rewayah={verseTexts.rewayah}
          />
        </View>
      )}
      {/* @ai-end */}

      <View style={styles.toggleRow}>
        <Text style={styles.toggleLabel}>{t('share.showBasmallah')}</Text>
        <NativeSwitch
          onValueChange={() => setShowBasmallah(!showBasmallah)}
          value={showBasmallah}
          style={{transform: [{scaleX: 0.8}, {scaleY: 0.8}]}}
        />
      </View>

      <View style={styles.toggleRow}>
        <Text style={styles.toggleLabel}>{t('share.showWatermark')}</Text>
        <NativeSwitch
          onValueChange={() => setShowWatermark(!showWatermark)}
          value={showWatermark}
          style={{transform: [{scaleX: 0.8}, {scaleY: 0.8}]}}
        />
      </View>

      {/* The sheet never drags from the share buttons, so a tap on one is
          always a tap. */}
      <SheetFooter style={styles.buttonsContainer}>
        <Pressable
          style={({pressed}) => [
            styles.primaryButton,
            (isCapturing || !cardTexts) && {opacity: 0.6}, // @ai
            pressed && !isCapturing && {opacity: 0.85},
          ]}
          onPress={handleShareAsImage}
          disabled={isCapturing || !cardTexts}>
          {isCapturing ? (
            <ActivityIndicator size="small" color={theme.colors.text} />
          ) : (
            <Feather
              name="image"
              size={moderateScale(16)}
              color={theme.colors.text}
            />
          )}
          <Text style={styles.primaryButtonText}>{t('share.asImage')}</Text>
        </Pressable>

        <Pressable
          style={({pressed}) => [
            styles.secondaryButton,
            isPreparingText && {opacity: 0.6}, // @ai
            pressed && {opacity: 0.85},
          ]}
          onPress={handleShareAsText}
          // @ai-start
          disabled={isPreparingText}>
          {isPreparingText ? (
            <ActivityIndicator size="small" color={theme.colors.text} />
          ) : (
            <Feather
              name="type"
              size={moderateScale(16)}
              color={theme.colors.text}
            />
          )}
          {/* @ai-end */}
          <Text style={styles.secondaryButtonText}>{t('share.asText')}</Text>
        </Pressable>

        <Pressable
          style={({pressed}) => [
            styles.secondaryButton,
            pressed && {opacity: 0.85},
          ]}
          onPress={handleShareLink}>
          <Feather
            name="link"
            size={moderateScale(16)}
            color={theme.colors.text}
          />
          <Text style={styles.secondaryButtonText}>{t('share.link')}</Text>
        </Pressable>
      </SheetFooter>
    </SheetScrollView>
  );
};
// @ai-end

const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    previewContent: {
      alignItems: 'center',
      marginBottom: moderateScale(4),
    },
    // @ai-start
    previewPlaceholder: {
      minHeight: verticalScale(140),
      alignItems: 'center',
      justifyContent: 'center',
      gap: moderateScale(10),
      borderRadius: moderateScale(12),
      backgroundColor: Color(theme.colors.text).alpha(0.04).toString(),
      paddingHorizontal: moderateScale(16),
    },
    previewPlaceholderText: {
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
    retryButtonText: {
      fontSize: moderateScale(13),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
    },
    // @ai-end
    hiddenCanvas: {
      position: 'absolute',
      left: -99999,
      top: 0,
    },
    toggleRow: {
      flexDirection: 'row',
      alignItems: 'center',
      justifyContent: 'space-between',
      paddingVertical: verticalScale(10),
      paddingHorizontal: moderateScale(2),
      marginBottom: moderateScale(4),
    },
    toggleLabel: {
      fontSize: moderateScale(14),
      fontFamily: 'Manrope-Medium',
      color: theme.colors.text,
    },
    buttonsContainer: {
      gap: moderateScale(10),
    },
    primaryButton: {
      flexDirection: 'row',
      alignItems: 'center',
      justifyContent: 'center',
      backgroundColor: Color(theme.colors.text).alpha(0.08).toString(),
      borderRadius: moderateScale(12),
      borderWidth: 1,
      borderColor: Color(theme.colors.text).alpha(0.1).toString(),
      paddingVertical: verticalScale(13),
      gap: moderateScale(8),
    },
    primaryButtonText: {
      fontSize: moderateScale(15),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
    },
    secondaryButton: {
      flexDirection: 'row',
      alignItems: 'center',
      justifyContent: 'center',
      backgroundColor: Color(theme.colors.text).alpha(0.04).toString(),
      borderRadius: moderateScale(12),
      borderWidth: 1,
      borderColor: Color(theme.colors.text).alpha(0.06).toString(),
      paddingVertical: verticalScale(13),
      gap: moderateScale(8),
    },
    secondaryButtonText: {
      fontSize: moderateScale(15),
      fontFamily: 'Manrope-SemiBold',
      color: Color(theme.colors.text).alpha(0.7).toString(),
    },
  });
