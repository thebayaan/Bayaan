# Bayaan: Quran Foundation event dictionary (draft)

**Status:** draft for review by the Quran Foundation (QF) data team. No
partner spec for Bayaan exists yet; this dictionary applies the Partner
Tracking Standard (v1.0 draft) to Bayaan and proposes the rest.
**Machine-readable catalog:** `services/analytics/qf/qfEventCatalog.ts`.
**Checked by:** _to be filled in by the Bayaan engineer who confirms each
entry (standard §7.2)._

## How events reach QF

The app sends batches to Bayaan's relay, `POST {Bayaan API}/v1/qf/events`
(contract: bayaan-backend `docs/qf-analytics.md`). The relay validates them,
adds `user_id`, `geo_country`, `clock_offset_ms`, `device_category` and
`device_operating_system`, and forwards them to the QF Analytics Events API.
The app holds no QF credentials.

- **On/off.** Off unless `EXPO_PUBLIC_BAYAAN_QF_ANALYTICS_ENABLED=true` and a
  Bayaan API URL and API key are configured. The global
  `EXPO_PUBLIC_ANALYTICS_ENABLED=false` and the Settings → Privacy opt-out
  (the same switch as PostHog) turn it off; opting out clears the unsent
  queue. Until the saved opt-out choice has loaded, events wait in memory.
- **Credential.** One per request in `Authorization: Bearer`: the Bayaan QF
  session for events that happened while signed in, the Bayaan API key for
  the rest. Signed-in status is recorded when the event happens (§4.2), and a
  request never mixes the two. A signed-in event whose session has ended
  (signed out before delivery, or a `401`) is delivered with the API key, so
  it arrives without `user_id`. Sign-out waits up to 2 seconds for queued
  events to go with the session.
- **Device header.** `X-Bayaan-Device: ios|android` + `/mobile|/tablet`.
- **Sending.** Every 10 seconds, at 20 queued events, and when the app goes
  to the background; at most 25 events and 512 KiB per request; one request
  in flight at a time. The queue is persisted (at most 500 events, older than
  7 days dropped). `429`/`5xx`/network: retried later with the same
  `event_id`s and batch fields (exponential backoff, `Retry-After` honoured).
  `404`: no more sends this launch, queue kept. `413`: the batch is halved.
  Events the relay rejects in a `202` (including `duplicate`) are dropped.

## Context properties (every event)

| Property | Bayaan value |
| --- | --- |
| `page_location` | `bayaan://<route>`, the expo-router route pattern of the screen on top when the event happened, e.g. `bayaan://home/reciter/[id]`, `bayaan://mushaf/[page]`, `bayaan://settings`. Dynamic segments stay as `[id]`, so no ID or token is ever in it; the content is in each event's own parameters. Tab groups keep their name (`home`, `search`, `surahs`, `collection`, `settings`). Before the first screen: `bayaan://`. |
| `locale` | The app's interface language (i18next), e.g. `en`, `ar`, `ur`. |
| `build_id` | `<version>+<build number>[.<git short hash>]`, e.g. `2.4.0+1312.a1b2c3d`. |
| `session_number` | §4.3, kept in app storage. Time in the background counts toward the 30-minute gap. |
| `batch_page_id` | The screen of the session: 1 for the first, +1 on every `page_view`. A session that starts on an open screen starts at 1. |
| `batch_ordering_id`, `batch_event_index` | Set when an event is first sent, unchanged on resends. `batch_event_index` is the event's position among that page's events in the request. |
| `engagement_time_msec` | Milliseconds the app was in the foreground (`AppState` `active`) since the previous event on this screen; 0 for a `page_view` and for the first event of a session. |

`anonymous_id` is created on the first launch with analytics on, in the
standard format, and kept in app storage (MMKV) until the app is uninstalled.
`session_id` is the session start in Unix seconds. `occurred_at` has
milliseconds and is strictly increasing within a launch.

## Wired events

### `page_view`

| Field | Entry |
| --- | --- |
| Kind | action |
| What the person did | Opened a screen of the app. |
| When it fires | When the screen's path changes (navigation, a deep link, the first screen at launch). Returning from the background does not send one. |
| Where | Every screen |
| Content involved | The screen, through `page_location` |
| Parameters | Context properties only |
| Version | 1 (2026-12-10) |
| Notes | Two paths with the same route pattern (reciter A, then reciter B) are two page views with the same `page_location`. |

### `quran_reading_time`

