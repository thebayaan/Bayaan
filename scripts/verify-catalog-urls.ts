/**
 * Verifies that every audio URL in assets/data/catalog.json resolves to
 * HTTP 200 with Content-Type: audio/mpeg.
 *
 * URL construction matches the app's generateAudioUrl():
 *   `${rewayat.server}/${paddedSurahNumber}.mp3`
 *
 * Usage:
 *   npx tsx scripts/verify-catalog-urls.ts
 *   npx tsx scripts/verify-catalog-urls.ts --fast   # skip delay, use sparingly
 *
 * Rate-limit: 1 RPS (configurable via DELAY_MS). Wasabi S3 handles higher
 * rates, but 1 RPS is polite and matches the sprint plan AC.
 *
 * Exit code: 0 = all URLs passed. Non-zero = failures exist.
 *
 * NOTE (Sprint 1): The `server` URLs in catalog.json point to the planned
 * v2 path structure (`reciters/{slug}/{narration}/`). Files have not yet been
 * migrated from the prod/ UUID-keyed keys. Expect failures until the S3
 * migration is complete. Track at: DIVERGENCE_LEDGER.md row "catalog-s3-migration".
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
  console.log(`  Rate: ${DELAY_MS === 0 ? 'no delay (--fast)' : `1 RPS (${DELAY_MS}ms between requests)`}\n`);

  let passed = 0;
  let failed = 0;
  const failures: string[] = [];

  for (let i = 0; i < checks.length; i++) {
    const { reciterName, rewayatName, surah, url } = checks[i];
    const label = `[${i + 1}/${totalUrls}] ${reciterName} · ${rewayatName} · surah ${pad(surah)}`;

    try {
      const { status, contentType } = await headRequest(url);
      const ok = status === 200 && contentType.includes('audio/mpeg');
      if (ok) {
        passed++;
        process.stdout.write(`  ✓ ${label}\n`);
      } else {
        failed++;
        const reason = status !== 200 ? `HTTP ${status}` : `bad content-type: ${contentType}`;
        const msg = `  ✗ ${label} — ${reason}`;
        console.log(msg);
        failures.push(`${url} → ${reason}`);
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
    console.log(`\nNOTE: Failures are expected until the S3 migration is complete.`);
    console.log(`      Migrate files: prod/{uuid}-{NNN}.mp3 → reciters/{slug}/{narration}/{NNN}.mp3`);
    console.log(`      See DIVERGENCE_LEDGER.md row "catalog-s3-migration" for tracking.\n`);
    process.exit(1);
  }

  console.log(`\nAll URLs verified. ✓\n`);
}

main().catch(err => {
  console.error('Fatal:', err);
  process.exit(2);
});
