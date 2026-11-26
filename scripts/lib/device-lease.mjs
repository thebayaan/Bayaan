// @ai
//
// scripts/lib/device-lease.mjs — the pure rules of the Device Broker (Graph v2, stream W4).
// ---------------------------------------------------------------------------
// This file has no I/O. The CLI (scripts/device-lease.mjs) reads the state files, the
// clock, the process table and the device tools, and gives the facts to these functions.
// The tests are in scripts/__tests__/device-lease.test.mjs.
//
// A lease gives one holder one device for a time limit. The holder is a work order
// ("work order #123") or a scheduled task name. A lease has a holder, a device, a role,
// a pid, a start time and an expiry.
//
// THE PRIORITY RULE (docs/operations/graph-v2.md, "Device Broker"):
//   1. The order is train > auditor > worker.
//   2. No request takes a device from a live lease. A train does not preempt a worker.
//      The train waits until the worker releases the device or the lease goes stale.
//   3. A request that cannot get the device can wait (up to --wait). The broker records
//      a "waiting" entry for it.
//   4. While a request of a higher role waits, the broker refuses each NEW request of a
//      lower role at once, also when the device is free. Thus a waiting train cannot
//      starve behind a line of new workers.
//   5. When the device is free, the highest role that waits gets it. Inside one role,
//      the earliest waiting entry gets it.
//
// A lease is stale when it is past its expiry, or when its pid is dead. A waiting entry
// is stale when it is past its wait limit, or when its pid is dead. The next call removes
// each stale entry and reports it.

export const ROLES = ['train', 'auditor', 'worker'];
export const STATE_VERSION = 1;

/** The rank of a role: 0 is the highest. Unknown roles get -1. */
export function roleRank(role, priority = ROLES) {
  return priority.indexOf(role);
}

/** True when role a has a higher priority than role b. */
export function outranks(a, b, priority = ROLES) {
  return roleRank(a, priority) < roleRank(b, priority);
}

/** An empty state for one device. */
export function emptyState(device) {
  return {version: STATE_VERSION, device, lease: null, waiting: []};
}

/** A state object from a parsed file, or an empty state for bad input. */
export function normalizeState(device, raw) {
  if (!raw || typeof raw !== 'object') return emptyState(device);
  return {
    version: STATE_VERSION,
    device,
    lease: raw.lease && typeof raw.lease === 'object' ? raw.lease : null,
    waiting: Array.isArray(raw.waiting) ? raw.waiting : [],
  };
}

/** A new lease object. `now` is a Date or epoch ms. `pid` can be null (expiry only). */
export function makeLease({id, holder, device, role, pid, now, minutes}) {
  const start = toMs(now);
  return {
    id,
    holder,
    device,
    role,
    pid: pid ?? null,
    startedAt: iso(start),
    expiresAt: iso(start + minutes * 60_000),
  };
}

/**
 * Why a lease or a waiting entry is stale, or null when it is live.
 * The entry has `expiresAt` (a lease) or `until` (a waiting entry), and a `pid`.
 * `pidAlive(pid)` returns true when the process is alive.
 */
export function staleReason(entry, {now, pidAlive}) {
  const limit = entry.expiresAt ?? entry.until;
  if (limit && Date.parse(limit) <= toMs(now)) return 'expired';
  if (entry.pid != null && !pidAlive(entry.pid)) return 'pid-dead';
  return null;
}

/**
 * Remove the stale lease and the stale waiting entries.
 * Returns {state, removed: [{type: 'lease'|'waiting', entry, reason}]}.
 */
export function pruneState(state, ctx) {
  const removed = [];
  let lease = state.lease;
  if (lease) {
    const reason = staleReason(lease, ctx);
    if (reason) {
      removed.push({type: 'lease', entry: lease, reason});
      lease = null;
    }
  }
  const waiting = [];
  for (const w of state.waiting) {
    const reason = staleReason(w, ctx);
    if (reason) removed.push({type: 'waiting', entry: w, reason});
    else waiting.push(w);
  }
  return {state: {...state, lease, waiting}, removed};
}

