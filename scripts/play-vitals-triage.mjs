#!/usr/bin/env node
// @ai
//
// scripts/play-vitals-triage.mjs
// ------------------------------
// Twice-daily Google Play vitals → GitHub issue triage bot for Qariah v2.
//
// The third detector alongside scripts/sentry-triage.mjs (crashes from the
// Sentry SDK) and scripts/posthog-triage.mjs (product-health regressions).
// THIS one pulls Android vitals — ANRs (App Not Responding) and native CRASHES
// — straight from the **Google Play Developer Reporting API**, which sees a
// class Sentry can't: kernel-level / pre-JS-bridge / OEM-killed hangs that
// never reach the in-app crash reporter (the "stuck on the green logo" cluster).
//
// It triages each aggregated error issue (type + cause@location + distinct
// users + report count + the device/OEM spread + the main-thread head of a
// sample thread dump), seeds a correlation note from a built-in KNOWLEDGE map,
// and files a deduplicated GitHub issue per error issue. Like the other two,
// the risky parts — noise filtering, dedup against already-filed issues, and a
// volume cap so a first run can't flood the tracker — are DETERMINISTIC.
//
// Runs in CI (see .github/workflows/diagnostics-watch.yml) and locally:
//   GOOGLE_PLAY_SA_JSON=$(cat ~/.android/play-service-account.json) \
//     node scripts/play-vitals-triage.mjs --dry-run     # preview, files nothing
//   node scripts/play-vitals-triage.mjs                  # file issues
//
// Auth (in order of precedence):
//   GOOGLE_PLAY_SA_JSON                  full service-account JSON STRING (how CI passes it)
//   GOOGLE_PLAY_SERVICE_ACCOUNT_JSON     path to the JSON file (local override)
//   ~/.android/play-service-account.json default local path
// The SA needs Play Developer Reporting read access. A JWT is signed locally
// with RS256 (Node `crypto`, no deps) and exchanged for an OAuth token scoped to
// https://www.googleapis.com/auth/playdeveloperreporting. The private key and
// the token are NEVER logged.
//
// Optional env (sensible defaults for this repo):
//   PLAY_PACKAGE        default "com.qariah.app"
//   GH_REPO             default "omar-zarka/qariah-v2"
//   GH_TOKEN            GitHub token for `gh` (CI: secrets.GITHUB_TOKEN)
//
// Flags:
//   --dry-run             query + triage + print, but DO NOT create issues
//   --days=28             lookback window in days (Play aggregates daily; default 28)
//   --version-codes=A,B   restrict to these versionCode(s) (default: all recent)
//   --page-size=40        max error issues to pull from the API
//   --max=10              max issues to file in one run (rest reported, not dropped silently)
//   --emit-candidates=F   also write the triaged candidate set to file F (JSON)
//   --help

import crypto from 'node:crypto';
import { execFileSync } from 'node:child_process';
import { readFileSync, writeFileSync, mkdtempSync } from 'node:fs';
import { tmpdir, homedir } from 'node:os';
import { join } from 'node:path';

// ---------------------------------------------------------------------------
// Config
// ---------------------------------------------------------------------------
const argv = process.argv.slice(2);
const flag = (name) => argv.includes(`--${name}`);
const opt = (name, def) => {
  const hit = argv.find((a) => a.startsWith(`--${name}=`));
  return hit ? hit.slice(name.length + 3) : def;
};

if (flag('help')) {
  console.log(
    [
      'Usage: node scripts/play-vitals-triage.mjs [--dry-run] [--days=28] [--max=10]',
      '                                           [--version-codes=A,B] [--page-size=40]',
      '                                           [--emit-candidates=FILE]',
      '',
      'Auth: GOOGLE_PLAY_SA_JSON (JSON string) OR GOOGLE_PLAY_SERVICE_ACCOUNT_JSON (path)',
      '      OR ~/.android/play-service-account.json',
      'Env:  PLAY_PACKAGE, GH_REPO, GH_TOKEN',
    ].join('\n'),
  );
  process.exit(0);
}

const PACKAGE = process.env.PLAY_PACKAGE || 'com.qariah.app';
const GH_REPO = process.env.GH_REPO || 'omar-zarka/qariah-v2';

