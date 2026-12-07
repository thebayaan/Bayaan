// @ai-generated
import React, {useEffect, useMemo, useRef, useState} from 'react';
import {Pressable, ScrollView, Text, View} from 'react-native';
import {Feather} from '@expo/vector-icons';
import Color from 'color';
import {useTranslation} from 'react-i18next';
import {useTheme} from '@/hooks/useTheme';
import {moderateScale, ScaledSheet} from '@/utils/scale';
import {flipX} from '@/utils/rtl';
import type {Theme} from '@/utils/themeUtils';
import type {Surah} from '@/data/surahData';
import type {Reciter} from '@/data/reciterData';
import type {CatalogSearchResult} from '@/utils/search/catalog';
import {
  getReciterDisplayName,
  getSurahDisplayName,
  localizeDigits,
} from '@/i18n/format';
import {getSuperCategoryDisplayTitle} from '@/utils/adhkarUtils';
import {SurahCover} from '@/components/collection/CollectionArt';
import {ReciterImage} from '@/components/ReciterImage';
import {
  PANEL_ART_GAP,
  PANEL_ART_RADIUS,
  PANEL_ART_SIZE,
  PANEL_MARGIN,
  PANEL_RADIUS,
  PANEL_ROW_PADDING,
  PANEL_ROW_VERTICAL,
  PanelRow,
  usePanelColor,
} from '@/components/collection/CollectionPanel';
import {CollectionEmptyPanel} from '@/components/collection/CollectionEmptyState';
import {
  GROUPED_HEADER_GAP,
  GROUPED_SECTION_GAP,
  groupedHeaderStyle,
} from '@/components/settings/SettingsList';
import {SearchScopePills} from '@/components/search/SearchScopePills';
import {
  QuranResultRowView,
  type QuranResultRowViewProps,
} from '@/components/search/quran/QuranResultRowView';
import type {QuranResultRow} from '@/components/search/quran/quranResultRows';
import {LoadingIndicator} from '@/components/LoadingIndicator';
import type {AdhkarHit, UploadHit} from '@/hooks/useAppWideSearch';
import {uploadTitle} from '@/hooks/useAppWideSearch';
import type {VerseReference} from '@/utils/search/verseReference';
import {SURAHS} from '@/data/surahData';
import {normalizeSearchText} from '@/utils/search/normalize';
import {dhikrTitle} from '@/utils/search/dhikrTitle';

export type SearchScopeId =
  | 'all'
  | 'surahs'
  | 'reciters'
  | 'ayahs'
  | 'adhkar'
  | 'uploads';

/** Rows a group shows under All before its "See all" row. */
const PER_GROUP = 4;
/** Ayah rows shown under All. */
const AYAHS_UNDER_ALL = 3;

/** Adhkar art: the Downloads green, as the adhkar tile on the tab. */
export const ADHKAR_COLOR = '#10AC84';
/** Uploads art: the Collection Uploads violet. */
export const UPLOADS_COLOR = '#8B5CF6';

interface Props {
  query: string;
  catalogue: CatalogSearchResult[];
  quranRows: QuranResultRow[];
  quranRowAction: Omit<QuranResultRowViewProps, 'row'>;
  /** The rows are a root's words: they are the whole answer. */
  rootRows: boolean;
  adhkar: AdhkarHit[];
  uploads: UploadHit[];
  verseRef: VerseReference | null;
  /** Results for what is typed are still coming. */
  pending: boolean;
  /** The query reads as Arabic Quran text (for the no-results hint). */
  quranQuery: boolean;
  onResultPress: (result: CatalogSearchResult) => void;
  onSurahLongPress: (result: CatalogSearchResult) => void;
  onGoTo: (ref: VerseReference) => void;
  onAdhkarPress: (hit: AdhkarHit) => void;
  onUploadPress: (hit: UploadHit) => void;
  onRecite: () => void;
  onScrollBeginDrag?: () => void;
  bottomPadding: number;
}

/**
 * The Search tab's results on a phone: the scope pills, then a row of
 * cards for the best matches (Mosaic), then one inset panel per kind of
 * result (surahs, reciters, ayahs, adhkar and duas, uploads), each with a
 * "See all" that picks its pill. A typed verse reference ("2:255") leads
 * with a Go to row.
 */
