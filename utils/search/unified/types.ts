// @ai-generated
/**
 * Core types for the RFC-024 unified search model: one Query, RecitationUnits,
 * Sources, Filters, and Hosts. Pure TypeScript — no React, stores, or native
 * modules.
 */
import type {Surah} from '@/data/surahData';
import type {Reciter, Rewayat} from '@/data/reciterData';
import type {
  ShownVerses,
  VerseTarget,
} from '@/components/mushaf/mushafSearchVerses';
import type {QuranSearchOutcome} from '@/services/search/QuranSearchDataService';
import type {
  FilterDeclaration,
  SearchFilterDimension,
  SearchResultKind,
  TenantSearchConfig,
} from '@/config/branding';

export type ResultKind = SearchResultKind;

export const ALL_RESULT_KINDS: readonly ResultKind[] = [
  'reciter',
  'surah',
  'recitation',
  'ayah',
  'collection',
];

export type FilterId = string;

export type SearchSort = 'relevance' | 'name' | 'mushaf' | 'revelation';

export interface SearchQuery {
  text: string;
  /** The scope chips. An empty list means every allowed kind. */
  kinds: ResultKind[];
  /** Filter chips: OR inside one filter, AND across filters. */
  filters: Record<FilterId, string[]>;
  /** Order of a list when `text` is empty. */
  sort?: SearchSort;
}

/**
 * One rewaya entry of one reciter — the atomic playable unit.
 * Every unit-side filter (rewaya, style, surah, fullQuran, followAlong,
 * downloaded, teacher, student) must pass on the SAME unit.
 */
export interface RecitationUnit {
  /** The `Rewayat.id` of this recording. */
  id: string;
  reciter: Reciter;
  rewayat: Rewayat;
  surahIds: ReadonlySet<number>;
  /** Canonical rewaya value id (RewayahId or 'other:<slug>'). */
  rewayaId: string;
  /** Canonical style id ('murattal' | 'mojawwad' | 'molim' | slug). */
  styleId: string;
  /** Resolved teacher/qari name from `data/rewayat.ts`, if known. */
  teacher?: string;
  /** Resolved student/narrator name from `data/rewayat.ts`, if known. */
  student?: string;
}

export type FilterSide = 'reciter' | 'unit' | 'surah' | 'ayah' | 'collection';

export interface FilterValue {
  id: string;
  label?: string;
  labelKey?: string;
  count: number;
}

export interface SearchFilter {
  id: FilterId;
  labelKey: string;
  /** The entity that `match` inspects. */
  side: FilterSide;
  /** Result kinds this filter narrows. Kinds outside this list hide while active. */
  on: readonly ResultKind[];
  /** A flag has a single value: `'on'`. */
  flag?: boolean;
  /** Available values with counts against `ctx`. */
  values: (ctx: SearchContext) => FilterValue[];
  /** Whether `target` (Reciter, RecitationUnit, or Surah) matches `value`. */
  match: (target: unknown, value: string, ctx: SearchContext) => boolean;
  /** Row-level check on a unit-side filter (e.g. "this specific surah is downloaded"). */
  matchRow?: (
    unit: RecitationUnit,
    surahId: number,
    value: string,
    ctx: SearchContext,
  ) => boolean;
}

export interface FilterSuggestion {
  filterId: FilterId;
  filterLabelKey: string;
  value: FilterValue;
}

export interface HiddenKindInfo {
  kind: ResultKind;
  byFilterIds: FilterId[];
}

export interface SectionHeader {
  count: number;
  note?: string;
  labelKey?: string;
}

export interface Section<Row = unknown> {
  status: 'done' | 'loading' | 'error';
  rows: Row[];
  total: number;
  header?: SectionHeader;
  /** When true and the section has rows, it takes the whole list (e.g. root search). */
  exclusive?: boolean;
  error?: string;
}

export interface SearchRun {
  signal: AbortSignal;
}

export interface SearchSource<Row = unknown> {
  id: string;
  kind: ResultKind;
  /** Extra kinds that allow this source to run (e.g. `goto` produces surah + ayah). */
  alsoKinds?: readonly ResultKind[];
  /** Whether this source wants to execute for `q`. */
  runs: (q: SearchQuery, ctx: SearchContext) => boolean;
  /** While loading, holds the whole list so catalog rows do not flash and disappear. */
  holds?: (q: SearchQuery, ctx: SearchContext) => boolean;
  /** Debounce wait before calling `search` (async sources). */
  debounceMs?: number;
  search: (
    q: SearchQuery,
    ctx: SearchContext,
    run: SearchRun,
  ) => Section<Row> | Promise<Section<Row>>;
}

