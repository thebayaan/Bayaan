# Bayaan: Quran Foundation event dictionary (draft)

**Status:** draft, reviewed by the Quran Foundation data team on 2026-12-19
(their answers are below). It applies the Partner Tracking Standard (v1.0
draft) to Bayaan. Nothing in it is released yet.
**Machine-readable catalog:** `services/analytics/qf/qfEventCatalog.ts`. The
relay's allow-list (bayaan-backend `src/lib/qfAnalyticsValidation.ts`)
mirrors it.
**Checked by:** each entry names the Bayaan engineer who confirmed it against
the code (standard §7.2). "Basit Minhas (code read, 2026-12-19)" means the
trigger, parameters and example were checked in the code, not yet on a
device.

## How events reach Quran Foundation

The app sends batches to Bayaan's relay, `POST {Bayaan API}/v1/qf/events`
(contract: bayaan-backend `docs/qf-analytics.md`). The relay validates them,
adds `user_id`, `geo_country`, `clock_offset_ms`, `device_category` and
`device_operating_system`, and forwards them to the Quran Foundation
Analytics Events API. The app holds no Quran Foundation credentials.

- **On/off.** On by default with a Bayaan API URL and key.
  `EXPO_PUBLIC_BAYAAN_QF_ANALYTICS_ENABLED=false`, the global
  `EXPO_PUBLIC_ANALYTICS_ENABLED=false` and the Settings → Privacy switch
  (the same switch as PostHog) turn it off. Opting out clears the unsent
  queue, aborts pending requests, ends the session and rotates the anonymous
  ID. Until the saved choice has loaded, events wait in memory.
- **Opt-out purge.** Turning analytics off also asks the relay to drop the
  events it has not delivered yet (`POST /v1/qf/events/opt-out`,
  `services/analytics/qf/qfOptOutPurge.ts`). Signed in: `{}` with the
  session, which drops the account's undelivered events from every device.
  Guest: the API key is shared, so the app names its events: it keeps the
  IDs (only the IDs and the device ID) of the events it sent with the API
  key in the last 7 days, at most 5,000, and sends them with the device ID
  from before the rotation, 500 per request. The purge goes after a request
  the opt-out cut off has settled. Guest purges are saved and retried with
  back-off (from 30 seconds to 15 minutes), also after a restart; the
  account purge is retried while the app runs and stops if analytics is
  turned back on (it would drop the new events too). Signing out with
  analytics off sends the account purge again, and waits up to 5 seconds
  for it, before the session is revoked: afterwards nothing can purge that
  account's events; it only ever purges the account signing out. Only the
  switch from on to off purges: a launch with analytics already off sends
  none (the account purge would drop events another device of that account
  sends with analytics on). Best effort: none of this blocks the screen.
  Events already delivered to Quran Foundation are not affected.
- **The switch is per device.** It is saved in the app's local storage
  (`store/analyticsConsentStore.ts`) and is not synced across a person's
  devices: neither the app's sync nor the settings API carries it. Turning it
  off on a phone leaves a tablet signed in to the same account sending.
- **Release builds.** A build without version metadata sends nothing; only a
  development build may send `build_id` `dev`, and a release build drops any
  queued `dev` event (`analyticsBuildId`, `qfEventQueue.ts`).
- **Credential.** One per request in `Authorization: Bearer`: the Bayaan
  session of the Quran Foundation account for events that happened while
  signed in, the Bayaan API key for the rest. Signed-in status is recorded
  when the event happens (§4.2), and a request never mixes the two. A
  signed-in event whose session has ended (signed out before delivery, or a
  `401`) is delivered with the API key, so it arrives without `user_id`.
  Sign-out waits up to 2 seconds for queued events to go with the session.
- **Device header.** `X-Bayaan-Device: ios|android` + `/mobile|/tablet`.
- **Sending.** Every 10 seconds, at 20 queued events, when the app goes to
  the background, and after every listening send (Android pauses JavaScript
  timers with the screen locked; see `audio_listening_time`). At most 25
  events and 512 KiB per request; one request in flight at a time. The queue
  is persisted: at most 5,000 events (oldest dropped first), events older
  than 7 days dropped. `429`/`5xx`/network: retried later with the same
  `event_id`s and batch fields (exponential backoff, `Retry-After`
  honoured). `404`: no more sends this launch, queue kept. `413`: the batch
  is halved. Events the relay rejects in a `202` (including `duplicate`) are
  dropped.

### Known differences from the standard

| Topic | Standard | Bayaan | Status |
| --- | --- | --- | --- |
| Send interval | Every 5 seconds | Every 10 seconds (plus the triggers above) | Accepted by the data team, 2026-12-19 |
| Session start time | Corrected for the phone clock | Not corrected in the app; the relay sends `clock_offset_ms` | Accepted; Quran Foundation corrects it |
| Background listening | Web rule: not counted | Counted | Accepted (answer 2) |
| Android share outcome | `share` or `share_dismissed` | Only `share_clicked` | Accepted (answer 4) |

## Context properties (every event)

| Property | Bayaan value |
| --- | --- |
| `page_location` | `bayaan://<route>`, the expo-router route pattern of the screen on top when the event happened, e.g. `bayaan://home/reciter/[id]`, `bayaan://mushaf/[page]`, `bayaan://settings`. Dynamic segments stay as `[id]`, so no ID or token is ever in it; what was opened goes in `page_view`'s `item_id`, and the content in each event's own parameters. Tab groups keep their name (`home`, `search`, `surahs`, `collection`, `settings`). Before the first screen: `bayaan://`. |
| `locale` | The app's interface language (i18next), e.g. `en`, `ar`, `ur`. |
| `build_id` | `<version>+<build number>[.<git short hash>]`, e.g. `2.4.0+1312.a1b2c3d`. Never `dev` in a release build (above). |
| `session_number` | §4.3, kept in app storage. Time in the background counts toward the 30-minute gap. |
| `batch_page_id` | The screen of the session: 1 for the first, +1 on every `page_view`. A session that starts on an open screen starts at 1. |
| `batch_ordering_id`, `batch_event_index` | Set when an event is first sent, unchanged on resends. `batch_event_index` is the event's position among that page's events in the request. |
| `engagement_time_msec` | Milliseconds the app was in the foreground (`AppState` `active`) since the previous event on this screen; 0 for a `page_view` and for the first event of a session. |

`anonymous_id` is created on the first launch with analytics on, in the
standard format, and kept in app storage (MMKV) until opt-out or uninstall.
`session_id` is the session start in Unix seconds. `occurred_at` has
milliseconds and is strictly increasing within a launch.

A whole event as the app queues it (the relay adds its fields on top):

```json
{
  "event_id": "5b0c4e1a-2f7d-4c1e-9a65-0d2b7f1c8e44",
  "name": "page_view",
  "version": 1,
  "anonymous_id": "1384729145.1791640874",
  "session_id": "1797666000",
  "occurred_at": "2026-12-19T08:00:00.120Z",
  "properties": {
    "item_id": "b3bca7d8-eb4a-4daf-be85-34284d37bc57",
    "page_location": "bayaan://home/reciter/[id]",
    "locale": "en",
    "build_id": "2.4.0+1312.a1b2c3d",
    "session_number": 3,
    "batch_page_id": 2,
    "engagement_time_msec": 0
  }
}
```

The examples below show each event's own parameters only.

## Wired events

Version 1 for every event: none has been released, so the changes of
2026-12-19 did not raise a version.

### `page_view`

