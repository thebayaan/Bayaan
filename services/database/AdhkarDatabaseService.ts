import * as SQLite from 'expo-sqlite';
import type {
  AdhkarCategory,
  Dhikr,
  SavedDhikr,
  DhikrCount,
  AdhkarBroadTag,
  AdhkarSeedData,
  SuperCategory,
  SuperCategorySection,
} from '../../types/adhkar';
import {ADHKAR_DATA_VERSION} from './adhkarDataVersion';

// Database row types (snake_case)
interface CategoryRow {
  id: string;
  title: string;
  dhikr_count: number;
}

interface DhikrRow {
  id: string;
  category_id: string;
  arabic: string;
  translation: string | null;
  transliteration: string | null;
  instruction: string | null;
  repeat_count: number;
  audio_file: string | null;
  sort_order: number;
}

interface SavedRow {
  dhikr_id: string;
  created_at: number;
}

interface CountRow {
  dhikr_id: string;
  count: number;
  last_updated: number;
}

interface TagRow {
  id: number;
  name: string;
}

interface CategoryTagRow {
  tag_id: number;
  name: string;
}

interface CountCheckRow {
  count: number;
}

interface SuperCategoryRow {
  id: string;
  title: string;
  arabic_title: string | null;
  color: string;
  height_multiplier: number;
  column: string;
  sort_order: number;
  section: string;
  category_ids: string; // JSON array stored as string
  dhikr_ids: string | null; // JSON array of dhikr ids, or NULL (version 6)
  audio_overrides: string | null; // JSON {dhikrId: audioFile}, or NULL (version 6)
}

/** Escape a value for direct SQL interpolation (single-quoted string or NULL). */
function esc(value: string | null | undefined): string {
  if (value == null) return 'NULL';
  return `'${value.replace(/'/g, "''")}'`;
}

/** Parse super_categories.dhikr_ids (JSON array of ids) or return null. */
function parseDhikrIds(value: string | null): string[] | null {
  if (value === null) return null;
  const parsed: unknown = JSON.parse(value);
  if (!Array.isArray(parsed)) return null;
  const items: unknown[] = parsed;
  const ids: string[] = [];
  for (const item of items) {
    if (typeof item !== 'string') return null;
    ids.push(item);
  }
  return ids;
}

/** Parse super_categories.audio_overrides (JSON object of file names) or return null. */
function parseAudioOverrides(
  value: string | null,
): Record<string, string> | null {
  if (value === null) return null;
  const parsed: unknown = JSON.parse(value);
  if (typeof parsed !== 'object' || parsed === null || Array.isArray(parsed)) {
    return null;
  }
  const overrides: Record<string, string> = {};
  for (const [dhikrId, file] of Object.entries(parsed)) {
    if (typeof file !== 'string') return null;
    overrides[dhikrId] = file;
  }
  return overrides;
}

// History and bump rules: services/database/adhkarDataVersion.ts
const DATA_VERSION = ADHKAR_DATA_VERSION;

class AdhkarDatabaseService {
  private db: SQLite.SQLiteDatabase | null = null;
  private initPromise: Promise<void> | null = null;

  // Initialize database (idempotent with mutex protection)
  async initialize(): Promise<void> {
    // If already initialized, return immediately
    if (this.db) return;

    // If initialization is in progress, wait for it
    if (this.initPromise) {
      return this.initPromise;
    }

    // Start initialization
    this.initPromise = (async () => {
      try {
        this.db = await SQLite.openDatabaseAsync('adhkar.db');
        await this.createTables();
      } catch (error) {
        console.error('Failed to initialize adhkar database:', error);
        this.initPromise = null; // Reset on error so it can be retried
        throw error;
      }
    })();

    return this.initPromise;
  }

