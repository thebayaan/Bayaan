#!/usr/bin/env node
/**
 * Sprint 19 — one-shot: append `?v={ts}` to every reciter's `image_url`
 * in the live catalog so CDN / browser / expo-image caches re-fetch fresh
 * bytes for any already-uploaded-but-stale photos. Idempotent — strips any
 * existing `?v=` first.
 *
 * Writes the full Sprint-16 chokepoint 4-key bundle so versioning + audit
 * log stay consistent.
 */
import {S3Client, PutObjectCommand, GetObjectCommand} from '@aws-sdk/client-s3';

const {CF_ACCT_ID, CF_ACCESS_ID, CF_SECRET_KEY, CF_BUCKET} = process.env;
if (!CF_ACCT_ID || !CF_ACCESS_ID || !CF_SECRET_KEY || !CF_BUCKET) {
  console.error('Missing CF_* env vars (source .env.local first)');
  process.exit(1);
}
// The actor goes ONLY to the private audit log in qariah-backups. qariah-audio
// is public (new.qariah-storage.xyz), so no key in it may name a person. The
// audit log left qariah-audio on 2026-09-26, after it leaked staff emails.
const ACTOR_EMAIL = process.env.ACTOR_EMAIL;
if (!ACTOR_EMAIL) {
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

// Fetch LIVE catalog from R2 (single source of truth; don't trust local file).
const reciters = await getJSON('catalog/catalog-v1.json');
if (!Array.isArray(reciters)) throw new Error('catalog is not a bare array');

const versionDoc = await getJSON('catalog/catalog-version.json').catch(() => ({
  version: 0,
}));
const prevVersion = versionDoc.version ?? 0;
const newVersion = prevVersion + 1;
console.log(`Previous version: ${prevVersion}  →  New: ${newVersion}`);

const ts = Date.now();
let touched = 0;
let skipped = 0;
for (const r of reciters) {
  if (!r.image_url || typeof r.image_url !== 'string') {
    skipped++;
    continue;
  }
  const clean = r.image_url.split('?')[0];
  r.image_url = `${clean}?v=${ts}`;
  touched++;
}
console.log(`Touched: ${touched}  Skipped (no image_url): ${skipped}`);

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
  url: `https://${PUBLIC_HOST}/${historyKey}`,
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
  detail: `Sprint 19 photo URL cache-bust — appended ?v=${ts} to ${touched} reciter image_urls (server fix in functions/api/reciters/[id]/photo/commit.ts makes this automatic for future uploads).`,
  version_before: prevVersion,
  version_after: newVersion,
};
const prevAudit = await getText(AUDIT_KEY, AUDIT_BUCKET);
const nextAudit = prevAudit + JSON.stringify(auditEntry) + '\n';
await put(
  AUDIT_KEY,
  nextAudit,
  'application/x-ndjson',
  'no-cache, max-age=0',
  AUDIT_BUCKET,
);
console.log(`APPEND ${AUDIT_BUCKET}/${AUDIT_KEY}`);

console.log(
  '\nDone. Mobile clients will see fresh photos after next catalog refresh.',
);
