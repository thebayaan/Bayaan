#!/usr/bin/env node
// @ai
//
// scripts/device-lease.mjs — the Device Broker (Graph v2, stream W4).
// ---------------------------------------------------------------------------
// One broker gives the phones, the emulator and the simulators to one holder at a time.
// The rules (priority, stale leases, the line of waiting requests) are pure functions in
// scripts/lib/device-lease.mjs. This file does the I/O. Docs:
// docs/operations/graph-v2/W4-device-broker.md.
//
//   node scripts/device-lease.mjs acquire --holder=<work order #n | task> --device=<id> \
//        --minutes=<n> --role=train|auditor|worker [--wait=<seconds>] [--pid=<n>|none] [--json]
//   node scripts/device-lease.mjs release --lease=<id> | --holder=<h> --device=<id> [--json]
//   node scripts/device-lease.mjs list [--json]
//   node scripts/device-lease.mjs presence [--json] [--file-owner-queue] [--run=<task>] [--dry-run]
//   node scripts/device-lease.mjs run --holder=<h> --device=<id> --minutes=<n> --role=<r> \
//        [--wait=<seconds>] -- <cmd> [args...]
//
// The devices come from the `deviceBroker` block of docs/operations/auto-sprint-policy.json.
// `acquire` records the pid of its parent process (the caller's shell), or `--pid`. In a
// Claude Code shell (CLAUDECODE=1) it records no pid by default, as `--pid=none`.
// `presence --dry-run` prints the owner-queue command for each missing physical device and
// files nothing; it keeps the body file, so the printed command can run.
// `--pid=none` makes a lease that only its time limit ends. `run` records its own pid, runs
// the command, and releases the lease on every exit. For an Android device, `run` wraps the
// command in scripts/with-device-lock.sh --serial=<serial> --label=<holder>.
//
// State: one JSON file per device in ${QARIAH_DEVICE_LEASE_DIR:-<main checkout>/.claude/.device-leases}.
// The main checkout is the parent of `git rev-parse --git-common-dir`, so every worktree
// shares one state. Each read-modify-write holds an atomic `mkdir` lock for that device, and
// each write goes to a temporary file first and then a rename.
//
// Exit 0 = done (acquire: granted; presence: all present). 1 = error. 2 = usage error.
// 3 = acquire not granted. 4 = presence: at least one device is missing.

import {execFileSync, spawn, spawnSync} from 'node:child_process';
import {
  existsSync,
  mkdirSync,
  mkdtempSync,
  readdirSync,
  readFileSync,
  renameSync,
  rmSync,
  statSync,
  writeFileSync,
} from 'node:fs';
import {homedir, tmpdir} from 'node:os';
import {dirname, join, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {randomBytes} from 'node:crypto';
import {
  decideAcquire,
  decideRelease,
  emptyState,
  normalizeState,
  ownerQueueArgs,
  ownerQueueBody,
  parseAdbDevices,
  parseSimctlDevices,
  parseXctraceDevices,
  presenceReport,
  pruneState,
  refusalText,
  staleReason,
  staleText,
  validateRequest,
} from './lib/device-lease.mjs';

const REPO = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const POLICY =
  process.env.QARIAH_DEVICE_POLICY ||
  join(REPO, 'docs/operations/auto-sprint-policy.json');
const EXIT = {ok: 0, error: 1, usage: 2, refused: 3, missing: 4};

// --- arguments --------------------------------------------------------------

const argv = process.argv.slice(2);
const cmd = argv[0];
const dash = argv.indexOf('--');
const flagArgs = dash === -1 ? argv.slice(1) : argv.slice(1, dash);
const passthrough = dash === -1 ? [] : argv.slice(dash + 1);
const flags = {};
for (const a of flagArgs) {
  const m = a.match(/^--([a-z-]+)(?:=(.*))?$/s);
  if (!m) usage(`unknown argument '${a}'`);
  flags[m[1]] = m[2] === undefined ? true : m[2];
}
const JSON_OUT = flags.json === true;

function usage(msg) {
  if (msg) console.error(`device-lease: ${msg}`);
  console.error(
    [
      'usage:',
      '  device-lease.mjs acquire --holder=<h> --device=<id> --minutes=<n> --role=train|auditor|worker [--wait=<s>] [--pid=<n>|none] [--json]',
      '  device-lease.mjs release --lease=<id> | --holder=<h> --device=<id> [--json]',
      '  device-lease.mjs list [--json]',
      '  device-lease.mjs presence [--json] [--file-owner-queue] [--run=<task>] [--dry-run]',
      '  device-lease.mjs run --holder=<h> --device=<id> --minutes=<n> --role=<r> [--wait=<s>] -- <cmd> [args...]',
    ].join('\n'),
  );
  process.exit(EXIT.usage);
}

// --- policy and state dir ---------------------------------------------------

function readBroker() {
  const policy = JSON.parse(readFileSync(POLICY, 'utf8'));
  if (!policy.deviceBroker)
    throw new Error(`no deviceBroker block in ${POLICY}`);
  return policy.deviceBroker;
}

function stateDir() {
  if (process.env.QARIAH_DEVICE_LEASE_DIR)
    return process.env.QARIAH_DEVICE_LEASE_DIR;
  const common = execFileSync('git', ['rev-parse', '--git-common-dir'], {
    cwd: REPO,
    encoding: 'utf8',
  }).trim();
  return join(dirname(resolve(REPO, common)), '.claude', '.device-leases');
}

// --- locks and atomic writes ------------------------------------------------

const LOCK_STALE_MS = 30_000;
const LOCK_WAIT_MS = 15_000;

/* global SharedArrayBuffer, Atomics -- Node globals; the shared ESLint env is the RN app's */
function sleepSync(ms) {
  Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, ms);
}

