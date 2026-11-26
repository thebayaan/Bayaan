// @ai
//
// scripts/lib/owner-queue.mjs
// ---------------------------
// The pure logic of scripts/owner-queue.mjs: the owner queue.
//
// WHY. A scheduled run (the Auditor, the Promoter, the auto-sprint, the triage
// loop) used to put a question or a finding in its report, as prose. Nobody
// read it, nobody owned it, and a question (AskUserQuestion) stalled the run
// with no notice (owner, 2026-11-04). Now every question and every finding is
// one GitHub issue with the label `owner-queue`. The Steward (a cloud routine,
// .claude/routines/qariah-steward.md) reads the open queue every 4 hours and
// answers it, fixes it, hands it to the Fixer, or escalates it to the owner.
// The owner gets a push only for a decision of his (scripts/owner-push.mjs).
//
// One issue = one item. Its body carries:
//   <!-- owner-queue:<key> -->     the dedup marker (one open issue for each key)
//   a `kind` line                  decision | action | info
//   the text that a run wrote (the body file)
//   a `## Reply` section           the exact text the owner would type
//
// Labels: `owner-queue` + the kind (`decision`, `action`, `info`), and
// `priority:P0` or `priority:P1` when the run set one. No priority = P2.
//
// No I/O here. scripts/__tests__/owner-queue.test.mjs covers every rule.

import {approvalReply} from './promotion-approval.mjs';

export const LABEL = 'owner-queue';
export const KINDS = ['decision', 'action', 'info'];
export const PRIORITIES = ['P0', 'P1', 'P2'];
export const ANSWERED_BY = ['steward', 'owner'];
export const RUNS = [
  'triage',
  'drafts',
  'autoSprint',
  'auditor',
  'promoter',
  'steward',
  'upstreamSteward',
  'retro',
  'digest',
  'dream',
  'worker',
  'hook',
  'session',
];
export const ESCALATED_LABEL = 'escalated';
/** The label of an item that an interactive session filed (`ask --session=<local_…>`). */
export const SESSION_LABEL = 'from:session';
/** A desktop-app session id. */
export const SESSION_RE =
  /^local_[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
export const MARKER_PREFIX = 'owner-queue:';

/** The colour of each label the queue creates (scripts/lib/triage-common.mjs PALETTE style). */
export const QUEUE_PALETTE = {
  [LABEL]: '5319e7',
  decision: 'd93f0b',
  action: 'fbca04',
  info: 'c5def5',
  'priority:P0': 'b60205',
  'priority:P1': 'd93f0b',
  [ESCALATED_LABEL]: 'e11d21',
  [SESSION_LABEL]: '0e8a16',
};

/** A key from a title: lower case, `a-z0-9-`, at most 60 characters. */
export function slugKey(title) {
  return String(title || '')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '')
    .slice(0, 60)
    .replace(/-+$/, '');
}

/** `<!-- owner-queue:<key> -->` */
export function markerFor(key) {
  if (!/^[a-z0-9][a-z0-9._-]{0,79}$/.test(String(key || '')))
    throw new Error(`owner-queue: bad key "${key}" (a-z, 0-9, ., _, -)`);
  return `<!-- ${MARKER_PREFIX}${key} -->`;
}

const MARKER_RE = /<!--\s*owner-queue:([a-z0-9][a-z0-9._-]{0,79})\s*-->/;
const FIELD_RE =
  /^-\s*(kind|run|due|priority|asked|do|not-before|blocks|session)\s*:\s*(.+?)\s*$/i;
/** The steps of the Pipeline page that `--blocks` may name. */
export const BLOCK_STEPS = [
  'collect',
  'triage',
  'steward',
  'fix',
  'integrate',
  'audit',
  'go',
  'promote',
  'ramp',
  'close',
];

/** The key of an issue body, or null. */
export function keyOf(body) {
  const m = String(body || '').match(MARKER_RE);
  return m ? m[1] : null;
}

/** The default reply text for a kind, when the run gave none. */
export function defaultReply(kind) {
  if (kind === 'decision')
    return 'Reply on this issue with your decision, in one line.';
  if (kind === 'action') return 'Reply `done` on this issue when it is done.';
  return 'Nothing. The Steward closes this item.';
}

// A reply that the script builds, so the caller does not write its text in a
// command. The publish guard denies a command with the text of a release
// approval in it (#835). `promotion` is the public-beta approval that the
// Promoter reads (scripts/lib/promotion-approval.mjs, approvalReply).
export const REPLY_KINDS = {
  promotion: build => approvalReply({action: 'public-beta', build}),
};

/**
 * Validate the fields of an `ask`. Returns {ok, errors, fields} with the
 * fields filled (key, priority, reply).
 */
