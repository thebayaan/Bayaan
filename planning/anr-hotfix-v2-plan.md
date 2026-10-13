# ANR hotfix v2 — targeted non-blocking splash experiment (plan)

Owner-approved scope, 2026-09-27. Line: `hotfix/3.2.0-anr-splash` (Expo 55, the
3.2.1 production line). Branch `qariah/anr-hotfix-v2`, stacked on PR #472
(`qariah/anr-splash-guard-cleanup`, build 3.2.1 (2026)). Publish: Play
**internal** only. TECH_DEBT #223.

## 1. Why

- Play Android production is 3.2.0 vc1717 at 100%. The Play ANR rate (7 days) is
  about 1.30%. The bar is 0.47%.
- 74 of 82 vc1717 ANRs are "No focused window" while the boot splash holds.
- The fix (the non-blocking boot splash, `modules/qariah-boot-splash`) is in
  builds 1975–2026, OFF, behind the boolean flag `nonblocking_splash`.
- PostHog events are personless. A cohort cannot select devices. So a flag can
  only target a device by the properties the SDK sends with the flag request.
- The devices that stall are the devices that ANR. So we enrol a device when it
  shows boot risk, then split the enrolled devices 50/50 between the arms.

## 2. What changes

### 2.1 New flag key `nonblocking_splash_v2` (multivariate)

- Variants, in this order: `control` 50, `treatment` 50.
- A new key is necessary. Builds 1975–2026 read `nonblocking_splash` as a
  boolean, and they would read the string `"control"` as ON.
- The app arms the next launch ONLY for the variant `treatment`.
- These results write OFF (fail closed): `control`, `false`, a flag that is
  missing from a good response (`undefined`), a failed request, and a
  quota-limited response.
- The app acts only on a flag response that arrives in THIS process. It does not
  act on the value that PostHog loads from its cache at start, and it does not
  write while the request is in flight. Reason: every change of the stored value
  clears the crash-guard state (`setEnabledForNextLaunch`). An OFF write at start
  and an ON write one second later would reset the guard on every launch, and
  the guard would never reach its limit.
- The old key is no longer read. The lab tooling uses the intent extras, not the
  flag.
- The next-launch marker file gets a new name
  (`qariah_boot_nonblocking_splash_v2.on`). A marker that the old flag wrote on
  an internal tester's 2026 build then has no effect after the upgrade. The app
  deletes the old file.
- The build flag `nonBlockingSplash` stays the hard-off.

### 2.2 Enrolment: flag person property `boot_risk`

A device becomes enrolled (`boot_risk = true`) when one of these occurs
(Android only):

1. `splash_stalled` fires (JS not ready within the 12 s budget).
2. `boot_not_completed` fires at start (the previous launch never reached ready).
3. The previous process exit reason is ANR (API 30+).

Mechanism:

- The native module writes a marker file `qariah_boot_risk.on` in
  `noBackupFilesDir` (the same place and the same background thread as the
  boot-splash markers). A file survives a JS death, and the native side can
  write it for case 3 before JS runs.
- JS calls `posthog.setPersonPropertiesForFlags({boot_risk: 'true'})`, which
  reloads the flags. The variant then resolves in the same process, and the
  launch after that boots in the variant's mode.
- At EVERY start, the app reads the marker and calls
  `setPersonPropertiesForFlags({boot_risk: 'true'}, false)` on the client
  directly after it creates the client. The call queues on the client's init
  promise. The first flag request goes out only after the remote-config network
  response, so the property is always in the first request. This covers a
  PostHog `reset()` (which clears the persisted person properties).
- To make this order certain, `app/_layout.tsx` now creates the PostHog client at
  module scope and passes it to `PostHogProvider` as `client`. The options are
  the same as before, plus `captureAppLifecycleEvents: true` (the provider set
  that value itself when it created the client).
- Analytics connects at module scope too (`analyticsService.setPostHogInstance`
  directly after the client is created; the env kill switch is checked first).
  Reason: `RootLayout` renders nothing until the app is ready, so during a hard
  stall the provider is not mounted, and `splash_stalled` and
  `boot_risk_enrolled` were dropped. **Option chosen: connect early (option 1),
  not a queue.** It is safe because every `AnalyticsService` capture and
  `identifyUser` checks the consent gate, which fails closed until the stored
  consent choice hydrates (Sprint 36). A jest test proves that a capture before
  hydration is blocked.
- Known race (review L1, accepted): `attach` reads the boot-risk marker at JS
  module load. When the PREVIOUS process ended with an ANR, the native
  background thread may not yet have written the marker, so the first `/flags`
  request of that launch can lack `boot_risk`. It heals in the same process:
  `previousProcess()` sees the ANR and calls `enrol('prev_anr')`, which sends
  the property and reloads the flags. `boot_risk_enrolled{prev_anr}` is lost
  only when the 2 s previous-process read times out.
