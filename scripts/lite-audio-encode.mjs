#!/usr/bin/env node
// @ai-generated
//
// scripts/lite-audio-encode.mjs
// -----------------------------
// TECH_DEBT #197 (owner decision 2026-11-28, D1 A): make a lighter copy of
// every recitation file in the live catalog. The copy is 64 kbps mono MP3 at
// the sample rate of the original. The copy goes to R2 at `lite/` + the key of
// the original. The script never writes, changes or deletes a key outside
// `lite/`. The catalog does not change here: a later step adds `server_lite`.
//
// For each file, one worker does these steps, one file at a time:
//   download the original → encode → check the duration → upload → delete.
// The script rejects a copy when its duration differs from the original by
// more than 50 ms. A rejected copy is not uploaded.
//
// The script is resumable. It skips a lite key that exists in R2 and that has
// an `ok` line in the manifest.
//
// Usage:
//   node scripts/lite-audio-encode.mjs --dry-run
//   node scripts/lite-audio-encode.mjs --reciter=<slug> [--workers=N]
//   node scripts/lite-audio-encode.mjs [--workers=N] [--retry-failed]
//
// Paths (environment variable first, then the default):
//   LITE_AUDIO_DIR      $HOME/claude/.scratch/lite-audio  (manifest + work/)
//   CF_ACCT_ID, CF_ACCESS_ID, CF_SECRET_KEY, CF_BUCKET  (else .env.local)
//
// The R2 credentials go to rclone through environment variables only. The
// script never prints them and never writes an rclone config file.

import {execFileSync, spawn} from 'node:child_process';
import {
  appendFileSync,
  existsSync,
  mkdirSync,
  readFileSync,
  rmSync,
  statSync,
  statfsSync,
} from 'node:fs';
import {homedir} from 'node:os';
import {dirname, join} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';

export const CATALOG_URL =
  'https://new.qariah-storage.xyz/catalog/catalog-v1.json';
export const LITE_PREFIX = 'lite/';
export const MAX_DELTA_MS = 50;
export const MIN_FREE_GB = 30;
export const MAX_WORKERS = 4;

// --- Key list ---------------------------------------------------------------

/**
 * The ayah range of the suffixed file, or undefined. A port of
 * `suffixedAudioRange` in utils/recitationAudioUrl.ts. Keep the two the same.
 */
export function suffixedAudioRange(metadata, surahId) {
  const entry = Array.isArray(metadata)
    ? metadata.find(m => m?.surah === surahId)
    : undefined;
  if (!entry || entry.audio_path !== 'suffixed' || entry.is_full !== false) {
    return undefined;
  }
  const range = entry.range;
  if (
    !range ||
    !Number.isInteger(range.from) ||
    !Number.isInteger(range.to) ||
    range.from < 1 ||
    range.to < range.from
  ) {
    return undefined;
  }
  return range;
}

/** A port of `recitationAudioUrl` in utils/recitationAudioUrl.ts. */
export function recitationAudioUrl(rewayat, surahId) {
  const padded = String(surahId).padStart(3, '0');
  const range = suffixedAudioRange(rewayat.surah_metadata, Number(surahId));
  return range
    ? `${rewayat.server}/${padded}-${range.from}-${range.to}.mp3`
    : `${rewayat.server}/${padded}.mp3`;
}

/** The lite key of an original key. */
export function liteKeyFor(originalKey) {
  if (originalKey.startsWith(LITE_PREFIX)) {
    throw new Error(`key is already a lite key: ${originalKey}`);
  }
  return LITE_PREFIX + originalKey;
}