  // Create tables
  private async createTables(): Promise<void> {
    if (!this.db) throw new Error('Database not initialized');

    // Enable WAL mode for better concurrent access
    await this.db.execAsync('PRAGMA journal_mode = WAL;');

    // Create categories table
    await this.db.execAsync(`
      CREATE TABLE IF NOT EXISTS adhkar_categories (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        dhikr_count INTEGER DEFAULT 0
      );
    `);

    // Create tags table for filtering
    await this.db.execAsync(`
      CREATE TABLE IF NOT EXISTS adhkar_tags (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT UNIQUE NOT NULL
      );
    `);

    // Create many-to-many relationship table for categories to tags
    await this.db.execAsync(`
      CREATE TABLE IF NOT EXISTS category_tags (
        category_id TEXT,
        tag_id INTEGER,
        PRIMARY KEY (category_id, tag_id)
      );
    `);

    // Create adhkar table
    await this.db.execAsync(`
      CREATE TABLE IF NOT EXISTS adhkar (
        id TEXT PRIMARY KEY,
        category_id TEXT,
        arabic TEXT NOT NULL,
        translation TEXT,
        transliteration TEXT,
        instruction TEXT,
        repeat_count INTEGER DEFAULT 1,
        audio_file TEXT,
        sort_order INTEGER DEFAULT 0
      );
    `);

    // Create saved adhkar table (keeping table name for backwards compatibility)
    await this.db.execAsync(`
      CREATE TABLE IF NOT EXISTS dhikr_favorites (
        dhikr_id TEXT PRIMARY KEY,
        created_at INTEGER DEFAULT (strftime('%s', 'now'))
      );
    `);

    // Create tasbeeh counts table (daily reset via last_updated). dhikr_id
    // holds the count key: the plain dhikr id, or `<superId>:<dhikrId>` for a
    // list with its own count (services/adhkar/dhikrCountKey.ts).
    await this.db.execAsync(`
      CREATE TABLE IF NOT EXISTS dhikr_counts (
        dhikr_id TEXT PRIMARY KEY,
        count INTEGER DEFAULT 0,
        last_updated INTEGER
      );
    `);

    // Create super_categories table (Life With Allah-style groupings)
    await this.db.execAsync(`
      CREATE TABLE IF NOT EXISTS super_categories (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        arabic_title TEXT,
        color TEXT NOT NULL,
        height_multiplier REAL DEFAULT 1,
        column TEXT DEFAULT 'left',
        sort_order INTEGER DEFAULT 0,
        section TEXT DEFAULT 'main',
        category_ids TEXT NOT NULL,
        dhikr_ids TEXT,
        audio_overrides TEXT
      );
    `);

    // Data version 6 added dhikr_ids. CREATE TABLE IF NOT EXISTS does not add
    // columns to a table an older release created, so add it explicitly.
    const superColumns = await this.db.getAllAsync<{name: string}>(
      'PRAGMA table_info(super_categories)',
    );
    if (!superColumns.some(column => column.name === 'dhikr_ids')) {
      await this.db.execAsync(
        'ALTER TABLE super_categories ADD COLUMN dhikr_ids TEXT;',
      );
    }
    // Data version 6 also added audio_overrides (per-list audio files).
    if (!superColumns.some(column => column.name === 'audio_overrides')) {
      await this.db.execAsync(
        'ALTER TABLE super_categories ADD COLUMN audio_overrides TEXT;',
      );
    }

    // Create meta table for version tracking
    await this.db.execAsync(`
      CREATE TABLE IF NOT EXISTS adhkar_meta (
        key TEXT PRIMARY KEY,
        value TEXT
      );
    `);

    // Create indexes for better performance
    await this.db.execAsync(`
      CREATE INDEX IF NOT EXISTS idx_adhkar_category ON adhkar(category_id);
    `);

    await this.db.execAsync(`
      CREATE INDEX IF NOT EXISTS idx_category_tags_category ON category_tags(category_id);
    `);

    await this.db.execAsync(`
      CREATE INDEX IF NOT EXISTS idx_super_categories_section ON super_categories(section);
    `);
  }

  // Get current data version from database
  private async getDataVersion(): Promise<number> {
    if (!this.db) throw new Error('Database not initialized');

    const result = (await this.db.getFirstAsync(
      `SELECT value FROM adhkar_meta WHERE key = 'data_version'`,
    )) as {value: string} | null;

    return result ? parseInt(result.value, 10) : 0;
  }

  // Set data version in database
  private async setDataVersion(version: number): Promise<void> {
    if (!this.db) throw new Error('Database not initialized');

    await this.db.runAsync(
      `INSERT OR REPLACE INTO adhkar_meta (key, value) VALUES ('data_version', ?)`,
      [version.toString()],
    );
  }

  // Check if database needs re-seeding (version mismatch)
  async needsReseed(): Promise<boolean> {
    if (!this.db) throw new Error('Database not initialized');

    const currentVersion = await this.getDataVersion();
    return currentVersion < DATA_VERSION;
  }

  // Get all categories with their tags
  async getAllCategories(): Promise<AdhkarCategory[]> {
    if (!this.db) throw new Error('Database not initialized');

    const categories = (await this.db.getAllAsync(
      `SELECT id, title, dhikr_count FROM adhkar_categories ORDER BY title`,
    )) as CategoryRow[];

    // Get tags for each category
    const result: AdhkarCategory[] = [];
    for (const category of categories) {
      const tags = await this.getCategoryTags(category.id);
      result.push({
        id: category.id,
        title: category.title,
        dhikrCount: category.dhikr_count,
        broadTags: tags,
      });
    }

    return result;
  }

  // Get tags for a specific category
  private async getCategoryTags(categoryId: string): Promise<AdhkarBroadTag[]> {
    if (!this.db) throw new Error('Database not initialized');

    const tags = (await this.db.getAllAsync(
      `SELECT t.id as tag_id, t.name
       FROM adhkar_tags t
       JOIN category_tags ct ON t.id = ct.tag_id
       WHERE ct.category_id = ?`,
      [categoryId],
    )) as CategoryTagRow[];

    return tags.map(tag => tag.name as AdhkarBroadTag);
  }

