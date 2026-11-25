#!/usr/bin/env node
/**
 * Copy the surah artwork tiles that CarPlay, Android Auto and the widgets
 * show (114 dark tiles `{n}.png` and 114 light tiles `{n}-light.png`, which
 * CarPlay reads in light mode) from Bayaan's CDN to Qariah's R2 bucket, so a Qariah device stops
 * calling Bayaan's CDN (TECH_DEBT #286). Osman gave his OK to the copy on
 * 2026-11-21 (owner-queue #922).
 *
 *   source  https://cdn.thebayaan.com/assets/car/surah/{n}.png
 *   dest    R2 bucket $CF_BUCKET, key assets/car/surah/{n}.png
 *   served  https://new.qariah-storage.xyz/assets/car/surah/{n}.png
 *           (`branding.surahArtworkCdnBase`)
 *
 * It writes NEW keys only. It does not touch the catalog, so the four-key
 * catalog chokepoint and DATA_VERSION do not apply. Before you run it with
 * --apply, do the hard-rule #14 check (planning/ACTIVE_SPRINTS.md).
 *
 * Guards:
 *   - Each source is a 512 x 512 PNG (magic bytes and IHDR size).
 *   - It refuses to overwrite a key that holds other bytes. A key that holds
 *     the same bytes (same SHA-256) is skipped, so a second run is a no-op.
 *   - After each write it reads the key back and compares the SHA-256.
 *
 * Usage (the CF_* values come from .env.local; never print them):
 *   set -a; . ./.env.local; set +a
 *   node scripts/mirror-surah-artwork.mjs            # dry run
 *   node scripts/mirror-surah-artwork.mjs --apply    # write
 *   node scripts/mirror-surah-artwork.mjs --verify   # read the public URLs back
 */
import {Buffer} from 'node:buffer';
import {createHash} from 'node:crypto';
import {S3Client, GetObjectCommand, PutObjectCommand} from '@aws-sdk/client-s3';

const SOURCE_BASE = 'https://cdn.thebayaan.com/assets/car/surah/';
const PUBLIC_BASE = 'https://new.qariah-storage.xyz/assets/car/surah/';
const KEY_PREFIX = 'assets/car/surah/';
const CACHE_CONTROL = 'public, max-age=31536000, immutable';
const SURAHS = Array.from({length: 114}, (_, i) => i + 1);
// The file names: `{n}.png` (dark) and `{n}-light.png` (light, CarPlay only).
const FILES = SURAHS.flatMap(n => [`${n}.png`, `${n}-light.png`]);

const APPLY = process.argv.includes('--apply');
const VERIFY = process.argv.includes('--verify');

const sha256 = buf => createHash('sha256').update(buf).digest('hex');

async function fetchBytes(url) {
  const res = await fetch(url);
  if (!res.ok) throw new Error(`${url}: HTTP ${res.status}`);
  return Buffer.from(await res.arrayBuffer());
}

function checkPng(buf, label) {
  const magic = '89504e470d0a1a0a';
  if (buf.subarray(0, 8).toString('hex') !== magic) {
    throw new Error(`${label}: not a PNG`);
  }
  const width = buf.readUInt32BE(16);
  const height = buf.readUInt32BE(20);
  if (width !== 512 || height !== 512) {
    throw new Error(`${label}: ${width} x ${height}, expected 512 x 512`);
  }
}

async function verifyPublic() {
  let bad = 0;
  for (const f of FILES) {
    const [src, dst] = await Promise.all([
      fetchBytes(`${SOURCE_BASE}${f}`),
      fetchBytes(`${PUBLIC_BASE}${f}`).catch(e => e),
    ]);
    if (dst instanceof Error || sha256(src) !== sha256(dst)) {
      bad += 1;
      console.log(`MISMATCH ${f}`);
    }
  }
  console.log(`verify: ${FILES.length - bad} of ${FILES.length} match`);
  process.exit(bad ? 1 : 0);
}

async function main() {
  if (VERIFY) return verifyPublic();
  const {CF_ACCT_ID, CF_ACCESS_ID, CF_SECRET_KEY, CF_BUCKET} = process.env;
  if (!CF_ACCT_ID || !CF_ACCESS_ID || !CF_SECRET_KEY || !CF_BUCKET) {
    console.error('Missing CF_* env vars (load .env.local)');
    process.exit(2);
  }
  const s3 = new S3Client({
    region: 'auto',
    endpoint: `https://${CF_ACCT_ID}.r2.cloudflarestorage.com`,
    credentials: {accessKeyId: CF_ACCESS_ID, secretAccessKey: CF_SECRET_KEY},
  });
  const readKey = async Key => {
    try {
      const r = await s3.send(new GetObjectCommand({Bucket: CF_BUCKET, Key}));
      return Buffer.from(await r.Body.transformToByteArray());
    } catch (e) {
      if (e.name === 'NoSuchKey') return null;
      throw e;
    }
  };

  const counts = {write: 0, same: 0, conflict: 0};
  for (const f of FILES) {
    const Key = `${KEY_PREFIX}${f}`;
    const src = await fetchBytes(`${SOURCE_BASE}${f}`);
    checkPng(src, f);
    const existing = await readKey(Key);
    if (existing && sha256(existing) === sha256(src)) {
      counts.same += 1;
      continue;
    }
    if (existing) {
      counts.conflict += 1;
      console.log(`CONFLICT ${Key}: holds other bytes; not overwritten`);
      continue;
    }
    counts.write += 1;
    if (!APPLY) {
      console.log(`would PUT ${Key} (${src.length} bytes)`);
      continue;
    }
    await s3.send(
      new PutObjectCommand({
        Bucket: CF_BUCKET,
        Key,
        Body: src,
        ContentType: 'image/png',
        CacheControl: CACHE_CONTROL,
      }),
    );
    const back = await readKey(Key);
    if (!back || sha256(back) !== sha256(src)) {
      throw new Error(`${Key}: read-back does not match`);
    }
    console.log(`PUT ${Key} (${src.length} bytes) ok`);
  }
  console.log(
    `${APPLY ? 'applied' : 'dry run'}: ${counts.write} to write, ` +
      `${counts.same} already the same, ${counts.conflict} conflicts`,
  );
  process.exit(counts.conflict ? 1 : 0);
}

main().catch(e => {
  console.error(e.message);
  process.exit(2);
});
