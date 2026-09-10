/**
 * Migrate reciter avatars from Wasabi (`s3.us-east-1.wasabisys.com/qariah-storage.xyz/prod/...`)
 * to Cloudflare R2 at `reciters/{slug}/photo.{ext}`, then rewrite
 * `assets/data/catalog.json` `image_url` fields to point at the R2 paths via
 * the `new.qariah-storage.xyz` custom domain.
 *
 * Why this matters:
 * - Sprint 5 S5.2 swapped the AUDIO CDN to R2 + custom domain. The reciter
 *   avatars are still on the old Wasabi CDN. Wasabi access still works as of
 *   Sprint 5 close (verified) but is inappropriate for App Store distribution
 *   (cross-origin, non-Qariah-controlled, may go away).
 * - Per Sprint 5 retro line 85 ("the 67 reciter avatars should also live on R2
 *   + serve via new.qariah-storage.xyz; ~half a day").
 *
 * Usage:
 *   set -a && source .env.local && set +a
 *   npx tsx scripts/migrate-reciter-images-to-r2.ts            # dry-run, lists planned uploads
 *   npx tsx scripts/migrate-reciter-images-to-r2.ts --apply    # upload + rewrite catalog
 *   npx tsx scripts/migrate-reciter-images-to-r2.ts --apply --reciter "Maryam Amir"
 *
 * Behavior:
 * - Reads catalog.json. Walks each reciter, parses slug from `rewayat[0].server`
 *   (e.g., `https://new.qariah-storage.xyz/reciters/maryam-amir/hafs` → slug
 *   `maryam-amir`).
 * - Skips reciters with `image_url === null` (no avatar to migrate).
 * - Skips reciters whose `image_url` already points at the R2 custom domain
 *   (idempotent re-runs).
 * - Downloads bytes via HTTPS, sniffs magic bytes to determine real format
 *   (JPEG / PNG / WebP / GIF), uploads to `reciters/{slug}/photo.{ext}` with
 *   the matching content-type. HEAD-then-skip for any key already in R2.
 * - In `--apply` mode, rewrites catalog `image_url` values + writes catalog.json.
 *
 * Sprint 6 — companion to `scripts/migrate-v3-to-r2.ts` (audio).
 */

import * as fs from 'fs';
import * as path from 'path';
import * as https from 'https';
import {
  S3Client,
  PutObjectCommand,
  HeadObjectCommand,
} from '@aws-sdk/client-s3';
import {NodeHttpHandler} from '@smithy/node-http-handler';

// ─── Env ─────────────────────────────────────────────────────────────────────

interface Env {
  CF_ACCT_ID: string;
  CF_ACCESS_ID: string;
  CF_SECRET_KEY: string;
  CF_BUCKET: string;
}

function loadEnv(): Env {
  const envPath = path.join(__dirname, '..', '.env.local');
  const env: Record<string, string> = {};
  if (fs.existsSync(envPath)) {
    const text = fs.readFileSync(envPath, 'utf8');
    for (const raw of text.split(/\r?\n/)) {
      const line = raw.trim();
      if (!line || line.startsWith('#') || line.startsWith('--')) continue;
      const m = line.match(/^([A-Z0-9_]+)\s*[:=]\s*(.+)$/);
      if (m) env[m[1]] = m[2].trim();
    }
  }
  const get = (k: string, fallback?: string): string => {
    const v = process.env[k] ?? env[k] ?? fallback;
    if (!v) throw new Error(`Missing env var: ${k}`);
    return v;
  };
  return {
    CF_ACCT_ID: get('CF_ACCT_ID'),
    CF_ACCESS_ID: get('CF_ACCESS_ID'),
    CF_SECRET_KEY: get('CF_SECRET_KEY'),
    CF_BUCKET: get('CF_BUCKET'),
  };
}

// ─── R2 custom domain (catalog target rewrite) ───────────────────────────────

