# Draft for `@bacons/apple-targets` (TECH_DEBT #294): comment text, not a new issue

**Status:** a draft only. Nothing is posted. The owner approves the text at GATE 2 of Sprint 51.

## What the check found (read this first)

The plan asked for "a minimal bug report for `@bacons/apple-targets` 5.0.0 with the repro and the patch".
The library already has a report and a fix for each of the two bugs in `patches/@bacons+apple-targets+5.0.0.patch`.
A new issue would be a duplicate. Checked on 2026-10-25 with `gh` (read-only) on `evanbacon/expo-apple-targets`:

| Bug in our patch | Library issue | Library PR with a fix | State |
|---|---|---|---|
| 1. A non-clean prebuild fails at `removeFromProject` (an existing target) | [#201](https://github.com/evanbacon/expo-apple-targets/issues/201) (open, 2026-06-09) | [#206](https://github.com/evanbacon/expo-apple-targets/pull/206) (open, 2026-08-04; the same root cause and the same local-variable fix as our patch) | Open. On 2026-09-27 the maintainer wrote that #206 "still needs a Mac/Xcode repro check on current main or the SDK 57 branch". |
| 2. The shared-asset exception set is added again on each non-clean prebuild | none found (searched issues for "membershipExceptions" and "exception set duplicate") | [#199](https://github.com/evanbacon/expo-apple-targets/pull/199) (open, 2026-06-04, item 5) and [#183](https://github.com/evanbacon/expo-apple-targets/pull/183) (open, 2026-03-21) both contain the same `if (!existingExceptionSet)` guard | Open. `main` still pushes the set unconditionally (`with-xcode-changes.ts`, the `exceptions.push(exceptionSet)` line after `membershipExceptions = sharedAssets.sort()`). |

Also true on 2026-10-25: `5.0.0` is still the latest npm version (published 2026-07-17), and the library's last
commit on `main` is that release.

**Recommendation.** Post one short comment on issue #201 (text below). The maintainer asked for exactly this check
on SDK 57, and the comment adds the evidence that the open PRs lack. Do not open a new issue. Optional: post the
two-line pointer to #199 (second comment below).

**What Omar must do:** read the two comments below. Reply "post" and an agent posts them from the owner account,
or post them yourself. Nothing else is needed. If you want a new issue anyway, use the "Repro" section as the body.

## Comment 1 for issue #201 (the text to post)

> Confirming this on the current stack, since #206 is waiting for an SDK 57 check.
>
> **Versions:** `@bacons/apple-targets` 5.0.0 (latest on npm), `expo` 57.0.28, `@expo/cli` 57.0.29,
> `@bacons/xcode` 1.0.0-alpha.32, React Native 0.86.3, Node 24.4.0, macOS 26.6.2, Xcode 26.6.
>
> **Repro** (a new project with one widget target, nothing else):
> 1. `targets/widget/expo-target.config.js` with `module.exports = {type: 'widget'}`, any Swift file next to
>    it, and one file in `targets/widget/_shared/`. App config: `ios.bundleIdentifier`, `ios.appleTeamId`,
>    `plugins: ["@bacons/apple-targets"]`.
> 2. `npx expo prebuild -p ios --no-install --clean` passes.
> 3. `npx expo prebuild -p ios --no-install --no-clean` fails:
>
>    ```
>    Target "widget" already exists, updating instead of creating a new one
>    ✖ Prebuild failed
>    TypeError: [ios.xcodeProjectBeta2]: withIosXcodeProjectBeta2BaseMod: Cannot read properties of undefined (reading 'removeFromProject')
>        at applyXcodeChanges (.../@bacons/apple-targets/build/with-xcode-changes.js:234:53)
>    ```
>
> The `--no-clean` flag matters on SDK 57: the CLI now cleans by default, so a plain second `prebuild` removes
> `ios/` first and does not reach the update path.
>
> **The fix works.** I applied the change of #206 to the 5.0.0 build file (read the list into a local variable
> before the teardown; the local-variable half only, not the snapshot copy of the configurations). Then the same
> second prebuild passes, and a third one passes too. `xcodebuild` was not run; I checked the project file.
>
> **One observation for #206:** after the update with the local variable only, the project file has the same 6
> `XCBuildConfiguration` objects as after the clean prebuild (3 targets, Debug and Release each). So I could not
> reproduce the orphaned Release configuration that the PR describes. It may depend on the `@bacons/xcode`
> version, so a copy of the snapshot in the PR is harmless; I just did not need it.
>
> **A second bug in the same path** (not in this issue): with a `_shared` folder in the target, the second and
> every later non-clean prebuild lists the same `PBXFileSystemSynchronizedBuildFileExceptionSet` in the
> synchronized group again. With only the crash fixed, the group lists the same object twice after the second
> prebuild (`exceptions = (A, B, B)`). #199 (item 5) and #183 already carry the `if (!existingExceptionSet)`
> guard; with that guard the list stays `(A, B)`.

## Comment 2 for PR #199 (optional)

> I hit item 5 (the exception set pushed again on each run) on 5.0.0 with Expo SDK 57.0.28 and a `_shared`
> folder in a widget target: after a `--no-clean` prebuild over an existing project the synchronized group lists
> the same exception set twice. The `if (!existingExceptionSet)` guard in this PR fixes it (I applied the same
> change to the 5.0.0 build file and checked the project file). A short test with a `_shared` folder would show
> it on `main`.

## Repro (for a new issue, if the owner wants one)

Files (a new directory; links `expo` and the library as usual):

- `app.json`: `{"expo": {"name": "AppleTargetsRepro", "slug": "apple-targets-repro", "version": "1.0.0",
  "ios": {"bundleIdentifier": "com.example.appletargetsrepro", "appleTeamId": "ABCDE12345"},
  "plugins": ["@bacons/apple-targets"]}}`
- `targets/widget/expo-target.config.js`: `module.exports = {type: "widget"};`
- `targets/widget/Widget.swift`: a minimal `TimelineProvider` and `@main struct ... : Widget`.
- `targets/widget/_shared/Shared.swift`: one line (`let reproSharedValue = "shared"`).

Commands and results (2026-10-25, the versions above):

| Step | Command | Result |
|---|---|---|
| 1 | `npx expo prebuild -p ios --no-install --clean` | passes |
| 2 | `npx expo prebuild -p ios --no-install` | passes, but only because SDK 57 cleans first ("Clearing ios") |
| 3 | `npx expo prebuild -p ios --no-install --no-clean` | `TypeError ... (reading 'removeFromProject')` at `with-xcode-changes.js:234` |
| 4 | the same as 1, then 3, with only the crash fix | passes; the group lists `(A, B, B)` |
| 5 | the same as 1, then 3, with the crash fix and the guard (our patch) | passes; the group lists `(A, B)`; 6 `XCBuildConfiguration` objects before and after |

The repro project and the three library variants are in `~/claude/.scratch/sprint-51/lane-u/` (`repro/`,
`apple-targets-original/`, `apple-targets-crashfix-only/`, `apple-targets-patched/`, `inspect.sh`, and the
`repro-*.log` files). That folder is not part of the repository.

## Our patch, for reference

`patches/@bacons+apple-targets+5.0.0.patch` has two hunks in `build/with-xcode-changes.js`:

1. Read `targetToUpdate.props.buildConfigurationList` into a local variable before the teardown, and use the
   variable in the later calls (the same as #206 without its snapshot copy).
2. Push the shared-asset exception set only when it is new (`if (!existingExceptionSet)`; the same guard as #199
   and #183).

## What to do with our own patch

- Keep the patch until a library release contains both fixes. `5.0.0` is the latest. Check
  `npm view @bacons/apple-targets version` at each sprint kickoff.
- When #206 and #199 (or #183) merge and a release ships, remove the patch and the `patches/` line in the same
  commit as the version bump, and run `expo prebuild --no-clean` twice to prove it (the repro above).