/**
 * Decide one acquire request for one device.
 *
 * request: {id, holder, device, role, pid, minutes, waitUntil}
 *   - `id` is the lease id that the request gets. A poll of a waiting request uses the
 *     same id, so the broker knows the request is not new.
 *   - `waitUntil` (ISO or null) is the time at which the request stops waiting. Null or a
 *     past time means "do not wait".
 * ctx: {now, pidAlive, priority}
 *
 * Returns {decision, state, removed, lease?, blocker?, reason?}
 *   decision 'grant'  — `lease` is the new lease; it is in `state`.
 *   decision 'wait'   — the request is in `state.waiting`; poll again later.
 *   decision 'refuse' — `reason` is 'held' or 'higher-role-waiting'; `blocker` is the
 *                       lease or the waiting entry that blocks the request.
 */
export function decideAcquire(state0, request, ctx) {
  const priority = ctx.priority || ROLES;
  const {state: pruned, removed} = pruneState(state0, ctx);
  const now = toMs(ctx.now);
  const mine = pruned.waiting.find(w => w.id === request.id);
  const others = pruned.waiting.filter(w => w.id !== request.id);
  const canWait =
    request.waitUntil != null && Date.parse(request.waitUntil) > now;

  // Rule 4: a new request never jumps a waiting request of a higher role.
  const higher = others
    .filter(w => outranks(w.role, request.role, priority))
    .sort(byQueue(priority))[0];
  if (!mine && higher) {
    return {
      decision: 'refuse',
      reason: 'higher-role-waiting',
      blocker: higher,
      state: pruned,
      removed,
    };
  }

  // Rule 2: no preemption of a live lease.
  if (pruned.lease) {
    return blocked(pruned, removed, request, mine, canWait, now, {
      reason: 'held',
      blocker: pruned.lease,
    });
  }

  // Rule 5: the device is free. The best waiting entry gets it.
  const self = mine || {role: request.role, since: iso(now)};
  const ahead = others
    .filter(w => byQueue(priority)(w, self) < 0)
    .sort(byQueue(priority))[0];
  if (ahead) {
    return blocked(pruned, removed, request, mine, canWait, now, {
      reason: 'queued',
      blocker: ahead,
    });
  }

  const lease = makeLease({...request, now});
  return {
    decision: 'grant',
    lease,
    state: {...pruned, lease, waiting: others},
    removed,
  };
}

function blocked(
  pruned,
  removed,
  request,
  mine,
  canWait,
  now,
  {reason, blocker},
) {
  if (!canWait) {
    // A request that stops its wait leaves the line.
    const waiting = pruned.waiting.filter(w => w.id !== request.id);
    return {
      decision: 'refuse',
      reason,
      blocker,
      state: {...pruned, waiting},
      removed,
    };
  }
  const waiting = mine
    ? pruned.waiting
    : [...pruned.waiting, waitingEntry(request, iso(now))];
  return {
    decision: 'wait',
    reason,
    blocker,
    state: {...pruned, waiting},
    removed,
  };
}

function waitingEntry(request, since) {
  return {
    id: request.id,
    holder: request.holder,
    role: request.role,
    pid: request.pid ?? null,
    since,
    until: request.waitUntil,
  };
}

/** Sort order of the line: the higher role first, then the earlier entry. */
function byQueue(priority) {
  return (a, b) => {
    const r = roleRank(a.role, priority) - roleRank(b.role, priority);
    if (r !== 0) return r;
    return Date.parse(a.since) - Date.parse(b.since);
  };
}

/**
 * Release a lease by id, or by holder. Also removes the waiting entries that match.
 * Returns {released: lease|null, state}.
 */
export function decideRelease(state, {leaseId, holder}) {
  const match = e =>
    (leaseId != null && e.id === leaseId) ||
    (leaseId == null && holder != null && e.holder === holder);
  const released = state.lease && match(state.lease) ? state.lease : null;
  return {
    released,
    state: {
      ...state,
      lease: released ? null : state.lease,
      waiting: state.waiting.filter(w => !match(w)),
    },
  };
}

