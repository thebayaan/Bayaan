# Upstream PR draft: the Jest expo-sqlite mock removes its temp folders

**Status:** a draft only. Nothing is pushed or posted. The owner reads it first.

| Item | Value |
|---|---|
| Target | `thebayaan/Bayaan`, base `develop` |
| Qariah source | Sprint 48, Task 2, TECH_DEBT #317 (commit on `sprint-48-qariah-listen-notifications`) |
| Upstream branch | not made yet; cut it from `upstream/develop` and cherry-pick the Task 2 commit |
| Files | `test-utils/mockExpoSqlite.ts`, `test-utils/__tests__/mockExpoSqlite.test.ts`, `scripts/golden-dbs/populate.golden.ts`, `services/tafseer/__tests__/TafseerDbService.characterization.test.ts`, `store/__tests__/tafseerStore.characterization.test.ts`, `store/__tests__/verseAnnotationsStore.units.test.ts` |
| Parity | Four files were identical to `upstream/develop` before this change (`mockExpoSqlite.ts`, its test, `populate.golden.ts`, the units test). The two tafseer tests differ from upstream in 2 and 6 lines (Qariah expectations for the bundled Ibn Kathir, id `169`). The edits of this change are in other hunks, so a cherry-pick should apply cleanly. Check it. |
| TypeScript | `NODE_OPTIONS=--max-old-space-size=8192 npx tsc --noEmit`: exit 0 |
| Jest | Full suite with `BAYAAN_OVERLAY_DB_DIR=bundled`: 358 suites pass (1 skipped), 4,085 tests pass (2 skipped). The new cases: 3, and 2 of them fail on the old mock. |
| Folders left in `$TMPDIR` | The 31 suites that load the mock: 89 folders (805 MB) before, 0 after. Full suite: 0 after. |
| Golden script | `scripts/golden-dbs/generate.sh` flow, run against the `v2.3.0` release in both variants (second launch and first launch): passes, 0 folders left. Tables, row counts and skipped notes equal the run before the change. Two digests (`translation_metadata`, `tafseer_metadata`) change on every run, before and after. |

## Before you push

1. Delete the text `Qariah (TECH_DEBT #317): ` from the five comments that start with it. Upstream does not use these ids. The files are: `test-utils/mockExpoSqlite.ts`, `scripts/golden-dbs/populate.golden.ts`, the two tafseer tests, and `store/__tests__/verseAnnotationsStore.units.test.ts`.
2. Rename the branch to an upstream prefix, for example `fix/jest-sqlite-mock-temp-folders`.
3. Run `bash scripts/rfc-leak-check.sh <worktree> upstream/develop <PR text>` and push only when it exits 0 (`CONTRIBUTING-QARIAH.md`, "Upstreaming workflow").
4. Check the format with the prettier version of the upstream lockfile (`node node_modules/prettier/bin/prettier.cjs --check <files>`).

## What differs from the task text

- **No `process.on('exit')` handler.** The task asked for one. It cannot work in Jest: Jest gives each test file a copy of `process` that does not hold the event listeners of the real process (`jest-util`, `createProcessObject`: `_events` is on the blacklist). I proved it with a test that registers an `exit` handler: the handler never ran. The mock makes the folder on first use instead, so a reset leaves no empty folder behind.
- **Four extra files.** The mock alone cannot stop the leak. `populate.golden.ts` reads the database files after `resetDatabases()` and now fails with `ENOENT`. Three tests load the mock in an isolated module registry (`jest.isolateModules`) for each test, so each test gets its own mock instance that nobody resets. These three made 12 of the 44 MB folders, and 22 more small ones, in each run.

## Diff stat

```
 scripts/golden-dbs/populate.golden.ts                                    |  5 ++-
 services/tafseer/__tests__/TafseerDbService.characterization.test.ts     | 11 +++-
 store/__tests__/tafseerStore.characterization.test.ts                    | 11 +++-
 store/__tests__/verseAnnotationsStore.units.test.ts                      |  5 ++
 test-utils/__tests__/mockExpoSqlite.test.ts                              | 46 +++++++-
 test-utils/mockExpoSqlite.ts                                             | 26 ++++--
 6 files changed, 96 insertions(+), 8 deletions(-)
```

## PR title

```
test: the expo-sqlite mock removes its temp folders
```

## PR body

Paste everything below the line.

---

## What does this PR do?

The Jest mock of `expo-sqlite` (`test-utils/mockExpoSqlite.ts`) makes a folder in the system temp directory with `mkdtempSync`. It never removes the folder. Each `resetDatabases()` call made one more folder. A test file that loads the mock in a new module registry (`jest.isolateModules`) got one folder for each test.

Each full local `jest` run left about 90 folders, about 1 GB. On one development Mac, 8,260 folders (34 GB) piled up in 11 days, and the disk was nearly full. CI does not show this, because CI runners are thrown away.

Fix:

- The mock makes its folder on first use (`databaseDir()` or the first `openDatabaseAsync()`), not at import. After the last reset, no empty folder stays.
- `resetDatabases()` closes the handles and then removes the folder with `fs.rmSync(dir, {recursive: true, force: true})`. It removes only a folder that the mock made. A folder that a caller gave to `useDatabaseDir()` stays.
- A process `exit` handler would not help. In a Jest test, `process` is a copy, and its `exit` event never fires. So each test that loads the mock in its own registry must reset it. The three tests that do this now reset their instance in `afterEach`: `TafseerDbService.characterization`, `tafseerStore.characterization` and `verseAnnotationsStore.units`.
- `scripts/golden-dbs/populate.golden.ts` copied the database files after `resetDatabases()`. It now closes the handles, copies the files, and resets at the end of the test.

The exported API of the mock does not change.

## Type of change

- Chore (test tooling)

## Testing

- `test-utils/__tests__/mockExpoSqlite.test.ts` has 3 new cases:
  - After two resets, the first and the second folder no longer exist, and the current folder exists.
  - A reset removes the database files with the folder.
  - A reset keeps a folder that the caller gave to `useDatabaseDir()`.
  - The first two fail on the old mock.
- Folders in the temp directory, before and after one run of the 31 suites that load the mock: 89 folders (805 MB) before the change, 0 after. A full `jest` run: 0 after.
- The golden script (`scripts/golden-dbs/generate.sh`) still works. I ran its Jest config against a release checkout in both variants. The tables, the row counts and the skipped notes equal the run before the change.
- Full suite: all suites pass, `tsc --noEmit` exits 0.
