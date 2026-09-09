#!/usr/bin/env node
/**
 * Sprint 19 — write the full Sprint-16 chokepoint 4-key bundle for the
 * v1 recitations backfill. Bypasses the ops-console API (this is a one-shot
 * schema migration, not an admin write) but preserves the contract:
 *
 *   1. catalog/catalog-v1.json           (live, no-cache)
 *   2. catalog/history/v{N}.json         (immutable, year-cache)
 *   3. catalog/catalog-version.json      (no-cache; cheap poll)
 *   4. catalog/audit-log.ndjson          (append)
 *
 * Run AFTER `v1-recitations-backfill-apply.mjs` (which mutates the local
 * `assets/data/catalog.json`).
 */
import {S3Client, PutObjectCommand, GetObjectCommand} from '@aws-sdk/client-s3';
import {readFileSync} from 'node:fs';

const {CF_ACCT_ID, CF_ACCESS_ID, CF_SECRET_KEY, CF_BUCKET} = process.env;
if (!CF_ACCT_ID || !CF_ACCESS_ID || !CF_SECRET_KEY || !CF_BUCKET) {
  console.error('Missing CF_* env vars (source .env.local first)');
  process.exit(1);
}

const ACTOR_EMAIL = process.env.ACTOR_EMAIL ?? 'omarzarka@gmail.com';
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

async function getText(key) {
  try {
    const r = await s3.send(
      new GetObjectCommand({Bucket: CF_BUCKET, Key: key}),
    );
    return await r.Body.transformToString('utf-8');
  } catch (e) {
    if (e.name === 'NoSuchKey') return '';
    throw e;
  }
}

async function put(key, body, contentType, cacheControl) {
  await s3.send(
    new PutObjectCommand({
      Bucket: CF_BUCKET,
      Key: key,
      Body: body,
      ContentType: contentType,
      CacheControl: cacheControl,
    }),
  );
}

// Read local backfilled catalog.
const localCatalog = readFileSync('assets/data/catalog.json', 'utf-8');
const reciters = JSON.parse(localCatalog);
if (!Array.isArray(reciters))
  throw new Error('local catalog is not a bare array');

// Read current version.
const versionDoc = await getJSON('catalog/catalog-version.json').catch(() => ({
  version: 0,
}));
const prevVersion = versionDoc.version ?? 0;
const newVersion = prevVersion + 1;
console.log(`Previous version: ${prevVersion}  →  New: ${newVersion}`);

// Stats for audit log + console.
const reciterCount = reciters.length;
let totalRewayat = 0;
let totalSurahMetadata = 0;
let totalPartial = 0;
for (const r of reciters) {
  for (const rw of r.rewayat ?? []) {
    totalRewayat++;
    for (const m of rw.surah_metadata ?? []) {
      totalSurahMetadata++;
      if (!m.is_full) totalPartial++;
    }
  }
}
console.log(
  `Reciters: ${reciterCount}  Rewayat: ${totalRewayat}  surah_metadata: ${totalSurahMetadata} (${totalPartial} partial)`,
);

const bodyJson = JSON.stringify(reciters, null, 2);

// 1. Live pointer.
await put(
  'catalog/catalog-v1.json',
  bodyJson,
  'application/json',
  'no-cache, max-age=0',
);
console.log(`PUT catalog/catalog-v1.json (${bodyJson.length} bytes)`);

// 2. Immutable history snapshot.
const historyKey = `catalog/history/v${newVersion}.json`;
await put(
  historyKey,
  bodyJson,
  'application/json',
  'public, max-age=31536000, immutable',
);
console.log(`PUT ${historyKey}`);

// 3. Version pointer.
const newVersionDoc = {
  version: newVersion,
  updated_at: new Date().toISOString(),
  actor_email: ACTOR_EMAIL,
  url: `https://${PUBLIC_HOST}/${historyKey}`,
};
await put(
  'catalog/catalog-version.json',
  JSON.stringify(newVersionDoc, null, 2),
  'application/json',
  'no-cache, max-age=0',
);
console.log(`PUT catalog/catalog-version.json → v${newVersion}`);

// 4. Audit log append.
const auditEntry = {
  ts: new Date().toISOString(),
  actor: ACTOR_EMAIL,
  action: 'bootstrap',
  target: 'catalog',
  detail: `Sprint 19 v1 recitations is_full/range backfill — ${reciterCount} reciters, ${totalRewayat} rewayat, ${totalSurahMetadata} surah_metadata rows (${totalPartial} partial). Source: v1 Mongo recitations collection joined via reciter name + recitation_style FK + surah index.`,
  version_before: prevVersion,
  version_after: newVersion,
};
const prevAudit = await getText('catalog/audit-log.ndjson');
const nextAudit = prevAudit + JSON.stringify(auditEntry) + '\n';
await put(
  'catalog/audit-log.ndjson',
  nextAudit,
  'application/x-ndjson',
  'no-cache, max-age=0',
);
console.log(`APPEND catalog/audit-log.ndjson`);

console.log('\nBundle write complete.');
console.log(`Live:    https://${PUBLIC_HOST}/catalog/catalog-v1.json`);
console.log(`History: ${newVersionDoc.url}`);
console.log(`Version: https://${PUBLIC_HOST}/catalog/catalog-version.json`);
