/**
 * Verifies that every audio URL in assets/data/catalog.json:
 *   1. Resolves to HTTP 200 with Content-Type: audio/mpeg.
 *   2. (Sprint 4 stretch) The first ~64 bytes of the body are real MP3 magic.
 *
 * URL construction matches the app's generateAudioUrl():
 *   `${rewayat.server}/${paddedSurahNumber}.mp3`
 *
 * Usage:
 *   npx tsx scripts/verify-catalog-urls.ts
 *   npx tsx scripts/verify-catalog-urls.ts --fast       # skip 1 RPS delay
 *   npx tsx scripts/verify-catalog-urls.ts --no-sniff   # skip magic-byte check
 *
 * Rate-limit: 1 RPS (configurable via DELAY_MS). Wasabi S3 / R2 handle higher
 * rates, but 1 RPS is polite and matches the sprint plan AC.
 *
 * Exit code: 0 = all URLs passed. Non-zero = failures exist.
 *
 * Sprint 3 lesson: HEAD-200 with Content-Type: audio/mpeg is necessary but not
 * sufficient — Sprint 2's migration uploaded M4A and WAV files at .mp3 keys
 * with the right Content-Type, and they all passed HEAD-200 verification while
 * iOS silently rejected them at playback. The `--no-sniff` escape hatch exists
 * only for diagnostic comparison; default behavior is sniff-on.
 */

import * as fs from 'fs';
import * as path from 'path';
import * as https from 'https';

interface Rewayat {
  id: string;
  name: string;
  server: string;
  surah_list: number[];
  surah_total: number;
}

interface Reciter {
  id: string;
  name: string;
  rewayat: Rewayat[];
}

const CATALOG_PATH = path.join(__dirname, '..', 'assets', 'data', 'catalog.json');
const DELAY_MS = process.argv.includes('--fast') ? 0 : 1000;
const SNIFF_BYTES = !process.argv.includes('--no-sniff');

type AudioFormat = 'mp3' | 'm4a' | 'wav' | 'ogg' | 'flac' | 'unknown';

function pad(n: number): string {
  return String(n).padStart(3, '0');
}

function audioUrl(server: string, surah: number): string {
  return `${server}/${pad(surah)}.mp3`;
}

function headRequest(url: string): Promise<{ status: number; contentType: string }> {
  return new Promise((resolve, reject) => {
    const req = https.request(url, { method: 'HEAD', timeout: 10000 }, res => {
      resolve({
        status: res.statusCode ?? 0,
        contentType: res.headers['content-type'] ?? '',
      });
    });
    req.on('error', reject);
    req.on('timeout', () => { req.destroy(); reject(new Error('timeout')); });
    req.end();
  });
}

/**
 * Fetches the first 64 bytes of the URL via Range request and returns the
 * detected audio format from magic bytes. Mirrors the production-side
 * sniffAudioFormat() in scripts/migrate-v3-to-r2.ts so behavior stays
 * consistent.
 */
function sniffFirstBytes(url: string): Promise<AudioFormat> {
  return new Promise((resolve, reject) => {
    const req = https.request(
      url,
      {
        method: 'GET',
        headers: {Range: 'bytes=0-63'},
        timeout: 10000,
      },
      res => {
        // Some CDNs ignore Range and return the full body; that's fine — we
        // still only inspect the first 64 bytes.
        const chunks: Buffer[] = [];
        let received = 0;
        res.on('data', (c: Buffer) => {
          if (received < 64) {
            chunks.push(c);
            received += c.length;
            if (received >= 64) res.destroy();
          }
        });
        res.on('end', () => resolve(detectFormat(Buffer.concat(chunks))));
        res.on('close', () => resolve(detectFormat(Buffer.concat(chunks))));
        res.on('error', reject);
      },
    );
    req.on('error', reject);
    req.on('timeout', () => {
      req.destroy();
      reject(new Error('timeout'));
    });
    req.end();
  });
}

