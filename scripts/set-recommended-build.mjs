#!/usr/bin/env node
// @ai-generated
//
// scripts/set-recommended-build.mjs — tell the app that a newer build is out.
// ---------------------------------------------------------------------------
// Sprint 55 (owner decision 1A, 2026-11-21). The app reads `app-update.json`
// beside `catalog-version.json` on R2 (services/appUpdate/qariahUpdateSource.ts):
//
//   {"update": {"ios": {"recommended": 3774}, "android": {"recommended": 4924}},
//    "updated_at": "..."}
//
// When the running build is lower than `recommended`, Listen shows the
// "update available" card and the background task posts one notice. So set a
// platform's number ONLY when its production rollout is at 100%: a person must
// never be asked to update to a build that the store does not give them yet.
//
// Run it at the same moment as prod-close.mjs: when a production rollout
// completes (the daily loop's rollout watch, or by hand).
//
// A separate file, not a field of catalog-version.json: the ops console,
// catalog-r2-mutate.mjs and upload-catalog.mjs write catalog-version.json
// again from scratch on each catalog change, so a field there disappears.
//
// Rules:
//   - Dry run by default. `--write` writes.
//   - A number only goes up. A lower or equal number is skipped (it says so).
//   - Hard rule 14: `--write` refuses unless HEAD is origin/qariah-main (after
//     a fetch). Read planning/ACTIVE_SPRINTS.md for another external-state claim
//     first.
//   - The file is public: no person, no email, no secret goes in it.
//
// Usage:
//   node scripts/set-recommended-build.mjs --from-rollout [--write]
//       (both platforms from docs/operations/active-rollout.json
//        `productionBuilds`: the builds at 100% today)
//   node scripts/set-recommended-build.mjs --platform=android --build=4924 [--write]
//
// Env (source .env.local; never print it): CF_ACCT_ID, CF_ACCESS_ID,
// CF_SECRET_KEY, CF_BUCKET (the S3 API, as catalog-r2-mutate.mjs uses).
// Exit 0 on success (also "nothing to change"), 1 on a failure, 2 on usage.

import {execFileSync} from 'node:child_process';
import {readFileSync} from 'node:fs';
import {pathToFileURL} from 'node:url';

export const APP_UPDATE_KEY = 'catalog/app-update.json';
export const PLATFORMS = ['ios', 'android'];
const ROLLOUT_FILE = 'docs/operations/active-rollout.json';

/** A positive integer build number, or null. */
export function buildNumber(value) {
  const n =
    typeof value === 'number'
      ? value
      : typeof value === 'string' && /^\d+$/.test(value.trim())
        ? Number(value.trim())
        : NaN;
  return Number.isSafeInteger(n) && n > 0 ? n : null;
}

/** The production build of each platform from active-rollout.json. */
export function wantsFromRollout(rollout) {
  const prod = rollout?.productionBuilds ?? {};
  const wants = {};
  const ios = buildNumber(prod.ios?.build);
  const android = buildNumber(prod.android?.versionCode ?? prod.android?.build);
  if (ios) wants.ios = ios;
  if (android) wants.android = android;
  return wants;
}

/** The recommended numbers of a document (an object, or null). */
export function currentNumbers(doc) {
  const out = {};
  for (const p of PLATFORMS) {
    const n = buildNumber(doc?.update?.[p]?.recommended);
    if (n) out[p] = n;
  }
  return out;
}

/**
 * The next document and the changes. A number only goes up. Fields other
 * than `update.<platform>.recommended` are kept.
 */
export function nextDocument(current, wants, now = new Date()) {
  const have = currentNumbers(current);
  const changes = [];
  const skipped = [];
  const update = {...(current?.update ?? {})};
  for (const p of PLATFORMS) {
    const want = wants[p];
    if (!want) continue;
    if (have[p] && want <= have[p]) {
      skipped.push({platform: p, want, have: have[p]});
      continue;
    }
    update[p] = {...(update[p] ?? {}), recommended: want};
    changes.push({platform: p, from: have[p] ?? null, to: want});
  }
  const doc = {...(current ?? {}), update};
  if (changes.length > 0) doc.updated_at = now.toISOString();
  return {doc, changes, skipped};
}

function args(argv) {
  return Object.fromEntries(
    argv.map(a => {
      const m = a.match(/^--([^=]+)(?:=(.*))?$/);
      return m ? [m[1], m[2] ?? true] : [a, true];
    }),
  );
}

