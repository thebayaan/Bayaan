#!/usr/bin/env node
// @ai
//
// scripts/triage-lifecycle.mjs
// ----------------------------
// Auto-lifecycle for the bot-filed issue corpus — the missing third leg the
// 5-expert review flagged (collectors FILE, nothing CLOSES, nothing REOPENS).
//
// Three idempotent, --dry-run-able sub-passes over auto-filed issues. Each
// re-queries the issue's ORIGINAL source (recovered from the embedded dedup
// marker) for recency:
//
//   1. resolve-on-quiet   open issue whose source signal has had ZERO events in
//                         the last --quiet-days (default 10) → comment + close.
//   2. close-on-fix       open issue carrying a `fixed-in:<versionCode>` marker/
//                         label whose signal is quiet on builds >= that version
//                         → close with the fix reference.
//   3. reopen-on-recurrence  CLOSED auto-filed issue whose SAME signature
//                         reappears in the source with lastSeen AFTER the
//                         issue's closedAt, on a NEWER build → reopen (this is
//                         what catches QARIAHV2-P, the silently-recurred MMKV
//                         App-Group fatal closed as #69).
//
// Sources covered for recency re-query: Sentry (lastSeen + status), Play vitals
// (lastErrorReportTime + lastAppVersion.versionCode). The user-voice lanes
// (reviews / TestFlight feedback) are immutable point-in-time submissions — a
// review doesn't "go quiet" — so they are NOT auto-closed here (a human closes
// a review issue when the underlying bug is fixed). PostHog markers are
// version-keyed and don't expose a per-marker lastSeen cheaply, so PostHog
// issues are only eligible for resolve-on-quiet via a fault-event recency query
// (best-effort; skipped if the query is unavailable).
//
// SAFETY: only ever touches issues that carry a lane dedup marker (never a
// hand-authored issue), and never an issue that is an `incident` umbrella.
// Comments a reason on every issue it closes/reopens. Re-running is a no-op once
// the signal state is unchanged. The two closing passes skip every issue of a
// source whose recency index is incomplete (token missing, a response that is
// not OK, a request that throws): a missing id would read as "quiet".
//
//   set -a && source .env.local && set +a
//   node scripts/triage-lifecycle.mjs --dry-run            # print the plan, change nothing
//   node scripts/triage-lifecycle.mjs                      # apply
//   node scripts/triage-lifecycle.mjs --pass=resolve-on-quiet --quiet-days=14
//
// Flags:
//   --dry-run                 print the plan; close/reopen/comment nothing
//   --pass=NAME[,NAME]        run only these passes (default: all three)
//                             names: resolve-on-quiet, close-on-fix, reopen-on-recurrence
//   --quiet-days=10           a signal is "quiet" if no events in the last N days
//   --max-close=20            safety cap on closes per run
//   --max-reopen=10           safety cap on reopens per run
//   --limit=300               issues to scan per state
//   --help
//
// Env:  SENTRY_READ_TOKEN, GOOGLE_PLAY_SA_JSON|GOOGLE_PLAY_SERVICE_ACCOUNT_JSON,
//       GH_REPO, GH_TOKEN

import {readFileSync, writeFileSync} from 'node:fs';
import {ANDROID_PACKAGE_NAME} from './lib/app-ids.mjs';
import {behindFlagsOf} from './lib/fixed-in.mjs';
import {shouldReopenNotPlanned} from './lib/sentry-signal.mjs';
import {loadServiceAccount, mintPlayToken} from './lib/google-play-auth.mjs';
import {GH_REPO, gh, loadIssueCorpus} from './lib/incident-knowledge.mjs';
import {planRecurrence} from './lib/incident-fold.mjs';

const argv = process.argv.slice(2);
const flag = n => argv.includes(`--${n}`);
const opt = (n, d) => {
  const hit = argv.find(a => a.startsWith(`--${n}=`));
  return hit ? hit.slice(n.length + 3) : d;
};

if (flag('help')) {
  console.log(
    [
      'Usage: node scripts/triage-lifecycle.mjs [--dry-run] [--pass=resolve-on-quiet,close-on-fix,reopen-on-recurrence]',
      '                                         [--quiet-days=10] [--max-close=20] [--max-reopen=10] [--limit=300]',
      '',
      'Auto-closes quiet signals, closes on a recorded fixed-in:<vc>, and reopens',
      'closed issues whose signature recurs on a newer build. Idempotent + dry-run-safe.',
      'Env: SENTRY_READ_TOKEN, GOOGLE_PLAY_SA_JSON, GH_REPO, GH_TOKEN.',
    ].join('\n'),
  );
  process.exit(0);
}

const DRY_RUN = flag('dry-run');
const QUIET_DAYS = Math.max(1, parseInt(opt('quiet-days', '10'), 10) || 10);
const MAX_CLOSE = parseInt(opt('max-close', '20'), 10) || 20;
const MAX_REOPEN = parseInt(opt('max-reopen', '10'), 10) || 10;
const LIMIT = parseInt(opt('limit', '300'), 10) || 300;
// Passes: resolve-on-quiet, close-on-fix, reopen-on-recurrence (all by default).
const PASSES = (opt('pass', '') || '')
  .split(',')
  .map(s => s.trim())
  .filter(Boolean);
