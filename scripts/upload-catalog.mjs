// Upload assets/data/catalog.json to qariah-audio at catalog/catalog-v1.json
// so the live-update path (branding.liveUrl) has something to fetch once the
// qariah-storage.xyz custom-domain binding is active.
import {S3Client, PutObjectCommand} from '@aws-sdk/client-s3';
import {readFileSync} from 'node:fs';
import {createHash} from 'node:crypto';

const {CF_ACCT_ID, CF_ACCESS_ID, CF_SECRET_KEY, CF_BUCKET} = process.env;
if (!CF_ACCT_ID || !CF_ACCESS_ID || !CF_SECRET_KEY || !CF_BUCKET) {
  console.error('Missing CF_* env vars');
  process.exit(1);
}

const KEY = 'catalog/catalog-v1.json';
const body = readFileSync('assets/data/catalog.json');
const sha256 = createHash('sha256').update(body).digest('hex');

const s3 = new S3Client({
  region: 'auto',
  endpoint: `https://${CF_ACCT_ID}.r2.cloudflarestorage.com`,
  credentials: {accessKeyId: CF_ACCESS_ID, secretAccessKey: CF_SECRET_KEY},
});

await s3.send(
  new PutObjectCommand({
    Bucket: CF_BUCKET,
    Key: KEY,
    Body: body,
    ContentType: 'application/json',
    CacheControl: 'public, max-age=300', // 5-min cache; small file, cheap to refresh
    Metadata: {sha256},
  }),
);

console.log(`Uploaded ${KEY} to ${CF_BUCKET}`);
console.log(`  size:   ${body.length} bytes`);
console.log(`  sha256: ${sha256}`);
console.log(
  `  url (current r2.dev): https://pub-7672860e80264854b543f2298b587464.r2.dev/${KEY}`,
);
console.log(
  `  url (after CDN bind): https://${process.env.CDN_DOMAIN ?? 'qariah-storage.xyz'}/${KEY}`,
);
