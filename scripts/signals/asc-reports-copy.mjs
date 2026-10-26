#!/usr/bin/env node
// @ai
//
// scripts/signals/asc-reports-copy.mjs
// ------------------------------------
// Signals plan, Phase 0 (planning/signals-plan.md): copy the App Store Connect
// analytics reports into the private signals bucket every day. Apple keeps each
// report instance for 35 days only, so a report nobody copies is lost.
//
// What it copies: every instance and segment of the reports in REPORTS, under
// every report request of the production app (the ONGOING request and the
// one-time history snapshot). A segment already in the bucket is skipped, so a
// rerun copies nothing twice. Each segment's MD5 is checked before the upload.
//
// Object key: asc/<report-slug>/<granularity>/<processingDate>/<instanceId>/<segmentId>.csv.gz
//
// Env (CI secrets; see .github/workflows/signals-asc-reports.yml):
//   ASC_REPORTS_KEY_ID, ASC_REPORTS_KEY_P8_B64  a team key with the Sales role (reads reports)
//   ASC_REPORTS_ISSUER_ID                       falls back to APP_STORE_CONNECT_ISSUER_ID
//   ASC_APP_ID                                  default: config/branding.js appStoreId
//   SIGNALS_R2_ACCOUNT_ID, SIGNALS_R2_ACCESS_KEY_ID, SIGNALS_R2_SECRET_ACCESS_KEY,
//   SIGNALS_R2_BUCKET                           a write key for the signals bucket only
//
// Usage:
//   node scripts/signals/asc-reports-copy.mjs --dry-run   # list what it would copy; needs no bucket
//   node scripts/signals/asc-reports-copy.mjs             # copy
// Locally, without ASC_REPORTS_*, it uses the APP_STORE_CONNECT_* key and the
// .p8 in ~/.appstoreconnect/private_keys/ (scripts/lib/asc-client.mjs).
// When a required secret is missing in CI it prints a notice and exits 0, so the
// workflow stays green until the owner adds the keys.

// The repo's eslint config declares no Node globals; these are Node builtins.
/* global Buffer */
import {createHash} from 'node:crypto';
import {pathToFileURL} from 'node:url';
import {ascGet, ascJwt} from '../lib/asc-client.mjs';
import {APP_STORE_ID} from '../lib/app-ids.mjs';

// The reports the signals plan reads. Names as Apple lists them under a request.
export const REPORTS = [
  'App Sessions Standard',
  'App Crashes',
  'App Crashes Expanded',
  'App Store Installation and Deletion Standard',
  'App Downloads Standard',
];

export const slug = name =>
  name
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-|-$/g, '');

export function objectKey(reportName, instance, segmentId) {
  const a = instance.attributes || {};
  return `asc/${slug(reportName)}/${String(a.granularity || 'unknown').toLowerCase()}/${a.processingDate || 'undated'}/${instance.id}/${segmentId}.csv.gz`;
}

// Follows JSON:API `links.next` until the last page.
export async function listAll(firstPath, get) {
  const out = [];
  let path = firstPath;
  for (let page = 0; path && page < 50; page++) {
    const body = await get(path);
    out.push(...(body.data || []));
    const next = body.links?.next;
    path = next
      ? next.replace('https://api.appstoreconnect.apple.com', '')
      : null;
  }
  return out;
}

// Plans the copy: one entry per segment of each wanted report, with its key.
export async function planCopy({appId, get, reports = REPORTS}) {
  const requests = await listAll(
    `/v1/apps/${appId}/analyticsReportRequests?limit=200`,
    get,
  );
  const plan = [],
    missing = new Set(reports);
  for (const req of requests) {
    const all = await listAll(
      `/v1/analyticsReportRequests/${req.id}/reports?limit=200`,
      get,
    );
    for (const rep of all.filter(r => reports.includes(r.attributes?.name))) {
      missing.delete(rep.attributes.name);
      const instances = await listAll(
        `/v1/analyticsReports/${rep.id}/instances?limit=200`,
        get,
      );
      for (const inst of instances) {
        const segments = await listAll(
          `/v1/analyticsReportInstances/${inst.id}/segments?limit=200`,
          get,
        );
        for (const seg of segments) {
          plan.push({
            key: objectKey(rep.attributes.name, inst, seg.id),
            url: seg.attributes?.url,
            checksum: seg.attributes?.checksum,
            meta: {
              report: rep.attributes.name,
              granularity: inst.attributes?.granularity || '',
              processingDate: inst.attributes?.processingDate || '',
              accessType: req.attributes?.accessType || '',
            },
          });
        }
      }
    }
  }
  return {requests: requests.length, plan, missingReports: [...missing]};
}

