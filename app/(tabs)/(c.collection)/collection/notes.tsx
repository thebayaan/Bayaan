import React, {useState, useCallback, useRef} from 'react';
import {qfAction, qfAyahKey} from '@/services/analytics/qf/qfAction'; // @ai
import {
  View,
  Text,
  Pressable,
  StyleSheet,
  StatusBar,
  Animated as RNAnimated,
} from 'react-native';
import {useTheme} from '@/hooks/useTheme';
import {USE_GLASS} from '@/hooks/useGlassProps';
import {useSafeAreaInsets} from 'react-native-safe-area-context';
import {useRouter} from 'expo-router';
import {useFocusEffect} from 'expo-router';
import {moderateScale} from '@/utils/scale';
import {Feather} from '@expo/vector-icons';
import {ListRenderItem} from 'react-native';
import {getSurahById} from '@/services/dataService';
import {verseAnnotationService} from '@/services/verse-annotations/VerseAnnotationService';
import {useVerseAnnotationsStore} from '@/store/verseAnnotationsStore';
import {NoteItem} from '@/components/collection/NoteItem';
import {CollectionStickyHeader} from '@/components/collection/CollectionStickyHeader';
import {SheetManager} from 'react-native-actions-sheet';
import Color from 'color';
import {useCollectionNativeHeader} from '@/hooks/useCollectionNativeHeader';
import type {VerseNote} from '@/types/verse-annotations';
import {useQfSyncStore} from '@/store/qfSyncStore';
// @ai-start
import {useTranslation} from 'react-i18next';
import i18n from '@/i18n';
import {getSurahDisplayName} from '@/i18n/format';
import {flipX} from '@/utils/rtl';
import {describeSavedVerseNow} from '@/hooks/useSavedVerseDescription';
import {savedVerseSubtitle} from '@/services/verse-annotations/unitAnnotations';
import {useNativeOptionsMenu} from '@/components/sheets/options/OptionsMenu';
import {
  CollectionOptionsMenu,
  type CollectionOptionsPayload,
} from '@/components/sheets/options/collectionOptions';
import {savedVerseRouteParams} from '@/services/verse-annotations/unitAnnotations'; // @ai
import {useLibraryListBottomPadding} from '@/hooks/useBottomInset'; // @ai
import {useIsStackRoot} from '@/components/tablet/useIsStackRoot'; // @ai
// @ai-end

interface NoteData {
  note: VerseNote;
  surahName: string;
}

