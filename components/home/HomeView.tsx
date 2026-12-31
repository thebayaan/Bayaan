// @ai-generated
// The Home tab on phones. A surprise first, then what fits this moment
// (Bayaan Now), two doors to read (the Mushaf and the adhkar), picking up
// what was playing, the listener's reciters, the ayah of the day, adhkar,
// a way to find a new voice, and their playlists. It scrolls plainly under
// the clock. iPad keeps RecitersView's shelves.
import React, {useEffect, useMemo} from 'react';
import {ScrollView, StyleSheet, View} from 'react-native';
import {useSafeAreaInsets} from 'react-native-safe-area-context';
import {moderateScale} from '@/utils/scale';
import {USE_GLASS} from '@/hooks/useGlassProps';
import {useBottomInset} from '@/hooks/useBottomInset';
import {useSettings} from '@/hooks/useSettings';
import {isFeatureEnabled} from '@/config/featureFlags';
import branding, {type HomeRow, type HomeRowId} from '@/config/branding';
import {HifzHomeRow} from '@/components/hifz/HifzHomeRow';
import {SurpriseButton} from './SurpriseButton';
import {BayaanNowHero} from './BayaanNowHero';
import {HomeDoors} from './HomeDoors';
import {ContinueListening} from './ContinueListening';
import {YourReciters} from './YourReciters';
import {AyahOfTheDay} from './AyahOfTheDay';
import {FindAVoice} from './FindAVoice';
import {AdhkarShelf, PlaylistsShelf} from './HomeShelves';
import {SECTION_TOP} from './homeKit';

const ALL_ROWS: readonly HomeRow[] = [
  {id: 'continue-listening', enabled: true},
  {id: 'new-to-quran', enabled: true},
  {id: 'favorites', enabled: true},
  {id: 'featured', enabled: true},
  {id: 'adhkar', enabled: true},
  {id: 'follow-along', enabled: true},
  {id: 'playlists', enabled: true},
  {id: 'exclusives', enabled: true},
  {id: 'tajweed', enabled: true},
  {id: 'memorization', enabled: true},
  {id: 'hifz', enabled: true},
  {id: 'rewayat', enabled: true},
  {id: 'collection', enabled: true},
];

export function HomeView() {
  const insets = useSafeAreaInsets();
  const bottomInset = useBottomInset();
  const {incrementRecitersViewOpenCount} = useSettings();

  // The "New to Quran" prompt counts Home opens, as the old Home did.
  useEffect(() => {
    incrementRecitersViewOpenCount();
  }, [incrementRecitersViewOpenCount]);

  // A fork can turn rows off in branding.homeRowConfig; the new layout
  // keeps its own order but leaves out what a fork turned off.
  const enabled = useMemo(
    () =>
      new Set<HomeRowId>(
        (branding.homeRowConfig ?? ALL_ROWS)
          .filter(row => row.enabled)
          .map(row => row.id),
      ),
    [],
  );
  const adhkar = enabled.has('adhkar') && isFeatureEnabled('adhkar');
  // RFC-008: a fork's own top region takes Bayaan Now's place.
  const ForkTop = branding.listenTabTopComponent;

  return (
    <ScrollView
      style={styles.container}
      contentContainerStyle={
        USE_GLASS
          ? styles.content
          : [
              styles.content,
              {
                paddingTop: insets.top + moderateScale(8),
                paddingBottom: bottomInset,
              },
            ]
      }
      contentInsetAdjustmentBehavior={USE_GLASS ? 'automatic' : 'never'}
      showsVerticalScrollIndicator={false}>
      <SurpriseButton />
      <View style={styles.gap}>
        {ForkTop ? <ForkTop /> : <BayaanNowHero />}
      </View>
      <View style={styles.gap}>
        <HomeDoors showAdhkar={adhkar} besideHero={!ForkTop} />
      </View>
      {enabled.has('continue-listening') ? <ContinueListening /> : null}
      {enabled.has('favorites') ? <YourReciters /> : null}
      <AyahOfTheDay />
      {adhkar ? <AdhkarShelf /> : null}
      {enabled.has('hifz') ? <HifzHomeRow style={styles.hifz} /> : null}
      <FindAVoice enabled={enabled} />
      {enabled.has('playlists') ? <PlaylistsShelf /> : null}
      <View style={styles.end} />
    </ScrollView>
  );
}

const styles = StyleSheet.create({
  container: {
    flex: 1,
  },
  content: {
    paddingTop: moderateScale(8),
  },
  gap: {
    marginTop: moderateScale(23),
  },
  hifz: {
    marginTop: SECTION_TOP,
    marginBottom: 0,
  },
  end: {
    height: moderateScale(36),
  },
});