const DRY_RUN = flag('dry-run');
const DAYS = Math.max(1, parseInt(opt('days', '28'), 10) || 28);
const PAGE_SIZE = Math.max(1, Math.min(100, parseInt(opt('page-size', '40'), 10) || 40));
const VERSION_CODES = opt('version-codes', '')
  .split(',')
  .map((s) => s.trim())
  .filter(Boolean);
const MAX = parseInt(opt('max', '10'), 10);
const EMIT = opt('emit-candidates', '');

// Number of report-text head lines to embed (the readable main-thread head).
const REPORT_HEAD_LINES = 30;

const MARKER_PREFIX = 'play-vitals-id:';
const LABEL = 'play-store';

// ---------------------------------------------------------------------------
// Service-account credentials — load WITHOUT logging any secret material.
// ---------------------------------------------------------------------------
function loadServiceAccount() {
  const raw = process.env.GOOGLE_PLAY_SA_JSON;
  if (raw && raw.trim()) {
    try {
      return JSON.parse(raw);
    } catch (e) {
      // Never echo the raw value (it contains the private key).
      throw new Error(`GOOGLE_PLAY_SA_JSON is set but is not valid JSON: ${e.message}`);
    }
  }
  const path =
    process.env.GOOGLE_PLAY_SERVICE_ACCOUNT_JSON ||
    join(homedir(), '.android', 'play-service-account.json');
  try {
    return JSON.parse(readFileSync(path, 'utf8'));
  } catch (e) {
    throw new Error(
      `No service account: set GOOGLE_PLAY_SA_JSON (JSON string) or ` +
        `GOOGLE_PLAY_SERVICE_ACCOUNT_JSON (path), or place the file at ${path}. (${e.message})`,
    );
  }
}

// ---------------------------------------------------------------------------
// Noise filter — substrings/regex marking an error issue as known noise.
// Matched case-insensitively against cause + location + the reportText head.
// Keep this list curated; everything here is excluded from filing.
// ---------------------------------------------------------------------------
const IGNORE_PATTERNS = [
  'TEST - Sentry Client Crash', // synthetic crash test
  'synthetic crash', // synthetic crash test (Sprint 8)
  // Legacy Qariah **v1** (Flutter) crashes. v1 shipped on the SAME package id
  // (com.qariah.app, versionCode ~35) and users who never updated still run it,
  // so its io.flutter / libflutter.so ANRs+crashes leak into v2's Play vitals.
  // The v2 RN codebase can't action them. The MIN_VERSION_CODE floor below is the
  // primary filter (catches ALL v1 noise by build); these strings are a backstop
  // for any v1 report whose versionCode metadata is missing. (#85/#96/#97.)
  'libflutter.so',
  'io.flutter',
];

// Legacy-v1 cutoff. Qariah v1 (Flutter) is versionCode ≤ ~100; v2 (RN) is ≥ ~800
// (it has never shipped below 812). Any issue whose newest affected build is
// below this floor is legacy v1, not the current codebase — skip it. Issues with
// NO versionCode metadata are kept (don't silently drop real v2 issues).
const MIN_VERSION_CODE = Number(opt('min-version-code', '500')) || 500;