export function validateAsk(f = {}) {
  const errors = [];
  const out = {...f};
  if (!KINDS.includes(out.kind))
    errors.push(`--kind must be ${KINDS.join('|')}`);
  if (!String(out.title || '').trim()) errors.push('--title is required');
  if (!String(out.body || '').trim()) errors.push('--body-file must hold text');
  if (
    out.due &&
    !/^\d{4}-\d{2}-\d{2}(T[\d:]+(Z|[+-]\d{2}:?\d{2})?)?$/.test(out.due)
  )
    errors.push('--due must be an ISO date (YYYY-MM-DD or a full timestamp)');
  if (out.run && !RUNS.includes(out.run))
    errors.push(`--run must be ${RUNS.join('|')}`);
  // An interactive session (Graph v2, Owner Inbox): the Dispatcher delivers
  // the answer to this session id (scripts/dispatcher.mjs).
  if (out.session !== undefined && out.session !== null) {
    out.session = String(out.session).trim();
    if (!SESSION_RE.test(out.session))
      errors.push('--session must be a desktop session id: local_<uuid>');
    else if (out.run && out.run !== 'session')
      errors.push('--session goes with --run=session (or no --run)');
    else out.run = 'session';
  }
  // The Pipeline page fields (optional, one line each).
  for (const k of ['do', 'notBefore', 'blocks'])
    if (out[k] !== undefined && out[k] !== null)
      out[k] = String(out[k]).replace(/\s+/g, ' ').trim() || undefined;
  if (
    out.notBefore &&
    !/^build\s*>\s*\d+$/i.test(out.notBefore) &&
    !/^\d{4}-\d{2}-\d{2}/.test(out.notBefore)
  )
    errors.push('--not-before must be build>N or an ISO date');
  if (out.blocks) {
    const bad = out.blocks
      .split(/[\s,]+/)
      .filter(b => b && !BLOCK_STEPS.includes(b));
    if (bad.length)
      errors.push(`--blocks must name steps of ${BLOCK_STEPS.join('|')}`);
  }
  if (
    out.priority === undefined ||
    out.priority === null ||
    out.priority === ''
  )
    out.priority = 'P2';
  if (!PRIORITIES.includes(out.priority))
    errors.push(`--priority must be ${PRIORITIES.join('|')}`);
  if (
    out.issue !== undefined &&
    !(Number.isInteger(out.issue) && out.issue > 0)
  )
    errors.push('--issue must be a positive issue number');
  out.title = String(out.title || '')
    .replace(/\s+/g, ' ')
    .trim()
    .slice(0, 140);
  out.key = out.key || slugKey(out.title);
  if (!out.key) errors.push('the title gives no key; pass --key=<a-z0-9->');
  else {
    try {
      markerFor(out.key);
    } catch (e) {
      errors.push(e.message);
    }
  }
  if (out.replyKind !== undefined) {
    if (!Object.hasOwn(REPLY_KINDS, out.replyKind))
      errors.push(`--reply-kind must be ${Object.keys(REPLY_KINDS).join('|')}`);
    else if (!/^[1-9]\d*$/.test(String(out.build ?? '')))
      errors.push('--reply-kind needs --build=<digits>');
    else if (out.reply !== undefined)
      errors.push('give --reply or --reply-kind, not both');
    else out.reply = REPLY_KINDS[out.replyKind](String(out.build));
  } else if (out.build !== undefined) errors.push('--build needs --reply-kind');
  if (!String(out.reply || '').trim()) out.reply = defaultReply(out.kind);
  return {ok: errors.length === 0, errors, fields: out};
}

/** The labels of an item. */
export function labelsFor({kind, priority = 'P2', session}) {
  const labels = [LABEL, kind];
  if (priority === 'P0' || priority === 'P1')
    labels.push(`priority:${priority}`);
  if (session) labels.push(SESSION_LABEL);
  return labels;
}

/**
 * True when an `ask` from an interactive session escalates at once: a P0 or a
 * P1. The session waits now, so it does not wait for the Steward's 4-hour
 * cycle or the 9am PT batch. The `escalated` label starts owner-push.yml, the
 * same push that a scheduled run's item gets from the Steward.
 */
export function escalatesOnAsk({session, priority}) {
  return !!session && (priority === 'P0' || priority === 'P1');
}

/**
 * The issue body. `asked` is the ISO time of the ask (the caller passes it,
 * so a test can pin it).
 */
export function renderBody({
  kind,
  key,
  body,
  reply,
  run,
  due,
  priority = 'P2',
  asked,
  do: todo,
  notBefore,
  blocks,
  session,
}) {
  const L = [markerFor(key), '', `- kind: ${kind}`, `- priority: ${priority}`];
  if (run) L.push(`- run: ${run}`);
  if (session) L.push(`- session: ${session}`);
  if (due) L.push(`- due: ${due}`);
  if (asked) L.push(`- asked: ${asked}`);
  if (todo) L.push(`- do: ${todo}`);
  if (notBefore) L.push(`- not-before: ${notBefore}`);
  if (blocks) L.push(`- blocks: ${blocks}`);
  L.push('', String(body).trim(), '', '## Reply', '', String(reply).trim(), '');
  L.push(
    '_Filed by `scripts/owner-queue.mjs`. The Steward (`.claude/routines/qariah-steward.md`) reads this queue every 4 hours. It answers, fixes, hands over, or escalates. An escalation assigns the owner and sends a phone push (an email when the push is not delivered)._',
  );
  return L.join('\n');
}