function usage(message) {
  console.error(`set-recommended-build: ${message}`);
  console.error(
    'usage: set-recommended-build.mjs --from-rollout [--write] | --platform=ios|android --build=<n> [--write]',
  );
  process.exit(2);
}

function headIsQariahMain() {
  execFileSync('git', ['fetch', '-q', 'origin', 'qariah-main'], {
    stdio: 'ignore',
  });
  const head = execFileSync('git', ['rev-parse', 'HEAD']).toString().trim();
  const main = execFileSync('git', ['rev-parse', 'origin/qariah-main'])
    .toString()
    .trim();
  return {ok: head === main, head, main};
}

async function main() {
  const a = args(process.argv.slice(2));
  const write = !!a.write;
  let wants;
  if (a['from-rollout']) {
    wants = wantsFromRollout(JSON.parse(readFileSync(ROLLOUT_FILE, 'utf8')));
  } else {
    if (!PLATFORMS.includes(a.platform)) usage('pass --platform=ios|android');
    const n = buildNumber(a.build);
    if (!n || n < 500) usage('pass --build=<the store build number>');
    wants = {[a.platform]: n};
  }
  if (Object.keys(wants).length === 0) usage('no build number to set');

  const {CF_ACCT_ID, CF_ACCESS_ID, CF_SECRET_KEY, CF_BUCKET} = process.env;
  if (!CF_ACCT_ID || !CF_ACCESS_ID || !CF_SECRET_KEY || !CF_BUCKET) {
    console.error('missing CF_* env vars (source .env.local first)');
    process.exit(1);
  }
  const {S3Client, GetObjectCommand, PutObjectCommand} =
    await import('@aws-sdk/client-s3');
  const s3 = new S3Client({
    region: 'auto',
    endpoint: `https://${CF_ACCT_ID}.r2.cloudflarestorage.com`,
    credentials: {accessKeyId: CF_ACCESS_ID, secretAccessKey: CF_SECRET_KEY},
  });
  const read = async () => {
    try {
      const r = await s3.send(
        new GetObjectCommand({Bucket: CF_BUCKET, Key: APP_UPDATE_KEY}),
      );
      return JSON.parse(await r.Body.transformToString('utf-8'));
    } catch (error) {
      if (error?.name === 'NoSuchKey') return null;
      throw error;
    }
  };

  const current = await read();
  const {doc, changes, skipped} = nextDocument(current, wants);
  console.log(
    `▶ set-recommended-build  ${APP_UPDATE_KEY}${write ? '' : '  (DRY RUN)'}`,
  );
  console.log(
    `  now:  ${current ? JSON.stringify(currentNumbers(current)) : '(no file yet)'}`,
  );
  for (const s of skipped) {
    console.log(
      `  skip ${s.platform}: ${s.want} is not above the current ${s.have} (a number only goes up)`,
    );
  }
  for (const c of changes) {
    console.log(`  set  ${c.platform}: ${c.from ?? '(none)'} → ${c.to}`);
  }
  if (changes.length === 0) {
    console.log('  nothing to change');
    return;
  }
  console.log(`  next: ${JSON.stringify(doc)}`);
  if (!write) {
    console.log('  dry run: nothing written. Add --write to write.');
    return;
  }

  // Hard rule 14: live external state is not git-mergeable.
  const head = headIsQariahMain();
  if (!head.ok) {
    console.error(
      `refused: HEAD ${head.head.slice(0, 9)} is not origin/qariah-main ${head.main.slice(0, 9)} (hard rule 14)`,
    );
    process.exit(1);
  }
  await s3.send(
    new PutObjectCommand({
      Bucket: CF_BUCKET,
      Key: APP_UPDATE_KEY,
      Body: JSON.stringify(doc, null, 2),
      ContentType: 'application/json',
      CacheControl: 'no-cache, max-age=0',
    }),
  );
  const back = currentNumbers(await read());
  for (const c of changes) {
    if (back[c.platform] !== c.to) {
      console.error(
        `read-back failed: ${c.platform} is ${back[c.platform]}, expected ${c.to}`,
      );
      process.exit(1);
    }
  }
  console.log(`  PUT ${APP_UPDATE_KEY}; read back ${JSON.stringify(back)}`);
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? '').href) {
  main().catch(error => {
    console.error(`set-recommended-build failed: ${error?.message ?? error}`);
    process.exit(1);
  });
}
