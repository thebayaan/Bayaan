// @ai-generated
import type {QfSnapshot} from '@/types/content';
import {isRecord, parseVerseKey} from './qfSnapshot';

/** A topic or heading name by language code: `{ar: 'الشفاعة', en: 'Intercession'}`. */
export type RelatedNames = Record<string, string>;

/** Verses of one surah that follow each other: 2:40-41, or 2:40 alone. */
export interface VerseSpan {
  surah: number;
  from: number;
  to: number;
}

/** Verses that belong together under a topic, and its heading if it has one. */
export interface RelatedGroup {
  id: number;
  topicId: number;
  topicNames: RelatedNames;
  headingId: number | null;
  headingNames: RelatedNames | null;
  spans: VerseSpan[];
}

function readId(value: unknown): number {
  if (typeof value !== 'number' || !Number.isSafeInteger(value) || value < 1)
    throw new Error('invalid_related_verses');
  return value;
}

function readNames(value: unknown): RelatedNames {
  const names = isRecord(value)
    ? Object.entries(value).filter(
        (entry): entry is [string, string] =>
          typeof entry[1] === 'string' && entry[1].trim() !== '',
      )
    : [];
  // Every name comes in Arabic, the language a reader falls back to last.
  if (!names.some(([language]) => language === 'ar'))
    throw new Error('invalid_related_verses');
  return Object.fromEntries(names);
}

function readSpan(value: unknown): VerseSpan {
  const from = isRecord(value) ? parseVerseKey(value.verse_key_from) : null;
  const to = isRecord(value) ? parseVerseKey(value.verse_key_to) : null;
  if (!from || !to || from.surah !== to.surah || from.ayah > to.ayah)
    throw new Error('invalid_related_verses');
  return {surah: from.surah, from: from.ayah, to: to.ayah};
}

/**
 * The groups of a `related_verses` snapshot, each with the names of its topic
 * (`relation`) and heading (`sub_relation`). A broken row refuses the whole
 * snapshot, so an installed copy is never replaced by half of a new one.
 * Record types this version does not know are skipped, and so is a group of
 * one verse, which relates to nothing.
 */
export function parseRelatedVerses(snapshot: QfSnapshot): RelatedGroup[] {
  const topics = new Map<number, RelatedNames>();
  const headings = new Map<number, RelatedNames>();
  for (const row of snapshot.records) {
    if (row.record_type === 'relation')
      topics.set(readId(row.id), readNames(row.names));
    else if (row.record_type === 'sub_relation')
      headings.set(readId(row.id), readNames(row.names));
  }
  const groups: RelatedGroup[] = [];
  for (const row of snapshot.records) {
    if (row.record_type !== 'related_verse_group') continue;
    const topicId = readId(row.relation_id);
    const topicNames = topics.get(topicId);
    const headingId =
      row.sub_relation_id === null ? null : readId(row.sub_relation_id);
    const headingNames =
      headingId === null ? null : (headings.get(headingId) ?? undefined);
    if (
      !topicNames ||
      headingNames === undefined ||
      !Array.isArray(row.verses) ||
      row.verses.length === 0
    )
      throw new Error('invalid_related_verses');
    const spans = row.verses.map(readSpan);
    if (spans.length === 1 && spans[0].from === spans[0].to) continue;
    groups.push({
      id: readId(row.id),
      topicId,
      topicNames,
      headingId,
      headingNames,
      spans,
    });
  }
  if (!groups.length) throw new Error('empty_related_verses');
  return groups;
}
