#!/usr/bin/env node
// @ai
//
// scripts/work-lib.mjs
// --------------------
// The shared parts of Graph v2 Gates 1 and 2 (docs/operations/graph-v2.md):
// the `### Work order` block, the `### Verification` block, the close note,
// and the `records` path rule.
//
// Readers:
//   scripts/work-start.mjs, scripts/work-close.mjs, scripts/pr-contract.mjs,
//   .claude/hooks/qariah-work-order.mjs (the edit hook), and the W5 digest.
//
// ONE RECORDS RULE. The edit hook allows a records path with no work order, and
// pr-contract lets a `Work order: records` PR change records paths only. Both
// call isRecordsPath() below, so the two rules cannot drift apart.
//
// Pure functions only, except the small file helpers at the end. No GitHub calls.

import {existsSync, readFileSync} from 'node:fs';
import {join} from 'node:path';

export const WORK_ORDER_LABEL = 'work-order';
export const WORK_ORDER_FILE = '.claude/.work-order';
export const SIZES = ['records', 'S', 'M', 'L'];
export const UPSTREAM_VERDICTS = [
  'upstream-first',
  'qariah-only',
  'not-applicable',
];
export const DEVICES = [
  'none',
  'pixel3',
  'a10s',
  'iphone',
  'android-emulator',
  'ios-sim',
];
export const LANES = ['session', 'train'];
export const OUTCOMES = ['DONE', 'PARTIAL', 'BLOCKED', 'FAILED'];
export const CLOSE_NOTE_MARKER = '<!-- close-note v1 -->';

// The keys of the `### Work order` block, in the order of the contract.
export const WORK_ORDER_KEYS = [
  'size',
  'holder',
  'branch',
  'worktree',
  'files',
  'devices',
  'upstream',
  'scope',
];

// ---------------------------------------------------------------------------
// The records rule: "docs, records and ledgers only" (graph-v2.md, Gate 1).
//
// A records path is one of:
//   - a file under docs/ or planning/, except a file that a script or the app reads
//     as configuration (*.json, and code files). The .ndjson ledgers are records.
//   - a ledger or record at the top level: TECH_DEBT.md, TECH_DEBT_ARCHIVE.md,
//     DIVERGENCE_LEDGER.md, HANDOFF.md.
// CLAUDE.md is NOT a records path: it holds the rules that agents obey.
// docs/operations/auto-sprint-policy.json is NOT a records path: scripts read it.
export const RECORDS_TOP_FILES = [
  'TECH_DEBT.md',
  'TECH_DEBT_ARCHIVE.md',
  'DIVERGENCE_LEDGER.md',
  'HANDOFF.md',
];
export const RECORDS_DIRS = ['docs/', 'planning/'];
const NOT_RECORDS_EXT =
  /\.(json|jsonc|js|cjs|mjs|ts|tsx|jsx|sh|py|rb|swift|kt|java|ya?ml|toml|plist)$/i;

