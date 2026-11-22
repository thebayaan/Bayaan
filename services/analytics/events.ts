export const ANALYTICS_EVENTS = {
  // Listening
  PLAYBACK_STARTED: 'playback_started',
  PLAYBACK_PAUSED: 'playback_paused',
  PLAYBACK_RESUMED: 'playback_resumed',
  PLAYBACK_COMPLETED: 'playback_completed',
  PLAYBACK_SKIPPED: 'playback_skipped',
  PLAYBACK_SEEKED: 'playback_seeked',
  MEANINGFUL_LISTEN: 'meaningful_listen',
  RATE_CHANGED: 'rate_changed',
  QUEUE_MODIFIED: 'queue_modified',
  // Mushaf
  MUSHAF_PAGE_OPENED: 'mushaf_page_opened',
  MUSHAF_PAGE_READ: 'mushaf_page_read',
  MUSHAF_SESSION_ENDED: 'mushaf_session_ended',
  // Adhkar
  ADHKAR_SESSION_STARTED: 'adhkar_session_started',
  ADHKAR_SESSION_COMPLETED: 'adhkar_session_completed',
  TASBEEH_COMPLETED: 'tasbeeh_completed',
  // Feature usage
  RECITER_SELECTED: 'reciter_selected',
  REWAYAH_CHANGED: 'rewayah_changed',
  DOWNLOAD_STARTED: 'download_started',
  DOWNLOAD_COMPLETED: 'download_completed',
  // @ai-start Why a play or a download did not work (services/analytics/failureTelemetry.ts).
  PLAY_REQUESTED: 'play_requested',
  PLAYBACK_FAILED: 'playback_failed',
  DOWNLOAD_FAILED: 'download_failed',
  DOWNLOAD_STALLED: 'download_stalled',
  // @ai-end
  AMBIENT_TOGGLED: 'ambient_toggled',
  FAVORITE_TOGGLED: 'favorite_toggled',
  PLAYLIST_MODIFIED: 'playlist_modified',
  SHARE_CREATED: 'share_created',
  SEARCH_PERFORMED: 'search_performed',
  TRANSLATION_VIEWED: 'translation_viewed',
  // Recitation follow-along (audio and transcripts are never sent)
  RECITATION_TRACKING_STARTED: 'recitation_tracking_started',
  RECITATION_TRACKING_LOCKED: 'recitation_tracking_locked',
  RECITATION_TRACKING_STOPPED: 'recitation_tracking_stopped',
  RECITATION_MODEL_DOWNLOADED: 'recitation_model_downloaded',
  RECITATION_TRACKING_ERROR: 'recitation_tracking_error',
  // Which ayah? (names the ayah being recited; audio is never sent)
  RECITATION_IDENTIFY_STARTED: 'recitation_identify_started',
  RECITATION_IDENTIFY_ENDED: 'recitation_identify_ended',
  // Lifecycle
  APP_OPENED: 'app_opened',
  APP_BACKGROUNDED: 'app_backgrounded',
} as const;

export interface PlaybackStartedProps {
  surah_id: number;
  reciter_id: string;
  reciter_name: string;
  rewayah_id: string;
  source: 'queue' | 'direct' | 'autoplay' | 'playlist';
  position_ms: number;
}

export interface PlaybackPausedProps {
  surah_id: number;
  reciter_id: string;
  reciter_name: string;
  position_ms: number;
  listened_ms: number;
}

export interface PlaybackResumedProps {
  surah_id: number;
  reciter_id: string;
  reciter_name: string;
  position_ms: number;
}

export interface PlaybackCompletedProps {
  surah_id: number;
  reciter_id: string;
  reciter_name: string;
  rewayah_id: string;
  duration_ms: number;
  listened_ms: number;
  completion_pct: number;
}

export interface PlaybackSkippedProps {
  surah_id: number;
  reciter_id: string;
  reciter_name: string;
  position_ms: number;
  listened_ms: number;
  direction: 'next' | 'prev';
}

export interface PlaybackSeekedProps {
  surah_id: number;
  from_ms: number;
  to_ms: number;
}

export interface MeaningfulListenProps {
  surah_id: number;
  reciter_id: string;
  reciter_name: string;
  rewayah_id: string;
}

export interface RateChangedProps {
  old_rate: number;
  new_rate: number;
}

export interface QueueModifiedProps {
  action: 'add' | 'remove' | 'reorder';
  surah_id: number;
  queue_length: number;
}

export interface MushafPageOpenedProps {
  page_number: number;
  surah_id: number;
  juz_number: number;
}

export interface MushafPageReadProps {
  page_number: number;
  duration_ms: number;
  surah_id: number;
}

export interface MushafSessionEndedProps {
  pages_opened: number;
  pages_read: number;
  total_duration_ms: number;
}

export interface AdhkarSessionStartedProps {
  category: string;
}

export interface AdhkarSessionCompletedProps {
  category: string;
  duration_ms: number;
  dhikr_count: number;
}

export interface TasbeehCompletedProps {
  category: string;
  count: number;
}

export interface ReciterSelectedProps {
  reciter_id: string;
  reciter_name: string;
}

export interface RewayahChangedProps {
  rewayah_id: string;
  rewayah_name: string;
}

export type RecitationStopReason =
  | 'user'
  | 'background'
  | 'mushaf_closed'
  | 'playback_started'
  | 'interruption'
  | 'mic_silent'
  | 'model_removed'
  // Another recitation session (e.g. Which ayah?) took the mic.
  | 'superseded'
  // Which ayah? heard nothing it could place in time.
  | 'not_found'
  // A practice take reached the end of what it asked for.
  | 'completed';