const RUN = name => PASSES.length === 0 || PASSES.includes(name);

const now = Date.now();
const quietCutoff = now - QUIET_DAYS * 24 * 60 * 60 * 1000;

// ---------------------------------------------------------------------------
// Source recency adapters. Each returns `{idx, complete}`. `idx` is a map keyed
// by the source's id → { lastSeenMs, status, users, ... }. Built lazily + cached
// so a pass that only touches Sentry never mints a Play token. Play's entries
// carry `newestVersionCode` directly — it's free, already in the bulk response
// (Play's own `lastAppVersion`/`firstAppVersion` rolls forward as new events
// land under the same aggregated errorIssue). Sentry's bulk issues-list
// response carries NO release info at all, so its entries carry `id` (the
// issue's internal numeric id) instead; `sentryReleaseVersionCode(id)`
// (below, near `fixedInVersion`) resolves the versionCode lazily, per-issue,
// only when the reopen-on-recurrence pass actually needs it.
//
// `complete` is false when the adapter could not read the whole source: the
// token or the service account is missing, a response is not OK, or a request
// throws. A closing pass reads a missing id as "quiet", so it must never use an
// incomplete index. See recencyForClose(), below.
// ---------------------------------------------------------------------------
// Sentry accepts only '', '24h' and '14d' as `statsPeriod` on the project
// issues list. Any other value, such as '90d', returns HTTP 400
// (TECH_DEBT #174). On this endpoint `statsPeriod` sets only the stats window
// of each issue in the response. It does not filter which issues come back
// (the query, `sort=date` and `limit=100` do). So one period is enough.
export const SENTRY_STATS_PERIOD = '14d';

let _sentryIndex = null;
let _playIndex = null;
const _incompleteWarned = new Set();
// Test hook: clear the memoized indexes and the warning memory, so a test can
// build them again.
export function resetIndexCachesForTests() {
  _sentryIndex = null;
  _playIndex = null;
  _incompleteWarned.clear();
}
export async function sentryIndex() {
  if (_sentryIndex) return _sentryIndex;
  const TOKEN = process.env.SENTRY_READ_TOKEN;
  const ORG = process.env.SENTRY_ORG || 'qariah';
  const PROJECT = process.env.SENTRY_PROJECT || 'qariahv2';
  const HOST = (
    process.env.SENTRY_REGION_HOST || 'https://de.sentry.io'
  ).replace(/\/$/, '');
  const idx = {};
  if (!TOKEN) {
    console.warn(
      '  ⚠ SENTRY_READ_TOKEN unset — Sentry recency unavailable. The passes close and reopen no Sentry issue.',
    );
    return (_sentryIndex = {idx, complete: false});
  }
  // Pull all issues across statuses. A response that is not OK prints a
  // warning and marks the index incomplete. It must never be silent: an issue
  // that is missing from the index looks quiet to the closing passes.
  let complete = true;
  for (const q of ['is:unresolved', 'is:resolved', 'is:ignored']) {
    const url = `${HOST}/api/0/projects/${ORG}/${PROJECT}/issues/?statsPeriod=${encodeURIComponent(
      SENTRY_STATS_PERIOD,
    )}&query=${encodeURIComponent(q)}&limit=100&sort=date`;
    try {
      const res = await fetch(url, {
        headers: {Authorization: `Bearer ${TOKEN}`},
      });
      if (!res.ok) {
        const detail = await res
          .text()
          .then(t => t.slice(0, 200))
          .catch(() => '');
        console.warn(
          `  ⚠ Sentry issue list failed: HTTP ${
            res.status
          } (query=${q}). Recency for this slice is missing.${
            detail ? ` ${detail}` : ''
          }`,
        );
        complete = false;
        continue;
      }
      const list = await res.json();
      for (const i of list) {
        const prev = idx[i.shortId];
        const lastSeenMs = Date.parse(i.lastSeen) || 0;
        if (!prev || lastSeenMs > prev.lastSeenMs) {
          idx[i.shortId] = {
            id: i.id,
            lastSeenMs,
            status: i.status,
            users: i.userCount || 0,
          };
        }
      }
    } catch (e) {
      console.warn(
        `  ⚠ Sentry issue list errored (query=${q}): ${e.message}. Recency for this slice is missing.`,
      );
      complete = false;
    }
  }
  return (_sentryIndex = {idx, complete});
}

// The Play search window. Without an `interval`, errorIssues:search returns
// only the issues of the most recent day: on 2026-11-09 it returned 1 issue,
// and 111 for the last 30 days. The index then missed almost every open issue,
// and resolve-on-quiet skipped them all, so 98 quiet ANR issues stayed open.
// Ask for a fixed window and read every page. An id that is absent from a
// complete index had no report in PLAY_WINDOW_DAYS days, so it is quiet.
// Play keeps about 60 days of error data: on 2026-11-09 windows of 60, 90 and
// 180 days all returned the same 185 issues. A longer window adds nothing.
export const PLAY_WINDOW_DAYS = 60;
const PLAY_MAX_PAGES = 20;
const DAY_MS = 24 * 60 * 60 * 1000;

