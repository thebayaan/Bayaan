# QA telemetry verification — 2026-08-27

Release gate for the beta cut from `release/3.2.0-pre-sdk56` (Expo SDK 55).

**Device:** physical Pixel 3, id `8BNX1CU9Z`, Android 12, RELEASE build.
**Worktree:** `.claude/worktrees/release-1714`.
**Standard:** measured, not "looks right". Every case records the raw evidence.

---

## 1. What this run must decide

Three questions, in priority order:

1. Does the **debug ID** shown in the UI equal `properties.debug_id` on that
   device's PostHog events? This is a FIX that no device has yet verified.
2. Does the new **stall telemetry** (`playback_stalled`, `playback_first_audio`)
   emit correctly, with the Android null-field contract honoured?
3. Did the recent audio and store changes **silently suppress** any pre-existing
   event that a release decision rests on?

---

## 2. Risk analysis — read before executing

### 2.1 Primary risk: an init-order race can drop `debug_id`

`AnalyticsServiceImpl.setPostHogInstance()` registers the super property from
`this.deviceId`, and it guards the value:

```
instance.register({
  platform: 'mobile',
  ...(this.deviceId ? {debug_id: this.deviceId} : {}),
});
```

`this.deviceId` is assigned in `initialize()`, which runs as the priority-0
service inside `appInitializer`, driven from the **async** `prepare()` in
`app/_layout.tsx`. But `setPostHogInstance()` is called from a `useEffect` in
the `AnalyticsConnector` **child** component, which fires as soon as the
PostHog instance exists.

React runs child effects before parent effects, and `prepare()` is async. So
`setPostHogInstance()` can plausibly run while `deviceId` is still `''`. The
guard then omits `debug_id` **silently** — no crash, no log, and the events
look normal apart from the missing property.

Two consequences the test must handle:

- Test the property on a **clean install first launch**, which is the launch
  most likely to lose the race, not only on a warm later launch.
- `posthog-react-native` **persists** registered super properties. If launch 1
  registers the value, a later launch may appear correct even if its own
  ordering failed. A single passing observation on launch 2 therefore does not
  prove launch 1 worked. Check the FIRST events of a clean install.

### 2.2 The Android null-field contract is real, not aspirational

`ExpoAudioService.getWaitingDiagnostics()` returns all-null when
`Platform.OS !== 'ios'`:

```
if (Platform.OS !== 'ios' || !this.player) return empty;
```

So on Android `time_control_status`, `reason_for_waiting` and
`player_is_loaded` must be NULL. A non-null value is the defect, not the null.

### 2.3 The Android stall must be triggered through a different path than iOS

Because `getWaitingDiagnostics()` is all-null on Android, `playerWaiting` is
always `false` there. Android therefore cannot trip the native-waiting trigger.
It can only trip the stall through:

- a store state in `{buffering, loading, playing}` with a cumulative progress
  rate below `minProgressRate` (0.5), or
- `loadTimedOut === true`.

Thresholds: `slowMs` 8000, `stalledMs` 25000. So the throttled run must hold
poor progress for **more than 25 s** to reach `severity: 'stalled'`, and the
app must be **cold-started after the proxy is armed**, because the app reads
the system proxy at process start.

### 2.4 Ingestion is enabled only on a real device in a release build

`DROP_NON_PROD_INGESTION = __DEV__ || !Device.isDevice`. A physical Pixel 3 with
a release APK satisfies both, so ingestion is on. An emulator or a debug build
would silently drop everything and produce a false FAIL. This is why the run
uses the release APK on the physical device only.

### 2.5 Consent fails closed until hydration

`isConsentGranted()` returns `false` until the persisted consent store has
hydrated. Early cold-start events can therefore be dropped by design. Absence of
a single very early event is not automatically a defect; the test states which
events are expected after hydration.

---

## 3. Method

### 3.1 Isolating this device in a live project

The PostHog project carries real user traffic (~18.7k events/day). Every query
must be scoped to this device. Scoping keys, in order of strength:

1. `properties.debug_id = '<uuid>'` — once the fix is proven.
2. `properties.$device_model` + a start-of-test timestamp window.
3. `distinct_id` — captured once observed for the run.

Baseline queries (before `debug_id` is trusted) use key 2.

### 3.2 Evidence rules

- Every case records the command run and the raw output.
- PostHog ingestion lags. Poll a query up to ~3 minutes before calling an event
  missing. A single immediate empty result is not evidence of absence.