  // Get categories filtered by tag
  async getCategoriesByTag(tag: AdhkarBroadTag): Promise<AdhkarCategory[]> {
    if (!this.db) throw new Error('Database not initialized');

    const categories = (await this.db.getAllAsync(
      `SELECT DISTINCT c.id, c.title, c.dhikr_count
       FROM adhkar_categories c
       JOIN category_tags ct ON c.id = ct.category_id
       JOIN adhkar_tags t ON ct.tag_id = t.id
       WHERE t.name = ?
       ORDER BY c.title`,
      [tag],
    )) as CategoryRow[];

    // Get all tags for each category
    const result: AdhkarCategory[] = [];
    for (const category of categories) {
      const tags = await this.getCategoryTags(category.id);
      result.push({
        id: category.id,
        title: category.title,
        dhikrCount: category.dhikr_count,
        broadTags: tags,
      });
    }

    return result;
  }

  // Get all adhkar in a category
  async getAdhkarInCategory(categoryId: string): Promise<Dhikr[]> {
    if (!this.db) throw new Error('Database not initialized');

    const adhkar = (await this.db.getAllAsync(
      `SELECT * FROM adhkar WHERE category_id = ? ORDER BY sort_order`,
      [categoryId],
    )) as DhikrRow[];

    return adhkar.map(dhikr => ({
      id: dhikr.id,
      categoryId: dhikr.category_id,
      arabic: dhikr.arabic,
      translation: dhikr.translation,
      transliteration: dhikr.transliteration,
      instruction: dhikr.instruction,
      repeatCount: dhikr.repeat_count,
      audioFile: dhikr.audio_file,
      sortOrder: dhikr.sort_order,
    }));
  }

  // @ai-start
  // Every dhikr, for the app-wide search.
  async getAllAdhkar(): Promise<Dhikr[]> {
    if (!this.db) throw new Error('Database not initialized');
    const adhkar = (await this.db.getAllAsync(
      `SELECT * FROM adhkar ORDER BY category_id, sort_order`,
    )) as DhikrRow[];
    return adhkar.map(dhikr => ({
      id: dhikr.id,
      categoryId: dhikr.category_id,
      arabic: dhikr.arabic,
      translation: dhikr.translation,
      transliteration: dhikr.transliteration,
      instruction: dhikr.instruction,
      repeatCount: dhikr.repeat_count,
      audioFile: dhikr.audio_file,
      sortOrder: dhikr.sort_order,
    }));
  }
  // @ai-end

  // Get all adhkar for multiple category IDs (for super category view)
  async getAdhkarByCategoryIds(categoryIds: string[]): Promise<Dhikr[]> {
    if (!this.db) throw new Error('Database not initialized');
    if (categoryIds.length === 0) return [];

    // Build placeholders for IN clause
    const placeholders = categoryIds.map(() => '?').join(', ');

    const adhkar = (await this.db.getAllAsync(
      `SELECT * FROM adhkar WHERE category_id IN (${placeholders}) ORDER BY category_id, sort_order`,
      categoryIds,
    )) as DhikrRow[];

    return adhkar.map(dhikr => ({
      id: dhikr.id,
      categoryId: dhikr.category_id,
      arabic: dhikr.arabic,
      translation: dhikr.translation,
      transliteration: dhikr.transliteration,
      instruction: dhikr.instruction,
      repeatCount: dhikr.repeat_count,
      audioFile: dhikr.audio_file,
      sortOrder: dhikr.sort_order,
    }));
  }

  // Get adhkar by id, in the order of `ids` (unknown ids are skipped)
  async getAdhkarByIds(ids: readonly string[]): Promise<Dhikr[]> {
    if (!this.db) throw new Error('Database not initialized');
    if (ids.length === 0) return [];

    const placeholders = ids.map(() => '?').join(', ');
    const rows = await this.db.getAllAsync<DhikrRow>(
      `SELECT * FROM adhkar WHERE id IN (${placeholders})`,
      [...ids],
    );
    const byId = new Map(rows.map(row => [row.id, row]));
    const result: Dhikr[] = [];
    for (const id of ids) {
      const dhikr = byId.get(id);
      if (!dhikr) continue;
      result.push({
        id: dhikr.id,
        categoryId: dhikr.category_id,
        arabic: dhikr.arabic,
        translation: dhikr.translation,
        transliteration: dhikr.transliteration,
        instruction: dhikr.instruction,
        repeatCount: dhikr.repeat_count,
        audioFile: dhikr.audio_file,
        sortOrder: dhikr.sort_order,
      });
    }
    return result;
  }

  // Get a single dhikr by ID
  async getDhikr(id: string): Promise<Dhikr | null> {
    if (!this.db) throw new Error('Database not initialized');

    const dhikr = (await this.db.getFirstAsync(
      `SELECT * FROM adhkar WHERE id = ?`,
      [id],
    )) as DhikrRow | null;

    if (!dhikr) return null;

    return {
      id: dhikr.id,
      categoryId: dhikr.category_id,
      arabic: dhikr.arabic,
      translation: dhikr.translation,
      transliteration: dhikr.transliteration,
      instruction: dhikr.instruction,
      repeatCount: dhikr.repeat_count,
      audioFile: dhikr.audio_file,
      sortOrder: dhikr.sort_order,
    };
  }