function detectFormat(buf: Buffer): AudioFormat {
  if (buf.length < 4) return 'unknown';
  // ID3v2 tag → MP3
  if (buf[0] === 0x49 && buf[1] === 0x44 && buf[2] === 0x33) return 'mp3';
  // MPEG audio frame sync: 11 set bits → 0xFF 0xEx/0xFx
  if (buf[0] === 0xff && (buf[1] & 0xe0) === 0xe0) return 'mp3';
  // RIFF...WAVE
  if (
    buf[0] === 0x52 &&
    buf[1] === 0x49 &&
    buf[2] === 0x46 &&
    buf[3] === 0x46 &&
    buf.length >= 12 &&
    buf[8] === 0x57 &&
    buf[9] === 0x41 &&
    buf[10] === 0x56 &&
    buf[11] === 0x45
  ) {
    return 'wav';
  }
  // ftyp box at bytes 4-7 (M4A / MP4-container audio)
  if (
    buf.length >= 8 &&
    buf[4] === 0x66 &&
    buf[5] === 0x74 &&
    buf[6] === 0x79 &&
    buf[7] === 0x70
  ) {
    return 'm4a';
  }
  // OggS
  if (buf[0] === 0x4f && buf[1] === 0x67 && buf[2] === 0x67 && buf[3] === 0x53) {
    return 'ogg';
  }
  // fLaC
  if (buf[0] === 0x66 && buf[1] === 0x4c && buf[2] === 0x61 && buf[3] === 0x43) {
    return 'flac';
  }
  return 'unknown';
}

function sleep(ms: number): Promise<void> {
  return new Promise(r => setTimeout(r, ms));
}

async function main() {
  const catalog: Reciter[] = JSON.parse(fs.readFileSync(CATALOG_PATH, 'utf8'));

  // Build URL list: one per (rewaya, surah) pair
  const checks: Array<{ reciterName: string; rewayatName: string; surah: number; url: string }> = [];
  for (const reciter of catalog) {
    for (const rewayat of reciter.rewayat) {
      for (const surah of rewayat.surah_list) {
        checks.push({
          reciterName: reciter.name,
          rewayatName: rewayat.name,
          surah,
          url: audioUrl(rewayat.server, surah),
        });
      }
    }
  }

  const totalUrls = checks.length;
  const totalReciters = catalog.length;
  const totalRewayat = catalog.reduce((n, r) => n + r.rewayat.length, 0);

  console.log(`\nQariah catalog URL verifier`);
  console.log(`  ${CATALOG_PATH}`);
  console.log(`  ${totalReciters} reciters · ${totalRewayat} rewayat · ${totalUrls} audio URLs`);
  console.log(`  Rate: ${DELAY_MS === 0 ? 'no delay (--fast)' : `1 RPS (${DELAY_MS}ms between requests)`}`);
  console.log(`  Magic-byte sniff: ${SNIFF_BYTES ? 'ON (default)' : 'OFF (--no-sniff)'}\n`);

  let passed = 0;
  let failed = 0;
  const failures: string[] = [];

  for (let i = 0; i < checks.length; i++) {
    const { reciterName, rewayatName, surah, url } = checks[i];
    const label = `[${i + 1}/${totalUrls}] ${reciterName} · ${rewayatName} · surah ${pad(surah)}`;

    try {
      const { status, contentType } = await headRequest(url);
      const headOk = status === 200 && contentType.includes('audio/mpeg');
      if (!headOk) {
        failed++;
        const reason = status !== 200 ? `HTTP ${status}` : `bad content-type: ${contentType}`;
        const msg = `  ✗ ${label} — ${reason}`;
        console.log(msg);
        failures.push(`${url} → ${reason}`);
      } else if (SNIFF_BYTES) {
        const fmt = await sniffFirstBytes(url);
        if (fmt === 'mp3') {
          passed++;
          process.stdout.write(`  ✓ ${label}\n`);
        } else {
          failed++;
          const reason = `magic-byte mismatch: declared audio/mpeg but bytes are ${fmt}`;
          const msg = `  ✗ ${label} — ${reason}`;
          console.log(msg);
          failures.push(`${url} → ${reason}`);
        }
      } else {
        passed++;
        process.stdout.write(`  ✓ ${label}\n`);
      }
    } catch (e) {
      failed++;
      const reason = e instanceof Error ? e.message : String(e);
      const msg = `  ✗ ${label} — ${reason}`;
      console.log(msg);
      failures.push(`${url} → ${reason}`);
    }

    if (DELAY_MS > 0 && i < checks.length - 1) {
      await sleep(DELAY_MS);
    }
  }

  console.log(`\n─────────────────────────────────────────`);
  console.log(`  Passed: ${passed} / ${totalUrls}`);
  console.log(`  Failed: ${failed} / ${totalUrls}`);

  if (failed > 0) {
    console.log(`\nFailed URLs:`);
    failures.forEach(f => console.log(`  ${f}`));
    console.log(`\nIf the failure is "magic-byte mismatch", re-run scripts/migrate-v3-to-r2.ts`);
    console.log(`without --allow-non-mp3 to transcode the source bytes to real MP3 (Sprint 3 fix).`);
    console.log(`If "HTTP 4xx", check the catalog server URL or R2 bucket state.\n`);
    process.exit(1);
  }

  console.log(`\nAll URLs verified. ✓\n`);
}

main().catch(err => {
  console.error('Fatal:', err);
  process.exit(2);
});