- Screenshots: wake the device first
  (`input keyevent KEYCODE_WAKEUP`, `wm dismiss-keyguard`, `svc power stayon true`).
  An all-black ~14 KB PNG means the device was dozing, not that the app failed.
- Clean install for the first run: `adb uninstall com.qariah.app` then
  `adb install -r`. Stale local state has produced false "hang" readings here.

---

## 4. Test cases

### Group A — Debug ID identity and cross-tool lookup

| ID | Case | Method | Expected |
|----|------|--------|----------|
| A1 | Debug ID is visible and copyable | Clean install, open Settings → Privacy, screenshot, read the value | A UUID is shown; "Copy debug ID" copies it |
| A2 | **PostHog super property matches the UI** | Generate events, then query `properties.debug_id = '<A1 value>'` | ≥1 event, and the id equals the UI value exactly |
| A3 | Sentry tag matches the UI | Query Sentry issues/events for `debug_id` tag | Tag present, value equals A1 |
| A4 | Feedback mailto carries the ID | Tap Help & Support and Feature Requests | mailto body holds the diagnostic block with the same ID |
| A5 | **Persists across a cold start** (MMKV) | Force-stop, cold start, re-read the UI value; confirm new events still carry it | ID unchanged; new events carry `debug_id` |
| A6 | Clean reinstall mints a NEW id | Uninstall, reinstall, re-read | ID differs from the previous install |

A2 is the headline case. It fails if the id is absent OR if it is present but
differs from the UI value.

### Group B — Consent / opt-out

| ID | Case | Method | Expected |
|----|------|--------|----------|
| B1 | Opt-out is honoured | Settings → Privacy, toggle analytics OFF, drive activity, wait, query | No new events for this device after the toggle |
| B2 | Opt-in restores capture with the ID | Toggle back ON, drive activity, query | Events resume AND still carry the correct `debug_id` |

### Group C — Network edge cases

| ID | Case | Method | Expected |
|----|------|--------|----------|
| C1 | Offline queue flushes with the ID attached | Airplane mode ON, drive activity, airplane OFF, wait, query | The offline-period events arrive after reconnect and carry `debug_id` |

### Group D — Stall telemetry

| ID | Case | Method | Expected |
|----|------|--------|----------|
| D1 | `playback_first_audio` on healthy playback | Play a surah on a normal network | Event present with a finite `time_to_first_audio_ms` |
| D2 | `playback_stalled` under a throttled network | Arm the CONNECT proxy, **cold start**, play, hold > 25 s | Event(s) present; `severity` reaches `slow`, ideally `stalled`; `store_state` and `load_timed_out` populated |
| D3 | Android null-field contract | Inspect D2 payloads | `time_control_status`, `reason_for_waiting`, `player_is_loaded` are all NULL |

Proxy harness: `/tmp/tp.js` (Node HTTPS CONNECT proxy, `RATE_BPS` throttles the
download direction), reached with `adb reverse tcp:8888 tcp:8888` and
`adb shell settings put global http_proxy 127.0.0.1:8888`. Disarm with
`settings put global http_proxy :0`. The app reads the proxy at process start,
so arm first, then cold start.

### Group E — Regression: pre-existing events must not be suppressed

| ID | Event(s) | How triggered |
|----|----------|---------------|
| E1 | `app_opened`, `cold_start_began`, `splash_hidden` | Cold start |
| E2 | `screen_content_rendered` | Reach a content screen |
| E3 | `reciter_selected` | Open a reciter |
| E4 | `playback_started`, `playback_paused` | Play, then pause |
| E5 | `meaningful_listen` | Listen past `min(30000, duration*0.1)` ms — plan ≥ 40 s of playback |
| E6 | `mushaf_page_opened` | Open the Mushaf tab |
| E7 | `sign_in_started` | Tap sign-in (no credentials needed to START) |
| E8 | `v1_restore_checked` | Requires a COMPLETED QF sign-in |

E8 needs real credentials. If none are available, it is reported
**INCONCLUSIVE / NOT TESTED** with the reason stated, never as a PASS.
`splash_stalled` and `screen_content_stalled` are fault events; on a healthy run
their ABSENCE is correct, and their success twins are the positive evidence.

---

## 5. Execution order

Ordered so each step's state feeds the next, and so the highest-risk case runs
on the launch most likely to expose it.

1. Build the release APK; confirm `REAL_EXIT=0`.
2. Clean install (uninstall + install). Record the install time as the window
   start.