  // Toggle saved status for a dhikr
  async toggleSaved(dhikrId: string): Promise<boolean> {
    if (!this.db) throw new Error('Database not initialized');

    const db = this.db;
    let isSaved = false;

    await db.withTransactionAsync(async () => {
      // Check if already saved
      const existing = (await db.getFirstAsync(
        `SELECT dhikr_id FROM dhikr_favorites WHERE dhikr_id = ?`,
        [dhikrId],
      )) as SavedRow | null;

      if (existing) {
        // Remove from saved
        await db.runAsync(`DELETE FROM dhikr_favorites WHERE dhikr_id = ?`, [
          dhikrId,
        ]);
        isSaved = false;
      } else {
        // Add to saved
        await db.runAsync(
          `INSERT INTO dhikr_favorites (dhikr_id, created_at) VALUES (?, ?)`,
          [dhikrId, Date.now()],
        );
        isSaved = true;
      }
    });

    return isSaved;
  }

  /**
   * Replace every saved dhikr at once (account sync), only if the saved set
   * still matches `expected` (dhikrId to createdAt). Returns false otherwise.
   */
  async replaceSaved(
    expected: Record<string, number>,
    next: SavedDhikr[],
  ): Promise<boolean> {
    if (!this.db) throw new Error('Database not initialized');

    const db = this.db;
    let replaced = false;
    await db.withTransactionAsync(async () => {
      const current = (await db.getAllAsync(
        `SELECT dhikr_id, created_at FROM dhikr_favorites`,
      )) as SavedRow[];
      const unchanged =
        current.length === Object.keys(expected).length &&
        current.every(row => expected[row.dhikr_id] === row.created_at);
      if (!unchanged) return;
      await db.runAsync(`DELETE FROM dhikr_favorites`);
      for (const saved of next) {
        await db.runAsync(
          `INSERT INTO dhikr_favorites (dhikr_id, created_at) VALUES (?, ?)`,
          [saved.dhikrId, saved.createdAt],
        );
      }
      replaced = true;
    });
    return replaced;
  }

  // Get all saved dhikr IDs
  async getSaved(): Promise<SavedDhikr[]> {
    if (!this.db) throw new Error('Database not initialized');

    const saved = (await this.db.getAllAsync(
      `SELECT dhikr_id, created_at FROM dhikr_favorites ORDER BY created_at DESC`,
    )) as SavedRow[];

    return saved.map(s => ({
      dhikrId: s.dhikr_id,
      createdAt: s.created_at,
    }));
  }

  // Get tasbeeh count for a dhikr (with daily reset logic)
  async getDhikrCount(dhikrId: string): Promise<DhikrCount | null> {
    if (!this.db) throw new Error('Database not initialized');

    const countRow = (await this.db.getFirstAsync(
      `SELECT dhikr_id, count, last_updated FROM dhikr_counts WHERE dhikr_id = ?`,
      [dhikrId],
    )) as CountRow | null;

    if (!countRow) return null;

    // Check if we need to reset (different day)
    const lastUpdated = new Date(countRow.last_updated);
    const now = new Date();

    if (lastUpdated.toDateString() !== now.toDateString()) {
      // Reset count for new day
      await this.updateDhikrCount(dhikrId, 0);
      return {
        dhikrId: countRow.dhikr_id,
        count: 0,
        lastUpdated: Date.now(),
      };
    }

    return {
      dhikrId: countRow.dhikr_id,
      count: countRow.count,
      lastUpdated: countRow.last_updated,
    };
  }

  // Update tasbeeh count for a dhikr
  async updateDhikrCount(dhikrId: string, count: number): Promise<void> {
    if (!this.db) throw new Error('Database not initialized');

    const db = this.db;
    await db.withTransactionAsync(async () => {
      await db.runAsync(
        `INSERT INTO dhikr_counts (dhikr_id, count, last_updated)
         VALUES (?, ?, ?)
         ON CONFLICT(dhikr_id) DO UPDATE SET count = ?, last_updated = ?`,
        [dhikrId, count, Date.now(), count, Date.now()],
      );
    });
  }

  // All tasbeeh counts updated today, keyed by count key (plain dhikr id, or
  // `<superId>:<dhikrId>` for the morning and evening lists). Rows from an
  // earlier day count as zero; getDhikrCount resets them on the next tap.
  async getTodayDhikrCounts(): Promise<DhikrCount[]> {
    if (!this.db) throw new Error('Database not initialized');

    const rows = await this.db.getAllAsync<CountRow>(
      `SELECT dhikr_id, count, last_updated FROM dhikr_counts WHERE count > 0`,
    );
    const today = new Date().toDateString();
    return rows
      .filter(row => new Date(row.last_updated).toDateString() === today)
      .map(row => ({
        dhikrId: row.dhikr_id,
        count: row.count,
        lastUpdated: row.last_updated,
      }));
  }

