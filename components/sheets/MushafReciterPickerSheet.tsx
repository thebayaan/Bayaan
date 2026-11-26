// @ai-generated
import React, {useCallback, useEffect, useMemo} from 'react';
import {SheetProps, SheetManager} from 'react-native-actions-sheet';
import {useTranslation} from 'react-i18next';
import {useMushafPlayerStore} from '@/store/mushafPlayerStore';
import {getReciterDisplayName} from '@/i18n/format';
import {getDisplayLabelFromName} from '@/services/rewayah/RewayahIdentity';
import {
  ReciterPickerSheet,
  type ReciterPickerItem,
} from '@/components/reciter-picker/ReciterPickerSheet';
import {getStyleLabel} from './sheetLabels';
import {timestampFetchService} from '@/services/timestamps/TimestampFetchService';

/**
 * Single-select reciter picker for Mushaf playback. Lists only rewayat that
 * have verse timestamps, one row per rewayah, and resolves the chosen
 * AvailableReciter through SheetManager.show's return value. With a `surah`,
 * it lists only the rewayat whose timings cover that surah: a rewayah timed
 * for some surahs only (A'tii Qah Suhaimi has no Al-Kahf timings) would
 * otherwise fail with "Timestamps unavailable" when Play is pressed.
 */
export const MushafReciterPickerSheet = (
  props: SheetProps<'mushaf-reciter-picker'>,
) => {
  const {t} = useTranslation('sheets');
  const availableReciters = useMushafPlayerStore(s => s.availableReciters);
  const selectedRewayatId = props.payload?.selectedRewayatId ?? null;
  const surah = props.payload?.surah;

  useEffect(() => {
    if (availableReciters.length === 0) {
      useMushafPlayerStore.getState().computeAvailableReciters();
    }
  }, [availableReciters.length]);

  const items = useMemo<ReciterPickerItem[]>(
    () =>
      availableReciters
        .filter(
          reciter =>
            !surah || timestampFetchService.hasSurah(reciter.rewayatId, surah),
        )
        .map(reciter => ({
          id: reciter.rewayatId,
          name: getReciterDisplayName({
            id: reciter.reciterId,
            name: reciter.reciterName,
          }),
          imageUrl: reciter.imageUrl,
          subtitle: [
            getDisplayLabelFromName(reciter.rewayahName),
            getStyleLabel(reciter.style),
          ]
            .filter(Boolean)
            .join(' · '),
          searchTerms: [
            reciter.reciterName,
            getReciterDisplayName(
              {id: reciter.reciterId, name: reciter.reciterName},
              'ar',
            ),
            reciter.rewayahName,
          ],
        })),
    [availableReciters, surah],
  );

  const selectedIds = useMemo(
    () => new Set(selectedRewayatId ? [selectedRewayatId] : []),
    [selectedRewayatId],
  );

  const handleSelect = useCallback(
    (item: ReciterPickerItem) => {
      const reciter = availableReciters.find(r => r.rewayatId === item.id);
      SheetManager.hide('mushaf-reciter-picker', {payload: reciter});
    },
    [availableReciters],
  );

  return (
    <ReciterPickerSheet
      sheetId={props.sheetId}
      title={t('selectReciter.title')}
      subtitle={t('mushafPlayer.reciterPickerSubtitle')}
      items={items}
      selectedIds={selectedIds}
      onSelect={handleSelect}
    />
  );
};