3. **First launch** — drive onboarding to the Listen tab. (A6 baseline, E1, E2)
4. Read the debug ID from Settings → Privacy. (A1)
5. Query PostHog for the FIRST events of this install. (A2 — the headline)
6. Sentry tag check. (A3)
7. Feedback mailto check. (A4)
8. Healthy playback ≥ 40 s, pause, open a reciter, open the Mushaf.
   (D1, E3, E4, E5, E6)
9. Sign-in tap. (E7); attempt E8 only if credentials exist.
10. Force-stop and cold start; re-read the ID; confirm new events. (A5)
11. Opt-out OFF, drive activity, verify silence; opt back ON. (B1, B2)
12. Airplane-mode offline burst, reconnect, verify flush. (C1)
13. Arm the throttling proxy, cold start, play, hold > 25 s. (D2, D3)
14. Disarm the proxy. Uninstall and reinstall; confirm a NEW id. (A6)
15. Leave the device with the app installed and the proxy OFF.

---

## 6. Constraints for this run

- **No application code changes.** Testing only. A defect is reported with
  evidence and a proposed fix; it is not implemented.
- No commit, no push, no TestFlight or Play upload.
- Any temporary diagnostic is reverted. The device is left with the app
  installed and `http_proxy :0`.
- Storage hostnames are masked as `<storage-host>`; `./scripts/check-url-leaks.sh`
  runs before the report is final.

---

## 7. Results

Run executed 2026-08-27, 12:40–13:20 UTC.
Build under test: **3.2.1 (1726)**, release APK, Pixel 3 (`8BNX1CU9Z`), Android 12.
Artifact check: the shipped `assets/index.android.bundle` contains `debug_id`,
`playback_stalled`, `playback_first_audio` and `Copy debug ID`, so the APK
carries the uncommitted fix.

Install 1 debug ID: `7c9c3a47-4bb7-4565-bc9d-a9762a532408`
Install 2 debug ID: `a82b8e0e-5407-44c0-a4df-57dfe950e2a1`

### 7.1 Verdict table

| ID | Case | Verdict |
|----|------|---------|
| A1 | Debug ID visible and copyable | PASS |
| A2 | **PostHog super property matches the UI** | **PASS** |
| A3 | Sentry `debug_id` tag | **INCONCLUSIVE** |
| A4 | Feedback mailto carries the ID | PASS |
| A5 | Persists across a cold start (MMKV) | PASS |
| A6 | Clean reinstall mints a NEW id | PASS |
| B1 | Opt-out is honoured | PASS |
| B2 | Opt-in restores capture with the ID | PASS |
| C1 | Offline queue flushes with the ID | PASS |
| D1 | `playback_first_audio` on healthy playback | **FAIL** |
| D2 | `playback_stalled` under a throttled network | PASS (see defect 2) |
| D3 | Android null-field contract | PASS |
| E1 | `app_opened`, `cold_start_began`, `splash_hidden` | PASS (see defect 3) |
| E2 | `screen_content_rendered` | PASS |
| E3 | `reciter_selected` | PASS |
| E4 | `playback_started`, `playback_paused` | PASS |
| E5 | `meaningful_listen` | PASS |
| E6 | `mushaf_page_opened`, `mushaf_page_read` | PASS |
| E7 | `sign_in_started` | PASS |
| E8 | `v1_restore_checked` | **NOT TESTED** |

### 7.2 Evidence

**A2 — the headline case.** The FIRST event of a clean install already carries
the id, so the init-order race described in 2.1 did not fire:

```
event                   | debug_id                             | distinct_id                          | timestamp
app_opened              | 7c9c3a47-4bb7-4565-bc9d-a9762a532408 | 01a0433c-bec8-741e-ba7b-ec15acd20ed0 | 12:40:49.955Z
cold_start_began        | 7c9c3a47-4bb7-4565-bc9d-a9762a532408 | 01a0433c-bec8-741e-ba7b-ec15acd20ed0 | 12:40:49.958Z
screen_content_rendered | 7c9c3a47-4bb7-4565-bc9d-a9762a532408 | 01a0433c-bec8-741e-ba7b-ec15acd20ed0 | 12:40:49.961Z
```

The run also **reproduces the original bug it fixes**: `distinct_id`
(`01a0433c-…`) is not the device UUID (`7c9c3a47-…`). A lookup of a copied debug
id against `distinct_id` finds nothing; against `properties.debug_id` it works.

Repeated on a second clean install (`a82b8e0e-…`, `distinct_id` `01a0435d-…`) —
2 of 2 clean installs carry the id on the first event.

Coverage check — every event type, including PostHog autocapture, carries it:

