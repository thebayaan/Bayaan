// Upload a tiny test object to qariah-audio at _test/r2-binding-check.txt,
// then HEAD it via both the r2.dev URL and the qariah-storage.xyz URL.
// The result tells us whether the custom domain is bound to qariah-audio.
import {
  S3Client,
  PutObjectCommand,
  DeleteObjectCommand,
} from '@aws-sdk/client-s3';

const {CF_ACCT_ID, CF_ACCESS_ID, CF_SECRET_KEY, CF_BUCKET, CDN_DOMAIN} =
  process.env;

const s3 = new S3Client({
  region: 'auto',
  endpoint: `https://${CF_ACCT_ID}.r2.cloudflarestorage.com`,
  credentials: {accessKeyId: CF_ACCESS_ID, secretAccessKey: CF_SECRET_KEY},
});

const KEY = '_test/r2-binding-check.txt';
const BODY = `binding-test ${new Date().toISOString()}\n`;

await s3.send(
  new PutObjectCommand({
    Bucket: CF_BUCKET,
    Key: KEY,
    Body: BODY,
    ContentType: 'text/plain',
  }),
);
console.log(`Uploaded ${KEY} (${BODY.length} B) to ${CF_BUCKET}`);

const r2dev = `https://pub-7672860e80264854b543f2298b587464.r2.dev/${KEY}`;
const cdn = `https://${CDN_DOMAIN}/${KEY}`;

for (const url of [r2dev, cdn]) {
  const res = await fetch(url, {method: 'HEAD'});
  console.log(`HEAD ${url} -> ${res.status}`);
}

// Cleanup
await s3.send(new DeleteObjectCommand({Bucket: CF_BUCKET, Key: KEY}));
console.log(`Deleted ${KEY}`);