| Field | Entry |
| --- | --- |
| Kind | time (reading) |
| What the person did | Had mushaf pages on screen in the Quran reader. |
| Where | The mushaf reader (`bayaan://mushaf`, `bayaan://mushaf/[page]`), paged and continuous modes |
| Starts counting when | The app is in the foreground, the reader is the focused screen (no sheet or screen pushed over it), and the pages' verse data has loaded |
| Stops counting when | The app leaves the foreground (including iOS `inactive`), another screen covers the reader, the reader closes, the pages change (the seconds go to the new pages' bucket) |
| Sent when | Every 5 counted seconds, and when counting stops |
| Buckets | Pages on screen, reading mode, rewayah, mushaf script |
| Parameters | `duration_seconds`: seconds since the bucket's previous event; `page_number`: the (first) mushaf page on screen; `surah_number`: surah of the first verse on screen; `ranges`: verses on screen, e.g. `112:1-112:4,113:1-113:2`; `reading_mode`: `arabic` (mushaf pages) or `verse-by-verse` (list view); `rewayah_id`: Bayaan rewayah, e.g. `hafs`, `warsh`; `mushaf_renderer`: Bayaan script and layout (`dk_v1`, `dk_v2`, `dk_indopak`, `qcf_v2`) |
| Example | `{"duration_seconds":5,"page_number":604,"surah_number":112,"ranges":"112:1-112:4,113:1-113:2","reading_mode":"arabic","rewayah_id":"hafs","mushaf_renderer":"dk_v1"}` |
| Version | 1 (2026-12-10) |
| Notes | `mushaf_id` is not sent: Bayaan's scripts are not QF mushaf IDs. Facing pages (iPad) count as one bucket with both pages' verses in `ranges`; QF may prefer `screen_time_sample` there (§5.5). Ranges are Hafs verse keys whatever the rewayah. No idle timeout, as the standard asks. |

### `audio_listening_time`

| Field | Entry |
| --- | --- |
| Kind | time (listening) |
| What the person did | Listened to a recitation. |
| Where | Anywhere the player plays: the app, the lock screen, CarPlay and Android Auto, in the background |
| Starts counting when | The native player is playing and not buffering (Bayaan's `ListenSession` segments) |
| Stops counting when | Pause (button, lock screen, headphones, interruption), stall, track end, skip, another track or queue taking over, speed change |
| Sent when | At each stop, every 60 seconds while playing, and when the app goes to the background (counting goes on) |
| Buckets | Surah, reciter, rewayah, speed |
| Parameters | `duration_seconds`; `surah_number`; `recitation_id`: Bayaan reciter ID; `rewayah_id`: Bayaan rewayah ID (left out when the track names none); `playback_speed`: `1x`, `1.25x` … |
| Example | `{"duration_seconds":60,"surah_number":2,"recitation_id":"<reciter id>","rewayah_id":"hafs","playback_speed":"1x"}` |
| Version | 1 (2026-12-10) |
| Notes | Uploaded user recordings are not tracked. Unlike the web rule, background playback counts: listening is the app's main use and continues on the lock screen. `range` (§5.3) is **not sent yet**: verse timings exist for only some reciters and need per-rewayah numbering; proposed for v2. A seek inside a track does not end the slice yet. |

### Playback actions

All carry `surah_number`, `recitation_id` and `rewayah_id` (when known). They
fire on the native player's state, so a lock-screen or headphone action
counts the same as a button.

| event_name | What the person did | When it fires | Own parameters | Related |
| --- | --- | --- | --- | --- |
| `audio_playback_started` | A recitation track started playing. | When the native player first plays a track (also when the queue moves on by itself) | `source`: `queue` (the person's play) or `autoplay` (the queue moved on); `position_seconds`; `playback_speed` | → paused / completed / skipped |
| `audio_playback_paused` | Paused the recitation. | When playback stops away from the track end, not during a stall | `position_seconds`; `listened_seconds` since the last start or resume | → resumed |
| `audio_playback_resumed` | Resumed a paused recitation. | When playback starts again after a pause | `position_seconds` | |
| `audio_playback_completed` | Heard a track to its end. | Automatically, at the track end | `track_duration_seconds`; `listened_seconds`; `completion_pct` (listened time / duration) | |
| `audio_track_skipped` | Skipped to the next or previous track. | On the skip | `direction`: `next` or `prev`; `position_seconds`; `listened_seconds` | |

Version 1 (2026-12-10) for each.

### Sharing

| event_name | What the person did | When it fires | Parameters |
| --- | --- | --- | --- |
| `share_clicked` | Opened the share sheet for a link. | When the system share sheet is asked for | `content_type`: `verse`, `surah`, `mushaf`, `reciter` or `adhkar`; `item_id`: `2:255` for a verse, else the link's path after its type (`2`, `604`, `<reciter>/2`, `<category>`) |
| `share` | Shared it. | When the share sheet reports a share | as above, plus `method`: the iOS activity type (e.g. `com.apple.UIKit.activity.CopyToPasteboard`) |
| `share_dismissed` | Closed the share sheet without sharing. | When iOS reports a dismissal | as `share_clicked` |

Where: every link share (`utils/shareUtils.ts`): surah, reciter, recitation,
mushaf page, adhkar. Version 1 (2026-12-10). **Notes:** Android reports a
share whenever its sheet closes, so on Android `share` means the sheet closed
(shared or dismissed) and there is no `share_dismissed`. Verse image and text
shares from the verse sheet are not wired yet (proposed).

### Account

| event_name | What the person did | When it fires | Parameters |
| --- | --- | --- | --- |
| `sign_in` | Signed in with their Quran Foundation account. | After the sign-in completes (the session is saved) | `method`: `quran_foundation` |
| `sign_out` | Signed out of it. | When the person confirms sign-out, before the session is revoked | `method`: `quran_foundation` |

Where: Settings → account card (and the OAuth return screen for sign-in).
Version 1. Startup session restore is not a sign-in; a session the server
revokes sends no `sign_out`.

## Proposed (not sent yet)

| Proposed event | From Bayaan behaviour (PostHog event) | Kind | Notes |
| --- | --- | --- | --- |
| `mushaf_page_changed` | `mushaf_page_opened` | action | Required by §6.2 (next/previous page, jump). |
| `mushaf_closed` | `mushaf_session_ended` | action | |
| `audio_seeked` | `playback_seeked` (defined, not fired today) | action | Should also end the listening slice. |
| `audio_speed_changed` | `rate_changed` | action | Listening time already splits by speed. |
| `audio_queue_modified` | `queue_modified` | action | |
| `reciter_selected`, `rewayah_changed` | same names | action | |
| `audio_download_started`, `audio_download_completed` | `download_started`, `download_completed` | action | Not `file_download`: an offline audio download, not a link. |
| `recitation_loved`, `recitation_unloved` | `favorite_toggled` | action | |
| `playlist_created`, `playlist_item_added`, `playlist_item_removed` | `playlist_modified` | action | |
| `search_query` | `search_performed` | action | Required by §6.1; query truncated to 100 characters (§9.5). |
| `translation_selected` | `translation_viewed` | action | |
| `ambient_sound_toggled` | `ambient_toggled` | action | |
| `adhkar_session_started`, `adhkar_session_completed`, `tasbeeh_completed` | same names | action | Not Quran content; QF to say whether it wants them. |
| `recitation_practice_started`, `recitation_practice_stopped` | `recitation_tracking_*` | action | The person reciting to the app; never audio or transcripts. |
| `ayah_identify_started`, `ayah_identify_ended` | `recitation_identify_*` | action | "Which ayah?" |
| `range` on `audio_listening_time` | — | time | v2, see above. |
| Verse share card / text share | — | action | `share_clicked` / `share` from the verse sheet. |

## PostHog events not mapped

| PostHog event | Why |
| --- | --- |
| `meaningful_listen`, `mushaf_page_read` | Thresholds Bayaan applies (30 s / 10 %, 15 s): interpretation, which the standard leaves to QF (§2). The time events carry the raw seconds. |
| `app_opened`, `app_backgrounded` | QF derives sessions itself. |
| `content_update_applied`, `content_withdrawn`, `content_update_failed`, `recitation_model_downloaded`, `recitation_tracking_error`, `recitation_tracking_locked` | App maintenance and diagnostics, not behaviour with content. |

## Questions for QF

1. `page_location` for an app: is `bayaan://<route pattern>` acceptable?
2. Background listening: count it (as here) or follow the web rule?
3. Facing pages: one reading bucket (as here) or `screen_time_sample`?
4. `share` on Android cannot tell a share from a dismissal: keep it, or send
   only `share_clicked` there?
5. Do you want adhkar and recitation-practice events?

## Release log

| Feature | Release time (UTC) |
| --- | --- |
| First Bayaan QF events (this dictionary, v1) | _not released yet_ |
