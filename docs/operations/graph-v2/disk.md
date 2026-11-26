# Graph v2 — W1 Disk: the Disk Janitor

Owner decision D3 A (2026-11-26): "the Disk Janitor, and one audit of the space that has no
name; hardware after the audit". The contract is `docs/operations/graph-v2.md`, section
"Disk Janitor". This file is the note of the W1 stream.

## Why

- The auto-sprint stopped at its 28 GB disk floor on 11-13, 11-14, 11-16, 11-17 and
  probably 11-25. The Auditor had 9 to 18 GB free on four of six nights.
- On 2026-11-26 at 16:00Z the data volume had 19 GB free.
- `node scripts/disk-purge.mjs --dry-run` freed only 0.2 GB. It keeps each tree where "a
  process runs in the tree", and most of those processes were idle desktop sessions
  (`claude`, `disclaimer`, `zsh`, `sleep`), not builds.

## The parts

| Part | File |
|---|---|
| The janitor (node built-ins only) | `scripts/disk-janitor.mjs` |
| Its settings | the `janitor` block of `docs/operations/auto-sprint-policy.json` |
| The LaunchAgent template | `scripts/disk-janitor.plist.template` |
| The program of the LaunchAgent | `scripts/disk-janitor-launch.sh` (the install script copies it) |
| The install script | `scripts/install-disk-janitor.sh` |
| The tests | `scripts/__tests__/disk-janitor.test.mjs` |

Commands:

```bash
node scripts/disk-janitor.mjs --dry-run          # list each action, each keep and the reason
node scripts/disk-janitor.mjs                    # do rules 1a and 1b, report 1c, ask once a week
node scripts/disk-janitor.mjs --if-below=40      # act only below 40 GB free
node scripts/disk-janitor.mjs --if-below         # act only below janitor.lowWaterGB
node scripts/disk-janitor.mjs --no-ask           # do not file the owner-queue item
node scripts/disk-janitor.mjs --dry-run --json   # one JSON object on stdout
```

## What it deletes

The janitor deletes only by rules 1a and 1b. Before each removal it prints a line with the
path, the size and the reason (`removing the worktree … — why: …`, `deleting … — why: …`).

### Rule 1a — the worktree reaper

It removes a worktree with `git worktree remove` (never `--force`) when all of these are true:

1. The pull requests of its branch are all MERGED or CLOSED (`gh pr list --head <branch> --state all`).
   A branch with no pull request stays.
2. `git status` shows no tracked change.
3. Each file that git does not track is regenerable output, the session state of the tree
   (`.claude/.run-state/`), a Finder file, or a copy of a local file that the main checkout
   also has (`.env.local`, `android/local.properties`, `ios/.xcode.env.local`, the export
   options). A top-level `build/` folder holds records, so it keeps the tree.
4. Every commit is on origin, or HEAD is the head commit of one of the pull requests (GitHub
   keeps it as `refs/pull/<n>/head`).
5. The tree is not locked (`git worktree lock`).
6. No process has its cwd or an open file in the tree. A live `claude` process keeps the
   tree, because its session can resume.
7. No other worktree is inside the tree.
8. No file, commit or desktop-app session changed or used the tree in the last
   `janitor.reapQuietHours` (24 h). This rule protects a session whose process has its cwd
   in another folder: an agent of a session that started in `~/claude` has no process in
   its tree.
9. It is not the main checkout, the task tree (`$QARIAH_TASKS_TREE`) or the tree that runs
   the janitor.

Before the removal it moves the store builds and the native debug symbols to
`~/qariah-releases/saved-builds/<tree>/<build>/`, as `disk-purge.mjs` does. It removes
each symlink at a regenerable path (for example `node_modules`), so git never follows one.
The branch stays.

### Rule 1b — the build-output purge

In each worktree but the main checkout, the task tree and the tree that runs it, it deletes
`android/app/build`, `android/app/.cxx`, `android/build`, `ios/build` and
`modules/*/android/{build,.cxx}`, when all of these are true:

1. No build process has its cwd or an open file in the tree. A build process is `java`
   (Gradle and its daemons), `gradle`, `clang`, `ninja`, `cmake`, `aapt2`, `xcodebuild`,
   `xcrun`, `swift-frontend`, `pod`, `ruby` and the other names in `BUILD_COMMANDS`, or a
   node process of Metro or Expo.
2. An idle process does not keep the tree: `claude`, `disclaimer`, a shell, `sleep`. A
   process of another kind (for example `adb`) does not keep the tree either.
3. No process at all has its cwd or an open file in the folder itself.
4. Nothing in the folder changed in the last `janitor.quietMinutes` (60 min).
5. Git tracks no file in the folder, and the folder is not a symlink.