// The `interval` query parameters for the last `days` days, as dates in UTC.
// Play rejects a named time zone such as America/Los_Angeles (HTTP 400).
export function playIntervalParams(
  nowMs = Date.now(),
  days = PLAY_WINDOW_DAYS,
) {
  const params = new URLSearchParams();
  const put = (key, d) => {
    params.set(`interval.${key}.year`, String(d.getUTCFullYear()));
    params.set(`interval.${key}.month`, String(d.getUTCMonth() + 1));
    params.set(`interval.${key}.day`, String(d.getUTCDate()));
    params.set(`interval.${key}.timeZone.id`, 'UTC');
  };
  put('startTime', new Date(nowMs - days * DAY_MS));
  put('endTime', new Date(nowMs));
  return params;
}

export async function playIndex() {
  if (_playIndex) return _playIndex;
  const idx = {};
  let sa;
  try {
    sa = loadServiceAccount();
  } catch (e) {
    console.warn(
      `  ⚠ Play SA unavailable — Play recency unavailable. The passes close and reopen no Play issue: ${e.message}`,
    );
    return (_playIndex = {idx, complete: false});
  }
  let complete = true;
  try {
    const token = await mintPlayToken(sa, {scope: 'reporting'});
    const PKG = process.env.PLAY_PACKAGE || ANDROID_PACKAGE_NAME;
    const base = playIntervalParams();
    base.set('pageSize', '100');
    let pageToken = '';
    let pages = 0;
    do {
      const q = new URLSearchParams(base);
      if (pageToken) q.set('pageToken', pageToken);
      const res = await fetch(
        `https://playdeveloperreporting.googleapis.com/v1beta1/apps/${PKG}/errorIssues:search?${q}`,
        {headers: {Authorization: `Bearer ${token}`}},
      );
      if (!res.ok) {
        const detail = await res
          .text()
          .then(t => t.slice(0, 200))
          .catch(() => '');
        console.warn(
          `  ⚠ Play error-issue search failed: HTTP ${
            res.status
          }. Recency for Play is missing.${detail ? ` ${detail}` : ''}`,
        );
        return (_playIndex = {idx, complete: false});
      }
      const data = await res.json();
      for (const i of data.errorIssues || []) {
        const id = String(i.name || '')
          .split('/')
          .pop();
        idx[id] = {
          lastSeenMs: Date.parse(i.lastErrorReportTime) || 0,
          newestVersionCode:
            Number(
              i.lastAppVersion?.versionCode ?? i.firstAppVersion?.versionCode,
            ) || 0,
          users: Number(i.distinctUsers) || 0,
        };
      }
      pageToken = data.nextPageToken || '';
      pages++;
    } while (pageToken && pages < PLAY_MAX_PAGES);
    if (pageToken) {
      console.warn(
        `  ⚠ Play error-issue search has more than ${PLAY_MAX_PAGES} pages. Recency for Play is incomplete.`,
      );
      complete = false;
    }
  } catch (e) {
    console.warn(
      `  ⚠ Play recency query failed. The passes close and reopen no Play issue: ${e.message}`,
    );
    complete = false;
  }
  return (_playIndex = {idx, complete});
}

// Recency for one issue, from its marker. Returns null if the source isn't
// queryable / the id isn't found (caller decides how to treat "unknown").
async function recencyFor(marker) {
  if (!marker) return null;
  if (marker.source === 'sentry') {
    const {idx} = await sentryIndex();
    return idx[marker.id] || null;
  }
  if (marker.source === 'play-vitals') {
    const {idx} = await playIndex();
    return idx[marker.id] || null;
  }
  // posthog / user-voice lanes: no cheap per-marker recency.
  return null;
}

// Is this lane eligible for resolve-on-quiet at all? Only the telemetry lanes
// whose signal can genuinely "go quiet" (a review is a fixed past event).
const QUIET_ELIGIBLE = new Set(['sentry', 'play-vitals']);

// Recency for a CLOSING pass (resolve-on-quiet, close-on-fix). Both passes read
// "not in the index" as "quiet". That is true only when the index holds the
// whole source. When the index is incomplete, return
// `skip: true`: the caller must skip the issue and close nothing. Print one
// warning line for each source in a run. A closing pass must call this
// function, not recencyFor(). Other lanes have no index, so they never skip.
export async function recencyForClose(marker) {
  const source = marker && marker.source;
  if (QUIET_ELIGIBLE.has(source)) {
    const {complete} =
      source === 'sentry' ? await sentryIndex() : await playIndex();
    if (!complete) {
      if (!_incompleteWarned.has(source)) {
        _incompleteWarned.add(source);
        console.warn(
          `  ⚠ ${source} recency is incomplete (see the warnings above). resolve-on-quiet and close-on-fix skip every ${source} issue in this run.`,
        );
      }
      return {rec: null, skip: true};
    }
  }
  return {rec: await recencyFor(marker), skip: false};
}

