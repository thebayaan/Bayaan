// @ai-generated
// Continue listening: the app's recent cards in a row that scrolls
// sideways. An adhkar session in progress leads, then recent recitations
// and uploads, newest first. Bayaan Now no longer resumes anything, so
// this is where Home picks up what was playing.
import React, {useMemo} from 'react';
import {ScrollView, StyleSheet, View} from 'react-native';
import {useTranslation} from 'react-i18next';
import {moderateScale} from '@/utils/scale';
import {getReciterDisplayName, getSurahDisplayName} from '@/i18n/format';
import {
  useRecentlyPlayedStore,
  type RecentlyPlayedTrack,
} from '@/services/player/store/recentlyPlayedStore';
import {RecentReciterCard} from '@/components/cards/RecentReciterCard';
import {
  AdhkarNowPlayingCard,
  useHasAdhkarSession,
} from '@/components/adhkar/AdhkarNowPlayingCard';
import {HOME_MARGIN, HomeSectionTitle} from './homeKit';

function isResumable(track: RecentlyPlayedTrack): boolean {
  return (
    !track.isUserUpload &&
    !!track.reciter?.id &&
    !!track.reciter?.name &&
    !!track.surah?.id &&
    !!track.surah?.name
  );
}

export function ContinueListening() {
  const {t} = useTranslation(['home', 'common']);
  const recentTracks = useRecentlyPlayedStore(s => s.recentTracks);
  const hasAdhkar = useHasAdhkarSession();

  // The cards the shelves Home shows: uploads too.
  const tracks = useMemo(
    () =>
      recentTracks.filter(track =>
        track.isUserUpload ? !!track.userRecitationId : isResumable(track),
      ),
    [recentTracks],
  );
  if (tracks.length === 0 && !hasAdhkar) return null;

  return (
    <View>
      <HomeSectionTitle
        title={t('sections.continueListening')}
        action={tracks.length > 0 ? t('common:actions.clear') : undefined}
        onAction={() => useRecentlyPlayedStore.getState().clearRecentTracks()}
      />
      <ScrollView
        horizontal
        showsHorizontalScrollIndicator={false}
        contentContainerStyle={styles.shelf}>
        <AdhkarNowPlayingCard variant="tile" />
        {tracks.map(track => (
          <RecentCard
            key={`${track.reciter?.id ?? 'upload'}-${track.surah?.id ?? 0}-${track.timestamp}`}
            track={track}
          />
        ))}
      </ScrollView>
    </View>
  );
}

/** One card: a recitation or an upload. */
function RecentCard({track}: {track: RecentlyPlayedTrack}) {
  const {t} = useTranslation('home');
  if (track.isUserUpload) {
    return (
      <RecentReciterCard
        imageUrl={
          track.reciter?.id !== '__uploads__'
            ? (track.reciter?.image_url ?? undefined)
            : undefined
        }
        reciterName={track.uploadArtist || t('home.myRecitations')}
        surahName={track.uploadTitle || t('home.upload')}
        trackId={`upload:${track.userRecitationId}`}
        reciterId={track.reciter?.id || '__uploads__'}
        surahId={track.surah?.id || 0}
        duration={track.duration}
        progress={track.progress}
        isUserUpload
        userRecitationId={track.userRecitationId}
      />
    );
  }
  return (
    <RecentReciterCard
      imageUrl={track.reciter.image_url ?? undefined}
      reciterName={getReciterDisplayName(track.reciter)}
      imageName={track.reciter.name}
      surahName={getSurahDisplayName(track.surah)}
      trackId={`${track.reciter.id}:${track.surah.id}`}
      reciterId={track.reciter.id}
      surahId={track.surah.id}
      duration={track.duration}
      progress={track.progress}
      rewayatId={track.rewayatId}
    />
  );
}

const styles = StyleSheet.create({
  shelf: {
    paddingHorizontal: HOME_MARGIN,
    gap: moderateScale(8),
  },
});
