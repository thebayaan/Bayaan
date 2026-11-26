// @ai
//
// scripts/lib/digest-freshness.mjs — Steward section 1c: is a retro record late?
// ---------------------------------------------------------------------------
// Contract docs/operations/graph-v2.md, "Robustness" 2 and 3:
//   - A missed run is caught up. Each Steward run checks the age of the newest
//     digest, retro and dream record. A late cloud routine is fired again; a late
//     Mac task (it cannot be fired from the cloud) is an owner-queue item.
//   - A proposal never rots. The Steward escalates an item that waits 48 hours.
// No I/O here: scripts/__tests__/digest-freshness.test.mjs covers every rule,
// with the lost-run cases (a missed digest, a refire that did not help).
//
// A record is a file on qariah-main. Its name gives the period it covers; the
// next record is DUE at a fixed owner time after that period, plus a grace.

import {addDays, zonedToUtc} from './run-health.mjs';

const H = 3600000;

/** Monday (YYYY-MM-DD) of ISO week `y`-W`w`. */
export function isoWeekMonday(y, w) {
  const jan4 = new Date(Date.UTC(y, 0, 4));
  const dow = jan4.getUTCDay() || 7;
  const mon = new Date(jan4.getTime() - (dow - 1) * 86400000 + (w - 1) * 7 * 86400000);
  return mon.toISOString().slice(0, 10);
}

// The records. `due(periodKey)` = the UTC ms when the NEXT record must exist.
export const RECORDS = [
  {
    name: 'digest',
    host: 'cloud',
    routine: 'qariah-daily-digest',
    trigger: 'trig_01EFYdAp97PXSuS29H5uYxZy',
    dir: 'planning/digests/',
    re: /^(\d{4}-\d{2}-\d{2})\.md$/,
    // The page of day D is written at D+1 07:00 PT. The next page (D+1) is due at D+2 07:00 PT.
    due: d => zonedToUtc(addDays(d, 2), '07:00'),
    graceHours: 4,
  },
  {
    name: 'retro',
    host: 'cloud',
    routine: 'qariah-weekly-retro',
    trigger: 'trig_01GLfaFsK9BBsTiAzNGvtP1s',
    dir: 'planning/',
    re: /^retro-week-(\d{4}-W\d{2})\.md$/,
    // The page of week W is written on its Saturday 08:00 PT (outside the train and Auditor
    // windows of the Usage Budget). The next is due on the Saturday after.
    due: k => {
      const [y, w] = k.split('-W').map(Number);
      return zonedToUtc(addDays(isoWeekMonday(y, w), 12), '08:00');
    },
    graceHours: 6,
  },
  {
    name: 'dream',
    host: 'mac',
    task: 'claude-dream-pass',
    dir: 'planning/dreams/',
    re: /^(\d{4}-\d{2}-\d{2})\.md$/,
    // Weekly, Sunday 09:00 PT. The Mac can be asleep or off; the scheduler runs a missed
    // task at the next launch, so the grace is one day.
    due: d => zonedToUtc(addDays(d, 7), '09:00'),
    graceHours: 24,
  },
];

/** The newest period key of a record among the paths on qariah-main, or null. */
export function newestKey(rec, paths) {
  const keys = paths
    .filter(p => p.startsWith(rec.dir))
    .map(p => p.slice(rec.dir.length))
    .filter(n => !n.includes('/'))
    .map(n => n.match(rec.re)?.[1])
    .filter(Boolean)
    .sort();
  return keys.length ? keys[keys.length - 1] : null;
}

/** `catch-up fired record=<r> at=<iso>` comments → {record: newest ms}. */
export function parseFires(comments) {
  const out = {};
  for (const c of comments || []) {
    const m = String(c.body || '').match(/^catch-up fired record=(\w+) at=(\S+)/m);
    if (!m) continue;
    const t = Date.parse(m[2]);
    if (Number.isFinite(t) && t > (out[m[1]] || 0)) out[m[1]] = t;
  }
  return out;
}

