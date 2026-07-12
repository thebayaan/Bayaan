// Sum total size + object count of CF_BUCKET. Read-only.
import {S3Client, ListObjectsV2Command} from '@aws-sdk/client-s3';

const {CF_ACCT_ID, CF_ACCESS_ID, CF_SECRET_KEY, CF_BUCKET} = process.env;
const s3 = new S3Client({
  region: 'auto',
  endpoint: `https://${CF_ACCT_ID}.r2.cloudflarestorage.com`,
  credentials: {accessKeyId: CF_ACCESS_ID, secretAccessKey: CF_SECRET_KEY},
});

let total = 0n;
let count = 0;
let token;
do {
  const r = await s3.send(
    new ListObjectsV2Command({
      Bucket: CF_BUCKET,
      ContinuationToken: token,
      MaxKeys: 1000,
    }),
  );
  for (const o of r.Contents ?? []) {
    total += BigInt(o.Size ?? 0);
    count++;
  }
  token = r.IsTruncated ? r.NextContinuationToken : undefined;
} while (token);

const gb = Number(total) / 1024 ** 3;
console.log(
  `bucket=${CF_BUCKET} objects=${count} total_bytes=${total.toString()} (${gb.toFixed(2)} GB)`,
);
