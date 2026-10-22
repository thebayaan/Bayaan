/**
 * Sprint 11 (S11.1) — Offline v1 → v2 user-state migration extractor.
 *
 * READ-ONLY against api-v2 MongoDB. Never writes to the database; never calls
 * api-v2 HTTP endpoints. Reads `users` + `favourites` collections, maps to the
 * canonical QariahUserStateV1 schema (services/userState/schema.ts), and uploads
 * one JSON per email-group to R2 at the PRIMARY key:
 *
 *     migrations/v1/{sha256(normalize(email))}.json
 *
 * Plus a SECONDARY mirror per legacy User._id in the same group, at:
 *
 *     migrations/v1/by-legacy-id/{userId}.json
 *
 * The secondary index supports Option α (Sprint 12+ Cloudflare Worker that lets
 * Apple-relay-tail users self-serve restore via email-OTP verification, since
 * their relay email won't match their post-fork sign-in email).
 *
 * Idempotent: re-runs are safe (HeadObject before PutObject; --force overrides).
 *
 * Usage:
 *   npx tsx scripts/extract-v1-migration.ts --dry-run [--limit N]
 *     # Connects, transforms, prints 10 sample JSONs + manifest stats to stdout.
 *     # No R2 writes.
 *
 *   npx tsx scripts/extract-v1-migration.ts [--limit N] [--force]
 *     # Real run. Uploads to R2. Writes manifest at migrations/v1/_manifest.json.
 *     # --force re-writes existing R2 keys (default: skip).
 *
 *   npx tsx scripts/extract-v1-migration.ts --print-only
 *     # Same as dry-run but ALSO writes all transformed JSONs to $TMPDIR/v1-migration-out/
 *     # for offline inspection of the entire set.
 *
 * Env (from .env.db + .env.local):
 *   MONGO_URL              read-only mongodb connection string
 *   CF_ACCT_ID             Cloudflare account id
 *   CF_ACCESS_ID           R2 S3-API access key id
 *   CF_SECRET_KEY          R2 S3-API secret access key
 *   CF_MIGRATION_BUCKET    Private R2 bucket name (e.g. qariah-user-migration)
 */

import {createHash} from 'node:crypto';
import {readFileSync, mkdirSync, writeFileSync} from 'node:fs';
import {resolve} from 'node:path';
import {tmpdir} from 'node:os';

// Temp output honours TMPDIR; a hardcoded /tmp is denied under the agent sandbox.
const V1_MIGRATION_OUT_DIR = resolve(tmpdir(), 'v1-migration-out');
import {Db, MongoClient, ObjectId} from 'mongodb';
import {
  S3Client,
  HeadObjectCommand,
  PutObjectCommand,
} from '@aws-sdk/client-s3';
import {NodeHttpHandler} from '@smithy/node-http-handler';
import {
  QariahUserStateV1,
  QariahUserStateV1Schema,
  emptyQariahUserStateV1,
  FavoriteReciter,
  FavoriteSurah,
  FavoriteRecitation,
} from '../services/userState/schema';

// ── Args ───────────────────────────────────────────────────────────────────

const args = process.argv.slice(2);
const DRY_RUN = args.includes('--dry-run');
const PRINT_ONLY = args.includes('--print-only');
const FORCE = args.includes('--force');
const LIMIT = (() => {
  const i = args.indexOf('--limit');
  if (i === -1) return Infinity;
  const n = Number(args[i + 1]);
  return Number.isFinite(n) ? n : Infinity;
})();

console.log(
  `mode: ${DRY_RUN ? 'DRY-RUN' : PRINT_ONLY ? 'PRINT-ONLY' : 'REAL'}${LIMIT < Infinity ? ` limit=${LIMIT}` : ''}${FORCE ? ' force' : ''}`,
);

// ── Env loader ─────────────────────────────────────────────────────────────