// @ai-start
const NotesScreen = () => {
  const {theme} = useTheme();
  const listBottomPadding = useLibraryListBottomPadding(); // @ai
  const insets = useSafeAreaInsets();
  const router = useRouter();
  // The iPad sidebar opens this as the first screen of the Collection stack.
  // Back then has nothing to pop and used to switch to the Home tab, so the
  // arrow is left out there, as the system header does on iPadOS 26. @ai
  const isStackRoot = useIsStackRoot(); // @ai
  const {t} = useTranslation(['collection', 'common']);
  const nativeMenus = useNativeOptionsMenu(); // @ai

  const [notes, setNotes] = useState<NoteData[]>([]);
  const [loading, setLoading] = useState(true);
  const scrollY = useRef(new RNAnimated.Value(0)).current;
  const loadRequestRef = useRef(0);
  const activeScopeKey = useQfSyncStore(
    state => state.activeAccountId ?? 'guest',
  );
  const dataRevision = useQfSyncStore(state => state.dataRevision);
  const openingRef = useRef(false); // @ai

  useCollectionNativeHeader({
    title: t('collectionScreen.notes'),
    scrollY,
    hasContent: notes.length > 0 && !loading,
  });

  const loadNotes = useCallback(async () => {
    const requestId = ++loadRequestRef.current;
    const requestDataRevision = dataRevision;
    try {
      // @ai `loading` starts true and is not raised again: a refresh (coming
      // back to the screen, closing the note sheet) keeps the list and its
      // scroll position instead of blanking to "Loading…".
      const allNotes = await verseAnnotationService.getAllNotes();
      const enriched = allNotes.map(note => {
        const surah = getSurahById(note.surahNumber);
        return {
          note,
          surahName: surah
            ? getSurahDisplayName(surah)
            : i18n.t('common:labels.surahNumber', {number: note.surahNumber}),
        };
      });
      if (
        requestId === loadRequestRef.current &&
        useQfSyncStore.getState().dataRevision === requestDataRevision &&
        (useQfSyncStore.getState().activeAccountId ?? 'guest') ===
          activeScopeKey
      ) {
        setNotes(enriched);
      }
    } catch (error) {
      console.error('Failed to load notes:', error);
    } finally {
      if (requestId === loadRequestRef.current) setLoading(false);
    }
  }, [activeScopeKey, dataRevision]);

  useFocusEffect(
    useCallback(() => {
      openingRef.current = false; // @ai: ignores taps after one opened the reader
      loadNotes();
      return () => {
        loadRequestRef.current += 1;
      };
    }, [loadNotes]),
  );

  const handleDeleteNote = useCallback(
    async (note: VerseNote) => {
      if (
        (useQfSyncStore.getState().activeAccountId ?? 'guest') !==
        activeScopeKey
      ) {
        return;
      }
      await verseAnnotationService.runInScope(async operation => {
        await operation.deleteNoteById(note.id);
        qfAction('note_deleted', {ayah_key: qfAyahKey(note.verseKey)}); // @ai
        const remaining = await operation.getNotesCountForVerse(note.verseKey);
        if (!operation.isCurrent()) return;
        if (remaining === 0) {
          useVerseAnnotationsStore.getState().removeNote(note.verseKey);
        }
        setNotes(prev => prev.filter(n => n.note.id !== note.id));
      });
    },
    [activeScopeKey],
  );

  // @ai-start
  const handleNotePress = useCallback(
    async (item: NoteData) => {
      qfAction('note_opened', {ayah_key: qfAyahKey(item.note.verseKey)});
      // show() resolves when the sheet has closed. The sheet saves or deletes
      // straight in the database and a sheet does not change screen focus, so
      // without this reload the row kept its old text, and a deleted note
      // stayed listed and reopened as an empty "Add note" form.
      await SheetManager.show('verse-note', {
        payload: {
          verseKey: item.note.verseKey,
          surahNumber: item.note.surahNumber,
          ayahNumber: item.note.ayahNumber,
          verseKeys: item.note.verseKeys, // a range note keeps its range title
          noteId: item.note.id,
          // The note's own rewayah names its verses (decision 3): the sheet
          // labels them at once instead of after loading the note. A legacy
          // note without one is a Hafs note (verse-units contract section 3),
          // labelled from the first render as before Release 1.
          rewayah: item.note.rewayahId ?? 'hafs',
        },
      });
      await loadNotes();
    },
    [loadNotes],
  );
  // @ai-end

  // @ai-start
  const handleOpenVerse = useCallback(
    (note: VerseNote) => {
      if (openingRef.current) return;
      openingRef.current = true;
      qfAction('note_opened', {ayah_key: qfAyahKey(note.verseKey)});
      router.push({
        pathname: '/mushaf',
        params: savedVerseRouteParams(note),
      });
    },
    [router],
  );
  // @ai-end

  // @ai-start
  const buildOptions = useCallback(
    (item: NoteData): CollectionOptionsPayload => ({
      title: item.surahName,
      // @ai: the ayah in the numbering of the rewayah it was saved in
      subtitle: savedVerseSubtitle(
        describeSavedVerseNow(item.note),
        item.note.ayahNumber,
        number => t('common:labels.ayahNumber', {number}),
      ),
      options: [
        {
          label: t('notesScreen.openVerse'),
          icon: 'book-open',
          onPress: () => handleOpenVerse(item.note),
        },
        {
          label: t('notesScreen.editNote'),
          icon: 'edit-2',
          onPress: () => handleNotePress(item),
        },
        {
          label: t('notesScreen.deleteNote'),
          icon: 'minus-circle',
          destructive: true,
          onPress: () => handleDeleteNote(item.note),
        },
      ],
    }),
    [handleDeleteNote, handleNotePress, handleOpenVerse, t],
  );

  const handleOptionsPress = useCallback(
    (item: NoteData) => {
      SheetManager.show('collection-options', {payload: buildOptions(item)});
    },
    [buildOptions],
  );
  // @ai-end

  const heroOuterBg = Color(theme.colors.textSecondary).alpha(0.1).toString();
  const heroInnerBg = Color(theme.colors.textSecondary).alpha(0.08).toString();

  const ListHeaderComponent = useCallback(() => {
    return (
      <View style={styles.headerContainer}>
        <View style={{paddingTop: USE_GLASS ? 0 : insets.top}} />
        <View style={styles.headerContent}>
          <View
            style={[styles.heroIconContainer, {backgroundColor: heroOuterBg}]}>
            <View
              style={[styles.heroIconInner, {backgroundColor: heroInnerBg}]}>
              <Feather
                name="file-text"
                size={moderateScale(30)}
                color={theme.colors.text}
              />
            </View>
          </View>
          <Text style={[styles.headerTitle, {color: theme.colors.text}]}>
            {t('collectionScreen.notes')}
          </Text>
          <Text
            style={[
              styles.headerSubtitle,
              {color: theme.colors.textSecondary},
            ]}>
            {t('notesScreen.count', {count: notes.length})}
          </Text>
        </View>
      </View>
    );
  }, [notes.length, insets.top, theme, heroOuterBg, heroInnerBg, t]);

  const renderItem: ListRenderItem<NoteData> = ({item}) => (
    <NoteItem
      surahName={item.surahName}
      ayahNumber={item.note.ayahNumber}
      surahNumber={item.note.surahNumber}
      verseKey={item.note.verseKey}
      verseKeys={item.note.verseKeys}
      notePreview={item.note.content}
      rewayahId={item.note.rewayahId}
      onPress={() => handleNotePress(item)}
      onOptionsPress={() => handleOptionsPress(item)}
      optionsMenu={
        nativeMenus ? (
          <CollectionOptionsMenu
            payload={buildOptions(item)}
            layout="overlay"
          />
        ) : undefined
      }
    />
  );

  const getItemKey = (item: NoteData) => item.note.id;

  if (loading) {
    return (
      <View
        style={[styles.container, {backgroundColor: theme.colors.background}]}>
        {!USE_GLASS && (
          <View style={[styles.emptyHeader, {paddingTop: insets.top}]}>
            {/* @ai-start */}
            {isStackRoot ? (
              <View style={styles.emptyHeaderBack} />
            ) : (
              <Pressable
                style={styles.emptyHeaderBack}
                onPress={() => router.back()}
                hitSlop={8}>
                <Feather
                  name="arrow-left"
                  size={moderateScale(22)}
                  color={theme.colors.text}
                  style={flipX}
                />
              </Pressable>
            )}
            {/* @ai-end */}
            <Text style={[styles.emptyHeaderTitle, {color: theme.colors.text}]}>
              {t('collectionScreen.notes')}
            </Text>
            <View style={styles.emptyHeaderBack} />
          </View>
        )}
        <View style={styles.emptyContent}>
          <Text
            style={[styles.loadingText, {color: theme.colors.textSecondary}]}>
            {t('common:status.loading')}
          </Text>
        </View>
      </View>
    );
  }

  if (notes.length === 0) {
    return (
      <View
        style={[styles.container, {backgroundColor: theme.colors.background}]}>
        {!USE_GLASS && (
          <View style={[styles.emptyHeader, {paddingTop: insets.top}]}>
            {/* @ai-start */}
            {isStackRoot ? (
              <View style={styles.emptyHeaderBack} />
            ) : (
              <Pressable
                style={styles.emptyHeaderBack}
                onPress={() => router.back()}
                hitSlop={8}>
                <Feather
                  name="arrow-left"
                  size={moderateScale(22)}
                  color={theme.colors.text}
                  style={flipX}
                />
              </Pressable>
            )}
            {/* @ai-end */}
            <Text style={[styles.emptyHeaderTitle, {color: theme.colors.text}]}>
              {t('collectionScreen.notes')}
            </Text>
            <View style={styles.emptyHeaderBack} />
          </View>
        )}
        <View style={styles.emptyContent}>
          <View style={styles.emptyIcon}>
            <Feather
              name="file-text"
              size={moderateScale(48)}
              color={theme.colors.textSecondary}
            />
          </View>
          <Text style={[styles.emptyTitle, {color: theme.colors.text}]}>
            {t('collectionScreen.empty.notes')}
          </Text>
          <Text
            style={[styles.emptySubtitle, {color: theme.colors.textSecondary}]}>
            {t('notesScreen.emptySubtitle')}
          </Text>
        </View>
      </View>
    );
  }

  return (
    <View
      style={[styles.container, {backgroundColor: theme.colors.background}]}>
      <StatusBar barStyle="default" />

      {/* Not at the stack root: nothing to go back to. @ai */}
      {!USE_GLASS && !isStackRoot && (
        <RNAnimated.View
          style={[
            styles.fixedBackButton,
            {
              top: insets.top + moderateScale(10),
              opacity: scrollY.interpolate({
                inputRange: [80, 120],
                outputRange: [1, 0],
                extrapolate: 'clamp',
              }),
            },
          ]}>
          <Pressable onPress={() => router.back()} hitSlop={8}>
            <Feather
              name="arrow-left"
              size={moderateScale(24)}
              color={theme.colors.text}
              style={flipX}
            />
          </Pressable>
        </RNAnimated.View>
      )}

      <RNAnimated.FlatList
        data={notes}
        renderItem={renderItem}
        keyExtractor={getItemKey}
        ListHeaderComponent={ListHeaderComponent}
        contentContainerStyle={[
          styles.listContentContainer,
          {paddingBottom: listBottomPadding}, // @ai
        ]}
        onScroll={RNAnimated.event(
          [{nativeEvent: {contentOffset: {y: scrollY}}}],
          {useNativeDriver: true},
        )}
        scrollEventThrottle={16}
        showsVerticalScrollIndicator={false}
        contentInsetAdjustmentBehavior="automatic"
      />
      {!USE_GLASS && (
        <CollectionStickyHeader
          title={t('collectionScreen.notes')}
          scrollY={scrollY}
        />
      )}
    </View>
  );
};
// @ai-end

