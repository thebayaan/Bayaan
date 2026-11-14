# PostHog event cut: a proposal (TECH_DEBT #391, 2026-10-30)

**Status:** the PostHog drop filters are live: step 1 since 2026-10-30, and steps 7, 8 and the old-build part of 5 since
2026-10-31 (owner yes each time), five more filters since 2026-11-14 (owner `filters 1-5`; section
"The November 2026 filters" below), and four more since 2026-11-14 20:17Z (owner `A`; section "The filters N6–N9"). The source fixes (steps 2–6 and 9) are in the app since PR #925 (2026-11-13, owner
`391 A`); they act on the builds that have it. Upstream issues: thebayaan/Bayaan#510, #511 and #512.

## The problem

PostHog took about 45,000 events a day, and the free 1,000,000 of the period ran out on 2026-10-28. PostHog now drops
every new event until the period resets on 2026-11-01 13:08Z. About 800 people use the app each day, and each one sends
about 55 events a day.

PostHog bills each event. A batch does not change the count: the app already sends events in batches (20 events or
30 s, `services/analytics/qariahPostHogClient.ts`), and that saves battery and requests, not billed events. To send fewer
events, the app must send fewer events, or put several counts on one event.

## What the data shows

Data: HogQL, 2026-10-01 13:08Z to 2026-10-29, 1.2 M events, 8,585 users. A "side effect" is an event that the code
sends when a track ends or starts, not when the user acts.

| Event | Events | Finding |
|---|---|---|
| `Application Backgrounded`, `Application Became Active`, `Application Opened` | 173 k | The PostHog SDK sends them. The app sends its own `app_backgrounded`, `app_opened` and `cold_start_began`. No script, saved insight or dashboard reads the SDK copies. |
| `playback_paused` | 76 k | 56 k come 2 s or less before `playback_completed` or `playback_skipped`: the end of a track. About 20 k are real pauses. The saved insight "Playback paused (daily, possible audio issue signal)" counts mostly track ends. |
| `playback_resumed` | 65 k | 39 k come 3 s or less after `playback_started`, and 14 k after `playback_completed`: the start of a track. About 8 k come after a real pause. |
| `playback_skipped` | 47 k | 42 k come 3 s or less after `playback_completed`: the queue moved to the next track by itself. About 5 k are real skips. |
| `app_backgrounded` | 126 k | 35 k come less than 3 s after the app opened. iOS sends `inactive` when the user pulls down Control Center or the notification list, and the code counts `inactive` as background. |
| `app_opened` | 87 k | 14 k come less than 3 s after `app_backgrounded`: the same `inactive` flicker. |
| `mushaf_page_opened` | 76 k | 37 k distinct pages in a session. The other 39 k open a page that the session already opened (a swipe back and forward). |
| `$feature_flag_called`, flag `diagnostics_mode` | 41 k | The SDK sends one each time the app reads the flag. No experiment reads this flag. |
| `reciter_profile_surahs_rendered` | 34 k | The same count as `reciter_selected`. The failure twin, `reciter_profile_surahs_stalled`, stays. |
| `playback_seeked` | 31 k | 16 k groups of 3 s. One drag of the slider sends several events. |

## The proposal

Rule: keep each signal, and send it once. Fix a side effect at its source, because it also makes the metric wrong.

| # | Change | Where | Events cut (28 days) | Signal lost |
|---|---|---|---|---|
| 1 | Drop the three SDK lifecycle events | PostHog drop filter (**live 2026-10-30**), then `before_send` in the app | 173 k | None |
| 2 | Send `playback_paused` only for a pause that is not the end of a track | Source: `services/audio/ExpoAudioProvider.tsx` (upstream bug) | 56 k | None; the pause metric becomes correct |
| 3 | Send `playback_resumed` only after a real pause | Same | 57 k | None; same |
| 4 | Send `playback_skipped` only for a skip by the user; mark an automatic advance on `playback_started` (`source: 'autoplay'`, a value that the type already has) | Source: `services/player/store/playerStore.ts` (upstream bug) | 42 k | None; the skip metric becomes correct |
| 5 | Count only `background`, not `inactive`, for `app_backgrounded` and `app_opened` | Source: `app/_layout.tsx` (`AnalyticsConnector`, upstream bug); old builds: PostHog drops `app_backgrounded` with `session_duration_ms` < 3000 (**live 2026-10-31**) | 49 k | None; a flicker is not a session |
| 6 | Send `mushaf_page_opened` once for each page in a Mushaf session | Source: `components/mushaf/main.tsx` | 39 k | None for "pages opened" (distinct pages). The daily card's "Mushaf pages" then counts distinct pages, which is the better number |
| 7 | Drop `$feature_flag_called` for `diagnostics_mode` | PostHog drop filter with a property condition (**live 2026-10-31**) | 41 k | None; no experiment reads it. The other flags keep their exposure events |
| 8 | Drop `reciter_profile_surahs_rendered` | PostHog drop filter (**live 2026-10-31**), then `before_send` | 34 k | None; `reciter_selected` is the same count, and the stall event stays |
| 9 | Send one `playback_seeked` for each drag (the first position and the last), not each step | Source: `services/player/store/playerStore.ts` | 15 k | None; the from and to positions stay |

