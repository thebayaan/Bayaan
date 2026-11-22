# Feature: Analytics & Listening Insights

**Status:** Phase 1 shipped (2026-04) — event tracking, local aggregation, Sentry crash reporting. Phases 2+ (Stats Dashboard, Deep Insights, Wrapped) remain in design.
**Priority:** High
**Created:** 2026-02-20
**Updated:** 2026-04-16
**GitHub Issue:** [#119](https://github.com/thebayaan/Bayaan/issues/119)

## Overview

Comprehensive analytics system for Bayaan — Spotify-level listening insights, Tarteel-level reading tracking, adhkar engagement, and the data foundation for future features like a stats dashboard, activity calendar, and Bayaan Wrapped.

This document covers the **full vision** (what we're building toward) and the **Phase 1 scope** (what ships first). Phase 1 is the data foundation: event tracking, local aggregation, and PostHog dashboards. UI features (stats dashboard, activity calendar, Wrapped) are future phases that build on this foundation.

## Problem Statement

Bayaan has zero analytics, zero crash reporting, and no visibility into user behavior. We don't know:

- How many active users we have
- Which reciters/surahs are most popular
- Average listening session duration
- Where users drop off or churn
- What features are actually used
- What crashes are occurring in production
- How users engage with the mushaf, adhkar, or translations

## Design Decisions

| Decision | Choice | Rationale |
|----------|--------|-----------|
| Analytics platform | PostHog (sole destination) | 1M events/mo free, JS-only SDK (Expo compatible), funnels/retention/cohorts included, offline queuing, feature flags built-in |
| Privacy model | Track everything, anonymous by default | All data is anonymous (device ID, no PII). Request platform permissions (ATT on iOS) as required. No in-app consent toggle. |
| User identity | Device UUID (MMKV) | Generated via `expo-crypto` on first launch. Designed for future auth — PostHog `identify()` merges anonymous history when accounts ship. |
| Listen threshold | Graduated | Raw `playback_started` always tracked. `meaningful_listen` fires at 30s or 10% of duration (whichever first). Stats/Wrapped use meaningful listens. |
| Mushaf tracking | Page-level + time heuristics | Track pages opened and estimate actual reading via time thresholds (~15s = actually read). No verse-level tracking. |
| Adhkar tracking | Category-level | Track morning/evening/sleep/custom session starts and completions. Not individual dhikr repetitions. |
| Wrapped cadence | Ramadan Wrapped (Eid) + Annual | Future feature. Event schema captures everything needed — purely a computation + UI layer later. |
| Stats dashboard | Dedicated tab, growing into deep insights hub | Future feature. Local aggregation layer built in Phase 1 so data is ready. |
| Activity calendar | GitHub-style grid | Distinct hues for listening/reading/both, intensity by duration. Future feature, data captured from day one. |
| Gamification | Consistency without punishment | Days-this-month counter, configurable daily goal. No streaks, no XP, no leaderboards. Respects worship context. |
| Backend role | Minimal — Wrapped computation only | PostHog handles all event storage and product analytics. Backend (`api.thebayaan.com`) only involved for future Wrapped batch computation via PostHog API/exports. |

## Full Vision (All Phases)

### 1. Event Tracking Infrastructure (Phase 1)
PostHog SDK integration, analytics service singleton, full event instrumentation across all app surfaces.

### 2. Local Aggregation Layer (Phase 1)
MMKV-based daily counters updated as events fire — listening time, pages read, adhkar sessions, khatmah progress. Data ready for UI before UI ships.

### 3. PostHog Dashboards (Phase 1)
Product analytics: DAU/WAU/MAU, retention, feature adoption, top reciters/surahs, surah completion rates, reciter trends.

### 4. Stats Dashboard (Future)
Dedicated tab with listening summary, reading summary, khatmah tracker, adhkar summary, daily goal, activity calendar.

### 5. Deep Insights Hub (Future)
Trends over time, time-of-day heat map (mapped to prayer times), reciter discovery stats, surah completion grid (all 114), personal milestones.

### 6. Bayaan Wrapped (Future)
Ramadan Wrapped (released on Eid al-Fitr) and Annual Wrapped. Shareable story-format cards. Listening personality archetypes. Percentile rankings.

---

## Phase 1 Scope: Data Foundation

### Architecture

```
+-----------------------------------------------------+
|                    App Layer                         |
|  ExpoAudioProvider | PlayerStore | MushafView | ...  |
+----------+------------------------------+-----------+
           | fires events                 | fires events
           v                              v
+-----------------------------------------------------+
|              AnalyticsService (singleton)            |
|  - Typed event methods                              |
|  - Attaches common properties                       |
|  - Dual-writes: PostHog + local aggregation         |
+----------+------------------------------+-----------+
           |                              |
           v                              v
+---------------------+    +--------------------------+
|   PostHog Cloud     |    |  Local Aggregation Store  |
|   (remote)          |    |  (MMKV)                   |
|                     |    |                            |
|  - Raw event store  |    |  - Daily listening mins    |
|  - Dashboards       |    |  - Daily pages read        |
|  - Funnels          |    |  - Adhkar sessions         |
|  - Retention        |    |  - Khatmah progress        |
|  - Feature flags    |    |  - Activity calendar data  |
+---------------------+    +---------------------------+
```

### Analytics Service

Singleton at `services/analytics/AnalyticsService.ts`. Wraps PostHog SDK and local aggregation. All event firing goes through this service — no direct PostHog calls from components or stores.

```typescript
interface AnalyticsService {
  // Lifecycle
  initialize(): Promise<void>;
  shutdown(): Promise<void>;

  // Listening events
  trackPlaybackStarted(props: PlaybackStartedProps): void;
  trackPlaybackPaused(props: PlaybackPausedProps): void;
  trackPlaybackResumed(props: PlaybackResumedProps): void;
  trackPlaybackCompleted(props: PlaybackCompletedProps): void;
  trackPlaybackSkipped(props: PlaybackSkippedProps): void;
  trackPlaybackSeeked(props: PlaybackSeekedProps): void;
  trackMeaningfulListen(props: MeaningfulListenProps): void;
  trackRateChanged(props: RateChangedProps): void;
  trackQueueModified(props: QueueModifiedProps): void;

  // Mushaf events
  trackMushafPageOpened(props: MushafPageOpenedProps): void;
  trackMushafPageRead(props: MushafPageReadProps): void;
  trackMushafSessionEnded(props: MushafSessionEndedProps): void;

  // Adhkar events
  trackAdhkarSessionStarted(props: AdhkarSessionStartedProps): void;
  trackAdhkarSessionCompleted(props: AdhkarSessionCompletedProps): void;
  trackTasbeehCompleted(props: TasbeehCompletedProps): void;

  // Feature usage events
  trackReciterSelected(props: ReciterSelectedProps): void;
  trackRewayahChanged(props: RewayahChangedProps): void;
  trackDownloadStarted(props: DownloadStartedProps): void;
  trackDownloadCompleted(props: DownloadCompletedProps): void;
  trackAmbientToggled(props: AmbientToggledProps): void;
  trackFavoriteToggled(props: FavoriteToggledProps): void;
  trackPlaylistModified(props: PlaylistModifiedProps): void;
  trackShareCreated(props: ShareCreatedProps): void;
  trackSearchPerformed(props: SearchPerformedProps): void;
  trackTranslationViewed(props: TranslationViewedProps): void;

  // App lifecycle
  trackAppOpened(): void;
  trackAppBackgrounded(props: AppBackgroundedProps): void;

  // Identity (future auth support)
  identifyUser(userId: string): void;
}
```

### Event Schema

#### Listening Events

| Event | Trigger | Key Properties |
|-------|---------|----------------|
| `playback_started` | Play pressed or autoplay | `surah_id`, `reciter_id`, `rewayah_id`, `source` (queue/direct/autoplay/playlist; Qariah, TECH_DEBT #391: `autoplay` after an automatic advance at a track end), `position_ms` |
| `playback_paused` | User pauses (Qariah, TECH_DEBT #391: not the end of a track) | `surah_id`, `reciter_id`, `position_ms`, `listened_ms` |
| `playback_resumed` | User resumes (Qariah, TECH_DEBT #391: only after a `playback_paused`, not at a track start) | `surah_id`, `reciter_id`, `position_ms` |
| `playback_completed` | Surah finishes naturally | `surah_id`, `reciter_id`, `reciter_name`, `rewayah_id` (Qariah, TECH_DEBT #296; counts from the build that ships it), `duration_ms`, `listened_ms`, `completion_pct` |
| `playback_skipped` | Skip next/prev (Qariah, TECH_DEBT #391: by the user only, not the automatic advance) | `surah_id`, `reciter_id`, `position_ms`, `listened_ms`, `direction` (next/prev) |
| `playback_seeked` | User seeks (Qariah, TECH_DEBT #391: one event for a run of seeks less than 3 s apart, with the first `from_ms` and the last `to_ms`) | `surah_id`, `from_ms`, `to_ms` |
| `meaningful_listen` | Crosses 30s or 10% threshold | `surah_id`, `reciter_id`, `rewayah_id` |
| `rate_changed` | Playback speed changed | `old_rate`, `new_rate` |
| `queue_modified` | Track added/removed/reordered | `action` (add/remove/reorder), `surah_id`, `queue_length` |
| `play_requested` | The play action, or a track load that plays when ready | `reciter_id`, `rewayah_id`, `surah_id`, `trigger` (play/load_and_play), `source` (stream/local_file), `url_host`, `held_source`, `network_online`, `play_seq` |
| `playback_failed` | A load fails, times out (5 s; the play goes on), errors after a timeout, or `play()` throws | `reciter_id`, `rewayah_id`, `surah_id`, `stage` (no_player/load_error/load_timeout/late_error/load_threw/play_threw), `source`, `url_host`, `error_message`, `error_code`, `error_domain`, `http_status`, `probe_status`, `probe_cf_mitigated`, `elapsed_ms`, `network_online`, `is_user_upload`, `play_seq` |

The failure events (`services/analytics/failureTelemetry.ts`) send the host of a URL only, never the URL, and cut every URL in an error text to its host. Each has a per-process cap (`play_requested`: 500). `play_seq` is a per-process count of play requests that continues past the cap; on `playback_failed` it is the count at the failure, so the failure rate per play is correct in a long session. A stream `load_error` or `load_timeout` sends one HEAD request to the same URL (at most three per process) for `probe_status`, because the player reports only an error text. The other stages have no HTTP cause and send no probe.

#### Mushaf Reading Events

| Event | Trigger | Key Properties |
|-------|---------|----------------|
| `mushaf_page_opened` | Page becomes visible (Qariah, TECH_DEBT #391: once for each page in a Mushaf session) | `page_number`, `surah_id`, `juz_number` |
| `mushaf_page_read` | Page visible > 15s | `page_number`, `duration_ms`, `surah_id` |
| `mushaf_session_ended` | Leave mushaf or app backgrounds | `pages_opened`, `pages_read`, `total_duration_ms` |

#### Adhkar Events

| Event | Trigger | Key Properties |
|-------|---------|----------------|
| `adhkar_session_started` | Open an adhkar category | `category` (morning/evening/sleep/custom) |
| `adhkar_session_completed` | Complete all dhikrs in category | `category`, `duration_ms`, `dhikr_count` |
| `tasbeeh_completed` | Finish a tasbeeh set | `category`, `count` |

#### Feature Usage Events

| Event | Trigger | Key Properties |
|-------|---------|----------------|
| `reciter_selected` | Reciter chosen | `reciter_id`, `reciter_name` |
| `rewayah_changed` | Rewayah switched | `rewayah_id`, `rewayah_name` |
| `download_started` | Download begins | `surah_id`, `reciter_id` (the whole id; a UUID id was cut at its first `-` before 2026-11-22), `rewayah_id` (when the download has one) |
| `download_completed` | Download finishes | `surah_id`, `reciter_id`, `file_size_bytes` |
| `download_failed` | A download ends in an error | `reciter_id`, `rewayah_id`, `surah_id`, `stage` (url_lookup/transfer/http_status), `url_host`, `http_status`, `error_message`, `error_code`, `bytes_received`, `bytes_expected`, `elapsed_ms`, `network_online` |
| `download_stalled` | No byte 30 s after the download started (it keeps running) | `reciter_id`, `rewayah_id`, `surah_id`, `url_host`, `waited_ms`, `network_online` |
| `ambient_toggled` | Ambient on/off | `sound_type`, `enabled` |
| `favorite_toggled` | Love/unlove | `surah_id`, `reciter_id`, `action` (add/remove) |
| `playlist_modified` | Playlist created/edited | `action` (create/add_track/remove_track), `track_count` |
| `share_created` | User shares content | `content_type` (verse/surah/mushaf), `surah_id` |
| `search_performed` | User searches | `query`, `results_count` |
| `translation_viewed` | Translation opened | `translation_id`, `language` |

#### Verse Annotation Events (Qariah, TECH_DEBT #297)

Qariah-only events, named in `services/analytics/qariahEvents.ts` and sent by `services/analytics/verseAnnotationEvents.ts`. They count which ayat people annotate. They count from the build that ships them. No event holds note text, a note id, or anything the user typed.

One user action sends one event, after the write has succeeded. A restore from Quran Foundation and a sign-out cleanup send none.

| Event | Trigger | Key Properties |
|-------|---------|----------------|
| `verse_note_created` | The user saves a NEW note. An edit of a note sends nothing. | `verse_key`, `surah_id`, `verse_count`, `rewayah_id` |
| `verse_note_deleted` | The user deletes a note (verse sheet, note sheet, or Notes list) | `verse_key`, `surah_id`, `verse_count`, `rewayah_id` |
| `verse_highlight_set` | The user sets a highlight colour. A change of colour sends it again. | `verse_key`, `surah_id`, `verse_count`, `rewayah_id`, `color` (`yellow`, `green`, `blue`, `orange` or `purple`) |
| `verse_highlight_removed` | The user removes a highlight | `verse_key`, `surah_id`, `verse_count`, `rewayah_id` |
| `verse_bookmark_toggled` | The user adds or removes a bookmark (verse sheet, or the Bookmarks list) | `verse_key`, `surah_id`, `verse_count`, `rewayah_id`, `added` (boolean) |

Properties:

- `verse_key`: `"surah:ayah"` of the FIRST verse of the action. It is the Hafs storage anchor, so a split verse `1:7:5` is `1:7`.
- `surah_id`: the surah of `verse_key`, as a number.
- `verse_count`: how many verses the action covered. A note or a highlight on a range is ONE event, not one event for each verse.
- `rewayah_id`: the rewayah the user read the verses in, or `null` when it is not known.

#### Local Notification Events (Qariah, Sprint 48)

Qariah-only events, named in `services/analytics/qariahEvents.ts` and sent by `services/notifications/notificationAnalytics.ts`. They measure the opt-in rate and the open rate of each notification type. Each event waits up to 60 s for the stored consent (a cold-start tap comes before it), then goes through the consent gate. The super property `notif_holdout` (`holdout`, `notify` or `unenrolled`) marks the arm of the `local_notifications_holdout` experiment on each event once the arm is known (`services/notifications/holdoutEnrollment.ts`).

| Event | Trigger | Key Properties |
|-------|---------|----------------|
| `notification_permission_prompted` | The iOS card showed after a completed play (`soft_prompt`), the Android card that only lists the types showed after a completed play (`intro_card`; Android asks at the first launch), or the Notifications page asked the system (`settings`) | `source`, `platform` |
| `notification_permission_result` | The answer: "Allow" or "Not now" on the iOS card, "Choose notifications" or "OK" on the Android card (the permission is the one that the card saw), or the system dialog of the Notifications page | `source`, `granted`, `status` (`granted`, `denied`, `undetermined`), `answer` (`allow`, `not_now`, `choose`, `ok`, `system`), `platform` |
| `notification_scheduled` | A NEW notice: the Friday Al-Kahf reminder when none was pending (`sync`), "continue listening" when none was pending (`play`), or a notice that the catalog check posted (`foreground`, or `background`: sent at the next start, because a headless run has no PostHog client) | `type`, `trigger` (`immediate`, `date`, `weekly`), `source`, `announcement_id` (a `whats_new` notice, else `null`), `platform` |
| `notification_opened` | A tap on a notice opened the app | `type`, `cold_start`, `result` (`play`, `browse_surah`, `resume`, `listen`, `profile`, `no_navigator`, `failed`), `announcement_id`, `platform` |
| `notification_background_run` | The next start after a run of the background task (`services/notifications/backgroundRunReport.ts`) | `status`, `hours_since_run`, `launch_was_background`, `runs_since_report`, `platform` |

#### QuranReflect Events (Qariah)

| Event | Trigger | Key Properties |
|-------|---------|----------------|
| `reflection_published` | QuranReflect accepted a publish of a Reflection (`publishNote()` in `services/userState/notes.ts` got a post id), TECH_DEBT #369 | None, by design: no note text, no id, no verse key |

#### App Lifecycle Events

| Event | Trigger | Key Properties |
|-------|---------|----------------|
| `$screen` | Navigation | Auto-captured by PostHog |
| `app_opened` | App foregrounds (Qariah, TECH_DEBT #391: after a `background`, not after `inactive`) | (auto properties: device, version, OS) |
| `app_backgrounded` | App backgrounds (Qariah, TECH_DEBT #391: `background` only; iOS `inactive` is Control Center or the notification list) | `session_duration_ms`, `total_listen_ms` |

### Local Aggregation Store

MMKV-based store at `services/analytics/LocalAggregationStore.ts`. Updated synchronously as events fire. Structured as daily buckets for efficient calendar rendering and stats queries.

```typescript
// MMKV key: `analytics:daily:{YYYY-MM-DD}`
interface DailyAggregate {
  date: string;                    // "2026-04-12"
  listeningMs: number;             // total ms listened
  meaningfulListens: number;       // count of meaningful listens
  pagesOpened: number;             // mushaf pages opened
  pagesRead: number;               // mushaf pages actually read (>15s)
  adhkarSessions: number;          // adhkar category sessions completed
  tasbeehCount: number;            // total tasbeeh taps
  surahs: Record<string, number>;  // surah_id -> listened_ms
  reciters: Record<string, number>; // reciter_id -> listened_ms
}

// MMKV key: `analytics:khatmah:current`
interface KhatmahProgress {
  id: string;
  startedAt: string;
  surahsCompleted: string[];       // surah IDs with meaningful_listen
  completedAt?: string;
}

// MMKV key: `analytics:goal`
interface ListeningGoal {
  dailyMinutes: number;            // default 10
}
```

### Integration Points

Files to create:
- `services/analytics/AnalyticsService.ts` — singleton wrapping PostHog + local aggregation
- `services/analytics/events.ts` — event name constants and property type definitions
- `services/analytics/LocalAggregationStore.ts` — MMKV daily aggregates
- `services/analytics/MeaningfulListenTracker.ts` — tracks 30s/10% threshold per active playback

Files to modify:
- `services/audio/ExpoAudioProvider.tsx` — fire playback events (started, paused, completed, progress for meaningful listen detection)
- `services/player/store/playerStore.ts` — fire queue, rate, skip events
- `services/AppInitializer.ts` — register analytics service initialization
- `app/_layout.tsx` — wrap with PostHog provider, initialize on startup
- `store/ambientStore.ts` — fire ambient toggle events
- `store/lovedStore.ts` — fire favorite toggle events
- `store/downloadStore.ts` — fire download events
- Mushaf screen components — fire page opened/read events
- Adhkar screen components — fire session/tasbeeh events
- Search components — fire search events
- Share flow — fire share events

### PostHog Dashboard Configuration

**Product dashboards to set up:**
- **Overview:** DAU/WAU/MAU, sessions per day, avg session duration
- **Retention:** Day 1/7/30 retention cohorts
- **Listening:** Top reciters by listen time, top surahs by play count, surah completion rate, avg listen duration
- **Feature adoption:** % users using mushaf, ambient, downloads, playlists, translations, adhkar
- **Funnels:** App open → play → meaningful listen → complete surah

### Crash Reporting

Sentry integration alongside PostHog:
- JS exceptions, native crashes, ANRs
- Breadcrumbs correlated with analytics events
- Performance monitoring (slow screens)
- Free tier: 5K errors/mo, 10K transactions/mo

---

## Future Phases (Not In Scope for Phase 1)

### Stats Dashboard
Dedicated tab with: listening summary, reading summary, khatmah tracker, adhkar summary, daily goal progress ring, GitHub-style activity calendar (distinct hues for listening/reading/both). All powered by local aggregation data from Phase 1.

### Deep Insights Hub
Extension of stats dashboard: trends over time (listening up/down vs last month), time-of-day heat map mapped to prayer times, reciter discovery stats, surah completion grid (all 114 surahs), personal milestones.

### Bayaan Wrapped
Ramadan Wrapped (released Eid al-Fitr) + Annual Wrapped. Story-format shareable cards. Listening personality archetypes (The Devoted, The Explorer, The Consistent, The Night Listener, The Ramadan Warrior, The Scholar, The Mushaf Companion). Percentile rankings. Backend computation via PostHog API/data export.

### Optional Auth
Apple/Google sign-in to preserve data across devices and reinstalls. PostHog `identify()` merges anonymous device history into authenticated profile. No schema changes needed — device ID → user ID resolution is built into PostHog.
