/**
 * Sprint 5 S5.2 follow-on: surgical re-upload of the 10 codec-mismatched
 * keys flagged by `verify-catalog-urls.ts --fast` after the
 * new.qariah-storage.xyz custom-domain swap. Mirrors the Sprint 3
 * `fix-safa-formats.mjs` pattern but parameterized by R2 key + sources
 * pulled live from api.v3.qariah.app (so we always re-fetch fresh source
 * bytes rather than relying on a stale local stage dir).
 *
 * For each failing key:
 *   1. Look up reciter + narration + surah from the key path.
 *   2. Resolve v3 reciter id + listV3Recitations, find recording for surah.
 *   3. Download recitation.file source bytes.
 *   4. Sniff magic bytes (mirrors migrate-v3-to-r2.ts sniffAudioFormat).
 *   5. If not real MP3, ffmpeg-transcode to 192k CBR LAME.
 *   6. PUT to R2 (overwrite) with audio/mpeg content-type.
 *   7. HEAD-verify after upload (Range bytes=0-15 + magic-byte check).
 *
 * Run with `--apply` to actually upload; default is dry-run.
 *
 *   npx tsx scripts/fix-codec-mismatches.mjs           # dry run, default targets
 *   npx tsx scripts/fix-codec-mismatches.mjs --apply
 *
 * Sprint 6: pass `--from-verify-log <path>` to derive targets dynamically
 * from a `verify-catalog-urls.ts` failure log. Cross-refs the catalog to
 * resolve slug → reciter-name + narration-keyword.
 *
 *   node scripts/fix-codec-mismatches.mjs --from-verify-log "$TMPDIR/qariah-backfill-verify.log" --apply
 */
import {
  S3Client,
  PutObjectCommand,
  HeadObjectCommand,
} from '@aws-sdk/client-s3';
import {NodeHttpHandler} from '@smithy/node-http-handler';
import {spawnSync} from 'node:child_process';
import * as fs from 'node:fs';
import * as path from 'node:path';
import * as os from 'node:os';

const {CF_ACCT_ID, CF_ACCESS_ID, CF_SECRET_KEY, CF_BUCKET, CDN_DOMAIN} =
  process.env;
const QARIAH_API_TOKEN = process.env.QARIAH_API_TOKEN ?? 'Qariah-APP';
const APPLY = process.argv.includes('--apply');

if (!CF_ACCT_ID || !CF_ACCESS_ID || !CF_SECRET_KEY || !CF_BUCKET) {
  console.error('Missing CF_* env vars');
  process.exit(1);
}

// Default failing keys from verify-catalog-urls.ts run 2026-05-04 (Sprint 5).
// Format: [r2-key, reciter-name-as-in-catalog, narration-keyword, surah-number]
const DEFAULT_TARGETS = [
  ['reciters/zaynab-talha/hafs/002.mp3', 'Zaynab Talha', 'hafs', 2],
  ['reciters/zaynab-talha/hafs/040.mp3', 'Zaynab Talha', 'hafs', 40],
  ['reciters/zaynab-talha/hafs/041.mp3', 'Zaynab Talha', 'hafs', 41],
  ['reciters/zaynab-talha/hafs/106.mp3', 'Zaynab Talha', 'hafs', 106],
  ['reciters/hajar-boussaq/warsh/016.mp3', 'Hajar Boussaq', 'warsh', 16],
  ['reciters/hajar-boussaq/warsh/023.mp3', 'Hajar Boussaq', 'warsh', 23],
  ['reciters/hajar-boussaq/warsh/032.mp3', 'Hajar Boussaq', 'warsh', 32],
  ['reciters/hajar-boussaq/warsh/035.mp3', 'Hajar Boussaq', 'warsh', 35],
  ['reciters/hajar-boussaq/warsh/039.mp3', 'Hajar Boussaq', 'warsh', 39],
  ['reciters/safa-ghoulem/qaloon/061.mp3', 'Safa Ghoulem', 'qaloon', 61],
];

