#!/usr/bin/env node
/**
 * Sprint 28 — one-shot: migrate the remaining Wasabi-hosted reciter photos
 * into the R2 `qariah-audio` bucket and repoint their catalog `image_url`
 * to the legacy R2 host (`new.qariah-storage.xyz/reciters/{slug}/photo.jpg`).
 *
 * Why: 4 reciters still carried `image_url` on *.wasabisys.com — outside the
 * R2 bucket the media proxy fronts. They'd stay publicly reachable even after
 * the bucket goes private (gating gap). This consolidates them onto R2 so the
 * proxy can gate them too.
 *
 * The catalog content stays on the LEGACY host (new.qariah-storage.xyz) — that
 * JSON is shared between prod (default-off) and the media-beta build. The beta
 * build's env (EXPO_PUBLIC_CATALOG_URL=media + audioStreamProxy seam) redirects
 * to media at runtime; prod keeps reading the legacy host. Keeping the shared
 * catalog on legacy keeps prod OFF the unproven proxy during the soak.
 *
 * Writes the full Sprint-16 chokepoint 4-key bundle (live → versioned history
 * → version pointer → audit log) so versioning stays consistent. Idempotent:
 * re-running finds no remaining wasabi URLs and no-ops.
 *
 * Run from the sprint-28 worktree with .env.local sourced:
 *   set -a; source .env.local; set +a
 *   ACTOR_EMAIL=<your-ops-email> node scripts/migrate-wasabi-photos-to-r2.mjs
 * The R2 key needs Object Read & Write on qariah-audio AND qariah-backups.
 * `--dry-run` writes nothing and needs neither ACTOR_EMAIL nor qariah-backups.
 */
import {S3Client, PutObjectCommand, GetObjectCommand} from '@aws-sdk/client-s3';
import {readFileSync, writeFileSync} from 'node:fs';

const {CF_ACCT_ID, CF_ACCESS_ID, CF_SECRET_KEY, CF_BUCKET} = process.env;
if (!CF_ACCT_ID || !CF_ACCESS_ID || !CF_SECRET_KEY || !CF_BUCKET) {
  console.error('Missing CF_* env vars (source .env.local first)');
  process.exit(1);
}
// The actor goes ONLY to the private audit log in qariah-backups. qariah-audio
// is public (new.qariah-storage.xyz), so no key in it may name a person. The
// audit log left qariah-audio on 2026-09-26, after it leaked staff emails.
const DRY_RUN = process.argv.includes('--dry-run');
const ACTOR_EMAIL = process.env.ACTOR_EMAIL;
if (!ACTOR_EMAIL && !DRY_RUN) {
  console.error(
    'Missing ACTOR_EMAIL (your ops email; it goes only to the private audit log)',
  );
  process.exit(1);
}
const AUDIT_BUCKET = process.env.AUDIT_BUCKET ?? 'qariah-backups';
const AUDIT_KEY = process.env.AUDIT_KEY ?? 'audit/audit-log.ndjson';
if (AUDIT_BUCKET === CF_BUCKET) {
  console.error(`AUDIT_BUCKET must not be ${CF_BUCKET}: that bucket is public`);
  process.exit(1);
}
const PUBLIC_HOST = process.env.CDN_DOMAIN ?? 'new.qariah-storage.xyz';

const s3 = new S3Client({
  region: 'auto',
  endpoint: `https://${CF_ACCT_ID}.r2.cloudflarestorage.com`,
  credentials: {accessKeyId: CF_ACCESS_ID, secretAccessKey: CF_SECRET_KEY},
});

async function getJSON(key) {
  const r = await s3.send(new GetObjectCommand({Bucket: CF_BUCKET, Key: key}));
  return JSON.parse(await r.Body.transformToString('utf-8'));
}
async function getText(key, bucket = CF_BUCKET) {
  try {
    const r = await s3.send(new GetObjectCommand({Bucket: bucket, Key: key}));
    return await r.Body.transformToString('utf-8');
  } catch (e) {
    if (e.name === 'NoSuchKey') return '';
    throw e;
  }
}
async function put(key, body, contentType, cacheControl, bucket = CF_BUCKET) {
  await s3.send(
    new PutObjectCommand({
      Bucket: bucket,
      Key: key,
      Body: body,
      ContentType: contentType,
      CacheControl: cacheControl,
    }),
  );
}

if (!DRY_RUN) {
  // Fail before any catalog write if this token cannot read AND write the
  // private audit bucket. (An R2 token scoped to qariah-audio only gets 403
  // here.) The probe is one fixed key that each run overwrites.
  await getText(AUDIT_KEY, AUDIT_BUCKET);
  await put(
    `${AUDIT_KEY}.write-probe`,
    new Date().toISOString(),
    'text/plain',
    'no-store',
    AUDIT_BUCKET,
  );
}

