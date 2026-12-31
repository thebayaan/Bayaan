// @ai-generated
import React, {
  useState,
  useCallback,
  useLayoutEffect,
  useMemo,
  useRef,
} from 'react';
import {qfAction} from '@/services/analytics/qf/qfAction'; // @ai
import {
  View,
  Text,
  ScrollView,
  SectionList,
  StyleSheet,
  Pressable,
  useWindowDimensions,
  type NativeScrollEvent,
  type NativeSyntheticEvent,
} from 'react-native';
import {useNavigation} from 'expo-router';
import {useSafeAreaInsets} from 'react-native-safe-area-context';
import {useTranslation} from 'react-i18next';
import {useTheme} from '@/hooks/useTheme';
import {Theme} from '@/utils/themeUtils';
import {moderateScale} from '@/utils/scale';
import {SearchField} from '@/components/search/SearchField'; // @ai
import {SearchEmptyState} from '@/components/search/SearchEmptyState'; // @ai
// @ai-start
import {
  SearchHeader,
  SEARCH_HEADER_ROW_HEIGHT,
  useHideHeaderWhileSearching,
} from '@/components/search/SearchHeader';
// @ai-end
import {RECITERS, Reciter} from '@/data/reciterData';
import {useReciterStore} from '@/store/reciterStore';
import {useFavoriteRecitersStore} from '@/services/player/store/favoriteRecitersStore';
import {useSettings} from '@/hooks/useSettings';
import {useBottomInset} from '@/hooks/useBottomInset';
import {useKeyboardHeight} from '@/hooks/useKeyboardHeight';
import {rankReciters} from '@/utils/search/catalog';
import {pickRewayatId} from '@/utils/rewayatPreference';
import {getReciterDisplayName} from '@/i18n/format';
import {lightHaptics} from '@/utils/haptics';
import {useHeaderHeight} from 'expo-router/react-navigation';
import {USE_GLASS} from '@/hooks/useGlassProps';
import {DefaultReciterHero} from '@/components/default-reciter/DefaultReciterHero';
import {PlaybackModeSwitch} from '@/components/default-reciter/PlaybackModeSwitch';
import {FavoritesShelf} from '@/components/default-reciter/FavoritesShelf';
import {ReciterGridRow} from '@/components/default-reciter/ReciterGridRow';
import {UndoToast} from '@/components/default-reciter/UndoToast';
import {
  useReciterPreview,
  previewKey,
} from '@/components/default-reciter/useReciterPreview';
import {
  ReciterSection,
  buildReciterSections,
  completeRewayat,
  hasCompleteQuran,
  recitationLabels,
  toRows,
} from '@/components/default-reciter/reciterSections';
import {
  ROW_INSET,
  SECTION_GAP,
  settingsTokens,
} from '@/components/default-reciter/settingsTokens';

// The `expanded` width class (docs/design/ipad-standards.md §2).
const EXPANDED_MIN_WIDTH = 900;
const HERO_COLUMN_WIDTH = 340;
const KNOWN_STYLES = ['murattal', 'mojawwad', 'molim'] as const;

interface UndoState {
  previous: Reciter;
  /** Recitation choices before the pick, by reciter id. */
  preferences: Record<string, string | undefined>;
  message: string;
}