```
event                    | has_id  | count
Application Backgrounded | present | 1
Application Became Active| present | 1
Application Opened       | present | 1
app_backgrounded         | present | 1
app_opened               | present | 2
cold_start_began         | present | 1
screen_content_rendered  | present | 1
splash_hidden            | present | 1
```

**A4.** The Help & Support draft rendered:

```
--- Diagnostic info (helps us investigate) ---
Debug ID: 7c9c3a47-4bb7-4565-bc9d-a9762a532408
App: 3.2.1 (1726)
Platform: Android 12
Device: Pixel 3
```

The draft was discarded, not sent.

**A5.** Force-stop then cold start: UI still showed `7c9c3a47-…`, and the new
process emitted `app_opened` / `splash_hidden` carrying it. MMKV persistence
holds.

**A6.** After uninstall + reinstall the id changed to `a82b8e0e-…`. Correct.

**B1.** Toggle OFF at 13:04:38. Activity driven, including a full cold start.
Re-checked after ingestion caught up: `count() = 0` for the window
13:04:40–13:06:15, by BOTH `debug_id` and `distinct_id`. The opt-out suppresses
rather than defers — no backfill leaked after opt-in.

**B2.** Toggle ON at 13:06:21. Capture resumed with the id attached
(`app_opened` 13:07:09.844, `cold_start_began` 13:07:09.847, `splash_hidden`
13:07:10.919).

**C1.** Network fully down (`Active default network: none`) 13:09:20–13:10:13.
Events generated offline arrived after reconnect with original timestamps and
the correct id:

```
app_opened              | 7c9c3a47-… | 13:09:27.286Z
cold_start_began        | 7c9c3a47-… | 13:09:27.289Z
screen_content_rendered | 7c9c3a47-… | 13:09:27.293Z
splash_hidden           | 7c9c3a47-… | 13:09:28.940Z
```

Note: the flush completed roughly 5 minutes after reconnect, not immediately.

**D2 / D3.** Proxy at 24 kbps, armed before a cold start. Playback held
`state=6` (BUFFERING) with position frozen at 152222 ms for over 64 s. The
user-facing notice rendered correctly: "Still loading. Your connection may be
too slow for this recitation — try a shorter surah or a stronger signal."

```
event           | severity | store_state | load_timed_out | elapsed_ms | time_control_status | reason_for_waiting | player_is_loaded | platform
playback_stalled| slow     | buffering   | True           | 8060       | None                | None               | None             | android
playback_stalled| slow     | buffering   | True           | 8056       | None                | None               | None             | android
playback_stalled| stalled  | buffering   | True           | 25177      | None                | None               | None             | android
playback_stalled| stalled  | buffering   | True           | 25177      | None                | None               | None             | android
```

Thresholds honoured (8000 → `slow`, 25000 → `stalled`). The three iOS-only
fields are NULL on Android, exactly as designed — **D3 PASS**.

A second episode entered `error` state and correctly emitted nothing, which
confirms the `SILENT_STATES` rule.

**E — regression inventory.** Full event inventory for install 1:

```
app_opened 2 | cold_start_began 1 | splash_hidden 1 | screen_content_rendered 3
reciter_selected 1 | reciter_profile_surahs_rendered 1
playback_started 1 | playback_paused 1 | playback_resumed 1 | meaningful_listen 1
mushaf_page_opened 2 | mushaf_page_read 1
onboarding_started/step_viewed/skipped/completed | sign_in_started 1 | sign_in_abandoned 1
app_backgrounded 1
```

Nothing in the pre-existing set was suppressed. The reciter profile also
rendered real surah rows, so the known #114 class did not regress.

### 7.3 Defects

**Defect 1 — `playback_first_audio` can never fire. (D1 FAIL, HIGH)**

The event is fully defined but has **zero call sites**:

```
services/analytics/events.ts:62    PLAYBACK_FIRST_AUDIO: 'playback_first_audio'
services/analytics/events.ts:161   export interface PlaybackFirstAudioProps
services/analytics/AnalyticsService.ts:404  trackPlaybackFirstAudio(...)
```

A repo-wide search for `firstAudio` / `first_audio` / `time_to_first_audio_ms`
returns only the definition sites. `time_to_first_audio_ms` is never computed
anywhere. Device evidence agrees: after 152 s of healthy playback the event did
not appear.

Consequence: the healthy-path counterpart of `playback_stalled` is missing, so
a stall count has no denominator. "Stalls went up" cannot be separated from
"more people pressed play".

