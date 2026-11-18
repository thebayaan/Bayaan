// @ai
//
// scripts/lib/owner-push.mjs
// --------------------------
// The pure parts of scripts/owner-push.mjs: the phone push for an escalated
// owner-queue item (owner decision 2026-11-17: "push, email backup").
//
// The ops console stores one file for each device that turned notifications
// on: push/subscriptions/<sha256 of the endpoint>.json in the signals bucket,
// {subscription, email, userAgent, createdAt} (qariah-ops-console
// functions/_lib/push.ts). The script reads them, sends one Web Push to each,
// and comments the result on the issue. The Steward
// (.claude/routines/qariah-steward.md, step 3d) sends the email only for an
// item with no `Pushed to` comment.
//
// No I/O here. scripts/__tests__/owner-push.test.mjs covers every rule.

import {parseReplies} from './pipeline-flow.mjs';

export const SUBSCRIPTION_PREFIX = 'push/subscriptions/';
/** The page that a tap on the notification opens (the ops console's Pipeline page). */
export const PUSH_URL = '/pipeline#needs-you';
/** How long the push service keeps a push for a phone that is off (seconds). */
export const PUSH_TTL = 24 * 60 * 60;
/** The start of the comment that the Steward waits for. */
export const PUSHED_PREFIX = 'Pushed to ';
export const NOT_DELIVERED_PREFIX = 'Push not delivered: ';

/**
 * The hosts of the browser push services. The same list as the ops console
 * (functions/_lib/push.ts): a stored endpoint on another host is never sent to.
 */
export const PUSH_SERVICE_HOSTS = [
  /^web\.push\.apple\.com$/,
  /^([a-z0-9-]+\.)*push\.apple\.com$/,
  /^fcm\.googleapis\.com$/,
  /^([a-z0-9-]+\.)*push\.services\.mozilla\.com$/,
  /^([a-z0-9-]+\.)*notify\.windows\.com$/,
];

/** True for an https URL on a push service host. */
export function isPushEndpoint(raw) {
  let url;
  try {
    url = new URL(String(raw));
  } catch {
    return false;
  }
  if (url.protocol !== 'https:' || url.username || url.password || url.port)
    return false;
  return PUSH_SERVICE_HOSTS.some(re => re.test(url.hostname));
}

/**
 * The web-push subscription of one stored file, or null when the file is not
 * a usable subscription.
 * @param {unknown} record  {subscription:{endpoint, keys:{p256dh, auth}}, ...}
 */
export function subscriptionOf(record) {
  const sub = record && typeof record === 'object' ? record.subscription : null;
  if (!sub || typeof sub !== 'object') return null;
  const {endpoint, keys} = sub;
  if (!isPushEndpoint(endpoint)) return null;
  if (!keys || typeof keys.p256dh !== 'string' || typeof keys.auth !== 'string')
    return null;
  return {endpoint, keys: {p256dh: keys.p256dh, auth: keys.auth}};
}