export function SearchResultsPhone(props: Props) {
  const {
    query,
    catalogue,
    quranRows,
    quranRowAction,
    rootRows,
    adhkar,
    uploads,
    verseRef,
    pending,
  } = props;
  const {theme} = useTheme();
  const {t, i18n} = useTranslation(['home', 'common', 'reader']);
  const styles = useMemo(() => createStyles(theme), [theme]);
  const panel = usePanelColor();
  const [scope, setScope] = useState<SearchScopeId>('all');
  // A new query starts its results at the top, where the best matches are.
  const scrollRef = useRef<React.ComponentRef<typeof ScrollView>>(null);
  const lastQuery = useRef(query);
  useEffect(() => {
    if (lastQuery.current === query) return;
    lastQuery.current = query;
    scrollRef.current?.scrollTo({y: 0, animated: false});
    setScope('all');
  }, [query]);

  const surahs = useMemo(
    () => catalogue.filter(r => r.type === 'surah'),
    [catalogue],
  );
  const reciters = useMemo(
    () => catalogue.filter(r => r.type === 'reciter'),
    [catalogue],
  );
  const verseRows = quranRows.filter(r => r.type === 'quran-verse');
  const quranHeader = quranRows.find(
    r => r.type === 'quran-header' || r.type === 'quran-root-header',
  );
  const ayahCount =
    quranHeader?.type === 'quran-header'
      ? quranHeader.ayahCount
      : verseRows.length;

  const scopes = [
    {id: 'all' as const, label: t('search.all')},
    {
      id: 'surahs' as const,
      label: t('common:terms.surahs'),
      count: surahs.length,
    },
    {
      id: 'reciters' as const,
      label: t('common:terms.reciters'),
      count: reciters.length,
    },
    {id: 'ayahs' as const, label: t('common:terms.ayahs'), count: ayahCount},
    {
      id: 'adhkar' as const,
      label: t('common:terms.adhkar'),
      count: adhkar.length,
    },
    {
      id: 'uploads' as const,
      label: t('common:terms.uploads'),
      count: uploads.length,
    },
  ];

  const all = scope === 'all';
  // Under All the three best catalogue matches lead as cards; the panels
  // below list the rest.
  // A collection of adhkar named by the query ("Morning", "الصباح") leads
  // over catalogue matches whose names don't contain it (a fuzzy reciter
  // name, a surah matched by its meaning).
  const q = normalizeSearchText(query);
  const named = (r: CatalogSearchResult) => {
    const names =
      r.type === 'surah'
        ? [
            (r.item as Surah).name,
            (r.item as Surah).name_arabic,
            getSurahDisplayName(r.item as Surah),
          ]
        : [(r.item as Reciter).name, getReciterDisplayName(r.item as Reciter)];
    return names.some(n => !!n && normalizeSearchText(n).includes(q));
  };
  const leadAdhkar =
    all && q && !(catalogue[0] && named(catalogue[0]))
      ? adhkar.find(h => h.kind === 'collection')
      : undefined;
  const top = all ? catalogue.slice(0, leadAdhkar ? 2 : 3) : [];
  const inTop = (r: CatalogSearchResult) => top.includes(r);
  const shownSurahs = surahs.filter(r => !inTop(r));
  const shownReciters = reciters.filter(r => !inTop(r));

  const nothing =
    !pending &&
    !verseRef &&
    catalogue.length === 0 &&
    verseRows.length === 0 &&
    !rootRows &&
    adhkar.length === 0 &&
    uploads.length === 0;

  const chevron = (
    <Feather
      name="chevron-right"
      size={moderateScale(18)}
      color={Color(theme.colors.text).alpha(0.35).string()}
      style={flipX}
    />
  );

  const row = (
    key: string,
    first: boolean,
    last: boolean,
    art: React.ReactNode,
    title: string,
    subtitle: string | undefined,
    onPress: () => void,
    onLongPress?: () => void,
    titleTestID?: string,
  ) => (
    <PanelRow key={key} first={first} last={last}>
      <Pressable
        onPress={onPress}
        onLongPress={onLongPress}
        accessibilityRole="button"
        accessibilityLabel={subtitle ? `${title}, ${subtitle}` : title}
        style={styles.row}>
        {art}
        <View style={styles.rowText}>
          <Text style={styles.title} numberOfLines={1} testID={titleTestID}>
            {title}
          </Text>
          {subtitle ? (
            <Text style={styles.subtitle} numberOfLines={1}>
              {subtitle}
            </Text>
          ) : null}
        </View>
        {chevron}
      </Pressable>
    </PanelRow>
  );

  const seeAllRow = (id: SearchScopeId, total: number) => (
    <PanelRow key={`${id}-all`} first={false} last>
      <Pressable
        onPress={() => setScope(id)}
        accessibilityRole="button"
        style={[styles.row, styles.seeAllRow]}>
        <Text style={styles.seeAll}>
          {t('search.seeAll', {count: total, total: localizeDigits(total)})}
        </Text>
      </Pressable>
    </PanelRow>
  );

  // A group: header, then its rows (PER_GROUP under All, with See all).
  function group<T>(
    id: SearchScopeId,
    label: string,
    items: T[],
    total: number,
    render: (item: T, first: boolean, last: boolean) => React.ReactNode,
  ) {
    if (items.length === 0 || (scope !== 'all' && scope !== id)) return null;
    const rows = all ? items.slice(0, PER_GROUP) : items;
    const more = all && total > rows.length;
    return (
      <View key={id} style={styles.section}>
        <Text style={styles.header} accessibilityRole="header">
          {label}
        </Text>
        <View>
          {rows.map((item, i) =>
            render(item, i === 0, !more && i === rows.length - 1),
          )}
          {more ? seeAllRow(id, total) : null}
        </View>
      </View>
    );
  }

  const surahArt = (surah: Surah) => (
    <SurahCover
      surahId={surah.id}
      size={PANEL_ART_SIZE}
      radius={PANEL_ART_RADIUS}
    />
  );
  const reciterArt = (reciter: Reciter, size = PANEL_ART_SIZE) => (
    <ReciterImage
      imageUrl={reciter.image_url ?? undefined}
      reciterName={reciter.name}
      style={{width: size, height: size, borderRadius: size / 2}}
      profileIconSize={size * 0.4}
    />
  );
  const iconArt = (name: keyof typeof Feather.glyphMap, color: string) => (
    <View style={[styles.iconArt, {backgroundColor: color}]}>
      <Feather name={name} size={moderateScale(20)} color="#fff" />
    </View>
  );
  const surahMeta = (surah: Surah) =>
    t('search.surahMeta', {
      place: t(
        surah.revelation_place.toLowerCase() === 'madinah'
          ? 'search.medinan'
          : 'search.meccan',
      ),
      count: surah.verses_count,
      ayahs: localizeDigits(surah.verses_count),
    });

  const catalogueRow = (
    r: CatalogSearchResult,
    first: boolean,
    last: boolean,
  ) => {
    if (r.type === 'surah') {
      const surah = r.item as Surah;
      return row(
        `s-${surah.id}`,
        first,
        last,
        surahArt(surah),
        getSurahDisplayName(surah),
        surahMeta(surah),
        () => props.onResultPress(r),
        () => props.onSurahLongPress(r),
        'catalog-row',
      );
    }
    const reciter = r.item as Reciter;
    return row(
      `r-${reciter.id}`,
      first,
      last,
      reciterArt(reciter),
      getReciterDisplayName(reciter),
      t('search.reciter'),
      () => props.onResultPress(r),
      undefined,
      'catalog-row',
    );
  };

  const topCard = (r: CatalogSearchResult, big: boolean) => {
    const surah = r.type === 'surah' ? (r.item as Surah) : null;
    const reciter = r.type === 'reciter' ? (r.item as Reciter) : null;
    const name = surah
      ? getSurahDisplayName(surah)
      : getReciterDisplayName(reciter!);
    return (
      <Pressable
        key={`top-${r.type}-${surah?.id ?? reciter?.id}`}
        onPress={() => props.onResultPress(r)}
        onLongPress={surah ? () => props.onSurahLongPress(r) : undefined}
        accessibilityRole="button"
        accessibilityLabel={name}
        style={[
          styles.card,
          {backgroundColor: panel},
          big ? styles.cardBig : styles.cardSmall,
        ]}>
        {big ? (
          <>
            {surah ? (
              <SurahCover
                surahId={surah.id}
                size={TOP_ART}
                radius={PANEL_ART_RADIUS}
              />
            ) : (
              reciterArt(reciter!, TOP_ART)
            )}
            <View>
              <Text style={styles.eyebrow}>{t('search.topResult')}</Text>
              <Text style={styles.title} numberOfLines={1} testID="catalog-row">
                {name}
              </Text>
            </View>
          </>
        ) : (
          <>
            {surah ? (
              <SurahCover
                surahId={surah.id}
                size={SMALL_ART}
                radius={PANEL_ART_RADIUS}
              />
            ) : (
              reciterArt(reciter!, SMALL_ART)
            )}
            <Text
              style={styles.smallTitle}
              numberOfLines={3}
              testID="catalog-row">
              {name}
            </Text>
          </>
        )}
      </Pressable>
    );
  };

  // The leading card for an adhkar collection the query names.
  const adhkarTopCard = (hit: AdhkarHit) => (
    <Pressable
      key={`top-${hit.key}`}
      onPress={() => props.onAdhkarPress(hit)}
      accessibilityRole="button"
      accessibilityLabel={getSuperCategoryDisplayTitle(hit.collection)}
      style={[styles.card, {backgroundColor: panel}, styles.cardBig]}>
      <View
        style={[
          styles.iconArt,
          styles.topIconArt,
          {backgroundColor: ADHKAR_COLOR},
        ]}>
        <Feather name="sun" size={moderateScale(40)} color="#fff" />
      </View>
      <View>
        <Text style={styles.eyebrow}>{t('search.topResult')}</Text>
        <Text style={styles.title} numberOfLines={1}>
          {getSuperCategoryDisplayTitle(hit.collection)}
        </Text>
      </View>
    </Pressable>
  );

  const adhkarRow = (hit: AdhkarHit, first: boolean, last: boolean) => {
    const collection = getSuperCategoryDisplayTitle(hit.collection);
    if (hit.kind === 'collection') {
      return row(
        hit.key,
        first,
        last,
        iconArt('book-open', ADHKAR_COLOR),
        collection,
        t('search.adhkarCollection'),
        () => props.onAdhkarPress(hit),
      );
    }
    const d = hit.dhikr;
    // Arabic in Arabic, else the English meaning; the stored
    // transliteration has source spellings ("aAAoothu") unfit for a title.
    const title = dhikrTitle(d, i18n.language);
    return row(
      hit.key,
      first,
      last,
      iconArt('sun', ADHKAR_COLOR),
      title,
      collection,
      () => props.onAdhkarPress(hit),
    );
  };

  const uploadRow = (hit: UploadHit, first: boolean, last: boolean) => {
    if (hit.kind === 'reciter') {
      return row(
        hit.key,
        first,
        last,
        <View style={[styles.face, {backgroundColor: UPLOADS_COLOR}]}>
          <Feather name="user" size={moderateScale(20)} color="#fff" />
        </View>,
        hit.reciter.name,
        t('search.uploadedReciter', {
          count: hit.count,
          n: localizeDigits(hit.count),
        }),
        () => props.onUploadPress(hit),
      );
    }
    const u = hit.recitation;
    return row(
      hit.key,
      first,
      last,
      u.surahNumber ? (
        <View>
          <SurahCover
            surahId={u.surahNumber}
            size={PANEL_ART_SIZE}
            radius={PANEL_ART_RADIUS}
          />
          <View style={styles.badge}>
            <Feather name="upload" size={moderateScale(10)} color="#fff" />
          </View>
        </View>
      ) : (
        iconArt('upload', UPLOADS_COLOR)
      ),
      uploadTitle(u),
      t('search.uploadedRecitation'),
      () => props.onUploadPress(hit),
    );
  };

  const ayahsSection = () => {
    if (scope !== 'all' && scope !== 'ayahs') return null;
    if (rootRows || scope === 'ayahs') {
      if (quranRows.length === 0) return null;
      return (
        <View key="ayahs" style={styles.quranBlock}>
          {quranRows.map(r => (
            <QuranResultRowView key={r.key} row={r} {...quranRowAction} />
          ))}
        </View>
      );
    }
    if (verseRows.length === 0) {
      // Still searching the Quran text, or its root suggestion.
      const lead = quranRows.filter(
        r => r.type === 'quran-loading' || r.type === 'quran-root-suggestion',
      );
      return lead.length ? (
        <View key="ayahs" style={styles.quranBlock}>
          {lead.map(r => (
            <QuranResultRowView key={r.key} row={r} {...quranRowAction} />
          ))}
        </View>
      ) : null;
    }
    const shown = verseRows.slice(0, AYAHS_UNDER_ALL);
    const lead = quranRows.filter(r => r.type === 'quran-root-suggestion');
    // The Quran header keeps its summary and its Hafs / all-words note.
    return (
      <View key="ayahs" style={styles.quranBlock}>
        {[...(quranHeader ? [quranHeader] : []), ...lead, ...shown].map(r => (
          <QuranResultRowView key={r.key} row={r} {...quranRowAction} />
        ))}
        {ayahCount > shown.length ? (
          <Pressable
            onPress={() => setScope('ayahs')}
            hitSlop={8}
            accessibilityRole="button"
            style={styles.seeAllAyahs}>
            <Text style={styles.headerLink}>
              {t('search.seeAll', {
                count: ayahCount,
                total: localizeDigits(ayahCount),
              })}
            </Text>
          </Pressable>
        ) : null}
      </View>
    );
  };

  // Adhkar & duas comes first when one of its collections leads.
  const shownAdhkar = leadAdhkar
    ? adhkar.filter(h => h !== leadAdhkar)
    : adhkar;
  const adhkarGroup = group(
    'adhkar',
    t('search.adhkarAndDuas'),
    all ? shownAdhkar : adhkar,
    all ? shownAdhkar.length : adhkar.length,
    adhkarRow,
  );

  const ref = verseRef;
  const refLabel = ref
    ? `${localizeDigits(ref.surah)}:${localizeDigits(ref.ayah)}`
    : '';
  const refSurah = ref ? SURAHS[ref.surah - 1] : undefined;

  return (
    <ScrollView
      ref={scrollRef}
      style={styles.flex}
      contentContainerStyle={[
        styles.content,
        {paddingBottom: props.bottomPadding},
      ]}
      keyboardShouldPersistTaps="handled"
      keyboardDismissMode="on-drag"
      showsVerticalScrollIndicator={false}
      onScrollBeginDrag={props.onScrollBeginDrag}>
      <SearchScopePills scopes={scopes} selected={scope} onSelect={setScope} />

      {ref && refSurah && (all || scope === 'ayahs') ? (
        <View style={styles.section}>
          {row(
            'goto',
            true,
            true,
            <View
              style={[styles.iconArt, {backgroundColor: theme.colors.text}]}>
              <Feather
                name="arrow-right"
                size={moderateScale(20)}
                color={theme.colors.background}
                style={flipX}
              />
            </View>,
            t('search.goTo', {ref: refLabel}),
            getSurahDisplayName(refSurah),
            () => props.onGoTo(ref),
          )}
        </View>
      ) : null}

      {leadAdhkar ? (
        <View style={styles.cards}>
          {adhkarTopCard(leadAdhkar)}
          {top.length > 0 ? (
            <View style={styles.cardColumn}>
              {top.map(r => topCard(r, false))}
            </View>
          ) : null}
        </View>
      ) : top.length > 0 ? (
        <View style={styles.cards}>
          {topCard(top[0], true)}
          {top.length > 1 ? (
            <View style={styles.cardColumn}>
              {top.slice(1).map(r => topCard(r, false))}
            </View>
          ) : null}
        </View>
      ) : null}

      {leadAdhkar ? adhkarGroup : null}
      {group(
        'surahs',
        t('common:terms.surahs'),
        all ? shownSurahs : surahs,
        all ? shownSurahs.length : surahs.length,
        (r, f, l) => catalogueRow(r, f, l),
      )}
      {group(
        'reciters',
        t('common:terms.reciters'),
        all ? shownReciters : reciters,
        all ? shownReciters.length : reciters.length,
        (r, f, l) => catalogueRow(r, f, l),
      )}
      {ayahsSection()}
      {leadAdhkar ? null : adhkarGroup}
      {group(
        'uploads',
        t('search.yourUploads'),
        uploads,
        uploads.length,
        uploadRow,
      )}

      {pending && catalogue.length === 0 && verseRows.length === 0 ? (
        <View style={styles.loading}>
          <LoadingIndicator size={24} />
        </View>
      ) : null}

      {nothing ? (
        <CollectionEmptyPanel
          category="playlists"
          heading={t('search.nothingMatches', {query: query.trim()})}
          message={
            props.quranQuery
              ? t('reader:quranSearch.noAyahsHint')
              : t('search.nothingHint')
          }
          link={{label: t('search.tryRecite'), onPress: props.onRecite}}
          style={styles.empty}
        />
      ) : null}
    </ScrollView>
  );
}