/** True when `rel` (a path relative to the repository top, with /) is a records path. */
export function isRecordsPath(rel) {
  const p = String(rel || '')
    .replace(/\\/g, '/')
    .replace(/^\.\//, '');
  if (!p || p.split('/').includes('..')) return false;
  if (RECORDS_TOP_FILES.includes(p)) return true;
  if (!RECORDS_DIRS.some(d => p.startsWith(d))) return false;
  return !NOT_RECORDS_EXT.test(p);
}

// ---------------------------------------------------------------------------
// Block parsing. A block starts at a `### <Name>` heading and ends at the next
// heading or at the end of a fenced code block that opened inside it. A line is
// `key: value` (an optional `- ` bullet in front is allowed). Keys are lower case.

function blockLines(text, heading) {
  const src = String(text || '').replace(/\r\n/g, '\n');
  const re = new RegExp(`^#{2,4}\\s+${heading}\\s*$`, 'im');
  const m = re.exec(src);
  if (!m) return null;
  const lines = src.slice(m.index + m[0].length).split('\n');
  const out = [];
  let inFence = false;
  for (const line of lines) {
    if (/^\s*```/.test(line)) {
      if (inFence) break; // the fence that held the block closed
      inFence = true;
      continue;
    }
    if (!inFence && /^#{1,6}\s/.test(line)) break;
    out.push(line);
  }
  return out;
}

function keyValues(lines, {lowerKeys = true} = {}) {
  const fields = {};
  for (const line of lines || []) {
    const m =
      /^\s*(?:[-*]\s+)?([A-Za-z][A-Za-z0-9 /_-]*?)\s*:\s*(.*?)\s*$/.exec(line);
    if (!m) continue;
    const k = lowerKeys ? m[1].trim().toLowerCase() : m[1].trim();
    if (!(k in fields)) fields[k] = m[2];
  }
  return fields;
}

/** The `### Work order` block as {size, holder, …}, or null when the text has none. */
export function parseWorkOrderBlock(text) {
  const lines = blockLines(text, 'Work order');
  return lines ? keyValues(lines) : null;
}

/** {ok, errors, fields}: the block has every key, and each value has its form. */
export function validateWorkOrder(fields) {
  const errors = [];
  if (!fields) return {ok: false, errors: ['no ### Work order block'], fields};
  for (const k of WORK_ORDER_KEYS) {
    if (!fields[k]) errors.push(`the work order has no "${k}:" line`);
  }
  if (fields.size && !SIZES.includes(fields.size))
    errors.push(`size "${fields.size}" is not one of ${SIZES.join(' | ')}`);
  if (fields.size === 'records')
    errors.push('a records change has no work order issue');
  if (fields.holder && !/^(local_[\w-]+|[a-z][\w-]*)$/i.test(fields.holder))
    errors.push(
      `holder "${fields.holder}" is not a session id (local_…) or a task name`,
    );
  if (fields.devices) {
    const bad = splitList(fields.devices).filter(d => !DEVICES.includes(d));
    if (bad.length)
      errors.push(
        `devices has unknown names: ${bad.join(', ')} (use ${DEVICES.join(
          ', ',
        )})`,
      );
  }
  if (fields.upstream) {
    const v = fields.upstream.split(/\s+[—-]\s+/)[0].trim();
    if (!UPSTREAM_VERDICTS.includes(v))
      errors.push(
        `upstream "${v}" is not one of ${UPSTREAM_VERDICTS.join(' | ')}`,
      );
  }
  return {ok: errors.length === 0, errors, fields};
}

/** The text of a `### Work order` block, ready to put in an issue body. */
export function renderWorkOrderBlock(f) {
  return [
    '### Work order',
    '',
    '```',
    ...WORK_ORDER_KEYS.map(k => `${k}: ${f[k] ?? ''}`),
    '```',
  ].join('\n');
}

/** Replace the `### Work order` block of `body`, or add it at the end. */
export function upsertWorkOrderBlock(body, f) {
  const src = String(body || '').replace(/\r\n/g, '\n');
  const block = renderWorkOrderBlock(f);
  const m = /^#{2,4}\s+Work order\s*$/im.exec(src);
  if (!m) return `${src.trimEnd()}\n\n${block}\n`;
  const rest = src.slice(m.index + m[0].length);
  // The old block ends after its closing fence, or at the next heading.
  let end = rest.length;
  const fence = /^\s*```[^\n]*\n[\s\S]*?^\s*```\s*$/m.exec(rest);
  const next = /^#{1,6}\s/m.exec(rest);
  if (fence && (!next || fence.index < next.index))
    end = fence.index + fence[0].length;
  else if (next) end = next.index;
  return `${src.slice(0, m.index)}${block}${rest.slice(end)}`.replace(
    /\n{3,}/g,
    '\n\n',
  );
}

export function splitList(s) {
  return String(s || '')
    .split(/[,;]/)
    .map(x => x.trim())
    .filter(Boolean);
}

// ---------------------------------------------------------------------------
// The `### Verification` block of a PR body (graph-v2.md, Gate 2).

export const VERIFICATION_KEYS = [
  'work order',
  'size',
  'upstream',
  'tier 0/1',
  'device cases',
  'owner cases',
  'lane',
];

/** The `### Verification` block as {'work order', size, …}, or null. */
export function parseVerificationBlock(text) {
  const lines = blockLines(text, 'Verification');
  if (!lines) return null;
  // Drop HTML comments (the PR template explains each line in one).
  const clean = lines
    .join('\n')
    .replace(/<!--[\s\S]*?-->/g, '')
    .split('\n');
  return keyValues(clean);
}

/**
 * The `Device cases:` line as [{id, device, status, reason}].
 * Form: `<case id> <device> PASS | FAIL | NOT RUN — <reason>; …`, or `none`.
 */
export function parseDeviceCases(value) {
  const v = String(value || '').trim();
  if (!v || /^none\b/i.test(v)) return [];
  return v
    .split(';')
    .map(x => x.trim())
    .filter(Boolean)
    .map(item => {
      const m =
        /^([A-Z][A-Z0-9]*-\d+)\s+(\S+)\s+(PASS|FAIL|NOT RUN|KNOWN)\b\s*(?:[—-]\s*(.*))?$/i.exec(
          item,
        );
      if (!m) return {raw: item, bad: true};
      return {
        id: m[1].toUpperCase(),
        device: m[2],
        status: m[3].toUpperCase(),
        reason: (m[4] || '').trim(),
      };
    });
}

// ---------------------------------------------------------------------------
// The close note (graph-v2.md, "The close note"). Other streams read it: keep the
// format exactly. A field with more than one line (went-wrong, owner-interventions)
// puts its extra lines under the key line, each indented by two spaces.

/** The comment body of a close note. */
export function renderCloseNote({
  outcome,
  prs = [],
  wentWrong = [],
  interventions = {count: 0, why: []},
  lesson = 'none',
}) {
  if (!OUTCOMES.includes(outcome))
    throw new Error(
      `outcome "${outcome}" is not one of ${OUTCOMES.join(' | ')}`,
    );
  const ww = [].concat(wentWrong).filter(Boolean);
  if (ww.length > 3) throw new Error('went-wrong takes at most three lines');
  const why = [].concat(interventions.why || []).filter(Boolean);
  const count = Number(interventions.count) || 0;
  if (count > 0 && why.length === 0)
    throw new Error('owner-interventions needs one line of why for each count');
  const prsText = prs.length
    ? prs.map(p => `#${String(p).replace(/^#/, '')}`).join(', ')
    : 'none';
  const lines = [
    CLOSE_NOTE_MARKER,
    `outcome: ${outcome}`,
    `prs: ${prsText}`,
    `went-wrong: ${ww[0] || 'none'}`,
    ...ww.slice(1).map(l => `  ${l}`),
    `owner-interventions: ${count} — ${why[0] || 'none'}`,
    ...why.slice(1).map(l => `  ${l}`),
    `lesson: ${String(lesson || 'none').split('\n')[0]}`,
  ];
  return lines.join('\n') + '\n';
}

/** Parse a close note comment. Null when the text has no close-note marker. */
export function parseCloseNote(text) {
  const src = String(text || '').replace(/\r\n/g, '\n');
  const at = src.indexOf(CLOSE_NOTE_MARKER);
  if (at < 0) return null;
  const lines = src.slice(at + CLOSE_NOTE_MARKER.length).split('\n');
  const raw = {};
  let key = null;
  for (const line of lines) {
    const m = /^([a-z-]+):\s?(.*)$/.exec(line);
    if (m) {
      key = m[1];
      raw[key] = [m[2].trim()];
    } else if (key && /^ {2}\S/.test(line)) {
      raw[key].push(line.trim());
    } else if (line.trim() === '' && key) {
      key = null;
    }
  }
  const one = k => (raw[k] ? raw[k][0] : undefined);
  const iv = /^(\d+)\s*[—-]\s*(.*)$/.exec(one('owner-interventions') || '');
  const none = l => l.filter(x => x && x.toLowerCase() !== 'none');
  return {
    outcome: one('outcome'),
    prs: (one('prs') || '')
      .split(',')
      .map(x => x.trim().replace(/^#/, ''))
      .filter(x => /^\d+$/.test(x))
      .map(Number),
    wentWrong: none(raw['went-wrong'] || []),
    ownerInterventions: {
      count: iv ? Number(iv[1]) : 0,
      why: none([
        iv ? iv[2] : '',
        ...(raw['owner-interventions'] || []).slice(1),
      ]),
    },
    lesson: one('lesson') && one('lesson') !== 'none' ? one('lesson') : null,
  };
}

// ---------------------------------------------------------------------------
// The work-order file of a worktree.

/** The work order number of the worktree at `top`, or null. */
export function readWorkOrderFile(top) {
  const f = join(top, WORK_ORDER_FILE);
  if (!existsSync(f)) return null;
  const m = /^\s*#?(\d+)\s*$/.exec(readFileSync(f, 'utf8'));
  return m ? Number(m[1]) : null;
}