It also deletes the DerivedData of the app workspace (`Qariah.xcworkspace`,
`Bayaan.xcworkspace`) of such a tree, or of a tree that is gone, when no `xcodebuild` runs.
It looks in Xcode's DerivedData folder and in the user temp folder
(`getconf DARWIN_USER_TEMP_DIR`), where a `-derivedDataPath` build can put it. It saves
the store builds and the native debug symbols first.

## What it never deletes

Rule 1c. The janitor never deletes a simulator device, a simulator runtime, the simulator
caches, a cache of a tool, an app's data or a system folder. It lists each candidate with
its size and the command, in the log and in the dry run:

- each simulator runtime with no device and no use in `janitor.runtimeIdleDays` (30 d);
- the simulator dyld caches of a runtime that is not installed, or of another macOS build;
- unavailable simulator devices, and the data of each big simulator that is shut down;
- Xcode's shared module cache, the Xcode archives, the Jest cache;
- the Gradle caches of old Gradle versions and the Gradle transforms;
- the VM images of the Claude desktop app and the OrbStack disk image.

When free space is still below `janitor.lowWaterGB` after rules 1a and 1b, it files one
owner-queue `decision` item with the list (`node scripts/owner-queue.mjs ask --kind=decision
--key=disk-janitor-owner-deletes`). It files at most one item in `janitor.askEveryDays`
(7 d), and only when the candidates hold `janitor.askMinGB` or more. The state file is
`~/Library/Application Support/qariah-disk-janitor/owner-ask.json`. A dry run and
`--no-ask` file nothing. The owner replies with the item numbers. An agent session then
runs the command of each item that the owner names. A command with `sudo`, or with no
command line, is the owner's to do.

## The free-space number

The janitor, `scripts/disk-floor.sh`, `scripts/run-start.sh` and `scripts/run-end.sh` read
one number:

```bash
df -k "$HOME" 2>/dev/null | awk 'NR==2 {print int($4 / 1024 / 1024)}'
```

- It is the Available column of `df` for the volume of `$HOME`, the data volume
  (`/System/Volumes/Data`), in GiB (1024³ bytes), rounded down. `df -g` shows the same
  number.
- On APFS each volume of a container shares the free space of the container. So this number
  is also the "Container Free Space" of `diskutil info /System/Volumes/Data`. On 2026-11-26
  `df -k` gave 21,478,604 KB and `diskutil` gave 21,994,029,056 bytes: the same space.
- `diskutil` prints decimal GB (22.0 GB for 20 GiB), and Finder adds purgeable space. So
  Finder and `diskutil` show a bigger number. The floors and the low-water mark use the
  `df` number.
- The janitor prints sizes in GiB too (its "GB" is 1024³ bytes, as in `disk-purge.mjs`).
- `scripts/__tests__/disk-janitor.test.mjs` fails when one of the shell readers changes the
  command. Change all four together.

## The low-water trigger

The LaunchAgent `org.qariah.disk-janitor` runs the janitor every `janitor.intervalMinutes`
(30 min) with `--if-below`. The janitor reads `janitor.lowWaterGB` (40 GB) from the policy
file of the task tree, and acts only below it. 40 GB is above the 28 GB build floor, so the
janitor acts before a build stops at the floor.

- The LaunchAgent runs the janitor from the task tree (`$QARIAH_TASKS_TREE`, default
  `~/claude/.qariah-tasks`), never from `~/claude/qariah-v2` (CLAUDE.md, always-on rules).
  `scripts/run-start.sh` moves the task tree to `origin/qariah-main`, so a merged change
  reaches the janitor at the next scheduled run.
- Until the janitor is in the task tree, each run writes one line and does nothing.
- A lock folder (`~/Library/Application Support/qariah-disk-janitor/run.lock`) stops two runs
  at the same time. A manual run and a LaunchAgent run use the same lock. A lock of a process
  that is gone, or older than 6 h, is taken over.
- The program of the LaunchAgent is a copy of `scripts/disk-janitor-launch.sh` in
  `~/Library/Application Support/qariah-disk-janitor/launch.sh`.

Install, or install again after a change of the template, the interval or the node version:

```bash
bash scripts/install-disk-janitor.sh
launchctl list | grep org.qariah.disk-janitor
```

Uninstall:

```bash
bash scripts/install-disk-janitor.sh --uninstall
```

The uninstall keeps the log and `owner-ask.json`. Delete them by hand if you want.

Start one run now (for a test):

```bash
launchctl kickstart "gui/$(id -u)/org.qariah.disk-janitor"
```

## How to read the log

The log is `~/Library/Logs/qariah-disk-janitor.log`. A log bigger than 5 MB moves to
`qariah-disk-janitor.log.1`. Each line of the janitor starts with `disk-janitor:`.