const TOP_ART = moderateScale(112);

const SMALL_ART = moderateScale(40);

const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    flex: {flex: 1},
    content: {paddingTop: '8@ms', gap: GROUPED_SECTION_GAP},
    section: {gap: GROUPED_HEADER_GAP},
    header: {
      ...groupedHeaderStyle(theme),
      marginHorizontal: PANEL_MARGIN + PANEL_ROW_PADDING,
    },
    seeAllAyahs: {
      alignSelf: 'flex-start',
      paddingHorizontal: PANEL_MARGIN + PANEL_ROW_PADDING,
      paddingVertical: '8@ms',
    },
    headerLink: {
      fontFamily: theme.fonts.semiBold,
      fontSize: '12@ms',
      color: theme.colors.text,
    },
    row: {
      flexDirection: 'row',
      alignItems: 'center',
      gap: PANEL_ART_GAP,
      paddingHorizontal: PANEL_ROW_PADDING,
      paddingVertical: PANEL_ROW_VERTICAL,
      minHeight: '56@ms',
    },
    seeAllRow: {minHeight: '48@ms'},
    rowText: {flex: 1},
    title: {
      fontFamily: theme.fonts.semiBold,
      fontSize: '15@ms',
      color: theme.colors.text,
      textAlign: 'left',
    },
    subtitle: {
      fontFamily: theme.fonts.medium,
      fontSize: '12@ms',
      color: Color(theme.colors.text).alpha(0.6).string(),
      marginTop: '2@ms',
      textAlign: 'left',
    },
    seeAll: {
      fontFamily: theme.fonts.semiBold,
      fontSize: '14@ms',
      color: Color(theme.colors.text).alpha(0.6).string(),
    },
    iconArt: {
      width: PANEL_ART_SIZE,
      height: PANEL_ART_SIZE,
      borderRadius: PANEL_ART_RADIUS,
      borderCurve: 'continuous',
      alignItems: 'center',
      justifyContent: 'center',
    },
    face: {
      width: PANEL_ART_SIZE,
      height: PANEL_ART_SIZE,
      borderRadius: PANEL_ART_SIZE / 2,
      alignItems: 'center',
      justifyContent: 'center',
    },
    badge: {
      position: 'absolute',
      end: -4,
      bottom: -4,
      width: '20@ms',
      height: '20@ms',
      borderRadius: '10@ms',
      backgroundColor: UPLOADS_COLOR,
      alignItems: 'center',
      justifyContent: 'center',
      borderWidth: 2,
      borderColor: theme.colors.background,
    },
    cards: {
      flexDirection: 'row',
      gap: '10@ms',
      marginHorizontal: PANEL_MARGIN,
    },
    cardColumn: {flex: 1, gap: '10@ms'},
    card: {
      borderRadius: PANEL_RADIUS,
      borderCurve: 'continuous',
      padding: PANEL_ROW_PADDING,
    },
    cardBig: {flex: 1, gap: '10@ms'},
    topIconArt: {
      width: TOP_ART,
      height: TOP_ART,
      borderRadius: PANEL_ART_RADIUS,
    },
    cardSmall: {
      flex: 1,
      flexDirection: 'row',
      alignItems: 'center',
      gap: '10@ms',
    },
    eyebrow: {
      fontFamily: theme.fonts.extraBold,
      fontSize: '10@ms',
      letterSpacing: 0.6,
      color: Color(theme.colors.text).alpha(0.45).string(),
      textTransform: 'uppercase',
      textAlign: 'left',
    },
    smallTitle: {
      flex: 1,
      fontFamily: theme.fonts.semiBold,
      fontSize: '12.5@ms',
      color: theme.colors.text,
      textAlign: 'left',
    },
    quranBlock: {},
    loading: {paddingVertical: '20@ms', alignItems: 'center'},
    empty: {marginTop: '4@ms'},
  });