export interface SearchHost {
  /** Tap action semantics. */
  intent: 'read' | 'listen' | 'pick';
  /** When set, restricts results to these kinds. */
  lockedKinds?: readonly ResultKind[];
}

export interface QuranThemeEntry {
  theme: string;
  surah: number;
  ayahFrom: number;
  ayahTo: number;
  verseKeyFrom: string;
  verseKeyTo: string;
  totalAyahs: number;
  keywords?: string[];
}

export interface CollectionSearchEntry {
  id: string;
  type: 'system-playlist' | 'user-playlist' | 'reciter-collection';
  title: string;
  subtitle?: string;
  description?: string;
  itemCount?: number;
  /** For reciter-collection entries, the `collection` filter value id. */
  collectionFilterId?: string;
}

export interface SearchContext {
  surahs: readonly Surah[];
  reciters: readonly Reciter[];
  units: readonly RecitationUnit[];
  favoriteReciterIds: ReadonlySet<string>;
  downloadedReciterIds: ReadonlySet<string>;
  /** `${rewayatId}:${surahId}` keys for downloaded recitations. */
  downloadedUnitSurahs: ReadonlySet<string>;
  /** `${rewayatId}:${surahId}` or `rewayatId` keys supporting follow-along timestamps. */
  followAlongUnitSurahs: ReadonlySet<string>;
  /** Curated reciter collection membership: collectionId -> Set of reciterIds. */
  reciterCollections: Readonly<Record<string, ReadonlySet<string>>>;
  /** Collections searchable by the `collection` source. */
  collections: readonly CollectionSearchEntry[];
  /** Passage themes (English or Arabic depending on UI language). */
  themes: readonly QuranThemeEntry[];
  shownVerses: ShownVerses;
  surahStartPages?: Readonly<Record<number, number>>;
  pageToSurah?: Readonly<Record<number, number>>;
  /** Optional Quran text & root search runner (injected from app wiring). */
  searchQuran?: (query: string) => Promise<QuranSearchOutcome>;
  /** Optional filter registry attached for source use. */
  registry?: FilterRegistry;
  rewayaAliases?: Readonly<Record<string, string>>;
  rewayaLabelKeys?: Readonly<Record<string, string>>;
}

export interface FilterRegistry {
  filters: readonly SearchFilter[];
  byId: ReadonlyMap<FilterId, SearchFilter>;
  hiddenSources: ReadonlySet<string>;
  rewayaAliases: Readonly<Record<string, string>>;
  rewayaLabelKeys: Readonly<Record<string, string>>;
  problems: readonly string[];
}

// ---------------------------------------------------------------------------
// Row shapes returned by the built-in sources
// ---------------------------------------------------------------------------

export type GoToRow =
  | {
      type: 'goto-verse';
      surah: number;
      ayah: number;
      target: VerseTarget;
      named?: boolean;
    }
  | {
      type: 'goto-range';
      startSurah: number;
      startAyah: number;
      endSurah: number;
      endAyah: number;
      startTarget: VerseTarget;
      endTarget: VerseTarget;
    }
  | {type: 'goto-page'; page: number}
  | {type: 'goto-juz'; juz: number; page: number}
  | {type: 'goto-surah'; surah: Surah};

export interface SurahSourceRow {
  type: 'surah';
  surah: Surah;
  score: number;
}

export interface ReciterSourceRow {
  type: 'reciter';
  reciter: Reciter;
  /** The unit(s) of this reciter that passed all active filters. */
  matchingUnits: RecitationUnit[];
  score: number;
}

export interface RecitationSourceRow {
  type: 'recitation';
  unit: RecitationUnit;
  surah: Surah;
  score: number;
}

export interface AyahArabicSourceRow {
  type: 'ayah-arabic-outcome';
  query: string;
  outcome: QuranSearchOutcome;
}

export interface AyahThemeSourceRow {
  type: 'ayah-theme';
  entry: QuranThemeEntry;
  score: number;
}

export interface CollectionSourceRow {
  type: 'collection';
  entry: CollectionSearchEntry;
  score: number;
}

export type UnifiedSectionMap = Record<string, Section<unknown>>;

export type {FilterDeclaration, SearchFilterDimension, TenantSearchConfig};
