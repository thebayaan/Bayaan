import React, {useCallback, useMemo} from 'react';
import {
  View,
  Text,
  Pressable,
  Animated,
  type FlatList,
  NativeSyntheticEvent,
  NativeScrollEvent,
} from 'react-native';
import {ScaledSheet, moderateScale} from '@/utils/scale';
import {Feather} from '@expo/vector-icons';
import Color from 'color';
import {useTheme} from '@/hooks/useTheme';
import {Theme} from '@/utils/themeUtils';
import {useUploadsStore} from '@/store/uploadsStore';
import {usePlayerActions} from '@/hooks/usePlayerActions';
import {createUserUploadTrack} from '@/utils/track';
import {getSurahById} from '@/services/dataService';
import {SheetManager} from 'react-native-actions-sheet';
import {UploadCard} from './UploadCard';
import type {UploadedRecitation, RecordingType} from '@/types/uploads';
import {usePlayerStore} from '@/services/player/store/playerStore';
import {NowPlayingIndicator} from '@/components/NowPlayingIndicator';
import {GradientText} from '@/components/GradientText';
// @ai-start
import i18n from '@/i18n';
import {useTranslation} from 'react-i18next';
import {
  getSurahDisplayName,
  localizeDigits,
  toLocaleUpper,
} from '@/i18n/format';
import {currentLanguage} from '@/i18n/language';
import {SOURCE_LANGUAGE} from '@/i18n/languages';
import {getRecitationStyleLabel} from '@/components/player/v2/recitationStyle';
// @ai-start
import {useNativeOptionsMenu} from '@/components/sheets/options/OptionsMenu';
import {
  UploadOptionsMenu,
  type UploadOptionsPayload,
} from '@/components/sheets/options/uploadOptions';
// @ai-end
// @ai-end

interface UploadsTabContentProps {
  reciterId: string;
  reciterName: string;
  viewMode: 'card' | 'list';
  showLovedOnly: boolean;
  onScroll?: (event: NativeSyntheticEvent<NativeScrollEvent>) => void;
  ListHeaderComponent?: React.ReactElement;
  getColorForSurah: (id: number) => string;
  inline?: boolean;
}

function stripExtension(filename: string): string {
  return filename.replace(/\.[^/.]+$/, '');
}

// @ai-start
function getDisplayTitle(item: UploadedRecitation): string {
  if (item.type === 'surah' && item.surahNumber) {
    const surah = getSurahById(item.surahNumber);
    if (surah) return getSurahDisplayName(surah);
  }
  if (item.type === 'other' && item.title) {
    return item.title;
  }
  return stripExtension(item.originalFilename);
}
// @ai-end

// @ai-start
function getDisplaySubtitle(item: UploadedRecitation): string {
  const parts: string[] = [];

  if (item.type === null) {
    parts.push(i18n.t('player:uploads.untagged'));
  } else if (item.type === 'surah') {
    if (item.rewayah) {
      parts.push(item.rewayah);
    }
    if (item.style) {
      parts.push(
        currentLanguage === SOURCE_LANGUAGE
          ? toLocaleUpper(item.style.charAt(0)) + item.style.slice(1)
          : getRecitationStyleLabel(item.style),
      );
    }
  }

  if (item.duration !== null) {
    const mins = Math.floor(item.duration / 60);
    const secs = Math.floor(item.duration % 60);
    parts.push(localizeDigits(`${mins}:${secs.toString().padStart(2, '0')}`));
  }

  return parts.join(' · ');
}
// @ai-end

// @ai-start
function getVerseRangeLabel(item: UploadedRecitation): string | null {
  if (item.startVerse == null) return null;
  if (item.endVerse != null)
    return localizeDigits(`${item.startVerse}-${item.endVerse}`);
  return i18n.t('player:queue.verseShort', {verse: item.startVerse});
}
// @ai-end

// @ai-start
function getRecordingTypeLabel(recordingType: RecordingType): string | null {
  if (recordingType === 'salah')
    return i18n.t('player:uploads.recordingType.salah');
  if (recordingType === 'studio')
    return i18n.t('player:uploads.recordingType.studio');
  return null;
}
// @ai-end