  // Get all super categories
  async getAllSuperCategories(): Promise<SuperCategory[]> {
    if (!this.db) throw new Error('Database not initialized');

    const rows = (await this.db.getAllAsync(
      `SELECT * FROM super_categories ORDER BY section, sort_order`,
    )) as SuperCategoryRow[];

    return rows.map(row => ({
      id: row.id,
      title: row.title,
      arabicTitle: row.arabic_title,
      color: row.color,
      heightMultiplier: row.height_multiplier,
      column: row.column as 'left' | 'right',
      sortOrder: row.sort_order,
      section: row.section as SuperCategorySection,
      categoryIds: JSON.parse(row.category_ids),
      dhikrIds: parseDhikrIds(row.dhikr_ids),
      audioOverrides: parseAudioOverrides(row.audio_overrides),
    }));
  }

  // Get super categories by section
  async getSuperCategoriesBySection(
    section: SuperCategorySection,
  ): Promise<SuperCategory[]> {
    if (!this.db) throw new Error('Database not initialized');

    const rows = (await this.db.getAllAsync(
      `SELECT * FROM super_categories WHERE section = ? ORDER BY sort_order`,
      [section],
    )) as SuperCategoryRow[];

    return rows.map(row => ({
      id: row.id,
      title: row.title,
      arabicTitle: row.arabic_title,
      color: row.color,
      heightMultiplier: row.height_multiplier,
      column: row.column as 'left' | 'right',
      sortOrder: row.sort_order,
      section: row.section as SuperCategorySection,
      categoryIds: JSON.parse(row.category_ids),
      dhikrIds: parseDhikrIds(row.dhikr_ids),
      audioOverrides: parseAudioOverrides(row.audio_overrides),
    }));
  }

  // Get a single super category by ID
  async getSuperCategory(id: string): Promise<SuperCategory | null> {
    if (!this.db) throw new Error('Database not initialized');

    const row = (await this.db.getFirstAsync(
      `SELECT * FROM super_categories WHERE id = ?`,
      [id],
    )) as SuperCategoryRow | null;

    if (!row) return null;

    return {
      id: row.id,
      title: row.title,
      arabicTitle: row.arabic_title,
      color: row.color,
      heightMultiplier: row.height_multiplier,
      column: row.column as 'left' | 'right',
      sortOrder: row.sort_order,
      section: row.section as SuperCategorySection,
      categoryIds: JSON.parse(row.category_ids),
      dhikrIds: parseDhikrIds(row.dhikr_ids),
      audioOverrides: parseAudioOverrides(row.audio_overrides),
    };
  }

  // Check if super categories have been seeded
  async areSuperCategoriesSeeded(): Promise<boolean> {
    if (!this.db) throw new Error('Database not initialized');

    const result = (await this.db.getFirstAsync(
      `SELECT COUNT(*) as count FROM super_categories`,
    )) as CountCheckRow | null;

    return (result?.count ?? 0) > 0;
  }

  // Check if database has been seeded
  async isDatabaseSeeded(): Promise<boolean> {
    if (!this.db) throw new Error('Database not initialized');

    const result = (await this.db.getFirstAsync(
      `SELECT COUNT(*) as count FROM adhkar_categories`,
    )) as CountCheckRow | null;

    return (result?.count ?? 0) > 0;
  }

  // Seed database from JSON data in one transaction (a failure keeps the
  // previous content)
  async seedDatabase(data: AdhkarSeedData): Promise<void> {
    if (!this.db) throw new Error('Database not initialized');

    const db = this.db;
    await db.withTransactionAsync(() => this.writeSeedData(db, data));
  }

  // Seed super categories in one transaction
  async seedSuperCategories(
    dhikrIdsBySuperId: Readonly<Record<string, readonly string[]>> = {},
    audioOverridesBySuperId: Readonly<
      Record<string, Readonly<Record<string, string>>>
    > = {},
  ): Promise<void> {
    if (!this.db) throw new Error('Database not initialized');

    const db = this.db;
    await db.withTransactionAsync(() =>
      this.writeSuperCategories(db, dhikrIdsBySuperId, audioOverridesBySuperId),
    );
  }

  // Replace all bundled content (adhkar, categories, tags, super categories)
  // and record the data version in one transaction. If anything fails or the
  // app dies midway, SQLite rolls it all back: the previous content and
  // version stay, so the reseed runs again on the next launch. User tables
  // (dhikr_favorites, dhikr_counts) are never touched.
  // Non-exclusive transaction: nothing else may use this connection until it
  // resolves; AdhkarService.initialize guarantees this (every call awaits it).
  async reseed(
    data: AdhkarSeedData,
    dhikrIdsBySuperId: Readonly<Record<string, readonly string[]>>,
    audioOverridesBySuperId: Readonly<
      Record<string, Readonly<Record<string, string>>>
    > = {},
  ): Promise<void> {
    if (!this.db) throw new Error('Database not initialized');

    const db = this.db;
    await db.withTransactionAsync(async () => {
      await this.writeSeedData(db, data);
      await this.writeSuperCategories(
        db,
        dhikrIdsBySuperId,
        audioOverridesBySuperId,
      );
      await this.setDataVersion(DATA_VERSION);
    });
  }

