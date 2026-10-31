# PostHog event cut: a proposal (TECH_DEBT #391, 2026-10-30)

**Status:** proposal. The owner decides each line. Step 1 (the three SDK lifecycle events) is live since 2026-10-30.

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
| 5 | Count only `background`, not `inactive`, for `app_backgrounded` and `app_opened` | Source: `app/_layout.tsx` (`AnalyticsConnector`, upstream bug); old builds: PostHog drops `app_backgrounded` with `session_duration_ms` < 3000 | 49 k | None; a flicker is not a session |
| 6 | Send `mushaf_page_opened` once for each page in a Mushaf session | Source: `components/mushaf/main.tsx` | 39 k | None for "pages opened" (distinct pages). The daily card's "Mushaf pages" then counts distinct pages, which is the better number |
| 7 | Drop `$feature_flag_called` for `diagnostics_mode` | PostHog drop filter with a property condition | 41 k | None; no experiment reads it. The other flags keep their exposure events |
| 8 | Drop `reciter_profile_surahs_rendered` | PostHog drop filter, then `before_send` | 34 k | None; `reciter_selected` is the same count, and the stall event stays |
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

- Steps 7, 8 and the old-build part of 5: the PostHog drop filters, after the owner's yes.
- Steps 2–6 and 9: Sprint 52 (handoff item 7). Steps 2–5 and 9 are bugs in upstream Bayaan's analytics: fix them on
  the Qariah side first, then send an upstream PR (Bayaan's PostHog bill has the same side effects).
- After the fix: update the saved insight "Playback paused (daily, possible audio issue signal)" and the daily card's
  "Mushaf pages" label.