/** The exact reply texts of an item, one line: "a | b". */
export function replyLine(item) {
  const texts = parseReplies(item.reply)
    .map(r => r.text.replace(/`/g, '').trim())
    .filter(Boolean);
  if (texts.length) return texts.join(' | ');
  return String(item.reply || '')
    .split('\n')[0]
    .trim();
}

const oneLine = (s, max) => {
  const t = String(s || '')
    .replace(/\s+/g, ' ')
    .trim();
  return t.length > max ? `${t.slice(0, max - 1)}…` : t;
};

/**
 * The open owner-queue items that are assigned to the owner: the badge of the
 * home-screen icon. `items` are parsed queue items (scripts/lib/owner-queue.mjs
 * parseQueueIssue), all open.
 */
export function badgeCount(items, owner) {
  const who = String(owner || '').toLowerCase();
  if (!who) return 0;
  return items.filter(i =>
    (i.assignees || []).some(a => String(a).toLowerCase() === who),
  ).length;
}

/**
 * The push payload of one owner-queue item (a parsed queue item).
 * → {title: '#<n> <priority>: <title>', body: 'Reply: ' + the exact reply texts, url, count, tag}
 */
export function itemPayload(item, {count}) {
  return {
    title: oneLine(`#${item.number} ${item.priority}: ${item.title}`, 120),
    body: replyLine(item)
      ? oneLine(`Reply: ${replyLine(item)}`, 300)
      : 'Open the issue to answer.',
    url: PUSH_URL,
    count,
    tag: `owner-queue-${item.number}`,
  };
}

/** The payload of `--test`. */
export function testPayload({count, at}) {
  return {
    title: 'Qariah Ops: test notification',
    body: `A test from owner-push (${at}). Nothing needs you.`,
    url: PUSH_URL,
    count,
    tag: 'owner-push-test',
  };
}

/**
 * What one send means. `statusCode` is the push service answer (web-push puts
 * it on the error for a non-2xx answer). 404 and 410: the subscription is
 * gone for good, so the script deletes its file.
 */
export function classifySend(statusCode) {
  if (statusCode >= 200 && statusCode < 300) return 'sent';
  if (statusCode === 404 || statusCode === 410) return 'gone';
  return 'failed';
}

/**
 * The result line: the issue comment, and the summary line of the run.
 * @param {{devices:number, sent:number, gone:number, failed:string[], error?:string}} r
 *   devices = the stored files read; failed = a short reason for each failed send
 * @param {string} at  ISO time
 */
export function resultLine(r, at) {
  if (r.error) return `${NOT_DELIVERED_PREFIX}${r.error} ${at}`;
  if (r.sent > 0) {
    const extra = [];
    if (r.gone) extra.push(`${r.gone} expired device(s) removed`);
    if (r.failed.length)
      extra.push(`${r.failed.length} failed: ${r.failed.join(', ')}`);
    return `${PUSHED_PREFIX}${r.sent} device(s) ${at}${
      extra.length ? ` (${extra.join('; ')})` : ''
    }`;
  }
  if (r.devices === 0) return `${NOT_DELIVERED_PREFIX}no device ${at}`;
  const why = [];
  if (r.gone) why.push(`${r.gone} expired device(s), removed`);
  if (r.failed.length) why.push(`failed: ${r.failed.join(', ')}`);
  return `${NOT_DELIVERED_PREFIX}${why.join('; ') || 'no usable device'} ${at}`;
}

/** True when a comment body records a delivered push (what the Steward reads). */
export function isPushedComment(body) {
  return String(body || '').startsWith(PUSHED_PREFIX);
}

/** A short reason from a web-push error: the status code, else the message. No endpoint, no key. */
export function sendError(e) {
  if (e && Number.isInteger(e.statusCode)) return `HTTP ${e.statusCode}`;
  const msg = String((e && (e.code || e.message)) || e || 'error');
  return oneLine(msg.replace(/https?:\/\/\S+/g, '<url>'), 80);
}

/**
 * Parse the arguments.
 * → {issue, test, dryRun, subscriptionFile}
 */
export function parseArgs(argv) {
  const out = {issue: null, test: false, dryRun: false, subscriptionFile: null};
  for (const a of argv) {
    let m;
    if (a === '--test') out.test = true;
    else if (a === '--dry-run') out.dryRun = true;
    else if ((m = a.match(/^--issue=(\d+)$/)) || (m = a.match(/^#?(\d+)$/)))
      out.issue = Number(m[1]);
    else if ((m = a.match(/^--subscription-file=(.+)$/)))
      out.subscriptionFile = m[1];
    else throw new Error(`unknown argument: ${a}`);
  }
  if (out.issue !== null && !(out.issue > 0))
    throw new Error('the issue number must be positive');
  if (out.test && out.issue)
    throw new Error('give --test or an issue number, not both');
  if (!out.test && !out.issue)
    throw new Error('give an issue number (--issue=<n>) or --test');
  return out;
}