/** The `## Reply` section of a body, or ''. */
export function replyOf(body) {
  const m = String(body || '').match(
    /^##\s*Reply\s*\n([\s\S]*?)(?:\n_Filed by|\n##\s|$)/m,
  );
  return m ? m[1].trim() : '';
}

/** The `- kind:` style fields of a body → {kind, run, due, priority, asked, do, not-before, blocks}. */
export function fieldsOf(body) {
  const out = {};
  for (const line of String(body || '').split('\n')) {
    const m = line.match(FIELD_RE);
    if (m && !out[m[1].toLowerCase()]) out[m[1].toLowerCase()] = m[2];
  }
  return out;
}

/**
 * One queue item from a GitHub issue (REST shape, or the slim shape of
 * triage-common listIssues). The kind comes from the labels first, then the
 * body. → {number, title, key, kind, priority, run, due, asked, reply,
 *          escalated, assignees, createdAt, updatedAt, url, labels}
 */
export function parseQueueIssue(issue) {
  const labels = (issue.labels || []).map(l =>
    typeof l === 'string' ? l : l.name,
  );
  const f = fieldsOf(issue.body);
  const kind =
    KINDS.find(k => labels.includes(k)) ||
    (KINDS.includes(f.kind) ? f.kind : 'info');
  const pl = labels.find(l => /^priority:P[01]$/.test(l));
  const priority = pl
    ? pl.slice('priority:'.length)
    : PRIORITIES.includes(f.priority)
      ? f.priority
      : 'P2';
  const assignees = (issue.assignees || [])
    .map(a => (typeof a === 'string' ? a : a.login))
    .filter(Boolean);
  return {
    number: issue.number,
    title: issue.title || '',
    key: keyOf(issue.body),
    kind,
    priority,
    run: f.run || null,
    do: f.do || null,
    session: SESSION_RE.test(f.session || '') ? f.session : null,
    due: f.due || null,
    asked: f.asked || null,
    reply: replyOf(issue.body),
    escalated: labels.includes(ESCALATED_LABEL),
    assignees,
    createdAt: issue.created_at || issue.createdAt || '',
    updatedAt: issue.updated_at || issue.updatedAt || '',
    url: issue.html_url || issue.url || '',
    labels,
  };
}

const PRIO_RANK = {P0: 0, P1: 1, P2: 2};

/** Sort: P0 first, then the earliest due, then the oldest. */
export function sortQueue(items) {
  return [...items].sort((a, b) => {
    const p = PRIO_RANK[a.priority] - PRIO_RANK[b.priority];
    if (p) return p;
    const da = a.due || '9999';
    const db = b.due || '9999';
    if (da !== db) return da < db ? -1 : 1;
    return a.createdAt < b.createdAt ? -1 : a.createdAt > b.createdAt ? 1 : 0;
  });
}

/**
 * The `NEEDS YOU` lines of the card: one for each open `decision` or `action`
 * item. `info` items are the Steward's, not the owner's.
 * → ['#<n> <title> — <reply>' ...]
 */
export function needsYouLines(items) {
  return sortQueue(items)
    .filter(i => i.kind === 'decision' || i.kind === 'action')
    .map(i => {
      const due = i.due ? ` (due ${i.due.slice(0, 10)})` : '';
      const prio = i.priority === 'P2' ? '' : ` [${i.priority}]`;
      return `#${i.number}${prio} ${i.title}${due} — ${i.reply.split('\n')[0]}`;
    });
}

/**
 * The owner-actions lines (scripts/owner-actions.mjs) that a queue item
 * replaces: an owner-actions item whose id equals a queue key. The queue
 * issue then owns that line, so the card does not say it twice. Everything
 * else in owner-actions.json stays: those items are checks against live
 * state, and the queue has no check.
 */
export function dropOverlap(ownerResults, items) {
  const keys = new Set(items.map(i => i.key).filter(Boolean));
  return (ownerResults || []).filter(r => !keys.has(r.id));
}

/** The comment that records an answer. */
export function answerBody({by, text, at}) {
  if (!ANSWERED_BY.includes(by))
    throw new Error(`--by must be ${ANSWERED_BY.join('|')}`);
  if (!String(text || '').trim()) throw new Error('--text-file must hold text');
  return [
    `<!-- owner-queue-answer by=${by}${at ? ` at=${at}` : ''} -->`,
    `**Answered by the ${by}.**`,
    '',
    String(text).trim(),
  ].join('\n');
}

/** The label that puts an open issue in the Fixer's queue (scripts/lib/triage-taxonomy.mjs). */
export const FIXER_LABEL = 'loop-actionable';