export default function DefaultReciterScreen() {
  const {theme} = useTheme();
  const {t} = useTranslation(['settings', 'home']);
  const {t: tCommon} = useTranslation('common');
  const styles = useMemo(() => createStyles(theme), [theme]);
  const {width} = useWindowDimensions();
  const expanded = width >= EXPANDED_MIN_WIDTH;
  const columns = expanded ? 2 : 1;
  const bottomInset = useBottomInset();
  // Under a glass header the screen starts at the top of the window.
  const rawHeaderHeight = useHeaderHeight();
  const headerHeight = USE_GLASS ? rawHeaderHeight : 0;
  const keyboardHeight = useKeyboardHeight();

  const defaultReciter = useReciterStore(state => state.defaultReciter);
  const setDefaultReciter = useReciterStore(state => state.setDefaultReciter);
  const catalogReady = useReciterStore(state => state.isInitialized);
  const reciterPreferences = useSettings(state => state.reciterPreferences);
  const setReciterPreference = useSettings(state => state.setReciterPreference);
  const favoriteIds = useFavoriteRecitersStore(
    state => state.favoriteReciterIds,
  );
  const preview = useReciterPreview();

  const [query, setQuery] = useState('');
  const [undo, setUndo] = useState<UndoState | null>(null);
  // Read by Undo, so the restore never depends on which render's handler
  // the toast's button holds.
  const undoRef = useRef<UndoState | null>(null);
  const showUndo = useCallback((next: UndoState | null) => {
    undoRef.current = next;
    setUndo(next);
  }, []);
  const listRef = useRef<SectionList<Reciter[], ReciterSection>>(null);
  // @ai-start
  // Tapping the field opens search mode: the capsule replaces the header row
  // and results start right under it, so nothing scrolls under the header.
  const [searching, setSearching] = useState(false);
  const insets = useSafeAreaInsets();
  const navigation = useNavigation();
  useHideHeaderWhileSearching(searching, true);
  const stopSearching = useCallback(() => {
    setSearching(false);
    setQuery('');
  }, []);
  // Once the list scrolls under the glass header, the header gets a blurred
  // background so the hero doesn't show through behind the title.
  const [scrolled, setScrolled] = useState(false);
  const handleScroll = useCallback(
    (e: NativeSyntheticEvent<NativeScrollEvent>) => {
      const next =
        e.nativeEvent.contentOffset.y + e.nativeEvent.contentInset.top > 4;
      setScrolled(prev => (prev === next ? prev : next));
    },
    [],
  );
  useLayoutEffect(() => {
    if (!USE_GLASS) return;
    navigation.setOptions({
      headerBlurEffect: scrolled
        ? theme.isDarkMode
          ? 'systemChromeMaterialDark'
          : 'systemChromeMaterialLight'
        : undefined,
    });
  }, [navigation, scrolled, theme.isDarkMode]);
  // @ai-end

  // Only reciters with the full Quran can be the default.
  const complete = useMemo(
    () => (catalogReady ? RECITERS.filter(hasCompleteQuran) : []),
    [catalogReady],
  );

  const styleLabel = useCallback(
    (style: string) => {
      const known = KNOWN_STYLES.find(s => s === style);
      return known
        ? tCommon(`styles.${known}`)
        : style.charAt(0).toUpperCase() + style.slice(1);
    },
    [tCommon],
  );

  const rewayat = useMemo(
    () => completeRewayat(defaultReciter),
    [defaultReciter],
  );
  const labels = useMemo(
    () => recitationLabels(rewayat, styleLabel),
    [rewayat, styleLabel],
  );
  const selectedRewayatId =
    pickRewayatId(rewayat, [reciterPreferences[defaultReciter.id]]) ?? '';

  const favoriteReciters = useMemo(
    () =>
      favoriteIds
        .map(id => complete.find(r => r.id === id))
        .filter((r): r is Reciter => !!r),
    [favoriteIds, complete],
  );

  const sections: ReciterSection[] = useMemo(() => {
    if (query.trim()) {
      const results = [...rankReciters(query, complete)];
      return results.length > 0
        ? [{key: 'results', title: '', data: toRows(results, columns)}]
        : [];
    }
    return buildReciterSections(complete, getReciterDisplayName, columns);
  }, [query, complete, columns]);

  const handlePick = useCallback(
    (reciter: Reciter) => {
      if (reciter.id === defaultReciter.id) return;
      lightHaptics();
      preview.stop();
      const preferences = useSettings.getState().reciterPreferences;
      const previous = defaultReciter;
      setDefaultReciter(reciter);
      qfAction('default_reciter_changed', {recitation_id: reciter.id}); // @ai
      showUndo({
        previous,
        preferences: {
          [previous.id]: preferences[previous.id],
          [reciter.id]: preferences[reciter.id],
        },
        message: t('defaultReciter.nowDefault', {
          name: getReciterDisplayName(reciter),
        }),
      });
    },
    [defaultReciter, preview, setDefaultReciter, showUndo, t],
  );

  // Puts back the previous default and both reciters' recitation choices.
  const handleUndo = useCallback(() => {
    const pending = undoRef.current;
    showUndo(null);
    if (!pending) return;
    setDefaultReciter(pending.previous);
    useSettings.setState(state => {
      const restored = {...state.reciterPreferences};
      for (const [id, rewayatId] of Object.entries(pending.preferences)) {
        if (rewayatId) restored[id] = rewayatId;
        else delete restored[id];
      }
      return {reciterPreferences: restored};
    });
    preview.stop();
  }, [preview, setDefaultReciter, showUndo]);

  const dismissUndo = useCallback(() => showUndo(null), [showUndo]);

  const handleSelectRewayat = useCallback(
    (rewayatId: string) => {
      lightHaptics();
      preview.stop();
      setReciterPreference(defaultReciter.id, rewayatId);
    },
    [defaultReciter.id, preview, setReciterPreference],
  );

  const handleTogglePreview = useCallback(() => {
    if (selectedRewayatId) preview.toggle(defaultReciter, selectedRewayatId);
  }, [preview, defaultReciter, selectedRewayatId]);

  const hero = defaultReciter.id ? (
    <DefaultReciterHero
      reciter={defaultReciter}
      rewayat={rewayat}
      labels={labels}
      selectedRewayatId={selectedRewayatId}
      onSelectRewayat={handleSelectRewayat}
      isPlaying={
        preview.playingKey === previewKey(defaultReciter.id, selectedRewayatId)
      }
      progress={preview.progress}
      onTogglePreview={handleTogglePreview}
      artworkSize={expanded ? 196 : moderateScale(148)}
    />
  ) : null;

  // @ai-start
  const listHeader = searching ? undefined : (
    <View style={styles.header}>
      {!expanded && hero}
      {!expanded && (
        <View style={styles.block}>
          <PlaybackModeSwitch />
        </View>
      )}
      <View style={expanded ? undefined : styles.block}>
        <FavoritesShelf
          reciters={favoriteReciters}
          currentId={defaultReciter.id}
          onPick={handlePick}
          avatarSize={expanded ? 72 : moderateScale(60)}
        />
      </View>
      <View style={styles.allHeader}>
        <Text style={styles.sectionTitle}>{t('defaultReciter.all')}</Text>
        <Text style={styles.count}>
          {t('defaultReciter.fullQuranCount', {count: complete.length})}
        </Text>
      </View>
      {/* A tap target that opens search mode. */}
      <Pressable
        onPress={() => setSearching(true)}
        accessibilityRole="search"
        accessibilityLabel={t('defaultReciter.searchPlaceholder')}>
        <SearchField
          editable={false}
          pointerEvents="none"
          placeholder={t('defaultReciter.searchPlaceholder')}
          value=""
          onChangeText={setQuery}
          style={styles.search}
        />
      </Pressable>
    </View>
  );
  // @ai-end

  const list = (
    <SectionList
      ref={listRef}
      sections={sections}
      keyExtractor={(row, index) => row[0]?.id ?? String(index)}
      renderItem={({item, index, section}) => (
        <ReciterGridRow
          reciters={item}
          columns={columns}
          currentId={defaultReciter.id}
          isFirst={index === 0}
          isLast={index === section.data.length - 1}
          onPick={handlePick}
        />
      )}
      renderSectionHeader={({section}) =>
        section.title ? (
          <Text style={styles.letter}>{section.title}</Text>
        ) : null
      }
      renderSectionFooter={() => <View style={styles.sectionGap} />}
      ListHeaderComponent={listHeader}
      ListEmptyComponent={
        catalogReady ? (
          query.trim() ? (
            <SearchEmptyState
              query={query}
              hint={t('home:browse.noResultsBody')}
              compact
            />
          ) : (
            <Text style={styles.empty}>{t('defaultReciter.noResults')}</Text>
          )
        ) : undefined
      }
      stickySectionHeadersEnabled={false}
      keyboardDismissMode="on-drag"
      keyboardShouldPersistTaps="handled"
      automaticallyAdjustKeyboardInsets
      contentInsetAdjustmentBehavior="automatic"
      showsVerticalScrollIndicator={false}
      onScroll={handleScroll} // @ai
      scrollEventThrottle={32} // @ai
      contentContainerStyle={[
        styles.listContent,
        {paddingBottom: bottomInset + moderateScale(80)}, // @ai
      ]}
    />
  );

  return (
    <View style={styles.container}>
      {/* @ai-start */}
      {searching && (
        <SearchHeader
          value={query}
          onChangeText={setQuery}
          onCancel={stopSearching}
          placeholder={t('defaultReciter.searchPlaceholder')}
          horizontalInset={expanded ? 32 : undefined}
        />
      )}
      {/* @ai-end */}
      {expanded ? (
        <View style={styles.split}>
          <ScrollView
            style={styles.heroColumn}
            contentInsetAdjustmentBehavior="automatic"
            showsVerticalScrollIndicator={false}
            contentContainerStyle={styles.heroColumnContent}>
            {hero}
            <View style={styles.block}>
              <PlaybackModeSwitch />
            </View>
          </ScrollView>
          <View style={styles.listColumn}>{list}</View>
        </View>
      ) : (
        list
      )}
      {undo && (
        <UndoToast
          key={undo.message}
          message={undo.message}
          // While searching, the top of the screen is the field and its
          // first results, so the pill moves above the keyboard.
          {...(keyboardHeight > 0
            ? {bottom: keyboardHeight + moderateScale(8)}
            : {
                // @ai: under the search row while searching
                top: searching
                  ? insets.top +
                    moderateScale(SEARCH_HEADER_ROW_HEIGHT) +
                    moderateScale(16)
                  : headerHeight + moderateScale(8),
              })}
          onUndo={handleUndo}
          onDismiss={dismissUndo}
        />
      )}
    </View>
  );
}

