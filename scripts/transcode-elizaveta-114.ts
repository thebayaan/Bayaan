/**
 * S17.8 / TECH_DEBT #64 — One-shot transcode + R2 upload for
 * Elizaveta Skulskaia surah 114 (An-Nas).
 *
 * Background: Sprint 15 S15.6 mirrored 211/212 surahs for the four
 * Sprint-14 translation reciters from api-v3 to R2. The one rejection was
 * Elizaveta surah 114 — the api-v3 source bytes failed the MP3 magic-byte
 * sniff and got skipped (`invalidFormat++`). The catalog `surah_list`
 * still claims 114 is available; today's R2 doesn't have it, so
 * `<server>/114.mp3` 404s and the player fails silently for that one
 * surah. This script transcodes the api-v3 source via ffmpeg (same
 * pattern as `migrate-v3-to-r2.ts:transcodeToMp3`) and uploads the result.
 *
 * Usage:
 *   QARIAH_API_TOKEN=… node --experimental-strip-types scripts/transcode-elizaveta-114.ts        # dry-run (default)
 *   QARIAH_API_TOKEN=… node --experimental-strip-types scripts/transcode-elizaveta-114.ts --apply
 *
 * Requires: ffmpeg in PATH. No catalog rewrite needed — surah_list /
 * surah_total / recitationsCount already include 114.
 *
 * Closes TECH_DEBT #64.
 */

import * as fs from 'fs';
import * as os from 'os';
import * as path from 'path';
import {spawnSync} from 'child_process';
import {
  S3Client,
  PutObjectCommand,
  HeadObjectCommand,
} from '@aws-sdk/client-s3';
import {NodeHttpHandler} from '@smithy/node-http-handler';

// ─── Env ─────────────────────────────────────────────────────────────────

function loadEnv() {
  const envPath = path.join(__dirname, '..', '.env.local');
  const env: Record<string, string> = {};
  if (fs.existsSync(envPath)) {
    for (const raw of fs.readFileSync(envPath, 'utf8').split(/\r?\n/)) {
      const line = raw.trim();
      if (!line || line.startsWith('#') || line.startsWith('--')) continue;
      const m = line.match(/^([A-Z0-9_]+)\s*[:=]\s*(.+)$/);
      if (m) env[m[1]] = m[2].trim();
    }
  }
  const get = (k: string, fb?: string): string => {
    const v = process.env[k] ?? env[k] ?? fb;
    if (!v) throw new Error(`Missing env var: ${k}`);
    return v;
  };
  return {
    CF_ACCT_ID: get('CF_ACCT_ID'),
    CF_ACCESS_ID: get('CF_ACCESS_ID'),
    CF_SECRET_KEY: get('CF_SECRET_KEY'),
    CF_BUCKET: get('CF_BUCKET'),
    QARIAH_API_TOKEN: get('QARIAH_API_TOKEN', 'Qariah-APP'),
  };
}

// ─── Target ──────────────────────────────────────────────────────────────

const V3_ID = '6996342d17aad13eac88896f'; // Elizaveta Skulskaia
const STYLE_NAME = 'Russian Translation';
const SLUG = 'elizaveta-skulskaia';
const NARRATION_SLUG = 'russian-translation';
const SURAH = 114;
const R2_KEY = `reciters/${SLUG}/${NARRATION_SLUG}/${String(SURAH).padStart(3, '0')}.mp3`;
const V3_BASE = 'https://api.v3.qariah.app/api';

// ─── api-v3 fetch ────────────────────────────────────────────────────────

interface V3Recitation {
  _id: string;
  file: string;
  surah_info?: {index: number};
  recitation_style?: {name: string};
}

async function fetchV3SourceFor114(token: string): Promise<string> {
  for (let page = 1; page <= 5; page++) {
    const res = await fetch(
      `${V3_BASE}/reciters/${V3_ID}/recitations?limit=100&page=${page}`,
      {headers: {'Api-Access-Token': token}},
    );
    if (!res.ok) throw new Error(`v3 fetch HTTP ${res.status}`);
    const body = (await res.json()) as {
      success?: {data?: V3Recitation[] | {items?: V3Recitation[]}};
    };
    const data = body.success?.data;
    const items: V3Recitation[] = Array.isArray(data)
      ? data
      : ((data as {items?: V3Recitation[]} | undefined)?.items ?? []);
    if (!items.length) break;
    for (const it of items) {
      if (
        it.recitation_style?.name === STYLE_NAME &&
        it.surah_info?.index === SURAH
      ) {
        return it.file;
      }
    }
  }
  throw new Error(
    `api-v3 has no surah ${SURAH} recitation for ${SLUG} style="${STYLE_NAME}"`,
  );
}

async function fetchBytes(url: string): Promise<Buffer> {
  let lastErr: unknown;
  for (let i = 0; i < 3; i++) {
    try {
      const res = await fetch(url);
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      return Buffer.from(await res.arrayBuffer());
    } catch (err) {
      lastErr = err;
      await new Promise(r => setTimeout(r, 1000 * Math.pow(2, i)));
    }
  }
  throw new Error(`fetch failed: ${url} — ${lastErr}`);
}

