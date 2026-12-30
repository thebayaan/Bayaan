// @ai-generated
import * as SQLite from 'expo-sqlite';
import i18n, {currentLanguage} from '@/i18n';
import {
  withQfSyncTransaction,
  type QfSyncSqliteExecutor,
} from '@/services/sync/qfSyncTransaction';
import type {ContentInstaller} from '@/types/content';
import {keyFor} from './contentKeys';
import {createSqliteContentRegistry} from './contentRegistry';
import {installedKeys} from './installedKeys';
import {parseVerseKey} from './qfSnapshot';
import {
  parseRelatedVerses,
  type RelatedNames,
  type VerseSpan,
} from './relatedVersesSnapshot';

/** The one source today; every device installs it by itself. */
export const RELATED_VERSES_KEY = keyFor('related_verses', '1');

// 7 bind values a row at most: 700 a statement, under SQLite's 999 limit.
const BATCH_SIZE = 100;

const registry = createSqliteContentRegistry();
let opening: Promise<SQLite.SQLiteDatabase> | undefined;

async function open(): Promise<SQLite.SQLiteDatabase> {
  const db = await SQLite.openDatabaseAsync('related-verses.db');
  try {
    const version = await db.getFirstAsync<{user_version: number}>(
      'PRAGMA user_version',
    );
    if (version?.user_version === 0) {
      await withQfSyncTransaction(db, async txn => {
        await txn.runAsync(`CREATE TABLE IF NOT EXISTS related_verse_groups (
          resource_key TEXT NOT NULL, id INTEGER NOT NULL,
          topic_id INTEGER NOT NULL, topic_names TEXT NOT NULL,
          heading_id INTEGER, heading_names TEXT, source TEXT NOT NULL,
          PRIMARY KEY (resource_key, id))`);
        await txn.runAsync(`CREATE TABLE IF NOT EXISTS related_verse_spans (
          resource_key TEXT NOT NULL, group_id INTEGER NOT NULL,
          surah INTEGER NOT NULL, first_ayah INTEGER NOT NULL,
          last_ayah INTEGER NOT NULL)`);
        await txn.runAsync(`CREATE INDEX IF NOT EXISTS related_verse_spans_verse
          ON related_verse_spans (surah, first_ayah, last_ayah)`);
        await txn.runAsync(`CREATE INDEX IF NOT EXISTS related_verse_spans_group
          ON related_verse_spans (resource_key, group_id)`);
        await txn.runAsync('PRAGMA user_version = 1');
      });
    }
    return db;
  } catch (error) {
    await db.closeAsync();
    throw error;
  }
}

function database(): Promise<SQLite.SQLiteDatabase> {
  return (opening ??= open().catch(error => {
    opening = undefined;
    throw error;
  }));
}

const listeners = new Set<() => void>();
export function onRelatedVersesChange(listener: () => void): () => void {
  listeners.add(listener);
  return () => {
    listeners.delete(listener);
  };
}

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

// `?` for each key, to list them in a statement.
function slots(keys: readonly string[]): string {
  return keys.map(() => '?').join(', ');
}

const HOLDS_VERSE = 'surah = ? AND first_ayah <= ? AND last_ayah >= ?';

/** Whether an installed source relates the verse (a Hafs key) to others. */
export async function hasRelatedVerses(verseKey: string): Promise<boolean> {
  const verse = parseVerseKey(verseKey);
  if (!verse) return false;
  const keys = await installedKeys(registry, 'related_verses');
  if (!keys.length) return false;
  const row = await (
    await database()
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
  const keys = verse ? await installedKeys(registry, 'related_verses') : [];
  if (!verse || !keys.length) return {topics: [], sources: []};
  const db = await database();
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

async function insertRows(
  txn: QfSyncSqliteExecutor,
  into: string,
  rows: (string | number | null)[][],
): Promise<void> {
  for (let i = 0; i < rows.length; i += BATCH_SIZE) {
    const batch = rows.slice(i, i + BATCH_SIZE);
    await txn.runAsync(
      `INSERT INTO ${into} VALUES ${batch
        .map(row => `(${row.map(() => '?').join(', ')})`)
        .join(', ')}`,
      batch.flat(),
    );
  }
}

async function deleteRows(
  txn: QfSyncSqliteExecutor,
  key: string,
): Promise<void> {
  await txn.runAsync(
    'DELETE FROM related_verse_groups WHERE resource_key = ?',
    [key],
  );
  await txn.runAsync('DELETE FROM related_verse_spans WHERE resource_key = ?', [
    key,
  ]);
}

export const relatedVersesInstaller: ContentInstaller = {
  kind: 'related_verses',
  fallbackName: () => i18n.t('sheets:verseActions.relatedVerses'),
  // A server from before related verses lists none: it says nothing about
  // the installed copy.
  async retainIfAbsent(_key, manifest) {
    return !manifest.kinds?.includes('related_verses');
  },
  supportsSchemaVersion: version => version === 1,
  async install(key, {snapshot}, meta) {
    if (
      snapshot.resource_group !== 'related_verses' ||
      key !== keyFor('related_verses', String(snapshot.resource_id))
    )
      throw new Error('related_verses_mismatch');
    const source = meta?.attribution?.trim();
    if (!source) throw new Error('invalid_related_verses_metadata');
    const groups = parseRelatedVerses(snapshot);
    await withQfSyncTransaction(await database(), async txn => {
      await deleteRows(txn, key);
      await insertRows(
        txn,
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
      );
      await insertRows(
        txn,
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
      );
    });
    return {name: i18n.t('sheets:verseActions.relatedVerses')};
  },
  onInstalled() {
    listeners.forEach(listener => listener());
  },
  async remove(key) {
    await withQfSyncTransaction(await database(), txn => deleteRows(txn, key));
    listeners.forEach(listener => listener());
  },
  async onWithdrawn() {
    // Removal already refreshes the open sheet. There is no user selection.
  },
};