- Offline (review M2): the SDK sends `/flags` only after remote config
  succeeds. If no flag response arrives within 8 s, `attach` requests the flags
  once more; that request fails offline, stores `requestError` and emits, so
  the app writes a transient OFF (the guard state stays).
- Opted-out users (review L2, owner decision pending): the SDK still sends the
  `/flags` request, with `boot_risk`, for a user who opted out of analytics.
  `/flags` creates no person profile. Behaviour unchanged; raised with Omar.
- Enrolment is permanent for the install. `pm clear` or a reinstall removes it.
- A new event `boot_risk_enrolled` (`reason`) fires once, when a device enrols.

Verified for posthog-react-native 4.41.1 / @posthog/core 1.25.2 (this branch):
the flag request sends the persisted `PersonProperties` as `person_properties`,
and the SDK adds `$app_build` (the Android versionCode as a string),
`$app_version`, `$os_name` (`"Android"`), `$os_version` and `$device_type`
itself. `reset()` clears custom person properties and keeps the defaults. The
app never calls `reset()` or `identify()` today.

### 2.3 Outcome telemetry on `cold_start_began` (Android, both arms)

| Property | Meaning |
|---|---|
| `prev_exit_reason` | `anr` / `crash` / `crash_native` / `user` / `low_memory` / `other` / `unknown`. From `ActivityManager.getHistoricalProcessExitReasons` for the pid of the previous main-activity process, API 30+. `unknown` below API 30, when there is no record, or when no previous process was recorded. |
| `prev_process_boot_splash_mode` | The mode the process that died booted with (`control`, `treatment`, `fallback`, `lab-*`), or `unknown`. |
| `prev_reached_reveal` | `true` when that process hid the splash (JS called dismiss, which includes the 12 s force-reveal). |
| `prev_process_known` | `false` when there was no recorded previous process (first launch after install or after this update). |
| `boot_risk` | The device is enrolled at this start (including an enrolment that this start made). |

How the native side attributes an exit to an arm: when a process resolves its
mode (MainActivity create), the background thread first reads the state file of
the previous main-activity process (`pid start-time mode reached`), looks up the
exit record for that pid (only records at or after its start time), and keeps
the result in memory. Then it writes the state of this process. A dismiss sets
`reached`. A process that never creates MainActivity does not touch the file.
`cold_start_began` waits for this result for up to 2 s, then sends `unknown`.

### 2.4 Flag configuration (PostHog, active)

- Condition group: `$app_build` exact `<new build>` AND `$os_name` exact
  `Android` AND `boot_risk` exact `true`; rollout 100%.
- Variants: `control` 50, `treatment` 50. Bucketing identifier: `distinct_id`
  (the app never identifies, so this is a stable per-install id).
- `/flags` probes (project API key, `person_properties`) must show: eligible →
  a variant; no `boot_risk` → `false`; iOS → `false`; builds 1717 and 2026 →
  `false`.
- Monotonic shrink: on a TEMPORARY copy flag, 200 synthetic ids before and after
  `control` 50 → 25. Pass = no id moves treatment → control. Then delete the copy.

### 2.5 Version code

- Play (read 2026-09-27 via the API): production 1717, beta 1705, alpha 983,
  internal 2026. The maximum on any track and of any uploaded bundle is 2026.
- New code: **2027** (the maximum + 1), set by `VERSION_CODE_OFFSET` on this
  branch only. Marketing version stays 3.2.1. The offset is fixed in the last
  code commit before the release build and recorded in `ACTIVE_SPRINTS.md`.
- `qariah-main` next derive at build time (2026-09-27, re-read): count 1692 +
  offset 359 = **2051**. 2027 is below it, so the trunk needs no bump.
- **Built and uploaded:** commit `b5b032f9` (count 1293 + offset 734 = 2027).
  Play internal = 2027 since 2026-09-28T00:36Z (edit 14897805292048127324).
  ⚠️ The daily auto-sprint uploads a qariah-main build (≥ 2051) to the same
  internal track, which will replace 2027 there (review M1). Owner decision.

## 2.6 Known follow-ups for the next build (whole-branch review, not in 2027)

