#!/usr/bin/env node
/**
 * Sprint 8 — publish a pre-aggregated "Top Reciters" leaderboard to R2.
 *
 * Why: the app needs a global "Trending This Week" home row backed by
 * real PostHog event data, but we cannot ship a Personal API Token in
 * the Expo bundle (it'd let any client read all our events). Instead,
 * this script runs server-side (developer machine OR CI cron), queries
 * PostHog with the token, and writes a tiny JSON file to R2. The app
 * fetches that JSON without auth — same path it already uses for the
 * catalog (`branding.catalog.liveUrl`).
 *
 * Latency tolerance: most-played is conceptually a 7-day rolling window,
 * so freshness ~once-per-hour is plenty. The R2 file is served from
 * Cloudflare's edge with a 5-min cache, so app clients see the new
 * leaderboard within ~5 min of each republish.
 *
 * Cron-ability:
 *   - Manual: `node scripts/publish-trending-reciters.mjs`
 *   - GitHub Actions: add a `schedule: cron('0 * * * *')` workflow that
 *     runs this once per hour. Secrets needed in repo:
 *       POSTHOG_PERSONAL_API_TOKEN, POSTHOG_PROJECT_ID, POSTHOG_HOST,
 *       CF_ACCT_ID, CF_ACCESS_ID, CF_SECRET_KEY, CF_BUCKET
 *
 * Required env (.env.local for local runs; secrets in CI):
 *   POSTHOG_PERSONAL_API_TOKEN — created in PostHog UI: Settings → API
 *     Keys → Personal API Key. Scope: `query:read` (and optionally
 *     `feature_flag:read` if you also want to gate on flags). Distinct
 *     from `EXPO_PUBLIC_POSTHOG_API_KEY` (which is the publishable
 *     project key shipped in the bundle).
 *   POSTHOG_PROJECT_ID — numeric. Settings → Project → Project ID.
 *   POSTHOG_HOST — e.g. `https://us.posthog.com` or `https://eu.posthog.com`.
 *     Falls back to `EXPO_PUBLIC_POSTHOG_HOST` if set.
 *   CF_* — same vars used by scripts/upload-catalog.mjs.
 *
 * Output:
 *   PUTs `stats/top-reciters.json` to the R2 bucket configured by CF_*.
 *   Shape:
 *     {
 *       windowDays: 7,
 *       generatedAt: ISO8601,
 *       reciters: [{reciterId: string, plays: number}, ...]
 *     }
 *   Cache-Control: public, max-age=300 (5 min).
 *
 * Tunables (env-overridable):
 *   TRENDING_WINDOW_DAYS — default 7
 *   TRENDING_LIMIT       — default 25
 */

import {S3Client, PutObjectCommand} from '@aws-sdk/client-s3';
import {createHash} from 'node:crypto';
import {fileURLToPath} from 'node:url';
import {dirname, join} from 'node:path';
import dotenv from 'dotenv';

// Load .env.local (gitignored) so users can `npm run publish-trending`
// without manually sourcing. Mirrors the pattern in migrate-v3-to-r2.ts.
// `override: false` keeps any pre-set process.env (e.g., from CI secrets)
// taking precedence over file values.
const __filename = fileURLToPath(import.meta.url);
const __dirname = dirname(__filename);
dotenv.config({path: join(__dirname, '..', '.env.local'), override: false});

// ── Config ────────────────────────────────────────────────────────────────────

const POSTHOG_HOST =
  process.env.POSTHOG_HOST ??
  process.env.EXPO_PUBLIC_POSTHOG_HOST ??
  'https://us.posthog.com';
const POSTHOG_PERSONAL_API_TOKEN = process.env.POSTHOG_PERSONAL_API_TOKEN;
const POSTHOG_PROJECT_ID = process.env.POSTHOG_PROJECT_ID;

const {CF_ACCT_ID, CF_ACCESS_ID, CF_SECRET_KEY, CF_BUCKET} = process.env;

const WINDOW_DAYS = Number(process.env.TRENDING_WINDOW_DAYS ?? 7);
const LIMIT = Number(process.env.TRENDING_LIMIT ?? 25);

const R2_KEY = 'stats/top-reciters.json';

// ── Pre-flight ────────────────────────────────────────────────────────────────