const R2_DOMAIN = 'new.qariah-storage.xyz';
const R2_PREFIX = `https://${R2_DOMAIN}/`;

// ─── Catalog parsing ─────────────────────────────────────────────────────────

interface CatalogReciter {
  id: string;
  name: string;
  date: string | null;
  image_url: string | null;
  recitationsCount?: number | null;
  rewayat: Array<{server: string; [k: string]: unknown}>;
}

function parseSlugFromServer(server: string): string | null {
  // server: https://new.qariah-storage.xyz/reciters/maryam-amir/hafs
  // older variants may be on s3.us-east-1.wasabisys.com or pub-*.r2.dev
  const m = server.match(/\/reciters\/([^/]+)\//);
  return m ? m[1] : null;
}

// ─── Magic-byte sniff (image formats) ────────────────────────────────────────

interface SniffedFormat {
  ext: 'jpg' | 'png' | 'webp' | 'gif' | 'unknown';
  contentType: string;
}

function sniffImageFormat(buf: Buffer): SniffedFormat {
  if (buf.length < 12)
    return {ext: 'unknown', contentType: 'application/octet-stream'};
  // JPEG: FF D8 FF
  if (buf[0] === 0xff && buf[1] === 0xd8 && buf[2] === 0xff) {
    return {ext: 'jpg', contentType: 'image/jpeg'};
  }
  // PNG: 89 50 4E 47 0D 0A 1A 0A
  if (
    buf[0] === 0x89 &&
    buf[1] === 0x50 &&
    buf[2] === 0x4e &&
    buf[3] === 0x47 &&
    buf[4] === 0x0d &&
    buf[5] === 0x0a &&
    buf[6] === 0x1a &&
    buf[7] === 0x0a
  ) {
    return {ext: 'png', contentType: 'image/png'};
  }
  // WebP: 'RIFF' .... 'WEBP'
  if (
    buf.subarray(0, 4).toString('ascii') === 'RIFF' &&
    buf.subarray(8, 12).toString('ascii') === 'WEBP'
  ) {
    return {ext: 'webp', contentType: 'image/webp'};
  }
  // GIF: 'GIF87a' or 'GIF89a'
  if (
    buf
      .subarray(0, 6)
      .toString('ascii')
      .match(/^GIF8[79]a$/)
  ) {
    return {ext: 'gif', contentType: 'image/gif'};
  }
  return {ext: 'unknown', contentType: 'application/octet-stream'};
}

// ─── HTTP download ───────────────────────────────────────────────────────────

function httpGetBuffer(url: string, redirectsLeft = 5): Promise<Buffer> {
  return new Promise((resolve, reject) => {
    const req = https.get(url, res => {
      const status = res.statusCode ?? 0;
      if ([301, 302, 303, 307, 308].includes(status)) {
        const loc = res.headers.location;
        if (!loc || redirectsLeft <= 0) {
          reject(new Error(`Redirect with no Location or too many: ${url}`));
          return;
        }
        res.resume();
        const next = new URL(loc, url).toString();
        httpGetBuffer(next, redirectsLeft - 1).then(resolve, reject);
        return;
      }
      if (status < 200 || status >= 300) {
        reject(new Error(`HTTP ${status} on ${url}`));
        return;
      }
      const chunks: Buffer[] = [];
      res.on('data', (c: Buffer) => chunks.push(c));
      res.on('end', () => resolve(Buffer.concat(chunks)));
      res.on('error', reject);
    });
    req.on('error', reject);
    req.setTimeout(30_000, () => {
      req.destroy(new Error(`Timeout: ${url}`));
    });
  });
}

// ─── R2 client + ops ─────────────────────────────────────────────────────────

function r2Client(env: Env): S3Client {
  return new S3Client({
    region: 'auto',
    endpoint: `https://${env.CF_ACCT_ID}.r2.cloudflarestorage.com`,
    credentials: {
      accessKeyId: env.CF_ACCESS_ID,
      secretAccessKey: env.CF_SECRET_KEY,
    },
    // Sprint 6 (S6.5) — explicit timeout ceilings (see migrate-v3-to-r2.ts).
    requestHandler: new NodeHttpHandler({
      requestTimeout: 60_000,
      connectionTimeout: 30_000,
    }),
  });
}

async function r2Has(
  client: S3Client,
  bucket: string,
  key: string,
): Promise<boolean> {
  try {
    await client.send(new HeadObjectCommand({Bucket: bucket, Key: key}));
    return true;
  } catch (e: unknown) {
    const err = e as {$metadata?: {httpStatusCode?: number}};
    if (err.$metadata?.httpStatusCode === 404) return false;
    throw e;
  }
}

async function r2Put(
  client: S3Client,
  bucket: string,
  key: string,
  body: Buffer,
  contentType: string,
): Promise<void> {
  await client.send(
    new PutObjectCommand({
      Bucket: bucket,
      Key: key,
      Body: body,
      ContentType: contentType,
      CacheControl: 'public, max-age=31536000, immutable',
    }),
  );
}

// ─── Plan + execute ──────────────────────────────────────────────────────────

interface PlannedMigration {
  reciterIndex: number; // index into the catalog array
  reciterName: string;
  slug: string;
  sourceUrl: string; // current image_url
  reason: 'skip-already-r2' | 'skip-no-url' | 'skip-no-slug' | 'migrate';
}

function planMigrations(
  catalog: CatalogReciter[],
  reciterFilter?: string,
): PlannedMigration[] {
  const plans: PlannedMigration[] = [];
  for (let i = 0; i < catalog.length; i++) {
    const r = catalog[i];
    if (
      reciterFilter &&
      !r.name.toLowerCase().includes(reciterFilter.toLowerCase())
    ) {
      continue;
    }
    if (!r.image_url) {
      plans.push({
        reciterIndex: i,
        reciterName: r.name,
        slug: '',
        sourceUrl: '',
        reason: 'skip-no-url',
      });
      continue;
    }
    if (r.image_url.startsWith(R2_PREFIX)) {
      const slug = parseSlugFromServer(r.image_url) ?? '';
      plans.push({
        reciterIndex: i,
        reciterName: r.name,
        slug,
        sourceUrl: r.image_url,
        reason: 'skip-already-r2',
      });
      continue;
    }
    const firstServer = r.rewayat?.[0]?.server;
    const slug = firstServer ? parseSlugFromServer(firstServer) : null;
    if (!slug) {
      plans.push({
        reciterIndex: i,
        reciterName: r.name,
        slug: '',
        sourceUrl: r.image_url,
        reason: 'skip-no-slug',
      });
      continue;
    }
    plans.push({
      reciterIndex: i,
      reciterName: r.name,
      slug,
      sourceUrl: r.image_url,
      reason: 'migrate',
    });
  }
  return plans;
}

async function migrateOne(
  plan: PlannedMigration,
  catalog: CatalogReciter[],
  client: S3Client,
  bucket: string,
  apply: boolean,
): Promise<{
  newUrl: string | null;
  uploaded: boolean;
  skipped: 'existing' | null;
}> {
  const buf = await httpGetBuffer(plan.sourceUrl);
  const sniff = sniffImageFormat(buf);
  if (sniff.ext === 'unknown') {
    throw new Error(
      `Unrecognized image bytes for ${plan.reciterName} (${buf.length} bytes from ${plan.sourceUrl})`,
    );
  }
  const key = `reciters/${plan.slug}/photo.${sniff.ext}`;
  const newUrl = `${R2_PREFIX}${key}`;

  if (!apply) {
    return {newUrl, uploaded: false, skipped: null};
  }

  const exists = await r2Has(client, bucket, key);
  if (!exists) {
    await r2Put(client, bucket, key, buf, sniff.contentType);
  }
  catalog[plan.reciterIndex].image_url = newUrl;
  return {newUrl, uploaded: !exists, skipped: exists ? 'existing' : null};
}

// ─── Main ────────────────────────────────────────────────────────────────────

async function main(): Promise<void> {
  const args = process.argv.slice(2);
  const apply = args.includes('--apply');
  const reciterArgIdx = args.indexOf('--reciter');
  const reciterFilter =
    reciterArgIdx >= 0 ? args[reciterArgIdx + 1] : undefined;

  const catalogPath = path.join(
    __dirname,
    '..',
    'assets',
    'data',
    'catalog.json',
  );
  const catalog: CatalogReciter[] = JSON.parse(
    fs.readFileSync(catalogPath, 'utf8'),
  );

  console.log(`Mode: ${apply ? 'APPLY' : 'DRY-RUN'}`);
  console.log(`Catalog: ${catalogPath} (${catalog.length} reciters)`);
  if (reciterFilter) console.log(`Reciter filter: ${reciterFilter}`);
  console.log('');

  const plans = planMigrations(catalog, reciterFilter);
  const toMigrate = plans.filter(p => p.reason === 'migrate');
  const skipNoUrl = plans.filter(p => p.reason === 'skip-no-url');
  const skipAlreadyR2 = plans.filter(p => p.reason === 'skip-already-r2');
  const skipNoSlug = plans.filter(p => p.reason === 'skip-no-slug');

  console.log(
    `Planned: ${toMigrate.length} migrate, ${skipAlreadyR2.length} already-R2, ${skipNoUrl.length} no-url, ${skipNoSlug.length} no-slug`,
  );
  if (skipNoSlug.length > 0) {
    console.log('\nSlug-resolution failures:');
    for (const p of skipNoSlug) {
      console.log(`  - ${p.reciterName}: image_url=${p.sourceUrl}`);
    }
  }

  if (!apply) {
    console.log('\nFirst 10 planned migrations:');
    for (const p of toMigrate.slice(0, 10)) {
      console.log(`  - ${p.reciterName} (${p.slug}) ← ${p.sourceUrl}`);
    }
    console.log(
      '\nDry run. Re-run with --apply to actually migrate + rewrite catalog.',
    );
    return;
  }

  const env = loadEnv();
  const client = r2Client(env);

  let uploadedCount = 0;
  let alreadyExistedCount = 0;
  const failures: Array<{reciterName: string; error: string}> = [];

  for (let i = 0; i < toMigrate.length; i++) {
    const plan = toMigrate[i];
    process.stdout.write(
      `[${i + 1}/${toMigrate.length}] ${plan.reciterName} (${plan.slug}) … `,
    );
    try {
      const result = await migrateOne(
        plan,
        catalog,
        client,
        env.CF_BUCKET,
        true,
      );
      if (result.uploaded) {
        uploadedCount++;
        console.log(`uploaded → ${result.newUrl}`);
      } else if (result.skipped === 'existing') {
        alreadyExistedCount++;
        console.log(`already in R2 (rewrote URL)`);
      }
    } catch (e: unknown) {
      const err = e as Error;
      console.log(`FAILED: ${err.message}`);
      failures.push({reciterName: plan.reciterName, error: err.message});
    }
  }

  // Write catalog back regardless of failures (any successful URL rewrites land).
  fs.writeFileSync(catalogPath, JSON.stringify(catalog, null, 2));
  console.log(`\nCatalog rewritten: ${catalogPath}`);

  console.log(`\nSummary:`);
  console.log(`  Migrated (uploaded): ${uploadedCount}`);
  console.log(`  Already in R2:        ${alreadyExistedCount}`);
  console.log(`  Failed:               ${failures.length}`);
  if (failures.length > 0) {
    for (const f of failures) {
      console.log(`    - ${f.reciterName}: ${f.error}`);
    }
    process.exit(1);
  }
}

main().catch(e => {
  console.error(e);
  process.exit(1);
});
