// @ai
//
// scripts/signals/lib/bucket.mjs
// ------------------------------
// The private signals bucket (S3 API on Cloudflare R2). The name, the account
// and the key come from SIGNALS_R2_* only; no doc or log holds them.
//
//   const b = await signalsBucket(process.env);   // null when a key is missing
//   await b.putJson('snapshots/latest.json', obj);
//   const obj = await b.getJson('snapshots/daily/2026-10-19.json');  // null when absent
//   const keys = await b.list('asc/app-sessions-standard/');
//   const buf = await b.getBuffer(key);
// The repo's eslint config declares no Node globals; these are Node builtins.
/* global Buffer */

export const BUCKET_ENV = [
  'SIGNALS_R2_ACCOUNT_ID',
  'SIGNALS_R2_ACCESS_KEY_ID',
  'SIGNALS_R2_SECRET_ACCESS_KEY',
  'SIGNALS_R2_BUCKET',
];

export const missingBucketEnv = (env = process.env) =>
  BUCKET_ENV.filter(k => !env[k]);

const isNotFound = e =>
  e?.$metadata?.httpStatusCode === 404 ||
  e?.name === 'NoSuchKey' ||
  e?.name === 'NotFound';

export async function signalsBucket(env = process.env) {
  if (missingBucketEnv(env).length) return null;
  const {S3Client, GetObjectCommand, PutObjectCommand, ListObjectsV2Command} =
    await import('@aws-sdk/client-s3');
  const s3 = new S3Client({
    region: 'auto',
    endpoint: `https://${env.SIGNALS_R2_ACCOUNT_ID}.r2.cloudflarestorage.com`,
    credentials: {
      accessKeyId: env.SIGNALS_R2_ACCESS_KEY_ID,
      secretAccessKey: env.SIGNALS_R2_SECRET_ACCESS_KEY,
    },
  });
  const Bucket = env.SIGNALS_R2_BUCKET;

  async function getBuffer(Key) {
    try {
      const res = await s3.send(new GetObjectCommand({Bucket, Key}));
      return Buffer.from(await res.Body.transformToByteArray());
    } catch (e) {
      if (isNotFound(e)) return null;
      throw e;
    }
  }

  return {
    getBuffer,
    async getJson(Key) {
      const buf = await getBuffer(Key);
      return buf ? JSON.parse(buf.toString('utf8')) : null;
    },
    putJson(Key, obj) {
      return s3.send(
        new PutObjectCommand({
          Bucket,
          Key,
          Body: JSON.stringify(obj),
          ContentType: 'application/json',
        }),
      );
    },
    async list(Prefix) {
      const keys = [];
      let ContinuationToken;
      for (let page = 0; page < 100; page++) {
        const res = await s3.send(
          new ListObjectsV2Command({Bucket, Prefix, ContinuationToken}),
        );
        for (const o of res.Contents || []) keys.push(o.Key);
        if (!res.IsTruncated) break;
        ContinuationToken = res.NextContinuationToken;
      }
      return keys;
    },
  };
}