| Line | Meaning |
|---|---|
| `disk-janitor: <time> — <n> GB free …` | The start of a run, with the free space and the low-water mark. |
| `… is not below <n> GB: nothing to do` | Free space is above the mark. The run did nothing. |
| `kept <path> (rule 1a): <reason>` | The reaper keeps this worktree, and why. |
| `kept <path> (rule 1b): <reason>` | The purge keeps this folder, and why. |
| `removing the worktree <path> (<n> GB) — why: …` | The reaper starts to remove this tree. The lines below it say what it saved and whether git removed it. |
| `deleting <path> (<n> GB) — why: …` | The purge starts to delete this folder. |
| `  saved <file> to <path>` | A store build or a symbol file moved to `~/qariah-releases/saved-builds/`. |
| `  kept it: …` | The janitor stopped this removal at the last check (for example, a process started in the tree). |
| `rules 1a and 1b: … GB (du) freed` | The total of the run. |
| `report (rule 1c, never deleted): …` | A candidate for the owner, with its size and command. |
| `filed the owner-queue decision item #<n>` / `no owner-queue item: <reason>` | The weekly owner item. |
| `free before <n> GB, after <n> GB` | The `df` number at the start and at the end. |
| `disk-janitor-launch: … has no scripts/disk-janitor.mjs yet` | The task tree does not have the janitor yet. |

## The run of 2026-11-26

1. The dry run (16:31Z) found 0 worktrees and 38 build-output folders, 18.2 GB (du).
   Each merged worktree had a live `claude` session or a change in the last 24 h, so the
   reaper kept it.
2. The real run (16:31Z to 16:32Z, `--no-ask`, rules 1a and 1b only) deleted the 38 folders.
   It moved the native debug symbols of build 4963 to
   `~/qariah-releases/saved-builds/update-prompt-e0e606/4963/` first.
3. `df -g /System/Volumes/Data`: **22 GB free before, 39 GB free after.**
4. The big items: the DerivedData of the removed tree `fix-surah-landing` in the user temp
   folder (`qariah-sim-dd`, 11.4 GB), the DerivedData of the removed tree
   `qariah-v2-auto-2026-11-24` (3.2 GB), and `android/app/build` (2.7 GB) and
   `android/app/.cxx` (0.4 GB) of `update-prompt-e0e606`, where only an idle session ran.
5. A second dry run found no action for rules 1a and 1b.

## The audit of the space that has no name (2026-11-26)

### The method

- `du -x -k -d 3 /System/Volumes/Data` and deeper `du -x` runs on `~/Library`, `~/claude` and
  `/private/var`, without `sudo`, from 16:10Z to 16:20Z (before the run above).
- `du -x` stays on one file system. So it skips each mount: the devicefs view of the phones,
  the mounted simulator runtimes and the other APFS volumes.
- All sizes are GiB (1024³ bytes).

### The numbers

The data volume used **403.5 GiB** (`df -k`; `diskutil` says 433.3 GB decimal). `du -x`
named **287.5 GiB**. **116 GiB had no name.**

The named space:

