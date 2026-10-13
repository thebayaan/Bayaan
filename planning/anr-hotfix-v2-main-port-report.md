# ANR hotfix v2 — port to `qariah-main` (hard-rule #16)

TECH_DEBT #223. Source: the Expo 55 hotfix line, commits `6f5e5416` (native +
controller) and `7e8bae2a` (wiring). Target: branch
`qariah/anr-hotfix-v2-main-port`, based on `origin/qariah-main` `9a8e44f7`.

## Base check

`git diff aa713285 origin/qariah-main` shows no difference in
`modules/qariah-boot-splash`, `utils/bootSplash.ts` or
`android/app/src/main/java` (MainActivity). The native module was identical on
both lines before v2. The posthog-react-native version is 4.41.1 on both lines.

The differences before v2 are in these files:

- `app/_layout.tsx` — main has playback-health (`useFeatureFlag('playback_health')`),
  the #217 stall record on `cold_start_began`, the Sentry event budget and the
  debug id. Main does not have the v1 `boot_splash_flag_resolved` event or the
  `boot_splash_flag` super property (PR #471 is on the hotfix line only).
- `services/analytics/*` — main has `debug_id`, `captureDiagnosticEvent` and the
  #217 props on `ColdStartBeganProps`. Main does not have
  `BOOT_SPLASH_FLAG_RESOLVED` or `trackBootSplashFlagResolved`.
- `config/featureFlags.ts` — comment changes and `playbackHealthTelemetry`.
  The `nonBlockingSplash` build flag exists on main (value `true`).

## Verbatim (copied from `7e8bae2a`)

- `modules/qariah-boot-splash/android/.../QariahBootSplash.kt`
- `modules/qariah-boot-splash/android/.../QariahBootSplashModule.kt`
- `modules/qariah-boot-splash/index.ts`
- `services/bootSplash/bootSplashExperiment.ts`, `services/bootSplash/index.ts`
- `services/bootSplash/__tests__/bootSplashExperiment.test.ts`, `wiring.test.ts`

## Hand-ported

- `app/_layout.tsx` — the same v2 code as the hotfix line:
  - a module-scope PostHog client with the options of main's provider (they
    were identical to the hotfix line's) plus `captureAppLifecycleEvents: true`;
  - `bootSplashExperiment.attach(client)`;
  - a module-scope `register({boot_splash_mode})` and
    `unregister('boot_splash_flag')` (Android only);
  - a module-scope `setPostHogInstance`, gated by `analyticsEnabled`;
  - the `onResolved` effect, which sets `boot_splash_flag` and sends
    `boot_splash_flag_resolved` one time;
  - the enrolment calls (`splash_stalled`, `boot_not_completed`, `prev_anr`);
  - the Android `cold_start_began` outcome props;
  - `boot_splash_mode` on `splash_stalled` and `boot_risk_enrolled`;
  - `<PostHogProvider client={posthogClient}>`.

  Main-only code stays: `useFeatureFlag` (playback_health), and the #217 stall
  record. The hotfix line does not have the #217 record, so this port merges
  the two. The code reads the record synchronously, before the branch, and
  adds it to `cold_start_began` on all three paths (Android success, Android
  error, iOS). The hotfix line sends `{platform}` only on the error path and on
  iOS.
- `services/analytics/events.ts` — main had no v1 event, so the port adds
  `BOOT_SPLASH_FLAG_RESOLVED` and `BOOT_RISK_ENROLLED` fresh, with the v2
  props. The event name `boot_splash_flag_resolved` is the same as on the
  hotfix line. The v2 fields on `ColdStartBeganProps` are added after main's
  #217 fields. The names do not collide.
- `services/analytics/AnalyticsService.ts` — adds `trackBootSplashFlagResolved`
  and `trackBootRiskEnrolled`.
- `services/analytics/__tests__/AnalyticsService.test.ts` — the consent-gate
  test is identical to the hotfix line.

## Not ported

- `scripts/generate-version.js` — the version-code offset applies to the
  hotfix line only.
- TECH_DEBT, DIVERGENCE_LEDGER, ACTIVE_SPRINTS, the plan and the review
  evidence under `planning/boot-gate-evidence/anr-hotfix-v2/` — the controller
  owns the documents.

## Divergence that remains

- The v1 `nonblocking_splash` flag reader is gone from both lines. Main never
  had the v1 event, so main has no v1 history to keep.
- The `@ai` comment that points to `planning/anr-hotfix-v2-plan.md` names a
  file that exists on the hotfix line only, until the controller ports the
  documents.
- `cold_start_began` on main also carries the #217 props. This is an addition,
  not a change in the v2 behaviour.

## Gates (port worktree)

- `node_modules/.bin/tsc --noEmit -p <port>` (TS 6.0.3): exit 0, 0 errors.
- `node_modules/.bin/jest --rootDir <port> --ci`: 46 suites, 540 tests, all pass.
- `node node_modules/prettier/bin/prettier.cjs --check` on the changed files:
  clean.
- eslint on the changed files against main: one new warning,
  `no-void` at the `void bootSplashExperiment.previousProcess()` line in
  `app/_layout.tsx`. The hotfix line has the same line. Main already has the
  same warning for `void Sentry.flush()`. No new errors.
- No added line contains "Bayaan".
- No native build and no boot gate ran. The controller schedules them.
