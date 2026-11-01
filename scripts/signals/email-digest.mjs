#!/usr/bin/env node
// @ai
//
// scripts/signals/email-digest.mjs
// --------------------------------
// The daily email of the Engagement page's Overview numbers (owner,
// 2026-11-01): a short text from the snapshot file that the job just wrote,
// sent with curl through Google's mail server. It computes no new number: it
// reads the sections, and a section without data prints "—" with its status.
//
//   node scripts/signals/email-digest.mjs --print        # print; send nothing
//   node scripts/signals/email-digest.mjs                # send
//   node scripts/signals/email-digest.mjs --file=<snapshot.json>
//
// Env: SIGNALS_EMAIL_FROM (the account that sends), SIGNALS_SMTP_PASSWORD (its
// app password), SIGNALS_EMAIL_TO (one or more addresses, comma-separated).
// Without them it prints a notice and exits 0. A failed send exits 1, so the
// job turns red.

// The repo's eslint config declares no Node globals; this is a Node builtin.
/* global Buffer */
import {spawnSync} from 'node:child_process';
import {
  mkdtempSync,
  readFileSync,
  readdirSync,
  rmSync,
  writeFileSync,
} from 'node:fs';
import {tmpdir} from 'node:os';
import {join, resolve} from 'node:path';
import {pathToFileURL} from 'node:url';
import {PLAY_BAD_BAR, overLimit, scorePct} from '../lib/anr-card.mjs';

export const PAGE_URL = 'https://qariah-ops-console.pages.dev/engagement';
const SMTP_URL = 'smtps://smtp.gmail.com:465';

/** A count of the file: 1,234, "<5" stays text, anything else is "—". */
export function fmt(v) {
  if (typeof v === 'number' && Number.isFinite(v))
    return v.toLocaleString('en-US');
  return v === '<5' ? '<5' : '—';
}

const dataOf = (snap, name) => {
  const s = snap.sections?.[name];
  return s && (s.status === 'ok' || s.status === 'partial') ? s.data : null;
};
const missing = (snap, name) =>
  `— (${snap.sections?.[name]?.status ?? 'not in this file'})`;
const sum = values =>
  values.reduce((a, v) => a + (typeof v === 'number' ? v : 0), 0);
const line = (label, value) => `${label.padEnd(10)}${value}`;

/** {dau, wau, mau} of the last day and of 7 days before it, or null. */
function activeNumbers(a) {
  const n = (a?.days?.length ?? 0) - 1;
  if (n < 0) return null;
  const at = i => ({
    dau: a.total?.dau?.[i],
    wau: a.total?.wau?.[i],
    mau: a.total?.mau?.[i],
  });
  return {now: at(n), before: n >= 7 ? at(n - 7) : {}};
}

/** {total, week, weekBefore} of the listens section, or null. */
function listenNumbers(l) {
  const v1 = l?.total?.v1 ?? [];
  const v2 = l?.total?.v2;
  if (!Array.isArray(v2)) return null;
  const n = v2.length;
  const span = (f, t) =>
    sum(v1.slice(Math.max(f, 0), t)) + sum(v2.slice(Math.max(f, 0), t));
  return {
    // Only exact counts add up; a "<5" day adds nothing.
    total:
      (typeof l.v1Before?.plays === 'number' ? l.v1Before.plays : 0) +
      sum([l.cumulative?.v1?.at(-1), l.cumulative?.v2?.at(-1)]),
    week: span(n - 7, n),
    weekBefore: span(n - 14, n - 7),
  };
}

/** The snapshot → {subject, text}. */
export function digest(snap) {
  const active = activeNumbers(dataOf(snap, 'active'));
  const listens = listenNumbers(dataOf(snap, 'listens'));
  const card = dataOf(snap, 'card');
  const focus = dataOf(snap, 'focus');
  const L = [
    `Data through ${snap.dataThrough} (a week before in brackets)`,
    '',
  ];

  if (active) {
    const {now, before} = active;
    const part = k => `${k.toUpperCase()} ${fmt(now[k])} (${fmt(before[k])})`;
    L.push(line('ACTIVE', ['dau', 'wau', 'mau'].map(part).join(' · ')));
    // PostHog drops every event after its monthly limit (2026-10-29).
    if (now.dau === 0)
      L.push('          WARNING: DAU is 0. Check the PostHog event limit.');
  } else L.push(line('ACTIVE', missing(snap, 'active')));

  L.push(
    line(
      'LISTENS',
      listens
        ? `${fmt(listens.total)} since launch · ${fmt(listens.week)} in 7 days (${fmt(listens.weekBefore)})`
        : missing(snap, 'listens'),
    ),
  );

  L.push('', 'BUILDS    people, last 7 days · 30 days');
  if (card?.liveBuilds) {
    // No columns: Gmail shows plain text in a proportional font.
    const row = (label, d7, d30) => `  ${label}: ${fmt(d7)} · ${fmt(d30)}`;
    for (const b of card.liveBuilds.rows)
      L.push(row(`${b.platform} ${b.build} (${b.version})`, b.d7, b.d30));
    const o = card.liveBuilds.other;
    if (o) L.push(row(`${o.builds} other builds`, o.d7, o.d30));
  } else L.push(`  ${missing(snap, 'card')}`);

  L.push('', 'JOURNEY   last 7 days');
  L.push(
    Array.isArray(card?.journeyWindows)
      ? `  ${card.journeyWindows.map(s => `${s.label} ${fmt(s.d7)}`).join(' · ')}`
      : `  ${missing(snap, 'card')}`,
  );

  L.push('', 'USE       last 7 days');
  L.push(
    Array.isArray(card?.usage)
      ? `  ${card.usage.map(u => `${u.label} ${fmt(u.week)}`).join(' · ')}`
      : `  ${missing(snap, 'card')}`,
  );

  L.push('');
  if (focus?.focus) {
    const d7 = focus.metric?.d7;
    L.push(line('FOCUS', focus.focus.title));
    if (typeof d7 === 'number') {
      L.push(
        `          Google's score ${scorePct(d7)} · limit ${scorePct(PLAY_BAD_BAR)} · ${overLimit(d7) ? 'OVER' : 'UNDER'}`,
      );
    }
  } else L.push(line('FOCUS', missing(snap, 'focus')));

  const notOk = Object.entries(snap.sections ?? {})
    .filter(([, s]) => s.status !== 'ok')
    .map(([k, s]) => `${k} (${s.status})`);
  if (notOk.length) L.push('', `Sections not ok: ${notOk.join(', ')}`);
  L.push('', `Open the page: ${PAGE_URL}`);

  const head = [];
  if (active) head.push(`${fmt(active.now.wau)} weekly`);
  if (listens) head.push(`${fmt(listens.week)} listens in 7 days`);
  return {
    subject: ['Qariah', ...head].join(' · '),
    text: `${L.join('\n')}\n`,
  };
}

