/**
 * Migrate Qariah audio from the v3 backend (UUID-keyed Wasabi paths) to
 * Cloudflare R2 at the layout the upstream catalog loader expects:
 *   reciters/{slug}/{narration}/{NNN}.mp3
 *
 * Source of truth for which surahs to migrate: assets/data/catalog.json.
 * Source of audio bytes: each recitation's `file` URL from
 *   GET https://api.v3.qariah.app/api/reciters/{v3_id}/recitations
 *
 * Why this matters:
 * - Sprint 1 authored catalog.json with `server` URLs pointing to the planned
 *   layout, but the bytes still live at the old `prod/{uuid}-{NNN}.mp3` paths.
 * - This script copies every (reciter, narration, surah) tuple in catalog.json
 *   into R2 so the upstream `${server}/{NNN}.mp3` URL construction resolves.
 *
 * Usage:
 *   # Source from .env.local (R2 creds + optional QARIAH_API_TOKEN override):
 *   npx tsx scripts/migrate-v3-to-r2.ts                       # dry run
 *   npx tsx scripts/migrate-v3-to-r2.ts --apply               # actually upload
 *   npx tsx scripts/migrate-v3-to-r2.ts --apply --reciter "Zaynab Talha"
 *   npx tsx scripts/migrate-v3-to-r2.ts --apply --skip-existing
 *   npx tsx scripts/migrate-v3-to-r2.ts --apply --allow-non-mp3  # legacy: skip transcoding
 *
 * Sprint 3 hardening: the v3 backend serves heterogeneous source formats
 * (MP3, M4A, WAV) all under `recitation.file`. The catalog/URL contract is
 * `{server}/{NNN}.mp3`, so non-MP3 sources caused silent iOS playback
 * failures (Safa Ghoulem 4 surahs in Sprint 2). This script now sniffs the
 * downloaded buffer's magic bytes and, if not real MP3, transcodes via
 * ffmpeg (192k CBR LAME) before uploading. Pass `--allow-non-mp3` to bypass
 * (Sprint 2 behavior — kept for diagnostic comparison only; not for
 * production runs).
 *
 * Requires: ffmpeg in PATH (only when --apply and not --allow-non-mp3).
 *
 * Environment (.env.local in repo root, gitignored):
 *   CF_ACCT_ID         Cloudflare account ID
 *   CF_ACCESS_ID       R2 S3 API access key id
 *   CF_SECRET_KEY      R2 S3 API secret access key
 *   CF_BUCKET          R2 bucket name (e.g. qariah-audio)
 *   QARIAH_API_TOKEN   Api-Access-Token for api.v3.qariah.app (defaults to "Qariah-APP")
 *
 * Tracked at: DIVERGENCE_LEDGER.md row "catalog-s3-migration".
 */

import * as fs from 'fs';
import * as path from 'path';
import * as os from 'os';
import * as https from 'https';
import {spawnSync} from 'child_process';
import {
  S3Client,
  PutObjectCommand,
  HeadObjectCommand,
} from '@aws-sdk/client-s3';
import {NodeHttpHandler} from '@smithy/node-http-handler';

// ─── Env ─────────────────────────────────────────────────────────────────────

interface Env {
  CF_ACCT_ID: string;
  CF_ACCESS_ID: string;
  CF_SECRET_KEY: string;
  CF_BUCKET: string;
  QARIAH_API_TOKEN: string;
}