function pidAlive(pid) {
  try {
    process.kill(pid, 0);
    return true;
  } catch (e) {
    return e.code === 'EPERM';
  }
}

/** Run fn while this process holds the mkdir lock of one device. */
function withDeviceLock(dir, device, fn) {
  mkdirSync(dir, {recursive: true});
  const lock = join(dir, `${device}.lock`);
  const start = Date.now();
  for (;;) {
    try {
      mkdirSync(lock);
      break;
    } catch (e) {
      if (e.code !== 'EEXIST') throw e;
    }
    let owner = NaN;
    try {
      owner = Number(readFileSync(join(lock, 'pid'), 'utf8'));
    } catch {
      /* the owner has not written its pid yet */
    }
    let age = 0;
    try {
      age = Date.now() - statSync(lock).mtimeMs;
    } catch {
      continue; // the lock went away
    }
    if ((owner && !pidAlive(owner)) || age > LOCK_STALE_MS) {
      rmSync(lock, {recursive: true, force: true});
      continue;
    }
    if (Date.now() - start > LOCK_WAIT_MS)
      throw new Error(
        `the state lock ${lock} stays held (pid ${owner || '?'})`,
      );
    sleepSync(50);
  }
  try {
    writeFileSync(join(lock, 'pid'), String(process.pid));
    return fn();
  } finally {
    rmSync(lock, {recursive: true, force: true});
  }
}

function statePath(dir, device) {
  return join(dir, `${device}.json`);
}

function readState(dir, device) {
  try {
    return normalizeState(
      device,
      JSON.parse(readFileSync(statePath(dir, device), 'utf8')),
    );
  } catch (e) {
    if (e.code === 'ENOENT') return emptyState(device);
    console.error(
      `device-lease: ${statePath(
        dir,
        device,
      )} is not valid JSON; it starts empty`,
    );
    return emptyState(device);
  }
}

function writeState(dir, device, state) {
  const file = statePath(dir, device);
  const tmp = `${file}.tmp-${process.pid}-${randomBytes(3).toString('hex')}`;
  writeFileSync(tmp, JSON.stringify(state, null, 2) + '\n');
  renameSync(tmp, file);
}

/** Read, change and write the state of one device under its lock. */
function update(dir, device, change) {
  return withDeviceLock(dir, device, () => {
    const before = readState(dir, device);
    const out = change(before);
    writeState(dir, device, out.state);
    return out;
  });
}

function reportStale(device, removed) {
  for (const r of removed)
    console.error(`device-lease: ${staleText(device, r)}`);
}

// --- acquire ----------------------------------------------------------------

function leaseId() {
  return `L-${Date.now().toString(36)}-${randomBytes(3).toString('hex')}`;
}

function parsePid(value, fallback) {
  if (value === undefined) return fallback;
  if (value === 'none') return null;
  const n = Number(value);
  if (!Number.isInteger(n) || n < 1)
    usage('--pid must be a process id or "none"');
  return n;
}

