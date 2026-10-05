/**
 * One-off: publish two ops-console partial uploads at the unsuffixed key the
 * app's URL builder reads (`services/dataService.ts:fetchAudioUrl`).
 *
 * TECH_DEBT #70 fired for the first time on 2026-09-22: the ops console writes
 * a partial upload to `{surah}-{from}-{to}.mp3`, the app requests `{surah}.mp3`,
 * so Al-Baqarah showed in the app with no audio for both reciters.
 *
 * Copies bytes only. It does NOT touch the catalog — no catalog key changes, so
 * the 4-key catalog chokepoint and DATA_VERSION stay untouched.
 *
 * Guards: refuses to overwrite an existing destination; verifies size + MP3
 * magic bytes after the write.
 *
 *   node r2-copy-partials.mjs           # dry run
 *   node r2-copy-partials.mjs --apply
 */
import {
  S3Client,
  CopyObjectCommand,
  HeadObjectCommand,
  GetObjectCommand,
} from '@aws-sdk/client-s3';
import {NodeHttpHandler} from '@smithy/node-http-handler';

const {CF_ACCT_ID, CF_ACCESS_ID, CF_SECRET_KEY, CF_BUCKET} = process.env;
const APPLY = process.argv.includes('--apply');
if (!CF_ACCT_ID || !CF_ACCESS_ID || !CF_SECRET_KEY || !CF_BUCKET) {
  console.error('Missing CF_* env vars');
  process.exit(1);
}

const TARGETS = [
  {
    who: "Samia Mubarak — Hafs 'an 'Āṣim — Al-Baqarah 1–16",
    src: 'reciters/samia-mubarak/hafs-an-asim/002-1-16.mp3',
    dst: 'reciters/samia-mubarak/hafs-an-asim/002.mp3',
  },
  {
    who: "Sabaha Salik — Hafs A'n Assem — Al-Baqarah 1–48",
    src: 'reciters/sabaha-salik/hafs/002-1-48.mp3',
    dst: 'reciters/sabaha-salik/hafs/002.mp3',
  },
];

const s3 = new S3Client({
  region: 'auto',
  endpoint: `https://${CF_ACCT_ID}.r2.cloudflarestorage.com`,
  credentials: {accessKeyId: CF_ACCESS_ID, secretAccessKey: CF_SECRET_KEY},
  requestHandler: new NodeHttpHandler({
    requestTimeout: 120_000,
    connectionTimeout: 30_000,
  }),
});

async function head(Key) {
  try {
    const r = await s3.send(new HeadObjectCommand({Bucket: CF_BUCKET, Key}));
    return {exists: true, size: r.ContentLength, type: r.ContentType};
  } catch (e) {
    if (e.$metadata?.httpStatusCode === 404 || e.name === 'NotFound')
      return {exists: false};
    throw e;
  }
}

async function magic(Key) {
  const r = await s3.send(
    new GetObjectCommand({Bucket: CF_BUCKET, Key, Range: 'bytes=0-3'}),
  );
  const b = Buffer.from(await r.Body.transformToByteArray());
  const id3 = b.subarray(0, 3).toString('latin1') === 'ID3';
  const frame = b[0] === 0xff && (b[1] & 0xe0) === 0xe0;
  return {hex: b.toString('hex'), isMp3: id3 || frame};
}

let fail = 0;
for (const t of TARGETS) {
  console.log(`\n▶ ${t.who}`);
  const src = await head(t.src);
  const dst = await head(t.dst);
  console.log(
    `  src ${t.src}\n      ${src.exists ? `EXISTS ${src.size} bytes ${src.type}` : 'MISSING'}`,
  );
  console.log(
    `  dst ${t.dst}\n      ${dst.exists ? `EXISTS ${dst.size} bytes — WILL NOT OVERWRITE` : 'free'}`,
  );
  if (!src.exists) {
    console.log('  ✖ SKIP — source missing');
    fail++;
    continue;
  }
  if (dst.exists) {
    console.log('  ✖ SKIP — destination occupied');
    fail++;
    continue;
  }
  const m = await magic(t.src);
  console.log(`  src magic ${m.hex} → ${m.isMp3 ? 'real MP3' : 'NOT MP3'}`);
  if (!m.isMp3) {
    console.log('  ✖ SKIP — source is not MP3');
    fail++;
    continue;
  }
  if (!APPLY) {
    console.log('  … dry run — would copy');
    continue;
  }
  await s3.send(
    new CopyObjectCommand({
      Bucket: CF_BUCKET,
      Key: t.dst,
      CopySource: `/${CF_BUCKET}/${encodeURI(t.src)}`,
      ContentType: 'audio/mpeg',
      MetadataDirective: 'REPLACE',
    }),
  );
  const after = await head(t.dst);
  const am = await magic(t.dst);
  const ok = after.exists && after.size === src.size && am.isMp3;
  console.log(
    `  ${ok ? '✓' : '✖'} copied — ${after.size} bytes ${after.type} magic ${am.hex}` +
      (after.size === src.size ? ' (size matches)' : ' (SIZE MISMATCH)'),
  );
  if (!ok) fail++;
}
console.log(`\n${APPLY ? 'APPLIED' : 'DRY RUN'} — failures: ${fail}`);
process.exit(fail ? 1 : 0);
