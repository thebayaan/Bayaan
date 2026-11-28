// @ai
//
// scripts/lib/td-scope.mjs
// ------------------------
// The pure rules of the TECH_DEBT scoping lane (scripts/td-scope.mjs). The lane turns an open
// row of TECH_DEBT.md into an issue with the label `scoped` and a valid `### Scope` block
// (scripts/lib/scope-block.mjs), so that the scoped worker picks it up. Owner, 2026-11-28
// ("go backlog"): a row that waits for a device check goes into the daily build for
// verification, and a row with no plan gets a plan.
//
// The class of a row is a first pass. The routine (or the session) reads the row and the code
// before it files an issue:
//   1        nothing waits: the row needs a plan (plan: no) or only a scoped issue (plan: yes)
//   2        it waits only for a device check or a measurement that an agent can run
//   3        it waits for upstream, the owner, production, a date or an experiment result
//   resolved the status says RESOLVED with no open check: move the row to the archive

import {PROTECTED} from './scope-block.mjs';

export const MAX_PER_WEEK = 10;
export const MARKER = '<!-- td-scope -->';

const STATUS_WORD =
  /^\*{0,2}(OPEN|PLANNED|IN PROGRESS|REPORTED|RESOLVED|PARTIAL|RE-OPENED|DECIDED)\b/i;

/**
 * The rows of the register: every table row whose first cell is a number.
 * @returns {{id:number, item:string, status:string, text:string}[]}
 */