**Keep as they are:** `playback_started`, `meaningful_listen`, `playback_completed`, `app_opened` (real opens; 7 saved
insights and the triage script read it), `cold_start_began`, `splash_hidden`, `screen_content_rendered`,
`mushaf_page_read`, `mushaf_session_ended`, the onboarding, sign-in, download, notification and health events.

**Total:** about 506 k of 1.2 M events (42%), about 0.75 M a month. The PostHog filters (1, 7, 8 and the old-build part
of 5) work on every installed build at once, the production builds too, and PostHog does not bill a dropped event.
Together they cut about 283 k (24%). The source fixes (2–6, 9) work as people update.

**Not proposed:** a sample (for example 25% of an event). A sample breaks a count for each user and each build, and the
triage and the daily card read both.

## Where it goes

- Steps 1, 7, 8 and the old-build part of 5: the PostHog drop filters (transformations; Data pipeline → Transformations
  in PostHog). Each one runs `return null` on the events that match its filter. Before each went live, a test call
  (`hog_functions/<id>/invocations/`) dropped a matching sample event and kept a near miss: a `$feature_flag_called`
  event for another flag, `reciter_profile_surahs_stalled`, and `app_backgrounded` at 3,000 ms and at 125,000 ms.

  | Step | Hog function id | Drops |
  |---|---|---|
  | 1 | `01a18fc6-1788-0000-2a84-ac05919585e7` | `Application Backgrounded`, `Application Became Active`, `Application Opened` |
  | 7 | `01a1913a-8ee9-0000-eeac-a1ff7dac4af5` | `$feature_flag_called` where `$feature_flag` = `diagnostics_mode` |
  | 8 | `01a1913a-91ff-0000-a257-d2e0c82d087a` | `reciter_profile_surahs_rendered` |
  | 5 (old builds) | `01a1913a-9499-0000-267f-fc03a5854858` | `app_backgrounded` where `session_duration_ms` < 3000 |

  To stop a drop, disable its function in PostHog. A dropped event is gone: PostHog does not store it.