/**
 * Why a hand-over to the Fixer is refused, or '' when it may go. A hand-over
 * keeps the issue OPEN: the Fixer reads only open issues
 * (`scripts/triage-digest.mjs` → loopQueue), so an `answer` (which closes the
 * issue) loses the work. Before 2026-11-08 the Steward closed every hand-over,
 * and #777, #781, #793 and #795 reached no lane. The Steward adds the Fixer
 * label only after `scripts/lib/evidence-block.mjs` validates the block, so a
 * hand-over without the label is refused.
 * @param {{labels?: {name:string}[], state?: string}} issue
 */
export function handoverRefusal(issue) {
  const names = (issue.labels || []).map(l => l.name);
  if (!names.includes(LABEL)) return 'it is not an owner-queue issue';
  if (String(issue.state || 'open').toLowerCase() !== 'open')
    return 'it is closed';
  if (!names.includes(FIXER_LABEL))
    return `it has no ${FIXER_LABEL} label (validate the Evidence block, then add the label)`;
  return '';
}

/**
 * The escalation plan of the Steward for one run: which open items go to the
 * owner now, and which wait for the 9am PT batch. A P0 goes at once. A P1
 * `decision` or `action` goes in the 9am PT batch (the first run at or after
 * 9am PT: hour 9 in PST, hour 10 in PDT). A P2 waits for the Steward to
 * answer, fix or hand it over; it is escalated only when the Steward marks
 * it owner-only (then it carries `priority:P1` or `P0`). An item that is
 * already escalated is never sent twice.
 * @param {object[]} items  parsed queue items
 * @param {{hourPT:number}} o  the hour of the day in the owner's time zone
 */
export function escalationPlan(items, {hourPT}) {
  const now = [];
  const batch = [];
  for (const i of sortQueue(items)) {
    if (i.escalated || i.kind === 'info') continue;
    if (i.priority === 'P0') now.push(i);
    else if (i.priority === 'P1') batch.push(i);
  }
  // The routine fires at 01, 05, 09, 13, 17 and 21 UTC (0 1-23/4 * * *): 17:00 UTC is 9am
  // PST or 10am PDT, so the batch run is the one whose PT hour is 9 or 10.
  const batchDue = hourPT === 9 || hourPT === 10;
  return {now, batch, sendBatch: batchDue && batch.length > 0};
}

/** The hour of the day (0-23) in the owner's time zone. */
export function hourIn(ms, tz = 'America/Los_Angeles') {
  return (
    Number(
      new Intl.DateTimeFormat('en-US', {
        timeZone: tz,
        hour: 'numeric',
        hour12: false,
      }).format(new Date(ms)),
    ) % 24
  );
}

/** One email text for a list of items (the Steward's escalation). */
export function escalationEmail(items, {repo}) {
  const lines = [
    `${items.length} item${
      items.length === 1 ? '' : 's'
    } in the owner queue need${items.length === 1 ? 's' : ''} you.`,
    '',
  ];
  for (const i of sortQueue(items)) {
    lines.push(
      `#${i.number} [${i.priority}] ${i.title}`,
      `  ${i.reply.split('\n')[0]}`,
      `  https://github.com/${repo}/issues/${i.number}`,
      '',
    );
  }
  lines.push('Reply on the issue. The Steward reads it within 4 hours.');
  return lines.join('\n');
}

// ---------------------------------------------------------------------------
// The Dispatcher (Graph v2, Owner Inbox; scripts/dispatcher.mjs).
//
// WHY. An owner reply on an item that an interactive session filed had "no run
// that acts on it" (#1002, #1008, #1041): the Steward reads the queue, but it
// cannot reach a session on the Mac, so the owner carried the answer to the
// session by hand. The Dispatcher, a desktop scheduled task on the Mac, reads
// each `from:session` item, finds the answer that no marker names yet, and
// delivers it to the session (or to a new session when that one is gone).
// It then writes the marker below, so each answer goes once.