function loadEnv(): Env {
  const envPath = path.join(__dirname, '..', '.env.local');
  const env: Record<string, string> = {};
  if (fs.existsSync(envPath)) {
    const text = fs.readFileSync(envPath, 'utf8');
    for (const raw of text.split(/\r?\n/)) {
      const line = raw.trim();
      if (!line || line.startsWith('#') || line.startsWith('--')) continue;
      // Lines look like:  KEY: value   or   KEY=value
      const m = line.match(/^([A-Z0-9_]+)\s*[:=]\s*(.+)$/);
      if (m) env[m[1]] = m[2].trim();
    }
  }
  // process.env wins
  const get = (k: string, fallback?: string): string => {
    const v = process.env[k] ?? env[k] ?? fallback;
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

// ─── Catalog parsing ─────────────────────────────────────────────────────────

interface CatalogReciter {
  id: string;
  name: string;
  rewayat: CatalogRewayat[];
}

interface CatalogRewayat {
  id: string;
  reciter_id: string;
  name: string;
  style: string;
  server: string;
  surah_total: number;
  surah_list: number[];
}

interface PlannedUpload {
  reciterName: string; // catalog name (used to look up v3 id)
  rewayatName: string; // catalog rewayat name (upstream canonical)
  slug: string; // `reciters/{slug}/...` parsed from catalog.server
  narration: string; // `.../{narration}` parsed from catalog.server
  surahs: number[]; // surah indices to upload
}

function parseCatalogServer(server: string): {slug: string; narration: string} {
  // server: https://s3.us-east-1.wasabisys.com/qariah-storage.xyz/reciters/zaynab-talha/hafs
  const m = server.match(/\/reciters\/([^/]+)\/([^/]+)\/?$/);
  if (!m)
    throw new Error(`Cannot parse slug/narration from server URL: ${server}`);
  return {slug: m[1], narration: m[2]};
}

function planUploads(
  catalog: CatalogReciter[],
  reciterFilter?: string,
): PlannedUpload[] {
  const plans: PlannedUpload[] = [];
  for (const reciter of catalog) {
    if (
      reciterFilter &&
      !reciter.name.toLowerCase().includes(reciterFilter.toLowerCase())
    ) {
      continue;
    }
    for (const rewayat of reciter.rewayat) {
      const {slug, narration} = parseCatalogServer(rewayat.server);
      plans.push({
        reciterName: reciter.name,
        rewayatName: rewayat.name,
        slug,
        narration,
        surahs: [...rewayat.surah_list].sort((a, b) => a - b),
      });
    }
  }
  return plans;
}

// ─── v3 API client ───────────────────────────────────────────────────────────

const V3_BASE = 'https://api.v3.qariah.app/api';

interface V3Reciter {
  _id: string;
  name: string;
  recitationsCount: number;
}

interface V3Recitation {
  _id: string;
  file: string;
  surah: string;
  surah_info?: {index: number};
  recitation_style?: {name: string};
}

async function v3Fetch(path: string, token: string): Promise<unknown> {
  const res = await fetch(`${V3_BASE}${path}`, {
    headers: {'Api-Access-Token': token},
  });
  if (!res.ok) {
    throw new Error(`v3 ${res.status} ${res.statusText} — ${path}`);
  }
  const body = (await res.json()) as {
    success?: {data?: unknown};
    error?: unknown;
  };
  if (body.error)
    throw new Error(`v3 error ${path}: ${JSON.stringify(body.error)}`);
  return body.success?.data;
}

async function findV3Reciter(name: string, token: string): Promise<V3Reciter> {
  const data = (await v3Fetch(
    `/reciters?search=${encodeURIComponent(name)}&limit=5`,
    token,
  )) as {items?: V3Reciter[]} | V3Reciter[];
  const items = Array.isArray(data) ? data : (data.items ?? []);
  // Prefer exact case-insensitive match; fall back to first
  const exact = items.find(r => r.name.toLowerCase() === name.toLowerCase());
  const match = exact ?? items[0];
  if (!match) throw new Error(`No v3 reciter found for: ${name}`);
  return match;
}

async function listV3Recitations(
  reciterId: string,
  token: string,
): Promise<V3Recitation[]> {
  // v3 caps `limit` at 100. Paginate until we get a short page.
  const PAGE_SIZE = 100;
  const all: V3Recitation[] = [];
  for (let page = 1; page <= 20; page++) {
    const data = (await v3Fetch(
      `/reciters/${reciterId}/recitations?limit=${PAGE_SIZE}&page=${page}`,
      token,
    )) as V3Recitation[] | {items?: V3Recitation[]};
    const items = Array.isArray(data) ? data : (data.items ?? []);
    all.push(...items);
    if (items.length < PAGE_SIZE) break;
  }
  // Dedup: prior sprint observed Zaynab returning each surah twice. Keep first per (style, surah).
  const seen = new Set<string>();
  const out: V3Recitation[] = [];
  for (const r of all) {
    const idx = r.surah_info?.index;
    if (!idx) continue;
    const key = `${r.recitation_style?.name ?? ''}::${idx}`;
    if (seen.has(key)) continue;
    seen.add(key);
    out.push(r);
  }
  return out;
}

// ─── Narration matching ──────────────────────────────────────────────────────
//
// Catalog uses upstream's canonical transliteration:
//   "Hafs A'n Assem" / "Warsh A'n Nafi'" / "Qalon A'n Nafi'" / "Assosi A'n Abi Amr"
// v3 API uses verbose / variant spellings:
//   "Hafs 'an 'Asim" / "Warsh 'an Nafi'" / "Qaloon Biqasr Almunfasil ..." / "Sūsī 'an Abī 'Amr"
// We match by keyword on the slug/narration (which is short and unambiguous).

function matchesNarration(styleName: string, slugNarration: string): boolean {
  const style = styleName.toLowerCase();
  switch (slugNarration) {
    case 'hafs':
      return style.includes('hafs');
    case 'warsh':
      return style.includes('warsh');
    case 'qaloon':
    case 'qalon':
      return style.includes('qaloon') || style.includes('qalon');
    case 'susi':
    case 'assosi':
      return (
        style.includes('susi') ||
        style.includes('sūsī') ||
        style.includes('sosi') ||
        style.includes('assosi')
      );
    // Sprint 6: additional qira'at adopted from upstream convention.
    case 'shuba':
      return (
        style.includes("shu'bah") ||
        style.includes('shuba') ||
        style.includes('shu’bah')
      );
    case 'duri':
      return (
        style.includes('doori') ||
        style.includes('duri') ||
        style.includes('dūrī')
      );
    case 'khalaf':
      return style.includes('khalaf');
    case 'kisai':
      return style.includes('kisa');
    case 'bazzi':
      return style.includes('bazzi');
    default:
      // Permissive fallback: substring match
      return style.includes(slugNarration);
  }
}

// ─── R2 client + ops ─────────────────────────────────────────────────────────

function r2Client(env: Env): S3Client {
  return new S3Client({
    region: 'auto',
    endpoint: `https://${env.CF_ACCT_ID}.r2.cloudflarestorage.com`,
    credentials: {
      accessKeyId: env.CF_ACCESS_ID,
      secretAccessKey: env.CF_SECRET_KEY,
    },
    // Sprint 6 (S6.5) — Sprint 3 hit `read ETIMEDOUT` once on a 16 MB upload
    // at SDK defaults. Sprint 5's 14 GB backfill ran clean but at the edge of
    // tolerable. Set explicit ceilings so future migrations on flaky networks
    // (or larger files) don't bisect the default heuristics.
    requestHandler: new NodeHttpHandler({
      requestTimeout: 60_000,
      connectionTimeout: 30_000,
    }),
  });
}

async function r2Has(
  client: S3Client,
  bucket: string,
  key: string,
): Promise<boolean> {
  try {
    await client.send(new HeadObjectCommand({Bucket: bucket, Key: key}));
    return true;
  } catch (e: unknown) {
    const err = e as {$metadata?: {httpStatusCode?: number}};
    if (err.$metadata?.httpStatusCode === 404) return false;
    throw e;
  }
}

async function r2Put(
  client: S3Client,
  bucket: string,
  key: string,
  body: Buffer,
): Promise<void> {
  await client.send(
    new PutObjectCommand({
      Bucket: bucket,
      Key: key,
      Body: body,
      ContentType: 'audio/mpeg',
      CacheControl: 'public, max-age=31536000, immutable',
    }),
  );
}

// ─── HTTP download (handles redirects, returns Buffer) ──────────────────────

function httpGetBuffer(url: string, redirectsLeft = 5): Promise<Buffer> {
  return new Promise((resolve, reject) => {
    const req = https.get(url, res => {
      const status = res.statusCode ?? 0;
      if ([301, 302, 303, 307, 308].includes(status)) {
        const loc = res.headers.location;
        if (!loc || redirectsLeft <= 0) {
          reject(new Error(`Redirect with no Location or too many: ${url}`));
          return;
        }
        res.resume();
        httpGetBuffer(loc, redirectsLeft - 1).then(resolve, reject);
        return;
      }
      if (status !== 200) {
        reject(new Error(`HTTP ${status} fetching ${url}`));
        return;
      }
      const chunks: Buffer[] = [];
      res.on('data', c => chunks.push(c as Buffer));
      res.on('end', () => resolve(Buffer.concat(chunks)));
      res.on('error', reject);
    });
    req.on('error', reject);
    req.setTimeout(60_000, () => {
      req.destroy(new Error(`Timeout fetching ${url}`));
    });
  });
}

// ─── Audio format sniffing + transcoding ────────────────────────────────────
//
// Sprint 3 lesson: the v3 backend stored Safa Ghoulem's recordings as a mix
// of MP3, M4A (Apple AAC-LC), and WAV — all served at the same `recitation.file`
// URL with no content-type discrimination. The original Sprint 2 migration
// uploaded these to R2 with `.mp3` keys and `audio/mpeg` content-type, which
// iOS's audio decoder silently rejects for M4A files (spinner → no sound).
//
// Defense: sniff magic bytes after download. If it's not real MP3, transcode
// via ffmpeg before upload. This keeps the catalog/URL contract simple
// (`{server}/{NNN}.mp3`) while accepting heterogeneous source content.

type AudioFormat = 'mp3' | 'm4a' | 'wav' | 'ogg' | 'flac' | 'unknown';

function sniffAudioFormat(buf: Buffer): AudioFormat {
  if (buf.length < 12) return 'unknown';
  // ID3v2 header → MP3
  if (buf[0] === 0x49 && buf[1] === 0x44 && buf[2] === 0x33) return 'mp3';
  // MPEG audio frame sync (0xFFE0 mask) → MP3
  if (buf[0] === 0xff && (buf[1] & 0xe0) === 0xe0) return 'mp3';
  // RIFF....WAVE → WAV
  if (
    buf[0] === 0x52 &&
    buf[1] === 0x49 &&
    buf[2] === 0x46 &&
    buf[3] === 0x46 &&
    buf[8] === 0x57 &&
    buf[9] === 0x41 &&
    buf[10] === 0x56 &&
    buf[11] === 0x45
  )
    return 'wav';
  // ISO BMFF (M4A/MP4): bytes 4..7 = 'ftyp'
  if (buf[4] === 0x66 && buf[5] === 0x74 && buf[6] === 0x79 && buf[7] === 0x70)
    return 'm4a';
  // OggS → Ogg Vorbis
  if (buf[0] === 0x4f && buf[1] === 0x67 && buf[2] === 0x67 && buf[3] === 0x53)
    return 'ogg';
  // fLaC → FLAC
  if (buf[0] === 0x66 && buf[1] === 0x4c && buf[2] === 0x61 && buf[3] === 0x43)
    return 'flac';
  return 'unknown';
}

function checkFfmpegAvailable(): void {
  const r = spawnSync('ffmpeg', ['-version'], {stdio: 'ignore'});
  if (r.error || r.status !== 0) {
    throw new Error(
      'ffmpeg not found in PATH. Install with `brew install ffmpeg` (macOS) or apt/yum (linux). ' +
        'The migration needs it to transcode non-MP3 source files to MP3 before upload.',
    );
  }
}

/**
 * Transcode an in-memory audio buffer of any format ffmpeg understands into
 * a 192k CBR MP3 buffer.
 *
 * Sprint 5 lesson (S5.2 follow-on): the original implementation piped both
 * stdin and stdout through `spawnSync({input})`. That deadlocks once the
 * source exceeds the OS pipe buffer (~64KB on macOS) — Node's spawnSync
 * doesn't drain stdout while feeding stdin, so ffmpeg fills its output
 * buffer and blocks, then the parent process never finishes writing. Result:
 * ffmpeg sees ~0 bytes on stdin and emits a 150-400 byte empty MP3, which
 * the calling code then happily uploads to R2 (overwriting the real audio).
 * The pipe path was never exercised on a large file before Sprint 5 so it
 * survived undetected.
 *
 * Fix: write source to a temp file, ffmpeg reads from disk, output to a
 * second temp file, both cleaned up after read. Same pattern as Sprint 3's
 * fix-safa-formats.mjs which always worked. Sanity-checks output size
 * before returning so silent corruption is caught at this layer.
 */
function transcodeToMp3(input: Buffer): Buffer {
  const STAGE_DIR = path.join(os.tmpdir(), 'qariah-transcode');
  fs.mkdirSync(STAGE_DIR, {recursive: true});
  const stamp = `${Date.now()}-${Math.random().toString(36).slice(2, 8)}`;
  const inPath = path.join(STAGE_DIR, `in-${stamp}.bin`);
  const outPath = path.join(STAGE_DIR, `out-${stamp}.mp3`);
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
      throw new Error(
        `ffmpeg transcode failed (${r.status}): ${r.stderr.toString().slice(0, 500)}`,
      );
    }
    const out = fs.readFileSync(outPath);
    if (out.length < 1024) {
      throw new Error(
        `ffmpeg output suspiciously small: ${out.length} bytes (likely empty MP3)`,
      );
    }
    return out;
  } finally {
    try {
      fs.unlinkSync(inPath);
    } catch {
      // The temporary file is already gone.
    }
    try {
      fs.unlinkSync(outPath);
    } catch {
      // The temporary file is already gone.
    }
  }
}