export function parseRows(md) {
  const out = [];
  for (const line of String(md || '').split('\n')) {
    const m = line.match(/^\|\s*#?(\d+)\s*\|(.+)$/);
    if (!m) continue;
    const cells = m[2].split(' | ').map(c => c.replace(/\|\s*$/, '').trim());
    if (cells.length < 3) continue;
    // The sections do not share one column order: the status is the first
    // cell that starts with a status word.
    const status = cells.find(c => STATUS_WORD.test(c)) || '';
    out.push({
      id: Number(m[1]),
      item: cells[0].replace(/\*\*/g, '').slice(0, 120),
      status: status.replace(/\*\*/g, '').slice(0, 80),
      text: line,
    });
  }
  return out;
}

// The order matters: the first rule that matches gives the reason.
export const WAIT_RULES = [
  {
    reason: 'date',
    re: /review-by \d{4}-\d{2}-\d{2}|re-check by \d{4}|calendar-gated|by \d{4}-\d{2}-\d{2}\*\*/i,
  },
  {
    reason: 'experiment',
    re: /wait for the (test result|30-day count)|field a\/b|experiment runs|runs the field experiment/i,
  },
  {
    reason: 'upstream',
    re: /close the row when (it|#?\d+) merges|closes at the next sync|at the next (upstream )?sync|upgrade-gated|when a fixed .{0,40}version ships|waiting for osman|waits? for (the )?upstream|upstream revisions|pair with #\d+|posted as thebayaan\/Bayaan#\d+|keep waiting/i,
  },
  {
    reason: 'owner',
    re: /owner sprint|user action|must be coordinated|do not post the draft yet|owner decides|owner action \(web/i,
  },
  {
    reason: 'production',
    re: /reaches production|next ios version|production build \d+ or later/i,
  },
];

const DEVICE =
  /pending the device check|device check|on the pixel 3|galaxy a10s|test iphone|tablet emulator|measure it on/i;
const PLAN =
  /fix path|\bfix:|plan:|scoped as|the open parts? (is|are) technical/i;

/** The names of the protected areas that the row's text names (scope-block.mjs). */
export function protectedAreas(text) {
  return PROTECTED.filter(p => p.re.test(String(text || ''))).map(p => p.why);
}

/**
 * The first-pass class of one row.
 * @returns {{cls:1|2|3|'resolved', reason:string, plan:boolean}}
 */
export function classify(row) {
  const text = String(row.text || '');
  const plan = PLAN.test(text);
  if (/^RESOLVED\b(?!\s*\(pending)/i.test(row.status || ''))
    return {cls: 'resolved', reason: 'status RESOLVED', plan};
  const notes = text.split(' | ').slice(2).join(' | '); // after the item cell
  for (const r of WAIT_RULES) {
    if (r.re.test(notes)) return {cls: 3, reason: r.reason, plan};
  }
  if (DEVICE.test(text)) return {cls: 2, reason: 'device check', plan};
  return {cls: 1, reason: plan ? 'has a plan' : 'no plan', plan};
}

const REF =
  /(?:TECH_DEBT|TD)\s*(?:rows?\s*)?#?(\d+)((?:\s*(?:,|and|&|\/|\+)\s*#?\d+)*)/gi;

/** The TECH_DEBT ids that a text names ("TECH_DEBT #305", "TD #414 and #415"). */
export function tdIdsIn(text) {
  const ids = new Set();
  for (const m of String(text || '').matchAll(REF)) {
    ids.add(Number(m[1]));
    for (const n of (m[2] || '').matchAll(/\d+/g)) ids.add(Number(n[0]));
  }
  return [...ids];
}

/**
 * TECH_DEBT id → the open `scoped` issues that name it.
 * @param {{number:number, body:string}[]} issues
 * @returns {Map<number, number[]>}
 */
export function scopedIndex(issues) {
  const map = new Map();
  for (const i of issues || []) {
    for (const id of tdIdsIn(i.body)) {
      if (!map.has(id)) map.set(id, []);
      map.get(id).push(i.number);
    }
  }
  return map;
}

const labelNames = i =>
  (i.labels || []).map(l => (typeof l === 'string' ? l : l.name));

/** The next `order:<n>`: one after the highest order label on the issues. */
export function nextOrder(issues) {
  let max = 0;
  for (const i of issues || []) {
    for (const n of labelNames(i)) {
      const m = /^order:(\d+)$/.exec(n);
      if (m) max = Math.max(max, Number(m[1]));
    }
  }
  return max + 1;
}

/** How many issues this lane filed in the 7 days up to `now` (the MARKER in the body). */
export function filedThisWeek(issues, now = new Date()) {
  const from = now.getTime() - 7 * 24 * 3600 * 1000;
  return (issues || []).filter(
    i =>
      String(i.body || '').includes(MARKER) &&
      new Date(i.createdAt || i.created_at || 0).getTime() >= from,
  ).length;
}

/**
 * One line for each row. Rows that already have a scoped issue are left out unless `all`.
 * @returns {{id, cls, reason, plan, scoped:number[], protected:string[], item}[]}
 */
export function report(md, issues, {all = false} = {}) {
  const idx = scopedIndex(issues);
  const out = [];
  for (const row of parseRows(md)) {
    const scoped = idx.get(row.id) || [];
    if (scoped.length && !all) continue;
    out.push({
      id: row.id,
      ...classify(row),
      scoped,
      protected: protectedAreas(row.text),
      item: row.item,
    });
  }
  return out;
}

/** The refusals of a file request, or [] when it may go. */
export function fileProblems({td, check, issues, now}) {
  const problems = [];
  if (!check.ok)
    problems.push(
      `the Scope block is not valid: ${[
        ...check.missing.map(m => `missing ${m}`),
        ...check.errors,
      ].join('; ')}`,
    );
  if (check.fields?.source && !tdIdsIn(check.fields.source).includes(td))
    problems.push(`Source does not name TECH_DEBT #${td}`);
  const already = scopedIndex(issues).get(td) || [];
  if (already.length)
    problems.push(
      `TECH_DEBT #${td} already has the scoped issue #${already[0]}`,
    );
  const n = filedThisWeek(issues, now);
  if (n >= MAX_PER_WEEK)
    problems.push(`the lane filed ${n} issues in 7 days (cap ${MAX_PER_WEEK})`);
  return problems;
}