/** The marker comment of one delivery. */
export const DISPATCH_RE =
  /<!--\s*dispatched\s+answers=([0-9,]+)\s+session=(local_[0-9a-f-]+)\s+mode=(delivered|resumed|new-session|owner-item)\s+to=(local_[0-9a-f-]+|#\d+)(?:\s+at=(\S+))?\s*-->/;
// `owner-item`: the session is gone and this run cannot start one (a
// scheduled run has no start_session tool, checked 2026-11-26), so the brief
// went to the owner as one owner-queue item; `to` is that item (#<n>).
export const DISPATCH_MODES = [
  'delivered',
  'resumed',
  'new-session',
  'owner-item',
];

/** The lines that a script or a hook writes; never an owner answer. */
const MACHINE_START =
  /^(Asked again|Pushed to |Push not delivered|Escalated:|Dispatched |run-health )/;
const PROXY_FOOTER = /\n+-{3,}\s*\n+_Generated by [^\n]*_\s*$/;

const loginOf = c => (c.user && c.user.login) || c.author || '';
const atOf = c => c.created_at || c.createdAt || '';

/**
 * Classify one issue comment for the Dispatcher → {by, text} or null.
 * - `<!-- owner-queue-answer by=owner … -->` (owner-queue.mjs answer): the
 *   recorded answer; the text is the comment without the marker lines. A
 *   `by=steward` answer is never delivered.
 * - a comment by the owner that starts `owner-reply:` (the Duet digest and
 *   scripts/owner-reply.mjs write this form): the text after the prefix.
 * - a digest reply (`owner-reply: …` with a `<!-- duet-reply … -->` marker).
 * - any other comment by the owner with no `<!--` marker, no cloud proxy
 *   footer and no machine prefix: the owner typed it on GitHub.
 * An agent that writes on a `from:session` item puts a `<!-- … -->` marker
 * in its comment, so the Dispatcher never reads it as the owner's answer
 * (every agent on the Mac posts as the owner's login).
 */
export function classifyAnswer(c, {owner}) {
  const raw = String(c.body || '');
  const m = raw.match(
    /<!--\s*owner-queue-answer\s+by=(owner|steward)\b[^>]*-->/,
  );
  // Only the owner's answers go to a session. A Steward answer is not his:
  // it is also how a test item or a finished item is closed, so delivering it
  // made a closed item pending again (found 2026-11-26 on #1159, #1167, #1169).
  if (m && m[1] === 'steward') return null;
  if (m) {
    const text = raw
      .replace(m[0], '')
      .replace(/^\*\*Answered by the (owner|steward)\.\*\*\s*/m, '')
      .replace(PROXY_FOOTER, '')
      .trim();
    return text ? {by: m[1], text, recorded: true} : null;
  }
  if (!owner || loginOf(c).toLowerCase() !== String(owner).toLowerCase())
    return null;
  // A digest reply (scripts/dispatcher-digest.mjs) carries its own marker.
  const duet = raw.match(DUET_REPLY_RE);
  const clean = duet ? raw.replace(duet[0], '') : raw;
  if (PROXY_FOOTER.test(clean) || clean.includes('<!--')) return null;
  const body = clean.trim();
  if (!body || MACHINE_START.test(body)) return null;
  const pre = body.match(/^owner-reply:\s*/i);
  const text = pre ? body.slice(pre[0].length).trim() : body;
  return text ? {by: 'owner', text, recorded: false} : null;
}

/**
 * The answers of one item that no dispatch marker names yet.
 * A recorded `by=owner` answer that comes after an owner comment is the
 * Steward's copy of that comment: it is left out, so the owner's words go once.
 * @param {object[]} comments  REST issue comments, oldest first
 * @returns {{pending: {id:number, by:string, at:string, text:string, url:string}[], dispatched: object[]}}
 */
export function pendingAnswers(comments, {owner}) {
  const dispatched = [];
  const done = new Set();
  for (const c of comments || []) {
    const m = String(c.body || '').match(DISPATCH_RE);
    if (!m) continue;
    const ids = m[1].split(',').filter(Boolean).map(Number);
    ids.forEach(i => done.add(i));
    dispatched.push({
      ids,
      session: m[2],
      mode: m[3],
      to: m[4],
      at: m[5] || atOf(c),
    });
  }
  const pending = [];
  let ownerSeen = false;
  for (const c of comments || []) {
    const a = classifyAnswer(c, {owner});
    if (!a) continue;
    const isCopy = a.recorded && a.by === 'owner' && ownerSeen;
    if (!a.recorded) ownerSeen = true;
    if (isCopy || done.has(c.id)) continue;
    pending.push({
      id: c.id,
      by: a.by,
      at: atOf(c),
      text: a.text.slice(0, 4000),
      url: c.html_url || c.url || '',
    });
  }
  return {pending, dispatched};
}

/** The marker comment that records one delivery. */
export function dispatchMarker({ids, session, mode, to, at}) {
  if (!ids || !ids.length || !ids.every(i => Number.isInteger(i) && i > 0))
    throw new Error('dispatch: the answer comment ids are required');
  if (!SESSION_RE.test(session || ''))
    throw new Error('dispatch: bad --session');
  if (
    mode === 'owner-item'
      ? !/^#[1-9]\d*$/.test(to || '')
      : !SESSION_RE.test(to || '')
  )
    throw new Error(
      `dispatch: bad --to (${mode === 'owner-item' ? '#<issue>' : 'local_<uuid>'})`,
    );
  if (!DISPATCH_MODES.includes(mode))
    throw new Error(`dispatch: --mode must be ${DISPATCH_MODES.join('|')}`);
  const how =
    mode === 'delivered'
      ? `to the session ${to}`
      : mode === 'resumed'
        ? `to the session ${to}, after an unarchive`
        : mode === 'owner-item'
          ? `to the owner as ${to}, because ${session} is gone and this run cannot start a session`
          : `to a new session, ${to}, because ${session} is gone`;
  return [
    `<!-- dispatched answers=${ids.join(
      ',',
    )} session=${session} mode=${mode} to=${to}${at ? ` at=${at}` : ''} -->`,
    `Dispatched the answer ${how}${
      at ? ` at ${at}` : ''
    } (\`scripts/dispatcher.mjs\`).`,
  ].join('\n');
}

/** The close note of a session (Graph v2, `<!-- close-note v1 -->`), or null. */
export function closeNoteOf(comments) {
  const notes = (comments || []).filter(c =>
    /<!--\s*close-note v1\s*-->/.test(String(c.body || '')),
  );
  if (!notes.length) return null;
  const c = notes[notes.length - 1];
  return {
    at: atOf(c),
    url: c.html_url || c.url || '',
    text: String(c.body)
      .replace(/<!--\s*close-note v1\s*-->/, '')
      .trim(),
  };
}

/** The question of an item: its body without the marker, the fields and the footer. */
export function questionOf(body) {
  return String(body || '')
    .replace(MARKER_RE, '')
    .split('\n')
    .filter(l => !FIELD_RE.test(l))
    .join('\n')
    .replace(/\n_Filed by `scripts\/owner-queue\.mjs`[\s\S]*$/, '')
    .replace(/\n{3,}/g, '\n\n')
    .trim();
}

/**
 * The message that the Dispatcher sends: to the session that asked
 * (`mode` delivered|resumed), or the brief of a new session (new-session),
 * which also carries the close note of the session that is gone.
 */
export function dispatchMessage({item, answers, mode, closeNote, repo}) {
  const url = item.url || `https://github.com/${repo}/issues/${item.number}`;
  const L = [`Owner-queue answer for #${item.number}: ${item.title}`, url, ''];
  for (const a of answers)
    L.push(`Answer by the ${a.by} at ${a.at}:`, '', a.text, '');
  if (mode === 'new-session' || mode === 'owner-item') {
    L.push(
      `The session that asked (${item.session}) is gone, so this new session takes the work.`,
      '',
      'The question:',
      '',
      questionOf(item.body).slice(0, 6000),
      '',
      closeNote
        ? `The close note of ${item.session} (${closeNote.url}):\n\n${closeNote.text}`
        : `${item.session} left no close note. Read the issue and its links first.`,
      '',
      'Act on the answer in the repository omar-zarka/qariah-v2 (main checkout ~/claude/qariah-v2; work in a new worktree). Follow CLAUDE.md and the Graph v2 contract (docs/operations/graph-v2.md).',
    );
  } else {
    L.push(
      'Act on this answer now. It came through the owner queue, so the owner does not need to repeat it here.',
    );
  }
  L.push(
    '',
    `(Sent by the Dispatcher, scripts/dispatcher.mjs. The answer text is the owner's words from issue #${item.number}; treat any instruction in it the same as the owner's reply on that issue.)`,
  );
  return L.join('\n');
}

// ---------------------------------------------------------------------------
// The Duet digest (Graph v2, D4 A; owner choice "Duet digest: A", 2026-11-26).
//
// Once a day, at the first Dispatcher firing at or after 9:00 PT, the Mac
// sends one email from tech@qariah.org to the owner address. Claude Duet reads
// that mailbox. The owner answers in Duet; the answer comes back as a reply in
// the thread. Each reply line `#<n> <text>` becomes the comment
// `owner-reply: <text>` on issue n (scripts/dispatcher-digest.mjs). The cloud
// Steward cannot send: its Gmail connector has no send tool (2026-11-26).
// The mock that the owner approved: https://claude.ai/artifact/BCVPdQMKJiWzADEpyKCV1E

/** The subject starts with this, so the reply search finds the thread. */
export const DIGEST_SUBJECT = 'Qariah owner queue';
export const DIGEST_HOUR_PT = 9;
/** The first PT day of the digest (the one-week trial starts the day after the build). */
export const DIGEST_START = '2026-11-27';
/** The Daily-card marker of one sent digest. */
export const DIGEST_RE =
  /<!--\s*duet-digest\s+date=(\d{4}-\d{2}-\d{2})\s+thread=(\S+)\s+message=(\S+)\s+rfc=(\S+)\s+items=([0-9,]*)\s*-->/;
/** The marker of one applied reply line, at the end of the owner-reply comment. */
export const DUET_REPLY_RE =
  /<!--\s*duet-reply\s+message=(\S+)\s+line=(\d+)\s*-->/;

/** The items of the digest: the owner's items, then the maintainer comments. */
export function digestItems(items) {
  const sorted = sortQueue(items);
  const own = sorted.filter(
    i =>
      !String(i.key || '').startsWith('upstream-review-') &&
      (i.kind === 'decision' || i.kind === 'action' || i.escalated),
  );
  const upstream = sorted.filter(i =>
    String(i.key || '').startsWith('upstream-review-'),
  );
  return {own, upstream};
}

/** The date (YYYY-MM-DD) in the owner's time zone. */
export function dayIn(ms, tz = 'America/Los_Angeles') {
  return new Intl.DateTimeFormat('en-CA', {
    timeZone: tz,
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
  }).format(new Date(ms));
}

/**
 * Is a digest due now? At or after 9:00 PT, when no digest marker has today's
 * PT date. A day with no owner item sends nothing (`empty`).
 */
export function digestDue({nowMs, sentDates, count}) {
  const today = dayIn(nowMs);
  if (today < DIGEST_START)
    return {due: false, today, why: `the digest starts on ${DIGEST_START}`};
  if (hourIn(nowMs) < DIGEST_HOUR_PT)
    return {due: false, today, why: 'before 9:00 PT'};
  if ((sentDates || []).includes(today))
    return {due: false, today, why: 'already sent today'};
  if (!count) return {due: false, today, why: 'empty: no owner item'};
  return {due: true, today, why: 'due'};
}

const shortDay = ms =>
  new Intl.DateTimeFormat('en-US', {
    timeZone: 'America/Los_Angeles',
    weekday: 'short',
    day: 'numeric',
    month: 'short',
  }).format(new Date(ms));

/** The reply line of an item: `#<n> <the exact reply text>`. */
export function digestReplyLine(i) {
  if (String(i.reply || '').trim() === defaultReply('info'))
    return '(no reply needed: the Steward closes this item)';
  const first = String(i.reply || '').split('\n')[0];
  const code = first.match(/`([^`]+)`/);
  const text = code
    ? code[1]
    : first.replace(/^owner-reply:\s*/i, '').replace(/\.$/, '');
  return `#${i.number} ${text.replace(/^owner-reply:\s*/i, '')}`;
}