- Steps 2–6 and 9: Sprint 52 (handoff item 7). Steps 2–5 and 9 are bugs in upstream Bayaan's analytics: fix them on
  the Qariah side first, then send an upstream PR (Bayaan's PostHog bill has the same side effects).
- After the fix: update the saved insight "Playback paused (daily, possible audio issue signal)" and the daily card's
  "Mushaf pages" label.

## The November 2026 filters (live since 2026-11-14 19:29Z)

On 2026-11-14 the period (2026-11-01 13:08Z to 2026-12-01 13:08Z) had 461,873 stored events at about 38,000 a day, so it
would run out on about 2026-11-28. PR #925 is in no released build, so these five filters act on the installed builds
until people update. The counts are events a day, 2026-11-07 to 11-14 (HogQL). Before each went live, a test call
dropped a matching event and kept a near miss (and a missing or non-number `$app_build`, which filters 4 and 5 keep).

| Filter | Hog function id | Drops | Saves a day | Real data lost a day |
| --- | --- | --- | --- | --- |
| N1 | `01a1db88-76c5-0000-810c-316bf28f7a2b` | `playback_resumed` where `position_ms` < 3000 (97% of the resumes at a track start, 5% of the resumes after a real pause) | 1,848 | about 18 real resumes |
| N2 | `01a1db88-7803-0000-c0c7-e97f8471e312` | `$feature_flag_called` where `$feature_flag` = `playback_health` | 392 | none |
| N3 | `01a1db88-791d-0000-0609-f9edfb10fc38` | `$feature_flag_called` and `$experiment_exposure` where `$feature_flag` = `nonblocking_splash_v2` (the A/B ended 2026-10-30; STB-07 and PERF-01 read `boot_splash_flag_resolved`, which stays) | 648 | none |
| N4 | `01a1db88-7a3c-0000-a042-3400fde73c9b` | `playback_paused` where `$app_build` < 4577 (74% are a track end) | 2,675 | about 698 real pauses |
| N5 | `01a1db88-7b66-0000-0ace-ffb7fcddf470` | `playback_skipped` where `$app_build` < 4577 (91% are the automatic advance) | 1,729 | about 163 real skips |

Build 4577 is the first `qariah-main` build with PR #925 (`e41215ad2`: 4,192 commits plus the offset 385). A build
from 4577 sends `playback_paused` and `playback_skipped` only for a real pause or skip, so N4 and N5 keep its events.

**Stop rule for N4 and N5:** disable them when production on both stores is build 4577 or later. Nothing disables them
by itself. Until then the saved insights "Playback paused", "Skip vs completion" and "Most-skipped surahs" count only the
builds from 4577. N1, N2 and N3 stay on.

Not possible in a filter, because one event does not show it: the repeat `mushaf_page_opened` (about 1,400 a day) and
the iOS flicker `app_opened` (about 500 a day). Only the in-app change (PR #925) cuts them. (N7 below drops every
`playback_seeked`, so the merged seeks of PR #925 no longer reach PostHog.)

## The filters N6–N9 (live since 2026-11-14 20:17Z)

**The question (owner, 2026-11-14):** is about 1 M events a month reasonable for a user base as small as Qariah's?
**The answer:** yes. PostHog counts actions, not people. From 2026-11-07 to 11-13 (HogQL, 253,150 events) about 832
people a day used the app and each sent about 43 events a day; 8,789 people used it in the 30 days to 11-14. A track
played sends about 5.0 playback events (2.6 after N1–N5 and PR #925). No device or bug sends a large share: the median
user sent 31 events in the week, and the top 10 users sent 6.6%. The decision page:
https://claude.ai/artifact/HcxkBeDcE3dRdAp1jZLoay (owner reply `A`).

These four events had no reader: no script in `scripts/`, no saved insight (25 checked), no test case in
`docs/operations/regression-test-plan.md`, and no PostHog experiment. The counts are events a day, 2026-11-07 to 11-13.
Before each went live, a test call dropped each matching event and kept each near miss (14 calls, all correct).

| Filter | Hog function id | Drops | Saves a day | What we lose |
| --- | --- | --- | --- | --- |
| N6 | `01a1dbb4-e5ec-0000-eed2-f9dd0ddce914` | every `app_backgrounded` (step 5's filter for under 3 s stays on, as the fallback when N6 is off) | 3,186 | the session length `session_duration_ms`; nothing reads it |
| N7 | `01a1dbb4-e794-0000-ecd7-98a4b041eecb` | every `playback_seeked` | 1,234 | the seek count |
| N8 | `01a1dbb4-e9cd-0000-28df-49a2b8649031` | `onboarding_step_viewed` (`onboarding_started`, `_completed` and `_skipped` stay) | 357 | the views of each onboarding step |
| N9 | `01a1dbb4-ebad-0000-b603-77f3446413a3` | `$feature_flag_called` and `$experiment_exposure` where `$feature_flag` = `local_notifications_holdout` | 361 | nothing: each event carries the arm in the super property `notif_holdout` |

Together about 5,100 events a day, about 154,000 in 30 days. After N1–N9 the app sends about 23,700 events a day (about
28 for each daily user), so the free 1 M lasts until about 1,170 people a day (about 1,270 when production has PR #925).
To add an event back, disable its filter; the events of the gap stay lost. Script and state:
`~/claude/.scratch/posthog-filters/filters-n6.py`, `filters-state-n6.json`.

**The quota stop.** The PostHog account has no payment method, so at 1 M events PostHog stores nothing more until the
next period (2026-10-28 to 11-01). Every Qariah event is anonymous (`$process_person_profile` false on 253,150 of
253,150), and above 1 M an anonymous event costs $0.00005 ($5 for each 100,000). Owner decision `A`: the owner adds a
payment method and a $25 monthly billing limit on Product analytics (1.5 M events), so a busy month costs at most $25
and does not stop the data at 1 M.

**Not done, on purpose: a count on the device in place of each event** (owner question, 2026-11-14). For an event with
no reader a drop is better than a count (a daily count of `app_backgrounded` still sends about 830 events a day). A
summary event for each track saves only about 2,000 events a day after N1–N5 and PR #925 (about $3 a month above the
free 1 M). A count arrives late or never when Android kills the app or the app freezes, and those are the sessions that
the ANR and background-kill work needs. A count also loses the order and the time that `scripts/lib/journey-steps.mjs`
reads. Look again when the PostHog bill passes $50 a month (about 2 M events).