function ghClose(num, comment) {
  if (DRY_RUN) return;
  // Comment first (so the reason survives even if close races), then close.
  gh(['issue', 'comment', String(num), '--repo', GH_REPO, '--body', comment]);
  gh([
    'issue',
    'close',
    String(num),
    '--repo',
    GH_REPO,
    '--reason',
    'completed',
  ]);
}
function ghReopen(num, comment) {
  if (DRY_RUN) return;
  gh(['issue', 'reopen', String(num), '--repo', GH_REPO]);
  gh(['issue', 'comment', String(num), '--repo', GH_REPO, '--body', comment]);
}

// The main issues of the incidents (label `incident`, any state), once a run.
let _umbrellas = null;
function incidentUmbrellas() {
  if (!_umbrellas)
    _umbrellas = JSON.parse(
      gh([
        'issue',
        'list',
        '--repo',
        GH_REPO,
        '--label',
        'incident',
        '--state',
        'all',
        '--limit',
        '200',
        '--json',
        'number,title,body,state,closedAt,labels',
      ]),
    ).map(i => ({...i, labels: (i.labels || []).map(l => l.name)}));
  return _umbrellas;
}

// A recurrence of a closed copy of an incident goes to the incident's main
// issue (scripts/lib/incident-fold.mjs planRecurrence). The copy never reopens,
// so the tracker keeps one issue for each incident. Other issues reopen as
// before. Returns true when it reopened an issue.
function reopenOrRoute(issue, reason, lastSeenMs) {
  let list;
  try {
    list = incidentUmbrellas();
  } catch (e) {
    console.warn(
      `   ⚠ #${issue.number}: could not read the incident main issues, no reopen: ${e.message}`,
    );
    return false;
  }
  const plan = planRecurrence(issue, list, {lastSeenMs, reason});
  if (plan.action === 'reopen-self') {
    ghReopen(issue.number, reason);
    return true;
  }
  const n = plan.main.number;
  if (plan.action === 'none') {
    console.log(
      `   · #${issue.number} recurred, main issue #${n} (${plan.reason}): nothing to do`,
    );
    return false;
  }
  const what =
    plan.action === 'reopen-main'
      ? 'reopen main issue'
      : 'record in main issue';
  console.log(
    `   ${DRY_RUN ? 'WOULD ' : ''}${what} #${n} for #${issue.number} (the copy stays closed)`,
  );
  if (!DRY_RUN) {
    gh(['issue', 'edit', String(n), '--repo', GH_REPO, '--body-file', '-'], {
      input: plan.body,
    });
    if (plan.action === 'reopen-main') {
      gh(['issue', 'reopen', String(n), '--repo', GH_REPO]);
      gh([
        'issue',
        'comment',
        String(n),
        '--repo',
        GH_REPO,
        '--body',
        plan.comment,
      ]);
    }
  }
  plan.main.body = plan.body;
  if (plan.action === 'reopen-main') plan.main.state = 'OPEN';
  return plan.action === 'reopen-main';
}

// Recover a recorded fixed-in versionCode from a `fixed-in:<vc>` label or a
// `<!-- fixed-in:<vc> -->` marker in the body.
function fixedInVersion(issue) {
  const lbl = (issue.labels || []).find(l => /^fixed-in:\d+$/.test(l));
  if (lbl) return Number(lbl.split(':')[1]);
  const m = (issue.body || '').match(/fixed-in:(\d+)/);
  return m ? Number(m[1]) : null;
}

// Parse a versionCode out of a Qariah Sentry release string
// ("com.qariah.app@3.1.8+1518" → 1518). Both platforms tag releases
// `<bundleId>@<marketing>+<versionCode>` (see CLAUDE.md's release/dist notes;
// confirmed live against #164/QARIAHV2-G's own "Release:" breakdown).
export function parseVersionCodeFromRelease(value) {
  const m = String(value || '').match(/\+(\d+)\s*$/);
  return m ? Number(m[1]) : null;
}

// Lazily resolves the versionCode of the MOST RECENT event on a Sentry issue
// (keyed by the issue's internal numeric id, NOT its shortId) via the same
// per-issue tags/release endpoint scripts/sentry-triage.mjs already uses for
// its release breakdown — the bulk issues-list query (sentryIndex, above)
// carries no release info at all, so this is the cheapest available source.
// Picks the release value with the latest `lastSeen` in `topValues` (NOT
// topValues[0], which Sentry orders by event COUNT — the most-frequent
// release on an issue isn't necessarily the most-recent one). Memoized per
// id; best-effort — returns null (unknown) on any failure, matching this
// file's degrade-gracefully style elsewhere (missing token, network error,
// non-200, empty topValues all resolve to "unknown", never a thrown error).
//
// Only called from the reopen-on-recurrence pass below, and only for issues
// that already cleared the recurrence-after-close gate AND carry a
// `fixed-in` marker — a handful of calls per run, not a fan-out over the
// whole Sentry index.
const _sentryReleaseCache = new Map();
const _sentryReleaseValuesCache = new Map();