const missing = [];
if (!POSTHOG_PERSONAL_API_TOKEN) missing.push('POSTHOG_PERSONAL_API_TOKEN');
if (!POSTHOG_PROJECT_ID) missing.push('POSTHOG_PROJECT_ID');
if (!CF_ACCT_ID) missing.push('CF_ACCT_ID');
if (!CF_ACCESS_ID) missing.push('CF_ACCESS_ID');
if (!CF_SECRET_KEY) missing.push('CF_SECRET_KEY');
if (!CF_BUCKET) missing.push('CF_BUCKET');
if (missing.length > 0) {
  console.error(`Missing env vars: ${missing.join(', ')}`);
  console.error('See script header for setup instructions.');
  process.exit(2);
}

// ── PostHog HogQL query ───────────────────────────────────────────────────────
//
// HogQL = PostHog's SQL flavor. The query API accepts a JSON body with
// {kind: 'HogQLQuery', query: '...'} and returns {results: [[col1, col2, ...], ...]}.
//
// Inherited Bayaan analytics emit `playback_started` events with a
// `reciter_id` property (services/analytics/AnalyticsService.ts:78). We
// count plays in the rolling window, group by reciter, drop nulls, and
// take the top N.

const HOGQL = `
SELECT
  properties.reciter_id AS reciter_id,
  count() AS plays
FROM events
WHERE event = 'playback_started'
  AND timestamp > now() - INTERVAL ${WINDOW_DAYS} DAY
  AND properties.reciter_id IS NOT NULL
  AND properties.reciter_id != ''
GROUP BY reciter_id
ORDER BY plays DESC
LIMIT ${LIMIT}
`.trim();

console.log(
  `▶ Querying PostHog (${POSTHOG_HOST}, project ${POSTHOG_PROJECT_ID})…`,
);
console.log(`  Window: last ${WINDOW_DAYS} days, top ${LIMIT}.`);

const queryRes = await fetch(
  `${POSTHOG_HOST}/api/projects/${POSTHOG_PROJECT_ID}/query/`,
  {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${POSTHOG_PERSONAL_API_TOKEN}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      query: {kind: 'HogQLQuery', query: HOGQL},
    }),
  },
);

if (!queryRes.ok) {
  const body = await queryRes.text();
  console.error(
    `PostHog query failed: ${queryRes.status} ${queryRes.statusText}`,
  );
  console.error(body.slice(0, 500));
  process.exit(1);
}

const queryJson = await queryRes.json();
const rows = Array.isArray(queryJson?.results) ? queryJson.results : [];

const reciters = rows
  .map(([reciterId, plays]) => ({
    reciterId: String(reciterId ?? ''),
    plays: Number(plays ?? 0),
  }))
  .filter(r => r.reciterId && r.plays > 0);

const payload = {
  windowDays: WINDOW_DAYS,
  generatedAt: new Date().toISOString(),
  reciters,
};

console.log(`✓ PostHog returned ${reciters.length} reciters with plays > 0.`);
if (reciters.length === 0) {
  console.warn(
    '  (Empty result — either no playback events in window OR PostHog ' +
      'has not yet ingested events. Publishing empty file anyway so the ' +
      'app gets a consistent shape.)',
  );
}

// ── Upload to R2 ──────────────────────────────────────────────────────────────

const body = Buffer.from(JSON.stringify(payload, null, 2));
const sha256 = createHash('sha256').update(body).digest('hex');

const s3 = new S3Client({
  region: 'auto',
  endpoint: `https://${CF_ACCT_ID}.r2.cloudflarestorage.com`,
  credentials: {accessKeyId: CF_ACCESS_ID, secretAccessKey: CF_SECRET_KEY},
});

await s3.send(
  new PutObjectCommand({
    Bucket: CF_BUCKET,
    Key: R2_KEY,
    Body: body,
    ContentType: 'application/json',
    // 5-min edge cache. Republishing on a 1-hour cadence means clients
    // see at most ~1h+5min of staleness — fine for "most played" UX.
    CacheControl: 'public, max-age=300',
    Metadata: {sha256, generatedAt: payload.generatedAt},
  }),
);

console.log(`✓ Uploaded ${R2_KEY} to ${CF_BUCKET}.`);
console.log(`  size:   ${body.length} bytes`);
console.log(`  sha256: ${sha256}`);
console.log(`  url:    https://new.qariah-storage.xyz/${R2_KEY}`);
