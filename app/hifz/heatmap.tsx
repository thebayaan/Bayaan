// @ai-generated
import React, {useMemo} from 'react';
import {Pressable, Text, View} from 'react-native';
import {useRouter} from 'expo-router';
import Color from 'color';
import {useTranslation} from 'react-i18next';
import {HifzCard, HifzPage, hifzStyles} from '@/components/hifz/HifzUi';
import {useHifzOverview} from '@/hooks/useHifzOverview';
import {useTheme} from '@/hooks/useTheme';
import {localizeDigits} from '@/i18n/format';
import {openPageFromMemory} from '@/services/hifz/openPage';
import {quranIndex} from '@/services/hifz/quranIndex';
import {
  PAGE_COUNT,
  isMemorizedPage,
  type PageLevel,
} from '@/services/hifz/types';
import {useHifzStore} from '@/store/hifzStore';
import {ScaledSheet, moderateScale} from '@/utils/scale';
import {getJuzForPage} from '@/utils/quranPages';

// Every page of the Mushaf by juz, shaded by how well it is held. One
// neutral tint in four strengths: nothing red, nothing that reads as a grade.

type Cell = PageLevel | 'notMemorised';

const LEVEL_ALPHA: Record<Cell, number> = {
  notMemorised: 0,
  unseen: 0.1,
  weak: 0.3,
  fair: 0.55,
  strong: 0.9,
};

const LEGEND: readonly Cell[] = [
  'notMemorised',
  'unseen',
  'weak',
  'fair',
  'strong',
];

export default function HifzHeatmapScreen(): React.JSX.Element {
  const {theme} = useTheme();
  const styles = hifzStyles(theme);
  const own = createStyles();
  const {t} = useTranslation('home');
  const router = useRouter();
  const profile = useHifzStore(s => s.profile);
  const {states} = useHifzOverview();

  const juzs = useMemo(() => {
    const index = quranIndex();
    const groups: {juz: number; pages: {page: number; cell: Cell}[]}[] = [];
    for (let page = 1; page <= PAGE_COUNT; page++) {
      const juz = getJuzForPage(page);
      if (groups.length < juz) groups.push({juz, pages: []});
      const state = states.get(page);
      const cell: Cell = state
        ? state.level
        : isMemorizedPage(profile, page, index)
          ? 'unseen'
          : 'notMemorised';
      groups[juz - 1].pages.push({page, cell});
    }
    return groups;
  }, [profile, states]);

  const fill = (cell: Cell) =>
    Color(theme.colors.text).alpha(LEVEL_ALPHA[cell]).toString();
  const border = Color(theme.colors.text).alpha(0.12).toString();

  return (
    <HifzPage>
      <Text style={styles.body}>{t('hifz.heatmap.intro')}</Text>
      <View style={own.legend}>
        {LEGEND.map(cell => (
          <View key={cell} style={own.legendItem}>
            <View
              style={[
                own.cell,
                {backgroundColor: fill(cell), borderColor: border},
              ]}
            />
            <Text style={styles.rowValue}>{t(`hifz.levels.${cell}`)}</Text>
          </View>
        ))}
      </View>
      {juzs.map(({juz, pages}) => (
        <HifzCard
          key={juz}
          title={t('hifz.heatmap.juz', {juz: localizeDigits(juz)})}>
          <View style={own.grid}>
            {pages.map(({page, cell}) => (
              <Pressable
                key={page}
                onPress={() => openPageFromMemory(router, page)}
                accessibilityRole="button"
                accessibilityLabel={t('hifz.heatmap.cellLabel', {
                  page: localizeDigits(page),
                  level: t(`hifz.levels.${cell}`),
                })}
                style={[
                  own.cell,
                  {backgroundColor: fill(cell), borderColor: border},
                ]}
              />
            ))}
          </View>
        </HifzCard>
      ))}
    </HifzPage>
  );
}

const createStyles = () =>
  ScaledSheet.create({
    legend: {
      flexDirection: 'row',
      flexWrap: 'wrap',
      gap: moderateScale(12),
    },
    legendItem: {
      flexDirection: 'row',
      alignItems: 'center',
      gap: moderateScale(6),
    },
    grid: {
      flexDirection: 'row',
      flexWrap: 'wrap',
      gap: moderateScale(5),
    },
    cell: {
      width: moderateScale(22),
      height: moderateScale(22),
      borderRadius: moderateScale(5),
      borderWidth: 1,
    },
  });
