<!-- PR title: chore(dev): version derive ignores test tags and cwd; tsc heap; issue template front matter -->
<!-- Branch: chore/dev-tooling-fixes, base: develop -->
## Summary

Three small developer-tooling fixes, one commit each. None changes app code.

1. `scripts/generate-version.js`: a build from `develop` gets the marketing version `2.3.0-1809-test`, and the derive reads the git repo of the shell's cwd, not of the script.
2. `tsconfig.json`: `npx tsc --noEmit` runs out of heap with the default Node heap, because the program loads large JSON trees that no TypeScript file imports.
3. `.github/ISSUE_TEMPLATE/*.md`: the front matter is never closed, so GitHub reads no template and applies no label.

The Jest `expo-sqlite` mock temp-folder leak is in a separate PR (branch `chore/jest-sqlite-mock-cleanup`), because it touches test infrastructure only.

## 1. Version derive

`app.config.js` takes `version` from `generate-version.js`, and `verify-version-sync.js` compares the native files with it.

**Test tag.** `git describe --tags --abbrev=0 --match "v[0-9]*.[0-9]*.[0-9]*" …` takes the nearest matching tag. The glob `*` also matches `-1809-test`, so on the `develop` tip (`5a813e23`, tagged `v2.3.0-1809-test`):

```
$ git describe --tags --abbrev=0 --match "v[0-9]*.[0-9]*.[0-9]*" --match "[0-9]*.[0-9]*.[0-9]*" develop
v2.3.0-1809-test
$ … --exclude '*-*' develop
v2.3.0
```

So every build from `develop` gets `2.3.0-1809-test` as its marketing version. App Store Connect refuses that string in `CFBundleShortVersionString`, and `verify-version-sync --fix` writes it. The describe now passes `--exclude '*-*'`. `v2.3.0-1809-test` is the only tag with a hyphen in the repo, so no release tag is lost.

**cwd.** `safeExec()` ran `execSync('git …')` in `process.cwd()`. `verify-version-sync.js` reads `Info.plist` and `build.gradle` from `path.join(__dirname, '..')`, but it spawned the generator with the caller's cwd. Run from a shell in another checkout (for example another git worktree), it compared two different trees, and `--fix` wrote the other tree's version and build number into this one. A downstream fork built a release AAB with the wrong `versionCode` and version this way, and caught it only before the upload. Git now runs as `git -C <repo root of the script>` through `execFileSync` (so a path with spaces needs no quoting), and `verify-version-sync.js` spawns the generator with `cwd: REPO`.

## 2. tsc heap

`include` has `**/*.json` and `exclude` had only `node_modules`. So tsc loaded every JSON file under `ios/Pods`, the native build dirs, and the 23 MB of rewayah source text in `scripts/rewayah/sources` (the `.mjs` build scripts read it; no TypeScript file imports it). The exclude list now names these trees. An imported JSON file stays in the program whatever the exclude says.

Measured on this branch with `tsc --noEmit --extendedDiagnostics`, Node 24 (default heap 4,288 MB), in a checkout with no `ios/Pods` and no build dirs:

| Config | Files | Lines of JSON | Memory | Result |
|---|---|---|---|---|
| `develop` | 4,079 | 872,334 | 4,780 MB (with an 8 GB heap) | default heap: `FATAL ERROR: … JavaScript heap out of memory` |
| this PR | 4,068 | 267,711 | 4,132 MB | exit 0 with the default heap |

`tsc --listFilesOnly` before and after differs only in the 11 JSON files of `scripts/rewayah/sources`; no source file leaves the program. In a downstream checkout with `ios/Pods` and the build dirs present, the native-tree part of the exclude alone removed 591 JSON files and about 90 MB. CI runs tsc with `--max-old-space-size=8192` (`lint.yml`); this change keeps a local `npx tsc --noEmit` (the step in `CONTRIBUTING.md`) within the default heap.

The same commit adds `.kotlin/` to `android/.gitignore`. The Kotlin 2 Gradle plugin writes session data there, and it shows as untracked after a local Android build.

## 3. Issue templates

Both templates start with `---`, a blank line, then `## name: …`, and never close the front matter. GitHub reads no template: the GraphQL field `repository.issueTemplates` returns `[]` for this repo, and a fork with the closed front matter returns both templates with their labels. The five newest issues (#381, #324, #323, #293, #242) carry no label. Only the front matter changes. GitHub reads the templates from the default branch, so this takes effect when `develop` reaches `main`.

## Tests

- New `scripts/__tests__/generate-version-tags.test.js`: a throwaway repo with `v2.3.0` and a nearer `v2.3.0-1809-test`; the derive must give `2.3.0`. It fails on `develop`.
- New `scripts/__tests__/generate-version-cwd.test.js`: runs the derive from a foreign repo (tag `v99.98.97`) and from a directory outside any repo, and compares with a run from the repo root. Both comparisons fail on `develop`. The checks also hold in a shallow CI clone (count 1, no tags).
- `scripts/__tests__/verify-version-sync.test.js`: unchanged, passes.

## Verification

- `npx tsc --noEmit` with the default heap: exit 0, no errors (see the table).
- Jest: the three suites above, 34 of 34 pass. I did not run the full suite on this branch.
- `node scripts/generate-version.js --json-only` from the repo root and from another checkout: the same result (`2.3.0`, same build number and hash).
- `prettier --check` (3.8.1, the lockfile version): clean on the four JS files; `.json` and `.md` are in `.prettierignore`. ESLint: no errors or warnings on the four JS files.
- The front matter of both templates parses as YAML (`js-yaml`): `name`, `about`, `labels`.
- No app build: nothing here reaches the app bundle.

## Checklist

- [x] Ran prettier on all changed files
- [x] Ran `npx tsc --noEmit`: no new type errors
- [x] Branch targets `develop`
- [x] No `console.log` debug statements left in
- [x] AI assistance used: yes, the AI-written blocks are marked with `// @ai`

🤖 Generated with [Claude Code](https://claude.com/claude-code)
