// app/quran/[surah].tsx
import React from 'react';
import {useLocalSearchParams} from 'expo-router';
// @ai-start
import {ReaderLinkRedirect} from '@/components/mushaf/ReaderLinkRedirect';
// @ai-end

// Canonical /quran/{surah}?ayah=N URL (widgets, App Links). Hands off to the
// reader, which waits for the mushaf data and opens the ayah's page. @ai
export default function QuranSurahLink(): React.ReactElement {
  const {surah, ayah} = useLocalSearchParams<{surah: string; ayah?: string}>();
  const params = ayah ? {surah, ayah} : {surah};
  // @ai Qariah (#282): to the open reader, if there is one (not a second).
  return <ReaderLinkRedirect params={params} />;
}
