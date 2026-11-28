# W4 — the Device Broker

Status: first version, 2026-11-26. Contract: `docs/operations/graph-v2.md`, section "Device Broker".

## What it does

The Device Broker gives each test device to one holder at a time. A holder is a work order
(`work order #123`) or a scheduled task name. The devices are the Pixel 3, the Galaxy A10s,
the test iPhone, the Android emulator and an iOS simulator.

- A lease has a holder, a device, a role, a pid, a start time and an expiry.
- The broker reads the devices from the `deviceBroker` block of
  `docs/operations/auto-sprint-policy.json`. No script holds a serial.
- The state is one JSON file for each device, in
  `${QARIAH_DEVICE_LEASE_DIR:-<main checkout>/.claude/.device-leases}`. The main checkout is
  the parent of `git rev-parse --git-common-dir`, so all worktrees share one state.
- Each read-modify-write holds an atomic `mkdir` lock for the device. Each write goes to a
  temporary file first, then a rename.
- `scripts/with-device-lock.sh` stays the low-level lock for one Android device. The broker
  calls it in `run`. Old callers of the lock still work.

Code: `scripts/device-lease.mjs` (the CLI) and `scripts/lib/device-lease.mjs` (the pure rules).
Tests: `scripts/__tests__/device-lease.test.mjs` (`node --test`).

## The commands

```bash
# Get a lease. Exit 0 prints the lease id. Exit 3 prints who holds the device, and until when.
node scripts/device-lease.mjs acquire --holder="work order #123" --device=pixel3 \
  --minutes=30 --role=worker [--wait=600] [--pid=<n>|none] [--json]

# Give it back.
node scripts/device-lease.mjs release --lease=L-mwxsm3bt-1da6f8
node scripts/device-lease.mjs release --holder="work order #123" --device=pixel3

# Every lease and waiting entry, live or stale. The call then removes the stale ones.
node scripts/device-lease.mjs list [--json]

# Is each device there? Exit 0 = all present, 4 = at least one is missing.
node scripts/device-lease.mjs presence [--json] [--file-owner-queue] [--run=<task>] [--dry-run]

# The usual way: get the lease, run the command, release the lease on every exit.
node scripts/device-lease.mjs run --holder="work order #123" --device=pixel3 \
  --minutes=30 --role=worker [--wait=600] -- maestro --device 8BNX1CU9Z test .maestro/flows/smoke/
```

Device ids: `pixel3`, `a10s`, `iphone`, `android-emulator`, `ios-sim`. Roles: `train`,
`auditor`, `worker`. `--minutes` defaults to `defaultMinutes` (60) and has a maximum of
`maxMinutes` (240).

Exit codes: 0 done, 1 error (also: `release` found no lease), 2 usage error, 3 not granted,
4 a device is missing. `run` returns the exit code of the command.

### `run`

- For `pixel3`, `a10s` and `android-emulator`, `run` executes
  `scripts/with-device-lock.sh --serial=<serial> --label=<holder> -- <cmd...>`. The lock
  exports `ANDROID_SERIAL`. Maestro does not read it: pass `maestro --device <serial>` too.
- For `iphone` and `ios-sim`, `run` executes the command as it is.
- The command gets `QARIAH_DEVICE_LEASE` (the lease id), `QARIAH_DEVICE_ID` (the device id)
  and `QARIAH_DEVICE_SERIAL` (the serial, when the device has one).
- `run` records its own pid in the lease. It forwards SIGINT, SIGTERM and SIGHUP to the
  command, and it releases the lease when the command exits.
- `run` does not extend a lease. Give `--minutes` that covers the whole command. After the
  expiry, the broker can give the device to another holder. The `with-device-lock.sh` lock
  still protects an Android device while the command runs.

### The pid of a lease

A lease is stale when its pid is dead. `acquire` records the pid of its parent process (the
shell that called it). A Claude Bash call starts a new shell for each call, so that shell
dies at the end of the call. Thus:

