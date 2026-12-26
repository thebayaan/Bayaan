// @ai-generated
import {useCallback} from 'react';
import {useFocusEffect, useRouter} from 'expo-router';
import {openWhichAyah} from '@/services/recitation/identify/openWhichAyah';

/**
 * bayaan://which-ayah: leaves the link route for wherever the reader was (or
 * Home on a cold start) and opens Which ayah? over it.
 */
export default function WhichAyahLink(): null {
  const router = useRouter();
  useFocusEffect(
    useCallback(() => {
      if (router.canGoBack()) router.back();
      else router.replace('/');
      void openWhichAyah();
    }, [router]),
  );
  return null;
}
