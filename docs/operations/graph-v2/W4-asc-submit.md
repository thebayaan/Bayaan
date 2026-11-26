# W4 — iOS production from a public beta (`asc-submit-release.mjs`)

Stream W4 of `docs/operations/graph-v2.md`, decision D5 A: each week the last
clean public beta starts the 7-day production ramp.

## The script: `scripts/asc-submit-release.mjs`

The public beta is already a build on the production app record `com.qariah.app`.
So production on iOS needs no new archive. It needs a new App Store version that
uses that build. The script makes that version and sends it to App Review.

```
node scripts/asc-submit-release.mjs --build=<n> [--version=<x.y.z>] [--whats-new-file=<path>] [--apply] [--json]
```

- With no `--apply`, the script is a dry run. It reads App Store Connect and
  prints each API call of the plan. It changes nothing.
- The plan, in order:
  1. Find the build `<n>` (the `CFBundleVersion`). It must be `VALID` and not
     expired. The marketing version comes from the build. `--version` must match it.
  2. Find or create the App Store version (platform `IOS`, release type
     `AFTER_APPROVAL`) in the state `PREPARE_FOR_SUBMISSION`.
  3. Attach the build to the version.
  4. Set "What's New" on each localization from `--whats-new-file`.
     `--apply` needs this file.
  5. Create the phased release (`ACTIVE`) when the version has none. iOS phased
     release is per version and is not inherited
     (`docs/operations/standing-rules/versioning-publishing.md`).
  6. Run the check of `node scripts/asc-phased-release.mjs status --require`
     (the library function `runRequire`). The script does not submit when it fails.
  7. Create the review submission (`reviewSubmissions`), add the version
     (`reviewSubmissionItems`), and submit it (`submitted: true`).
- The script refuses (exit 3, and it prints the rule) when:
  - another version is `WAITING_FOR_REVIEW`, `IN_REVIEW` or `PENDING_DEVELOPER_RELEASE`;
  - the version string is not higher than the live `READY_FOR_SALE` version;
  - another version is open, or a draft review submission holds other items.
- Each write is idempotent. The script reads the state again before each write,
  and does only the first step that is not done. A second run after a partial
  run skips the done steps.
- Exit codes: 0 = done or a clean dry run, 1 = API error, 2 = usage error,
  3 = refused by a rule. `--json` prints a one-line JSON summary at the end.
- The rules are in `scripts/lib/asc-submit-release.mjs`. The tests are in
  `scripts/__tests__/asc-submit-release.test.mjs` and use a fake App Store Connect.

## The publish guard

The publish guard (`.claude/hooks/qariah-publish-guard.sh`) admits `--apply` only
in a Promoter run that holds a started production promotion. The dry run is read
only, and any session can run it. The parent session of W4 adds that guard path.