interface ReciterUploadListItemProps {
  item: UploadedRecitation;
  index: number;
  onPlay: (item: UploadedRecitation, index: number) => void;
  onShowOptions: (item: UploadedRecitation, index: number) => void;
  /** Builds the ••• native menu on tablets. @ai */
  renderOptionsMenu?: (
    item: UploadedRecitation,
    index: number,
  ) => React.ReactNode;
}

// @ai-start
const ReciterUploadListItem: React.FC<ReciterUploadListItemProps> = React.memo(
  ({item, index, onPlay, onShowOptions, renderOptionsMenu}) => {
    const {theme} = useTheme();
    const styles = useMemo(() => createStyles(theme), [theme]);

    const playbackState = usePlayerStore(state => state.playback.state);
    const currentIndex = usePlayerStore(state => state.queue.currentIndex);
    const tracks = usePlayerStore(state => state.queue.tracks);

    const trackId = `upload-${item.id}`;

    const isCurrentTrack = useMemo(() => {
      const current =
        tracks && currentIndex >= 0 && currentIndex < tracks.length
          ? tracks[currentIndex]
          : null;
      return current?.id === trackId;
    }, [tracks, currentIndex, trackId]);

    const isPlaying =
      isCurrentTrack &&
      (playbackState === 'playing' || playbackState === 'buffering');

    // Build title with surah number prefix when applicable
    const displayTitle = useMemo(() => {
      if (item.type === 'surah' && item.surahNumber) {
        const surah = getSurahById(item.surahNumber);
        if (surah)
          return `${localizeDigits(item.surahNumber)}. ${getSurahDisplayName(
            surah,
          )}`;
      }
      return getDisplayTitle(item);
    }, [item]);

    return (
      <View style={styles.itemRow}>
        <Pressable
          style={styles.itemPlayZone}
          onPress={() => onPlay(item, index)}
          onLongPress={() => onShowOptions(item, index)}>
          <View style={styles.itemIconContainer}>
            <Feather
              name="music"
              size={moderateScale(16)}
              color={theme.colors.textSecondary}
            />
          </View>
          <View style={styles.itemInfoContainer}>
            <View style={styles.itemNameRow}>
              {isCurrentTrack ? (
                <GradientText
                  style={styles.itemName}
                  surahId={item.surahNumber ?? 0}>
                  {displayTitle}
                </GradientText>
              ) : (
                <Text
                  style={styles.itemName}
                  numberOfLines={1}
                  ellipsizeMode="middle">
                  {displayTitle}
                </Text>
              )}
              {item.startVerse != null && (
                <View style={styles.tag}>
                  <Text style={styles.tagText}>{getVerseRangeLabel(item)}</Text>
                </View>
              )}
              {item.recordingType != null && (
                <View style={styles.tag}>
                  <Text style={styles.tagText}>
                    {getRecordingTypeLabel(item.recordingType)}
                  </Text>
                </View>
              )}
              {item.type === 'other' && item.category && (
                <View style={styles.tag}>
                  <Text style={styles.tagText}>
                    {toLocaleUpper(item.category.charAt(0)) +
                      item.category.slice(1)}
                  </Text>
                </View>
              )}
            </View>
            <Text style={styles.itemSubtitle} numberOfLines={1}>
              {getDisplaySubtitle(item)}
            </Text>
          </View>
        </Pressable>
        <Pressable
          style={styles.itemOptionsZone}
          onPress={() => onShowOptions(item, index)}>
          {isCurrentTrack ? (
            <NowPlayingIndicator
              isPlaying={isPlaying}
              barCount={3}
              surahId={item.surahNumber ?? 0}
            />
          ) : (
            <Feather
              name="more-horizontal"
              size={moderateScale(16)}
              color={theme.colors.text}
            />
          )}
          {renderOptionsMenu?.(item, index)}
        </Pressable>
      </View>
    );
  },
);
// @ai-end

