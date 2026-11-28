#!/usr/bin/env node
// @ai
//
// scripts/dispatcher-digest.mjs — the daily Duet digest of the owner queue (Graph v2, D4 A).
// ---------------------------------------------------------------------------
// Owner choice 2026-11-26: "Duet digest: A" — the Mac sends the digest. The
// Dispatcher task (.claude/scheduled-tasks/qariah-dispatcher/SKILL.md) runs
// this script, and sends and reads the email with the google-qariah connector
// (tech@qariah.org). Claude Duet reads the owner's mailbox; the owner answers
// in Duet, and the answer comes back as a reply in the digest thread.
//
//   node scripts/dispatcher-digest.mjs render [--json] [--force]
//   node scripts/dispatcher-digest.mjs record --thread=<id> --message=<id> --rfc-id=<Message-ID> --items=<n,n> [--dry-run]
//   node scripts/dispatcher-digest.mjs threads [--days=7] [--json]
//   node scripts/dispatcher-digest.mjs apply --message=<id> --message-id=<Message-ID> --in-reply-to=<header> \
//        [--references=<header>] --subject=<text> --from=<address> --text-file=<path> [--dry-run]
//   node scripts/dispatcher-digest.mjs owner-address --print
//
// `render` says whether a digest is due (the first firing at or after 9:00 PT,
// once a PT day, and only with an owner item) and prints the subject, the text
// and the address. `record` writes the marker `<!-- duet-digest … -->` on the
// Daily card after the send, so the day gets one digest. `threads` lists the
// digest threads of the last days, where the replies are. `apply` posts each
// reply line `#<n> <text>` as `owner-reply: <text>` on issue n, once (a
// `<!-- duet-reply message=… line=… -->` marker), after it checks that the
// reply is from the owner address, that it replies to a recorded digest (its
// In-Reply-To or References names the digest's Message-ID), and that it is
// not a digest or a forward: the digest and the answer from Claude Duet both
// come from tech@qariah.org (replyRefusal). A release approval is refused.
//
// The owner address is a secret: QARIAH_OWNER_EMAIL in the environment, else
// in <main checkout>/.env.local (not committed). It is printed only with
// `owner-address --print`, for the send. Rules and tests:
// scripts/lib/owner-queue.mjs, scripts/__tests__/dispatcher.test.mjs.
// Exit 0 = done, 1 = GitHub error or refusal, 2 = usage error.