export default NotesScreen;

const styles = StyleSheet.create({
  container: {
    flex: 1,
  },
  headerContainer: {
    alignItems: 'center',
  },
  headerContent: {
    alignItems: 'center',
    paddingVertical: moderateScale(24),
  },
  heroIconContainer: {
    width: moderateScale(64),
    height: moderateScale(64),
    borderRadius: moderateScale(32),
    justifyContent: 'center',
    alignItems: 'center',
    marginBottom: moderateScale(12),
  },
  heroIconInner: {
    width: moderateScale(56),
    height: moderateScale(56),
    borderRadius: moderateScale(28),
    justifyContent: 'center',
    alignItems: 'center',
  },
  headerTitle: {
    fontSize: moderateScale(22),
    fontFamily: 'Manrope-Bold',
    marginBottom: moderateScale(4),
  },
  headerSubtitle: {
    fontSize: moderateScale(14),
    fontFamily: 'Manrope-Regular',
  },
  listContentContainer: {
    flexGrow: 1,
  },
  fixedBackButton: {
    position: 'absolute',
    left: moderateScale(15),
    zIndex: 5,
    padding: moderateScale(8),
  },
  emptyHeader: {
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'space-between',
    paddingBottom: moderateScale(12),
    paddingHorizontal: moderateScale(16),
  },
  emptyHeaderBack: {
    width: moderateScale(36),
    height: moderateScale(36),
    justifyContent: 'center',
    alignItems: 'center',
  },
  emptyHeaderTitle: {
    flex: 1,
    fontSize: moderateScale(17),
    fontFamily: 'Manrope-Bold',
    textAlign: 'center',
  },
  emptyContent: {
    flex: 1,
    alignItems: 'center',
    justifyContent: 'center',
    paddingHorizontal: moderateScale(32),
    paddingBottom: moderateScale(60),
  },
  emptyIcon: {
    marginBottom: moderateScale(16),
  },
  emptyTitle: {
    fontSize: moderateScale(17),
    fontFamily: 'Manrope-Bold',
    textAlign: 'center',
    marginBottom: moderateScale(8),
  },
  emptySubtitle: {
    fontSize: moderateScale(13),
    fontFamily: 'Manrope-Regular',
    textAlign: 'center',
    marginBottom: moderateScale(20),
  },
  loadingText: {
    fontSize: moderateScale(16),
    textAlign: 'center',
  },
});