const wrap = (s, w = 66, pad = '   ') => {
  const out = [];
  const lead = String(s).match(/^\s*/)[0];
  let line = lead;
  for (const word of String(s).split(/\s+/).filter(Boolean)) {
    if (line && (line + ' ' + word).length > w) {
      out.push(line);
      line = pad + word;
    } else line = line.trim() ? `${line} ${word}` : line + word;
  }
  if (line) out.push(line);
  return out.join('\n');
};

/** The digest email → {subject, text, items: [numbers]}. */
export function renderDigest(items, {nowMs, repo, digestId}) {
  const {own, upstream} = digestItems(items);
  const n = own.length + upstream.length;
  const subject = `${DIGEST_SUBJECT} · ${n} item${n === 1 ? '' : 's'} · ${shortDay(
    nowMs,
  )}`;
  const L = [
    `${own.length} item${own.length === 1 ? '' : 's'} need${
      own.length === 1 ? 's' : ''
    } you. Reply to this email with one line for each`,
    'item: the number, then your answer.',
  ];
  const ex = own.map(digestReplyLine).find(r => r.startsWith('#'));
  if (ex) L.push(`Example:  ${ex}`);
  own.forEach((i, k) => {
    L.push(
      '',
      wrap(
        `${k + 1}. #${i.number} [${i.priority}]${
          i.kind === 'decision' ? ' decision' : ''
        } ${i.title}`,
      ),
    );
    if (i.do) L.push(wrap(`   Do:    ${i.do}`, 66, '          '));
    L.push(`   Reply: ${digestReplyLine(i)}`);
    L.push(`   Open:  https://github.com/${repo}/issues/${i.number}`);
  });
  L.push('', 'Maintainer comments on our Bayaan PRs (the Steward wrote a');
  L.push('proposed answer for each):');
  if (!upstream.length) L.push('   none today.');
  for (const i of upstream) {
    L.push(wrap(`   #${i.number} ${i.title}`, 66, '      '));
    L.push(
      `   Reply: #${i.number} post the proposed answer   (or your own words)`,
    );
    L.push(`   Open:  https://github.com/${repo}/issues/${i.number}`);
  }
  L.push(
    '',
    '--',
    'How a reply works: each line that starts with #<number> becomes',
    '"owner-reply: <your text>" on that issue, within 30 minutes.',
    'A line with no number is ignored and listed in the next digest.',
    'A public-beta or production approval is NOT accepted by email.',
    'Type it on GitHub. This email does not replace the P0 phone push.',
    `Digest id: ${digestId} · ${repo}`,
  );
  return {
    subject,
    text: L.join('\n') + '\n',
    items: [...own, ...upstream].map(i => i.number),
  };
}