| Folder | GiB | Notes |
|---|---:|---|
| `~/Library` | 71.7 | Application Support 28.5 (the Claude app's `vm_bundles` 18.9, MacWhisper models 2.0); Developer 23.1 (CoreSimulator devices 15.3, Xcode 7.8: DerivedData 4.8, Archives 2.9); Caches 9.1; Android SDK 8.9 (system images 4.2, NDK 2.4) |
| `~/claude` | 65.9 | worktrees under `qariah-v2/.claude/worktrees` 26.3, `.scratch` 17.5, the main `node_modules` 7.1, `recitation-timings` 5.1, `Obsidian` 2.1 |
| `/System/Library/AssetsV2` | 39.8 | four iOS simulator runtime assets of 7.9 to 8.5 each (33.3) |
| `/private/var/folders` | 18.6 | the user temp folder: `qariah-sim-dd` 11.4 (deleted by the run), `jest_dx` 3.1, a Chrome code-sign clone 1.4 |
| `/Library/Developer` | 15.8 | simulator dyld caches 13.5 (3.0 to 3.5 for each of four runtimes), Command Line Tools 1.9 |
| `/Applications` | 12.2 | |
| `~/qariah-releases` | 9.5 | |
| `~/.gradle`, `~/.android`, `~/.claude`, `~/.cache` | 7.4, 6.5, 6.1, 5.7 | the AVDs are 6.5 (tablet 4.0, Pixel 7 2.5) |
| `/opt/homebrew`, `/private/tmp` | 6.1, 5.5 | |

Two measures that are wrong without `-x`:

- `~/Library/Developer/CoreDevice/DeviceFS` shows 86 GB with plain `du`. It is a devicefs
  mount of the phones, not disk space.
- `/Library/Developer/CoreSimulator/Cryptex` shows 25 GB with plain `du`. It holds the
  mount points of the runtime images, and `du -x` gives 0. The bytes are in
  `/System/Library/AssetsV2`.

Facts on the simulators:

- `xcrun simctl runtime list` lists three disk images (iOS 18.2, 18.6, 26.5), but
  `AssetsV2` holds four assets. The fourth is iOS 18.4 (build 22E238, 8.5 GiB). It is
  mounted from its asset, so `simctl runtime list` does not show it, and
  `xcrun simctl list runtimes` does.
- iOS 18.4 and iOS 18.6 have no device, and iOS 18.6 has no "Last Used At". With their dyld
  caches each one holds about 12 GiB.

### The space with no name: 116 GiB

- **The OrbStack disk image: 17.1 GiB.** `du` cannot read its Group Container, but `stat`
  of the known path works: `~/Library/Group Containers/HUAQ24HBR6.dev.orbstack/data/data.img`
  has 35,878,232 blocks of 512 bytes (its sparse size is 8 TB). It changed last on
  2026-05-05, and OrbStack does not run. The janitor now reports it (rule 1c).
- **About 99 GiB in folders that `du` cannot read** without `sudo` or Full Disk Access:
  - `~/Library/Containers` (833 apps) and `~/Library/Group Containers` (159): the privacy
    rules of macOS (TCC) block them, also for `sudo`;
  - `~/Library/CloudStorage` (the Google Drive and Proton Drive files on this Mac), and parts
    of `~/Library/Application Support` and `~/Library/Caches`;
  - folders that only root reads: `/System/Volumes/Data/.Spotlight-V100`, `.fseventsd`,
    `.DocumentRevisions-V100`, parts of `/private/var/db`, and the temp folders of root and
    the system users in `/private/var/folders`.
- No local Time Machine snapshot holds space: `tmutil listlocalsnapshots /` and
  `diskutil apfs listSnapshots disk3s5` list none.
- `du` counts an APFS clone at full size for each copy. So the named total can be too big,
  and the space with no name can be more than 116 GiB.

### The rest needs the owner

The rest needs Full Disk Access, and the root folders also need `sudo`. I did not run
`sudo`. The owner runs these read-only commands:

1. Give the Terminal app Full Disk Access: System Settings > Privacy & Security > Full Disk
   Access > Terminal. `sudo` alone does not pass the privacy check.
2. Measure the whole data volume (read-only):

   ```bash
   sudo du -x -k -d 3 /System/Volumes/Data 2>/dev/null | sort -rn | head -60 | awk -F'\t' '{printf "%7.1f GiB  %s\n", $1/1048576, $2}'
   ```

3. Only the app containers (Full Disk Access, no `sudo`):

   ```bash
   du -x -k -d 1 ~/Library/Containers ~/Library/Group\ Containers ~/Library/CloudStorage 2>/dev/null | sort -rn | head -30 | awk -F'\t' '{printf "%7.1f GiB  %s\n", $1/1048576, $2}'
   ```

I ran the same `du` commands without `sudo` and without Full Disk Access. I did not check
them with either.

### What the audit says for the hardware decision

- The janitor takes the disk from about 20 GB to about 40 GB free when no build runs, but it
  cannot keep 40 GB free by itself: it acts only on build output and merged trees.
- About 74 GiB of owner candidates have a name today: the Claude app's VM images 18.9, the
  OrbStack image 17.1, the iOS 18.4 and iOS 18.6 runtimes about 24, the Gradle transforms 3.6,
  the Jest cache 3.1, a shut-down simulator 3.1, the Xcode archives 2.9 and the module cache
  1.6. The weekly owner-queue item lists them.
- The 99 GiB that no tool here can read is the biggest unknown. Run the commands above
  before a decision on new hardware.

## Tests

`node --test scripts/__tests__/disk-janitor.test.mjs` (19 tests) checks:

- the idle-process rule: an idle `claude`, `zsh` or `sleep` does not keep build output; a
  `java` process with a lock file in the tree does; `adb` with an open file keeps only that
  folder;
- the reaper: merged or closed + clean + on origin = remove (also HEAD = the PR head);
  open, no PR, dirty, untracked, unpushed, locked, a live session, a recent change, a
  desktop-app session, a nested tree, a detached HEAD, a failed `gh` = keep;
- the real run: the "removing … why" line comes before the removal, the branch and the
  symlink target stay, the symbols are saved, and a process that starts after the plan
  keeps its tree;
- the dry run: nothing is deleted and nothing is filed;
- the free-space number, the lock, the weekly owner-queue rule, the install script (a valid
  plist, idempotent, `--uninstall`, it refuses a task tree in the main checkout) and the
  launcher.
