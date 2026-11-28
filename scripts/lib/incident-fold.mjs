// @ai
//
// scripts/lib/incident-fold.mjs
// -----------------------------
// Fold a new signal of a known incident into the incident's main issue.
//
// Before 2026-11-28 each lane filed a new GitHub issue for each new signal, and
// incident-correlate.mjs only labelled the copy afterwards. The cold-start-hang
// incident collected 67 open copies beside its main issue #187.
//
// Now the intake asks planFold() first. When the signal maps to an incident
// that has a main issue (an "[incident] <key>" umbrella), the intake does not
// file. It adds one row to the "Folded signals" table in the main issue body.
// The row key is the lane dedup marker with "=" in place of ":"
// (`sentry-triage-id=QARIAHV2-G`), so parseMarker() never reads the main issue
// as a lane issue. A closed main issue reopens when a signal comes after the
// close (reopen-on-recurrence for the incident).
//
// planRecurrence() gives the same rule to triage-lifecycle.mjs: a closed copy
// whose signal recurs reopens the main issue, not the copy.
//
// Everything here is pure (no I/O). The callers do the writes:
//   scripts/lib/triage-common.mjs  fileSignal()   (the six lanes)
//   scripts/triage-lifecycle.mjs   reopen-on-recurrence
//   scripts/incident-correlate.mjs keeps the table when it rewrites the body
// Tests: scripts/__tests__/incident-fold.test.mjs

import {classifyIncident, parseMarker} from './incident-knowledge.mjs';

export const UMBRELLA_MARKER = 'incident-umbrella:';
export const FOLD_START = '<!-- incident-folds:start -->';
export const FOLD_END = '<!-- incident-folds:end -->';
export const GRACE_MS = 24 * 60 * 60 * 1000;
// GitHub refuses an issue body above 65536 characters.
export const MAX_BODY = 60000;

const LANE_NAMES = {
  sentry: 'Sentry',
  'play-vitals': 'Play vitals',
  posthog: 'PostHog',
  'appstore-review': 'App Store review',
  'play-review': 'Play review',
  testflight: 'TestFlight feedback',
};
const PREFIX_TO_LANE = {
  'sentry-triage-id': 'sentry',
  'play-vitals-id': 'play-vitals',
  'posthog-triage-id': 'posthog',
  'appstore-review-id': 'appstore-review',
  'play-review-id': 'play-review',
  'testflight-feedback-id': 'testflight',
};

const labelNames = labels =>
  (labels || [])
    .map(l => (typeof l === 'string' ? l : l?.name))
    .filter(Boolean);
const isClosed = issue => String(issue?.state || '').toLowerCase() === 'closed';
const day = ms => new Date(ms).toISOString().slice(0, 10);
const esc = s => String(s || '').replace(/\|/g, '\\|');

/** The incident key of an issue: its `incident:<key>` label, else the classifier. */
export function incidentOf(issue) {
  const l = labelNames(issue.labels).find(n => n.startsWith('incident:'));
  if (l) return l.slice('incident:'.length);
  return classifyIncident({
    title: issue.title,
    body: issue.body,
    labels: issue.labels,
  });
}

/**
 * The main issue of an incident among `umbrellas` (any issue whose body has
 * `<!-- incident-umbrella:<key> -->`). An open one wins; then the newest.
 */
export function findMainIssue(umbrellas, key) {
  if (!key) return null;
  const re = new RegExp(
    `${UMBRELLA_MARKER}${key.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}(?![\\w-])`,
  );
  const hits = (umbrellas || []).filter(u => re.test(u.body || ''));
  hits.sort(
    (a, b) => Number(isClosed(a)) - Number(isClosed(b)) || b.number - a.number,
  );
  return hits[0] || null;
}

/** The rows of the "Folded signals" table in a main issue body. */
export function parseFoldRows(body) {
  const text = String(body || '');
  const a = text.indexOf(FOLD_START);
  const b = text.indexOf(FOLD_END);
  if (a < 0 || b < a) return [];
  const rows = [];
  const re =
    /^\| (.*?) \| (.*?) \| `([a-z-]+)=([^`]+)` \| (\d{4}-\d{2}-\d{2}) \| (\d{4}-\d{2}-\d{2}) \|$/;
  for (const line of text.slice(a, b).split('\n')) {
    const m = line.match(re);
    if (!m) continue;
    rows.push({
      lane: PREFIX_TO_LANE[m[3]] || m[3],
      title: m[2].replace(/\\\|/g, '|'),
      prefix: m[3],
      id: m[4],
      first: m[5],
      last: m[6],
    });
  }
  return rows;
}

/** Counts per lane, as "Sentry ×3 · PostHog ×1". */
export function laneCounts(rows) {
  const n = {};
  for (const r of rows) n[r.lane] = (n[r.lane] || 0) + 1;
  return Object.keys(n)
    .sort()
    .map(l => `${LANE_NAMES[l] || l} ×${n[l]}`)
    .join(' · ');
}

export function renderFoldBlock(rows) {
  const lines = rows.map(
    r =>
      `| ${LANE_NAMES[r.lane] || r.lane} | ${esc(r.title).slice(0, 90)} | \`${
        r.prefix
      }=${r.id}\` | ${r.first} | ${r.last} |`,
  );
  return [
    FOLD_START,
    '## Folded signals',
    '',
    'The intake adds each new signal of this incident here. It does not file a new issue',
    '(`scripts/lib/incident-fold.mjs`). "Last folded" is the newest day a lane sent the signal',
    'to this issue.',
    '',
    `**${rows.length} folded signal(s):** ${laneCounts(rows)}`,
    '',
    '| Lane | Signal | Key | First folded | Last folded |',
    '|---|---|---|---|---|',
    ...lines,
    FOLD_END,
  ].join('\n');
}