/**
 * Ask for the device until it is granted, refused, or the wait ends.
 * Returns {decision, lease?, result}.
 */
async function acquireLoop(broker, dir, fields, pid) {
  const id = leaseId();
  const waitUntil =
    fields.waitSeconds > 0
      ? new Date(Date.now() + fields.waitSeconds * 1000).toISOString()
      : null;
  const pollMs = (broker.waitPollSeconds || 5) * 1000;
  const ctx = () => ({now: Date.now(), pidAlive, priority: broker.priority});
  let told = false;
  for (;;) {
    const result = update(dir, fields.device, state =>
      decideAcquire(state, {...fields, id, pid, waitUntil}, ctx()),
    );
    reportStale(fields.device, result.removed);
    if (result.decision !== 'wait') return result;
    if (!told) {
      const b = result.blocker;
      console.error(
        `device-lease: ${fields.device} is busy (${b.holder}, ${b.role}); ${fields.holder} waits up to ${fields.waitSeconds}s`,
      );
      told = true;
    }
    await new Promise(r => setTimeout(r, pollMs));
  }
}

/** Remove the waiting entry of an id (a waiting process that stops). */
function leaveLine(dir, device, id) {
  try {
    update(dir, device, state => decideRelease(state, {leaseId: id}));
  } catch {
    /* a stale entry goes away on the next call */
  }
}

async function cmdAcquire() {
  const broker = readBroker();
  const v = validateRequest(flags, broker);
  if (!v.ok) usage(v.errors.join('; '));
  const dir = stateDir();
  // In a Claude Code shell (CLAUDECODE=1) each Bash call has its own shell, which dies at
  // the end of the call: a lease bound to it goes stale at once, and another run can take
  // the device in the middle of a test (2026-11-27, the Pixel 3 in the AUTH run of #1143).
  // There the default is "none": the time limit ends the lease, or `release` does.
  const pid = parsePid(
    flags.pid,
    process.env.CLAUDECODE === '1' ? null : process.ppid,
  );
  const result = await acquireLoop(broker, dir, v.fields, pid);
  return printAcquire(v.fields.device, result);
}

function printAcquire(device, result) {
  const removed = result.removed.map(r => ({...r, device}));
  if (result.decision === 'grant') {
    if (JSON_OUT)
      console.log(
        JSON.stringify({granted: true, lease: result.lease, removed}, null, 2),
      );
    else console.log(result.lease.id);
    return EXIT.ok;
  }
  if (JSON_OUT)
    console.log(
      JSON.stringify(
        {
          granted: false,
          reason: result.reason,
          blocker: result.blocker,
          removed,
        },
        null,
        2,
      ),
    );
  else console.log(refusalText(device, result));
  return EXIT.refused;
}

// --- release ----------------------------------------------------------------

function cmdRelease() {
  const broker = readBroker();
  const dir = stateDir();
  const leaseIdFlag = typeof flags.lease === 'string' ? flags.lease : null;
  const holder = typeof flags.holder === 'string' ? flags.holder : null;
  let devices;
  if (leaseIdFlag) devices = Object.keys(broker.devices);
  else if (holder && typeof flags.device === 'string') {
    if (!broker.devices[flags.device])
      usage(`unknown device '${flags.device}'`);
    devices = [flags.device];
  } else usage('release needs --lease=<id>, or --holder=<h> and --device=<id>');
  for (const device of devices) {
    if (!existsSync(statePath(dir, device))) continue;
    const out = update(dir, device, state =>
      decideRelease(state, {leaseId: leaseIdFlag, holder}),
    );
    if (out.released) {
      if (JSON_OUT)
        console.log(JSON.stringify({released: out.released}, null, 2));
      else
        console.log(
          `released ${out.released.id} (${out.released.holder} on ${device})`,
        );
      return EXIT.ok;
    }
  }
  if (JSON_OUT) console.log(JSON.stringify({released: null}, null, 2));
  else console.log('no lease matches; nothing to release');
  return EXIT.error;
}

// --- list -------------------------------------------------------------------