// ---------------------------------------------------------------------------
// Triage knowledge map — seeded from CLAUDE.md, TECH_DEBT, the 2026-06-08
// Samsung cold-start hang plan, and the 2026-06 user-feedback triage. First
// matching entry wins. Matched against cause + location + reportText head.
// ---------------------------------------------------------------------------
const KNOWLEDGE = [
  {
    // The dominant shape we already diagnosed: an ANR whose main thread is idle
    // in MessageQueue.nativePollOnce with an "Input dispatching timed out / No
    // focused window" location = a JS-thread cold-start / splash hang (Bug B),
    // multi-OEM. The native dump CANNOT name the JS culprit (main thread is
    // idle by the time the trace is captured) — point at the boot sentinel +
    // splash watchdog telemetry instead. Must rank FIRST so the specific note
    // wins over the generic ANR rule below.
    re: /nativePollOnce|No focused window|Input dispatching timed out|MessageQueue\.next/i,
    category: 'cold-start / splash hang (JS-thread, Bug B)',
    note:
      'Main thread idle in `MessageQueue.nativePollOnce` / "No focused window" — the **JS-thread ' +
      'cold-start / splash hang (Bug B)**, multi-OEM (the #1 tester theme, "stuck on the green ' +
      'logo"). The native thread dump **cannot name the JS culprit** — by the time Android captures ' +
      'the trace the main thread is back to idle (Play\'s own "Main thread idle" insight says these ' +
      'are not actionable from the stack alone). Do NOT chase the native frames. Instead pivot on the ' +
      'JS-side telemetry: the **boot sentinel** (`boot-not-completed` / `boot_not_completed`) and the ' +
      '**splash-hide watchdog** (`splash-hide-timeout` / `splash_stalled`) in Sentry + PostHog, which ' +
      'fire from the JS thread when a launch never reaches interactive. Cross-ref ' +
      '`planning/observability-gap-samsung-hang-2026-06-08.md`, **TECH_DEBT #53** (Android ' +
      '`release`/`dist` tagging missing → build can\'t be pinned), and **GitHub issue #67**. Prime ' +
      'cold-start suspects: catalog network fetch (10s timeout) + Mushaf Skia/SQLite preload + bundled ' +
      'Tafseer/translation DB imports; confirm `bundleFirstCatalog` + `deferMushafPreload` are in the ' +
      'affected build and check the device_tier (is_low_ram).',
  },
  {
    // Generic ANR — main thread blocked somewhere we don't have a specific note
    // for. Still the boot/main-thread-hang class.
    re: /\bANR\b|APPLICATION_NOT_RESPONDING|ApplicationNotResponding|Application Not Responding/i,
    category: 'main-thread hang (ANR)',
    note:
      'Main-thread hang (App Not Responding) whose blocking frame is named in the dump (NOT the idle ' +
      'nativePollOnce class). Read the main-thread head below for the on-CPU frame. Correlates with the ' +
      '**"stuck on logo / won\'t open"** tester cluster. Heavy cold-start is the prime suspect: catalog ' +
      'network fetch + Mushaf Skia/SQLite preload + bundled DB imports (Sprint 30/31 perf targets). ' +
      'Cross-check the Sentry ANR signal + the PostHog `boot_not_completed` / `splash_stalled` faults ' +
      'for the same versionCode. NOTE: Android `release`/`dist` tagging may be missing (TECH_DEBT #53).',
  },
  {
    // Android Activity destroyed under a native module — background-playback class.
    re: /ExpoKeepAwake|keep-?awake|current activity (is )?no longer available|foreground ?service/i,
    category: 'android activity lifecycle (often background playback)',
    note:
      'Android Activity / foreground service torn down under the app — typically the OS killing the ' +
      'app, most impactful during background audio. Correlates with **Sprint-24 FB-1** (Samsung One UI ' +
      '/ OnePlus / Xiaomi aggressively kill the audio foreground service) and the tester "recitation ' +
      'stops mid-ayah" reports. Check the POST_NOTIFICATIONS runtime grant + the ' +
      '`withAndroidNotificationPermission` plugin in the affected build, and the device battery-' +
      'optimization setting.',
  },
  {
    re: /DigitalKhatt|typeface|fontMgr|font.?manager/i,
    category: 'mushaf / font load',
    note:
      'Mushaf font-load race (the `useMushafFontMgr` class; see TECH_DEBT). The three-layer invisible-' +
      'fallback architecture (upstream PR #273) should mask it — a spike here means the fallback is not ' +
      'engaging on real devices.',
  },
  {
    re: /libhermes|libreact|libfbjni|libjsi|com\.facebook\.(react|jni)|libfolly/i,
    category: 'native crash (RN/Hermes bridge)',
    note:
      'Native crash with a React Native / Hermes / JNI frame. Read the main-thread head below for the ' +
      'first app/RN/Skia/Reanimated frame. Confirm it is on a production build (real device, prod env) ' +
      'before treating as real — and capture the device/OEM + API-level spread above.',
  },
  {
    re: /libskia|Skia|RNSkia|libreanimated|worklet/i,
    category: 'native crash (Skia / Reanimated)',
    note:
      'Native crash in Skia or Reanimated. The Mushaf render path (Skia) and animated transitions are ' +
      'the usual sites. Capture the device / API-level breakdown; cross-check whether it concentrates ' +
      'on one OEM or one versionCode.',
  },
  {
    re: /SIGSEGV|SIGABRT|SIGILL|SIGBUS|abort\b|tombstone/i,
    category: 'native crash',
    note:
      'Native crash (signal-level). Capture the device / OS-API / versionCode breakdown above and read ' +
      'the main-thread head for the first app/RN/Skia/Reanimated frame. Cross-check the Sentry native ' +
      'crash signal for the same fingerprint.',
  },
];

