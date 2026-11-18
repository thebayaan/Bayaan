#!/usr/bin/env node
// @ai
//
// scripts/owner-push.mjs — a phone push for an escalated owner-queue item.
// ---------------------------------------------------------------------------
// Owner decision 2026-11-17: "push, email backup". When the Steward labels an
// owner-queue item `escalated` (scripts/owner-queue.mjs escalate), the
// workflow .github/workflows/owner-push.yml runs this script. It sends one
// Web Push to each device that turned notifications on in the ops console
// (the Pipeline page, "Turn on notifications"), and comments the result on
// the issue:
//   Pushed to <n> device(s) <ISO time>
//   Push not delivered: <reason> <ISO time>
// The Steward sends the email only for an item with no `Pushed to` comment.
//
//   node scripts/owner-push.mjs --issue=<n> [--dry-run]
//   node scripts/owner-push.mjs --test [--dry-run]
//   node scripts/owner-push.mjs --test --subscription-file=<path>   (a local check)
//
// --dry-run prints the payload and the device count; it sends nothing and
// comments nothing. --test sends a test notification to every device and
// comments on no issue. --subscription-file sends to the one subscription in
// that file (a stored record or PushSubscription.toJSON()) instead of the
// bucket, and deletes nothing.
//
// Env: GH_REPO and GH_TOKEN (CI); SIGNALS_R2_* (the devices); VAPID_PUBLIC_KEY,
// VAPID_PRIVATE_KEY, VAPID_SUBJECT (`mailto:` the owner); OWNER_PUSH_MODULES =
// a node_modules folder that holds web-push@3.6.7 (the workflow installs it
// there, not in the repository: see the workflow).
//
// The script exits 0 after each push attempt, delivered or not, and prints
// one summary line. It exits 2 on a usage error. It never prints a key, an
// endpoint or an address.
//
// The rules: scripts/lib/owner-push.mjs (tests: scripts/__tests__/owner-push.test.mjs).

import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {join} from 'node:path';
import {pathToFileURL} from 'node:url';
import {
  GH_REPO,
  commentOnIssue,
  getIssue,
  ghApi,
} from './lib/triage-common.mjs';
import {LABEL, parseQueueIssue} from './lib/owner-queue.mjs';
import {ownerOf} from './lib/owner-replies.mjs';
import {
  PUSH_TTL,
  SUBSCRIPTION_PREFIX,
  badgeCount,
  classifySend,
  itemPayload,
  parseArgs,
  resultLine,
  sendError,
  subscriptionOf,
  testPayload,
} from './lib/owner-push.mjs';
import {
  deleteSignalsKey,
  getSignalsJson,
  listSignalsKeys,
} from './signals/lib/sigv4.mjs';
import {missingBucketEnv} from './signals/lib/bucket.mjs';

const VAPID_ENV = ['VAPID_PUBLIC_KEY', 'VAPID_PRIVATE_KEY', 'VAPID_SUBJECT'];

const isoNow = () => new Date().toISOString().replace(/\.\d{3}Z$/, 'Z');

/** web-push from the repository's node_modules, else from OWNER_PUSH_MODULES. */
async function loadWebPush(env) {
  try {
    const m = await import('web-push');
    return m.default || m;
  } catch {
    if (!env.OWNER_PUSH_MODULES) return null;
    try {
      return createRequire(join(env.OWNER_PUSH_MODULES, 'noop.js'))('web-push');
    } catch {
      return null;
    }
  }
}

/** The stored devices: [{key, subscription}]. Throws on a bucket error. */
async function readDevices(env, file) {
  if (file) {
    const raw = JSON.parse(readFileSync(file, 'utf8'));
    const subscription =
      subscriptionOf(raw) || subscriptionOf({subscription: raw});
    return {
      devices: subscription ? [{key: null, subscription}] : [],
      bad: subscription ? 0 : 1,
    };
  }
  const keys = (await listSignalsKeys(SUBSCRIPTION_PREFIX, env)).filter(k =>
    k.endsWith('.json'),
  );
  const devices = [];
  let bad = 0;
  for (const key of keys) {
    const subscription = subscriptionOf(await getSignalsJson(key, env));
    if (subscription) devices.push({key, subscription});
    else bad++;
  }
  return {devices, bad};
}

/** The badge count, or undefined when GitHub does not answer (the badge then stays). */
function ownerCount() {
  try {
    // The raw REST rows: listIssues() drops the assignees.
    const items = ghApi(`repos/${GH_REPO}/issues`, {
      query: {state: 'open', labels: LABEL},
      paginate: true,
    })
      .filter(i => !i.pull_request)
      .map(parseQueueIssue);
    return badgeCount(items, ownerOf(GH_REPO));
  } catch {
    return undefined;
  }
}