// --- request validation -----------------------------------------------------

/**
 * Check the flags of acquire and run. `broker` is the policy `deviceBroker` block.
 * Returns {ok, errors, fields: {holder, device, role, minutes, waitSeconds}}.
 */
export function validateRequest(flags, broker) {
  const errors = [];
  const devices = Object.keys(broker.devices || {});
  const priority = broker.priority || ROLES;
  const holder = String(flags.holder ?? '').trim();
  if (!holder) errors.push('--holder=<work order #n | task name> is required');
  const device = String(flags.device ?? '');
  if (!devices.includes(device))
    errors.push(`--device must be one of: ${devices.join(', ')}`);
  const role = String(flags.role ?? '');
  if (!priority.includes(role))
    errors.push(`--role must be one of: ${priority.join(', ')}`);
  const minutes =
    flags.minutes === undefined ? broker.defaultMinutes : Number(flags.minutes);
  const max = broker.maxMinutes ?? Infinity;
  if (!Number.isInteger(minutes) || minutes < 1 || minutes > max)
    errors.push(`--minutes must be an integer from 1 to ${max}`);
  const waitSeconds = flags.wait === undefined ? 0 : Number(flags.wait);
  if (!Number.isInteger(waitSeconds) || waitSeconds < 0)
    errors.push('--wait must be a whole number of seconds (0 or more)');
  return {
    ok: errors.length === 0,
    errors,
    fields: {holder, device, role, minutes, waitSeconds},
  };
}

// --- text -------------------------------------------------------------------

/** One line that says why a request did not get the device. */
export function refusalText(device, result) {
  const b = result.blocker;
  if (result.reason === 'higher-role-waiting')
    return `refused: ${device} — a ${b.role} request waits for it (${b.holder}, since ${b.since}). A new lower request cannot take its place.`;
  if (result.reason === 'queued')
    return `refused: ${device} — ${b.holder} (${b.role}) waits ahead of this request.`;
  return `refused: ${device} is held by ${b.holder} (${b.role}, pid ${
    b.pid ?? 'none'
  }) until ${b.expiresAt}`;
}

/** One line that reports a removed stale entry. */
export function staleText(device, r) {
  const what =
    r.type === 'lease' ? `lease ${r.entry.id}` : `waiting entry ${r.entry.id}`;
  const why =
    r.reason === 'expired'
      ? 'it is past its time limit'
      : `its pid ${r.entry.pid} is dead`;
  return `removed stale ${what} of ${r.entry.holder} on ${device}: ${why}`;
}

// --- presence ---------------------------------------------------------------

/** Parse `adb devices` output. Returns {serial: state}, for example {X: 'device'}. */
export function parseAdbDevices(text) {
  const out = {};
  for (const line of String(text || '')
    .split('\n')
    .slice(1)) {
    const m = line.trim().match(/^(\S+)\s+(\S+)/);
    if (m) out[m[1]] = m[2];
  }
  return out;
}

const XCTRACE_SECTIONS = {Devices: 'online', 'Devices Offline': 'offline'};

/**
 * Parse `xcrun xctrace list devices`. Returns {online: [udid], offline: [udid]}.
 * The tool prints "== Devices ==", "== Devices Offline ==" and "== Simulators ==".
 */
export function parseXctraceDevices(text) {
  const out = {online: [], offline: []};
  let section = null;
  for (const line of String(text || '').split('\n')) {
    const h = line.match(/^==\s*(.+?)\s*==\s*$/);
    if (h) {
      section = XCTRACE_SECTIONS[h[1]] || null;
      continue;
    }
    const m = line.match(/\(([0-9A-Fa-f-]{20,})\)\s*$/);
    if (section && m) out[section].push(m[1]);
  }
  return out;
}