// ---------------------------------------------------------------------------
// OAuth — mint a token from the SA via RS256 JWT (mirrors /tmp/play-vitals/fetch.mjs).
// ---------------------------------------------------------------------------
const b64u = (o) =>
  Buffer.from(typeof o === 'string' ? o : JSON.stringify(o)).toString('base64url');

async function mintToken(sa) {
  const now = Math.floor(Date.now() / 1000);
  const unsigned =
    b64u({ alg: 'RS256', typ: 'JWT' }) +
    '.' +
    b64u({
      iss: sa.client_email,
      scope: 'https://www.googleapis.com/auth/playdeveloperreporting',
      aud: 'https://oauth2.googleapis.com/token',
      exp: now + 3600,
      iat: now,
    });
  const sig = crypto
    .createSign('RSA-SHA256')
    .update(unsigned)
    .sign(sa.private_key)
    .toString('base64url');
  const res = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion: `${unsigned}.${sig}`,
    }),
  });
  const tok = await res.json().catch(() => null);
  if (!tok || !tok.access_token) {
    // Surface ONLY the non-secret error fields — never the token payload.
    const why = tok && (tok.error_description || tok.error) ? `${tok.error || ''} ${tok.error_description || ''}`.trim() : `HTTP ${res.status}`;
    throw new Error(`Failed to mint Play Reporting token (${why}). Check the service-account permissions.`);
  }
  return tok.access_token;
}

// ---------------------------------------------------------------------------
// Play Developer Reporting API
// ---------------------------------------------------------------------------
const API_BASE = `https://playdeveloperreporting.googleapis.com/v1beta1/apps/${PACKAGE}`;

async function playGet(token, path) {
  const res = await fetch(API_BASE + path, {
    headers: { Authorization: `Bearer ${token}` },
  });
  const json = await res.json().catch(() => null);
  if (!res.ok) {
    const msg = json?.error?.message || `HTTP ${res.status}`;
    throw new Error(`Play Reporting ${res.status} on ${path.split('?')[0]}: ${String(msg).slice(0, 300)}`);
  }
  return json;
}

// Build the issues:search filter. Filterable dimensions: versionCode,
// errorIssueType (ANR|CRASH), deviceModel, apiLevel. We always pull both ANR +
// CRASH; optionally restrict to specific versionCode(s).
function issuesFilter() {
  const clauses = [];
  if (VERSION_CODES.length) {
    clauses.push('(' + VERSION_CODES.map((v) => `versionCode = ${v}`).join(' OR ') + ')');
  }
  return clauses.join(' AND ');
}

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------
function gh(args, { input } = {}) {
  try {
    return execFileSync('gh', args, {
      encoding: 'utf8',
      input,
      env: process.env,
      stdio: ['pipe', 'pipe', 'pipe'],
    }).trim();
  } catch (e) {
    const msg = (e.stderr || e.stdout || e.message || '').toString();
    throw new Error(`gh ${args.join(' ')} failed: ${msg.slice(0, 400)}`);
  }
}

const issueId = (issue) => String(issue.name || '').split('/').pop();
const num = (v) => Number(v) || 0;

function isIgnored(issue, reportHead) {
  const h = `${issue.cause || ''} ${issue.location || ''} ${reportHead || ''}`.toLowerCase();
  return IGNORE_PATTERNS.find((p) => h.includes(p.toLowerCase())) || null;
}

// reportText is one long thread dump. Take the head of the MAIN thread only
// (everything up to the first blank line that separates the "main" thread from
// the next thread), capped to REPORT_HEAD_LINES.
function mainThreadHead(reportText) {
  if (!reportText) return '';
  const lines = String(reportText).split('\n');
  const out = [];
  for (const line of lines) {
    // The dump separates threads with a blank line; stop at the first blank
    // line AFTER we've collected at least the "main" header.
    if (out.length > 0 && line.trim() === '') break;
    out.push(line);
    if (out.length >= REPORT_HEAD_LINES) break;
  }
  return out.join('\n');
}