// Every release tag value ({value, firstSeen, lastSeen, count}) of one Sentry
// issue. Best-effort: [] on any failure (then a NOT_PLANNED issue stays closed).
export async function sentryReleaseValues(sentryIssueId) {
  if (!sentryIssueId) return [];
  if (_sentryReleaseValuesCache.has(sentryIssueId))
    return _sentryReleaseValuesCache.get(sentryIssueId);
  const TOKEN = process.env.SENTRY_READ_TOKEN;
  const ORG = process.env.SENTRY_ORG || 'qariah';
  const HOST = (
    process.env.SENTRY_REGION_HOST || 'https://de.sentry.io'
  ).replace(/\/$/, '');
  let values = [];
  if (TOKEN) {
    try {
      const res = await fetch(
        `${HOST}/api/0/organizations/${ORG}/issues/${sentryIssueId}/tags/release/values/?per_page=100`,
        {headers: {Authorization: `Bearer ${TOKEN}`}},
      );
      if (res.ok) values = await res.json();
    } catch {
      /* best-effort */
    }
  }
  _sentryReleaseValuesCache.set(sentryIssueId, values);
  return values;
}
export async function sentryReleaseVersionCode(sentryIssueId) {
  if (!sentryIssueId) return null;
  if (_sentryReleaseCache.has(sentryIssueId))
    return _sentryReleaseCache.get(sentryIssueId);
  const TOKEN = process.env.SENTRY_READ_TOKEN;
  const ORG = process.env.SENTRY_ORG || 'qariah';
  const HOST = (
    process.env.SENTRY_REGION_HOST || 'https://de.sentry.io'
  ).replace(/\/$/, '');
  let vc = null;
  if (TOKEN) {
    try {
      const res = await fetch(
        `${HOST}/api/0/organizations/${ORG}/issues/${sentryIssueId}/tags/release/?statsPeriod=14d`,
        {headers: {Authorization: `Bearer ${TOKEN}`}},
      );
      if (res.ok) {
        const data = await res.json();
        let newest = null;
        let newestTs = -Infinity;
        for (const v of data.topValues || []) {
          const ts = Date.parse(v.lastSeen);
          if (!Number.isNaN(ts) && ts > newestTs) {
            newest = v;
            newestTs = ts;
          }
        }
        vc = newest ? parseVersionCodeFromRelease(newest.value) : null;
      }
    } catch {
      /* best-effort — falls through as "unknown build", the conservative case */
    }
  }
  _sentryReleaseCache.set(sentryIssueId, vc);
  return vc;
}

// Same-day close + lingering-event tolerance for reopen-on-recurrence, below.
const GRACE_MS = 24 * 60 * 60 * 1000;

// Recurrence-vs-fix decision for reopen-on-recurrence — pulled out to a pure
// function (no I/O) so it is unit-testable directly; see
// scripts/__tests__/triage-lifecycle-reopen.test.mjs. Both source lanes
// (Sentry + Play) funnel through this ONE decision so they can't drift apart
// the way they did for TECH_DEBT #172 (the Sentry lane silently reopened
// without ever checking the recurrence event's build against `fixed-in`).
//
//   lastSeenMs / closedAtMs — recency of the source signal vs. the issue's close.
//   fixedInVc    — the recorded `fixed-in:<vc>` for this issue (falsy if none
//                  was ever recorded — e.g. issues closed via resolve-on-quiet
//                  never carry one).
//   recurrenceVc — the versionCode the RECURRENCE event itself happened on
//                  (falsy when it couldn't be resolved for this source/run).
//
// A signature reappearing after close is only a REAL recurrence of the FIXED
// bug if it happened on a build at/after the fix. When we can positively
// resolve the recurrence's build AND it is older than fixed-in, it's a
// pre-fix straggler — e.g. #164/QARIAHV2-G: a Xiaomi Redmi lingering on
// stale builds 1353/1508 (both < the 1518 fix) mechanically reopened a
// genuinely-fixed issue. Leave it closed. A falsy fixedInVc or recurrenceVc
// means we CAN'T prove it's stale — stay conservative and reopen (this is
// the pre-existing behaviour; "unknown" never newly suppresses a reopen).
export function shouldReopen({
  lastSeenMs,
  closedAtMs,
  fixedInVc,
  recurrenceVc,
  graceMs = GRACE_MS,
} = {}) {
  if (!lastSeenMs || !closedAtMs) return {reopen: false, reason: 'no-recency'};
  if (lastSeenMs <= closedAtMs + graceMs)
    return {reopen: false, reason: 'not-recurred'};
  if (fixedInVc && recurrenceVc && recurrenceVc < fixedInVc) {
    return {reopen: false, reason: 'stale-build'};
  }
  return {reopen: true, reason: 'recurred'};
}

// The five newest builds of a release list, as "3.2.5+4419, 3.2.4+3774, …".
const newestFive = releases =>
  [...releases]
    .sort(
      (a, b) =>
        (parseVersionCodeFromRelease(b) || 0) -
        (parseVersionCodeFromRelease(a) || 0),
    )
    .slice(0, 5)
    .map(r => r.replace(/^.*@/, ''))
    .join(', ');

const fmtDate = ms =>
  ms ? new Date(ms).toISOString().slice(0, 10) : 'unknown';