| Field | Entry |
| --- | --- |
| Kind | action |
| What the person did | Opened a screen of the app, or came back to the app after the session had ended. |
| When it fires | When the screen's path changes (navigation, a deep link, the first screen at launch), and when the app returns to the foreground after 30 minutes or more, for the screen on top (the new session's first screen). A return within the session sends none. |
| Where it fires | Every screen |
| Code | `app/_layout.tsx` → `qfAnalytics.screenViewed`; `QfAnalyticsClient.screenViewed` and `setAppActive` |
| Parameters | `item_id` (optional): what was opened, on these screens only: reciter (`reciter/[id]`, `reciter-downloads/[reciterId]`: Bayaan reciter ID), surah (`quran/[surah]`, `quran/[surah]/[ayah]`, `reciter/[slug]/[surah]`: surah number), playlist (`playlist/[id]`, `system-playlist/[id]`), dhikr (`adhkar/[superId]/[dhikrId]`, `adhkar/saved/[dhikrId]`). Never a query string, a token or an uploaded file's name. |
| Example | `{"item_id":"b3bca7d8-eb4a-4daf-be85-34284d37bc57"}` (Mishary Alafasi's reciter page); `{}` on Settings |
| Version | 1 |
| Checked by | Basit Minhas (code read, 2026-12-19) |
| Notes | Two paths with the same route pattern (reciter A, then reciter B) are two page views with the same `page_location` and different `item_id`. The mushaf page is not an `item_id`: `quran_reading_time` carries the pages. |

### `quran_reading_time`

| Field | Entry |
| --- | --- |
| Kind | time (reading) |
| What the person did | Had mushaf pages, or the verse-by-verse list, on screen in the Quran reader; or had verses on screen in the full player's verse view. |
| Where it fires | The mushaf reader (`bayaan://mushaf`, `bayaan://mushaf/[page]`): paged, two-page spread (iPad) and verse-by-verse list (`screen: mushaf`). The verse view of the full player, wherever it is opened (`screen: player`). |
| Code | Reader: `services/analytics/qf/qfReadingTimer.ts`, fed by `services/mushaf/readerPresence.ts` (`components/mushaf/main.tsx`) and `qfReaderDependencies.ts`. Player: `components/player/v2/PlayerContent/QuranView/usePlayerReadingTime.ts` (the rows the list reports on screen) through `services/analytics/qf/qfContentTime.ts` |
| Starts counting when | The app is in the foreground, the reader is the focused screen, nothing covers it, and the pages' verse data has loaded |
| Stops counting when | The app leaves the foreground (including iOS `inactive`), another screen is pushed over the reader, any action sheet opens over it (the verse sheet and its screens, the note, layout and audio option sheets, recitation practice), the full player opens over it, the reader closes. Counting resumes when the last sheet or the player closes. When the pages or a display setting change, the seconds go to a new bucket. |
| Sent when | Every 5 counted seconds, and when counting stops |
| Buckets | Pages on screen and every display parameter below |
| Parameters | `duration_seconds`: seconds since the bucket's previous event; `page_number`: the page on screen, the lower page on a two-page spread; `surah_number`: the surah of the first verse on that page; `ranges`: verses on screen, e.g. `112:1-112:4,113:1-113:5`; `reading_mode`: `arabic` (mushaf pages) or `verse-by-verse` (list view); `rewayah_id`: rewayah of the text, e.g. `hafs`, `warsh`; `mushaf_renderer`: Bayaan's script (`dk_v1`, `dk_v2`, `dk_indopak`, `qcf_v2`); `mushaf_id`: Quran Foundation mushaf of the page layout (below); `word_by_word`, `transliteration`, `inline_reflections`: shown or not (always `false` on mushaf pages, which show none of them; transliteration only for Hafs text); `bayaan_translation_id`: the translation shown, Bayaan's ID, only in the list view with translations on; `translations`: its Quran Foundation translation ID, when the crosswalk (`data/translationCrosswalk.ts`) has one or the ID already is one; `screen` (optional, always sent by this version): `mushaf` (the reader) or `player` (the full player's verse view) |
| Example | Mushaf page: `{"duration_seconds":5,"page_number":604,"surah_number":112,"ranges":"112:1-112:4,113:1-113:5,114:1-114:6","reading_mode":"arabic","rewayah_id":"hafs","mushaf_renderer":"dk_v1","mushaf_id":1,"word_by_word":false,"transliteration":false,"inline_reflections":false}`. List with a mapped translation: `{"duration_seconds":5,"page_number":1,"surah_number":1,"ranges":"1:1-1:7","reading_mode":"verse-by-verse","rewayah_id":"hafs","mushaf_renderer":"dk_v1","mushaf_id":1,"word_by_word":true,"transliteration":false,"inline_reflections":true,"bayaan_translation_id":"en.pickthall","translations":[19]}`. Clear Quran, the default, has no Quran Foundation ID: `"bayaan_translation_id":"clear-quran"` and no `translations`. |
| Version | 1 |
| Checked by | Basit Minhas (code read, 2026-12-19) |
| Player verse view | Counts while the full player is open, the app is in the foreground and no sheet is over the player. One bucket per set of verses on screen. `reading_mode` is always `verse-by-verse`, `mushaf_id` 1, `page_number` the Digital Khatt page of the first verse on screen (the list view's page map), `surah_number` that verse's surah. A rewayah track's rows name the Hafs verses they hold. `word_by_word`, `inline_reflections` and the translation follow the reader's settings, which the player shares; `transliteration` and the translation follow what the player shows. Example: `{"duration_seconds":5,"page_number":50,"surah_number":2,"ranges":"2:255-2:257","reading_mode":"verse-by-verse","rewayah_id":"hafs","mushaf_renderer":"dk_v1","mushaf_id":1,"word_by_word":false,"transliteration":false,"inline_reflections":false,"screen":"player","bayaan_translation_id":"en.pickthall","translations":[19]}` |
| Notes | `mushaf_id` describes the page layout, so the page numbers: `qcf_v2` (Mushaf 1440) with Hafs text draws the 1441H print generated from Mushaf 19 (`scripts/build-qcf-1441-layout.mjs`); every other case, including `qcf_v2` with another rewayah and the list view, uses the Madani page lines generated from Mushaf 1 (`scripts/rewayah/gen-mushaf-tables.mjs`). `mushaf_renderer` stays, since the fonts and the rewayah of the text differ within one layout. A two-page spread (iPad) is one bucket with both pages' verses in `ranges` (answer 3). Ranges are Hafs verse keys whatever the rewayah. No idle timeout, as the standard asks. |

### `audio_listening_time`

| Field | Entry |
| --- | --- |
| Kind | time (listening) |
| What the person did | Listened to a recitation in the main player, or to a recording they uploaded, or to the mushaf reader's own audio bar. |
| Where it fires | Anywhere the main player plays: the app, the lock screen, CarPlay and Android Auto, in the background (`player: main`). The audio bar of the mushaf reader, which plays a surah verse by verse with its own player (`player: mushaf`, below). |
| Code | `services/analytics/qf/qfListening.ts`. Main player: fed by `ListenSession` (`services/analytics/ListenSession.ts`) from `services/audio/ExpoAudioProvider.tsx`: the playing and stall edges from the player status, the position from the player's own status listener; in-app seeks from `playerStore.seekTo`, every other seek found from the position (Notes); verses from `listeningRange.ts` |
| Starts counting when | The native player is playing and not buffering |
| Stops counting when | Pause (button, lock screen, headphones, interruption such as a call), stall, track end, skip, another track or queue taking over (at the tap that picks it, even when the same track is picked again), removal of the playing track from the queue (at the removal, before the next track loads), speed change, seek from anywhere: the app's slider and +/-15 s buttons, the lock screen, the notification, headphones, the car. After a speed change or a seek a new record starts at once. |
| Sent when | At each stop, every 60 seconds while playing, and when the app goes to the background (counting goes on). The 60-second send is checked on every playing status the native player reports to its own listener (about every half second), which keeps running on Android with the screen locked while JavaScript timers are paused; a timer remains as a fallback. Each send also asks the queue to deliver. |
| Buckets | Track, speed and the stretch of the file between two sends |
| Parameters | `duration_seconds`: seconds listened (wall-clock, so at 1.5x a minute covers 90 seconds of the file); `surah_number`; `recitation_id`: Bayaan reciter ID; `rewayah_id`: Bayaan recording (rewayah) ID, left out when the track names none; `start_seconds`, `end_seconds`: position in the audio file at the start and end of the record, always; `range`: the verses heard, as inclusive Hafs keys `first-last`, only when the reciter has verse timings for the surah (the same timings that highlight the current verse); `playback_speed`: `1x`, `1.25x` …; `player` (optional, always sent by this version): `main` or `mushaf`. Own uploads: `own_upload: true`, `surah_number` only if the person labelled the upload with a surah, no reciter or rewayah, never the file name. |
| Example | `{"duration_seconds":60,"surah_number":2,"recitation_id":"b3bca7d8-eb4a-4daf-be85-34284d37bc57","rewayah_id":"5af2e1f8-8da2-47b1-adb4-ac0f2e33c246","start_seconds":312,"end_seconds":372,"range":"2:30-2:33","playback_speed":"1x","player":"main"}`; own upload: `{"own_upload":true,"surah_number":36,"duration_seconds":45,"start_seconds":0,"end_seconds":45,"playback_speed":"1x","player":"main"}`; mushaf audio bar: `{"surah_number":18,"recitation_id":"b3bca7d8-eb4a-4daf-be85-34284d37bc57","rewayah_id":"5af2e1f8-8da2-47b1-adb4-ac0f2e33c246","range":"18:1-18:10","duration_seconds":60,"playback_speed":"1x","start_seconds":0,"end_seconds":60,"player":"mushaf"}` |
| Version | 1 |
| Checked by | Basit Minhas (code read, 2026-12-19) |
| Mushaf audio bar | `services/audio/MushafAudioService.ts` reports every status of its player (playing, loaded, not buffering, position) through `store/mushafPlayerStore.ts` to `services/analytics/mushafListening.ts`, which feeds a second `qfListening` tracker. `recitation_id` and `rewayah_id`: the Bayaan reciter and recording of the rewayah loaded (`findReciterForRewayat`); a recording with no known reciter sends nothing. `range` from the surah's verse timings, which the bar always has. The record ends at a pause, the surah's end, a stop, another surah loading, a speed change and any jump in position (a verse repeat, next or previous verse, a tap on a verse), as for the main player; it is sent every 60 seconds from the player's status reports while it plays. |
| Notes | Background playback counts (answer 2). `range` leaves out an intro or silence before the first verse; reciters without timings carry only the file positions, from which the verses can be worked out later. The timings are kept from when they load, so the last record of a track keeps its `range` after the queue has moved on. A track holds one surah. Seeks outside the app reach the app only as a jump in the reported position: a position more than 2.5 seconds further on than the time since the last report allows at the current speed, or more than 2.5 seconds back, is a seek. The record then ends at the last position reported before it (`end_seconds`) and the next starts where the player landed. A smaller seek does not split the record, and a stall the player does not report only makes the position lag, so it is never taken for a seek. An in-app seek is reported by the app once, at the tap; positions the player reports from before it lands are ignored, so it splits the record once. Its `end_seconds` is the later of the store's position and the player's last report, or the player's last report alone when another seek (in the app or outside it) came after the store last took its position: the store takes an in-app seek's target only once the seek returns, and an outside seek only at its next update, one or two seconds later. |

### Study screens, surah info and adhkar (time)

Reading-type events follow the method of `quran_reading_time`: a one-second
tick credits one second to the content in front while the app is in the
foreground and the content has loaded; the seconds are sent every 5 counted
seconds and when counting stops (the screen closes, its content changes,
something covers it, the app leaves the foreground). No idle timeout. One
second goes to one piece of content: of the screens showing, only the one in
front counts (a verse sheet screen while its sheet is the top sheet; an adhkar
screen while it is the focused screen with no sheet or full player over it).
The mushaf reader stops counting while any sheet or the full player is over
it, so no second is counted twice. A new bucket starts whenever a parameter
changes. Code: `services/analytics/qf/qfContentTime.ts` (the timer),
`hooks/useQfContentTime.ts` (the screens' hook), `services/analytics/qf/qfFront.ts`
(what is in front).

Listening-type events (`adhkar_listening_time`, `recitation_practice_time`)
follow `audio_listening_time`: a record runs from start to stop and is sent at
every stop, every 60 seconds while it runs, and when the app goes to the
background. They can overlap with reading time. Code:
`services/analytics/qf/qfSegmentTime.ts`.

Every event below is version 1, has `duration_seconds` (seconds counted,
whole, at least 1), and was checked by Basit Minhas (code read, 2026-12-19).
`ayah_key` is always a Hafs key (`2:255`), the first Hafs verse shown when a
screen shows a rewayah verse holding several.

| event_name | What the person did | Where it fires | Code | Parameters besides `duration_seconds` | Example |
| --- | --- | --- | --- | --- | --- |
| `tafsir_reading_time` | Read a tafsir of a verse. | Verse sheet → Tafseer, while a tafsir's text is shown (not while it loads) | `components/sheets/verse-actions/TafseerContent.tsx` | `ayah_key`; `tafsir_resource_id` (integer): the Quran Foundation tafsir ID (Bayaan's tafsir identifiers are the Quran Foundation IDs it downloads them by; a tafsir with a non-numeric identifier sends nothing); `tafsir_language` (string): the tafsir's language, lower case, e.g. `english`, `arabic`, `urdu` | `{"duration_seconds":5,"ayah_key":"2:255","tafsir_resource_id":169,"tafsir_language":"english"}` |
| `translation_reading_time` | Read the translation of a verse. | Verse sheet → Translation, while the selected translation's text is shown | `components/sheets/verse-actions/TranslationContent.tsx` | `ayah_key`; `bayaan_translation_ids` (string array, 1 or more): Bayaan IDs of every translation with text on the screen, the selected one first; `translations` (integer array, optional): their Quran Foundation IDs where the crosswalk has one, left out when none has | `{"duration_seconds":5,"ayah_key":"1:1","bayaan_translation_ids":["clear-quran","en.pickthall"],"translations":[19]}` |
| `reflections_reading_time` | Read QuranReflect posts on a verse. | Verse sheet → Community Reflections, Reflections tab, while posts are listed | `components/sheets/verse-actions/CommunityReflectionsContent.tsx` | `ayah_key`; `languages` (string array, 1 or more, sorted, unique): languages of the posts listed, as QuranReflect gives them, in lower case, e.g. `en`, `ar`, `pt-br`; a post with no language code (QuranReflect has not mapped its language) is left out, and with no code at all no time is counted | `{"duration_seconds":5,"ayah_key":"2:255","languages":["ar","en"]}` |
| `lessons_reading_time` | Read QuranReflect lessons on a verse. | Same screen, Lessons tab, while posts are listed | same | as `reflections_reading_time` | `{"duration_seconds":5,"ayah_key":"2:255","languages":["en"]}` |
| `wbw_reading_time` | Read a verse word by word. | Verse sheet → Word by Word, once the words can be drawn | `components/sheets/verse-actions/WBWContent.tsx` | `ayah_key` | `{"duration_seconds":5,"ayah_key":"112:1"}` |
| `word_study_reading_time` | Studied a word, or all words of a verse. | Verse sheet → Word Study, Words tab, once the words have loaded | `components/sheets/verse-actions/WordStudyContent.tsx` | `ayah_key`; `view`: `word` (one word's card) or `verse` (the whole verse); `word_position` (integer, from 1, optional): the word's position in the verse, only in the `word` view; `irab_open`, `morphology_open` (boolean): those parts of the word card are open | `{"duration_seconds":5,"ayah_key":"1:2","view":"word","word_position":2,"irab_open":true,"morphology_open":false}` |
| `irab_books_reading_time` | Read the i'rab books on a verse. | Verse sheet → Word Study, I'rab books tab, while at least one book's text is shown | `components/sheets/verse-actions/WordStudyContent.tsx`, `IrabContent.tsx` | `ayah_key`; `books` (integer array, 1 or more): the IDs of the books shown (Bayaan's i'rab data); `read_more` (boolean): a passage is open in full | `{"duration_seconds":5,"ayah_key":"1:2","books":[1,3],"read_more":false}` |
| `root_search_reading_time` | Looked at the verses sharing a word's root. | Verse sheet → Word Study → a root | `components/sheets/verse-actions/RootSearchContent.tsx` | `ayah_key`: the verse of the word studied; `root` (string): the root, Arabic letters | `{"duration_seconds":5,"ayah_key":"1:2","root":"حمد"}` |
| `related_verses_reading_time` | Read the verses related to a verse. | Verse sheet → Related Verses, while its list has entries | `components/sheets/verse-actions/RelatedVersesContent.tsx` | `ayah_key` | `{"duration_seconds":5,"ayah_key":"2:255"}` |
| `shared_phrases_reading_time` | Read the phrases of a verse that other verses have too, or the verses with almost the same wording. | Verse sheet → Shared Phrases, while its list has entries | `components/sheets/verse-actions/SharedPhrasesContent.tsx` | `ayah_key`; `list`: the part whose rows are on the screen, `shared_phrases` or `similar_wording`, or `both` | `{"duration_seconds":5,"ayah_key":"2:3","list":"shared_phrases"}` |
| `surah_info_reading_time` | Read a surah's introduction. | "View info" in the surah options, player options, download and upload option sheets, while the text is shown | `components/sheets/SurahInfoBody.tsx` | `surah_number` (integer, 1–114); `language` (string): the text's language, lower case, `english` for the bundled text | `{"duration_seconds":5,"surah_number":18,"language":"english"}` |
| `adhkar_reading_time` | Read a dhikr. | Adhkar reader screens (`adhkar/[superId]/[dhikrId]`, `adhkar/saved/[dhikrId]`), the dhikr on screen | `components/adhkar/useAdhkarReadingTime.ts` | `dhikr_id` (string): Bayaan dhikr ID; `category` (string): Bayaan category ID of the list, or `saved`; `language`: `english` when the English translation shows with the Arabic, else `arabic` | `{"duration_seconds":5,"dhikr_id":"12","category":"morning","language":"english"}` |
| `adhkar_listening_time` | Listened to a dhikr's audio. | The adhkar audio player (Play All and single dhikr), in the app, on the lock screen, in the background | `services/adhkar/playback/adhkarPlaybackEngine.ts` → `qfSegmentTime.ts` | `dhikr_id`; `category`: the list's ID, or `saved`; `playback_speed`: always `1x` (the adhkar player has no speed control). Starts when the session's clip plays (loaded, playing); stops at a pause, the clip's end, a stall, the session's end; a new record per clip | `{"duration_seconds":42,"dhikr_id":"12","category":"morning","playback_speed":"1x"}` |
| `recitation_practice_time` | Recited to the app (recitation practice). | The microphone button in the mushaf reader, while the microphone listens | `services/recitation/RecitationTrackingService.ts` → `qfSegmentTime.ts` | `ranges` (string, optional): the verses recited in this record (the verses placed since the previous send, plus the one being recited), Hafs keys as in `quran_reading_time`, e.g. `36:1-36:5`; left out before the first verse is placed. Never audio or what was said. Starts when listening starts or resumes; stops at a pause, a stop, an error | `{"duration_seconds":60,"ranges":"36:1-36:5"}` |

**Notes:** a list mixing reflections and lessons is counted as
`reflections_reading_time`: the time cannot be split between rows. The
Translation screen counts while the selected translation has text; the other
translations shown with it are named, not counted apart.

### Playback actions

All carry `surah_number`, `recitation_id` and `rewayah_id` (when known), as
in `audio_listening_time`. They fire on the native player's state, so a
lock-screen or headphone action counts the same as a button. Own uploads
send none of them. Code: `ListenSession` → `qfListening.ts`; the mushaf
reader's start in `services/analytics/mushafPlaybackStart.ts`. Version 1
for each. Checked by: Basit Minhas (code read, 2026-12-19).

| event_name | What the person did | When and where it fires | Own parameters | Example |
| --- | --- | --- | --- | --- |
| `audio_playback_started` | A recitation started playing. | When the native player first plays a track, in the main player (wherever the play was pressed) or in the mushaf reader's audio bar (once per surah loaded, not per verse or resume). Picking a track, even the one already loaded or paused, ends the old session at the tap: one pick sends one start and no pause or resume | `source`: where playback started: `home` (Home and Surahs tabs, Continue listening, recent reciters), `reciter_page` (a reciter's page or downloads, the tablet player's reciter column), `playlist` (a playlist or system playlist), `search` (the Search tab), `mushaf` (the mushaf reader's audio), `direct` (a recitation link), `autoplay` (the queue or the mushaf moved on by itself), `queue` (anything else: the player's own controls, the library lists, the car, widgets); `position_seconds`; `playback_speed` | `{"surah_number":18,"recitation_id":"b3bca7d8-eb4a-4daf-be85-34284d37bc57","rewayah_id":"5af2e1f8-8da2-47b1-adb4-ac0f2e33c246","source":"reciter_page","position_seconds":0,"playback_speed":"1x"}` |
| `audio_playback_paused` | Paused the recitation. | When playback stops away from the track end, not during a stall; main player | `position_seconds`; `listened_seconds` since the last start or resume | `{"surah_number":18,"recitation_id":"b3bca7d8-eb4a-4daf-be85-34284d37bc57","rewayah_id":"5af2e1f8-8da2-47b1-adb4-ac0f2e33c246","position_seconds":95,"listened_seconds":95}` |
| `audio_playback_resumed` | Resumed a paused recitation. | When playback starts again after a pause; main player | `position_seconds` | `{"surah_number":18,"recitation_id":"b3bca7d8-eb4a-4daf-be85-34284d37bc57","rewayah_id":"5af2e1f8-8da2-47b1-adb4-ac0f2e33c246","position_seconds":95}` |
| `audio_playback_completed` | Heard a track to its end. | Automatically, at the track end; main player | `track_duration_seconds`; `listened_seconds`; `completion_pct` (listened time / duration) | `{"surah_number":112,"recitation_id":"b3bca7d8-eb4a-4daf-be85-34284d37bc57","rewayah_id":"5af2e1f8-8da2-47b1-adb4-ac0f2e33c246","track_duration_seconds":24,"listened_seconds":24,"completion_pct":100}` |
| `audio_track_skipped` | Skipped to the next or previous track. | On the skip; main player, lock screen, car | `direction`: `next` or `prev`; `position_seconds`; `listened_seconds` | `{"surah_number":18,"recitation_id":"b3bca7d8-eb4a-4daf-be85-34284d37bc57","rewayah_id":"5af2e1f8-8da2-47b1-adb4-ac0f2e33c246","direction":"next","position_seconds":40,"listened_seconds":40}` |

### Sharing

Where it fires: every link share (`utils/shareUtils.ts`): surah, reciter,
recitation, mushaf page, adhkar. Version 1. Checked by: Basit Minhas (code
read, 2026-12-19).

| event_name | What the person did | When it fires | Parameters | Example |
| --- | --- | --- | --- | --- |
| `share_clicked` | Opened the share sheet for a link. | When the system share sheet is asked for | `content_type`: `verse`, `surah`, `mushaf`, `reciter` or `adhkar`; `item_id`: `2:255` for a verse, else the link's path after its type (`2`, `604`, `<reciter>/2`, `<category>`) | `{"content_type":"surah","item_id":"18"}` |
| `share` | Shared it. | When the share sheet reports a share (iOS) | as above, plus `method`: the iOS activity type | `{"content_type":"mushaf","item_id":"604","method":"com.apple.UIKit.activity.CopyToPasteboard"}` |
| `share_dismissed` | Closed the share sheet without sharing. | When iOS reports a dismissal | as `share_clicked` | `{"content_type":"reciter","item_id":"b3bca7d8-eb4a-4daf-be85-34284d37bc57"}` |

**Notes:** Android only sends `share_clicked` because the system cannot
distinguish sharing from dismissal (answer 4). Verse image and text shares
from the verse sheet: see "Sharing a verse" below. `format` (optional):
`image` or `text` for those, left out for a link.

### Account

Where it fires: Settings → account card, and the OAuth return screen for
sign-in. Version 1. Checked by: Basit Minhas (code read, 2026-12-19).

| event_name | What the person did | When it fires | Code | Example |
| --- | --- | --- | --- | --- |
| `sign_in` | Signed in with their Quran Foundation account. | After the sign-in completes (the session is saved) | `services/analytics/qf/index.ts` (auth store change) | `{"method":"quran_foundation"}` |
| `sign_out` | Signed out of it. | When the person confirms sign-out, before the session is revoked | `components/auth/QfAccountCard.tsx` | `{"method":"quran_foundation"}` |

Startup session restore is not a sign-in; a session the server revokes sends
no `sign_out`.

### Actions

One event per thing the person did, sent when it happens. Every action is
version 1 and was checked by Basit Minhas (code read, 2026-12-19). Actions
are sent best effort through `services/analytics/qf/qfAction.ts`: a failure
never reaches the action. A value a store already had sends nothing, and
values written by sync or restored at startup send nothing (only a person's
change does). `ayah_key` is always a Hafs key (`2:255`); a stored anchor
that names part of a Hafs verse (`1:7:1`) is sent as that verse. Recitation
parameters (`surah_number`, `recitation_id`, `rewayah_id` when known) are as
in `audio_listening_time`; own uploads send no recitation actions.

#### Mushaf reader

| event_name | What the person did | When and where it fires | Code | Parameters | Example |
| --- | --- | --- | --- | --- | --- |
| `mushaf_page_changed` | Moved to another page. | Each page change in the reader, both layouts. Not when the reader opens, not for the turns the reader's audio makes by itself (in the verse-by-verse view, only its scroll to an ayah on another page; turns made by hand during playback count) | `components/mushaf/main.tsx` | `page_number` (integer, 1–604); `surah_number` (integer): the surah the page starts in; `method`: `jump` (go to a page, surah or verse, a search result, a bookmark or recent-read chip, a link), else `next` or `previous` by page number (swipe, scroll, keyboard) | `{"page_number":3,"surah_number":2,"method":"next"}` |
| `mushaf_view_changed` | Switched between the page view and verse by verse. | The view switch in the reader's options | `store/mushafSettingsStore.ts` (`setViewMode`) | `reading_mode`: `arabic` (page) or `verse-by-verse` | `{"reading_mode":"verse-by-verse"}` |
| `mushaf_closed` | Left the reader. | When the reader screen closes | `components/mushaf/main.tsx` | `pages_opened` (integer): pages shown in this visit, the first included | `{"pages_opened":4}` |
| `display_setting_changed` | Changed what the reader shows. | The reader's display toggles (translation, transliteration, word by word, reflections, tajweed), the script picker and the rewayah picker | `store/mushafSettingsStore.ts`, `components/sheets/rewayahSelection.ts` | `setting`: `translation`, `transliteration`, `word_by_word`, `inline_reflections`, `tajweed`, `script` or `rewayah`; `value` (string): `on` or `off` for a toggle, the Bayaan renderer ID for `script` (e.g. `dk_v1`), the Bayaan rewayah ID for `rewayah` | `{"setting":"tajweed","value":"on"}` |
| `verse_tapped` | Opened a verse's sheet. | When the verse sheet opens on a verse (a tap or long press in the reader or the player's verse view); not when the sheet opens only for a word's study | `components/sheets/VerseActionsSheet.tsx` | `ayah_key`: the first verse selected | `{"ayah_key":"2:255"}` |
| `verse_copied` | Copied a verse's text. | After the copy in the verse sheet | same | `ayah_key` | `{"ayah_key":"2:255"}` |
| `bookmark_added`, `bookmark_removed` | Bookmarked a verse, or removed it. | Verse sheet bookmark button; removal also from Collection → Bookmarks | same; `app/(tabs)/(c.collection)/collection/bookmarks.tsx` | `ayah_key` | `{"ayah_key":"18:10"}` |
| `highlight_added`, `highlight_removed` | Highlighted a verse, or removed it. | Verse sheet highlight colours (`added` for a colour, `removed` for none) | `components/sheets/VerseActionsSheet.tsx`, `components/sheets/verse-actions/HighlightContent.tsx` | `ayah_key` | `{"ayah_key":"18:10"}` |
| `note_saved`, `note_deleted` | Saved a note on a verse, or deleted it. | The note editor of the verse sheet and of the note sheet; deletion also from Collection → Notes | `components/sheets/verse-actions/NoteContent.tsx`, `components/sheets/VerseNoteSheet.tsx`, `app/(tabs)/(c.collection)/collection/notes.tsx` | `ayah_key` | `{"ayah_key":"94:5"}` |

#### Verse sheet

| event_name | What the person did | When and where it fires | Code | Parameters | Example |
| --- | --- | --- | --- | --- | --- |
| `verse_screen_opened` | Opened a study screen for a verse. | Each screen of the verse sheet opened, going forward (Back sends none) | `components/sheets/VerseActionsSheet.tsx` | `ayah_key`; `screen`: `tafsir`, `translation`, `reflections`, `wbw`, `word_study`, `related_verses`, `shared_phrases` or `root_search` | `{"ayah_key":"2:255","screen":"tafsir"}` |
| `tafsir_selected` | Chose a tafsir. | The tafsir picker on the Tafseer screen, and Settings → Tafaseer | `components/sheets/verse-actions/TafseerContent.tsx`, `components/screens/translations/TafaseerTab.tsx` | `tafsir_resource_id` (integer): the Quran Foundation tafsir ID; a tafsir with a non-numeric identifier sends nothing | `{"tafsir_resource_id":169}` |
| `translation_selected` | Chose a translation. | The translation picker on the Translation screen, and Settings → Translations | `components/sheets/verse-actions/TranslationContent.tsx`, `components/screens/translations/TranslationsTab.tsx` | `bayaan_translation_id` (string): the translation chosen, even before its text has loaded; `translations` (integer array, optional): its Quran Foundation ID where the crosswalk has one | `{"bayaan_translation_id":"clear-quran","translations":[131]}` |
| `reflection_opened` | Opened a QuranReflect post on QuranReflect. | The link out from a reflection, in the verse sheet and in the reader's inline reflection | `components/sheets/verse-actions/CommunityReflectionsContent.tsx`, `components/mushaf/QuranReflectAyahReflection.tsx` | `ayah_key`; `post_id` (string): the QuranReflect post ID | `{"ayah_key":"2:255","post_id":"41234"}` |
| `play_from_verse` | Played the recitation from a verse. | Play in the verse sheet, and "Play from here" | `components/sheets/VerseActionsSheet.tsx` | `ayah_key`: the first verse | `{"ayah_key":"36:1"}` |
| `verse_repeat_set` | Set the selected verses to repeat. | Repeat in the verse sheet | same | `ayah_key`: the first verse; `end_ayah_key`: the last | `{"ayah_key":"36:1","end_ayah_key":"36:5"}` |

#### QuranReflect actions

Likes, comments and reflections the signed-in reader sends to QuranReflect.
These events keep the names and property formats of Tadabbur's catalog
(`tadabor_backend` `config/analytics.php`), so both apps' events read the
same: `reflection_id` and `comment_id` are QuranReflect IDs as digit strings,
and `ranges` is Tadabbur's form (`2:255` for one verse, unlike Bayaan's
reading-time `ranges`, which always write `2:255-2:255`). `surface` is
`quran_reader` (the reader's inline reflection and the sheet it opens),
`reflection_community` (the verse sheet's Community Reflections screen) or,
for edits only, `reflections_mine` (Settings → My reflections). Each event is
sent only once QuranReflect confirmed the action, except
`user_reflection_edit_clicked`, sent on the press. Reports, blocks, deletes
and comment edits send none (Tadabbur has no such events).

| event_name | What the person did | When and where it fires | Code | Parameters | Example |
| --- | --- | --- | --- | --- | --- |
| `post_like_clicked`, `post_unlike_clicked` | Liked a reflection, or took the like back. | The heart on a reflection, in the reader's inline reflection and on Community Reflections, once QuranReflect saved the change (a failed save, or a tap that a quicker second tap took back, sends nothing) | `hooks/useReflectionLike.ts`, `services/analytics/qf/qfReflectEvents.ts` | `reflection_id` (string); `post_type`: `reflection` or `lesson`; `surface` | `{"reflection_id":"41234","post_type":"reflection","surface":"quran_reader"}` |
| `reflection_replies_expanded` | Opened a reflection's comments. | The comments button of a reflection, in the reader's inline reflection (opens the reflection sheet) and on Community Reflections. Tadabbur sends it when a comment's replies open; Bayaan has no replies, so it names the post and leaves out Tadabbur's `comment_id` | `components/mushaf/QuranReflectAyahReflection.tsx`, `components/sheets/verse-actions/CommunityReflectionsContent.tsx` | `reflection_id` (string); `reply_count` (integer): the post's comment count | `{"reflection_id":"41234","reply_count":4}` |
| `user_reflection_comment_created` | Commented on a reflection. | Send in a reflection's comments, once QuranReflect accepted the comment (one accepted without an ID sends nothing; a resend after a timeout that QuranReflect matches to the first try sends one event) | `components/reflections/ReflectionComments.tsx` | `comment_id` (string); `reflection_id` (string); `is_reply` (boolean): always `false`, Bayaan does not reply to comments | `{"comment_id":"9001","reflection_id":"41234","is_reply":false}` |
| `user_reflection_created` | Wrote a reflection on a verse. | Post in "Write a reflection" on Community Reflections, once QuranReflect accepted the post (it is reviewed before it shows; one accepted without an ID sends nothing) | `components/reflections/WriteReflectionForm.tsx` | `reflection_id` (string): the new post; `visibility`: `public`; `origin`: `composer`; `ranges`: the verse, `2:255`; `length_chars` (integer): characters of the text sent; `surface`. Tadabbur's `item_id` (a Tadabbur prompt, for `origin` `tadabbur_answer`) has no Bayaan counterpart and is left out | `{"reflection_id":"41235","visibility":"public","origin":"composer","ranges":"2:255","length_chars":120,"surface":"reflection_community"}` |
| `user_reflection_edit_clicked` | Started to edit a reflection of their own. | Edit on Settings → My reflections, on the press | `app/(tabs)/(d.settings)/my-reflections.tsx` | `reflection_id` (string); `origin`: `composer`; `surface`: `reflections_mine` | `{"reflection_id":"41235","origin":"composer","surface":"reflections_mine"}` |
| `user_reflection_updated` | Changed the text of a reflection of their own. | Save in the edit form, once QuranReflect saved it (it is reviewed again before the community feed shows it) | `components/reflections/WriteReflectionForm.tsx` | `reflection_id` (string); `visibility`: `public`, or `private` for one only a QuranReflect group sees; `ranges` (optional): its verses, `2:255-2:257` for several, comma-separated; left out when it has none or more than 20; `surface`: `reflections_mine` | `{"reflection_id":"41235","visibility":"public","ranges":"2:255","surface":"reflections_mine"}` |

#### Mushaf audio bar

The reader's own audio player. Play is `audio_playback_started` with
`source` `mushaf`. Each action names the verse being recited.

| event_name | What the person did | When and where it fires | Code | Parameters | Example |
| --- | --- | --- | --- | --- | --- |
| `mushaf_audio_paused`, `mushaf_audio_resumed` | Paused or resumed the bar. | When the bar's playback pauses or resumes, from any control (lock screen included) | `store/mushafPlayerStore.ts`, `services/analytics/mushafActions.ts` | recitation parameters; `ayah_key` | `{"surah_number":36,"recitation_id":"b3bca7d8-eb4a-4daf-be85-34284d37bc57","rewayah_id":"5af2e1f8-8da2-47b1-adb4-ac0f2e33c246","ayah_key":"36:4"}` |
| `mushaf_audio_stopped` | Stopped the bar. | The bar's stop button, and the reader's stop control | `components/mushaf/MushafPlayerBar.tsx`, `app/mushaf.tsx` | as above | as above |
| `mushaf_audio_ayah_skipped` | Went to the next or previous verse. | The bar's next and previous buttons | `store/mushafPlayerStore.ts` (`skipVerse`) | as above, `ayah_key` the verse left; `direction`: `next` or `prev` | `{"surah_number":36,"recitation_id":"b3bca7d8-eb4a-4daf-be85-34284d37bc57","rewayah_id":"5af2e1f8-8da2-47b1-adb4-ac0f2e33c246","ayah_key":"36:4","direction":"next"}` |
| `mushaf_audio_repeat_set` | Set verses to repeat. | Start in the repeat sheet; the audio options sheet when the counts are not once each | `components/sheets/MushafRepeatOptionsSheet.tsx`, `components/sheets/MushafPlayerOptionsSheet.tsx` | recitation parameters; `ayah_key`: first verse; `end_ayah_key`: last verse; `verse_repeat_count`, `range_repeat_count` (integer): plays of each verse and of the range, 0 for without end | `{"surah_number":36,"recitation_id":"b3bca7d8-eb4a-4daf-be85-34284d37bc57","rewayah_id":"5af2e1f8-8da2-47b1-adb4-ac0f2e33c246","ayah_key":"36:1","end_ayah_key":"36:5","verse_repeat_count":3,"range_repeat_count":1}` |
| `reciter_selected` | Chose another reciter for the bar. | The reciter picker of the bar's audio options | `components/sheets/MushafPlayerOptionsSheet.tsx` | `recitation_id`; `player`: `mushaf` | `{"recitation_id":"b3bca7d8-eb4a-4daf-be85-34284d37bc57","player":"mushaf"}` |

#### Main player and audio

| event_name | What the person did | When and where it fires | Code | Parameters | Example |
| --- | --- | --- | --- | --- | --- |
| `audio_seeked` | Moved to another point of the track. | Every seek of the main player: its seek bar and skip-by-seconds buttons, and the seeks a person's action makes (playing from a verse of the track loaded, a recitation link with a time) | `services/player/store/playerStore.ts` (`seekTo`) | recitation parameters; `from_seconds`, `to_seconds` (integer) | `{"surah_number":18,"recitation_id":"b3bca7d8-eb4a-4daf-be85-34284d37bc57","rewayah_id":"5af2e1f8-8da2-47b1-adb4-ac0f2e33c246","from_seconds":95,"to_seconds":180}` |
| `audio_speed_changed` | Changed the playback speed. | The main player's speed control; the mushaf bar's speed in its audio and repeat sheets | `playerStore.ts` (`setRate`), `services/analytics/mushafActions.ts` | `playback_speed`, `previous_speed` (string, `1x`, `1.25x` …); `player`: `main` or `mushaf` | `{"playback_speed":"1.25x","previous_speed":"1x","player":"main"}` |
| `rewayah_changed` | Chose another rewayah of a reciter. | The rewayah picker on a reciter's page and in the tablet player's reciter column | `components/reciter-profile/ReciterProfile.tsx`, `components/tablet/TabletPlayerReciterColumn.tsx` | `recitation_id`; `rewayah_id` | `{"recitation_id":"b3bca7d8-eb4a-4daf-be85-34284d37bc57","rewayah_id":"5af2e1f8-8da2-47b1-adb4-ac0f2e33c246"}` |
| `audio_repeat_changed` | Changed the repeat mode. | The player's repeat button (phone and tablet), the car | `playerStore.ts` (`setRepeatMode`) | `mode`: `none`, `track` or `queue` | `{"mode":"track"}` |
| `sleep_timer_set` | Set or turned off the sleep timer. | The player's sleep timer menu; the bedtime widget command | `playerStore.ts` (`setSleepTimer`) | `minutes` (integer): the timer's length, 0 when turned off | `{"minutes":30}` |
| `audio_queue_modified` | Added, removed or moved a track in the queue. | Each edit of the queue | `playerStore.ts` (`trackQueueEdit`) | `action`: `add`, `remove` or `reorder`; `surah_number`; `queue_length` (integer, after the edit) | `{"action":"add","surah_number":67,"queue_length":5}` |
| `audio_queue_shuffled` | Shuffled what plays next. | "Shuffle up next" in the queue | `playerStore.ts` (`shuffleUpNext`) | `queue_length` (integer) | `{"queue_length":12}` |
| `play_all` | Played a whole list. | Play All and Shuffle All on a reciter's page, a playlist, a system playlist, Loved, Downloads, a reciter's downloads, Uploads | the list screens | `source`: `reciter_page`, `playlist`, `loved`, `downloads` or `uploads`; `track_count` (integer, 1 or more); `shuffle` (boolean) | `{"source":"loved","track_count":14,"shuffle":true}` |
| `audio_download_started`, `audio_download_completed` | Downloaded a recitation for offline listening. | When a download starts, and when it is saved | `services/player/store/downloadStore.ts` | recitation parameters | `{"surah_number":18,"recitation_id":"b3bca7d8-eb4a-4daf-be85-34284d37bc57","rewayah_id":"5af2e1f8-8da2-47b1-adb4-ac0f2e33c246"}` |
| `recitation_loved`, `recitation_unloved` | Loved a recitation, or took it back. | The heart, wherever shown; none for an own upload or without a surah number from 1 to 114 | `services/player/store/lovedStore.ts` | recitation parameters | as above |

#### Search

One `search_query` per finished search, not one per pause in typing. The
search on screen (its final text, what it covers, its results) is sent when
the person opens a result or leaves the search (closes it, clears it, leaves
the screen). The same text is not sent twice in a row. Code:
`services/analytics/qf/qfSearch.ts`, used by `components/search/SearchView.tsx`
(Search tab) and `components/mushaf/MushafSearchView.tsx` (the reader's
search).

| event_name | What the person did | Parameters | Example |
| --- | --- | --- | --- |
| `search_query` | Searched. | `query` (string, 1–100 characters): the final text, trimmed, cut to 100 characters; `searched` (string array, sorted): what the search covered: Search tab `reciters`, `surahs`, plus `verses` or `roots` when the Quran search answered; reader search `juz`, `pages`, `surahs`, `verses`, plus `roots` for a root answer; `results_count` (integer): results shown; `search_location`: `search_tab` or `mushaf` | `{"query":"ayat al kursi","searched":["reciters","surahs","verses"],"results_count":7,"search_location":"search_tab"}` |
| `search_result_opened` | Opened a result. | `result_type`: `reciter`, `surah`, `verse`, `page` or `juz`; `item_id` (string): the reciter ID, surah number, Hafs verse key, page or juz number; `search_location` | `{"result_type":"verse","item_id":"2:255","search_location":"mushaf"}` |

#### Sharing a verse

A verse shared from the verse sheet as an image or as text sends the link
share events (see Sharing) with `content_type` `verse`, `item_id` the first
Hafs verse key, and `format`: `image` or `text`. The image share sends only
`share_clicked` (its share sheet reports no outcome); the text share also
sends `share` or `share_dismissed` on iOS. Code:
`components/sheets/verse-actions/ShareContent.tsx`, `utils/shareUtils.ts`.
Example: `{"content_type":"verse","item_id":"2:255","format":"image"}`.

#### Library and settings

| event_name | What the person did | When and where it fires | Code | Parameters | Example |
| --- | --- | --- | --- | --- | --- |
| `playlist_created` | Created a playlist. | Wherever a playlist is created | `store/playlistsStore.ts` | `playlist_id` (string) | `{"playlist_id":"playlist_1734600000000_k3j9x2ab"}` |
| `playlist_item_added`, `playlist_item_removed` | Added a recitation to a playlist, or removed it. | Add to playlist; remove in the playlist's screen | same, `components/playlist-detail/PlaylistDetail.tsx` | `playlist_id`; `surah_number`, `recitation_id` (optional, left out for an own upload) | `{"playlist_id":"playlist_1734600000000_k3j9x2ab","surah_number":67,"recitation_id":"b3bca7d8-eb4a-4daf-be85-34284d37bc57"}` |
| `reciter_favorited`, `reciter_unfavorited` | Added a favourite reciter, or removed one. | The favourite button of a reciter | `services/player/store/favoriteRecitersStore.ts` | `recitation_id` | `{"recitation_id":"b3bca7d8-eb4a-4daf-be85-34284d37bc57"}` |
| `bookmark_opened`, `note_opened` | Opened a bookmarked or annotated verse from the collection. | Collection → Bookmarks, Collection → Notes | `app/(tabs)/(c.collection)/collection/bookmarks.tsx`, `notes.tsx` | `ayah_key` | `{"ayah_key":"18:10"}` |
| `app_language_changed` | Changed the app's language. | Settings → Language, when the choice is made (a restart that applies it comes after) | `app/(tabs)/(d.settings)/language.tsx` | `previous_language`, `language` (string): `system`, `en` or `ar` | `{"previous_language":"system","language":"ar"}` |
| `translation_downloaded`, `translation_deleted` | Downloaded or deleted a translation. | Settings → Translations | `components/screens/translations/TranslationsTab.tsx` | as `translation_selected`: the translation acted on, even before its text has loaded | `{"bayaan_translation_id":"clear-quran","translations":[131]}` |
| `tafsir_downloaded`, `tafsir_deleted` | Downloaded or deleted a tafsir. | Settings → Tafaseer | `components/screens/translations/TafaseerTab.tsx` | as `tafsir_selected` | `{"tafsir_resource_id":169}` |
| `theme_changed` | Changed the theme. | Settings → appearance (light, dark, system) and the reader's colours | `components/settings/ThemePicker.tsx`, `components/ReadingThemeContent.tsx` | `kind`: `app` (`theme` is `light`, `dark` or `system`) or `reading` (`theme` is the Bayaan reading theme ID) | `{"kind":"app","theme":"dark"}` |
| `default_reciter_changed` | Chose the default reciter. | Settings → Default reciter | `app/(tabs)/(d.settings)/default-reciter.tsx` | `recitation_id` | `{"recitation_id":"b3bca7d8-eb4a-4daf-be85-34284d37bc57"}` |

#### Recitation practice and "Which ayah?"

Never audio or what was said: verse keys only.

| event_name | What the person did | When and where it fires | Code | Parameters | Example |
| --- | --- | --- | --- | --- | --- |
| `recitation_practice_started` | Started reciting to the app. | When the microphone starts listening in the reader (each take) | `services/recitation/RecitationTrackingService.ts` | `surah_number` (integer, optional): the surah of the page on screen | `{"surah_number":36}` |
| `recitation_practice_stopped` | Stopped. | When a take that listened ends | same | `ranges` (string, optional): the verses recited in the take, Hafs keys, e.g. `36:1-36:5`; `practice_seconds` (integer): the take's length; `stop_reason`: `user`, `background`, `mushaf_closed`, `playback_started`, `interruption`, `mic_silent`, `model_removed`, `superseded` or `completed` | `{"ranges":"36:1-36:5","practice_seconds":94,"stop_reason":"user"}` |
| `ayah_identify_started` | Started "Which ayah?". | When it starts listening | `services/recitation/identify/AyahIdentifyService.ts` | none | `{}` |
| `ayah_identify_ended` | "Which ayah?" ended. | When its listening ends | same | `outcome`: `found`, `not_found`, `cancelled` or `error`; `ayah_key` (optional): the verse found | `{"outcome":"found","ayah_key":"2:255"}` |

#### Adhkar

| event_name | What the person did | When and where it fires | Code | Parameters | Example |
| --- | --- | --- | --- | --- | --- |
| `adhkar_session_started` | Started Play All on a list of adhkar. | When Play All starts a session (not its pause or resume) | `store/adhkarSessionStore.ts` | `category` (string): the Bayaan category ID, or `saved` | `{"category":"morning"}` |
| `adhkar_session_completed` | Finished a list. | In the app: Play All played every dhikr with audio to its end. From the widget: the whole list stepped through on the Adhkar widget, sent when the app next syncs the widget (timed then) | `store/adhkarSessionStore.ts`, `services/widgets/syncConfiguredWidgets.ts` | `category`; `dhikr_count` (integer): app, the adhkar with audio played; widget, every dhikr in the list; `session_seconds` (integer); `source`: `app` or `widget` | `{"category":"evening","dhikr_count":18,"session_seconds":840,"source":"app"}` |
| `tasbeeh_completed` | Reached a dhikr's count. | The tasbeeh counter, at the target | `components/adhkar/TasbeehCounter.tsx` | `dhikr_id` (string); `category` (optional): the list's category ID; `count` (integer): the target reached | `{"dhikr_id":"12","category":"morning","count":33}` |
| `dhikr_saved`, `dhikr_unsaved` | Saved a dhikr, or removed it from saved. | The save button in the adhkar readers | `store/adhkarStore.ts` | `dhikr_id`; `category` (optional): the list it was saved from, or `saved` | `{"dhikr_id":"12","category":"morning"}` |
| `dhikr_copied` | Copied a dhikr's text. | The copy sheet, after the copy | `components/sheets/AdhkarCopyOptionsSheet.tsx` | `dhikr_id` | `{"dhikr_id":"12"}` |

**Not sent:** ambient sound on and off (the data team does not need it).
The main player has no reciter switch of its own (a reciter is chosen by
playing one), so `reciter_selected` comes only from the mushaf bar. Surah
info is not a verse sheet screen; its reading time is
`surah_info_reading_time`.

## PostHog notes

### Adhkar sessions in PostHog

How the two PostHog events behave today, for whoever maps them to Quran
Foundation events. The two completions measure different things and their
`dhikr_count` values are not comparable.

| PostHog event | Fires when | `category` | Other parameters | Code |
| --- | --- | --- | --- | --- |
| `adhkar_session_started` | A category's list of adhkar opens and its data loads (once per opening, whether or not anything is played). The saved list sends none. | The category's title as shown on the screen (its ID only when it has no title) | none | `app/(tabs)/(a.home)/adhkar/[superId]/index.tsx` |
| `adhkar_session_completed`, in the app | Play All has played every dhikr of the list that has audio to its end. Stepping through the list by hand, or playing single adhkar, sends nothing. | The category's ID, or `saved` for the saved list | `dhikr_count`: the adhkar with audio in the list (those played), not every dhikr; `duration_ms`: from the start of Play All | `store/adhkarSessionStore.ts` |
| `adhkar_session_completed`, from the widget | The person has stepped through the whole list on the home-screen Adhkar widget (Next, or counting each dhikr down), once per session; the app sends it later, timed at the completion | The ID of the category the widget shows for the time of day (morning or evening) | `dhikr_count`: every dhikr in the list, with audio or not; `duration_ms`: from the first action on the widget | `targets/widgets/Support/AdhkarSessionLogic.swift`, `modules/bayaan-widgets/android/.../AdhkarSessionActions.kt` |

So a started and a completed event of the same category carry different
`category` values (title and ID).

## PostHog events not mapped

| PostHog event | Why |
| --- | --- |
| `meaningful_listen`, `mushaf_page_read` | Thresholds Bayaan applies (30 s / 10 %, 15 s): interpretation, which the standard leaves to Quran Foundation (§2). The time events carry the raw seconds. |
| `app_opened`, `app_backgrounded` | Quran Foundation derives sessions itself. |
| `content_update_applied`, `content_withdrawn`, `content_update_failed`, `recitation_model_downloaded`, `recitation_tracking_error`, `recitation_tracking_locked` | App maintenance and diagnostics, not behaviour with content. |

## Answers from the Quran Foundation data team (2026-12-19)

1. `bayaan://<route pattern>` as `page_location`: yes, with the ID of what
   was opened (now `item_id` on `page_view`).
2. Background listening: count it.
3. Facing pages: one reading record.
4. Android sends only `share_clicked`: accepted.
5. Signed-in events not delivered before sign-out arrive as guest events:
   accepted.
6. Verse range on listening time: send it now where verse timings exist, and
   the file position always (done).
7. `mushaf_renderer` and `mushaf_id`: send both where a Quran Foundation
   mushaf ID exists (done).

## Release log

| Feature | Release time (UTC) |
| --- | --- |
| First Bayaan Quran Foundation events (this dictionary, v1) | _not released yet_ |