/** The R2 key of a public file URL: the path without the leading slash. */
export function keyOfUrl(url) {
  return decodeURIComponent(new URL(url).pathname.replace(/^\//, ''));
}

/**
 * Every file that the app can ask for, one entry for each original key.
 * `reciter` limits the list to one reciter slug.
 */
export function buildKeyList(catalog, {reciter} = {}) {
  const reciters = Array.isArray(catalog) ? catalog : (catalog?.reciters ?? []);
  const seen = new Set();
  const out = [];
  for (const r of reciters) {
    if (reciter && r.slug !== reciter) continue;
    for (const w of r.rewayat ?? []) {
      if (!w?.server) continue;
      const rewayah = w.server.replace(/\/+$/, '').split('/').pop();
      for (const surah of w.surah_list ?? []) {
        if (!Number.isInteger(surah) || surah < 1 || surah > 114) continue;
        const url = recitationAudioUrl(w, surah);
        const originalKey = keyOfUrl(url);
        if (seen.has(originalKey)) continue;
        seen.add(originalKey);
        out.push({
          reciter: r.slug,
          rewayah,
          server: w.server,
          surah,
          originalKey,
          liteKey: liteKeyFor(originalKey),
        });
      }
    }
  }
  return out;
}

// --- Environment ------------------------------------------------------------

function repoRoot() {
  return join(dirname(fileURLToPath(import.meta.url)), '..');
}

// The .env.local of this checkout, else the one of the main checkout (a
// worktree has no .env.local).
function envLocalFile() {
  const here = join(repoRoot(), '.env.local');
  if (existsSync(here)) return here;
  try {
    const common = execFileSync(
      'git',
      [
        '-C',
        repoRoot(),
        'rev-parse',
        '--path-format=absolute',
        '--git-common-dir',
      ],
      {encoding: 'utf8'},
    ).trim();
    const mainFile = join(dirname(common), '.env.local');
    if (existsSync(mainFile)) return mainFile;
  } catch {
    // Not a git checkout. Use the environment only.
  }
  return undefined;
}

function readEnvLocal() {
  const file = envLocalFile();
  const vals = {};
  if (!file) return vals;
  for (const line of readFileSync(file, 'utf8').split('\n')) {
    const m = line.match(/^\s*(?:export\s+)?([A-Z0-9_]+)\s*=\s*(.*)\s*$/);
    if (m) vals[m[1]] = m[2].replace(/^['"]|['"]$/g, '');
  }
  return vals;
}

function r2Env() {
  const local = readEnvLocal();
  const get = name => process.env[name] || local[name];
  const need = ['CF_ACCT_ID', 'CF_ACCESS_ID', 'CF_SECRET_KEY', 'CF_BUCKET'];
  const missing = need.filter(n => !get(n));
  if (missing.length)
    throw new Error(`missing R2 settings: ${missing.join(', ')}`);
  return {
    bucket: get('CF_BUCKET'),
    env: {
      ...process.env,
      RCLONE_CONFIG_LITER2_TYPE: 's3',
      RCLONE_CONFIG_LITER2_PROVIDER: 'Cloudflare',
      RCLONE_CONFIG_LITER2_ENDPOINT: `https://${get('CF_ACCT_ID')}.r2.cloudflarestorage.com`,
      RCLONE_CONFIG_LITER2_ACCESS_KEY_ID: get('CF_ACCESS_ID'),
      RCLONE_CONFIG_LITER2_SECRET_ACCESS_KEY: get('CF_SECRET_KEY'),
      RCLONE_CONFIG_LITER2_NO_CHECK_BUCKET: 'true',
    },
  };
}

function run(cmd, args, env) {
  return new Promise(resolve => {
    const p = spawn(cmd, args, {env: env ?? process.env});
    let out = '';
    let err = '';
    p.stdout.on('data', d => (out += d));
    p.stderr.on('data', d => (err += d));
    p.on('close', code => resolve({code, out, err: err.slice(-600)}));
  });
}

function freeGb(dir) {
  const s = statfsSync(dir);
  return (s.bavail * s.bsize) / 1024 ** 3;
}

// The duration of the decoded audio, in ms (10 ms steps). A VBR original with
// no Xing header gives a wrong header duration (an estimate from the bit
// rate), so the script decodes both files when the header durations differ.
async function decodedMs(file) {
  const r = await run('ffmpeg', [
    '-nostdin',
    '-i',
    file,
    '-map',
    '0:a:0',
    '-f',
    'null',
    '-',
  ]);
  const times = [...r.err.matchAll(/time=(\d+):(\d+):(\d+(?:\.\d+)?)/g)];
  const t = times.at(-1);
  if (r.code !== 0 || !t)
    throw new Error(`decode failed: ${r.err.slice(-200)}`);
  return Math.round(
    (Number(t[1]) * 3600 + Number(t[2]) * 60 + Number(t[3])) * 1000,
  );
}

async function probe(file) {
  const r = await run('ffprobe', [
    '-v',
    'error',
    '-select_streams',
    'a:0',
    '-show_entries',
    'stream=sample_rate,channels,bit_rate:format=duration',
    '-of',
    'json',
    file,
  ]);
  if (r.code !== 0) throw new Error(`ffprobe failed: ${r.err}`);
  const j = JSON.parse(r.out);
  const s = j.streams?.[0] ?? {};
  return {
    ms: Math.round(Number(j.format?.duration) * 1000),
    sampleRate: Number(s.sample_rate),
    channels: Number(s.channels),
    bitRate: Number(s.bit_rate),
  };
}

// --- Main -------------------------------------------------------------------

function parseArgs(argv) {
  const a = {
    dryRun: false,
    reciter: undefined,
    workers: MAX_WORKERS,
    retryFailed: false,
  };
  for (const arg of argv) {
    if (arg === '--dry-run') a.dryRun = true;
    else if (arg === '--retry-failed') a.retryFailed = true;
    else if (arg.startsWith('--reciter=')) a.reciter = arg.slice(10);
    else if (arg.startsWith('--workers=')) a.workers = Number(arg.slice(10));
    else throw new Error(`unknown argument: ${arg}`);
  }
  if (!Number.isInteger(a.workers) || a.workers < 1) a.workers = 1;
  a.workers = Math.min(a.workers, MAX_WORKERS);
  return a;
}

function readManifest(file) {
  const last = new Map();
  if (!existsSync(file)) return last;
  for (const line of readFileSync(file, 'utf8').split('\n')) {
    if (!line.trim()) continue;
    try {
      const e = JSON.parse(line);
      last.set(e.key, e);
    } catch {
      // A torn line from a killed run. Ignore it.
    }
  }
  return last;
}

async function main() {
  const args = parseArgs(process.argv.slice(2));
  const dir =
    process.env.LITE_AUDIO_DIR ||
    join(homedir(), 'claude', '.scratch', 'lite-audio');
  const workDir = join(dir, 'work');
  const manifestFile = join(dir, 'manifest.ndjson');
  mkdirSync(workDir, {recursive: true});

  const res = await fetch(`${CATALOG_URL}?t=${Date.now()}`);
  if (!res.ok) throw new Error(`catalog fetch: HTTP ${res.status}`);
  const list = buildKeyList(await res.json(), {reciter: args.reciter});
  if (args.reciter && list.length === 0)
    throw new Error(`no files for reciter ${args.reciter}`);

  const {bucket, env} = r2Env();
  const remote = `LITER2:${bucket}`;
  const ls = await run(
    'rclone',
    ['lsjson', '-R', '--files-only', `${remote}/${LITE_PREFIX}`],
    env,
  );
  if (ls.code !== 0 && !/not found|doesn't exist/i.test(ls.err)) {
    throw new Error(`rclone lsjson lite/: ${ls.err}`);
  }
  const existing = new Set(
    (ls.code === 0 ? JSON.parse(ls.out || '[]') : []).map(
      o => LITE_PREFIX + o.Path,
    ),
  );
  const manifest = readManifest(manifestFile);
  const todo = list.filter(f => {
    const m = manifest.get(f.originalKey);
    if (m?.status === 'ok' && existing.has(f.liteKey)) return false;
    if (m?.status === 'rejected' && !args.retryFailed) return false;
    return true;
  });
  const ranged = list.filter(f => /-\d+-\d+\.mp3$/.test(f.originalKey)).length;
  console.log(
    `lite-audio: ${list.length} files planned (${ranged} range files), ` +
      `${list.length - todo.length} done before, ${todo.length} to do, ` +
      `${args.workers} workers`,
  );
  if (args.dryRun) {
    for (const f of todo.slice(0, 5))
      console.log(`  ${f.originalKey} -> ${f.liteKey}`);
    return;
  }

  const counts = {ok: 0, rejected: 0, failed: 0};
  let next = 0;
  let stop = '';
  const record = e => {
    appendFileSync(
      manifestFile,
      JSON.stringify({...e, at: new Date().toISOString()}) + '\n',
    );
    counts[e.status] = (counts[e.status] ?? 0) + 1;
    const n = counts.ok + counts.rejected + counts.failed;
    console.log(
      `[${n}/${todo.length}] ${e.status} ${e.key}` +
        (e.delta_ms !== undefined ? ` delta=${e.delta_ms}ms` : '') +
        (e.error ? ` error=${e.error}` : ''),
    );
  };

  async function one(f, w) {
    if (!f.liteKey.startsWith(LITE_PREFIX))
      throw new Error(`not a lite key: ${f.liteKey}`);
    const src = join(workDir, `w${w}-in.mp3`);
    const dst = join(workDir, `w${w}-out.mp3`);
    const base = {
      key: f.originalKey,
      lite_key: f.liteKey,
      reciter: f.reciter,
      rewayah: f.rewayah,
      surah: f.surah,
    };
    try {
      const head = await run(
        'rclone',
        ['lsjson', '--metadata', `${remote}/${f.originalKey}`],
        env,
      );
      const meta = head.code === 0 ? JSON.parse(head.out)[0] : undefined;
      if (!meta) {
        record({...base, status: 'failed', error: 'original not found in R2'});
        return;
      }
      const dl = await run(
        'rclone',
        ['copyto', `${remote}/${f.originalKey}`, src],
        env,
      );
      if (dl.code !== 0) throw new Error(`download: ${dl.err}`);
      const orig = await probe(src);
      const enc = await run('ffmpeg', [
        '-nostdin',
        '-v',
        'error',
        '-y',
        '-i',
        src,
        '-map',
        '0:a:0',
        '-ac',
        '1',
        '-c:a',
        'libmp3lame',
        '-b:a',
        '64k',
        '-ar',
        String(orig.sampleRate),
        '-map_metadata',
        '-1',
        '-write_xing',
        '1',
        dst,
      ]);
      if (enc.code !== 0) throw new Error(`ffmpeg: ${enc.err}`);
      const lite = await probe(dst);
      const entry = {
        ...base,
        original_bytes: statSync(src).size,
        lite_bytes: statSync(dst).size,
        original_ms: orig.ms,
        lite_ms: lite.ms,
        delta_ms: Math.abs(lite.ms - orig.ms),
        sample_rate: orig.sampleRate,
        check: 'header',
      };
      if (entry.delta_ms > MAX_DELTA_MS) {
        const [o, l] = await Promise.all([decodedMs(src), decodedMs(dst)]);
        entry.header_delta_ms = entry.delta_ms;
        entry.original_ms = o;
        entry.lite_ms = l;
        entry.delta_ms = Math.abs(l - o);
        entry.check = 'decoded';
      }
      if (!(entry.delta_ms <= MAX_DELTA_MS) || lite.channels !== 1) {
        record({
          ...entry,
          status: 'rejected',
          error: lite.channels !== 1 ? `channels=${lite.channels}` : 'duration',
        });
        return;
      }
      const cacheControl =
        meta.Metadata?.['cache-control'] ||
        'public, max-age=31536000, immutable';
      const contentType = meta.Metadata?.['content-type'] || 'audio/mpeg';
      const up = await run(
        'rclone',
        [
          'copyto',
          dst,
          `${remote}/${f.liteKey}`,
          '--header-upload',
          `Content-Type: ${contentType}`,
          '--header-upload',
          `Cache-Control: ${cacheControl}`,
        ],
        env,
      );
      if (up.code !== 0) throw new Error(`upload: ${up.err}`);
      const check = await run(
        'rclone',
        ['lsjson', '--metadata', `${remote}/${f.liteKey}`],
        env,
      );
      const got = check.code === 0 ? JSON.parse(check.out)[0] : undefined;
      if (!got || got.Size !== entry.lite_bytes)
        throw new Error('upload check: size differs');
      if (
        got.Metadata?.['cache-control'] !== cacheControl ||
        got.Metadata?.['content-type'] !== contentType
      ) {
        throw new Error('upload check: headers differ');
      }
      record({...entry, status: 'ok'});
    } catch (e) {
      record({
        ...base,
        status: 'failed',
        error: String(e.message ?? e).slice(0, 300),
      });
    } finally {
      rmSync(src, {force: true});
      rmSync(dst, {force: true});
    }
  }

  async function worker(w) {
    while (!stop && next < todo.length) {
      const free = freeGb(workDir);
      if (free < MIN_FREE_GB) {
        stop = `free disk ${free.toFixed(1)} GB is under ${MIN_FREE_GB} GB`;
        break;
      }
      await one(todo[next++], w);
    }
  }
  await Promise.all(
    Array.from({length: Math.min(args.workers, todo.length)}, (_, i) =>
      worker(i),
    ),
  );
  console.log(
    `lite-audio: done. ok=${counts.ok} rejected=${counts.rejected} failed=${counts.failed} ` +
      `not started=${todo.length - next}${stop ? ` STOPPED: ${stop}` : ''}`,
  );
  console.log(`lite-audio: manifest ${manifestFile}`);
  if (stop || counts.failed) process.exitCode = 1;
}

if (
  process.argv[1] &&
  import.meta.url === pathToFileURL(process.argv[1]).href
) {
  main().catch(e => {
    console.error(`lite-audio: ${e.message ?? e}`);
    process.exit(1);
  });
}