function deviceLabel(dm) {
  if (!dm) return '?';
  const brand = dm.deviceId?.buildBrand;
  const mkt = dm.marketingName;
  if (mkt && brand && !mkt.toLowerCase().includes(String(brand).toLowerCase())) return `${brand} ${mkt}`;
  return mkt || brand || dm.deviceId?.buildDevice || '?';
}

function classify(issue, reportHead) {
  const h = `${issue.cause || ''} ${issue.location || ''} ${issue.type || ''} ${reportHead || ''}`;
  const known = KNOWLEDGE.find((k) => k.re.test(h));
  const users = num(issue.distinctUsers);
  const isCrash = issue.type === 'CRASH';
  // Severity: crashes skew higher (fatal-ish); ANRs one notch lower at the same
  // reach. Scaled by distinct users.
  let sev;
  if (isCrash) {
    if (users >= 10) sev = 'critical';
    else if (users >= 3) sev = 'high';
    else sev = 'medium';
  } else {
    // ANR
    if (users >= 20) sev = 'high';
    else if (users >= 5) sev = 'medium';
    else sev = 'low';
  }
  return {
    category: known?.category || 'uncategorized — needs manual triage',
    note:
      known?.note ||
      'No known correlation. Read the main-thread head + the device/OEM/API spread above, and cross-' +
        'check the Sentry + PostHog signals for the same versionCode.',
    severity: sev,
    kind: isCrash ? 'crash' : 'anr',
  };
}

function fmtIssueBody(issue, triage, sample) {
  const id = issueId(issue);
  const type = issue.type === 'CRASH' ? 'Crash' : 'ANR';
  const reports = num(issue.errorReportCount);
  const users = num(issue.distinctUsers);
  const usersPct = issue.distinctUsersPercent?.value
    ? ` (${Number(issue.distinctUsersPercent.value).toFixed(1)}% of affected)`
    : '';
  const verRange =
    issue.firstAppVersion?.versionCode === issue.lastAppVersion?.versionCode
      ? `\`${issue.firstAppVersion?.versionCode || '?'}\``
      : `\`${issue.firstAppVersion?.versionCode || '?'}\` → \`${issue.lastAppVersion?.versionCode || '?'}\``;
  const apiRange =
    issue.firstOsVersion?.apiLevel === issue.lastOsVersion?.apiLevel
      ? `API \`${issue.firstOsVersion?.apiLevel || '?'}\``
      : `API \`${issue.firstOsVersion?.apiLevel || '?'}\` → \`${issue.lastOsVersion?.apiLevel || '?'}\``;

  const devices = sample.devices.length ? sample.devices.join(', ') : '—';
  const consoleLink = issue.issueUri
    ? `[Play Console](${issue.issueUri})`
    : 'Play Console → Android vitals → Crashes & ANRs';

  // Play's own "Main thread idle" insight (if present) is worth surfacing.
  const insight = (issue.annotations || [])
    .map((a) => `> **${a.title}** — ${String(a.body || '').split('\n')[0]}`)
    .join('\n');

  const head = sample.head
    ? '```\n' + sample.head + '\n```'
    : '_(no sample report text available)_';

  return `> Filed automatically by \`scripts/play-vitals-triage.mjs\` (see \`.github/workflows/diagnostics-watch.yml\`).

## Play vitals: ${type} — ${consoleLink}

**${issue.cause || '(no cause)'}**
@ \`${issue.location || '?'}\`

| | |
|---|---|
| **Type** | \`${issue.type}\` |
| **Distinct users** | ${users}${usersPct} |
| **Reports** | ${reports} |
| **Last seen** | ${issue.lastErrorReportTime || '—'} |
| **versionCode** | ${verRange} |
| **OS** | ${apiRange} |

### Device / OEM spread (sample report)
${devices}

### Main-thread head (sample report)
${head}
${insight ? `\n### Play insight\n${insight}\n` : ''}
### Triage
- **Category:** ${triage.category}
- **Severity:** ${triage.severity}
- **Platform:** android
- **Correlation:** ${triage.note}

### Checklist
- [ ] Confirm this is a real production hang/crash (not dev/synthetic noise)
- [ ] Pin the affected build — verify Android \`release\`/\`dist\` tagging (TECH_DEBT #53) so the versionCode maps to a commit
- [ ] Cross-check the Sentry + PostHog signals for the same versionCode (boot sentinel / splash watchdog for an idle-main-thread ANR)
- [ ] Reproduce on a device (prefer the OEM(s) above), then mark resolved in \`<build>\`

<!-- ${MARKER_PREFIX}${id} -->`;
}

