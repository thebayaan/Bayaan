// @ai-generated
/**
 * RFC-024 composable filter bar, suggestion rows ("Rewaya: Warsh — Add as a
 * filter"), hidden-kinds notice, and filter picker modal (multi-select OR
 * inside one filter, AND across filters, instant apply, "Done" closes).
 */
import React, {useMemo, useState} from 'react';
import {
  Modal,
  Pressable,
  ScrollView,
  StyleSheet,
  Text,
  View,
} from 'react-native';
import {Feather} from '@expo/vector-icons';
import Color from 'color';
import {useTranslation} from 'react-i18next';
import {useTheme} from '@/hooks/useTheme';
import {moderateScale, ScaledSheet} from '@/utils/scale';
import type {Theme} from '@/utils/themeUtils';
import {localizeDigits} from '@/i18n/format';
import {
  visibleFiltersForSheet,
  type FilterId,
  type FilterRegistry,
  type FilterSuggestion,
  type FilterValue,
  type HiddenKindInfo,
  type SearchContext,
  type SearchQuery,
} from '@/utils/search/unified';

export interface SearchFilterBarProps {
  query: SearchQuery;
  registry: FilterRegistry;
  ctx: SearchContext;
  suggestions?: readonly FilterSuggestion[];
  hiddenKinds?: readonly HiddenKindInfo[];
  onToggleFilter: (filterId: FilterId, value: string) => void;
  onRemoveFilter: (filterId: FilterId, value: string) => void;
  onAcceptSuggestion?: (suggestion: FilterSuggestion) => void;
  onClearFilters?: () => void;
  showAddFilterButton?: boolean;
}