/**
 * One verdict for each record:
 *   {name, newest, dueAt, late, action: 'none'|'fire'|'owner-item'|'escalate', why}
 * `fire`       a late cloud routine: the Steward fires it (RemoteTrigger run) and
 *              records the fire (`--fired=<name>`).
 * `escalate`   a cloud routine that was fired in the last 24 h and is still late:
 *              file a P1 owner-queue item; firing again will not help.
 * `owner-item` a late Mac task: file an owner-queue action item (the cloud cannot fire it).
 * A record with no file at all (never ran) is late from `bootstrap` on.
 */
export function freshness({paths, now, fires = {}, records = RECORDS, bootstrap = {}}) {
  return records.map(rec => {
    const newest = newestKey(rec, paths);
    let dueAt;
    if (newest) dueAt = rec.due(newest);
    else if (bootstrap[rec.name]) dueAt = Date.parse(bootstrap[rec.name]);
    else
      return {name: rec.name, newest: null, late: false, action: 'none', why: 'no record yet and no start date'};
    const lateAt = dueAt + rec.graceHours * H;
    const v = {
      name: rec.name,
      host: rec.host,
      newest,
      dueAt: new Date(dueAt).toISOString(),
      lateAt: new Date(lateAt).toISOString(),
      late: now >= lateAt,
    };
    if (!v.late) return {...v, action: 'none', why: `on time (next due ${v.dueAt.slice(0, 16)}Z)`};
    const hoursLate = Math.round((now - dueAt) / H);
    if (rec.host === 'mac')
      return {
        ...v,
        action: 'owner-item',
        task: rec.task,
        why: `the Mac task ${rec.task} is ${hoursLate} h late (newest record ${newest || 'none'})`,
      };
    const fired = fires[rec.name];
    if (fired && now - fired < 24 * H)
      return {
        ...v,
        action: 'escalate',
        trigger: rec.trigger,
        why: `fired again at ${new Date(fired).toISOString().slice(0, 16)}Z and still ${hoursLate} h late`,
      };
    return {
      ...v,
      action: 'fire',
      trigger: rec.trigger,
      routine: rec.routine,
      why: `the routine ${rec.routine} is ${hoursLate} h late (newest record ${newest || 'none'})`,
    };
  });
}

export const WAIT_HOURS = 48;
const PROPOSAL_RUNS = new Set(['retro', 'digest', 'dream']);
const PROPOSAL_TITLE = /\bPR #\d+|proposal|review and merge|mark it ready/i;

/**
 * Robustness 3. Owner-queue items (parsed, scripts/lib/owner-queue.mjs) that wait
 * WAIT_HOURS or more with no escalation and are a proposal (filed by the retro,
 * the digest or the dream pass, or naming a PR) → escalate. Open retro, digest or
 * dream PRs with no queue item that names them → file one.
 */
export function proposalRot({items, prs, now}) {
  const escalate = items
    .filter(
      i =>
        !i.escalated &&
        now - Date.parse(i.createdAt) >= WAIT_HOURS * H &&
        (PROPOSAL_RUNS.has(i.run) || PROPOSAL_TITLE.test(i.title)),
    )
    .map(i => ({
      number: i.number,
      title: i.title,
      hours: Math.round((now - Date.parse(i.createdAt)) / H),
    }));
  const named = new Set(
    items.flatMap(i => (`${i.title} ${i.body || ''}`.match(/#(\d+)/g) || []).map(s => Number(s.slice(1)))),
  );
  const file = (prs || [])
    .filter(
      p =>
        p.state === 'open' &&
        /^(retro|digest|dream)\//.test(p.head?.ref || '') &&
        now - Date.parse(p.created_at) >= WAIT_HOURS * H &&
        !named.has(p.number),
    )
    .map(p => ({
      number: p.number,
      title: p.title,
      branch: p.head.ref,
      hours: Math.round((now - Date.parse(p.created_at)) / H),
    }));
  return {escalate, file};
}