  // Delete and reinsert adhkar, categories and tags (batch inserts for
  // performance). Runs inside the caller's transaction.
  private async writeSeedData(
    db: SQLite.SQLiteDatabase,
    data: AdhkarSeedData,
  ): Promise<void> {
    // Clear existing data
    await db.execAsync(`
      DELETE FROM category_tags;
      DELETE FROM adhkar_tags;
      DELETE FROM adhkar;
      DELETE FROM adhkar_categories;
    `);

    // Batch insert categories
    if (data.categories.length > 0) {
      const categoryValues = data.categories
        .map(c => `(${esc(c.id)}, ${esc(c.title)}, ${c.dhikr_count})`)
        .join(',\n');
      await db.execAsync(
        `INSERT INTO adhkar_categories (id, title, dhikr_count) VALUES ${categoryValues};`,
      );
    }

    // Collect all unique tags and category-tag links
    const tagSet = new Set<string>();
    const categoryTagLinks: Array<{categoryId: string; tagName: string}> = [];
    for (const category of data.categories) {
      for (const tagName of category.broad_tags) {
        tagSet.add(tagName);
        categoryTagLinks.push({categoryId: category.id, tagName});
      }
    }

    // Batch insert tags
    if (tagSet.size > 0) {
      const tagValues = [...tagSet].map(t => `(${esc(t)})`).join(',');
      await db.execAsync(`INSERT INTO adhkar_tags (name) VALUES ${tagValues};`);
    }

    // Get tag IDs for linking (single query)
    const allTags = (await db.getAllAsync(
      'SELECT id, name FROM adhkar_tags',
    )) as Array<{id: number; name: string}>;
    const tagIdMap = new Map(allTags.map(t => [t.name, t.id]));

    // Batch insert category-tag links
    if (categoryTagLinks.length > 0) {
      const linkValues = categoryTagLinks
        .map(link => {
          const tagId = tagIdMap.get(link.tagName);
          return tagId != null ? `(${esc(link.categoryId)}, ${tagId})` : null;
        })
        .filter(Boolean)
        .join(',');
      if (linkValues) {
        await db.execAsync(
          `INSERT OR IGNORE INTO category_tags (category_id, tag_id) VALUES ${linkValues};`,
        );
      }
    }

    // Batch insert adhkar in chunks of ~100 to avoid SQL size limits
    const CHUNK_SIZE = 100;
    for (let i = 0; i < data.adhkar.length; i += CHUNK_SIZE) {
      const chunk = data.adhkar.slice(i, i + CHUNK_SIZE);
      const adhkarValues = chunk
        .map(
          d =>
            `(${esc(d.id)}, ${esc(d.category_id)}, ${esc(d.arabic)}, ${esc(
              d.translation,
            )}, ${esc(d.transliteration)}, ${esc(d.instruction)}, ${
              d.repeat_count
            }, ${esc(d.audio_file)}, ${d.order_index})`,
        )
        .join(',\n');
      await db.execAsync(
        `INSERT INTO adhkar (id, category_id, arabic, translation, transliteration, instruction, repeat_count, audio_file, sort_order) VALUES ${adhkarValues};`,
      );
    }
  }