ReciterUploadListItem.displayName = 'ReciterUploadListItem';

// @ai-start
export const UploadsTabContent = React.forwardRef<
  FlatList<UploadedRecitation>,
  UploadsTabContentProps
>(
  (
    {
      reciterId,
      reciterName,
      viewMode,
      showLovedOnly,
      onScroll,
      ListHeaderComponent,
      getColorForSurah,
      inline,
    },
    ref,
  ) => {
    const {theme} = useTheme();
    const {t} = useTranslation('player');
    const styles = useMemo(() => createStyles(theme), [theme]);
    const {updateQueue, addToQueue, play} = usePlayerActions();
    const {importFile, updateTags, getByReciter} = useUploadsStore(); // @ai

    const uploads = getByReciter(reciterId);

    const handlePlay = useCallback(
      async (item: UploadedRecitation, index: number) => {
        try {
          const tracks = uploads.map(createUserUploadTrack);
          await updateQueue(tracks, index);
          await play();
        } catch (error) {
          console.error('Error playing uploaded recitation:', error);
        }
      },
      [uploads, updateQueue, play],
    );

    const handleOrganize = useCallback(
      (item: UploadedRecitation) => {
        SheetManager.show('organize-recitation', {
          payload: {recitation: item, prefillReciterId: reciterId},
        });
      },
      [reciterId],
    );

    // @ai-start
    const buildUploadOptions = useCallback(
      (item: UploadedRecitation, index: number): UploadOptionsPayload => ({
        recitation: item,
        reciterId,
        onPlay: () => handlePlay(item, index),
        onAddToQueue: () => {
          addToQueue([createUserUploadTrack(item)]);
        },
      }),
      [reciterId, handlePlay, addToQueue],
    );

    const handleShowOptions = useCallback(
      (item: UploadedRecitation, index: number) => {
        SheetManager.show('upload-options', {
          payload: buildUploadOptions(item, index),
        });
      },
      [buildUploadOptions],
    );

    const nativeMenus = useNativeOptionsMenu();
    const renderOptionsMenu = useCallback(
      (item: UploadedRecitation, index: number) => (
        <UploadOptionsMenu payload={buildUploadOptions(item, index)} />
      ),
      [buildUploadOptions],
    );
    // @ai-end

    const handleAddRecitation = useCallback(async () => {
      try {
        const DocumentPicker = await import('expo-document-picker');
        const result = await DocumentPicker.getDocumentAsync({
          type: [
            'audio/mpeg',
            'audio/mp4',
            'audio/x-m4a',
            'audio/wav',
            'audio/aac',
          ],
          multiple: false,
          copyToCacheDirectory: true,
        });

        if (result.canceled) return;

        const asset = result.assets[0];
        const recitation = await importFile(asset.uri, asset.name || 'Unknown');
        // @ai-start
        // Tag it with this reciter now. The sheet only pre-fills the reciter,
        // so closing it without saving left the new upload untagged, and it
        // vanished from the page it had just been added on.
        await updateTags(recitation.id, {reciterId});
        SheetManager.show('organize-recitation', {
          payload: {
            recitation: {...recitation, reciterId},
            prefillReciterId: reciterId,
          },
        });
        // @ai-end
      } catch (error) {
        console.error('Error importing file:', error);
      }
    }, [importFile, updateTags, reciterId]); // @ai

    const renderCardItem = useCallback(
      ({item, index}: {item: UploadedRecitation; index: number}) => (
        <UploadCard
          title={getDisplayTitle(item)}
          subtitle={getDisplaySubtitle(item)}
          onPress={() => handlePlay(item, index)}
          onLongPress={() => handleShowOptions(item, index)}
          color={
            item.surahNumber
              ? getColorForSurah(item.surahNumber)
              : theme.colors.textSecondary
          }
          style={styles.cardItem}
          uploadId={item.id}
          surahNumber={item.surahNumber ?? undefined}
          startVerse={item.startVerse}
          endVerse={item.endVerse}
          recordingType={item.recordingType}
        />
      ),
      [
        handlePlay,
        handleShowOptions,
        getColorForSurah,
        theme.colors.textSecondary,
        styles.cardItem,
      ],
    );

    const renderListItem = useCallback(
      ({item, index}: {item: UploadedRecitation; index: number}) => (
        <ReciterUploadListItem
          item={item}
          index={index}
          onPlay={handlePlay}
          onShowOptions={handleShowOptions}
          renderOptionsMenu={nativeMenus ? renderOptionsMenu : undefined}
        />
      ),
      [handlePlay, handleShowOptions, nativeMenus, renderOptionsMenu],
    );

    const addButton = useMemo(
      () => (
        <Pressable style={styles.addButton} onPress={handleAddRecitation}>
          <Feather
            name="plus"
            size={moderateScale(16)}
            color={theme.colors.textSecondary}
          />
          <Text style={styles.addButtonText}>{t('uploads.addRecitation')}</Text>
        </Pressable>
      ),
      [handleAddRecitation, theme.colors.textSecondary, styles, t],
    );

    const emptyState = useMemo(
      () => (
        <View style={styles.emptyContainer}>
          <Feather
            name="mic"
            size={moderateScale(40)}
            color={theme.colors.textSecondary}
          />
          <Text style={styles.emptyTitle}>{t('uploads.emptyTitle')}</Text>
          <Text style={styles.emptySubtitle}>{t('uploads.emptySubtitle')}</Text>
          <Pressable
            style={styles.emptyAddButton}
            onPress={handleAddRecitation}>
            <Feather
              name="plus"
              size={moderateScale(16)}
              color={theme.colors.textSecondary}
            />
            <Text style={styles.addButtonText}>
              {t('uploads.addRecitation')}
            </Text>
          </Pressable>
        </View>
      ),
      [handleAddRecitation, theme.colors.textSecondary, styles, t],
    );

    // Inline rendering mode: no FlatList, items rendered directly in parent ScrollView
    if (inline) {
      if (uploads.length === 0) {
        return emptyState;
      }

      if (viewMode === 'card') {
        return (
          <View>
            {addButton}
            <View style={styles.cardGrid}>
              {uploads.map((item, index) => (
                <React.Fragment key={item.id}>
                  {renderCardItem({item, index})}
                </React.Fragment>
              ))}
            </View>
          </View>
        );
      }

      return (
        <View>
          {addButton}
          {uploads.map((item, index) => (
            <React.Fragment key={item.id}>
              {renderListItem({item, index})}
            </React.Fragment>
          ))}
        </View>
      );
    }

    if (uploads.length === 0) {
      return (
        <Animated.FlatList
          ref={ref}
          data={[] as UploadedRecitation[]}
          renderItem={() => null}
          ListHeaderComponent={ListHeaderComponent}
          ListEmptyComponent={emptyState}
          onScroll={onScroll}
          scrollEventThrottle={1}
          showsVerticalScrollIndicator={false}
          nestedScrollEnabled
          contentContainerStyle={styles.listContentContainer}
        />
      );
    }

    if (viewMode === 'card') {
      return (
        <Animated.FlatList
          ref={ref}
          data={uploads}
          renderItem={renderCardItem}
          keyExtractor={item => item.id}
          numColumns={2}
          columnWrapperStyle={styles.columnWrapper}
          ListHeaderComponent={
            <>
              {ListHeaderComponent}
              {addButton}
            </>
          }
          onScroll={onScroll}
          scrollEventThrottle={1}
          showsVerticalScrollIndicator={false}
          nestedScrollEnabled
          contentContainerStyle={styles.listContentContainer}
          ItemSeparatorComponent={() => <View style={styles.separator} />}
        />
      );
    }

    return (
      <Animated.FlatList
        ref={ref}
        data={uploads}
        renderItem={renderListItem}
        keyExtractor={item => item.id}
        ListHeaderComponent={
          <>
            {ListHeaderComponent}
            {addButton}
          </>
        }
        onScroll={onScroll}
        scrollEventThrottle={1}
        showsVerticalScrollIndicator={false}
        nestedScrollEnabled
        contentContainerStyle={styles.listContentContainer}
      />
    );
  },
);
// @ai-end

