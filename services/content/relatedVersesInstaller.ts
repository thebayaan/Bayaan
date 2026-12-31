// @ai-generated
import i18n, {currentLanguage} from '@/i18n';
import {keyFor} from './contentKeys';
import {slots} from './contentTables';
import {parseVerseKey} from './qfSnapshot';
import {
  parseRelatedVerses,
  type RelatedNames,
  type VerseSpan,
} from './relatedVersesSnapshot';
import {createTableInstaller} from './tableInstaller';

/** The one source today; every device installs it by itself. */
export const RELATED_VERSES_KEY = keyFor('related_verses', '1');

const related = createTableInstaller({
  kind: 'related_verses',
  file: 'related-verses.db',
  schema: [
    `CREATE TABLE IF NOT EXISTS related_verse_groups (
      resource_key TEXT NOT NULL, id INTEGER NOT NULL,
      topic_id INTEGER NOT NULL, topic_names TEXT NOT NULL,
      heading_id INTEGER, heading_names TEXT, source TEXT NOT NULL,
      PRIMARY KEY (resource_key, id))`,
    `CREATE TABLE IF NOT EXISTS related_verse_spans (
      resource_key TEXT NOT NULL, group_id INTEGER NOT NULL,
      surah INTEGER NOT NULL, first_ayah INTEGER NOT NULL,
      last_ayah INTEGER NOT NULL)`,
    `CREATE INDEX IF NOT EXISTS related_verse_spans_verse
      ON related_verse_spans (surah, first_ayah, last_ayah)`,
    `CREATE INDEX IF NOT EXISTS related_verse_spans_group
      ON related_verse_spans (resource_key, group_id)`,
  ],
  tables: ['related_verse_groups', 'related_verse_spans'],
  name: () => i18n.t('sheets:verseActions.relatedVerses'),
  parse: parseRelatedVerses,
  rows: (groups, key, source) => [
    [
      'related_verse_groups (resource_key, id, topic_id, topic_names, heading_id, heading_names, source)',
      groups.map(group => [
        key,
        group.id,
        group.topicId,
        JSON.stringify(group.topicNames),
        group.headingId,
        group.headingNames && JSON.stringify(group.headingNames),
        source,
      ]),
    ],
    [
      'related_verse_spans (resource_key, group_id, surah, first_ayah, last_ayah)',
      groups.flatMap(group =>
        group.spans.map(span => [
          key,
          group.id,
          span.surah,
          span.from,
          span.to,
        ]),
      ),
    ],
  ],
  // The bundled data behind Similar Verses, Theme and the old Shared Phrases,
  // which nothing reads any more.
  replaces: ['qul_similar.db', 'qul_themes.db', 'qul_mutashabihat.db'],
});
export const relatedVersesInstaller = related.installer;
export const onRelatedVersesChange = related.onChange;

/** One heading of a topic, with the verses related under it. */
export interface RelatedSection {
  key: string;
  /** Null when the topic has no heading here, or it only repeats the topic. */
  heading: string | null;
  spans: VerseSpan[];
}

export interface RelatedTopic {
  key: string;
  name: string;
  sections: RelatedSection[];
}

export interface RelatedVerses {
  topics: RelatedTopic[];
  /** Who the shown verses are from, to credit under them. */
  sources: string[];
}

interface GroupRow {
  resource_key: string;
  id: number;
  topic_id: number;
  topic_names: string;
  heading_names: string | null;
  source: string;
}

interface SpanRow {
  resource_key: string;
  group_id: number;
  surah: number;
  first_ayah: number;
  last_ayah: number;
}

/** The name in the app's language, else in English, else in Arabic. */
function nameIn(json: string, language: string): string {
  const names = JSON.parse(json) as RelatedNames;
  return names[language] ?? names.en ?? names.ar;
}

const HOLDS_VERSE = 'surah = ? AND first_ayah <= ? AND last_ayah >= ?';