/** The fold block of a body, or '' when it has none. */
export function extractFoldBlock(body) {
  const text = String(body || '');
  const a = text.indexOf(FOLD_START);
  const b = text.indexOf(FOLD_END);
  return a >= 0 && b > a ? text.slice(a, b + FOLD_END.length) : '';
}

/** Put the block in the body: replace the old one, else put it before the umbrella marker. */
export function upsertFoldBlock(body, rows) {
  const text = String(body || '');
  const block = renderFoldBlock(rows);
  const old = extractFoldBlock(text);
  if (old) return text.replace(old, block);
  const at = text.lastIndexOf(`<!-- ${UMBRELLA_MARKER}`);
  if (at >= 0) return `${text.slice(0, at)}${block}\n\n${text.slice(at)}`;
  return `${text}\n\n${block}`;
}

function upsertRow(rows, row, today) {
  const out = rows.map(r => ({...r}));
  const hit = out.find(r => r.prefix === row.prefix && r.id === row.id);
  if (hit) hit.last = today;
  else out.push({...row, first: today, last: today});
  return out;
}

function markerRow(marker, title) {
  return {
    lane: marker.source,
    title: String(title || '')
      .replace(/\s+/g, ' ')
      .trim(),
    prefix: marker.prefix.replace(/:$/, ''),
    id: marker.id,
  };
}

/**
 * Decide what the intake does with one new signal.
 * @param {{title:string, body:string, labels:string[]}} signal
 * @param {object[]} umbrellas  issues with the `incident` label (any state)
 * @param {{nowMs?:number}} [o]
 * @returns {{action:'file', incident?:string}
 *   | {action:'skip', main:object, incident:string}
 *   | {action:'fold', main:object, incident:string, reopen:boolean, body:string, comment:string|null}}
 */
export function planFold(signal, umbrellas, {nowMs = Date.now()} = {}) {
  const incident = classifyIncident({
    title: signal.title,
    body: signal.body,
    labels: signal.labels,
  });
  if (!incident) return {action: 'file'};
  const marker = parseMarker(signal.body);
  // No marker means no dedup key: a row could not stop a re-fold tomorrow.
  if (!marker) return {action: 'file', incident};
  const main = findMainIssue(umbrellas, incident);
  if (!main) return {action: 'file', incident};

  const rows = parseFoldRows(main.body);
  const row = markerRow(marker, signal.title);
  const existing = rows.find(r => r.prefix === row.prefix && r.id === row.id);
  const closed = isClosed(main);
  if (existing && !closed) return {action: 'skip', main, incident};
  const closedDay =
    closed && main.closedAt ? day(Date.parse(main.closedAt)) : '';
  if (existing && closed && existing.last > closedDay)
    return {action: 'skip', main, incident};

  const today = day(nowMs);
  const body = upsertFoldBlock(main.body, upsertRow(rows, row, today));
  const comment = closed
    ? `Reopened: a new signal of \`incident:${incident}\` came after the close on ` +
      `${closedDay || 'an unknown day'}. Signal: ${row.title} (\`${
        row.prefix
      }=${row.id}\`). ` +
      'Reopened by `scripts/lib/triage-common.mjs` (fileSignal, reopen-on-recurrence).'
    : null;
  return {action: 'fold', main, incident, reopen: closed, body, comment};
}

/**
 * Decide where a recurrence of a CLOSED lane issue goes (triage-lifecycle.mjs).
 * A copy of an incident with a main issue never reopens. The main issue gets
 * the signal instead.
 * @returns {{action:'reopen-self'}
 *   | {action:'none', main:object, reason:string}
 *   | {action:'record', main:object, body:string}
 *   | {action:'reopen-main', main:object, body:string, comment:string}}
 */
export function planRecurrence(
  issue,
  umbrellas,
  {lastSeenMs, reason = '', nowMs = Date.now(), graceMs = GRACE_MS} = {},
) {
  const incident = incidentOf(issue);
  const main = findMainIssue(umbrellas, incident);
  if (!main || main.number === issue.number) return {action: 'reopen-self'};
  const marker = issue.marker || parseMarker(issue.body);
  const rows = parseFoldRows(main.body);
  const row = marker
    ? markerRow(marker, `#${issue.number} ${issue.title}`)
    : null;
  const existing =
    row && rows.find(r => r.prefix === row.prefix && r.id === row.id);
  const today = day(nowMs);
  if (!isClosed(main)) {
    // The incident is open. Record the copy once; do not edit the body each day.
    if (!row || existing) return {action: 'none', main, reason: 'main-open'};
    return {
      action: 'record',
      main,
      body: upsertFoldBlock(main.body, upsertRow(rows, row, today)),
    };
  }
  const closedAtMs = Date.parse(main.closedAt) || 0;
  if (!lastSeenMs || !closedAtMs || lastSeenMs <= closedAtMs + graceMs)
    return {action: 'none', main, reason: 'not-after-main-close'};
  const body = row
    ? upsertFoldBlock(main.body, upsertRow(rows, row, today))
    : main.body;
  const comment =
    `Reopened: #${issue.number} (\`incident:${incident}\`) sent its signal again on ` +
    `${day(lastSeenMs)}, after this incident closed on ${day(
      closedAtMs,
    )}. ${reason}`.trim() +
    ' Reopened by `scripts/triage-lifecycle.mjs` (reopen-on-recurrence). The copy stays closed.';
  return {action: 'reopen-main', main, body, comment};
}
