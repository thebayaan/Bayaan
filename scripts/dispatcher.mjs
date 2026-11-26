#!/usr/bin/env node
// @ai
//
// scripts/dispatcher.mjs — carry the owner's answer back to the session that asked.
// ---------------------------------------------------------------------------
// Graph v2, Owner Inbox (docs/operations/graph-v2.md). An interactive session
// asks through the owner queue with `owner-queue.mjs ask --session=<local_…>`.
// When the owner (or the Steward) answers that item, the Dispatcher delivers
// the answer to that session. When the session is archived, it unarchives it
// and delivers. When the session is gone, it starts a new session with the
// item, the answer and the close note of the session that asked.
//
// The delivery itself needs the desktop app's session tools (get_session,
// unarchive_session, send_message, start_session). Only a session in the app
// has them, so the scheduled task `qariah-dispatcher`
// (.claude/scheduled-tasks/qariah-dispatcher/SKILL.md) does the delivery, and
// this script does the reads and the marker:
//
//   node scripts/dispatcher.mjs pending [--json] [--days=14]
//   node scripts/dispatcher.mjs message <n> --mode=delivered|resumed|new-session|owner-item
//   node scripts/dispatcher.mjs mark <n> --mode=delivered|resumed|new-session|owner-item --to=<local_… | #issue> [--dry-run]
//
// `pending` lists each `from:session` item (open, or closed in the last
// --days) with an answer that no `<!-- dispatched … -->` marker names. `message`
// prints the text to send (for new-session: the brief, with the close note).
// `pending` gives each item's `target`: the session that asked, or the session
// that the Dispatcher started for it before. `message --mode=new-session`
// refuses (exit 3) a second start for an item, and a second start in one
// firing (any start in the last 30 minutes). `mark` writes the marker comment, after the delivery, so a second firing
// does not deliver the same answer again (idempotent). The rules and the tests:
// scripts/lib/owner-queue.mjs and scripts/__tests__/dispatcher.test.mjs.
//
// REST only (scripts/lib/triage-common.mjs). Shadow mode refuses `mark`.
// Exit 0 = done, 1 = GitHub error or refusal, 2 = usage error.

import {
  GH_REPO,
  commentOnIssue,
  getIssue,
  ghApi,
  isShadowRun,
  listIssues,
} from './lib/triage-common.mjs';
import {
  DISPATCH_MODES,
  SESSION_LABEL,
  closeNoteOf,
  dispatchMarker,
  dispatchMessage,
  dispatchTarget,
  parseQueueIssue,
  pendingAnswers,
  startRefusal,
} from './lib/owner-queue.mjs';
import {ownerOf} from './lib/owner-replies.mjs';

const argv = process.argv.slice(2);
const flags = Object.fromEntries(
  argv
    .filter(a => a.startsWith('--'))
    .map(a => {
      const m = a.match(/^--([^=]+)(?:=(.*))?$/);
      return [m[1], m[2] ?? true];
    }),
);
const [cmd, num] = argv.filter(a => !a.startsWith('--'));
const str = k => (typeof flags[k] === 'string' ? flags[k] : undefined);

function usage(msg) {
  if (msg) console.error(`❌ ${msg}`);
  console.error(
    [
      'usage:',
      '  dispatcher.mjs pending [--json] [--days=14]',
      '  dispatcher.mjs message <n> --mode=delivered|resumed|new-session',
      '  dispatcher.mjs mark <n> --mode=delivered|resumed|new-session --to=<local_…> [--dry-run]',
    ].join('\n'),
  );
  process.exit(2);
}

const owner = ownerOf(GH_REPO);

function comments(n) {
  const out = [];
  for (let page = 1; page <= 10; page++) {
    const rows = ghApi(
      `repos/${GH_REPO}/issues/${n}/comments?per_page=100&page=${page}`,
    );
    out.push(...rows);
    if (rows.length < 100) break;
  }
  return out;
}

/** One item with its pending answers → {item, pending, dispatched}. */
function readItem(issue) {
  const item = {...parseQueueIssue(issue), body: issue.body || ''};
  const {pending, dispatched} = pendingAnswers(comments(issue.number), {owner});
  return {item, pending, dispatched};
}

function issueNumber() {
  const n = Number(num);
  if (!Number.isInteger(n) || n <= 0) usage(`${cmd} needs an issue number`);
  return n;
}