- In a skill, use `run`. It holds the lease for the life of the command.
- If you must use `acquire` across several Bash calls, pass `--pid=none`. The time limit then
  ends the lease. Call `release` when you are done.
- In a Claude Code shell (`CLAUDECODE=1`), `acquire` records no pid by default, as
  `--pid=none` (work order #1234). On 2026-11-27 a lease bound to a dead Bash shell went
  stale during the AUTH run of #1143 on the Pixel 3, so another run could take the phone.

### `presence`

- The Pixel 3 and the Galaxy A10s: `adb devices`. Only the state `device` counts as present.
  `unauthorized` and `offline` are missing.
- The test iPhone: `xcrun xctrace list devices`. Only the section `== Devices ==` counts. A
  paired iPhone in `== Devices Offline ==` is missing.
- The emulator: the AVD (`avd` in the policy) exists in `${ANDROID_AVD_HOME:-~/.android/avd}`.
  It must be available to boot, not booted.
- The iOS simulator: `xcrun simctl list devices available` has a device whose name contains
  `match` ("iPhone"). It must be available to boot, not booted.
- `--file-owner-queue` files ONE owner-queue item for each missing physical device:
  `node scripts/owner-queue.mjs ask --kind=action --run=<task> --key=device-missing-<device> --title="<label> is not attached" --body-file=<file>`.
  The key makes a repeat run update the open item, not file a new one. `--run` defaults to
  `device-presence`.
- `--dry-run` prints those commands and files nothing. It keeps the body file, so you can run
  the printed command.
- A missing emulator or simulator makes the exit code 4, but it does not file an item: an
  agent can repair it.
- The contract says that `presence` runs each morning and before the train. This PR does not
  start that schedule.

## The priority rule

1. The order is train > auditor > worker.
2. No request takes a device from a live lease. A train does not preempt a worker: it waits
   until the worker releases the device or the lease goes stale.
3. A request that cannot get the device waits up to `--wait` seconds. The broker records a
   "waiting" entry for it. Without `--wait`, the request is refused at once (exit 3).
4. While a request of a higher role waits, the broker refuses each NEW request of a lower role
   at once, also with `--wait` and also when the device is free. A request that already waits
   stays in the line.
5. When the device is free, the highest role that waits gets it. Inside one role, the earliest
   entry gets it.

The tests that start with `PRIORITY:` in `scripts/__tests__/device-lease.test.mjs` cover each
part of this rule.

## Stale entries

- A lease is stale when it is past its expiry, or when its pid is dead.
- A waiting entry is stale when it is past its wait limit, or when its pid is dead.
- The next call on that device (`acquire`, `run`, `list`) removes each stale entry and
  prints one line for it on stderr (`list` prints it on stdout), for example:
  `removed stale lease L-… of work order #12 on pixel3: its pid 4242 is dead`.

## How a skill calls it

A skill that drives a device wraps its device commands in `run`:

```bash
# The train (qariah-sprint-run) on the Pixel 3, with a wait of up to 20 minutes.
node scripts/device-lease.mjs run --holder="auto-sprint 2026-11-26" --device=pixel3 \
  --minutes=45 --role=train --wait=1200 -- maestro --device 8BNX1CU9Z test .maestro/flows/smoke/

# A worker on the iPhone: no wait. Exit 3 means "busy"; the worker does other work.
node scripts/device-lease.mjs run --holder="work order #123" --device=iphone \
  --minutes=20 --role=worker -- node scripts/iphone/run.mjs …
```

- Read the serial from the policy, not from the skill text:
  `node -e "console.log(require('./docs/operations/auto-sprint-policy.json').deviceBroker.devices.pixel3.serial)"`.
- Before a train, run `node scripts/device-lease.mjs presence --file-owner-queue --run=<task>`.
  On exit 4, the train skips the device cases of the missing device and says so.
