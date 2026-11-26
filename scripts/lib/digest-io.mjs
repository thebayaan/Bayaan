// @ai
//
// scripts/lib/digest-io.mjs — the GitHub reads of the digest and of the weekly numbers.
// ---------------------------------------------------------------------------
// REST only (`gh api repos/...`, one page at a time), so it runs in Claude Cloud.
// Each input is read on its own: a failed read is null ("not read"), never zero.

import {readFileSync} from 'node:fs';
import {join} from 'node:path';
import {DAILY_CARD_TITLE, GH_REPO, ghApi, listIssues} from './triage-common.mjs';

export function pages(path, query, maxPages = 20, stop) {
  const all = [];
  for (let page = 1; page <= maxPages; page++) {
    const rows = ghApi(path, {query: {...query, per_page: 100, page}}) || [];
    all.push(...rows);
    if (rows.length < 100) break;
    if (stop && stop(rows[rows.length - 1])) break;
  }
  return all;
}

// Each input is read on its own; a failed read is null ("not read"), not a stop.
export function tryRead(what, fn) {
  try {
    return fn();
  } catch (e) {
    console.error(`digest: could not read ${what}: ${e.message.split('\n')[0]}`);
    return null;
  }
}

export function readInputs(SINCE) {
  const card = tryRead('the Daily card', () => {
    const issue = listIssues({state: 'open', labels: 'ops'}).find(
      i => i.title === DAILY_CARD_TITLE,
    );
    if (!issue) throw new Error('no open Daily card');
    return pages(`repos/${GH_REPO}/issues/${issue.number}/comments`, {since: SINCE});
  });
  const workOrderComments = tryRead('the close notes', () => {
    const orders = pages(`repos/${GH_REPO}/issues`, {
      labels: 'work-order',
      state: 'all',
      since: SINCE,
    }).filter(i => !i.pull_request && i.comments > 0);
    return orders.flatMap(o =>
      pages(`repos/${GH_REPO}/issues/${o.number}/comments`, {since: SINCE}).map(c => ({
        ...c,
        issue: o.number,
      })),
    );
  });
  const queueIssues = tryRead('the owner queue', () => {
    const open = pages(`repos/${GH_REPO}/issues`, {labels: 'owner-queue', state: 'open'});
    const recent = pages(`repos/${GH_REPO}/issues`, {
      labels: 'owner-queue',
      state: 'closed',
      since: SINCE,
    });
    const seen = new Set();
    return [...open, ...recent].filter(
      i => !i.pull_request && !seen.has(i.number) && seen.add(i.number),
    );
  });
  const mergedPrs = tryRead('the merged PRs', () =>
    pages(
      `repos/${GH_REPO}/pulls`,
      {state: 'closed', sort: 'updated', direction: 'desc'},
      10,
      last => (last.updated_at || '') < SINCE,
    ),
  );
  return {cardComments: card, workOrderComments, queueIssues, mergedPrs};
}

// The disk floor of each task (runLimits.diskFloorGB): a build task needs `build`.
export function runLimits(ROOT) {
  try {
    return JSON.parse(
      readFileSync(join(ROOT, 'docs/operations/auto-sprint-policy.json'), 'utf8'),
    ).runLimits;
  } catch {
    return {};
  }
}
export function diskFloors(ROOT) {
  const f = runLimits(ROOT).diskFloorGB;
  if (!f) return {};
  return {autoSprint: f.buildIos ?? f.build, auditor: f.build, promoter: f.build, other: f.other};
}
export function maxWall(ROOT) {
  const rl = runLimits(ROOT);
  return Object.fromEntries(
    ['triage', 'autoSprint', 'auditor'].map(t => [t, rl[t]?.maxWallMinutes]),
  );
}