function cmdList() {
  const broker = readBroker();
  const dir = stateDir();
  const ctx = {now: Date.now(), pidAlive};
  const rows = [];
  const removedAll = [];
  const known = new Set(Object.keys(broker.devices));
  const onDisk = existsSync(dir)
    ? readdirSync(dir)
        .filter(f => f.endsWith('.json'))
        .map(f => f.slice(0, -5))
    : [];
  for (const device of [...new Set([...known, ...onDisk])]) {
    if (!existsSync(statePath(dir, device))) continue;
    update(dir, device, s => {
      // Show each entry as it was, then remove the stale ones.
      for (const lease of s.lease ? [s.lease] : [])
        rows.push({
          type: 'lease',
          device,
          ...lease,
          stale: staleReason(lease, ctx),
        });
      for (const w of s.waiting)
        rows.push({type: 'waiting', device, ...w, stale: staleReason(w, ctx)});
      const p = pruneState(s, ctx);
      removedAll.push(...p.removed.map(r => ({...r, device})));
      return p;
    });
  }
  if (JSON_OUT) {
    console.log(
      JSON.stringify(
        {stateDir: dir, entries: rows, removed: removedAll},
        null,
        2,
      ),
    );
    return EXIT.ok;
  }
  if (rows.length === 0) console.log(`no leases (${dir})`);
  for (const r of rows) {
    const status = r.stale ? `STALE (${r.stale})` : 'live';
    if (r.type === 'lease')
      console.log(
        `${r.device}\t${r.id}\t${r.holder}\t${r.role}\tpid ${
          r.pid ?? 'none'
        }\tuntil ${r.expiresAt}\t${status}`,
      );
    else
      console.log(
        `${r.device}\twaiting ${r.id}\t${r.holder}\t${r.role}\tsince ${r.since}\tuntil ${r.until}\t${status}`,
      );
  }
  for (const r of removedAll) console.log(staleText(r.device, r));
  return EXIT.ok;
}

// --- presence ---------------------------------------------------------------

function tryRun(file, args) {
  const r = spawnSync(file, args, {encoding: 'utf8', timeout: 30_000});
  if (r.error || r.status !== 0) return null;
  return r.stdout;
}

function adbPath() {
  const sdk = process.env.ANDROID_HOME || process.env.ANDROID_SDK_ROOT;
  const candidates = [
    process.env.ADB,
    sdk && join(sdk, 'platform-tools', 'adb'),
    join(homedir(), 'Library', 'Android', 'sdk', 'platform-tools', 'adb'),
  ].filter(Boolean);
  return candidates.find(p => existsSync(p)) || 'adb';
}

function gatherFacts() {
  const adbText = tryRun(adbPath(), ['devices']);
  const xc =
    process.platform === 'darwin'
      ? tryRun('xcrun', ['xctrace', 'list', 'devices'])
      : null;
  const simText =
    process.platform === 'darwin'
      ? tryRun('xcrun', ['simctl', 'list', 'devices', 'available', '-j'])
      : null;
  const avdDir =
    process.env.ANDROID_AVD_HOME || join(homedir(), '.android', 'avd');
  let avds = null;
  try {
    avds = readdirSync(avdDir)
      .filter(f => f.endsWith('.ini'))
      .map(f => f.slice(0, -4));
  } catch {
    /* no AVD folder */
  }
  let simulators = null;
  try {
    simulators = simText ? parseSimctlDevices(JSON.parse(simText)) : null;
  } catch {
    /* bad simctl output */
  }
  return {
    adb: adbText == null ? null : parseAdbDevices(adbText),
    xctrace: xc == null ? null : parseXctraceDevices(xc),
    avds,
    simulators,
  };
}