const createStyles = (theme: Theme) => {
  const tokens = settingsTokens(theme);
  return StyleSheet.create({
    container: {
      flex: 1,
      backgroundColor: theme.colors.background,
    },
    split: {
      flex: 1,
      flexDirection: 'row',
      gap: 32,
      paddingHorizontal: 32,
    },
    heroColumn: {
      width: HERO_COLUMN_WIDTH,
      flexGrow: 0,
    },
    heroColumnContent: {
      paddingTop: 22,
      paddingBottom: 40,
    },
    listColumn: {
      flex: 1,
      minWidth: 0,
    },
    listContent: {
      paddingHorizontal: moderateScale(16),
    },
    header: {
      paddingTop: moderateScale(8),
    },
    block: {
      marginTop: SECTION_GAP,
    },
    allHeader: {
      flexDirection: 'row',
      alignItems: 'baseline',
      justifyContent: 'space-between',
      marginTop: SECTION_GAP,
      marginEnd: ROW_INSET,
    },
    sectionTitle: tokens.header,
    count: {
      fontSize: tokens.smallSize,
      fontFamily: 'Manrope-Regular',
      color: tokens.secondary,
    },
    search: {
      paddingHorizontal: 0,
      marginBottom: SECTION_GAP,
    },
    letter: tokens.header,
    sectionGap: {
      height: SECTION_GAP,
    },
    empty: {
      fontSize: tokens.smallSize,
      fontFamily: 'Manrope-Regular',
      color: tokens.secondary,
      textAlign: 'center',
      paddingVertical: moderateScale(16),
    },
  });
};
