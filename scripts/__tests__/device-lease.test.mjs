#!/usr/bin/env node
// @ai
//
// scripts/__tests__/device-lease.test.mjs
// ---------------------------------------
// The Device Broker (Graph v2, stream W4). The first part tests the pure rules in
// scripts/lib/device-lease.mjs. The second part runs scripts/device-lease.mjs with a
// state dir and a policy file in a new temporary folder, so no test reads the real
// leases or a real device. No test files an owner-queue item.
//
// Run:  node --test scripts/__tests__/device-lease.test.mjs
import {test} from 'node:test';
import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {mkdtempSync, readFileSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {dirname, join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {
  decideAcquire,
  decideRelease,
  emptyState,
  makeLease,
  ownerQueueArgs,
  parseAdbDevices,
  parseSimctlDevices,
  parseXctraceDevices,
  presenceReport,
  pruneState,
  staleReason,
  validateRequest,
} from '../lib/device-lease.mjs';

const SCRIPTS = join(dirname(fileURLToPath(import.meta.url)), '..');
const CLI = join(SCRIPTS, 'device-lease.mjs');

const T0 = Date.parse('2026-11-26T10:00:00Z');
const MIN = 60_000;
const alive = () => true;
const ctx = (now = T0, pidAlive = alive) => ({now, pidAlive});
const later = ms => new Date(T0 + ms).toISOString();

function req(over = {}) {
  return {
    id: 'L-new',
    holder: 'work order #1',
    device: 'pixel3',
    role: 'worker',
    pid: 100,
    minutes: 30,
    waitUntil: null,
    ...over,
  };
}

function held(role = 'worker', over = {}) {
  return {
    ...emptyState('pixel3'),
    lease: makeLease({
      id: 'L-held',
      holder: `${role} holder`,
      device: 'pixel3',
      role,
      pid: 200,
      now: T0 - MIN,
      minutes: 30,
    }),
    ...over,
  };
}

// --- pure rules -------------------------------------------------------------

test('a free device is granted, and the lease has every field', () => {
  const r = decideAcquire(emptyState('pixel3'), req(), ctx());
  assert.equal(r.decision, 'grant');
  assert.deepEqual(r.lease, {
    id: 'L-new',
    holder: 'work order #1',
    device: 'pixel3',
    role: 'worker',
    pid: 100,
    startedAt: '2026-11-26T10:00:00.000Z',
    expiresAt: '2026-11-26T10:30:00.000Z',
  });
  assert.equal(r.state.lease, r.lease);
});

test('a held device is refused without --wait, and the refusal names the holder', () => {
  const r = decideAcquire(held(), req(), ctx());
  assert.equal(r.decision, 'refuse');
  assert.equal(r.reason, 'held');
  assert.equal(r.blocker.holder, 'worker holder');
  assert.deepEqual(r.state.waiting, []);
});

test('PRIORITY: a train does not preempt a live worker lease; it waits', () => {
  const r = decideAcquire(
    held('worker'),
    req({
      id: 'L-train',
      holder: 'train',
      role: 'train',
      waitUntil: later(10 * MIN),
    }),
    ctx(),
  );
  assert.equal(r.decision, 'wait');
  assert.equal(r.state.lease.id, 'L-held', 'the worker keeps its lease');
  assert.equal(r.state.waiting.length, 1);
  assert.equal(r.state.waiting[0].role, 'train');
});

test('PRIORITY: a NEW worker is refused while a train waits, also with --wait', () => {
  const s1 = decideAcquire(
    held('worker'),
    req({
      id: 'L-train',
      holder: 'train',
      role: 'train',
      waitUntil: later(10 * MIN),
    }),
    ctx(),
  ).state;
  const r = decideAcquire(
    s1,
    req({id: 'L-w2', holder: 'work order #2', waitUntil: later(10 * MIN)}),
    ctx(T0 + 1000),
  );
  assert.equal(r.decision, 'refuse');
  assert.equal(r.reason, 'higher-role-waiting');
  assert.equal(r.blocker.role, 'train');
  assert.equal(
    r.state.waiting.length,
    1,
    'no waiting entry for the refused worker',
  );

  // An auditor is lower than the train too.
  const a = decideAcquire(
    s1,
    req({id: 'L-a', role: 'auditor'}),
    ctx(T0 + 1000),
  );
  assert.equal(a.reason, 'higher-role-waiting');
});

test('PRIORITY: a new worker is refused while a train waits, even when the device is free', () => {
  const s = {
    ...emptyState('pixel3'),
    waiting: [
      {
        id: 'L-train',
        holder: 'train',
        role: 'train',
        pid: 1,
        since: later(0),
        until: later(MIN),
      },
    ],
  };
  const r = decideAcquire(s, req(), ctx(T0 + 1000));
  assert.equal(r.decision, 'refuse');
  assert.equal(r.reason, 'higher-role-waiting');
});

test('PRIORITY: when the device frees, the waiting train gets it before a worker that waited first', () => {
  let s = held('auditor');
  s = decideAcquire(
    s,
    req({id: 'L-w', waitUntil: later(10 * MIN)}),
    ctx(),
  ).state;
  s = decideAcquire(
    s,
    req({
      id: 'L-t',
      holder: 'train',
      role: 'train',
      waitUntil: later(10 * MIN),
    }),
    ctx(T0 + 1000),
  ).state;
  s = decideRelease(s, {leaseId: 'L-held'}).state;
  // The worker polls first: the train is ahead of it.
  const w = decideAcquire(
    s,
    req({id: 'L-w', waitUntil: later(10 * MIN)}),
    ctx(T0 + 2000),
  );
  assert.equal(w.decision, 'wait');
  assert.equal(w.reason, 'queued');
  const t = decideAcquire(
    w.state,
    req({
      id: 'L-t',
      holder: 'train',
      role: 'train',
      waitUntil: later(10 * MIN),
    }),
    ctx(T0 + 3000),
  );
  assert.equal(t.decision, 'grant');
  assert.equal(t.lease.role, 'train');
  assert.deepEqual(
    t.state.waiting.map(x => x.id),
    ['L-w'],
  );
});

test('inside one role the earlier waiting entry gets the device first', () => {
  let s = held('worker');
  s = decideAcquire(
    s,
    req({id: 'L-a', waitUntil: later(10 * MIN)}),
    ctx(),
  ).state;
  s = decideAcquire(
    s,
    req({id: 'L-b', waitUntil: later(10 * MIN)}),
    ctx(T0 + 1000),
  ).state;
  s = decideRelease(s, {leaseId: 'L-held'}).state;
  assert.equal(
    decideAcquire(
      s,
      req({id: 'L-b', waitUntil: later(10 * MIN)}),
      ctx(T0 + 2000),
    ).decision,
    'wait',
  );
  assert.equal(
    decideAcquire(
      s,
      req({id: 'L-a', waitUntil: later(10 * MIN)}),
      ctx(T0 + 2000),
    ).decision,
    'grant',
  );
});

test('a waiting request that runs out of wait leaves the line', () => {
  let s = held('worker');
  s = decideAcquire(s, req({id: 'L-w', waitUntil: later(MIN)}), ctx()).state;
  assert.equal(s.waiting.length, 1);
  const r = decideAcquire(
    s,
    req({id: 'L-w', waitUntil: later(MIN)}),
    ctx(T0 + 2 * MIN),
  );
  assert.equal(r.decision, 'refuse');
  assert.equal(r.state.waiting.length, 0);
});

test('STALE: an expired lease is removed and reported, and the request gets the device', () => {
  const s = held('train');
  const r = decideAcquire(s, req(), ctx(T0 + 40 * MIN));
  assert.equal(r.decision, 'grant');
  assert.deepEqual(
    r.removed.map(x => [x.type, x.entry.id, x.reason]),
    [['lease', 'L-held', 'expired']],
  );
});

test('STALE: a lease whose pid is dead is removed', () => {
  const r = decideAcquire(
    held('train'),
    req(),
    ctx(T0, pid => pid !== 200),
  );
  assert.equal(r.decision, 'grant');
  assert.equal(r.removed[0].reason, 'pid-dead');
});

test('STALE: a lease with no pid ends only at its time limit', () => {
  const lease = makeLease({
    id: 'x',
    holder: 'h',
    device: 'd',
    role: 'worker',
    pid: null,
    now: T0,
    minutes: 5,
  });
  assert.equal(
    staleReason(
      lease,
      ctx(T0 + MIN, () => false),
    ),
    null,
  );
  assert.equal(
    staleReason(
      lease,
      ctx(T0 + 5 * MIN, () => false),
    ),
    'expired',
  );
});

test('STALE: a waiting train whose pid is dead no longer blocks a worker', () => {
  const s = {
    ...emptyState('pixel3'),
    waiting: [
      {
        id: 'L-t',
        holder: 'train',
        role: 'train',
        pid: 9,
        since: later(0),
        until: later(MIN),
      },
    ],
  };
  const r = decideAcquire(
    s,
    req(),
    ctx(T0, pid => pid !== 9),
  );
  assert.equal(r.decision, 'grant');
  assert.equal(r.removed[0].type, 'waiting');
  assert.equal(
    pruneState(
      s,
      ctx(T0, () => false),
    ).state.waiting.length,
    0,
  );
});

test('release by id or by holder; a wrong id releases nothing', () => {
  const s = held('worker');
  assert.equal(decideRelease(s, {leaseId: 'nope'}).released, null);
  assert.equal(decideRelease(s, {leaseId: 'L-held'}).released.id, 'L-held');
  const byHolder = decideRelease(s, {holder: 'worker holder'});
  assert.equal(byHolder.released.id, 'L-held');
  assert.equal(byHolder.state.lease, null);
});

test('validateRequest checks the device, the role, the minutes and the wait', () => {
  const broker = {
    devices: {pixel3: {}},
    priority: ['train', 'auditor', 'worker'],
    defaultMinutes: 60,
    maxMinutes: 240,
  };
  const ok = validateRequest(
    {holder: 'h', device: 'pixel3', role: 'train'},
    broker,
  );
  assert.equal(ok.ok, true);
  assert.equal(ok.fields.minutes, 60);
  assert.equal(ok.fields.waitSeconds, 0);
  const bad = validateRequest(
    {holder: '', device: 'x', role: 'boss', minutes: '999', wait: '-1'},
    broker,
  );
  assert.equal(bad.ok, false);
  assert.equal(bad.errors.length, 5);
});

// --- presence (pure) --------------------------------------------------------

const BROKER = {
  devices: {
    pixel3: {label: 'Pixel 3', kind: 'android', serial: 'P3', physical: true},
    a10s: {
      label: 'Galaxy A10s',
      kind: 'android',
      serial: 'A10',
      physical: true,
    },
    iphone: {
      label: 'test iPhone',
      kind: 'ios',
      serial: '00008130-001675D43E98001C',
      physical: true,
    },
    'android-emulator': {
      label: 'Android emulator',
      kind: 'android-emulator',
      avd: 'qariah_pixel_7',
      serial: 'emulator-5554',
      physical: false,
    },
    'ios-sim': {
      label: 'iOS simulator',
      kind: 'ios-sim',
      match: 'iPhone',
      physical: false,
    },
  },
  priority: ['train', 'auditor', 'worker'],
  defaultMinutes: 60,
  maxMinutes: 240,
  waitPollSeconds: 1,
  presence: {
    devices: ['pixel3', 'a10s', 'iphone', 'android-emulator', 'ios-sim'],
  },
};

test('parseAdbDevices reads the serial and the state', () => {
  const out = parseAdbDevices(
    'List of devices attached\nP3\tdevice\nA10\tunauthorized\n\n',
  );
  assert.deepEqual(out, {P3: 'device', A10: 'unauthorized'});
});

test('parseXctraceDevices splits connected and offline devices', () => {
  const text = [
    '== Devices ==',
    'Mac (31DC62B0-A023-5764-AC39-46DD6010AE1B)',
    '',
    '== Devices Offline ==',
    'iPhone (27.2.1) (00008130-001675D43E98001C)',
    '',
    '== Simulators ==',
    'iPhone 17e Simulator (26.5) (D8FB3652-B4E8-448D-A53A-3E348B723E6F)',
  ].join('\n');
  const out = parseXctraceDevices(text);
  assert.deepEqual(out.offline, ['00008130-001675D43E98001C']);
  assert.deepEqual(out.online, ['31DC62B0-A023-5764-AC39-46DD6010AE1B']);
});

test('presenceReport: an unauthorized phone and an offline iPhone are missing', () => {
  const rows = presenceReport(BROKER, {
    adb: {P3: 'device', A10: 'unauthorized'},
    xctrace: {online: [], offline: ['00008130-001675D43E98001C']},
    avds: ['qariah_pixel_7'],
    simulators: parseSimctlDevices({
      devices: {
        'ios-18': [
          {
            name: 'iPhone 16 Pro',
            udid: 'u',
            state: 'Shutdown',
            isAvailable: true,
          },
        ],
      },
    }),
  });
  const by = Object.fromEntries(rows.map(r => [r.device, r]));
  assert.equal(by.pixel3.present, true);
  assert.equal(by.a10s.present, false);
  assert.match(by.a10s.detail, /unauthorized/);
  assert.equal(by.iphone.present, false);
  assert.match(by.iphone.detail, /offline/);
  assert.equal(by['android-emulator'].present, true);
  assert.equal(by['ios-sim'].present, true);
});

test('presenceReport: a missing tool makes the device missing, with the reason', () => {
  const rows = presenceReport(BROKER, {
    adb: null,
    xctrace: null,
    avds: null,
    simulators: null,
  });
  assert.ok(rows.every(r => !r.present && r.detail));
});

test('ownerQueueArgs has the kind, the run, and a key that dedupes repeat runs', () => {
  const args = ownerQueueArgs({
    row: {device: 'a10s', label: 'Galaxy A10s'},
    run: 'presence',
    bodyFile: 'b.md',
  });
  assert.deepEqual(args, [
    'scripts/owner-queue.mjs',
    'ask',
    '--kind=action',
    '--run=presence',
    '--key=device-missing-a10s',
    '--title=Galaxy A10s is not attached',
    '--body-file=b.md',
  ]);
});

// --- the CLI ----------------------------------------------------------------

function sandbox() {
  const base = mkdtempSync(join(tmpdir(), 'device-lease-'));
  const policy = join(base, 'policy.json');
  writeFileSync(policy, JSON.stringify({deviceBroker: BROKER}));
  return {
    base,
    env: {
      ...process.env,
      // A Claude Code shell sets CLAUDECODE=1, which changes the pid default of acquire.
      CLAUDECODE: '',
      QARIAH_DEVICE_LEASE_DIR: join(base, 'leases'),
      QARIAH_DEVICE_POLICY: policy,
    },
  };
}

function cli(box, ...args) {
  return spawnSync(process.execPath, [CLI, ...args], {
    env: box.env,
    encoding: 'utf8',
  });
}

test('CLI: acquire, refuse with exit 3, list, release', () => {
  const box = sandbox();
  const a = cli(
    box,
    'acquire',
    '--holder=work order #7',
    '--device=pixel3',
    '--minutes=5',
    '--role=worker',
  );
  assert.equal(a.status, 0, a.stderr);
  const id = a.stdout.trim();
  assert.match(id, /^L-/);
  const lease = JSON.parse(
    readFileSync(join(box.base, 'leases', 'pixel3.json'), 'utf8'),
  ).lease;
  assert.equal(lease.pid, process.pid, 'acquire records the pid of its caller');

  const b = cli(
    box,
    'acquire',
    '--holder=train',
    '--device=pixel3',
    '--minutes=5',
    '--role=train',
    '--json',
  );
  assert.equal(b.status, 3);
  assert.equal(JSON.parse(b.stdout).blocker.holder, 'work order #7');

  const l = cli(box, 'list', '--json');
  assert.equal(JSON.parse(l.stdout).entries[0].id, id);

  assert.equal(cli(box, 'release', `--lease=${id}`).status, 0);
  assert.equal(cli(box, 'release', `--lease=${id}`).status, 1);
});

test('CLI: in a Claude Code shell, acquire records no pid by default (#1234)', () => {
  const box = sandbox();
  box.env.CLAUDECODE = '1';
  const a = cli(
    box,
    'acquire',
    '--holder=agent',
    '--device=pixel3',
    '--minutes=5',
    '--role=worker',
  );
  assert.equal(a.status, 0, a.stderr);
  const lease = JSON.parse(
    readFileSync(join(box.base, 'leases', 'pixel3.json'), 'utf8'),
  ).lease;
  assert.equal(lease.pid, null, 'the time limit ends the lease');
  const p = cli(
    box,
    'acquire',
    '--holder=other',
    '--device=a10s',
    '--minutes=5',
    '--role=worker',
    `--pid=${process.pid}`,
  );
  assert.equal(p.status, 0, p.stderr);
  const l2 = JSON.parse(
    readFileSync(join(box.base, 'leases', 'a10s.json'), 'utf8'),
  ).lease;
  assert.equal(l2.pid, process.pid, 'an explicit --pid still wins');
});

test('CLI: a stale lease is removed on the next call, and the call says so', () => {
  const box = sandbox();
  assert.equal(
    cli(
      box,
      'acquire',
      '--holder=gone',
      '--device=a10s',
      '--minutes=5',
      '--role=train',
      '--pid=999999',
    ).status,
    0,
  );
  const r = cli(
    box,
    'acquire',
    '--holder=next',
    '--device=a10s',
    '--minutes=5',
    '--role=worker',
  );
  assert.equal(r.status, 0);
  assert.match(
    r.stderr,
    /removed stale lease .* of gone on a10s: its pid 999999 is dead/,
  );
});

test('CLI: run releases the lease on exit and returns the exit code of the command', () => {
  const box = sandbox();
  const r = cli(
    box,
    'run',
    '--holder=t',
    '--device=ios-sim',
    '--minutes=1',
    '--role=worker',
    '--',
    'sh',
    '-c',
    'echo "$QARIAH_DEVICE_LEASE"; exit 7',
  );
  assert.equal(r.status, 7);
  assert.match(r.stdout, /^L-/);
  const state = JSON.parse(
    readFileSync(join(box.base, 'leases', 'ios-sim.json'), 'utf8'),
  );
  assert.equal(state.lease, null);
});

test('CLI: run is refused with exit 3 while the device is held', () => {
  const box = sandbox();
  cli(
    box,
    'acquire',
    '--holder=h',
    '--device=ios-sim',
    '--minutes=5',
    '--role=train',
  );
  const r = cli(
    box,
    'run',
    '--holder=t',
    '--device=ios-sim',
    '--minutes=1',
    '--role=worker',
    '--',
    'true',
  );
  assert.equal(r.status, 3);
});

test('CLI: usage errors exit 2', () => {
  const box = sandbox();
  assert.equal(cli(box, 'acquire', '--device=nope').status, 2);
  assert.equal(
    cli(box, 'run', '--holder=t', '--device=ios-sim', '--role=worker').status,
    2,
  );
});