// ─── magic byte sniff ────────────────────────────────────────────────────

function isMp3(buf: Buffer): boolean {
  if (buf.length < 4) return false;
  if (buf[0] === 0x49 && buf[1] === 0x44 && buf[2] === 0x33) return true;
  if (buf[0] === 0xff && (buf[1] & 0xe0) === 0xe0) return true;
  return false;
}

// ─── transcode (same pipe-to-temp-file pattern as migrate-v3-to-r2.ts) ──

function checkFfmpegAvailable() {
  const r = spawnSync('ffmpeg', ['-version'], {stdio: 'ignore'});
  if (r.error || r.status !== 0) {
    throw new Error('ffmpeg not in PATH. brew install ffmpeg');
  }
}

function transcodeToMp3(input: Buffer): Buffer {
  const stage = path.join(os.tmpdir(), 'qariah-transcode');
  fs.mkdirSync(stage, {recursive: true});
  const stamp = `${Date.now()}-${Math.random().toString(36).slice(2, 8)}`;
  const inPath = path.join(stage, `in-${stamp}.bin`);
  const outPath = path.join(stage, `out-${stamp}.mp3`);
  fs.writeFileSync(inPath, input);
  try {
    const r = spawnSync('ffmpeg', [
      '-loglevel',
      'error',
      '-i',
      inPath,
      '-codec:a',
      'libmp3lame',
      '-b:a',
      '192k',
      '-map_metadata',
      '0',
      '-id3v2_version',
      '3',
      '-f',
      'mp3',
      '-y',
      outPath,
    ]);
    if (r.status !== 0) {
      throw new Error(`ffmpeg failed: ${r.stderr.toString().slice(0, 500)}`);
    }
    const out = fs.readFileSync(outPath);
    if (out.length < 1024) {
      throw new Error(`ffmpeg output too small: ${out.length} bytes`);
    }
    return out;
  } finally {
    try {
      fs.unlinkSync(inPath);
    } catch {}
    try {
      fs.unlinkSync(outPath);
    } catch {}
  }
}

// ─── R2 ──────────────────────────────────────────────────────────────────

function r2Client(env: ReturnType<typeof loadEnv>): S3Client {
  return new S3Client({
    region: 'auto',
    endpoint: `https://${env.CF_ACCT_ID}.r2.cloudflarestorage.com`,
    credentials: {
      accessKeyId: env.CF_ACCESS_ID,
      secretAccessKey: env.CF_SECRET_KEY,
    },
    requestHandler: new NodeHttpHandler({
      requestTimeout: 60_000,
      connectionTimeout: 30_000,
    }),
  });
}

async function r2KeyExists(
  client: S3Client,
  bucket: string,
  key: string,
): Promise<boolean> {
  try {
    await client.send(new HeadObjectCommand({Bucket: bucket, Key: key}));
    return true;
  } catch (err) {
    const code =
      (err as {$metadata?: {httpStatusCode?: number}}).$metadata
        ?.httpStatusCode ?? 0;
    if (code === 404) return false;
    throw err;
  }
}

// ─── Main ────────────────────────────────────────────────────────────────

async function main() {
  const apply = process.argv.includes('--apply');
  console.log(`[plan] mode=${apply ? 'APPLY' : 'DRY-RUN'} target=${R2_KEY}`);

  const env = loadEnv();
  if (apply) checkFfmpegAvailable();

  const client = apply ? r2Client(env) : null;

  if (apply) {
    const exists = await r2KeyExists(client!, env.CF_BUCKET, R2_KEY);
    if (exists) {
      console.log(`[skip] ${R2_KEY} already exists in R2 — nothing to do.`);
      return;
    }
  }

  console.log('[v3] fetching recitation list for Elizaveta…');
  const sourceUrl = await fetchV3SourceFor114(env.QARIAH_API_TOKEN);
  console.log(`[v3] source: ${sourceUrl}`);

  if (!apply) {
    console.log(
      '[dry-run] would download source, transcode if non-MP3, upload to R2.',
    );
    console.log('[dry-run] re-run with --apply to do it.');
    return;
  }

  console.log('[fetch] downloading source bytes…');
  const raw = await fetchBytes(sourceUrl);
  console.log(`[fetch] got ${raw.length} bytes`);

  let toUpload = raw;
  if (!isMp3(raw)) {
    console.log('[transcode] source is not MP3 — running ffmpeg…');
    toUpload = transcodeToMp3(raw);
    console.log(`[transcode] produced ${toUpload.length} bytes of MP3`);
  } else {
    console.log('[transcode] source is already MP3 — uploading as-is');
  }

  console.log('[upload] PUT to R2…');
  await client!.send(
    new PutObjectCommand({
      Bucket: env.CF_BUCKET,
      Key: R2_KEY,
      Body: toUpload,
      ContentType: 'audio/mpeg',
    }),
  );
  console.log(`[upload] done: ${R2_KEY}`);
  console.log(
    '[summary] 1 surah uploaded. No catalog rewrite needed — catalog already lists surah 114.',
  );
}

main().catch(err => {
  console.error(err);
  process.exit(1);
});
