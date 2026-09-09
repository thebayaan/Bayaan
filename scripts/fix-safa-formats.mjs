/**
 * One-shot fix: re-upload Safa's 7 broken-format files (4 M4A + 3 WAV)
 * after local ffmpeg transcoding to actual MP3.
 *
 * Reads R2 creds from ~/claude/qariah-v2-sprint-3/.env.local (same convention
 * as scripts/migrate-v3-to-r2.ts).
 */

import {S3Client, PutObjectCommand, HeadObjectCommand} from '@aws-sdk/client-s3';
import * as fs from 'node:fs';
import * as path from 'node:path';
import * as os from 'node:os';

const ENV_PATH = path.join(os.homedir(), 'claude/qariah-v2-sprint-3/.env.local');
// Temp files honour TMPDIR via os.tmpdir(); a hardcoded /tmp is world-writable
// and is denied under the agent sandbox.
const STAGE_DIR = path.join(os.tmpdir(), 'safa-transcode');

function loadEnv() {
  const env = {};
  if (!fs.existsSync(ENV_PATH)) {
    throw new Error(`No .env.local at ${ENV_PATH}`);
  }
  const text = fs.readFileSync(ENV_PATH, 'utf8');
  for (const raw of text.split(/\r?\n/)) {
    const line = raw.trim();
    if (!line || line.startsWith('#') || line.startsWith('--')) continue;
    const m = line.match(/^([A-Z0-9_]+)\s*[:=]\s*(.+)$/);
    if (m) env[m[1]] = m[2].trim();
  }
  for (const k of ['CF_ACCT_ID', 'CF_ACCESS_ID', 'CF_SECRET_KEY', 'CF_BUCKET']) {
    if (!env[k]) throw new Error(`Missing ${k} in .env.local`);
  }
  return env;
}

const FILES = [
  // (local-stem, r2-key, was-format)
  ['qaloon-055', 'reciters/safa-ghoulem/qaloon/055.mp3', 'M4A'],
  ['qaloon-056', 'reciters/safa-ghoulem/qaloon/056.mp3', 'M4A'],
  ['qaloon-057', 'reciters/safa-ghoulem/qaloon/057.mp3', 'M4A'],
  ['qaloon-058', 'reciters/safa-ghoulem/qaloon/058.mp3', 'WAV'],
  ['qaloon-059', 'reciters/safa-ghoulem/qaloon/059.mp3', 'WAV'],
  ['qaloon-060', 'reciters/safa-ghoulem/qaloon/060.mp3', 'WAV'],
  ['susi-029', 'reciters/safa-ghoulem/susi/029.mp3', 'M4A'],
];

async function main() {
  const env = loadEnv();
  const s3 = new S3Client({
    region: 'auto',
    endpoint: `https://${env.CF_ACCT_ID}.r2.cloudflarestorage.com`,
    credentials: {accessKeyId: env.CF_ACCESS_ID, secretAccessKey: env.CF_SECRET_KEY},
  });

  console.log(`Bucket: ${env.CF_BUCKET}`);
  console.log(`Endpoint: https://${env.CF_ACCT_ID.slice(0, 6)}...r2.cloudflarestorage.com`);
  console.log('');

  for (const [stem, key, oldFormat] of FILES) {
    const localPath = path.join(STAGE_DIR, `${stem}.mp3`);
    if (!fs.existsSync(localPath)) {
      console.error(`✗ MISSING local file: ${localPath}`);
      continue;
    }
    const body = fs.readFileSync(localPath);
    process.stdout.write(`  ${key}  (was ${oldFormat}, now ${body.length.toLocaleString()} bytes MP3)... `);
    try {
      await s3.send(new PutObjectCommand({
        Bucket: env.CF_BUCKET,
        Key: key,
        Body: body,
        ContentType: 'audio/mpeg',
        CacheControl: 'public, max-age=31536000, immutable',
      }));
      // HEAD to confirm
      const head = await s3.send(new HeadObjectCommand({Bucket: env.CF_BUCKET, Key: key}));
      console.log(`✓ uploaded (R2 reports ${head.ContentLength} bytes)`);
    } catch (e) {
      console.error(`✗ FAILED: ${e.message}`);
    }
  }
  console.log('\nDone. Files served at:');
  console.log('  https://pub-7672860e80264854b543f2298b587464.r2.dev/<key>');
}

main().catch(e => {
  console.error(e);
  process.exit(1);
});