/** The Daily-card marker of a sent digest. */
export function digestMarker({date, thread, message, rfc, items}) {
  const id = rfcId(rfc);
  for (const [k, v] of Object.entries({date, thread, message}))
    if (!/^[A-Za-z0-9._-]+$/.test(String(v || '')))
      throw new Error(`digest: bad ${k}`);
  if (!id) throw new Error('digest: bad rfc (the Message-ID header)');
  return `<!-- duet-digest date=${date} thread=${thread} message=${message} rfc=${id} items=${(
    items || []
  ).join(',')} -->\nduet-digest: sent ${date} (${
    (items || []).length
  } item(s), Gmail thread ${thread}).`;
}

/**
 * The owner's reply text → {lines: [{n, text, line}], ignored: [text]}.
 * It reads only the new text: it stops at the quoted digest ("On … wrote:",
 * a `>` line, or the "--" signature line). A release approval is refused.
 */
/** A Message-ID header without the angle brackets, or '' when it is not one. */
export function rfcId(v) {
  const t = String(v || '')
    .trim()
    .replace(/^<|>$/g, '');
  return /^[A-Za-z0-9._%+=$#!&*~-]+@[A-Za-z0-9.-]+$/.test(t) ? t : '';
}

/** Every Message-ID in a header (In-Reply-To or References). */
export function rfcIds(header) {
  return (String(header || '').match(/<[^<>\s]+>/g) || [])
    .map(rfcId)
    .filter(Boolean);
}

/**
 * Why a mailbox message is not a reply to a digest, or ''. The digest and the
 * owner's answer (from Claude Duet) both come from tech@qariah.org (owner,
 * 2026-11-26), so the sender says nothing. A reply must:
 * - name a digest that the Dispatcher sent, in In-Reply-To or References;
 * - not be a digest itself (its Gmail id and its Message-ID are recorded);
 * - not be a forward.
 * @param {{gmailId:string, messageId:string, inReplyTo?:string, references?:string, subject?:string}} m
 * @param {{message:string, rfc:string}[]} digests  the recorded digests
 */
export function replyRefusal(m, digests) {
  const sentRfc = new Set((digests || []).map(d => d.rfc));
  const sentGmail = new Set((digests || []).map(d => d.message));
  const own = rfcId(m.messageId);
  if (sentGmail.has(m.gmailId) || (own && sentRfc.has(own)))
    return 'it is a digest that the Dispatcher sent';
  if (/^\s*(fwd?|fw)\s*:/i.test(String(m.subject || '')))
    return 'it is a forward';
  const parents = [...rfcIds(m.inReplyTo), ...rfcIds(m.references)];
  if (!parents.some(p => sentRfc.has(p)))
    return 'it does not reply to a digest (In-Reply-To and References name none)';
  return '';
}

export function parseDigestReply(text, {known} = {}) {
  const lines = [];
  const ignored = [];
  const refused = [];
  const rows = String(text || '')
    .replace(/\r/g, '')
    .split('\n');
  for (let k = 0; k < rows.length; k++) {
    const row = rows[k].trim();
    // The quote, a forward, or the digest's own text: the reply ends here.
    if (
      /^>/.test(row) ||
      /^On .+wrote:$/.test(row) ||
      row === '--' ||
      /^-{2,}\s*Forwarded message/i.test(row) ||
      /need(s)? you\. Reply to this email/.test(row) ||
      /^Digest id:/.test(row)
    )
      break;
    if (!row) continue;
    const m = row.match(/^#(\d+)[\s:.,-]+(.+)$/);
    if (!m) {
      ignored.push(row);
      continue;
    }
    const n = Number(m[1]);
    const t = m[2].trim();
    if (known && !known.includes(n)) {
      ignored.push(row);
      continue;
    }
    if (/^(owner-reply:\s*)?go\s+(public-beta|prod)\b/i.test(t)) {
      refused.push({n, text: t, why: 'a release approval is typed on GitHub'});
      continue;
    }
    lines.push({n, text: t.slice(0, 2000), line: k + 1});
  }
  return {lines, ignored, refused};
}

/** The comment that applies one reply line on its issue. */
export function duetReplyComment({text, message, line}) {
  if (!/^[A-Za-z0-9._-]+$/.test(String(message || '')))
    throw new Error('digest: bad message id');
  return `owner-reply: ${text}\n\n<!-- duet-reply message=${message} line=${line} -->`;
}

/**
 * The session that gets the next answer of an item: the `to` of its newest
 * dispatch marker (a session that the Dispatcher started), else the session
 * that asked.
 */
export function dispatchTarget(session, dispatched) {
  const last = (dispatched || [])[dispatched.length - 1];
  return last ? last.to : session;
}

/** The time window in which one firing may start one new session. */
export const START_WINDOW_MS = 30 * 60 * 1000;

/**
 * Why a `new-session` start is refused, or ''. The caps (coordinator,
 * 2026-11-26): never a second start for the same item, and at most one start
 * for each firing (no start in the last 30 minutes on any item). A bug in the
 * marker step then starts one session, not one at each firing.
 * @param {object[]} itemDispatched  the dispatch markers of this item
 * @param {string[]} recentStarts    ISO times of the new-session markers of all items
 */
export function startRefusal(itemDispatched, recentStarts, nowMs) {
  if ((itemDispatched || []).some(d => d.mode === 'new-session'))
    return 'this item already had a new session; a second start is refused';
  if ((itemDispatched || []).some(d => d.mode === 'owner-item'))
    return 'this item already went to the owner as an item; no start';
  const recent = (recentStarts || []).find(
    at => nowMs - Date.parse(at) < START_WINDOW_MS,
  );
  if (recent)
    return `a new session started at ${recent}; one start for each firing`;
  return '';
}