function cmdPresence() {
  const broker = readBroker();
  const checkedAt = new Date().toISOString().replace(/\.\d{3}Z$/, 'Z');
  const rows = presenceReport(broker, gatherFacts());
  const missing = rows.filter(r => r.required && !r.present);
  const run = typeof flags.run === 'string' ? flags.run : 'device-presence';
  const dry = flags['dry-run'] === true;
  const filing = [];
  // A dry run shows the owner-queue commands also without --file-owner-queue.
  if (flags['file-owner-queue'] === true || dry) {
    const physical = missing.filter(r => r.physical);
    const bodyDir = physical.length
      ? mkdtempSync(join(tmpdir(), 'device-presence-'))
      : null;
    for (const row of physical) {
      const bodyFile = join(bodyDir, `${row.device}.md`);
      writeFileSync(bodyFile, ownerQueueBody(row, checkedAt));
      const args = ownerQueueArgs({row, run, bodyFile});
      const entry = {device: row.device, command: ['node', ...args]};
      if (dry) entry.dryRun = true;
      else {
        const r = spawnSync('node', args, {cwd: REPO, encoding: 'utf8'});
        entry.exit = r.status;
        entry.output = (r.stdout || '').trim();
        if (r.status !== 0) entry.error = (r.stderr || '').trim();
      }
      filing.push(entry);
    }
    if (bodyDir && !dry) rmSync(bodyDir, {recursive: true, force: true});
  }
  const ok = missing.length === 0;
  if (JSON_OUT)
    console.log(
      JSON.stringify(
        {
          ok,
          checkedAt,
          devices: rows,
          missing: missing.map(r => r.device),
          ownerQueue: filing,
        },
        null,
        2,
      ),
    );
  else {
    for (const r of rows)
      console.log(
        `${r.present ? 'PRESENT' : r.required ? 'MISSING' : 'absent '}\t${
          r.device
        }\t${r.label}\t${r.detail}`,
      );
    for (const f of filing)
      console.log(
        `${f.dryRun ? 'would run' : 'ran'}: ${f.command
          .map(shellQuote)
          .join(' ')}`,
      );
  }
  return ok ? EXIT.ok : EXIT.missing;
}

function shellQuote(s) {
  return /^[\w@%+=:,./-]+$/.test(s) ? s : `'${s.replace(/'/g, `'\\''`)}'`;
}

// --- run --------------------------------------------------------------------

async function cmdRun() {
  if (passthrough.length === 0) usage('run needs a command after --');
  const broker = readBroker();
  const v = validateRequest(flags, broker);
  if (!v.ok) usage(v.errors.join('; '));
  const dir = stateDir();
  const device = broker.devices[v.fields.device];
  const result = await acquireLoop(broker, dir, v.fields, process.pid);
  if (result.decision !== 'grant') {
    console.error(`device-lease: ${refusalText(v.fields.device, result)}`);
    return EXIT.refused;
  }
  const lease = result.lease;
  console.error(
    `device-lease: ${lease.id} granted to ${lease.holder} on ${v.fields.device} until ${lease.expiresAt}`,
  );

  let released = false;
  const release = () => {
    if (released) return;
    released = true;
    leaveLine(dir, v.fields.device, lease.id);
  };

  const android =
    device.kind === 'android' || device.kind === 'android-emulator';
  const [file, ...args] = android
    ? [
        join(REPO, 'scripts', 'with-device-lock.sh'),
        `--serial=${device.serial}`,
        `--label=${lease.holder}`,
        '--',
        ...passthrough,
      ]
    : passthrough;
  const env = {
    ...process.env,
    QARIAH_DEVICE_LEASE: lease.id,
    QARIAH_DEVICE_ID: v.fields.device,
  };
  if (device.serial) env.QARIAH_DEVICE_SERIAL = device.serial;

  return await new Promise(done => {
    const child = spawn(file, args, {stdio: 'inherit', env});
    const forward = sig => () => child.kill(sig);
    const handlers = {
      SIGINT: forward('SIGINT'),
      SIGTERM: forward('SIGTERM'),
      SIGHUP: forward('SIGHUP'),
    };
    for (const [sig, h] of Object.entries(handlers)) process.on(sig, h);
    process.on('exit', release);
    child.on('error', e => {
      console.error(`device-lease: cannot start ${file}: ${e.message}`);
      release();
      done(127);
    });
    child.on('exit', (code, signal) => {
      release();
      const SIG = {SIGHUP: 1, SIGINT: 2, SIGTERM: 15, SIGKILL: 9};
      done(code ?? 128 + (SIG[signal] || 1));
    });
  });
}

// --- main -------------------------------------------------------------------

async function main() {
  switch (cmd) {
    case 'acquire':
      return cmdAcquire();
    case 'release':
      return cmdRelease();
    case 'list':
      return cmdList();
    case 'presence':
      return cmdPresence();
    case 'run':
      return cmdRun();
    case '-h':
    case '--help':
    case undefined:
      return usage();
    default:
      return usage(`unknown command '${cmd}'`);
  }
}

main().then(
  code => process.exit(code),
  e => {
    console.error(`device-lease: ${e.message}`);
    process.exit(EXIT.error);
  },
);