// ─── Main ────────────────────────────────────────────────────────────────────

interface Args {
  apply: boolean;
  reciterFilter?: string;
  skipExisting: boolean;
  /** Skip the magic-byte sniff and transcode-to-MP3 step (legacy Sprint 2 behavior). */
  allowNonMp3: boolean;
}

function parseArgs(): Args {
  const argv = process.argv.slice(2);
  const reciterIdx = argv.indexOf('--reciter');
  return {
    apply: argv.includes('--apply'),
    reciterFilter: reciterIdx >= 0 ? argv[reciterIdx + 1] : undefined,
    skipExisting: argv.includes('--skip-existing'),
    allowNonMp3: argv.includes('--allow-non-mp3'),
  };
}

function pad(n: number): string {
  return String(n).padStart(3, '0');
}

async function main(): Promise<void> {
  const args = parseArgs();
  const env = loadEnv();
  if (args.apply && !args.allowNonMp3) {
    checkFfmpegAvailable();
  }
  const catalogPath = path.join(
    __dirname,
    '..',
    'assets',
    'data',
    'catalog.json',
  );
  const catalog: CatalogReciter[] = JSON.parse(
    fs.readFileSync(catalogPath, 'utf8'),
  );

  const plans = planUploads(catalog, args.reciterFilter);
  console.log(`Mode: ${args.apply ? 'APPLY' : 'DRY-RUN'}`);
  console.log(
    `Transcode policy: ${args.allowNonMp3 ? 'permissive (--allow-non-mp3)' : 'strict (sniff + transcode non-MP3 to MP3)'}`,
  );
  console.log(
    `Bucket: ${env.CF_BUCKET}  endpoint: ${env.CF_ACCT_ID}.r2.cloudflarestorage.com`,
  );
  console.log(`Plan: ${plans.length} (reciter, narration) groups`);
  for (const p of plans) {
    console.log(
      `  - ${p.reciterName} / ${p.rewayatName}  →  reciters/${p.slug}/${p.narration}/  (${p.surahs.length} surahs)`,
    );
  }
  if (!args.apply) {
    console.log('\nDry run. Re-run with --apply to perform uploads.');
    return;
  }

  const client = r2Client(env);
  let uploaded = 0;
  let skippedExisting = 0;
  let missing = 0;
  const failures: Array<{key: string; reason: string}> = [];

  for (const plan of plans) {
    console.log(`\n=== ${plan.reciterName} / ${plan.rewayatName} ===`);
    let v3: V3Reciter;
    let recitations: V3Recitation[];
    try {
      v3 = await findV3Reciter(plan.reciterName, env.QARIAH_API_TOKEN);
      recitations = await listV3Recitations(v3._id, env.QARIAH_API_TOKEN);
    } catch (e) {
      console.error(`  v3 lookup failed: ${(e as Error).message}`);
      for (const s of plan.surahs) {
        failures.push({
          key: `reciters/${plan.slug}/${plan.narration}/${pad(s)}.mp3`,
          reason: 'v3 lookup failed',
        });
      }
      continue;
    }
    // Filter to recitations matching this rewayat's narration
    const inNarration = recitations.filter(r =>
      matchesNarration(r.recitation_style?.name ?? '', plan.narration),
    );
    const bySurah = new Map<number, V3Recitation>();
    for (const r of inNarration) {
      const idx = r.surah_info?.index;
      if (idx && !bySurah.has(idx)) bySurah.set(idx, r);
    }
    console.log(
      `  v3 ${v3._id} → ${recitations.length} total, ${inNarration.length} matching narration "${plan.narration}"`,
    );

    for (const surah of plan.surahs) {
      const key = `reciters/${plan.slug}/${plan.narration}/${pad(surah)}.mp3`;
      const recitation = bySurah.get(surah);
      if (!recitation) {
        console.warn(`  surah ${pad(surah)}: NOT FOUND in v3`);
        missing++;
        failures.push({key, reason: 'no matching v3 recitation'});
        continue;
      }
      if (args.skipExisting && (await r2Has(client, env.CF_BUCKET, key))) {
        console.log(`  surah ${pad(surah)}: already in R2 (skipped)`);
        skippedExisting++;
        continue;
      }
      try {
        let body = await httpGetBuffer(recitation.file);
        const fmt = sniffAudioFormat(body);
        if (fmt !== 'mp3' && !args.allowNonMp3) {
          if (fmt === 'unknown') {
            throw new Error(
              `Source bytes are not a recognized audio format (first 12 bytes: ${body.slice(0, 12).toString('hex')})`,
            );
          }
          const orig = body.length;
          body = transcodeToMp3(body);
          console.log(
            `  surah ${pad(surah)}: source was ${fmt}, transcoded to MP3 (${orig.toLocaleString()} → ${body.length.toLocaleString()} bytes)`,
          );
        }
        await r2Put(client, env.CF_BUCKET, key, body);
        console.log(
          `  surah ${pad(surah)}: uploaded ${body.length.toLocaleString()} bytes`,
        );
        uploaded++;
      } catch (e) {
        const reason = (e as Error).message;
        console.error(`  surah ${pad(surah)}: FAILED — ${reason}`);
        failures.push({key, reason});
      }
    }
  }

  console.log('\n─── Summary ───');
  console.log(`Uploaded:        ${uploaded}`);
  console.log(`Skipped (exist): ${skippedExisting}`);
  console.log(`Missing in v3:   ${missing}`);
  console.log(`Failed:          ${failures.length}`);
  if (failures.length) {
    console.log('\nFailures:');
    for (const f of failures.slice(0, 50))
      console.log(`  ${f.key}: ${f.reason}`);
    if (failures.length > 50)
      console.log(`  ...and ${failures.length - 50} more`);
    process.exitCode = 1;
  }
}

main().catch(e => {
  console.error('Fatal:', e);
  process.exit(1);
});