// ---------------------------------------------------------------------------
// Triage state ledger (docs/operations/triage-state.md) — the human-edited
// record of deliberate decisions the auto-passes must respect so they never
// undo intentional work. Section titles are matched by substring (punctuation-
// tolerant); a missing file degrades to empty state (prior behaviour).
//   • Pinned open  → resolve-on-quiet never closes these
//   • Fixed in build → close-on-fix gets the versionCode even without a label
//   • Do not reopen → reopen-on-recurrence never reopens these
// ---------------------------------------------------------------------------
function loadTriageState() {
  const PINNED_OPEN = new Set();
  const NO_REOPEN = new Set();
  const FIXED_IN = new Map();
  let text;
  try {
    text = readFileSync(
      new URL('../docs/operations/triage-state.md', import.meta.url),
      'utf8',
    );
  } catch {
    console.warn(
      '  ⚠ triage-state.md not found — running without the state ledger.',
    );
    return {PINNED_OPEN, NO_REOPEN, FIXED_IN};
  }
  const sections = [];
  let cur = null;
  for (const line of text.split('\n')) {
    const h = line.match(/^##\s+(.+?)\s*$/);
    if (h) {
      cur = {title: h[1].toLowerCase(), lines: []};
      sections.push(cur);
    } else if (cur) {
      cur.lines.push(line);
    }
  }
  const bodyOf = sub => {
    const s = sections.find(x => x.title.includes(sub));
    return s ? s.lines : [];
  };
  // The "subject" of a ledger bullet is the leading `#NNN`(, #NNN)* BEFORE the
  // first em-dash; refs after the dash are explanatory prose (e.g. "duplicate of
  // #165", "(#36)") and must NOT be swept in. Italic/parenthetical placeholder
  // bullets (e.g. "- _(none yet ...)_") yield nothing.
  const subjectRefs = line => {
    const m = line.match(/^\s*-\s+(.*)$/);
    if (!m || /^[_(*]/.test(m[1])) return [];
    const head = m[1].split('—')[0];
    return [...head.matchAll(/#(\d+)/g)].map(x => Number(x[1]));
  };
  for (const line of bodyOf('pinned open'))
    for (const n of subjectRefs(line)) PINNED_OPEN.add(n);
  for (const line of bodyOf('do not reopen'))
    for (const n of subjectRefs(line)) NO_REOPEN.add(n);
  for (const line of bodyOf('fixed in build')) {
    const subj = subjectRefs(line)[0];
    const vc = line.match(/fixed-in:(\d+)/);
    if (subj && vc) FIXED_IN.set(subj, Number(vc[1]));
  }
  return {PINNED_OPEN, NO_REOPEN, FIXED_IN};
}

async function main() {
  console.log(
    `▶ triage-lifecycle  repo=${GH_REPO} passes=[${
      PASSES.length ? PASSES.join(',') : 'all'
    }] ` + `quiet-days=${QUIET_DAYS}${DRY_RUN ? '  (DRY RUN)' : ''}`,
  );

  const open = loadIssueCorpus({state: 'open', limit: LIMIT}).filter(
    i => i.autoFiled && !(i.body || '').includes('incident-umbrella:'),
  );
  const closed = loadIssueCorpus({state: 'closed', limit: LIMIT}).filter(
    i => i.autoFiled && !(i.body || '').includes('incident-umbrella:'),
  );
  console.log(
    `  corpus: ${open.length} open + ${closed.length} closed auto-filed issue(s)`,
  );

  const {PINNED_OPEN, NO_REOPEN, FIXED_IN} = loadTriageState();
  console.log(
    `  ledger: ${PINNED_OPEN.size} pinned-open, ${FIXED_IN.size} fixed-in, ${NO_REOPEN.size} do-not-reopen`,
  );

  let closes = 0;
  let reopens = 0;

  // -----------------------------------------------------------------------
  // PASS 1 — resolve-on-quiet
  // -----------------------------------------------------------------------
  if (RUN('resolve-on-quiet')) {
    console.log(`\n  [resolve-on-quiet] (zero events in last ${QUIET_DAYS}d)`);
    for (const issue of open) {
      if (closes >= MAX_CLOSE) break;
      if (!QUIET_ELIGIBLE.has(issue.marker.source)) continue;
      if (PINNED_OPEN.has(issue.number)) {
        console.log(
          `   · #${issue.number} pinned-open in the ledger — skipping resolve-on-quiet`,
        );
        continue;
      }
      const {rec, skip} = await recencyForClose(issue.marker);
      if (skip) continue; // incomplete index: "not found" proves nothing
      // "Not found" in a complete index is quiet. For Sentry, the issue pull
      // holds every shortId. For Play, the index holds every issue with a
      // report in the last PLAY_WINDOW_DAYS days, so an absent id had no
      // report in that window. (Before 2026-11-09 the Play query had no
      // window and held one day only, so this pass skipped a missing Play id.)
      let quiet, lastSeenMs;
      if (rec) {
        lastSeenMs = rec.lastSeenMs;
        // A Sentry issue already resolved/ignored at source is also "handled".
        const handledAtSource =
          issue.marker.source === 'sentry' &&
          rec.status &&
          rec.status !== 'unresolved';
        quiet = lastSeenMs < quietCutoff || handledAtSource;
      } else {
        quiet = true;
        lastSeenMs = 0;
      }
      if (!quiet) continue;
      const since =
        lastSeenMs || issue.marker.source !== 'play-vitals'
          ? `quiet since ${fmtDate(lastSeenMs)}`
          : `quiet for more than ${PLAY_WINDOW_DAYS} days`;
      const reason =
        `Auto-closing: the source signal (\`${issue.marker.source}:${issue.marker.id}\`) has been ` +
        `**${since}** (no events in the last ${QUIET_DAYS} days` +
        `${
          rec && rec.status && rec.status !== 'unresolved'
            ? `, and is \`${rec.status}\` at source`
            : ''
        }). ` +
        `Closed by \`scripts/triage-lifecycle.mjs\` (resolve-on-quiet). **This will reopen automatically ` +
        `if the same signature recurs on a newer build** (reopen-on-recurrence pass).`;
      console.log(
        `   ${DRY_RUN ? 'WOULD close' : 'close'} #${issue.number} — ${since}`,
      );
      ghClose(issue.number, reason);
      closes++;
    }
  }

  // -----------------------------------------------------------------------
  // PASS 2 — close-on-fix (signal quiet on builds >= a recorded fixed-in)
  // -----------------------------------------------------------------------
  if (RUN('close-on-fix')) {
    console.log(
      `\n  [close-on-fix] (fixed-in:<vc> label/marker + quiet on >= that build)`,
    );
    let considered = 0;
    for (const issue of open) {
      if (closes >= MAX_CLOSE) break;
      const fixVc = fixedInVersion(issue) || FIXED_IN.get(issue.number);
      if (!fixVc) continue;
      considered++;
      // A fix behind a flag is OFF in every build until the flag is on, so a
      // quiet signal or an old build number proves nothing. Only
      // scripts/prod-close.mjs closes these: it checks that the flag is fully on.
      const flags = behindFlagsOf(issue.labels);
      if (flags.length) {
        console.log(
          `   ⏸ #${issue.number} fixed-in:${fixVc} behind flag ${flags.join(
            ', ',
          )} — prod-close.mjs decides`,
        );
        continue;
      }
      const {rec, skip} = await recencyForClose(issue.marker);
      if (skip) continue; // incomplete index: "signal gone" proves nothing
      // Close when: no recency (signal gone) OR last seen is quiet OR (Play) the
      // newest affected build is below the fix version (so it only persists on
      // pre-fix builds).
      let close = false;
      let why = '';
      if (!rec) {
        close = true;
        why = `signal no longer present in source`;
      } else if (rec.lastSeenMs < quietCutoff) {
        close = true;
        why = `signal quiet since ${fmtDate(rec.lastSeenMs)}`;
      } else if (
        issue.marker.source === 'play-vitals' &&
        rec.newestVersionCode &&
        rec.newestVersionCode < fixVc
      ) {
        close = true;
        why = `only seen on builds < ${fixVc} (newest affected ${rec.newestVersionCode})`;
      }
      if (!close) {
        console.log(
          `   · #${issue.number} fixed-in:${fixVc} but still active (${fmtDate(
            rec.lastSeenMs,
          )}, vc${rec.newestVersionCode || '?'}) — keeping open`,
        );
        continue;
      }
      const reason =
        `Auto-closing: marked \`fixed-in:${fixVc}\` and the source signal is ${why}. ` +
        `Closed by \`scripts/triage-lifecycle.mjs\` (close-on-fix). Reopens automatically if it recurs on a build >= ${fixVc}.`;
      console.log(
        `   ${DRY_RUN ? 'WOULD close' : 'close'} #${
          issue.number
        } — fixed-in:${fixVc}, ${why}`,
      );
      ghClose(issue.number, reason);
      closes++;
    }
    if (!considered)
      console.log(
        '   (no open issue carries a fixed-in:<vc> marker — nothing to do)',
      );
  }

  // -----------------------------------------------------------------------
  // PASS 3 — reopen-on-recurrence
  // -----------------------------------------------------------------------
  if (RUN('reopen-on-recurrence')) {
    console.log(
      `\n  [reopen-on-recurrence] (closed as COMPLETED, or NOT_PLANNED with a newer build, whose signature recurs after closedAt)`,
    );
    for (const issue of closed) {
      if (reopens >= MAX_REOPEN) break;
      if (NO_REOPEN.has(issue.number)) continue;
      if (!QUIET_ELIGIBLE.has(issue.marker.source)) continue;
      // ONLY reopen issues closed as COMPLETED (a fix was claimed). An issue
      // closed NOT_PLANNED was DELIBERATELY dropped (e.g. legacy-v1 noise, a
      // monitoring-only OOM) — its signature recurring is a re-file situation
      // the dedup/correlation handles, not a reopen. Reopening a not-planned
      // issue would fight the human decision + duplicate any re-file.
      //
      // 2026-11-22: NOT_PLANNED reopens too, but only when a build that first
      // sent the signal AFTER the close sends it (shouldReopenNotPlanned). The
      // builds that existed at the close keep the owner's decision. Before
      // this, #263 (diagnostic-js-stall, closed NOT_PLANNED in July) stayed
      // closed while 3763 and 3774 sent ~300 events in 14 days: the dedup
      // counts closed issues, so no re-file ever came. DUPLICATE stays closed
      // (its canonical issue gets the still-firing comment).
      const stateReason = String(issue.stateReason || '').toUpperCase();
      if (stateReason !== 'COMPLETED' && stateReason !== 'NOT_PLANNED')
        continue;
      const closedAtMs = Date.parse(issue.closedAt) || 0;
      if (!closedAtMs) continue;
      const rec = await recencyFor(issue.marker);
      if (!rec || !rec.lastSeenMs) continue;
      if (stateReason === 'NOT_PLANNED') {
        if (issue.marker.source !== 'sentry') continue;
        const np = shouldReopenNotPlanned({
          closedAtMs,
          lastSeenMs: rec.lastSeenMs,
          tagValues: await sentryReleaseValues(rec.id),
        });
        if (!np.reopen) continue;
        const reason =
          `Reopening: this was closed as not planned on ${fmtDate(
            closedAtMs,
          )}, but builds that did not exist then ` +
          `send the same signal (\`${issue.marker.source}:${
            issue.marker.id
          }\`): ${newestFive(np.releases)}` +
          `${
            np.releases.length > 5 ? ` and ${np.releases.length - 5} more` : ''
          }. Last seen ${fmtDate(rec.lastSeenMs)}. ` +
          `Reopened by \`scripts/triage-lifecycle.mjs\` (reopen-on-recurrence). ` +
          `To keep it closed, add it to "Do not reopen" in docs/operations/triage-state.md.`;
        console.log(
          `   ${DRY_RUN ? 'WOULD reopen' : 'reopen'} #${
            issue.number
          } (not planned) — new builds ${newestFive(np.releases)}`,
        );
        if (reopenOrRoute(issue, reason, rec.lastSeenMs)) reopens++;
        continue;
      }

      // Recurred = the source's lastSeen is AFTER this issue was closed (with
      // a small grace so a same-day close+lingering-event doesn't thrash).
      // That alone is NOT proof the FIXED bug recurred — a pre-fix straggler
      // (a slow/stale device still running an old cached build below the
      // fix) also lands after closedAt; see #172. Play is implicitly safe
      // here (`newestVersionCode` is Play's own rolled-forward aggregation,
      // so it already names the recurrence's build for free); Sentry's
      // shortId is a stable grouping key that does NOT roll forward with the
      // build, so it needs an explicit — but lazy, only-when-recurred —
      // lookup. Both lanes funnel through the same shouldReopen() so they
      // can't drift apart again.
      const fixVc = fixedInVersion(issue) || FIXED_IN.get(issue.number);
      let recurrenceVc = null;
      if (fixVc && rec.lastSeenMs > closedAtMs + GRACE_MS) {
        recurrenceVc =
          issue.marker.source === 'play-vitals'
            ? rec.newestVersionCode || null
            : await sentryReleaseVersionCode(rec.id);
      }
      const decision = shouldReopen({
        lastSeenMs: rec.lastSeenMs,
        closedAtMs,
        fixedInVc: fixVc,
        recurrenceVc,
      });
      if (!decision.reopen) {
        if (decision.reason === 'stale-build') {
          console.log(
            `   · #${issue.number} recurred ${fmtDate(
              rec.lastSeenMs,
            )} but on versionCode ${recurrenceVc}` +
              ` — still older than fixed-in:${fixVc}; a pre-fix straggler, keeping closed`,
          );
        }
        continue;
      }

      const displayVc = recurrenceVc || rec.newestVersionCode || null;
      const reason =
        `Reopening: this was closed ${fmtDate(
          closedAtMs,
        )}, but the same signature ` +
        `(\`${issue.marker.source}:${
          issue.marker.id
        }\`) **recurred — last seen ${fmtDate(rec.lastSeenMs)}` +
        `${
          displayVc ? ` on versionCode ${displayVc}` : ''
        }**, after the close. ` +
        `Reopened by \`scripts/triage-lifecycle.mjs\` (reopen-on-recurrence) — the fix did not hold (or it is a new instance of the same root cause).`;
      console.log(
        `   ${DRY_RUN ? 'WOULD reopen' : 'reopen'} #${
          issue.number
        } — recurred ${fmtDate(rec.lastSeenMs)} > closed ${fmtDate(
          closedAtMs,
        )}`,
      );
      if (reopenOrRoute(issue, reason, rec.lastSeenMs)) reopens++;
    }
  }

  console.log(
    `\n▶ done — ${DRY_RUN ? 'would close' : 'closed'} ${closes}, ${
      DRY_RUN ? 'would reopen' : 'reopened'
    } ${reopens}.`,
  );
  if (process.env.GITHUB_OUTPUT) {
    writeFileSync(
      process.env.GITHUB_OUTPUT,
      `closed=${DRY_RUN ? 0 : closes}\nreopened=${DRY_RUN ? 0 : reopens}\n`,
      {flag: 'a'},
    );
  }
}

// Guarded so importing this module (e.g. scripts/__tests__/
// triage-lifecycle-reopen.test.mjs, which imports the pure shouldReopen() /
// parseVersionCodeFromRelease() helpers) never triggers a live gh/Sentry/
// Play run as a side effect of import — main() only fires when this file is
// executed directly.
if (import.meta.url === `file://${process.argv[1]}`) {
  main().catch(e => {
    console.error(`❌ ${e.message}`);
    process.exit(1);
  });
}
