// @ai Qariah — the reader's loading state: a spinner, then words.
//
// On a slow phone the reader can wait for the Mushaf data for about 12 s:
// the first open in Lite mode on a Samsung A10s, or a full-mode phone that
// restores the reader at launch (planning/lite-mode-design.md, section 7c).
// A spinner alone looks stuck, so a line of text comes after 1.5 s, and a
// second line after 5 s. Used by app/mushaf.tsx and app/quran/[surah].tsx.
import React, {useEffect, useState} from 'react';
import {ActivityIndicator, StyleSheet, Text} from 'react-native';
import {useTranslation} from 'react-i18next';
import {moderateScale} from 'react-native-size-matters';

const TITLE_AFTER_MS = 1500;
const SLOW_AFTER_MS = 5000;

export function QariahMushafLoading({color}: {color: string}) {
  const {t} = useTranslation('qariah');
  const [stage, setStage] = useState(0);
  useEffect(() => {
    const title = setTimeout(() => setStage(1), TITLE_AFTER_MS);
    const slow = setTimeout(() => setStage(2), SLOW_AFTER_MS);
    return () => {
      clearTimeout(title);
      clearTimeout(slow);
    };
  }, []);
  return (
    <>
      <ActivityIndicator size="large" color={color} />
      {stage >= 1 && (
        <Text
          style={[styles.title, {color}]}
          accessibilityLiveRegion="polite"
          testID="mushaf-loading-title">
          {t('mushafLoading.title')}
        </Text>
      )}
      {stage >= 2 && (
        <Text style={[styles.slow, {color}]} testID="mushaf-loading-slow">
          {t('mushafLoading.slow')}
        </Text>
      )}
    </>
  );
}

const styles = StyleSheet.create({
  title: {
    marginTop: moderateScale(16),
    fontSize: moderateScale(16),
    fontWeight: '600',
    textAlign: 'center',
  },
  slow: {
    marginTop: moderateScale(6),
    marginHorizontal: moderateScale(32),
    fontSize: moderateScale(14),
    opacity: 0.7,
    textAlign: 'center',
  },
});