/**
 * Sprint 6: derive TARGETS from a verify-catalog-urls.ts log so the script
 * is reusable for arbitrary backfill failures. Parses lines of the form
 *
 *   ✗ [N/M] <Reciter Name> · <Rewayat Name> · surah <NNN> — <reason>
 *
 * AND/OR the trailing block:
 *
 *   Failed URLs:
 *     https://<cdn>/reciters/<slug>/<narration>/<NNN>.mp3 → <reason>
 *
 * We use the URL block as the source of truth for r2-key, then cross-ref
 * the catalog (assets/data/catalog.json) for reciter name + narration
 * keyword (since the URL only has the slug).
 */
function parseVerifyLog(logPath, catalogPath) {
  const log = fs.readFileSync(logPath, 'utf8');
  const catalog = JSON.parse(fs.readFileSync(catalogPath, 'utf8'));
  // Build slug → {reciterName, narration} map from catalog
  const slugToInfo = new Map();
  for (const r of catalog) {
    for (const rw of r.rewayat) {
      const m = rw.server.match(/\/reciters\/([^/]+)\/([^/]+)\/?$/);
      if (m)
        slugToInfo.set(`${m[1]}/${m[2]}`, {
          reciterName: r.name,
          narration: m[2],
        });
    }
  }

  const targets = [];
  const seen = new Set();
  // Match URL lines: any line containing `/reciters/<slug>/<narration>/<NNN>.mp3`
  const re = /\/reciters\/([^/]+)\/([^/]+)\/(\d{3})\.mp3/g;
  let match;
  // We only want failing URLs — the verify log puts ✗ marks on failures.
  // Walk line-by-line and only keep matches on lines with ✗ or in the
  // "Failed URLs:" trailing block.
  let inFailedBlock = false;
  for (const line of log.split(/\r?\n/)) {
    if (line.startsWith('Failed URLs:')) {
      inFailedBlock = true;
      continue;
    }
    if (inFailedBlock && /^\s*$/.test(line)) {
      inFailedBlock = false;
    }
    const isFailLine = line.includes('✗') || inFailedBlock;
    if (!isFailLine) continue;
    re.lastIndex = 0;
    while ((match = re.exec(line))) {
      const [, slug, narration, padded] = match;
      const key = `reciters/${slug}/${narration}/${padded}.mp3`;
      if (seen.has(key)) continue;
      seen.add(key);
      const info = slugToInfo.get(`${slug}/${narration}`);
      if (!info) {
        console.warn(
          `  ⚠ catalog lookup failed for slug=${slug} narration=${narration} — skipping ${key}`,
        );
        continue;
      }
      targets.push([key, info.reciterName, narration, parseInt(padded, 10)]);
    }
  }
  return targets;
}

function resolveTargets() {
  const argv = process.argv.slice(2);
  const i = argv.indexOf('--from-verify-log');
  if (i >= 0) {
    const logPath = argv[i + 1];
    if (!logPath) throw new Error('--from-verify-log requires a path arg');
    const catalogPath = path.join(
      process.cwd(),
      'assets',
      'data',
      'catalog.json',
    );
    const t = parseVerifyLog(logPath, catalogPath);
    console.log(`Parsed ${t.length} failing keys from ${logPath}`);
    return t;
  }
  return DEFAULT_TARGETS;
}

const TARGETS = resolveTargets();

const V3_BASE = 'https://api.v3.qariah.app/api';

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

async function v3Fetch(path) {
  const res = await fetch(`${V3_BASE}${path}`, {
    headers: {'Api-Access-Token': QARIAH_API_TOKEN},
  });
  if (!res.ok) throw new Error(`v3 ${res.status} — ${path}`);
  const body = await res.json();
  if (body.error)
    throw new Error(`v3 error ${path}: ${JSON.stringify(body.error)}`);
  return body.success?.data;
}

async function findReciter(name) {
  const data = await v3Fetch(
    `/reciters?search=${encodeURIComponent(name)}&limit=5`,
  );
  const items = Array.isArray(data) ? data : (data.items ?? []);
  const exact = items.find(r => r.name.toLowerCase() === name.toLowerCase());
  return exact ?? items[0];
}

