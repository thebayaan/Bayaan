<!-- PR title: test: the expo-sqlite mock removes its temp folders -->
<!-- Branch: chore/jest-sqlite-mock-cleanup, base: develop -->
## Summary

The Jest mock of `expo-sqlite` (`test-utils/mockExpoSqlite.ts`) makes a folder in the system temp directory with `mkdtempSync`, at import (line 6) and on every `resetDatabases()` (line 28). It never removes one. A suite that loads the mock in its own module registry (`jest.isolateModules`) gets a folder for each test. So every local Jest run adds folders to `$TMPDIR` that nothing removes. CI does not show it, because CI runners are thrown away.

Measured on `develop` with the 12 suites that load the mock: **89 folders (51 MB) left after one run. With this PR: 0.** The size grows with the data the suites write. A downstream fork whose tafseer suites import a 44 MB database in every test saw about 1 GB per full run, and 34 GB in 11 days on one Mac.

I split this out of the dev-tooling PR (branch `chore/dev-tooling-fixes`) because it touches test infrastructure only.

## Fix

- The mock makes its folder on first use (`databaseDir()` or the first `openDatabaseAsync()`), not at import. After the last reset, no empty folder stays.
- `resetDatabases()` closes the handles and then removes the folder (`fs.rmSync(dir, {recursive: true, force: true})`). It removes only a folder that the mock made: a folder that a caller gave to `useDatabaseDir()` stays (the relaunch step of `populate.golden.ts` uses that).
- A process `exit` handler cannot do this job. In a Jest test, `process` is a copy, and its `exit` event never fires (jest-util `createProcessObject` leaves the real event listeners out). So each suite that loads the mock in its own registry must reset that instance. The three suites that did not now reset it in `afterEach`: `TafseerDbService.characterization`, `tafseerStore.characterization` and `verseAnnotationsStore.units`. The other isolated suites (`annotationWriteQueue`, `notesMigration`, `upgrade.golden`) already reset theirs.
- `scripts/golden-dbs/populate.golden.ts` copied the database files after `resetDatabases()`, which now removes them. It now closes the handles, copies the files, and resets at the end of the test.

The exported API of the mock does not change.

## Tests

- `test-utils/__tests__/mockExpoSqlite.test.ts`, 3 new cases:
  - after two resets, the first and the second folder are gone and the current one exists;
  - a reset removes the database files with the folder;
  - a reset keeps a folder that the caller gave to `useDatabaseDir()`.
  The first two fail on `develop`; the third passes on both.
- The 12 suites that load the mock: 12 of 12 pass (138 tests), with `TMPDIR` pointed at an empty folder. `expo-sqlite-*` folders left: 89 (51 MB) on `develop`, 0 on this branch.

## Verification

- `npx tsc --noEmit` (with `NODE_OPTIONS=--max-old-space-size=8192`): no errors.
- Jest: the 12 suites above. I did not run the full suite on this branch.
- `prettier --check` (3.8.1, the lockfile version): clean on all six files. ESLint: no errors or warnings on all six files.
- Golden script: not run on this branch. A downstream fork ran `scripts/golden-dbs/generate.sh` with the same change to a byte-identical `populate.golden.ts`, against the `v2.3.0` release in both variants: it passed, left 0 folders, and the tables, row counts and skipped notes equalled the run before the change.

## Checklist

- [x] Ran prettier on all changed files
- [x] Ran `npx tsc --noEmit`: no new type errors
- [x] Branch targets `develop`
- [x] No `console.log` debug statements left in
- [x] AI assistance used: yes, the AI-written blocks are marked with `// @ai`

🤖 Generated with [Claude Code](https://claude.com/claude-code)