export interface RecitationTrackingStartedProps {
  /** Surah of the page on screen, passed to Tilawa as a search hint. */
  hint_surah_id: number | null;
  /** The model was already in memory (no load wait). */
  model_loaded: boolean;
}

export interface RecitationTrackingLockedProps {
  time_to_lock_ms: number;
  surah_id: number;
  ayah: number;
  /** The first lock landed in the surah of the page on screen. */
  page_hint_matched: boolean;
}

export interface RecitationTrackingStoppedProps {
  duration_ms: number;
  locked: boolean;
  ayat_recited: number;
  stop_reason: RecitationStopReason;
  /** Engine busy time over audio time. */
  rtf: number;
  max_feed_ms: number;
  load_ms: number;
}

export interface RecitationModelDownloadedProps {
  outcome: 'completed' | 'failed';
  duration_ms: number;
  error_message: string | null;
}

export interface RecitationTrackingErrorProps {
  stage: 'permission' | 'download' | 'model_load' | 'mic' | 'engine';
  error_message: string;
}

export interface RecitationIdentifyStartedProps {
  /** The model was already in memory (no load wait). */
  model_loaded: boolean;
}

export interface RecitationIdentifyEndedProps {
  outcome: 'found' | 'not_found' | 'cancelled' | 'error';
  /** From listening to the first ayah placed; null when none was. */
  time_to_match_ms: number | null;
  surah_id: number | null;
  /** How long the mic listened. */
  listened_ms: number;
}

export interface DownloadStartedProps {
  surah_id: number;
  reciter_id: string;
  rewayah_id?: string; // @ai
}

export interface DownloadCompletedProps {
  surah_id: number;
  reciter_id: string;
  file_size_bytes: number;
}

// @ai-start
/** Where the audio comes from: a stream from a server, or a file on the device. */
export type AudioSourceKind = 'stream' | 'local_file';

/** The track that a play or a download is for. Ids only, never a URL. */
export interface FailureTrackProps {
  reciter_id: string | null;
  rewayah_id: string | null;
  surah_id: number | null;
}

export interface PlayRequestedProps extends FailureTrackProps {
  /** 'play': the play action. 'load_and_play': a track load that plays when it is ready. */
  trigger: 'play' | 'load_and_play';
  source: AudioSourceKind;
  /** The host of the audio URL only ('local' for a file). */
  url_host: string;
  /** The player already held this source, so no load was necessary. */
  held_source: boolean;
  network_online: boolean;
  /** This request's number in the process (1, 2, ...); it continues past the event cap. */
  play_seq: number;
}

export interface PlaybackFailedProps extends FailureTrackProps {
  /**
   * no_player: no player in time. load_error: the player reported an error.
   * load_timeout: no load result in 5 s (the play continues). late_error: an
   * error after a load timeout. load_threw: replace() threw. play_threw:
   * play() threw.
   */
  stage:
    | 'no_player'
    | 'load_error'
    | 'load_timeout'
    | 'late_error'
    | 'load_threw'
    | 'play_threw';
  source: AudioSourceKind;
  url_host: string;
  /** The native error text, with URLs cut to their host, at most 200 characters. */
  error_message: string | null;
  error_code: string | null;
  error_domain: string | null;
  /** An HTTP status found in the error text; null when the text has none. */
  http_status: number | null;
  /** The status of one HEAD request (load_error and load_timeout only) to the same URL; null when not sent. */
  probe_status: number | null;
  /** The probe response's `cf-mitigated` header (for example 'challenge'). */
  probe_cf_mitigated: string | null;
  /** From the start of the load to the failure. */
  elapsed_ms: number;
  network_online: boolean;
  is_user_upload: boolean;
  /** The play requests in the process at the failure (0 when none); failures / last play_seq = the rate. */
  play_seq: number;
}

export interface DownloadFailedProps {
  reciter_id: string;
  rewayah_id: string | null;
  surah_id: number;
  /** url_lookup: no audio URL. transfer: the transfer failed. http_status: a non-2xx response. */
  stage: 'url_lookup' | 'transfer' | 'http_status';
  url_host: string | null;
  http_status: number | null;
  error_message: string | null;
  error_code: string | null;
  bytes_received: number;
  bytes_expected: number | null;
  elapsed_ms: number;
  network_online: boolean;
}

export interface DownloadStalledProps {
  reciter_id: string;
  rewayah_id: string | null;
  surah_id: number;
  url_host: string | null;
  /** How long the download ran with no byte received. */
  waited_ms: number;
  network_online: boolean;
}
// @ai-end

export interface AmbientToggledProps {
  sound_type: string;
  enabled: boolean;
}

export interface FavoriteToggledProps {
  surah_id: number;
  reciter_id: string;
  action: 'add' | 'remove';
}

export interface PlaylistModifiedProps {
  action: 'create' | 'add_track' | 'remove_track';
  track_count: number;
}

export interface ShareCreatedProps {
  content_type: 'verse' | 'surah' | 'mushaf' | 'reciter' | 'adhkar';
  surah_id?: number;
}

export interface SearchPerformedProps {
  query: string;
  results_count: number;
}

export interface TranslationViewedProps {
  translation_id: string;
  language: string;
}

export interface AppBackgroundedProps {
  session_duration_ms: number;
  total_listen_ms: number;
}
