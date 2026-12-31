import React, {useLayoutEffect} from 'react';
import {useRouter, useLocalSearchParams, useNavigation} from 'expo-router';
// @ai-start
import {useTranslation} from 'react-i18next';
// @ai-end
import {useTheme} from '@/hooks/useTheme';
import {USE_GLASS} from '@/hooks/useGlassProps';
import BrowseReciters from '@/components/browse/BrowseReciters';
import {useResponsive} from '@/hooks/useResponsive'; // @ai
import {SURAHS} from '@/data/surahData';
// @ai-start
import {getSurahDisplayName} from '@/i18n/format';
import {isRewayahId, type RewayahId} from '@/services/rewayah/RewayahIdentity';
import {queryFromParams} from '@/utils/search/unified/query';
// @ai-end

// @ai-start
export default function BrowseScreen() {
  const router = useRouter();
  const navigation = useNavigation();
  const {theme} = useTheme();
  const {t} = useTranslation('home');
  const {isTablet} = useResponsive(); // @ai
  const params = useLocalSearchParams<{
    surahId?: string;
    teacher?: string;
    student?: string;
    rewayatName?: string;
    rewaya?: string;
    hasPhoto?: string;
    view?: string;
    collection?: string;
  }>();

  const parsedQuery = queryFromParams(params);
  const parsedSurahId = parsedQuery.filters.surah?.[0]
    ? parseInt(parsedQuery.filters.surah[0], 10)
    : undefined;
  const surah = parsedSurahId ? SURAHS[parsedSurahId - 1] : undefined;
  const favoritesOnly = parsedQuery.filters.favourite?.includes('on') ?? false;
  const initialCollection = parsedQuery.filters.collection?.[0];
  const rawRewaya = parsedQuery.filters.rewaya?.[0];
  const initialRewayah: RewayahId | null =
    rawRewaya && isRewayahId(rawRewaya) ? rawRewaya : null;

  const handleBack = () => {
    router.back();
  };

  // Get title based on context. On iPad a tap on a card plays the surah,
  // so the title says so: "Choose a reciter · Ya-Sin".
  // A surahId that is not 1–114 (a bad link) has no surah to name; opens
  // the plain list instead.
  const title = params.rewayatName
    ? params.rewayatName
    : surah
      ? isTablet
        ? t('browse.chooseReciterForSurah', {
            surah: getSurahDisplayName(surah),
          })
        : getSurahDisplayName(surah)
      : t('browse.browseAll');

  // Set native header title on iOS
  useLayoutEffect(() => {
    if (USE_GLASS) {
      navigation.setOptions({headerTitle: title});
    }
  }, [navigation, title]);

  return (
    <BrowseReciters
      theme={theme}
      onBack={handleBack}
      surahId={surah?.id}
      title={title}
      initialTeacher={params.teacher}
      initialStudent={params.student}
      initialRewayah={initialRewayah}
      initialHasPhoto={parsedQuery.filters.hasPhoto?.includes('on') ?? false}
      initialFavoritesOnly={favoritesOnly}
      initialCollection={initialCollection}
    />
  );
}
// @ai-end
