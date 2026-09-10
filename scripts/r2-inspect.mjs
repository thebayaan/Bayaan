// One-off R2 inventory: list buckets, list audio bucket key prefixes,
// confirm which bucket the catalog/audio lives in. No writes.
import {
  S3Client,
  ListBucketsCommand,
  ListObjectsV2Command,
} from '@aws-sdk/client-s3';
import {NodeHttpHandler} from '@smithy/node-http-handler';

const {CF_ACCT_ID, CF_ACCESS_ID, CF_SECRET_KEY, CF_BUCKET} = process.env;
if (!CF_ACCT_ID || !CF_ACCESS_ID || !CF_SECRET_KEY) {
  console.error('Missing CF_* env vars');
  process.exit(1);
}

const s3 = new S3Client({
  region: 'auto',
  endpoint: `https://${CF_ACCT_ID}.r2.cloudflarestorage.com`,
  credentials: {accessKeyId: CF_ACCESS_ID, secretAccessKey: CF_SECRET_KEY},
  // Sprint 6 (S6.5) — explicit timeout ceilings (see migrate-v3-to-r2.ts).
  requestHandler: new NodeHttpHandler({
    requestTimeout: 60_000,
    connectionTimeout: 30_000,
  }),
});

console.log('=== Buckets ===');
const {Buckets} = await s3.send(new ListBucketsCommand({}));
for (const b of Buckets ?? [])
  console.log(`  - ${b.Name} (created ${b.CreationDate?.toISOString()})`);

const target = CF_BUCKET ?? Buckets?.[0]?.Name;
if (!target) {
  console.error('No bucket to inspect');
  process.exit(1);
}
console.log(`\n=== Top-level keys in ${target} (first 50) ===`);
const top = await s3.send(
  new ListObjectsV2Command({Bucket: target, Delimiter: '/', MaxKeys: 50}),
);
for (const p of top.CommonPrefixes ?? []) console.log(`  [dir] ${p.Prefix}`);
for (const o of top.Contents ?? [])
  console.log(`  [obj] ${o.Key} (${o.Size} B)`);

console.log(`\n=== reciters/ prefix (first 30) ===`);
const recs = await s3.send(
  new ListObjectsV2Command({
    Bucket: target,
    Prefix: 'reciters/',
    Delimiter: '/',
    MaxKeys: 30,
  }),
);
for (const p of recs.CommonPrefixes ?? []) console.log(`  [dir] ${p.Prefix}`);
for (const o of recs.Contents ?? [])
  console.log(`  [obj] ${o.Key} (${o.Size} B)`);

console.log(`\n=== catalog/ prefix (first 30) ===`);
const cat = await s3.send(
  new ListObjectsV2Command({
    Bucket: target,
    Prefix: 'catalog/',
    Delimiter: '/',
    MaxKeys: 30,
  }),
);
for (const p of cat.CommonPrefixes ?? []) console.log(`  [dir] ${p.Prefix}`);
for (const o of cat.Contents ?? [])
  console.log(`  [obj] ${o.Key} (${o.Size} B)`);

// Sample one audio file to confirm
console.log(`\n=== sample reciters/zaynab-talha/hafs/ (first 10) ===`);
const sample = await s3.send(
  new ListObjectsV2Command({
    Bucket: target,
    Prefix: 'reciters/zaynab-talha/hafs/',
    MaxKeys: 10,
  }),
);
for (const o of sample.Contents ?? [])
  console.log(`  [obj] ${o.Key} (${o.Size} B)`);

// If there are other buckets, list each
if ((Buckets?.length ?? 0) > 1) {
  for (const b of Buckets ?? []) {
    if (b.Name === target) continue;
    console.log(`\n=== Top-level keys in ${b.Name} (first 20) ===`);
    try {
      const r = await s3.send(
        new ListObjectsV2Command({Bucket: b.Name, Delimiter: '/', MaxKeys: 20}),
      );
      for (const p of r.CommonPrefixes ?? [])
        console.log(`  [dir] ${p.Prefix}`);
      for (const o of r.Contents ?? [])
        console.log(`  [obj] ${o.Key} (${o.Size} B)`);
    } catch (e) {
      console.log(`  (error: ${e.message})`);
    }
  }
}