function readOne(n) {
  const issue = getIssue(n);
  const names = (issue.labels || []).map(l =>
    typeof l === 'string' ? l : l.name,
  );
  if (!names.includes(SESSION_LABEL))
    usage(`#${n} has no ${SESSION_LABEL} label`);
  const r = readItem(issue);
  if (!r.item.session) usage(`#${n} has no "- session: local_…" line`);
  return r;
}

/** The newest close note of the session: on its work-order issue (W3, `holder:`). */
function closeNoteFor(session) {
  let orders = [];
  try {
    orders = listIssues({state: 'all', labels: 'work-order', limit: 300});
  } catch {
    return null;
  }
  const mine = orders.filter(i =>
    new RegExp(`^holder:\\s*${session}\\s*$`, 'm').test(i.body || ''),
  );
  let best = null;
  for (const o of mine) {
    const note = closeNoteOf(comments(o.number));
    if (note && (!best || note.at > best.at)) best = {...note, order: o.number};
  }
  return best;
}

/** The times of the new-session markers on every `from:session` item of the last hour. */
function recentStarts() {
  const since = new Date(Date.now() - 3600000).toISOString();
  const out = [];
  for (const issue of listIssues({state: 'all', labels: SESSION_LABEL, since}))
    for (const d of readItem(issue).dispatched)
      if (d.mode === 'new-session') out.push(d.at);
  return out;
}

function listPending() {
  const days = Number(str('days') || 14);
  const since = new Date(Date.now() - days * 86400000).toISOString();
  // An answer updates the issue, so `since` keeps every item with a new answer.
  const issues = listIssues({state: 'all', labels: SESSION_LABEL, since});
  const out = [];
  for (const issue of issues) {
    const r = readItem(issue);
    if (!r.item.session || !r.pending.length) continue;
    out.push({
      number: r.item.number,
      title: r.item.title,
      url: r.item.url,
      session: r.item.session,
      target: dispatchTarget(r.item.session, r.dispatched),
      answers: r.pending,
      ids: r.pending.map(a => a.id).join(','),
    });
  }
  if (flags.json) {
    console.log(JSON.stringify(out, null, 2));
    return;
  }
  if (!out.length) {
    console.log('dispatcher: nothing to deliver');
    return;
  }
  for (const p of out)
    console.log(
      `#${p.number} → ${p.session}: ${p.answers.length} answer(s), ids ${p.ids} · ${p.title}`,
    );
}

function message() {
  const mode = str('mode');
  if (!DISPATCH_MODES.includes(mode))
    usage(`--mode must be ${DISPATCH_MODES.join('|')}`);
  const r = readOne(issueNumber());
  if (!r.pending.length) {
    console.error(`dispatcher: #${r.item.number} has no answer to deliver`);
    process.exit(1);
  }
  if (mode === 'new-session' || mode === 'owner-item') {
    const why = startRefusal(
      r.dispatched,
      mode === 'new-session' ? recentStarts() : [],
      Date.now(),
    );
    if (why) {
      console.error(
        `dispatcher: REFUSED new-session for #${r.item.number}: ${why}`,
      );
      process.exit(3);
    }
  }
  const closeNote =
    mode === 'new-session' || mode === 'owner-item'
      ? closeNoteFor(r.item.session)
      : null;
  console.log(
    dispatchMessage({
      item: r.item,
      answers: r.pending,
      mode,
      closeNote,
      repo: GH_REPO,
    }),
  );
}

function mark() {
  const mode = str('mode');
  const to = str('to');
  const r = readOne(issueNumber());
  if (!r.pending.length) {
    console.log(
      `dispatcher: #${r.item.number} has no answer to mark (already dispatched)`,
    );
    return;
  }
  let body;
  try {
    body = dispatchMarker({
      ids: r.pending.map(a => a.id),
      session: r.item.session,
      mode,
      to,
      at: new Date().toISOString().replace(/\.\d{3}Z$/, 'Z'),
    });
  } catch (e) {
    usage(e.message);
  }
  if (flags['dry-run']) {
    console.log(`· DRY RUN — would comment on #${r.item.number}:\n${body}`);
    return;
  }
  if (isShadowRun())
    throw new Error(`SHADOW: refused to mark #${r.item.number}`);
  commentOnIssue(r.item.number, body);
  console.log(`✓ marked #${r.item.number}: ${mode} to ${to}`);
}

try {
  if (cmd === 'pending') listPending();
  else if (cmd === 'message') message();
  else if (cmd === 'mark') mark();
  else usage();
} catch (e) {
  console.error(
    `dispatcher: GitHub did not answer (${
      String(e.message).split('\n')[0]
    }); stop, the next firing tries again`,
  );
  process.exit(1);
}