import {execFileSync} from 'node:child_process';
import {existsSync, readFileSync} from 'node:fs';
import {dirname, join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {
  GH_REPO,
  commentOnIssue,
  ghApi,
  isShadowRun,
  listIssues,
} from './lib/triage-common.mjs';
import {dailyCardIssue} from './lib/owner-actions-facts.mjs';
import {
  DIGEST_RE,
  DUET_REPLY_RE,
  LABEL,
  dayIn,
  digestDue,
  digestItems,
  digestMarker,
  duetReplyComment,
  parseDigestReply,
  parseQueueIssue,
  renderDigest,
  replyRefusal,
} from './lib/owner-queue.mjs';

const argv = process.argv.slice(2);
const flags = Object.fromEntries(
  argv
    .filter(a => a.startsWith('--'))
    .map(a => {
      const m = a.match(/^--([^=]+)(?:=(.*))?$/);
      return [m[1], m[2] ?? true];
    }),
);
const [cmd] = argv.filter(a => !a.startsWith('--'));
const str = k => (typeof flags[k] === 'string' ? flags[k] : undefined);
const DRY = !!flags['dry-run'];
const SEEN_RE = /<!--\s*duet-reply-seen\s+message=(\S+)\s*-->/;

function usage(msg) {
  if (msg) console.error(`❌ ${msg}`);
  console.error(
    [
      'usage:',
      '  dispatcher-digest.mjs render [--json] [--force]',
      '  dispatcher-digest.mjs record --thread=<id> --message=<id> --rfc-id=<Message-ID> --items=<n,n> [--dry-run]',
      '  dispatcher-digest.mjs threads [--days=7] [--json]',
      '  dispatcher-digest.mjs apply --message=<id> --message-id=<id> --in-reply-to=<h> [--references=<h>] --subject=<s> --from=<address> --text-file=<path> [--dry-run]',
      '  dispatcher-digest.mjs owner-address --print',
    ].join('\n'),
  );
  process.exit(2);
}

/**
 * The owner address: the environment, then <main checkout>/.env.local.
 * git runs in the folder of this script, not in the process cwd: the
 * Dispatcher task ran from ~/claude (no git checkout), so before work order
 * #1227 this found no address and the digest was never due.
 */
function ownerAddress() {
  if (process.env.QARIAH_OWNER_EMAIL)
    return process.env.QARIAH_OWNER_EMAIL.trim();
  let main = '';
  try {
    const common = execFileSync(
      'git',
      ['rev-parse', '--path-format=absolute', '--git-common-dir'],
      {
        cwd: dirname(fileURLToPath(import.meta.url)),
        encoding: 'utf8',
        stdio: ['ignore', 'pipe', 'ignore'],
      },
    ).trim();
    main = dirname(common);
  } catch {
    return '';
  }
  const file = join(main, '.env.local');
  if (!existsSync(file)) return '';
  const m = readFileSync(file, 'utf8').match(
    /^\s*QARIAH_OWNER_EMAIL\s*=\s*["']?([^"'\s#]+)/m,
  );
  return m ? m[1] : '';
}

function queue() {
  return listIssues({state: 'open', labels: LABEL, limit: 500}).map(i => ({
    ...parseQueueIssue(i),
    body: i.body,
  }));
}

function cardComments(card, sinceIso) {
  return ghApi(`repos/${GH_REPO}/issues/${card.number}/comments`, {
    query: {per_page: 100, ...(sinceIso ? {since: sinceIso} : {})},
    paginate: true,
  });
}

function digests(days) {
  const card = dailyCardIssue();
  if (!card) throw new Error('no open "Daily card" issue');
  const since = new Date(Date.now() - days * 86400000).toISOString();
  const out = [];
  for (const c of cardComments(card, since)) {
    const m = String(c.body || '').match(DIGEST_RE);
    if (m)
      out.push({
        date: m[1],
        thread: m[2],
        message: m[3],
        rfc: m[4],
        items: m[5].split(',').filter(Boolean).map(Number),
        at: c.created_at,
      });
  }
  return {card, digests: out};
}

function render() {
  const now = Date.now();
  const items = queue();
  const {own, upstream} = digestItems(items);
  const {digests: sent} = digests(2);
  const due = digestDue({
    nowMs: now,
    sentDates: sent.map(d => d.date),
    count: own.length + upstream.length,
  });
  if (flags.force) due.due = own.length + upstream.length > 0;
  const mail = renderDigest(items, {
    nowMs: now,
    repo: GH_REPO,
    digestId: dayIn(now),
  });
  const to = ownerAddress();
  const out = {...due, toSet: !!to, ...mail};
  if (!to) {
    out.due = false;
    out.why = 'no owner address: set QARIAH_OWNER_EMAIL in .env.local';
  }
  if (flags.json) {
    console.log(JSON.stringify(out, null, 2));
    return;
  }
  console.log(`digest: ${out.due ? 'DUE' : 'not due'} (${out.why})`);
  console.log(`Subject: ${out.subject}\n\n${out.text}`);
}

function record() {
  const thread = str('thread');
  const message = str('message');
  const rfc = str('rfc-id');
  const items = String(str('items') || '')
    .split(',')
    .filter(Boolean)
    .map(Number);
  if (!thread || !message || !rfc)
    usage('record needs --thread, --message and --rfc-id');
  let body;
  try {
    body = digestMarker({date: dayIn(Date.now()), thread, message, rfc, items});
  } catch (e) {
    usage(e.message);
  }
  const card = dailyCardIssue();
  if (!card) throw new Error('no open "Daily card" issue');
  if (DRY) {
    console.log(`· DRY RUN — would comment on #${card.number}:\n${body}`);
    return;
  }
  if (isShadowRun()) throw new Error('SHADOW: refused to record the digest');
  commentOnIssue(card.number, body);
  console.log(`✓ recorded the digest on #${card.number}`);
}

/** The Gmail message ids of the replies already applied (or seen with no line). */
function handledMessages(days) {
  const since = new Date(Date.now() - days * 86400000).toISOString();
  const rows = ghApi(`repos/${GH_REPO}/issues/comments`, {
    query: {per_page: 100, since},
    paginate: true,
  });
  const ids = new Set();
  for (const c of rows) {
    const b = String(c.body || '');
    const m = b.match(DUET_REPLY_RE) || b.match(SEEN_RE);
    if (m) ids.add(m[1]);
  }
  return [...ids];
}

function threads() {
  const days = Number(str('days') || 7);
  const {digests: d} = digests(days);
  // The digests themselves are handled: they are never a reply.
  const handled = d.length
    ? [...new Set([...handledMessages(days), ...d.map(x => x.message)])]
    : [];
  if (flags.json) {
    console.log(JSON.stringify({digests: d, handled}, null, 2));
    return;
  }
  if (!d.length) console.log('digest: none sent in the period');
  for (const x of d)
    console.log(`${x.date} thread=${x.thread} items=${x.items.join(',')}`);
  console.log(`replies handled: ${handled.length}`);
}

function apply() {
  const message = str('message');
  const from = String(str('from') || '').trim();
  const file = str('text-file');
  if (!message || !from || !file)
    usage('apply needs --message, --from and --text-file');
  const to = ownerAddress();
  if (!to) usage('no owner address: set QARIAH_OWNER_EMAIL in .env.local');
  const addr = (from.match(/<([^>]+)>/) || [null, from])[1].toLowerCase();
  if (addr !== to.toLowerCase()) {
    console.error(
      'dispatcher-digest: REFUSED — the reply is not from the owner address',
    );
    process.exit(1);
  }
  const sent = digests(7).digests;
  const why = replyRefusal(
    {
      gmailId: message,
      messageId: str('message-id'),
      inReplyTo: str('in-reply-to'),
      references: str('references'),
      subject: str('subject'),
    },
    sent,
  );
  if (why) {
    // A digest of ours is in `threads.handled` already; mark any other refused message as seen.
    if (!sent.some(d => d.message === message)) {
      const card = dailyCardIssue();
      if (card && !DRY && !isShadowRun())
        commentOnIssue(
          card.number,
          `<!-- duet-reply-seen message=${message} -->\nduet-digest: a message in a digest thread was not applied: ${why}.`,
        );
    }
    console.log(JSON.stringify({applied: [], refusedMessage: why}, null, 2));
    return;
  }
  const text = readFileSync(file, 'utf8');
  const known = queue().map(i => i.number);
  for (const d of sent) known.push(...d.items);
  const parsed = parseDigestReply(text, {known});
  const result = {applied: [], skipped: [], ...parsed};
  for (const l of parsed.lines) {
    const comments = ghApi(`repos/${GH_REPO}/issues/${l.n}/comments`, {
      query: {per_page: 100},
      paginate: true,
    });
    const done = comments.some(c => {
      const m = String(c.body || '').match(DUET_REPLY_RE);
      return m && m[1] === message && Number(m[2]) === l.line;
    });
    if (done) {
      result.skipped.push(l);
      continue;
    }
    const body = duetReplyComment({text: l.text, message, line: l.line});
    if (DRY) console.log(`· DRY RUN — would comment on #${l.n}:\n${body}`);
    else {
      if (isShadowRun()) throw new Error('SHADOW: refused to apply a reply');
      commentOnIssue(l.n, body);
    }
    result.applied.push(l);
  }
  // A reply with no line to apply is recorded as seen, so the next firing skips it.
  if (!result.applied.length && !result.skipped.length) {
    const card = dailyCardIssue();
    const body = `<!-- duet-reply-seen message=${message} -->\nduet-digest: a reply with no line to apply (${parsed.ignored.length} ignored, ${parsed.refused.length} refused).`;
    if (card && !DRY && !isShadowRun()) commentOnIssue(card.number, body);
  }
  console.log(JSON.stringify(result, null, 2));
}

try {
  if (cmd === 'render') render();
  else if (cmd === 'record') record();
  else if (cmd === 'threads') threads();
  else if (cmd === 'apply') apply();
  else if (cmd === 'owner-address') {
    const a = ownerAddress();
    if (!a) {
      console.error('no owner address: set QARIAH_OWNER_EMAIL in .env.local');
      process.exit(1);
    }
    console.log(flags.print ? a : 'set');
  } else usage();
} catch (e) {
  console.error(`❌ ${e.message}`);
  process.exit(1);
}