Proposed fix (NOT implemented): call `trackPlaybackFirstAudio` from
`ExpoAudioService` at the moment position first advances past zero after a
`loadTrack()`, using the load start time for `time_to_first_audio_ms` — the
same instant that already clears `loadTimedOut`.

**Defect 2 — `playback_stalled` is multi-counted per mounted player surface.
(HIGH)**

Each severity fired TWICE, about 4 ms apart, with independently computed
elapsed values (8060 and 8056):

```
playback_stalled | slow    | 8060  | 12:57:23.935Z
playback_stalled | slow    | 8056  | 12:57:23.961Z
playback_stalled | stalled | 25177 | 12:57:41.052Z
playback_stalled | stalled | 25177 | 12:57:41.083Z
```

Cause: `useStalledPlaybackNotice()` is called in three components —

```
components/player/v2/FloatingPlayer/index.tsx:42
components/player/v2/PlayerContent/PlaybackControls/ProgressBar.tsx:16
components/player/v2/MiniPlayer/index.tsx:26
```

Each mount owns its own `setInterval`, its own `tracker` ref and its own
`reported` ref, so the "one event per severity per stall episode" guard is
per-instance, not global. Two mounted surfaces produced 2 events; with the full
player open a third instance mounts.

Consequence: every stall metric is inflated by the number of mounted player
surfaces, and that multiplier VARIES with UI state, so the metric cannot even be
divided by a constant to recover the truth.

Proposed fix (NOT implemented): keep the hook as a pure UI read, and move the
tracker, the interval and the `analyticsService.trackPlaybackStalled` call into
a single module-level owner so exactly one emission happens per episode.

**Defect 3 — intermittent loss of the earliest cold-start events. (MEDIUM)**

One cold start (12:51:46) emitted `splash_hidden` but neither `app_opened` nor
`cold_start_began`, while PostHog's own autocapture "Application Opened" did
arrive. Three immediately following cold starts emitted all three correctly, so
the observed rate was 1 in 4.

The autocapture event surviving while both custom events were dropped points at
`isConsentGranted()`, which fails closed until the persisted consent store
hydrates; autocapture bypasses that wrapper. `splash_hidden` fires about 1.5 s
later, after hydration.

Consequence: `cold_start_began` is documented as "the correct boot-funnel
denominator". If it drops on a fraction of cold starts, every ratio against it
is inflated. This is pre-existing behaviour of the consent gate, not something
this change introduced, but it limits how far the boot funnel can be trusted.

Proposed fix (NOT implemented): buffer events emitted before hydration and
release or discard them once the persisted choice is known, rather than
dropping them.

### 7.4 Inconclusive and not tested

**A3 — Sentry `debug_id` tag: INCONCLUSIVE.** The tag is set in
`app/_layout.tsx:277` from `getDebugId()`, the same source PostHog proved
correct, so the value is very likely right. But no Sentry event was produced
from this device during the run: nothing errored, and no cold start crossed the
8 s slow-boot watchdog (measured 3.3–5.6 s). Two attempts to force a
`boot-not-completed` capture by killing the app mid-boot did not leave the
sentinel set. Sentry's newest issue is from 2026-08-25.

What would settle it: a deliberate test capture in a diagnostic build, or
checking the tag on the first real error from a beta device.

**E8 — `v1_restore_checked`: NOT TESTED.** It fires only after a COMPLETED QF
sign-in. Entering credentials is out of scope for this run, so the v1-restore
funnel — the declared primary risk signal of the 3.2.0 rollout — remains
unverified on this build. `sign_in_started` was verified; the OAuth page loaded
and the flow was abandoned deliberately.

### 7.5 Stale comments (minor, no functional impact)

Two comments still assert the disproven premise that PostHog uses the device
UUID as its distinct id:

- `app/_layout.tsx:265` — "PostHog already uses this device UUID as its distinct id"
- `services/diagnostics/debugId.ts:12` — "PostHog already uses that UUID as the distinct id"

This run measured the opposite. Left in place, they will send the next reader
back to the lookup that fails.

### 7.6 Final state

- Device: app installed (build 1726), `http_proxy` = `:0`, network restored,
  `adb reverse tcp:8888` removed, throttling proxy process stopped.
- Repository: no application code changed. The version-sync edits the build
  script made to `android/app/build.gradle`, `ios/Qariah.xcodeproj/project.pbxproj`
  and `ios/Qariah/Info.plist` were reverted. The two modified files under
  `services/analytics/` were already modified before this run began.
- `./scripts/check-url-leaks.sh` run before the report was final.