/** Send one payload to every device. → {devices, sent, gone, failed, error?} */
async function sendAll(payload, {env, file}) {
  const missingVapid = VAPID_ENV.filter(k => !env[k]);
  if (missingVapid.length)
    return {
      devices: 0,
      sent: 0,
      gone: 0,
      failed: [],
      error: `a VAPID key is missing (${missingVapid.join(', ')})`,
    };
  if (!file && missingBucketEnv(env).length)
    return {
      devices: 0,
      sent: 0,
      gone: 0,
      failed: [],
      error: 'a SIGNALS_R2_* key is missing',
    };
  const webpush = await loadWebPush(env);
  if (!webpush)
    return {
      devices: 0,
      sent: 0,
      gone: 0,
      failed: [],
      error: 'web-push is not installed',
    };
  let devices;
  try {
    ({devices} = await readDevices(env, file));
  } catch (e) {
    return {
      devices: 0,
      sent: 0,
      gone: 0,
      failed: [],
      error: `cannot read the devices (${sendError(e)})`,
    };
  }
  const r = {devices: devices.length, sent: 0, gone: 0, failed: []};
  if (!devices.length) return r;
  webpush.setVapidDetails(
    env.VAPID_SUBJECT,
    env.VAPID_PUBLIC_KEY,
    env.VAPID_PRIVATE_KEY,
  );
  const body = JSON.stringify(payload);
  for (const d of devices) {
    let status;
    let err = null;
    try {
      status = (
        await webpush.sendNotification(d.subscription, body, {
          TTL: PUSH_TTL,
          urgency: 'high',
          timeout: 15000,
        })
      ).statusCode;
    } catch (e) {
      err = e;
      status = Number.isInteger(e?.statusCode) ? e.statusCode : 0;
    }
    const what = classifySend(status);
    if (what === 'sent') r.sent++;
    else if (what === 'gone') {
      r.gone++;
      if (d.key) {
        try {
          await deleteSignalsKey(d.key, env);
        } catch {
          /* the next run tries again */
        }
      }
    } else r.failed.push(sendError(err || {statusCode: status}));
  }
  return r;
}

async function main(argv, env = process.env) {
  let args;
  try {
    args = parseArgs(argv);
  } catch (e) {
    console.error(`owner-push: ${e.message}`);
    console.error(
      'usage: owner-push.mjs --issue=<n> [--dry-run] | --test [--dry-run] [--subscription-file=<path>]',
    );
    return 2;
  }
  const at = isoNow();

  let payload;
  let issue = null;
  if (args.test) {
    payload = testPayload({count: ownerCount(), at});
  } else {
    try {
      issue = getIssue(args.issue);
    } catch (e) {
      console.log(
        `owner-push: #${args.issue} not read (${sendError(e)}); nothing sent`,
      );
      return 0;
    }
    const labels = (issue.labels || []).map(l =>
      typeof l === 'string' ? l : l.name,
    );
    if (!labels.includes(LABEL)) {
      console.log(
        `owner-push: #${args.issue} is not an owner-queue issue; nothing sent`,
      );
      return 0;
    }
    if (String(issue.state || 'open').toLowerCase() !== 'open') {
      console.log(`owner-push: #${args.issue} is closed; nothing sent`);
      return 0;
    }
    payload = itemPayload(parseQueueIssue(issue), {count: ownerCount()});
  }

  if (args.dryRun) {
    let devices = 'not read (no SIGNALS_R2_* keys)';
    if (args.subscriptionFile || !missingBucketEnv(env).length) {
      try {
        devices = String(
          (await readDevices(env, args.subscriptionFile)).devices.length,
        );
      } catch (e) {
        devices = `not read (${sendError(e)})`;
      }
    }
    console.log(JSON.stringify(payload, null, 2));
    console.log(
      `owner-push: DRY RUN, devices ${devices}; nothing sent, no comment`,
    );
    return 0;
  }

  const r = await sendAll(payload, {env, file: args.subscriptionFile});
  const line = resultLine(r, at);
  if (issue) {
    try {
      commentOnIssue(args.issue, line);
    } catch (e) {
      console.log(
        `owner-push: the comment on #${args.issue} failed (${sendError(e)})`,
      );
    }
  }
  console.log(
    `owner-push: ${args.test ? 'test · ' : `#${args.issue} · `}${line}`,
  );
  return 0;
}

if (
  process.argv[1] &&
  import.meta.url === pathToFileURL(process.argv[1]).href
) {
  main(process.argv.slice(2)).then(
    code => process.exit(code),
    e => {
      console.log(
        `owner-push: Push not delivered: ${sendError(e)} ${isoNow()}`,
      );
      process.exit(0);
    },
  );
}

export {main};