/** Parse `xcrun simctl list devices available -j`. Returns [{name, udid, state}]. */
export function parseSimctlDevices(json) {
  const out = [];
  const devices = (json && json.devices) || {};
  for (const list of Object.values(devices))
    for (const d of list || [])
      if (d.isAvailable !== false)
        out.push({name: d.name, udid: d.udid, state: d.state});
  return out;
}

/**
 * The presence of each policy device.
 * facts: {adb: {serial: state} | null, xctrace: {online, offline} | null,
 *         avds: [name] | null, simulators: [{name}] | null}
 * A null fact means the tool is not on this machine.
 * Returns [{device, label, kind, physical, required, present, detail}].
 */
export function presenceReport(broker, facts) {
  const required = new Set((broker.presence && broker.presence.devices) || []);
  return Object.entries(broker.devices || {}).map(([device, d]) => {
    const row = {
      device,
      label: d.label || device,
      kind: d.kind,
      physical: d.physical !== false,
      required: required.has(device),
      present: false,
      detail: '',
    };
    if (d.kind === 'android') {
      if (!facts.adb) row.detail = 'adb is not on this machine';
      else {
        const st = facts.adb[d.serial];
        row.present = st === 'device';
        row.detail = st
          ? `adb state: ${st}`
          : `serial ${d.serial} is not in adb devices`;
      }
    } else if (d.kind === 'ios') {
      if (!facts.xctrace) row.detail = 'xcrun xctrace is not on this machine';
      else if (facts.xctrace.online.includes(d.serial)) {
        row.present = true;
        row.detail = 'connected';
      } else if (facts.xctrace.offline.includes(d.serial))
        row.detail = 'paired, but offline (not attached, or locked)';
      else row.detail = `udid ${d.serial} is not paired with this Mac`;
    } else if (d.kind === 'android-emulator') {
      if (!facts.avds) row.detail = 'no AVD folder on this machine';
      else {
        row.present = facts.avds.includes(d.avd);
        row.detail = row.present
          ? `AVD ${d.avd} can boot`
          : `AVD ${d.avd} does not exist`;
        if (facts.adb && facts.adb[d.serial] === 'device')
          row.detail += ` (booted as ${d.serial})`;
      }
    } else if (d.kind === 'ios-sim') {
      if (!facts.simulators) row.detail = 'xcrun simctl is not on this machine';
      else {
        const match = String(d.match || 'iPhone');
        const hit = facts.simulators.find(s => s.name.includes(match));
        row.present = !!hit;
        row.detail = hit
          ? `simulator "${hit.name}" can boot (${hit.state})`
          : `no available simulator name contains "${match}"`;
      }
    } else row.detail = `unknown kind ${d.kind}`;
    return row;
  });
}

/** The argv of the owner-queue item for one missing physical device. */
export function ownerQueueArgs({row, run, bodyFile}) {
  return [
    'scripts/owner-queue.mjs',
    'ask',
    '--kind=action',
    `--run=${run}`,
    `--key=device-missing-${row.device}`,
    `--title=${row.label} is not attached`,
    `--body-file=${bodyFile}`,
  ];
}

/** The body of that owner-queue item. */
export function ownerQueueBody(row, checkedAt) {
  return [
    `The Device Broker presence check did not find the ${row.label} (${row.device}).`,
    '',
    `- Checked: ${checkedAt}`,
    `- Result: ${row.detail}`,
    '',
    'Do this:',
    '',
    `1. Connect the ${row.label} to the Mac with the USB cable.`,
    '2. Unlock the device. Accept the "trust this computer" prompt if it shows.',
    '3. Run `node scripts/device-lease.mjs presence` to check it again.',
    '',
    'The train and the Auditor need this device. The next presence run closes nothing by itself;',
    'answer the item when the device is back.',
    '',
  ].join('\n');
}

// --- helpers ----------------------------------------------------------------

function toMs(t) {
  return t instanceof Date ? t.getTime() : Number(t);
}

function iso(ms) {
  return new Date(ms).toISOString();
}