async function listRecitations(reciterId) {
  const PAGE_SIZE = 100;
  const all = [];
  for (let page = 1; page <= 20; page++) {
    const data = await v3Fetch(
      `/reciters/${reciterId}/recitations?limit=${PAGE_SIZE}&page=${page}`,
    );
    const items = Array.isArray(data) ? data : (data.items ?? []);
    all.push(...items);
    if (items.length < PAGE_SIZE) break;
  }
  // Dedup like migrate-v3-to-r2: prior sprint observed Zaynab returning each surah twice.
  const seen = new Set();
  const out = [];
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

function narrationMatches(slugOrName, keyword) {
  const s = (slugOrName ?? '').toLowerCase();
  switch (keyword) {
    case 'hafs':
      return s.includes('hafs');
    case 'warsh':
      return s.includes('warsh');
    case 'qaloon':
      return s.includes('qaloon') || s.includes('qalon');
    case 'susi':
      return s.includes('susi') || s.includes('sūsī') || s.includes('assosi');
    default:
      return s.includes(keyword);
  }
}

function sniff(buf) {
  if (buf.length < 12) return 'unknown';
  if (buf[0] === 0x49 && buf[1] === 0x44 && buf[2] === 0x33) return 'mp3';
  if (buf[0] === 0xff && (buf[1] & 0xe0) === 0xe0) return 'mp3';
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
  if (buf[4] === 0x66 && buf[5] === 0x74 && buf[6] === 0x79 && buf[7] === 0x70)
    return 'm4a';
  if (buf[0] === 0x4f && buf[1] === 0x67 && buf[2] === 0x67 && buf[3] === 0x53)
    return 'ogg';
  if (buf[0] === 0x66 && buf[1] === 0x4c && buf[2] === 0x61 && buf[3] === 0x43)
    return 'flac';
  return 'unknown';
}

function transcodeToMp3(input, srcExt) {
  // Sprint 5 lesson: spawnSync with piped `input` deadlocks once the input
  // exceeds the OS pipe buffer (~64KB on macOS). The first run of this
  // fix script hit that — ffmpeg saw 0-byte stdin and emitted ~150-byte
  // empty MP3s, replacing real audio in R2. Use temp files instead.
  const STAGE_DIR = path.join(os.tmpdir(), 'qariah-codec-fix');
  fs.mkdirSync(STAGE_DIR, {recursive: true});
  const stamp = `${Date.now()}-${Math.random().toString(36).slice(2, 8)}`;
  const inPath = path.join(STAGE_DIR, `in-${stamp}.${srcExt}`);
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
        `ffmpeg failed (${r.status}): ${r.stderr.toString().slice(0, 500)}`,
      );
    }
    const out = fs.readFileSync(outPath);
    if (out.length < 1024) {
      throw new Error(`ffmpeg output suspiciously small: ${out.length} bytes`);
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

async function httpGetBuffer(url, hops = 0) {
  if (hops > 5) throw new Error(`too many redirects: ${url}`);
  const res = await fetch(url, {redirect: 'manual'});
  if (res.status >= 300 && res.status < 400) {
    const loc = res.headers.get('location');
    if (!loc)
      throw new Error(`${res.status} redirect without location: ${url}`);
    return httpGetBuffer(loc, hops + 1);
  }
  if (!res.ok) throw new Error(`${res.status} ${res.statusText} — ${url}`);
  return Buffer.from(await res.arrayBuffer());
}

function checkFfmpeg() {
  const r = spawnSync('ffmpeg', ['-version'], {stdio: 'ignore'});
  if (r.error || r.status !== 0) {
    throw new Error('ffmpeg not found — `brew install ffmpeg`');
  }
}

async function main() {
  checkFfmpeg();
  console.log(
    `Mode: ${APPLY ? 'APPLY (will overwrite R2)' : 'dry-run (no writes)'}`,
  );
  console.log(`Bucket: ${CF_BUCKET} | CDN: ${CDN_DOMAIN ?? '(none)'}`);

  // Group targets by reciter to amortize the v3 reciter+listing fetch.
  const byReciter = new Map();
  for (const t of TARGETS) {
    if (!byReciter.has(t[1])) byReciter.set(t[1], []);
    byReciter.get(t[1]).push(t);
  }

  const results = [];
  for (const [reciterName, items] of byReciter) {
    console.log(`\n── ${reciterName} (${items.length} files) ──`);
    const v3 = await findReciter(reciterName);
    if (!v3) {
      console.error(`  v3 reciter not found`);
      continue;
    }
    const recitations = await listRecitations(v3._id);
    console.log(`  v3 reciter ${v3._id} (${recitations.length} recitations)`);

    for (const [key, , narration, surah] of items) {
      const r = recitations.find(
        rec =>
          rec.surah_info?.index === surah &&
          narrationMatches(rec.recitation_style?.name ?? '', narration),
      );
      if (!r) {
        console.error(
          `  ✗ ${key}: no v3 match (surah=${surah}, narration=${narration})`,
        );
        results.push({key, ok: false, reason: 'no v3 source'});
        continue;
      }
      const url = r.file;
      console.log(`  → ${key}`);
      console.log(`    src: ${url}`);
      const src = await httpGetBuffer(url);
      const fmt = sniff(src);
      console.log(
        `    src-format: ${fmt} (${(src.length / 1024 / 1024).toFixed(1)} MB)`,
      );

      let body, finalFmt;
      if (fmt === 'mp3') {
        body = src;
        finalFmt = 'mp3 (passthrough)';
      } else {
        if (!APPLY) {
          console.log(`    would transcode ${fmt} → mp3 (skipped: dry run)`);
          results.push({key, ok: true, reason: `dry: src=${fmt}`});
          continue;
        }
        const out = transcodeToMp3(src, fmt);
        body = out;
        finalFmt = `mp3 (transcoded from ${fmt})`;
        console.log(
          `    transcoded: ${(out.length / 1024 / 1024).toFixed(1)} MB`,
        );
      }

      if (!APPLY) {
        console.log(`    would PUT ${key} ${finalFmt} (skipped: dry run)`);
        results.push({key, ok: true, reason: `dry: would put ${finalFmt}`});
        continue;
      }

      await s3.send(
        new PutObjectCommand({
          Bucket: CF_BUCKET,
          Key: key,
          Body: body,
          ContentType: 'audio/mpeg',
          CacheControl: 'public, max-age=31536000',
        }),
      );
      console.log(`    ✓ uploaded ${finalFmt}`);

      // Quick HEAD verify
      const head = await s3.send(
        new HeadObjectCommand({Bucket: CF_BUCKET, Key: key}),
      );
      console.log(`    R2 HEAD: ${head.ContentLength} B, etag=${head.ETag}`);

      // Public CDN sniff
      if (CDN_DOMAIN) {
        const cdnUrl = `https://${CDN_DOMAIN}/${key}`;
        const cdnRes = await fetch(cdnUrl, {headers: {Range: 'bytes=0-15'}});
        const cdnBuf = Buffer.from(await cdnRes.arrayBuffer());
        const cdnFmt = sniff(cdnBuf);
        console.log(`    CDN ${cdnRes.status} sniff: ${cdnFmt}`);
        if (cdnFmt !== 'mp3') {
          console.error(`    !! CDN still returns ${cdnFmt}`);
        }
      }
      results.push({key, ok: true, reason: finalFmt});
    }
  }

  console.log(`\n── Summary ──`);
  let pass = 0,
    fail = 0;
  for (const r of results) {
    if (r.ok) pass++;
    else fail++;
    console.log(`  ${r.ok ? '✓' : '✗'} ${r.key}: ${r.reason}`);
  }
  console.log(`\n${pass}/${results.length} OK, ${fail} failed.`);
  if (!APPLY)
    console.log(`\nDry run. Re-run with --apply to actually overwrite R2.`);
  process.exit(fail > 0 ? 1 : 0);
}

main().catch(e => {
  console.error(e);
  process.exit(1);
});