function ensureLabels(labels) {
  if (DRY_RUN) return;
  const palette = {
    'play-store': '34a853', // Google green
    anr: 'd93f0b',
    crash: 'b60205',
    investigate: '0e8a16',
    'severity:critical': 'b60205',
    'severity:high': 'd93f0b',
    'severity:medium': 'fbca04',
    'severity:low': 'c2e0c6',
  };
  for (const l of labels) {
    try {
      gh(['label', 'create', l, '--repo', GH_REPO, '--color', palette[l] || 'ededed', '--force']);
    } catch {
      /* label exists / race — fine */
    }
  }
}

// ---------------------------------------------------------------------------
// Main
// ---------------------------------------------------------------------------
async function main() {
  console.log(
    `▶ play-vitals-triage  package=${PACKAGE} days=${DAYS} ` +
      `versionCodes=[${VERSION_CODES.join(',') || 'all'}] max=${MAX}${DRY_RUN ? '  (DRY RUN)' : ''}`,
  );

  const sa = loadServiceAccount();
  const token = await mintToken(sa);
  console.log('  ✓ token acquired (scope=playdeveloperreporting)');

  // 1. Pull aggregated ANR + CRASH error issues. The API returns both types by
  //    default; we only optionally restrict the versionCode(s).
  const filt = issuesFilter();
  const qs = `?pageSize=${PAGE_SIZE}${filt ? `&filter=${encodeURIComponent(filt)}` : ''}`;
  const data = await playGet(token, `/errorIssues:search${qs}`);
  const issues = data.errorIssues || [];
  console.log(`  scanned: ${issues.length} aggregated error issue(s)`);

  // 2. Per issue: pull ONE sample report for a device list + the main-thread
  //    head, then deterministic noise filter.
  const enriched = [];
  for (const issue of issues) {
    const id = issueId(issue);
    // Skip legacy Qariah v1 (Flutter) issues by build floor — BEFORE the costly
    // per-issue sample-report fetch. Gate on the NEWEST affected build: if even
    // the latest build still seeing this issue is below the v2 floor, it's v1-only
    // noise. Issues with no versionCode metadata are kept (never silently drop a
    // real v2 issue).
    const newestVC = Number(issue.lastAppVersion?.versionCode ?? issue.firstAppVersion?.versionCode);
    if (Number.isFinite(newestVC) && newestVC < MIN_VERSION_CODE) {
      console.log(`  · skip ${id} (legacy v1 build ${newestVC} < ${MIN_VERSION_CODE})`);
      continue;
    }
    let sample = { head: '', devices: [] };
    try {
      const repFilt = encodeURIComponent(`errorIssueId = ${id}`);
      const rep = await playGet(token, `/errorReports:search?pageSize=3&filter=${repFilt}`);
      const reports = rep.errorReports || [];
      if (reports.length) {
        sample.head = mainThreadHead(reports[0].reportText);
        const seen = new Set();
        for (const r of reports) {
          const label = `${deviceLabel(r.deviceModel)} (API ${r.osVersion?.apiLevel || '?'})`;
          if (!seen.has(label)) {
            seen.add(label);
            sample.devices.push(label);
          }
        }
      }
    } catch (e) {
      console.warn(`  ⚠ could not pull sample report for ${id}: ${e.message}`);
    }

    const ig = isIgnored(issue, sample.head);
    if (ig) {
      console.log(`  · skip ${id} (noise: "${ig}")`);
      continue;
    }
    const triage = classify(issue, sample.head);
    enriched.push({ issue, id, sample, triage });
  }
  console.log(`  after noise filter: ${enriched.length}`);

  // 3. Dedup against already-filed GitHub issues (by embedded marker / id).
  //    Ensure the `play-store` label exists first so the `--label` filter works
  //    on the very first run.
  if (!DRY_RUN) ensureLabels([LABEL]);
  let alreadyFiled = new Set();
  try {
    const existing = JSON.parse(
      gh([
        'issue', 'list', '--repo', GH_REPO, '--label', LABEL, '--state', 'all',
        '--limit', '500', '--json', 'body',
      ]),
    );
    for (const e of existing) {
      const m = (e.body || '').match(new RegExp(`${MARKER_PREFIX}([^\\s>]+)`, 'g'));
      if (m) m.forEach((s) => alreadyFiled.add(s.slice(MARKER_PREFIX.length)));
    }
  } catch (e) {
    console.warn(`  ⚠ could not list existing GitHub issues for dedup: ${e.message}`);
    if (!DRY_RUN) {
      console.error('  refusing to file without a working dedup check.');
      process.exit(1);
    }
  }
  const fresh = enriched.filter((c) => !alreadyFiled.has(c.id));
  console.log(`  new (not already filed): ${fresh.length}  [${alreadyFiled.size} known]`);

  // 4. Cap — sort by severity then user reach, file top N.
  const sevRank = { critical: 4, high: 3, medium: 2, low: 1 };
  const rank = (c) =>
    (sevRank[c.triage.severity] || 0) * 1e6 + num(c.issue.distinctUsers) * 1e3 + num(c.issue.errorReportCount);
  fresh.sort((a, b) => rank(b) - rank(a));
  const toFile = fresh.slice(0, MAX);
  const overflow = fresh.length - toFile.length;
  if (overflow > 0) {
    console.log(`  ⚠ capping at --max=${MAX}; ${overflow} more new issue(s) will be filed on the next run:`);
    fresh.slice(MAX).forEach((c) => console.log(`      ${c.id} [${c.issue.type}] ${c.issue.cause || ''}`));
  }

  if (EMIT) {
    writeFileSync(
      EMIT,
      JSON.stringify(
        toFile.map((c) => ({
          id: c.id,
          type: c.issue.type,
          cause: c.issue.cause,
          location: c.issue.location,
          distinctUsers: num(c.issue.distinctUsers),
          reports: num(c.issue.errorReportCount),
          triage: c.triage,
          devices: c.sample.devices,
        })),
        null,
        2,
      ),
    );
    console.log(`  wrote candidates → ${EMIT}`);
  }

  // 5. File.
  let filed = 0;
  const tmp = mkdtempSync(join(tmpdir(), 'play-vitals-triage-'));
  for (const { issue, id, sample, triage } of toFile) {
    const labels = [LABEL, triage.kind, `severity:${triage.severity}`, 'investigate'];
    const typeWord = issue.type === 'CRASH' ? 'Crash' : 'ANR';
    const titleText = `${issue.cause || '(no cause)'} @ ${issue.location || '?'}`
      .replace(/\s+/g, ' ')
      .trim()
      .slice(0, 110);
    const title = `[Play ${typeWord}] ${titleText}`;
    const body = fmtIssueBody(issue, triage, sample);

    if (DRY_RUN) {
      console.log('\n' + '─'.repeat(72));
      console.log(`WOULD FILE: ${title}`);
      console.log(`  labels: ${labels.join(', ')}`);
      console.log(body.split('\n').map((l) => '  ' + l).join('\n'));
      filed++;
      continue;
    }

    ensureLabels(labels);
    const bodyFile = join(tmp, `${id}.md`);
    writeFileSync(bodyFile, body);
    const url = gh([
      'issue', 'create', '--repo', GH_REPO, '--title', title, '--body-file', bodyFile,
      ...labels.flatMap((l) => ['--label', l]),
    ]);
    console.log(`  ✅ filed ${id} → ${url}`);
    filed++;
  }

  // 6. Summary + CI output.
  console.log(
    `\n▶ done — scanned ${issues.length}, ${fresh.length} new, ` +
      `${DRY_RUN ? 'would file' : 'filed'} ${filed}${overflow > 0 ? ` (+${overflow} deferred)` : ''}.`,
  );
  if (process.env.GITHUB_OUTPUT) {
    writeFileSync(
      process.env.GITHUB_OUTPUT,
      // In --dry-run nothing was actually filed, so report 0 (keeps the optional
      // claude-enrich job from triggering on a side-effect-free run).
      `filed=${DRY_RUN ? 0 : filed}\nnew=${fresh.length}\ndeferred=${overflow}\n`,
      { flag: 'a' },
    );
  }
}

main().catch((e) => {
  console.error(`❌ ${e.message}`);
  process.exit(1);
});