/** The addresses of SIGNALS_EMAIL_TO. */
export const recipients = s =>
  String(s || '')
    .split(/[,;\s]+/)
    .filter(Boolean);

/** The message for curl: headers and the text, with CRLF line ends. The subject is UTF-8 (RFC 2047). */
export function message({from, to, subject, text, date = new Date()}) {
  const encoded = `=?UTF-8?B?${Buffer.from(subject).toString('base64')}?=`;
  return [
    `From: Qariah metrics <${from}>`,
    `To: ${to.join(', ')}`,
    `Subject: ${encoded}`,
    `Date: ${date.toUTCString()}`,
    'MIME-Version: 1.0',
    'Content-Type: text/plain; charset=UTF-8',
    'Content-Transfer-Encoding: base64',
    '',
    Buffer.from(text)
      .toString('base64')
      .replace(/(.{76})/g, '$1\r\n'),
    '',
  ].join('\r\n');
}

/**
 * The curl config: it goes in on stdin, so the password is not in the process
 * list. A quote or a backslash in the password is escaped.
 */
export function curlConfig({from, password, to}) {
  const q = s => `"${String(s).replace(/\\/g, '\\\\').replace(/"/g, '\\"')}"`;
  return [
    `url = ${q(SMTP_URL)}`,
    'ssl-reqd',
    `user = ${q(`${from}:${password}`)}`,
    `mail-from = ${q(from)}`,
    ...to.map(t => `mail-rcpt = ${q(t)}`),
    'silent',
    'show-error',
    'max-time = 60',
    '',
  ].join('\n');
}

function newestSnapshot(dir = 'build/signals') {
  const names = readdirSync(dir)
    .filter(n => /^snapshot-\d{4}-\d{2}-\d{2}\.json$/.test(n))
    .sort();
  if (!names.length) throw new Error(`no snapshot file in ${dir}`);
  return resolve(dir, names.at(-1));
}

function main() {
  const args = process.argv.slice(2);
  const fileArg = args.find(a => a.startsWith('--file='));
  const file = fileArg ? fileArg.slice(7) : newestSnapshot();
  const {subject, text} = digest(JSON.parse(readFileSync(file, 'utf8')));
  if (args.includes('--print')) {
    console.log(`Subject: ${subject}\n\n${text}`);
    return;
  }
  const from = process.env.SIGNALS_EMAIL_FROM;
  const password = process.env.SIGNALS_SMTP_PASSWORD;
  const to = recipients(process.env.SIGNALS_EMAIL_TO);
  if (!from || !password || !to.length) {
    console.log(
      '::notice::Email not sent: set SIGNALS_EMAIL_FROM, SIGNALS_SMTP_PASSWORD and SIGNALS_EMAIL_TO.',
    );
    return;
  }
  const dir = mkdtempSync(join(tmpdir(), 'signals-email-'));
  const mail = join(dir, 'mail.eml');
  try {
    writeFileSync(mail, message({from, to, subject, text}));
    const r = spawnSync('curl', ['--config', '-', '--upload-file', mail], {
      input: curlConfig({from, password, to}),
      encoding: 'utf8',
    });
    if (r.status !== 0) {
      // curl names the failure; its config (the password) is not in its output.
      console.error(
        `Email failed (curl ${r.status}): ${String(r.stderr).trim().slice(0, 300)}`,
      );
      process.exit(1);
    }
    console.log(`Email sent: "${subject}" to ${to.length} recipient(s).`);
  } finally {
    rmSync(dir, {recursive: true, force: true});
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href)
  main();