  // Delete and reinsert super categories. Runs inside the caller's
  // transaction.
  private async writeSuperCategories(
    db: SQLite.SQLiteDatabase,
    dhikrIdsBySuperId: Readonly<Record<string, readonly string[]>>,
    audioOverridesBySuperId: Readonly<
      Record<string, Readonly<Record<string, string>>>
    >,
  ): Promise<void> {
    // Define all super categories (Main)
    // Bento layout pattern - Left: 1, 2, 3, 1... (last=1) | Right: 1, 3, 1, 2... (last=2)
    const mainAdhkar = [
      {
        id: 'morning-adhkar',
        title: 'Morning',
        arabic_title: 'أذكار الصباح',
        color: '#F59E0B',
        height_multiplier: 1,
        column: 'left',
        sort_order: 1,
        section: 'main',
        category_ids: ['27'],
      },
      {
        id: 'evening-adhkar',
        title: 'Evening',
        arabic_title: 'أذكار المساء',
        color: '#4F46E5',
        height_multiplier: 1,
        column: 'right',
        sort_order: 1,
        section: 'main',
        category_ids: ['27'],
      },
      {
        id: 'salah',
        title: 'Salah',
        arabic_title: 'أذكار الصلاة',
        color: '#059669',
        height_multiplier: 2,
        column: 'left',
        sort_order: 2,
        section: 'main',
        category_ids: ['16', '17', '18', '19', '20', '21', '22', '23', '24'],
      },
      {
        id: 'before-sleep',
        title: 'Before Sleep',
        arabic_title: 'أذكار النوم',
        color: '#6366F1',
        height_multiplier: 3,
        column: 'right',
        sort_order: 2,
        section: 'main',
        category_ids: ['28', '29', '30', '31'],
      },
      {
        id: 'after-salah',
        title: 'After Salah',
        arabic_title: 'أذكار بعد الصلاة',
        color: '#10B981',
        height_multiplier: 3,
        column: 'left',
        sort_order: 3,
        section: 'main',
        category_ids: ['25', '32', '33'],
      },
      {
        id: 'waking-up',
        title: 'Waking Up',
        arabic_title: 'الاستيقاظ',
        color: '#F97316',
        height_multiplier: 1,
        column: 'right',
        sort_order: 3,
        section: 'main',
        category_ids: ['1'],
      },
      {
        id: 'salawat',
        title: 'Salawat',
        arabic_title: 'الصلاة على النبي',
        color: '#EC4899',
        height_multiplier: 1,
        column: 'left',
        sort_order: 4,
        section: 'main',
        category_ids: ['107'],
      },
      {
        id: 'praises-of-allah',
        title: 'Praises of Allah',
        arabic_title: 'الحمد والثناء',
        color: '#8B5CF6',
        height_multiplier: 2,
        column: 'right',
        sort_order: 4,
        section: 'main',
        category_ids: ['130', '131'],
      },
      {
        id: 'istighfar',
        title: 'Istighfar',
        arabic_title: 'الاستغفار',
        color: '#06B6D4',
        height_multiplier: 2,
        column: 'left',
        sort_order: 5,
        section: 'main',
        category_ids: ['44', '129'],
      },
      {
        id: 'nightmares',
        title: 'Nightmares',
        arabic_title: 'الكوابيس',
        color: '#7C3AED',
        height_multiplier: 3,
        column: 'right',
        sort_order: 5,
        section: 'main',
        category_ids: ['31'],
      },
      {
        id: 'protection-of-iman',
        title: 'Protection of Iman',
        arabic_title: 'حماية الإيمان',
        color: '#7C3AED',
        height_multiplier: 1,
        column: 'left',
        sort_order: 6,
        section: 'main',
        category_ids: ['40', '42', '45', '88', '92', '94', '128'],
      },
      {
        id: 'difficulties-happiness',
        title: 'Difficulties & Happiness',
        arabic_title: 'الشدة والفرح',
        color: '#F59E0B',
        height_multiplier: 2,
        column: 'right',
        sort_order: 6,
        section: 'main',
        category_ids: [
          '34',
          '35',
          '43',
          '46',
          '82',
          '106',
          '122',
          '123',
          '126',
        ],
      },
      {
        id: 'quranic-duas',
        title: 'Quranic Duas',
        arabic_title: 'أدعية قرآنية',
        color: '#0D9488',
        height_multiplier: 2,
        column: 'left',
        sort_order: 7,
        section: 'main',
        category_ids: ['quranic-duas'],
      },
    ];

    // Define all super categories (Other)
    // Bento layout pattern - Left: 1, 2, 3, 1... (last=1) | Right: 1, 3, 1, 2... (last=2)
    const otherAdhkar = [
      {
        id: 'names-of-allah',
        title: '99 Names of Allah',
        arabic_title: 'أسماء الله الحسنى',
        color: '#8B5CF6',
        height_multiplier: 2,
        column: 'left',
        sort_order: 0,
        section: 'other',
        category_ids: ['names-of-allah'],
      },
      {
        id: 'clothes',
        title: 'Clothes',
        arabic_title: 'اللباس',
        color: '#6366F1',
        height_multiplier: 1,
        column: 'left',
        sort_order: 1,
        section: 'other',
        category_ids: ['2', '3', '4', '5'],
      },
      {
        id: 'lavatory-wudu',
        title: 'Lavatory & Wudu',
        arabic_title: 'الخلاء والوضوء',
        color: '#6B7280',
        height_multiplier: 1,
        column: 'right',
        sort_order: 1,
        section: 'other',
        category_ids: ['6', '7', '8', '9'],
      },
      {
        id: 'adhan-masjid',
        title: 'Adhan & Masjid',
        arabic_title: 'الأذان والمسجد',
        color: '#059669',
        height_multiplier: 2,
        column: 'left',
        sort_order: 2,
        section: 'other',
        category_ids: ['12', '13', '14', '15'],
      },
      {
        id: 'home',
        title: 'Home',
        arabic_title: 'المنزل',
        color: '#F97316',
        height_multiplier: 3,
        column: 'right',
        sort_order: 2,
        section: 'other',
        category_ids: ['10', '11', '97', '98', '132'],
      },
      {
        id: 'istikharah',
        title: 'Istikharah',
        arabic_title: 'الاستخارة',
        color: '#8B5CF6',
        height_multiplier: 2,
        column: 'left',
        sort_order: 3,
        section: 'other',
        category_ids: ['26'],
      },
      {
        id: 'gatherings',
        title: 'Gatherings',
        arabic_title: 'المجالس',
        color: '#EC4899',
        height_multiplier: 1,
        column: 'right',
        sort_order: 3,
        section: 'other',
        category_ids: ['84', '85'],
      },
      {
        id: 'food-drink',
        title: 'Food & Drink',
        arabic_title: 'الطعام والشراب',
        color: '#EF4444',
        height_multiplier: 1,
        column: 'left',
        sort_order: 4,
        section: 'other',
        category_ids: ['68', '69', '70', '71', '72', '73', '74', '75', '76'],
      },
      {
        id: 'travel',
        title: 'Travel',
        arabic_title: 'السفر',
        color: '#F59E0B',
        height_multiplier: 2,
        column: 'right',
        sort_order: 4,
        section: 'other',
        category_ids: [
          '95',
          '96',
          '99',
          '100',
          '101',
          '102',
          '103',
          '104',
          '105',
        ],
      },
      {
        id: 'nature',
        title: 'Nature',
        arabic_title: 'الطبيعة',
        color: '#06B6D4',
        height_multiplier: 2,
        column: 'left',
        sort_order: 5,
        section: 'other',
        category_ids: ['61', '62', '63', '64', '65', '66', '67', '110', '111'],
      },
      {
        id: 'social-interactions',
        title: 'Social Interactions',
        arabic_title: 'التعاملات الاجتماعية',
        color: '#EC4899',
        height_multiplier: 3,
        column: 'right',
        sort_order: 5,
        section: 'other',
        category_ids: [
          '36',
          '37',
          '38',
          '39',
          '77',
          '78',
          '86',
          '87',
          '89',
          '90',
          '91',
          '93',
          '108',
          '109',
          '112',
          '113',
          '114',
          '127',
        ],
      },
      {
        id: 'hajj-umrah',
        title: 'Hajj & Umrah',
        arabic_title: 'الحج والعمرة',
        color: '#F59E0B',
        height_multiplier: 2,
        column: 'left',
        sort_order: 6,
        section: 'other',
        category_ids: ['115', '116', '117', '118', '119', '120', '121'],
      },
      {
        id: 'marriage-children',
        title: 'Marriage & Children',
        arabic_title: 'الزواج والأولاد',
        color: '#EC4899',
        height_multiplier: 1,
        column: 'right',
        sort_order: 6,
        section: 'other',
        category_ids: ['47', '48', '79', '80', '81'],
      },
      {
        id: 'death',
        title: 'Death',
        arabic_title: 'الموت',
        color: '#6B7280',
        height_multiplier: 1,
        column: 'left',
        sort_order: 7,
        section: 'other',
        category_ids: [
          '51',
          '52',
          '53',
          '54',
          '55',
          '56',
          '57',
          '58',
          '59',
          '60',
        ],
      },
      {
        id: 'ruqyah-illness',
        title: 'Ruqyah & Illness',
        arabic_title: 'الرقية والمرض',
        color: '#10B981',
        height_multiplier: 3,
        column: 'right',
        sort_order: 7,
        section: 'other',
        category_ids: ['49', '50', '83', '124', '125'],
      },
      {
        id: 'money-shopping',
        title: 'Money & Shopping',
        arabic_title: 'المال والتسوق',
        color: '#F97316',
        height_multiplier: 1,
        column: 'left',
        sort_order: 8,
        section: 'other',
        category_ids: ['41'],
      },
    ];

    const allSuperCategories = [...mainAdhkar, ...otherAdhkar];

    // Clear and batch insert all super categories
    const superValues = allSuperCategories
      .map(cat => {
        const dhikrIds = dhikrIdsBySuperId[cat.id];
        const audioOverrides = audioOverridesBySuperId[cat.id];
        return `(${esc(cat.id)}, ${esc(cat.title)}, ${esc(
          cat.arabic_title,
        )}, ${esc(cat.color)}, ${cat.height_multiplier}, ${esc(cat.column)}, ${
          cat.sort_order
        }, ${esc(cat.section)}, ${esc(JSON.stringify(cat.category_ids))}, ${
          dhikrIds ? esc(JSON.stringify(dhikrIds)) : 'NULL'
        }, ${audioOverrides ? esc(JSON.stringify(audioOverrides)) : 'NULL'})`;
      })
      .join(',\n');

    await db.execAsync(`
      DELETE FROM super_categories;
      INSERT INTO super_categories (id, title, arabic_title, color, height_multiplier, column, sort_order, section, category_ids, dhikr_ids, audio_overrides)
      VALUES ${superValues};
    `);
  }

  // Close database
  async close(): Promise<void> {
    if (this.db) {
      await this.db.closeAsync();
      this.db = null;
      this.initPromise = null;
    }
  }
}

// Export singleton instance
export const adhkarDatabaseService = new AdhkarDatabaseService();