function loadEnv(): Record<string, string> {
  const merged: Record<string, string> = {};
  for (const path of ['.env.db', '.env.local']) {
    try {
      const raw = readFileSync(resolve(process.cwd(), path), 'utf8');
      for (const line of raw.split('\n')) {
        if (!line || line.startsWith('#') || !line.includes('=')) continue;
        const i = line.indexOf('=');
        merged[line.slice(0, i).trim()] = line
          .slice(i + 1)
          .trim()
          .replace(/^["']|["']$/g, '');
      }
    } catch {
      /* file missing — keep going */
    }
  }
  return merged;
}

const env = loadEnv();
const need = (k: string): string => {
  const v = env[k];
  if (!v) {
    console.error(`Missing required env var: ${k}`);
    process.exit(2);
  }
  return v;
};

const MONGO_URL = need('MONGO_URL');
const CF_ACCT_ID = need('CF_ACCT_ID');
const CF_ACCESS_ID = need('CF_ACCESS_ID');
const CF_SECRET_KEY = need('CF_SECRET_KEY');
const CF_MIGRATION_BUCKET = env.CF_MIGRATION_BUCKET || 'qariah-user-migration';

// ── v2 catalog: build reciter-name → slug map + surah-name → number map ────

interface V2Reciter {
  id: string;
  name: string;
  image_url: string;
  rewayat: Array<{name: string}>;
}

function loadV2ReciterMap(): Map<string, {slug: string; name: string}> {
  const catalog: V2Reciter[] = JSON.parse(
    readFileSync('assets/data/catalog.json', 'utf8'),
  );
  const m = new Map<string, {slug: string; name: string}>();
  for (const r of catalog) {
    // Extract slug from image_url like https://new.qariah-storage.xyz/reciters/maryam-amir/photo.jpg
    const slugMatch = r.image_url.match(/\/reciters\/([^/]+)\//);
    const slug = slugMatch ? slugMatch[1] : null;
    if (!slug) continue;
    const key = normalizeName(r.name);
    m.set(key, {slug, name: r.name});
  }
  return m;
}

function normalizeName(s: string): string {
  return s
    .toLowerCase()
    .normalize('NFKD')
    .replace(/[̀-ͯ]/g, '') // strip accents
    .replace(/[^a-z0-9]+/g, '');
}

interface SurahRecord {
  id: number;
  name: string;
}

function loadSurahNameMapFromV2(): Map<string, number> {
  // Fallback only: parse data/surahData.ts statically. v1 spellings often differ
  // (Al-Fatiha vs Al-Fatihah), so we also pull from the api-v2 `suwars` collection
  // at runtime (loadSurahNameMapFromMongo) which carries the exact v1 strings.
  const src = readFileSync('data/surahData.ts', 'utf8');
  const surahs: SurahRecord[] = [];
  const re = /\{[^{}]*id:\s*(\d+)[^{}]*name:\s*'([^']+)'/gs;
  let mm: RegExpExecArray | null;
  while ((mm = re.exec(src)) !== null) {
    surahs.push({id: Number(mm[1]), name: mm[2]});
  }
  const map = new Map<string, number>();
  for (const s of surahs) {
    map.set(normalizeName(s.name), s.id);
  }
  return map;
}

async function loadSurahNameMapFromMongo(db: Db): Promise<Map<string, number>> {
  // Pulls 114 docs from `suwars`; uses each `index` (1-114) + `title` (v1 spelling).
  const docs = await db
    .collection<{index: number; title: string}>('suwars')
    .find({})
    .project({index: 1, title: 1})
    .toArray();
  const map = new Map<string, number>();
  for (const d of docs) {
    if (d.title && Number.isFinite(d.index))
      map.set(normalizeName(d.title), d.index);
  }
  return map;
}

// ── Hash helper ────────────────────────────────────────────────────────────

function emailHashKey(email: string): string {
  return createHash('sha256').update(email.trim().toLowerCase()).digest('hex');
}

// ── Legacy types (minimal — only fields we touch) ──────────────────────────

interface LegacyUser {
  _id: ObjectId;
  email?: string;
  first_name?: string;
  last_name?: string;
  social_media_type?: string;
  createdAt?: Date;
  updatedAt?: Date;
}

interface LegacyFavourite {
  _id: ObjectId;
  user: ObjectId | string;
  type: 'UsersEntity' | 'SurahEntity' | 'RecitationsEntity' | 'MushafEntity';
  data: any;
  created_at?: string | Date;
}

// ── Transform: legacy user + favourites → QariahUserStateV1 ────────────────

interface TransformContext {
  reciterMap: Map<string, {slug: string; name: string}>;
  surahMap: Map<string, number>;
  stats: ExtractionStats;
}

interface ExtractionStats {
  usersProcessed: number;
  usersWithFavorites: number;
  usersUploaded: number;
  /** Count of by-legacy-id/{userId}.json keys written (one per legacy User._id in each email-group). */
  legacyIdKeysUploaded: number;
  usersSkippedNoEmail: number;
  usersSkippedNoFavorites: number;
  appleRelayUsersInActiveSet: number;
  emailCollisions: number;
  favoritesByType: Record<string, number>;
  reciterSlugMisses: Map<string, number>;
  surahMisses: Map<string, number>;
  nullSurahNumDropped: number;
}

function freshStats(): ExtractionStats {
  return {
    usersProcessed: 0,
    usersWithFavorites: 0,
    usersUploaded: 0,
    legacyIdKeysUploaded: 0,
    usersSkippedNoEmail: 0,
    usersSkippedNoFavorites: 0,
    appleRelayUsersInActiveSet: 0,
    emailCollisions: 0,
    favoritesByType: {
      UsersEntity: 0,
      SurahEntity: 0,
      RecitationsEntity: 0,
      MushafEntity: 0,
    },
    reciterSlugMisses: new Map(),
    surahMisses: new Map(),
    nullSurahNumDropped: 0,
  };
}

function transformUser(
  user: LegacyUser,
  favourites: LegacyFavourite[],
  ctx: TransformContext,
): QariahUserStateV1 {
  const state = emptyQariahUserStateV1('v1-extractor', '');
  // ISO timestamps for "addedAt" — prefer fav.created_at (Mongoose Date), fall back to
  // the ObjectId's embedded timestamp (always present), then user.created_at, then now.
  const tsOf = (f: LegacyFavourite): string => {
    if (f.created_at) return new Date(f.created_at).toISOString();
    if (f._id && typeof (f._id as any).getTimestamp === 'function') {
      return (f._id as any).getTimestamp().toISOString();
    }
    if (user.createdAt) return new Date(user.createdAt).toISOString();
    return new Date().toISOString();
  };

  for (const fav of favourites) {
    ctx.stats.favoritesByType[fav.type] =
      (ctx.stats.favoritesByType[fav.type] ?? 0) + 1;

    if (fav.type === 'UsersEntity') {
      const d = fav.data ?? {};
      const name = d.name ?? '';
      const slugInfo = ctx.reciterMap.get(normalizeName(name));
      if (!slugInfo)
        ctx.stats.reciterSlugMisses.set(
          name,
          (ctx.stats.reciterSlugMisses.get(name) ?? 0) + 1,
        );
      const reciter: FavoriteReciter = {
        legacyId: String(d._id ?? ''),
        slug: slugInfo?.slug ?? null,
        name,
        addedAt: tsOf(fav),
      };
      state.favorites.reciters.push(reciter);
    } else if (fav.type === 'SurahEntity') {
      const d = fav.data ?? {};
      // SurahEntity is the api-v2 Suwar document embedded:
      //   { index: 1-114, title: 'Al-Baqara', titleAr, place, type, count, juz, ... }
      const num = Number(
        d.index ?? d.no ?? d.surah_no ?? d.surahNum ?? d.number,
      );
      if (Number.isFinite(num) && num >= 1 && num <= 114) {
        state.favorites.surahs.push({surahNumber: num, addedAt: tsOf(fav)});
      } else {
        // Try map from embedded title/name
        const surahName: string = d.title ?? d.surah ?? d.name ?? '';
        const mapped = ctx.surahMap.get(normalizeName(surahName));
        if (mapped) {
          state.favorites.surahs.push({
            surahNumber: mapped,
            addedAt: tsOf(fav),
          });
        } else {
          ctx.stats.surahMisses.set(
            surahName || '(no title field)',
            (ctx.stats.surahMisses.get(surahName || '(no title field)') ?? 0) +
              1,
          );
        }
      }
    } else if (fav.type === 'RecitationsEntity') {
      const d = fav.data ?? {};
      const reciterName = d.reciter_info?.name ?? '';
      const reciterSlug =
        ctx.reciterMap.get(normalizeName(reciterName))?.slug ?? null;
      if (!reciterSlug) {
        ctx.stats.reciterSlugMisses.set(
          reciterName,
          (ctx.stats.reciterSlugMisses.get(reciterName) ?? 0) + 1,
        );
      }
      // Surah number: prefer d.surahNum; fall back to name mapping.
      let surahNumber: number | null =
        Number.isFinite(d.surahNum) && d.surahNum >= 1 && d.surahNum <= 114
          ? d.surahNum
          : null;
      if (surahNumber === null) {
        const mapped = ctx.surahMap.get(normalizeName(d.surah ?? ''));
        if (mapped) surahNumber = mapped;
      }
      if (surahNumber === null) {
        ctx.stats.nullSurahNumDropped++;
        // Still emit with surahNumber=null per schema (it allows null).
      }
      const rewayah: string = d.recitation_style?.name ?? '';
      const recitation: FavoriteRecitation = {
        legacyId: String(d._id ?? ''),
        legacyReciterId: String(d.reciter ?? ''),
        reciterSlug,
        reciterName,
        surahNumber,
        surahName: d.surah ?? '',
        rewayah,
        addedAt: tsOf(fav),
      };
      state.favorites.recitations.push(recitation);
    } else if (fav.type === 'MushafEntity') {
      // MushafEntity = a Quran position (juz / sura_no / page). v2 doesn't have a generic
      // "mushaf bookmarks" surface yet. Map sura_no → SurahEntity favorite if available.
      const d = fav.data ?? {};
      const num = Number(d.sura_no);
      if (Number.isFinite(num) && num >= 1 && num <= 114) {
        state.favorites.surahs.push({surahNumber: num, addedAt: tsOf(fav)});
      }
      // Else: drop. Juz/page-level bookmarks are out of v2 scope.
    }
  }

  // De-dupe favorites by stable key.
  state.favorites.reciters = uniqBy(
    state.favorites.reciters,
    r => r.slug ?? r.legacyId,
  );
  state.favorites.surahs = uniqBy(state.favorites.surahs, s =>
    String(s.surahNumber),
  );
  state.favorites.recitations = uniqBy(
    state.favorites.recitations,
    r => r.legacyId,
  );

  return state;
}

function uniqBy<T>(arr: T[], keyFn: (t: T) => string): T[] {
  const seen = new Set<string>();
  const out: T[] = [];
  for (const x of arr) {
    const k = keyFn(x);
    if (seen.has(k)) continue;
    seen.add(k);
    out.push(x);
  }
  return out;
}

// ── Email reconciliation: merge multi-social legacy users by normalized email ─

function groupUsersByEmail(users: LegacyUser[]): Map<string, LegacyUser[]> {
  const m = new Map<string, LegacyUser[]>();
  for (const u of users) {
    const email = (u.email ?? '').trim().toLowerCase();
    if (!email) continue;
    if (!m.has(email)) m.set(email, []);
    m.get(email)!.push(u);
  }
  return m;
}

// ── Main extraction ────────────────────────────────────────────────────────

async function main(): Promise<void> {
  const t0 = Date.now();

  // 1. Build reciter map from v2 catalog (filesystem).
  console.log('Loading v2 catalog reciter map...');
  const reciterMap = loadV2ReciterMap();
  console.log(`  reciter map: ${reciterMap.size} entries`);

  // 2. Connect to MongoDB.
  console.log('Connecting to MongoDB...');
  const client = new MongoClient(MONGO_URL, {
    serverSelectionTimeoutMS: 15_000,
    readPreference: 'secondaryPreferred',
  });
  await client.connect();
  const dbName = new URL(
    MONGO_URL.replace(/^mongodb(\+srv)?:\/\//, 'https://'),
  ).pathname.replace(/^\//, '');
  const db: Db = client.db(dbName);
  console.log(`  connected (${dbName}) in ${Date.now() - t0}ms`);

  // 2b. Build surah-name map: prefer the api-v2 `suwars` collection (exact v1 spellings);
  // fall back to v2's surahData.ts for any title that's not in suwars.
  console.log('Loading surah name map...');
  const surahMapFromMongo = await loadSurahNameMapFromMongo(db);
  const surahMapFromV2 = loadSurahNameMapFromV2();
  const surahMap = new Map<string, number>(surahMapFromV2);
  for (const [k, v] of surahMapFromMongo) surahMap.set(k, v); // mongo wins on conflict
  console.log(
    `  surah map: ${surahMap.size} entries  (${surahMapFromMongo.size} from suwars, ${surahMapFromV2.size} from v2 fallback)`,
  );

  // 3. Build the set of (userId → favourites[]). Stream favourites; group in mem (~8k docs, small).
  console.log('Loading favourites collection (full)...');
  const favs = await db
    .collection<LegacyFavourite>('favourites')
    .find({})
    .toArray();
  console.log(`  loaded ${favs.length} favourites`);

  const favsByUser = new Map<string, LegacyFavourite[]>();
  for (const f of favs) {
    const k = String(f.user);
    if (!favsByUser.has(k)) favsByUser.set(k, []);
    favsByUser.get(k)!.push(f);
  }
  console.log(`  ${favsByUser.size} distinct users with >=1 favourite`);

  // 4. Pull only the users that have favourites.
  const userIds = [...favsByUser.keys()]
    .filter(s => /^[a-f0-9]{24}$/i.test(s))
    .map(s => new ObjectId(s));
  console.log(`Loading ${userIds.length} users with favourites...`);
  const users = await db
    .collection<LegacyUser>('users')
    .find({_id: {$in: userIds}})
    .toArray();
  console.log(
    `  loaded ${users.length} users (vs. ${userIds.length} requested — ${userIds.length - users.length} missing)`,
  );

  // 5. Group by email; transform each email-group into one canonical JSON.
  const byEmail = groupUsersByEmail(users);
  let usersWithEmail = 0;
  let usersWithoutEmail = 0;
  for (const u of users) {
    if (u.email) usersWithEmail++;
    else usersWithoutEmail++;
  }
  console.log(
    `  ${usersWithEmail} with email · ${usersWithoutEmail} without email (skipped — no migration key)`,
  );

  const stats = freshStats();
  stats.usersProcessed = users.length;
  stats.usersWithFavorites = favsByUser.size;
  stats.usersSkippedNoEmail = usersWithoutEmail;

  const ctx: TransformContext = {reciterMap, surahMap, stats};

  // 6. R2 client (if real run).
  const r2 = new S3Client({
    region: 'auto',
    endpoint: `https://${CF_ACCT_ID}.r2.cloudflarestorage.com`,
    credentials: {accessKeyId: CF_ACCESS_ID, secretAccessKey: CF_SECRET_KEY},
    requestHandler: new NodeHttpHandler({
      requestTimeout: 60_000,
      connectionTimeout: 30_000,
    }),
  });

  // 7. Build per-email-group canonical state + upload (or print).
  const samples: QariahUserStateV1[] = [];
  let processed = 0;
  for (const [email, group] of byEmail) {
    if (processed >= LIMIT) break;

    if (group.length > 1) stats.emailCollisions++;
    if (/@privaterelay\.appleid\.com$/i.test(email))
      stats.appleRelayUsersInActiveSet++;

    // Aggregate favourites across the email-group's legacy users.
    const allFavs: LegacyFavourite[] = [];
    for (const u of group) {
      const userFavs = favsByUser.get(String(u._id)) ?? [];
      allFavs.push(...userFavs);
    }
    if (allFavs.length === 0) {
      stats.usersSkippedNoFavorites++;
      continue;
    }

    // Merge user metadata: prefer the one with the latest updatedAt.
    const primary = [...group].sort((a, b) => {
      const ta = new Date(a.updatedAt ?? a.createdAt ?? 0).getTime();
      const tb = new Date(b.updatedAt ?? b.createdAt ?? 0).getTime();
      return tb - ta;
    })[0];

    const state = transformUser(primary, allFavs, ctx);

    // Skip if transform yielded nothing useful (all favorites filtered).
    const totalFavs =
      state.favorites.reciters.length +
      state.favorites.surahs.length +
      state.favorites.recitations.length;
    if (totalFavs === 0) {
      stats.usersSkippedNoFavorites++;
      continue;
    }

    // Validate against schema (defensive).
    const parsed = QariahUserStateV1Schema.safeParse(state);
    if (!parsed.success) {
      console.error(
        `  [WARN] schema validation failed for email-hash ${emailHashKey(email).slice(0, 8)}…`,
      );
      console.error(
        `         ${parsed.error.issues
          .slice(0, 3)
          .map(i => i.path.join('.') + ': ' + i.message)
          .join('; ')}`,
      );
      continue;
    }

    if (samples.length < 10) samples.push(parsed.data);

    if (DRY_RUN) {
      processed++;
      continue;
    }

    if (PRINT_ONLY) {
      mkdirSync(V1_MIGRATION_OUT_DIR, {recursive: true});
      const key = emailHashKey(email);
      writeFileSync(
        resolve(V1_MIGRATION_OUT_DIR, `${key}.json`),
        JSON.stringify(parsed.data, null, 2),
      );
      processed++;
      continue;
    }

    // Real upload — PRIMARY email-hash key.
    const key = `migrations/v1/${emailHashKey(email)}.json`;
    const payload = JSON.stringify(parsed.data);
    let primaryExists = false;
    if (!FORCE) {
      try {
        await r2.send(
          new HeadObjectCommand({Bucket: CF_MIGRATION_BUCKET, Key: key}),
        );
        primaryExists = true;
      } catch (err: any) {
        if (err.$metadata?.httpStatusCode !== 404 && err.name !== 'NotFound') {
          console.error(`  [WARN] head failed for ${key}: ${err.name}`);
        }
      }
    }
    if (!primaryExists) {
      await r2.send(
        new PutObjectCommand({
          Bucket: CF_MIGRATION_BUCKET,
          Key: key,
          Body: payload,
          ContentType: 'application/json',
        }),
      );
    }
    stats.usersUploaded++; // count as covered (whether freshly uploaded or pre-existing)

    // Pre-emptive secondary index: one key per legacy User._id in this email-group.
    // Supports Option α (email-verified lookup Worker, Sprint 12+): the Worker takes a
    // claimed email, verifies via OTP, looks up matching legacy users via api-v2 (or by
    // pre-emptively-uploaded index), and serves the by-legacy-id payload. Same content
    // as the email-hash key — just a second addressable name. Apple-relay users whose
    // privaterelay.appleid.com email doesn't match their current QF/Qariah sign-in
    // email can self-serve restore via this path.
    for (const u of group) {
      const legacyKey = `migrations/v1/by-legacy-id/${String(u._id)}.json`;
      if (!FORCE) {
        try {
          await r2.send(
            new HeadObjectCommand({
              Bucket: CF_MIGRATION_BUCKET,
              Key: legacyKey,
            }),
          );
          stats.legacyIdKeysUploaded++;
          continue;
        } catch (err: any) {
          if (
            err.$metadata?.httpStatusCode !== 404 &&
            err.name !== 'NotFound'
          ) {
            console.error(`  [WARN] head failed for ${legacyKey}: ${err.name}`);
          }
        }
      }
      await r2.send(
        new PutObjectCommand({
          Bucket: CF_MIGRATION_BUCKET,
          Key: legacyKey,
          Body: payload,
          ContentType: 'application/json',
        }),
      );
      stats.legacyIdKeysUploaded++;
    }

    processed++;
    if (processed % 100 === 0)
      console.log(
        `  uploaded ${processed}/${byEmail.size} (${Math.round((processed / Math.min(byEmail.size, LIMIT)) * 100)}%)`,
      );
  }

  // 8. Manifest.
  const manifest = {
    extractedAt: new Date().toISOString(),
    extractorVersion: 'v1.0.0',
    schemaVersion: 1 as const,
    mode: DRY_RUN ? 'dry-run' : PRINT_ONLY ? 'print-only' : 'real',
    limit: LIMIT === Infinity ? null : LIMIT,
    stats: {
      ...stats,
      reciterSlugMisses: Object.fromEntries(
        [...stats.reciterSlugMisses].sort((a, b) => b[1] - a[1]).slice(0, 30),
      ),
      surahMisses: Object.fromEntries(
        [...stats.surahMisses].sort((a, b) => b[1] - a[1]).slice(0, 30),
      ),
    },
  };

  console.log('\n── MANIFEST ──');
  console.log(JSON.stringify(manifest, null, 2));

  if (DRY_RUN || PRINT_ONLY) {
    console.log('\n── SAMPLE OUTPUTS (first 3 of 10 captured) ──');
    for (const s of samples.slice(0, 3)) {
      console.log(JSON.stringify(s, null, 2));
      console.log('---');
    }
  } else {
    // Upload manifest to R2.
    await r2.send(
      new PutObjectCommand({
        Bucket: CF_MIGRATION_BUCKET,
        Key: 'migrations/v1/_manifest.json',
        Body: JSON.stringify(manifest, null, 2),
        ContentType: 'application/json',
      }),
    );
    console.log('\n✓ Manifest uploaded to migrations/v1/_manifest.json');
  }

  await client.close();
  console.log(`\n✓ Done in ${Math.round((Date.now() - t0) / 1000)}s`);
}

main().catch(err => {
  console.error('FATAL:', err);
  process.exit(1);
});