export const md5 = buf => createHash('md5').update(buf).digest('hex');

// Copies each planned segment that the bucket does not hold yet.
export async function runCopy(plan, {exists, put, download}) {
  const result = {copied: 0, skipped: 0, failed: []};
  for (const item of plan) {
    if (await exists(item.key)) {
      result.skipped++;
      continue;
    }
    try {
      const body = await download(item.url);
      if (item.checksum && md5(body) !== item.checksum)
        throw new Error('checksum mismatch');
      await put(item.key, body, item.meta);
      result.copied++;
    } catch (e) {
      result.failed.push({
        key: item.key,
        error: String(e.message || e).slice(0, 200),
      });
    }
  }
  return result;
}

async function r2Client(env) {
  const {S3Client, HeadObjectCommand, PutObjectCommand} =
    await import('@aws-sdk/client-s3');
  const s3 = new S3Client({
    region: 'auto',
    endpoint: `https://${env.SIGNALS_R2_ACCOUNT_ID}.r2.cloudflarestorage.com`,
    credentials: {
      accessKeyId: env.SIGNALS_R2_ACCESS_KEY_ID,
      secretAccessKey: env.SIGNALS_R2_SECRET_ACCESS_KEY,
    },
  });
  const Bucket = env.SIGNALS_R2_BUCKET;
  return {
    exists: async Key => {
      try {
        await s3.send(new HeadObjectCommand({Bucket, Key}));
        return true;
      } catch (e) {
        if (e?.$metadata?.httpStatusCode === 404 || e?.name === 'NotFound')
          return false;
        throw e;
      }
    },
    put: (Key, Body, meta) =>
      s3.send(
        new PutObjectCommand({
          Bucket,
          Key,
          Body,
          ContentType: 'application/gzip',
          Metadata: meta,
        }),
      ),
  };
}

async function main() {
  const env = process.env;
  const dryRun = process.argv.includes('--dry-run');
  const inCi = !!env.GITHUB_ACTIONS;
  const r2Keys = [
    'SIGNALS_R2_ACCOUNT_ID',
    'SIGNALS_R2_ACCESS_KEY_ID',
    'SIGNALS_R2_SECRET_ACCESS_KEY',
    'SIGNALS_R2_BUCKET',
  ];
  const missing = [
    ...(inCi
      ? ['ASC_REPORTS_KEY_ID', 'ASC_REPORTS_KEY_P8_B64'].filter(k => !env[k])
      : []),
    ...(dryRun ? [] : r2Keys.filter(k => !env[k])),
  ];
  if (missing.length) {
    console.log(
      `::notice::Signals ASC report copy skipped: missing ${missing.join(', ')}. See planning/signals-plan.md, Phase 0.`,
    );
    return;
  }
  const jwtOpts = env.ASC_REPORTS_KEY_ID
    ? {
        keyId: env.ASC_REPORTS_KEY_ID,
        issuer: env.ASC_REPORTS_ISSUER_ID || env.APP_STORE_CONNECT_ISSUER_ID,
        p8B64: env.ASC_REPORTS_KEY_P8_B64,
      }
    : {};
  let jwt = ascJwt(jwtOpts),
    minted = Date.now();
  const get = path => {
    if (Date.now() - minted > 8 * 60 * 1000) {
      jwt = ascJwt(jwtOpts);
      minted = Date.now();
    }
    return ascGet(path, jwt);
  };
  const appId = env.ASC_APP_ID || APP_STORE_ID;
  const {requests, plan, missingReports} = await planCopy({appId, get});
  console.log(
    `App ${appId}: ${requests} report request(s), ${plan.length} segment(s) available.`,
  );
  if (missingReports.length)
    console.log(`Not offered by Apple (yet): ${missingReports.join(', ')}`);
  if (dryRun) {
    for (const p of plan.slice(0, 20)) console.log('  ' + p.key);
    if (plan.length > 20) console.log(`  … and ${plan.length - 20} more`);
    return;
  }
  const r2 = await r2Client(env);
  const download = async url => {
    const res = await fetch(url);
    if (!res.ok) throw new Error(`download HTTP ${res.status}`);
    return Buffer.from(await res.arrayBuffer());
  };
  const result = await runCopy(plan, {...r2, download});
  console.log(
    `Copied ${result.copied}, already there ${result.skipped}, failed ${result.failed.length}.`,
  );
  for (const f of result.failed) console.log(`::error::${f.key}: ${f.error}`);
  if (result.failed.length) process.exitCode = 1;
}

if (
  process.argv[1] &&
  import.meta.url === pathToFileURL(process.argv[1]).href
) {
  main().catch(err => {
    console.error(`asc-reports-copy failed: ${err.message}`);
    process.exit(1);
  });
}