UploadsTabContent.displayName = 'UploadsTabContent';

const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    listContentContainer: {
      paddingBottom: moderateScale(80),
    },
    cardGrid: {
      flexDirection: 'row',
      flexWrap: 'wrap',
      justifyContent: 'space-between',
      paddingHorizontal: moderateScale(16),
      rowGap: moderateScale(16),
    },
    columnWrapper: {
      justifyContent: 'space-between',
      marginBottom: moderateScale(16),
      paddingHorizontal: moderateScale(16),
    },
    cardItem: {
      width: '47%',
    },
    separator: {
      height: moderateScale(4),
    },
    itemRow: {
      flexDirection: 'row',
      alignItems: 'center',
      paddingHorizontal: moderateScale(16),
    },
    itemPlayZone: {
      flex: 1,
      flexDirection: 'row',
      alignItems: 'center',
      paddingVertical: moderateScale(8),
    },
    itemIconContainer: {
      width: moderateScale(40),
      height: moderateScale(40),
      borderRadius: moderateScale(10),
      backgroundColor: Color(theme.colors.text).alpha(0.06).toString(),
      justifyContent: 'center',
      alignItems: 'center',
      marginRight: moderateScale(10),
    },
    itemInfoContainer: {
      flex: 1,
    },
    itemNameRow: {
      flexDirection: 'row',
      alignItems: 'center',
      gap: moderateScale(6),
    },
    itemName: {
      flexShrink: 1,
      fontSize: moderateScale(13),
      fontFamily: 'Manrope-Bold',
      color: theme.colors.text,
    },
    itemSubtitle: {
      fontSize: moderateScale(11),
      fontFamily: 'Manrope-Medium',
      color: theme.colors.textSecondary,
      marginTop: moderateScale(1),
    },
    itemOptionsZone: {
      width: '20%' as any,
      minWidth: moderateScale(50),
      maxWidth: moderateScale(70),
      alignItems: 'center',
      justifyContent: 'center',
      paddingVertical: moderateScale(8),
      alignSelf: 'stretch' as const,
    },
    emptyContainer: {
      alignItems: 'center',
      paddingVertical: moderateScale(40),
      paddingHorizontal: moderateScale(20),
      gap: moderateScale(8),
    },
    emptyTitle: {
      fontSize: moderateScale(16),
      fontFamily: 'Manrope-Bold',
      color: theme.colors.text,
      marginTop: moderateScale(8),
    },
    emptySubtitle: {
      fontSize: moderateScale(13),
      fontFamily: 'Manrope-Medium',
      color: theme.colors.textSecondary,
      textAlign: 'center',
    },
    addButton: {
      flexDirection: 'row',
      alignItems: 'center',
      justifyContent: 'center',
      paddingVertical: moderateScale(12),
      marginBottom: moderateScale(8),
      marginHorizontal: moderateScale(16),
      borderRadius: moderateScale(12),
      backgroundColor: Color(theme.colors.text).alpha(0.06).toString(),
      gap: moderateScale(8),
    },
    emptyAddButton: {
      flexDirection: 'row',
      alignItems: 'center',
      justifyContent: 'center',
      alignSelf: 'stretch',
      paddingVertical: moderateScale(12),
      marginTop: moderateScale(8),
      borderRadius: moderateScale(12),
      backgroundColor: Color(theme.colors.text).alpha(0.06).toString(),
      gap: moderateScale(8),
    },
    addButtonText: {
      fontSize: moderateScale(13),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.textSecondary,
    },
    tag: {
      paddingHorizontal: moderateScale(6),
      paddingVertical: moderateScale(1),
      borderRadius: moderateScale(4),
      backgroundColor: Color(theme.colors.text).alpha(0.06).toString(),
    },
    tagText: {
      fontSize: moderateScale(9),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.textSecondary,
    },
  });