// LIVE catalog is the single source of truth.
const reciters = await getJSON('catalog/catalog-v1.json');
if (!Array.isArray(reciters)) throw new Error('catalog is not a bare array');

const wasabi = reciters.filter(
  r => typeof r.image_url === 'string' && r.image_url.includes('wasabi'),
);
console.log(`Found ${wasabi.length} reciter(s) with Wasabi image_url:`);
for (const r of wasabi)
  console.log(`  - ${r.slug}: ${r.image_url.split('?')[0]}`);
if (wasabi.length === 0) {
  console.log('Nothing to migrate. Exiting.');
  process.exit(0);
}

const ts = Date.now();
const migrated = []; // {slug, newUrl}
for (const r of wasabi) {
  const srcUrl = r.image_url; // full URL incl. ?v=
  const key = `reciters/${r.slug}/photo.jpg`;
  process.stdout.write(`Downloading ${r.slug} … `);
  const resp = await fetch(srcUrl);
  if (!resp.ok)
    throw new Error(`download failed for ${r.slug}: HTTP ${resp.status}`);
  const buf = Buffer.from(await resp.arrayBuffer());
  console.log(`${buf.length} bytes → R2 ${key}`);
  if (!DRY_RUN)
    await put(key, buf, 'image/jpeg', 'public, max-age=31536000, immutable');
  const newUrl = `https://${PUBLIC_HOST}/${key}?v=${ts}`;
  r.image_url = newUrl;
  migrated.push({slug: r.slug, newUrl});
}

if (DRY_RUN) {
  console.log(
    '\n[dry-run] would write catalog v-bump + bundled update. No R2 writes done.',
  );
  process.exit(0);
}

// ---- 4-key chokepoint write ----
const versionDoc = await getJSON('catalog/catalog-version.json').catch(() => ({
  version: 0,
}));
const prevVersion = versionDoc.version ?? 0;
const newVersion = prevVersion + 1;
console.log(`\nCatalog version: ${prevVersion} → ${newVersion}`);

const bodyJson = JSON.stringify(reciters, null, 2);
await put(
  'catalog/catalog-v1.json',
  bodyJson,
  'application/json',
  'no-cache, max-age=0',
);
console.log(`PUT catalog/catalog-v1.json (${bodyJson.length} bytes)`);

const historyKey = `catalog/history/v${newVersion}.json`;
await put(
  historyKey,
  bodyJson,
  'application/json',
  'public, max-age=31536000, immutable',
);
console.log(`PUT ${historyKey}`);

const newVersionDoc = {
  version: newVersion,
  updated_at: new Date().toISOString(),
  url: `https://${PUBLIC_HOST}/${historyKey}`, // legacy host — shared/prod-safe
};
await put(
  'catalog/catalog-version.json',
  JSON.stringify(newVersionDoc, null, 2),
  'application/json',
  'no-cache, max-age=0',
);
console.log(`PUT catalog/catalog-version.json → v${newVersion}`);

const auditEntry = {
  ts: new Date().toISOString(),
  actor: ACTOR_EMAIL,
  action: 'bootstrap',
  target: 'catalog',
  detail: `Sprint 28 — migrated ${migrated.length} Wasabi reciter photo(s) into R2 + repointed image_url to ${PUBLIC_HOST}: ${migrated.map(m => m.slug).join(', ')}. Closes the asset-gating Wasabi gap.`,
  version_before: prevVersion,
  version_after: newVersion,
};
const prevAudit = await getText(AUDIT_KEY, AUDIT_BUCKET);
await put(
  AUDIT_KEY,
  prevAudit + JSON.stringify(auditEntry) + '\n',
  'application/x-ndjson',
  'no-cache, max-age=0',
  AUDIT_BUCKET,
);
console.log(`APPEND ${AUDIT_BUCKET}/${AUDIT_KEY}`);

// ---- update bundled fallback (surgical: only the migrated slugs) ----
const bundledPath = 'assets/data/catalog.json';
const bundled = JSON.parse(readFileSync(bundledPath, 'utf-8'));
let bundledTouched = 0;
const bySlug = new Map(migrated.map(m => [m.slug, m.newUrl]));
for (const r of bundled) {
  if (bySlug.has(r.slug)) {
    r.image_url = bySlug.get(r.slug);
    bundledTouched++;
  }
}
writeFileSync(bundledPath, JSON.stringify(bundled, null, 2) + '\n');
console.log(`Updated ${bundledTouched} entr(ies) in ${bundledPath}`);

console.log(
  '\nDone. Remember to bump DATA_VERSION in services/dataService.ts.',
);
