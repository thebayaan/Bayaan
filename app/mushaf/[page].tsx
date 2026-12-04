// app/mushaf/[page].tsx
import React from 'react';
import {useLocalSearchParams} from 'expo-router';
import {ReaderLinkRedirect} from '@/components/mushaf/ReaderLinkRedirect'; // @ai

// Canonical /mushaf/{page} URL (widgets, App Links). Hands off to the reader:
// the open one, if there is one (not a second). @ai
export default function MushafPageLink(): React.ReactElement {
  // @ai-start
  // A page of IndoPak's own pages comes with ?edition=indopak; with no
  // edition the page is a Madani page, handed off as it always was.
  const {page, edition} = useLocalSearchParams<{
    page: string;
    edition?: string;
  }>();
  return <ReaderLinkRedirect params={edition ? {page, edition} : {page}} />;
  // @ai-end
}
