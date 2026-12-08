import React, {
  forwardRef,
  useCallback,
  useEffect,
  useImperativeHandle,
  useRef,
  useState,
} from 'react';
import {View} from 'react-native';
import {useSafeAreaInsets} from 'react-native-safe-area-context';
import {
  BayaanReadingListView,
  resolveRustMushafScript,
} from '@/modules/bayaan-core';
import {useTheme} from '@/hooks/useTheme';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {useMushafPlayerStore} from '@/store/mushafPlayerStore';
import {digitalKhattDataService} from '@/services/mushaf/DigitalKhattDataService';
import {showVerseActions} from '@/components/sheets/showVerseActions';
import {verticalScale} from '@/utils/scale';

export interface NativeReadingListHandle {
  scrollToPage: (page: number, animated?: boolean) => void;
  scrollToSurah: (surahId: number, animated?: boolean) => void;
  scrollToVerse: (verseKey: string, animated?: boolean) => void;
}

export interface NativeReadingListProps {
  initialPage: number;
  scrollDirection: 'horizontal' | 'vertical';
  isBookLayout: boolean;
  textColor: string;
  labelColor: string;
  borderColor: string;
  cardColor: string;
  bgColor: string;
  onCurrentPageChange?: (page: number) => void;
  onTap?: () => void;
  onFirstContent?: () => void;
}

const NativeReadingList = forwardRef<
  NativeReadingListHandle,
  NativeReadingListProps
>(
  (
    {
      initialPage,
      scrollDirection,
      isBookLayout,
      textColor,
      labelColor,
      borderColor,
      cardColor,
      bgColor,
      onCurrentPageChange,
      onTap,
      onFirstContent,
    },
    ref,
  ) => {
    const insets = useSafeAreaInsets();
    const {theme} = useTheme();
    const isDarkMode = theme.isDarkMode;

    const rewayah = useMushafSettingsStore(s => s.rewayah);
    const mushafRenderer = useMushafSettingsStore(s => s.mushafRenderer);
    const uthmaniFont = useMushafSettingsStore(s => s.uthmaniFont);
    const selectedTranslationId = useMushafSettingsStore(
      s => s.selectedTranslationId,
    );
    const showTranslation = useMushafSettingsStore(s => s.showTranslation);
    const showTransliteration = useMushafSettingsStore(
      s => s.showTransliteration,
    );
    const showWBW = useMushafSettingsStore(s => s.showWBW);
    const wbwShowTranslation = useMushafSettingsStore(
      s => s.wbwShowTranslation,
    );
    const wbwShowTransliteration = useMushafSettingsStore(
      s => s.wbwShowTransliteration,
    );
    const arabicFontSize = useMushafSettingsStore(s => s.arabicFontSize);
    const translationFontSize = useMushafSettingsStore(
      s => s.translationFontSize,
    );
    const transliterationFontSize = useMushafSettingsStore(
      s => s.transliterationFontSize,
    );
    const activePlayingVerseKey = useMushafPlayerStore(s => s.currentVerseKey);

    const script = resolveRustMushafScript(mushafRenderer, uthmaniFont);

    const [scrollCmd, setScrollCmd] = useState({
      page: initialPage,
      nonce: 0,
    });

    const firstFiredRef = useRef(false);
    useEffect(() => {
      if (!firstFiredRef.current) {
        firstFiredRef.current = true;
        onFirstContent?.();
      }
    }, [onFirstContent]);

    useImperativeHandle(ref, () => ({
      scrollToPage: (page: number) => {
        setScrollCmd(prev => ({page, nonce: prev.nonce + 1}));
      },
      scrollToSurah: (surahId: number) => {
        const startPages = digitalKhattDataService.initialized
          ? digitalKhattDataService.getSurahStartPages()
          : {};
        const page = startPages[surahId] || 1;
        setScrollCmd(prev => ({page, nonce: prev.nonce + 1}));
      },
      scrollToVerse: (verseKey: string) => {
        const page = digitalKhattDataService.initialized
          ? digitalKhattDataService.getPageForVerse(verseKey) || 1
          : 1;
        setScrollCmd(prev => ({page, nonce: prev.nonce + 1}));
      },
    }));

    const handlePageChanged = useCallback(
      (event: {
        nativeEvent: {
          page: number;
          surah: number;
          ayah?: number;
          verseKey?: string;
        };
      }) => {
        const p = event?.nativeEvent?.page;
        if (typeof p === 'number' && p >= 1 && p <= 604) {
          onCurrentPageChange?.(p);
        }
      },
      [onCurrentPageChange],
    );

    const handleOpenVerseActions = useCallback(
      (event: {
        nativeEvent: {
          surahNumber: number;
          ayahNumber: number;
          verseKey: string;
          verseKeys: string[];
        };
      }) => {
        const {surahNumber, ayahNumber, verseKey, verseKeys} =
          event.nativeEvent;
        showVerseActions({
          verseKey,
          verseKeys: verseKeys.length > 0 ? verseKeys : [verseKey],
          surahNumber,
          ayahNumber,
          source: 'mushaf',
          rewayah,
        });
      },
      [rewayah],
    );

    if (!BayaanReadingListView) {
      return <View style={{flex: 1, backgroundColor: cardColor}} />;
    }

    return (
      <BayaanReadingListView
        style={{flex: 1}}
        scrollDirection={scrollDirection}
        initialPage={initialPage}
        currentPage={initialPage}
        targetPage={scrollCmd.page}
        scrollNonce={scrollCmd.nonce}
        darkMode={isDarkMode}
        isBookLayout={isBookLayout}
        rewayah={rewayah}
        script={script}
        selectedTranslationId={selectedTranslationId}
        showTranslation={showTranslation}
        showTransliteration={showTransliteration}
        showWBW={showWBW}
        wbwShowTranslation={wbwShowTranslation}
        wbwShowTransliteration={wbwShowTransliteration}
        arabicFontSize={arabicFontSize}
        translationFontSize={translationFontSize}
        transliterationFontSize={transliterationFontSize}
        activePlayingVerseKey={activePlayingVerseKey}
        textColor={textColor}
        labelColor={labelColor}
        borderColor={borderColor}
        cardColor={cardColor}
        bgColor={bgColor}
        topInset={insets.top + verticalScale(60)}
        bottomInset={insets.bottom + verticalScale(100)}
        onPageChanged={handlePageChanged}
        onTapEmpty={onTap}
        onOpenVerseActions={handleOpenVerseActions}
      />
    );
  },
);

NativeReadingList.displayName = 'NativeReadingList';

export default React.memo(NativeReadingList);
