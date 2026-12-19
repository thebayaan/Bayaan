// @ai-generated
/**
 * The Quran Foundation (QF) event catalog of Bayaan: every event the app
 * sends to the QF Partner Tracking Standard relay (`POST /v1/qf/events` on
 * bayaan-backend), with its structure version and parameters. Each event is
 * described for the QF data team in docs/analytics/qf-event-dictionary.md;
 * keep the two in step.
 *
 * A version goes up when a parameter is renamed, removed or changes type, or
 * when the trigger or the meaning of a parameter changes (standard §8.2).
 * Adding an optional parameter keeps the version.
 */
import {ANALYTICS_EVENTS} from '../events';

/** Flat property values the QF API accepts (standard §3.4). */
export type QfPropertyValue = string | number | boolean | string[] | number[];
export type QfProperties = Record<string, QfPropertyValue>;

export const QF_EVENT_VERSIONS = {
  page_view: 1,
  quran_reading_time: 1,
  audio_listening_time: 1,
  audio_playback_started: 1,
  audio_playback_paused: 1,
  audio_playback_resumed: 1,
  audio_playback_completed: 1,
  audio_track_skipped: 1,
  share_clicked: 1,
  share: 1,
  share_dismissed: 1,
  sign_in: 1,
  sign_out: 1,
  tafsir_reading_time: 1,
  translation_reading_time: 1,
  reflections_reading_time: 1,
  lessons_reading_time: 1,
  wbw_reading_time: 1,
  word_study_reading_time: 1,
  irab_books_reading_time: 1,
  root_search_reading_time: 1,
  similar_verses_reading_time: 1,
  themes_reading_time: 1,
  surah_info_reading_time: 1,
  recitation_practice_time: 1,
  adhkar_reading_time: 1,
  adhkar_listening_time: 1,
} as const;

export type QfEventName = keyof typeof QF_EVENT_VERSIONS;

/** The recitation an audio event is about. */
interface QfRecitationProps {
  surah_number: number;
  /** Bayaan reciter ID. */
  recitation_id: string;
  /** Bayaan rewayah ID; left out when the track names none. */
  rewayah_id?: string;
}

export type QfReadingMode = 'arabic' | 'verse-by-verse';

export type QfShareContentType =
  | 'verse'
  | 'surah'
  | 'mushaf'
  | 'reciter'
  | 'adhkar';

/** Reading time on one verse of a verse sheet screen. */
interface QfVerseReadingProps {
  duration_seconds: number;
  /** Hafs key of the verse shown, e.g. `2:255`. */
  ayah_key: string;
}

/** The adhkar list a dhikr belongs to. */
interface QfDhikrProps {
  /** Bayaan dhikr ID. */
  dhikr_id: string;
  /** Bayaan category ID, or `saved` for the saved list. */
  category: string;
}

interface QfShareProps {
  content_type: QfShareContentType;
  /** `surah:ayah` for a verse, else the shared item's path (no query). */
  item_id?: string;
}