- **L3 — pid reuse.** The previous-process lookup matches the exit record by
  pid and `timestamp >= start`. A reused pid could match the wrong record.
  Fix: also compare the process start (or keep the first record only when its
  timestamp is before this process's start).
- **L4 — exposure events.** `getFeatureFlag` sends a `$feature_flag_called`
  event per response. Use `getFeatureFlags()?.[KEY]` to read the value without
  an exposure event, or keep the event on purpose and document it.
- **L2 — `splash_stalled` step-up (not a regression).** Analytics now connects
  at module load, so stall events that were dropped before now arrive, on BOTH
  platforms. Read any `splash_stalled` rise on 2027 as better measurement, not a
  worse boot. Owner: add this to `docs/operations/active-rollout.json` when
  2027 joins `engagement.buildsToWatch`.

## 3. Out of scope

- Any change to the flags `nonblocking_splash` (900922) or
  `nonblocking_splash_draft_android_le12` (914264).
- Any rollout percentage, Play production, beta, alpha, iOS TestFlight.
- A change to what `splash_stalled` measures. It is an enrolment trigger, not an
  outcome metric: the fix does not change JS readiness time.

## 4. Verification before upload

- Tier 1: `tsc` 0, jest (new tests: variant → marker mapping including the
  fail-closed cases, enrolment persistence and re-apply, exit-reason mapping),
  prettier (repo-pinned binary), eslint baseline, branding, URL leaks, portable
  paths.
- Two-stage review per task, plus `/code-review` on the full diff.
- Release APK on an emulator, live flag probes: scenarios a–g in the task plan
  (`planning/anr-hotfix-v2-tasks.md`). Evidence:
  `planning/boot-gate-evidence/anr-hotfix-v2/`.
- Boot gate on both platforms: Android emulator release, iOS simulator Release.
- Then Play internal upload, after the hard-rule #14 check, confirmed by an
  independent track re-read.

## 5. Analysis queries (HogQL)

Primary metric: the share of enrolled devices with at least one `anr` exit in
7 days, by the arm of the process that died. The unit is the PostHog anonymous
`distinct_id` (one per install; the app never identifies). Replace `2027` with
the build under test.

### Q1 — primary: ANR exits per arm of the process that died

```sql
SELECT
  properties.prev_process_boot_splash_mode AS arm_of_dead_process,
  count(DISTINCT distinct_id) AS devices_with_anr_exit
FROM events
WHERE event = 'cold_start_began'
  AND properties.$app_build = '2027'
  AND properties.boot_risk = true
  AND properties.prev_exit_reason = 'anr'
  AND timestamp > now() - INTERVAL 7 DAY
GROUP BY arm_of_dead_process
```

### Q2 — denominator: enrolled devices that ran each arm

```sql
SELECT
  properties.prev_process_boot_splash_mode AS arm,
  count(DISTINCT distinct_id) AS devices,
  count() AS process_exits
FROM events
WHERE event = 'cold_start_began'
  AND properties.$app_build = '2027'
  AND properties.boot_risk = true
  AND properties.prev_process_known = true
  AND timestamp > now() - INTERVAL 7 DAY
GROUP BY arm
```

Primary metric per arm = Q1.devices_with_anr_exit / Q2.devices. Note: an
enrolled device assigned `treatment` still runs `control` for the process in
which it enrolled, so a device can appear under both arms. That is correct for
"the arm of the process that died".

### Q3 — assignment (intention to treat) and arming

```sql
SELECT
  -- PostHog types `value` as Boolean (from the v1 event), so
  -- properties.value reads 'treatment' as null. Read the raw string.
  JSONExtractString(properties, 'value') AS variant,
  properties.mode AS this_launch_mode,
  properties.armsNextLaunch AS arms, count(DISTINCT distinct_id) AS devices
FROM events
WHERE event = 'boot_splash_flag_resolved'
  AND properties.$app_build = '2027'
  AND timestamp > now() - INTERVAL 7 DAY
GROUP BY variant, this_launch_mode, arms
```

### Q4 — secondary: exit mix and reveal rate per arm

```sql
SELECT
  properties.prev_process_boot_splash_mode AS arm,
  properties.prev_exit_reason AS reason,
  countIf(properties.prev_reached_reveal = true) AS reached_reveal,
  count() AS exits
FROM events
WHERE event = 'cold_start_began'
  AND properties.$app_build = '2027'
  AND properties.boot_risk = true
  AND timestamp > now() - INTERVAL 7 DAY
GROUP BY arm, reason
ORDER BY arm, exits DESC
```

### Q5 — enrolment by trigger

```sql
SELECT properties.reason AS reason, count(DISTINCT distinct_id) AS devices
FROM events
WHERE event = 'boot_risk_enrolled' AND properties.$app_build = '2027'
GROUP BY reason
```

Guard rail: watch `fallback` in Q2/Q4 (the crash guard) and the Play
`checkNotReleased` crash count by API level.