export const SearchFilterBar: React.FC<SearchFilterBarProps> = ({
  query,
  registry,
  ctx,
  suggestions = [],
  hiddenKinds = [],
  onToggleFilter,
  onRemoveFilter,
  onAcceptSuggestion,
  onClearFilters,
  showAddFilterButton = true,
}) => {
  const {theme} = useTheme();
  const {t} = useTranslation(['home', 'common']);
  const styles = useMemo(() => createStyles(theme), [theme]);
  const [sheetOpen, setSheetOpen] = useState(false);

  const translateKey = (key: string, fallback: string) =>
    t(key as never, {defaultValue: fallback}) as string;

  const resolveValueLabel = (val: FilterValue): string =>
    val.labelKey
      ? translateKey(val.labelKey, val.label ?? val.id)
      : (val.label ?? val.id);

  // Build removable chips for every active filter value.
  const activeChips = useMemo(() => {
    const list: Array<{
      key: string;
      filterId: FilterId;
      value: string;
      label: string;
    }> = [];
    for (const [filterId, values] of Object.entries(query.filters)) {
      if (!values || values.length === 0) continue;
      const def = registry.byId.get(filterId);
      const filterTitle = def ? translateKey(def.labelKey, filterId) : filterId;
      const allVals = def ? def.values(ctx) : [];
      for (const val of values) {
        if (def?.flag) {
          list.push({
            key: `${filterId}:${val}`,
            filterId,
            value: val,
            label: filterTitle,
          });
        } else {
          const found = allVals.find(v => v.id === val);
          const valueLabel = found ? resolveValueLabel(found) : val;
          list.push({
            key: `${filterId}:${val}`,
            filterId,
            value: val,
            label: `${filterTitle}: ${valueLabel}`,
          });
        }
      }
    }
    return list;
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [query.filters, registry, ctx, t]);

  const sheetFilters = useMemo(
    () => (sheetOpen ? visibleFiltersForSheet(query, registry, ctx) : []),
    [sheetOpen, query, registry, ctx],
  );

  const hiddenNotice = useMemo(() => {
    if (hiddenKinds.length === 0) return null;
    const kindLabels = hiddenKinds.map(info => {
      switch (info.kind) {
        case 'surah':
          return t('common:terms.surahs');
        case 'reciter':
          return t('common:terms.reciters');
        case 'ayah':
          return t('common:terms.ayahs');
        case 'collection':
          return t('home:search.sections.collections');
        case 'recitation':
          return t('home:search.sections.recitations');
      }
    });
    const filterIds = [...new Set(hiddenKinds.flatMap(h => h.byFilterIds))];
    const filterNames = filterIds.map(id => {
      const def = registry.byId.get(id);
      return def ? translateKey(def.labelKey, id) : id;
    });
    return t('home:search.filter.hiddenBy', {
      kinds: kindLabels.join(', '),
      filters: filterNames.join(', '),
    });
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [hiddenKinds, registry, t]);

  return (
    <View style={styles.root}>
      {activeChips.length > 0 || showAddFilterButton ? (
        <ScrollView
          horizontal
          showsHorizontalScrollIndicator={false}
          keyboardShouldPersistTaps="handled"
          contentContainerStyle={styles.chipsRow}>
          {activeChips.map(chip => (
            <Pressable
              key={chip.key}
              onPress={() => onRemoveFilter(chip.filterId, chip.value)}
              accessibilityRole="button"
              accessibilityLabel={`${chip.label}, ${t(
                'common:actions.remove',
              )}`}
              style={[styles.chip, styles.chipActive]}>
              <Text style={styles.chipActiveText} numberOfLines={1}>
                {chip.label}
              </Text>
              <Feather
                name="x"
                size={moderateScale(13)}
                color={theme.colors.background}
              />
            </Pressable>
          ))}
          {showAddFilterButton ? (
            <Pressable
              onPress={() => setSheetOpen(true)}
              accessibilityRole="button"
              style={styles.chip}>
              <Feather
                name="sliders"
                size={moderateScale(13)}
                color={theme.colors.text}
              />
              <Text style={styles.chipText}>
                {t('home:search.filter.addFilter')}
              </Text>
            </Pressable>
          ) : null}
        </ScrollView>
      ) : null}

      {suggestions.length > 0 && onAcceptSuggestion ? (
        <View style={styles.suggestionsWrap}>
          {suggestions.map(s => (
            <Pressable
              key={`${s.filterId}:${s.value.id}`}
              onPress={() => onAcceptSuggestion(s)}
              accessibilityRole="button"
              style={({pressed}) => [
                styles.suggestionRow,
                pressed && {opacity: 0.7},
              ]}>
              <Feather
                name="filter"
                size={moderateScale(14)}
                color={theme.colors.textSecondary}
              />
              <Text style={styles.suggestionText} numberOfLines={1}>
                {translateKey(s.filterLabelKey, s.filterId)}:{' '}
                {resolveValueLabel(s.value)}
              </Text>
              <Text style={styles.suggestionCta}>
                {t('home:search.filter.addAsFilter')}
              </Text>
            </Pressable>
          ))}
        </View>
      ) : null}

      {hiddenNotice ? (
        <Text style={styles.hiddenNotice}>{hiddenNotice}</Text>
      ) : null}

      <Modal
        visible={sheetOpen}
        animationType="slide"
        presentationStyle="pageSheet"
        onRequestClose={() => setSheetOpen(false)}>
        <View style={styles.modalRoot}>
          <View style={styles.modalHeader}>
            {activeChips.length > 0 && onClearFilters ? (
              <Pressable onPress={onClearFilters} hitSlop={8}>
                <Text style={styles.modalClear}>
                  {t('common:actions.clear')}
                </Text>
              </Pressable>
            ) : (
              <View style={styles.modalSideSpacer} />
            )}
            <Text style={styles.modalTitle}>
              {t('home:search.filter.title')}
            </Text>
            <Pressable onPress={() => setSheetOpen(false)} hitSlop={8}>
              <Text style={styles.modalDone}>{t('common:actions.done')}</Text>
            </Pressable>
          </View>
          <ScrollView
            contentContainerStyle={styles.modalContent}
            showsVerticalScrollIndicator={false}>
            {sheetFilters.map(({filter, values}) => {
              const selected = new Set(query.filters[filter.id] ?? []);
              return (
                <View key={filter.id} style={styles.filterGroup}>
                  <Text style={styles.filterGroupTitle}>
                    {translateKey(filter.labelKey, filter.id)}
                  </Text>
                  <View style={styles.valueWrap}>
                    {values.map(val => {
                      const on = selected.has(val.id);
                      return (
                        <Pressable
                          key={val.id}
                          onPress={() => onToggleFilter(filter.id, val.id)}
                          accessibilityRole="button"
                          accessibilityState={{selected: on}}
                          style={[styles.chip, on && styles.chipActive]}>
                          <Text
                            style={[
                              styles.chipText,
                              on && styles.chipActiveText,
                            ]}>
                            {resolveValueLabel(val)}
                          </Text>
                          <Text
                            style={[
                              styles.chipCount,
                              on && styles.chipActiveText,
                            ]}>
                            {localizeDigits(val.count)}
                          </Text>
                        </Pressable>
                      );
                    })}
                  </View>
                </View>
              );
            })}
          </ScrollView>
        </View>
      </Modal>
    </View>
  );
};

const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    root: {
      gap: '8@ms',
    },
    chipsRow: {
      flexDirection: 'row',
      alignItems: 'center',
      gap: '6@ms',
      paddingHorizontal: '16@ms',
    },
    chip: {
      flexDirection: 'row',
      alignItems: 'center',
      gap: '5@ms',
      paddingHorizontal: '11@ms',
      paddingVertical: '6@ms',
      borderRadius: '999@ms',
      backgroundColor: Color(theme.colors.text).alpha(0.06).string(),
    },
    chipActive: {
      backgroundColor: theme.colors.text,
    },
    chipText: {
      fontFamily: theme.fonts?.semiBold ?? 'Manrope-SemiBold',
      fontSize: '12.5@ms',
      color: theme.colors.text,
    },
    chipActiveText: {
      fontFamily: theme.fonts?.semiBold ?? 'Manrope-SemiBold',
      fontSize: '12.5@ms',
      color: theme.colors.background,
    },
    chipCount: {
      fontFamily: theme.fonts?.medium ?? 'Manrope-Medium',
      fontSize: '11.5@ms',
      color: theme.colors.textSecondary,
    },
    suggestionsWrap: {
      paddingHorizontal: '16@ms',
      gap: '6@ms',
    },
    suggestionRow: {
      flexDirection: 'row',
      alignItems: 'center',
      gap: '8@ms',
      paddingHorizontal: '12@ms',
      paddingVertical: '10@ms',
      borderRadius: '12@ms',
      backgroundColor: Color(theme.colors.text).alpha(0.05).string(),
    },
    suggestionText: {
      flex: 1,
      fontFamily: theme.fonts?.semiBold ?? 'Manrope-SemiBold',
      fontSize: '13.5@ms',
      color: theme.colors.text,
    },
    suggestionCta: {
      fontFamily: theme.fonts?.semiBold ?? 'Manrope-SemiBold',
      fontSize: '12.5@ms',
      color: theme.colors.textSecondary,
    },
    hiddenNotice: {
      paddingHorizontal: '16@ms',
      fontFamily: theme.fonts?.regular ?? 'Manrope-Regular',
      fontSize: '12@ms',
      color: theme.colors.textSecondary,
    },
    modalRoot: {
      flex: 1,
      backgroundColor: theme.colors.background,
    },
    modalHeader: {
      flexDirection: 'row',
      alignItems: 'center',
      justifyContent: 'space-between',
      paddingHorizontal: '16@ms',
      paddingVertical: '14@ms',
      borderBottomWidth: StyleSheet.hairlineWidth,
      borderBottomColor: Color(theme.colors.text).alpha(0.1).string(),
    },
    modalSideSpacer: {
      width: '48@ms',
    },
    modalTitle: {
      fontFamily: theme.fonts?.bold ?? 'Manrope-Bold',
      fontSize: '16@ms',
      color: theme.colors.text,
    },
    modalClear: {
      fontFamily: theme.fonts?.medium ?? 'Manrope-Medium',
      fontSize: '14@ms',
      color: theme.colors.textSecondary,
    },
    modalDone: {
      fontFamily: theme.fonts?.bold ?? 'Manrope-Bold',
      fontSize: '15@ms',
      color: theme.colors.text,
    },
    modalContent: {
      padding: '16@ms',
      gap: '20@ms',
      paddingBottom: '40@ms',
    },
    filterGroup: {
      gap: '10@ms',
    },
    filterGroupTitle: {
      fontFamily: theme.fonts?.bold ?? 'Manrope-Bold',
      fontSize: '13.5@ms',
      color: theme.colors.textSecondary,
    },
    valueWrap: {
      flexDirection: 'row',
      flexWrap: 'wrap',
      gap: '8@ms',
    },
  });
