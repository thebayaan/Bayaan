import * as SQLite from 'expo-sqlite';

export interface UserPlaylist {
  id: string;
  name: string;
  description?: string;
  color: string;
  createdAt: number;
  updatedAt: number;
  itemCount: number;
}

export interface PlaylistItem {
  id: string;
  playlistId: string;
  surahId: string;
  reciterId: string;
  rewayatId?: string;
  orderIndex: number;
  addedAt: number;
  userRecitationId?: string;
}

// Database row types
interface PlaylistRow {
  id: string;
  name: string;
  description: string | null;
  color: string;
  created_at: number;
  updated_at: number;
  item_count: number;
}

interface PlaylistItemRow {
  id: string;
  playlist_id: string;
  surah_id: string;
  reciter_id: string;
  rewayat_id: string | null;
  order_index: number;
  added_at: number;
  user_recitation_id: string | null;
}

interface MaxOrderRow {
  max_order: number | null;
}

/** A playlist as account sync writes it (see replacePlaylistFromSync). */
export interface SyncedPlaylist {
  name: string;
  color: string;
  description: string | null;
  createdAt: number;
  items: {surahId: string; reciterId: string; rewayatId: string}[];
}

class DatabaseService {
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
        this.db = await SQLite.openDatabaseAsync('playlists.db');
        await this.createTables();
      } catch (error) {
        console.error('Failed to initialize database:', error);
        // A failure in the schema step (a locked file fails at the first
        // statement) comes after the open. Kept, the handle made the retry
        // return at `if (this.db)` without creating the tables.
        const db = this.db;
        this.db = null;
        await db?.closeAsync().catch(() => undefined);
        this.initPromise = null; // Reset on error so it can be retried
        throw error;
      }
    })();

    return this.initPromise;
  }

  // @ai-start
  // Tail of the writes. withTransactionAsync is not exclusive: there is one
  // connection, so a second transaction started while one is open fails at
  // BEGIN, and its ROLLBACK then undoes the first one's work. Two saves in
  // the same tick (a double tap) used to leave neither. Every write
  // therefore starts once the one before it is done, as in
  // VerseAnnotationDatabaseService.
  private writeQueue: Promise<unknown> = Promise.resolve();

  private serializeWrite<T>(write: () => Promise<T>): Promise<T> {
    const result = this.writeQueue.then(write, write);
    this.writeQueue = result.catch(() => undefined);
    return result;
  }

  /** A transaction that waits its turn behind the writes issued before it. */
  private writeTransaction(
    db: SQLite.SQLiteDatabase,
    task: () => Promise<void>,
  ): Promise<void> {
    return this.serializeWrite(() => db.withTransactionAsync(task));
  }
  // @ai-end

  // Create tables
  private async createTables(): Promise<void> {
    if (!this.db) throw new Error('Database not initialized');

    // Enable WAL mode for better concurrent access
    await this.db.execAsync('PRAGMA journal_mode = WAL;');

    // Create playlists table
    await this.db.execAsync(`
      CREATE TABLE IF NOT EXISTS user_playlists (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        description TEXT,
        color TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      );
    `);

    // Create playlist items table
    await this.db.execAsync(`
      CREATE TABLE IF NOT EXISTS playlist_items (
        id TEXT PRIMARY KEY,
        playlist_id TEXT NOT NULL,
        surah_id TEXT NOT NULL,
        reciter_id TEXT NOT NULL,
        rewayat_id TEXT,
        order_index INTEGER NOT NULL,
        added_at INTEGER NOT NULL,
        FOREIGN KEY (playlist_id) REFERENCES user_playlists(id) ON DELETE CASCADE
      );
    `);

    // Migration: add user_recitation_id column if it doesn't exist
    try {
      await this.db.execAsync(
        `ALTER TABLE playlist_items ADD COLUMN user_recitation_id TEXT;`,
      );
    } catch {
      // Column already exists
    }

    // Create indexes for better performance
    await this.db.execAsync(`
      CREATE INDEX IF NOT EXISTS idx_playlist_items_playlist_id
      ON playlist_items(playlist_id);
    `);

    await this.db.execAsync(`
      CREATE INDEX IF NOT EXISTS idx_playlist_items_order 
      ON playlist_items(playlist_id, order_index);
    `);
  }

  // Playlist operations
  async createPlaylist(
    playlist: Omit<UserPlaylist, 'itemCount'>,
  ): Promise<void> {
    if (!this.db) throw new Error('Database not initialized');

    const db = this.db;
    await this.writeTransaction(db, async () => {
      // @ai
      await db.runAsync(
        `INSERT INTO user_playlists (id, name, description, color, created_at, updated_at) 
         VALUES (?, ?, ?, ?, ?, ?)`,
        [
          playlist.id,
          playlist.name,
          playlist.description || null,
          playlist.color,
          playlist.createdAt,
          playlist.updatedAt,
        ],
      );
    });
  }

  // @ai-start
  /** Moves playlist items from one reciter id to another (reciter merges). */
  async remapReciterId(fromId: string, toId: string): Promise<void> {
    if (!this.db) throw new Error('Database not initialized');

    const db = this.db;
    await this.serializeWrite(() =>
      db.runAsync(
        `UPDATE playlist_items SET reciter_id = ? WHERE reciter_id = ?`,
        [toId, fromId],
      ),
    );
  }
  // @ai-end

  // @ai-start
  /**
   * Deletes playlist items of removed reciters (see utils/removedReciters),
   * matched by reciter id or recitation id.
   */
  async deleteReciterItems(
    reciterIds: readonly string[],
    rewayatIds: readonly string[],
  ): Promise<void> {
    if (!this.db) throw new Error('Database not initialized');
    if (reciterIds.length === 0 && rewayatIds.length === 0) return;

    const db = this.db;
    const marks = (n: number) => new Array(n).fill('?').join(', ');
    const clauses: string[] = [];
    if (reciterIds.length)
      clauses.push(`reciter_id IN (${marks(reciterIds.length)})`);
    if (rewayatIds.length)
      clauses.push(`rewayat_id IN (${marks(rewayatIds.length)})`);
    await this.serializeWrite(() =>
      db.runAsync(`DELETE FROM playlist_items WHERE ${clauses.join(' OR ')}`, [
        ...reciterIds,
        ...rewayatIds,
      ]),
    );
  }
  // @ai-end

  async getAllPlaylists(): Promise<UserPlaylist[]> {
    if (!this.db) throw new Error('Database not initialized');

    // Use a single query with LEFT JOIN to get playlists and their item counts
    const playlists = (await this.db.getAllAsync(
      `SELECT 
        p.id, 
        p.name, 
        p.description, 
        p.color, 
        p.created_at, 
        p.updated_at,
        COUNT(pi.id) as item_count
      FROM user_playlists p
      LEFT JOIN playlist_items pi ON p.id = pi.playlist_id
      GROUP BY p.id
      ORDER BY p.updated_at DESC`,
    )) as PlaylistRow[];

    return playlists.map(playlist => ({
      id: playlist.id,
      name: playlist.name,
      description: playlist.description || undefined,
      color: playlist.color,
      createdAt: playlist.created_at,
      updatedAt: playlist.updated_at,
      itemCount: playlist.item_count || 0,
    }));
  }

  async getPlaylist(id: string): Promise<UserPlaylist | null> {
    if (!this.db) throw new Error('Database not initialized');

    // Use a single query with LEFT JOIN to get playlist and its item count
    const playlist = (await this.db.getFirstAsync(
      `SELECT 
        p.id, 
        p.name, 
        p.description, 
        p.color, 
        p.created_at, 
        p.updated_at,
        COUNT(pi.id) as item_count
      FROM user_playlists p
      LEFT JOIN playlist_items pi ON p.id = pi.playlist_id
      WHERE p.id = ?
      GROUP BY p.id`,
      [id],
    )) as PlaylistRow | null;

    if (!playlist) return null;

    return {
      id: playlist.id,
      name: playlist.name,
      description: playlist.description || undefined,
      color: playlist.color,
      createdAt: playlist.created_at,
      updatedAt: playlist.updated_at,
      itemCount: playlist.item_count || 0,
    };
  }

  async updatePlaylist(
    id: string,
    updates: Partial<UserPlaylist>,
  ): Promise<void> {
    if (!this.db) throw new Error('Database not initialized');

    // Map camelCase field names to snake_case column names
    const fieldMapping: Record<string, string> = {
      name: 'name',
      description: 'description',
      color: 'color',
      updatedAt: 'updated_at',
    };

    const setClause = Object.keys(updates)
      .filter(key => key !== 'id' && key !== 'itemCount')
      .map(key => `${fieldMapping[key] || key} = ?`)
      .join(', ');

    if (setClause) {
      const values = Object.keys(updates)
        .filter(key => key !== 'id' && key !== 'itemCount')
        .map(key => updates[key as keyof UserPlaylist])
        .filter(value => value !== undefined);

      const db = this.db;
      await this.writeTransaction(db, async () => {
        // @ai
        await db.runAsync(
          `UPDATE user_playlists SET ${setClause} WHERE id = ?`,
          [...values, id],
        );
      });
    }
  }

  async deletePlaylist(id: string): Promise<void> {
    if (!this.db) throw new Error('Database not initialized');

    try {
      const db = this.db;
      await this.writeTransaction(db, async () => {
        // @ai
        // Delete associated items first (CASCADE should handle this, but be explicit)
        await db.runAsync(`DELETE FROM playlist_items WHERE playlist_id = ?`, [
          id,
        ]);
        // Then delete the playlist
        const result = await db.runAsync(
          `DELETE FROM user_playlists WHERE id = ?`,
          [id],
        );

        // Verify deletion was successful
        if (result.changes === 0) {
          throw new Error(`Playlist with id ${id} not found`);
        }
      });
    } catch (error) {
      console.error('Error deleting playlist:', error);
      throw error;
    }
  }

  // Playlist item operations
  async addPlaylistItem(item: PlaylistItem): Promise<void> {
    if (!this.db) throw new Error('Database not initialized');

    const db = this.db;
    await this.writeTransaction(db, async () => {
      // @ai
      await db.runAsync(
        `INSERT INTO playlist_items (id, playlist_id, surah_id, reciter_id, rewayat_id, order_index, added_at, user_recitation_id)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?)`,
        [
          item.id,
          item.playlistId,
          item.surahId,
          item.reciterId,
          item.rewayatId || null,
          item.orderIndex,
          item.addedAt,
          item.userRecitationId || null,
        ],
      );
    });
  }

  async getPlaylistItems(playlistId: string): Promise<PlaylistItem[]> {
    if (!this.db) throw new Error('Database not initialized');

    const items = (await this.db.getAllAsync(
      `SELECT * FROM playlist_items WHERE playlist_id = ? ORDER BY order_index DESC`,
      [playlistId],
    )) as PlaylistItemRow[];

    return items.map(item => ({
      id: item.id,
      playlistId: item.playlist_id,
      surahId: item.surah_id,
      reciterId: item.reciter_id,
      rewayatId: item.rewayat_id || undefined,
      orderIndex: item.order_index,
      addedAt: item.added_at,
      userRecitationId: item.user_recitation_id || undefined,
    }));
  }

  async removePlaylistItem(itemId: string): Promise<void> {
    if (!this.db) throw new Error('Database not initialized');

    const db = this.db;
    await this.writeTransaction(db, async () => {
      // @ai
      await db.runAsync(`DELETE FROM playlist_items WHERE id = ?`, [itemId]);
    });
  }

  // @ai-start
  /**
   * Removes deleted uploads from every playlist. Returns how many items
   * went, so the caller only refreshes when something changed.
   */
  async removeItemsForUploads(
    userRecitationIds: readonly string[],
  ): Promise<number> {
    if (!this.db) throw new Error('Database not initialized');

    const db = this.db;
    let removed = 0;
    await this.writeTransaction(db, async () => {
      for (const userRecitationId of userRecitationIds) {
        const result = await db.runAsync(
          `DELETE FROM playlist_items WHERE user_recitation_id = ?`,
          [userRecitationId],
        );
        removed += result.changes;
      }
    });
    return removed;
  }
  // @ai-end

  async reorderPlaylistItems(
    playlistId: string,
    itemIds: string[],
  ): Promise<void> {
    if (!this.db) throw new Error('Database not initialized');

    const db = this.db;
    // Use a transaction to update all items at once
    await this.writeTransaction(db, async () => {
      // @ai
      for (let i = 0; i < itemIds.length; i++) {
        const itemId = itemIds[i];
        if (itemId) {
          await db.runAsync(
            `UPDATE playlist_items SET order_index = ? WHERE id = ? AND playlist_id = ?`,
            [i, itemId, playlistId],
          );
        }
      }
    });
  }

  /**
   * Replace a playlist from account sync in one transaction: its details and
   * its synced items, in play order. Items from the user's own uploads only
   * exist on this device, so they are kept after the synced ones. `null`
   * deletes the playlist.
   */
  async replacePlaylistFromSync(
    id: string,
    next: SyncedPlaylist | null,
  ): Promise<void> {
    if (!this.db) throw new Error('Database not initialized');

    const db = this.db;
    await db.withTransactionAsync(async () => {
      if (next === null) {
        await db.runAsync(`DELETE FROM playlist_items WHERE playlist_id = ?`, [
          id,
        ]);
        await db.runAsync(`DELETE FROM user_playlists WHERE id = ?`, [id]);
        return;
      }
      const now = Date.now();
      await db.runAsync(
        `INSERT INTO user_playlists (id, name, description, color, created_at, updated_at)
         VALUES (?, ?, ?, ?, ?, ?)
         ON CONFLICT(id) DO UPDATE SET
           name = excluded.name,
           description = excluded.description,
           color = excluded.color,
           created_at = excluded.created_at,
           updated_at = excluded.updated_at`,
        [id, next.name, next.description, next.color, next.createdAt, now],
      );
      const uploads = (await db.getAllAsync(
        `SELECT * FROM playlist_items
         WHERE playlist_id = ? AND user_recitation_id IS NOT NULL
         ORDER BY order_index DESC`,
        [id],
      )) as PlaylistItemRow[];
      await db.runAsync(
        `DELETE FROM playlist_items
         WHERE playlist_id = ? AND user_recitation_id IS NULL`,
        [id],
      );
      // Items list in descending order_index, so the first gets the highest.
      const total = next.items.length + uploads.length;
      for (const [index, item] of next.items.entries()) {
        await db.runAsync(
          `INSERT INTO playlist_items (id, playlist_id, surah_id, reciter_id, rewayat_id, order_index, added_at, user_recitation_id)
           VALUES (?, ?, ?, ?, ?, ?, ?, NULL)`,
          [
            `item_${now}_${index}`,
            id,
            item.surahId,
            item.reciterId,
            item.rewayatId || null,
            total - 1 - index,
            now,
          ],
        );
      }
      for (const [index, upload] of uploads.entries()) {
        await db.runAsync(
          `UPDATE playlist_items SET order_index = ? WHERE id = ?`,
          [uploads.length - 1 - index, upload.id],
        );
      }
    });
  }

  // Get next order index for a playlist
  async getNextOrderIndex(playlistId: string): Promise<number> {
    if (!this.db) throw new Error('Database not initialized');

    const result = (await this.db.getFirstAsync(
      `SELECT MAX(order_index) as max_order FROM playlist_items WHERE playlist_id = ?`,
      [playlistId],
    )) as MaxOrderRow | null;

    return (result?.max_order ?? -1) + 1;
  }

  // Close database
  async close(): Promise<void> {
    if (this.db) {
      await this.db.closeAsync();
      this.db = null;
    }
  }
}

// Export singleton instance
export const databaseService = new DatabaseService();