/** Each event's own parameters. Context properties are added by the client. */
export interface QfEventProps {
  page_view: {item_id?: string};
  quran_reading_time: {
    duration_seconds: number;
    page_number: number;
    surah_number: number;
    /** Verses on the pages read, e.g. `2:6-2:16`. */
    ranges: string;
    reading_mode: QfReadingMode;
    rewayah_id: string;
    /** Bayaan's mushaf script and layout, e.g. `dk_v1`. */
    mushaf_renderer: string;
    mushaf_id?: number;
    bayaan_translation_id?: string;
    translations?: number[];
    word_by_word?: boolean;
    transliteration?: boolean;
    inline_reflections?: boolean;
    /** `mushaf`: the reader; `player`: the verse view of the full player. */
    screen?: 'mushaf' | 'player';
  };
  audio_listening_time: (
    | (QfRecitationProps & {own_upload?: false})
    | {own_upload: true; surah_number?: number}
  ) & {
    start_seconds: number;
    end_seconds: number;
    /** Inclusive Hafs keys, e.g. `2:6-2:16`. */
    range?: string;
    duration_seconds: number;
    /** `1x`, `1.25x` … */
    playback_speed: string;
    /** `main`: the main player; `mushaf`: the reader's own audio bar. */
    player?: 'main' | 'mushaf';
  };
  audio_playback_started: QfRecitationProps & {
    source:
      | 'home'
      | 'reciter_page'
      | 'playlist'
      | 'search'
      | 'mushaf'
      | 'autoplay'
      | 'queue'
      | 'direct';
    position_seconds: number;
    playback_speed: string;
  };
  audio_playback_paused: QfRecitationProps & {
    position_seconds: number;
    /** Listened since the last start or resume. */
    listened_seconds: number;
  };
  audio_playback_resumed: QfRecitationProps & {
    position_seconds: number;
  };
  audio_playback_completed: QfRecitationProps & {
    track_duration_seconds: number;
    listened_seconds: number;
    completion_pct: number;
  };
  audio_track_skipped: QfRecitationProps & {
    direction: 'next' | 'prev';
    position_seconds: number;
    listened_seconds: number;
  };
  share_clicked: QfShareProps;
  share: QfShareProps & {
    /** iOS share activity type; Android reports none. */
    method?: string;
  };
  share_dismissed: QfShareProps;
  sign_in: {method: 'quran_foundation'};
  sign_out: {method: 'quran_foundation'};
  tafsir_reading_time: QfVerseReadingProps & {
    /** Quran Foundation tafsir ID. */
    tafsir_resource_id: number;
    /** The tafsir's language, lower case, e.g. `english`. */
    tafsir_language: string;
  };
  translation_reading_time: QfVerseReadingProps & {
    /** Quran Foundation IDs of the translations shown that have one. */
    translations?: number[];
    /** Bayaan IDs of every translation shown. */
    bayaan_translation_ids: string[];
  };
  reflections_reading_time: QfVerseReadingProps & {
    /** Languages of the posts listed, e.g. `['en','ar']`. */
    languages: string[];
  };
  lessons_reading_time: QfVerseReadingProps & {languages: string[]};
  wbw_reading_time: QfVerseReadingProps;
  word_study_reading_time: QfVerseReadingProps & {
    /** The word's position in the verse, from 1; left out in the verse view. */
    word_position?: number;
    view: 'verse' | 'word';
    irab_open: boolean;
    morphology_open: boolean;
  };
  irab_books_reading_time: QfVerseReadingProps & {
    /** IDs of the i'rab books shown (the books' own IDs in Bayaan's data). */
    books: number[];
    /** A passage is open in full ("Read more"). */
    read_more: boolean;
  };
  root_search_reading_time: QfVerseReadingProps & {root: string};
  similar_verses_reading_time: QfVerseReadingProps & {
    list: 'shared_phrases' | 'similar_wording';
  };
  themes_reading_time: QfVerseReadingProps & {
    /** The theme's verses, e.g. `2:1-2:5`. */
    passage: string;
  };
  surah_info_reading_time: {
    duration_seconds: number;
    surah_number: number;
    /** The text's language, lower case, e.g. `english`. */
    language: string;
  };
  recitation_practice_time: {
    duration_seconds: number;
    /**
     * The verses recited in this time, e.g. `1:1-1:7`; left out before the
     * first verse is placed. Never audio or what was said.
     */
    ranges?: string;
  };
  adhkar_reading_time: QfDhikrProps & {
    duration_seconds: number;
    /** `english` (the English translation shows), else `arabic`. */
    language: 'english' | 'arabic';
  };
  adhkar_listening_time: QfDhikrProps & {
    duration_seconds: number;
    playback_speed: string;
  };
}

/**
 * Context properties the client adds to every event (standard §3.2).
 * `batch_ordering_id` and `batch_event_index` are set when an event is first
 * sent. `geo_country`, `device_*`, `clock_offset_ms` and `user_id` are added
 * by the relay and never sent by the app.
 */
export const QF_CONTEXT_PROPERTIES = [
  'page_location',
  'locale',
  'build_id',
  'session_number',
  'batch_page_id',
  'batch_ordering_id',
  'batch_event_index',
  'engagement_time_msec',
] as const;