/** Whether an installed source relates the verse (a Hafs key) to others. */
export async function hasRelatedVerses(verseKey: string): Promise<boolean> {
  const verse = parseVerseKey(verseKey);
  if (!verse) return false;
  const keys = await related.keys();
  if (!keys.length) return false;
  const row = await (
    await related.database()
  ).getFirstAsync(
    `SELECT 1 FROM related_verse_spans
     WHERE ${HOLDS_VERSE} AND resource_key IN (${slots(keys)}) LIMIT 1`,
    [verse.surah, verse.ayah, verse.ayah, ...keys],
  );
  return row !== null;
}

/** The span without the verse itself: 2:40-42 read from 2:41 is 2:40, 2:42. */
function without(
  span: VerseSpan,
  verse: {surah: number; ayah: number},
): VerseSpan[] {
  const {surah, from, to} = span;
  if (surah !== verse.surah || verse.ayah < from || verse.ayah > to)
    return [span];
  return [
    {surah, from, to: verse.ayah - 1},
    {surah, from: verse.ayah + 1, to},
  ].filter(part => part.from <= part.to);
}

/**
 * The verses related to a verse (a Hafs key), by topic and heading, in the
 * order of the source. The verse itself is never among them.
 */
export async function getRelatedVerses(
  verseKey: string,
  language: string = currentLanguage,
): Promise<RelatedVerses> {
  const verse = parseVerseKey(verseKey);
  const keys = verse ? await related.keys() : [];
  if (!verse || !keys.length) return {topics: [], sources: []};
  const db = await related.database();
  const groups = await db.getAllAsync<GroupRow>(
    `SELECT resource_key, id, topic_id, topic_names, heading_names, source
     FROM related_verse_groups WHERE (resource_key, id) IN (
       SELECT resource_key, group_id FROM related_verse_spans
       WHERE ${HOLDS_VERSE} AND resource_key IN (${slots(keys)}))
     ORDER BY resource_key, topic_id, heading_id, id`,
    [verse.surah, verse.ayah, verse.ayah, ...keys],
  );
  const spans = await db.getAllAsync<SpanRow>(
    `SELECT resource_key, group_id, surah, first_ayah, last_ayah
     FROM related_verse_spans WHERE (resource_key, group_id) IN (
       SELECT resource_key, group_id FROM related_verse_spans
       WHERE ${HOLDS_VERSE} AND resource_key IN (${slots(keys)}))
     ORDER BY surah, first_ayah`,
    [verse.surah, verse.ayah, verse.ayah, ...keys],
  );
  const spansOf = new Map<string, VerseSpan[]>();
  for (const row of spans) {
    const key = `${row.resource_key}:${row.group_id}`;
    const list = spansOf.get(key) ?? [];
    list.push(
      ...without(
        {surah: row.surah, from: row.first_ayah, to: row.last_ayah},
        verse,
      ),
    );
    spansOf.set(key, list);
  }
  const topics = new Map<string, RelatedTopic>();
  for (const row of groups) {
    const key = `${row.resource_key}:${row.id}`;
    const topicKey = `${row.resource_key}:topic:${row.topic_id}`;
    let topic = topics.get(topicKey);
    if (!topic) {
      topic = {
        key: topicKey,
        name: nameIn(row.topic_names, language),
        sections: [],
      };
      topics.set(topicKey, topic);
    }
    const heading = row.heading_names && nameIn(row.heading_names, language);
    topic.sections.push({
      key,
      heading: heading && heading !== topic.name ? heading : null,
      spans: spansOf.get(key) ?? [],
    });
  }
  // Verses right under a topic's name come before those under its headings.
  for (const {sections} of topics.values())
    sections.sort((a, b) => Number(!!a.heading) - Number(!!b.heading));
  return {
    topics: [...topics.values()],
    sources: [...new Set(groups.map(row => row.source))],
  };
}