/** Fields only the relay may set; the app never sends them. */
export const QF_RELAY_FIELDS = [
  'user_id',
  'geo_country',
  'clock_offset_ms',
  'device_category',
  'device_operating_system',
  'device_web_info_browser',
] as const;

type PostHogEventName =
  (typeof ANALYTICS_EVENTS)[keyof typeof ANALYTICS_EVENTS];

export interface QfMapping {
  /** QF event names this PostHog event maps to (empty: none). */
  qf: readonly string[];
  /**
   * wired: sent today. proposed: named in the dictionary, not sent yet.
   * not_mapped: not user behaviour with content, or an interpretation the
   * standard leaves to QF (§2).
   */
  status: 'wired' | 'proposed' | 'not_mapped';
}

/**
 * Every PostHog event and what it becomes for QF. The Record type makes a
 * new PostHog event fail to compile until it has a decision here.
 */
export const POSTHOG_TO_QF: Record<PostHogEventName, QfMapping> = {
  playback_started: {qf: ['audio_playback_started'], status: 'wired'},
  playback_paused: {qf: ['audio_playback_paused'], status: 'wired'},
  playback_resumed: {qf: ['audio_playback_resumed'], status: 'wired'},
  playback_completed: {qf: ['audio_playback_completed'], status: 'wired'},
  playback_skipped: {qf: ['audio_track_skipped'], status: 'wired'},
  playback_seeked: {qf: ['audio_seeked'], status: 'proposed'},
  meaningful_listen: {qf: [], status: 'not_mapped'},
  rate_changed: {qf: ['audio_speed_changed'], status: 'proposed'},
  queue_modified: {qf: ['audio_queue_modified'], status: 'proposed'},
  mushaf_page_opened: {qf: ['mushaf_page_changed'], status: 'proposed'},
  mushaf_page_read: {qf: [], status: 'not_mapped'},
  mushaf_session_ended: {qf: ['mushaf_closed'], status: 'proposed'},
  adhkar_session_started: {qf: ['adhkar_session_started'], status: 'proposed'},
  adhkar_session_completed: {
    qf: ['adhkar_session_completed'],
    status: 'proposed',
  },
  tasbeeh_completed: {qf: ['tasbeeh_completed'], status: 'proposed'},
  reciter_selected: {qf: ['reciter_selected'], status: 'proposed'},
  rewayah_changed: {qf: ['rewayah_changed'], status: 'proposed'},
  download_started: {qf: ['audio_download_started'], status: 'proposed'},
  download_completed: {qf: ['audio_download_completed'], status: 'proposed'},
  content_update_applied: {qf: [], status: 'not_mapped'},
  content_withdrawn: {qf: [], status: 'not_mapped'},
  content_update_failed: {qf: [], status: 'not_mapped'},
  ambient_toggled: {qf: ['ambient_sound_toggled'], status: 'proposed'},
  favorite_toggled: {
    qf: ['recitation_loved', 'recitation_unloved'],
    status: 'proposed',
  },
  playlist_modified: {
    qf: ['playlist_created', 'playlist_item_added', 'playlist_item_removed'],
    status: 'proposed',
  },
  share_created: {
    qf: ['share_clicked', 'share', 'share_dismissed'],
    status: 'wired',
  },
  search_performed: {qf: ['search_query'], status: 'proposed'},
  translation_viewed: {qf: ['translation_selected'], status: 'proposed'},
  recitation_tracking_started: {
    qf: ['recitation_practice_started'],
    status: 'proposed',
  },
  recitation_tracking_locked: {qf: [], status: 'not_mapped'},
  recitation_tracking_stopped: {
    qf: ['recitation_practice_stopped'],
    status: 'proposed',
  },
  recitation_model_downloaded: {qf: [], status: 'not_mapped'},
  recitation_tracking_error: {qf: [], status: 'not_mapped'},
  recitation_identify_started: {
    qf: ['ayah_identify_started'],
    status: 'proposed',
  },
  recitation_identify_ended: {qf: ['ayah_identify_ended'], status: 'proposed'},
  app_opened: {qf: [], status: 'not_mapped'},
  app_backgrounded: {qf: [], status: 'not_mapped'},
};
