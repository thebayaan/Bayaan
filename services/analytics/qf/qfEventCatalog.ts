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
  related_verses_reading_time: 1, // @ai
  shared_phrases_reading_time: 1, // @ai
  surah_info_reading_time: 1,
  recitation_practice_time: 1,
  adhkar_reading_time: 1,
  adhkar_listening_time: 1,
  mushaf_page_changed: 1,
  mushaf_view_changed: 1,
  mushaf_closed: 1,
  verse_tapped: 1,
  verse_copied: 1,
  bookmark_added: 1,
  bookmark_removed: 1,
  highlight_added: 1,
  highlight_removed: 1,
  note_saved: 1,
  note_deleted: 1,
  display_setting_changed: 1,
  verse_screen_opened: 1,
  tafsir_selected: 1,
  translation_selected: 1,
  reflection_opened: 1,
  play_from_verse: 1,
  verse_repeat_set: 1,
  mushaf_audio_paused: 1,
  mushaf_audio_resumed: 1,
  mushaf_audio_stopped: 1,
  mushaf_audio_ayah_skipped: 1,
  mushaf_audio_repeat_set: 1,
  audio_seeked: 1,
  audio_speed_changed: 1,
  reciter_selected: 1,
  rewayah_changed: 1,
  audio_repeat_changed: 1,
  sleep_timer_set: 1,
  audio_queue_modified: 1,
  audio_queue_shuffled: 1,
  play_all: 1,
  audio_download_started: 1,
  audio_download_completed: 1,
  recitation_loved: 1,
  recitation_unloved: 1,
  search_query: 1,
  search_result_opened: 1,
  playlist_created: 1,
  playlist_item_added: 1,
  playlist_item_removed: 1,
  reciter_favorited: 1,
  reciter_unfavorited: 1,
  bookmark_opened: 1,
  note_opened: 1,
  app_language_changed: 1,
  translation_downloaded: 1,
  translation_deleted: 1,
  tafsir_downloaded: 1,
  tafsir_deleted: 1,
  theme_changed: 1,
  default_reciter_changed: 1,
  recitation_practice_started: 1,
  recitation_practice_stopped: 1,
  ayah_identify_started: 1,
  ayah_identify_ended: 1,
  adhkar_session_started: 1,
  adhkar_session_completed: 1,
  tasbeeh_completed: 1,
  dhikr_saved: 1,
  dhikr_unsaved: 1,
  dhikr_copied: 1,
  post_like_clicked: 1,
  post_unlike_clicked: 1,
  user_reflection_comment_created: 1,
  user_reflection_created: 1,
  user_reflection_edit_clicked: 1,
  user_reflection_updated: 1,
  reflection_replies_expanded: 1,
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
  /** What was shared: a verse as an image or as text; left out for a link. */
  format?: 'image' | 'text';
}

/** A dhikr, and the list it was acted on in when there is one. */
interface QfDhikrRef {
  dhikr_id: string;
  /** Bayaan category ID, or `saved`; left out outside a list. */
  category?: string;
}

/** A verse, as a Hafs key (`2:255`). */
interface QfAyahProps {
  ayah_key: string;
}

/** The translation: Bayaan's ID, and Quran Foundation's where one exists. */
interface QfTranslationProps {
  bayaan_translation_id: string;
  translations?: number[];
}

/**
 * Where a QuranReflect action happened, as Tadabbur names its surfaces: the
 * reader's inline reflection (and the sheet it opens), or the verse sheet's
 * Community Reflections screen.
 */
export type QfReflectSurface = 'quran_reader' | 'reflection_community';

/** An edit also starts from the reader's own reflections in Settings. */
export type QfReflectEditSurface = QfReflectSurface | 'reflections_mine';

/** A like or unlike, as Tadabbur sends it. */
interface QfReflectLikeProps {
  /** QuranReflect post ID, digits. */
  reflection_id: string;
  post_type: 'reflection' | 'lesson';
  surface: QfReflectSurface;
}

/** Where a person searched. */
export type QfSearchLocation = 'search_tab' | 'mushaf';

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
  related_verses_reading_time: QfVerseReadingProps; // @ai
  // @ai-start
  shared_phrases_reading_time: QfVerseReadingProps & {
    /** The list whose rows are on the screen, or `both` when it shows rows of each. */
    list: 'shared_phrases' | 'similar_wording' | 'both';
  };
  // @ai-end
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

  // --- Actions (batch 3) ---
  mushaf_page_changed: {
    page_number: number;
    surah_number: number;
    method: 'next' | 'previous' | 'jump';
  };
  mushaf_view_changed: {reading_mode: QfReadingMode};
  mushaf_closed: {pages_opened: number};
  verse_tapped: QfAyahProps;
  verse_copied: QfAyahProps;
  bookmark_added: QfAyahProps;
  bookmark_removed: QfAyahProps;
  highlight_added: QfAyahProps;
  highlight_removed: QfAyahProps;
  note_saved: QfAyahProps;
  note_deleted: QfAyahProps;
  display_setting_changed: {
    setting:
      | 'translation'
      | 'transliteration'
      | 'word_by_word'
      | 'inline_reflections'
      | 'tajweed'
      | 'script'
      | 'rewayah';
    /** `on` / `off`, or the new script or rewayah ID. */
    value: string;
  };
  verse_screen_opened: QfAyahProps & {
    screen:
      | 'tafsir'
      | 'translation'
      | 'reflections'
      | 'wbw'
      | 'word_study'
      | 'related_verses' // @ai
      | 'shared_phrases' // @ai
      | 'root_search';
  };
  tafsir_selected: {tafsir_resource_id: number};
  translation_selected: QfTranslationProps;
  reflection_opened: QfAyahProps & {post_id: string};
  play_from_verse: QfAyahProps;
  verse_repeat_set: QfAyahProps & {
    /** Last verse of the selection. */
    end_ayah_key: string;
  };
  mushaf_audio_paused: QfRecitationProps & QfAyahProps;
  mushaf_audio_resumed: QfRecitationProps & QfAyahProps;
  mushaf_audio_stopped: QfRecitationProps & QfAyahProps;
  mushaf_audio_ayah_skipped: QfRecitationProps &
    QfAyahProps & {direction: 'next' | 'prev'};
  mushaf_audio_repeat_set: QfRecitationProps &
    QfAyahProps & {
      /** Last verse of the range. */
      end_ayah_key: string;
      /** Plays of each verse; 0: without end. */
      verse_repeat_count: number;
      /** Plays of the whole range; 0: without end. */
      range_repeat_count: number;
    };
  audio_seeked: QfRecitationProps & {
    from_seconds: number;
    to_seconds: number;
  };
  audio_speed_changed: {
    playback_speed: string;
    previous_speed: string;
    player: 'main' | 'mushaf';
  };
  reciter_selected: {recitation_id: string; player: 'main' | 'mushaf'};
  rewayah_changed: {recitation_id: string; rewayah_id: string};
  audio_repeat_changed: {mode: 'none' | 'track' | 'queue'};
  /** `minutes`: the timer's length; 0 when the timer is turned off. */
  sleep_timer_set: {minutes: number};
  audio_queue_modified: {
    action: 'add' | 'remove' | 'reorder';
    surah_number: number;
    queue_length: number;
  };
  /** "Shuffle up next": the tracks after the current one, reordered. */
  audio_queue_shuffled: {queue_length: number};
  play_all: {
    source: 'reciter_page' | 'playlist' | 'loved' | 'downloads' | 'uploads';
    track_count: number;
    /** Shuffle All: the list plays in random order. */
    shuffle: boolean;
  };
  audio_download_started: QfRecitationProps;
  audio_download_completed: QfRecitationProps;
  recitation_loved: QfRecitationProps;
  recitation_unloved: QfRecitationProps;
  search_query: {
    /** The final text, cut to 100 characters. */
    query: string;
    /** What was searched. */
    searched: string[];
    results_count: number;
    search_location: QfSearchLocation;
  };
  search_result_opened: {
    result_type: 'reciter' | 'surah' | 'verse' | 'page' | 'juz';
    item_id: string;
    search_location: QfSearchLocation;
  };
  playlist_created: {playlist_id: string};
  playlist_item_added: {
    playlist_id: string;
    surah_number?: number;
    recitation_id?: string;
  };
  playlist_item_removed: {
    playlist_id: string;
    surah_number?: number;
    recitation_id?: string;
  };
  reciter_favorited: {recitation_id: string};
  reciter_unfavorited: {recitation_id: string};
  bookmark_opened: QfAyahProps;
  note_opened: QfAyahProps;
  app_language_changed: {previous_language: string; language: string};
  translation_downloaded: QfTranslationProps;
  translation_deleted: QfTranslationProps;
  tafsir_downloaded: {tafsir_resource_id: number};
  tafsir_deleted: {tafsir_resource_id: number};
  theme_changed: {
    /** `app`: light, dark or system; `reading`: the reader's colours. */
    kind: 'app' | 'reading';
    theme: string;
  };
  default_reciter_changed: {recitation_id: string};
  recitation_practice_started: {
    /** Surah of the page on screen, if any. */
    surah_number?: number;
  };
  recitation_practice_stopped: {
    ranges?: string;
    practice_seconds: number;
    stop_reason: string;
  };
  ayah_identify_started: Record<string, never>;
  ayah_identify_ended: {
    outcome: 'found' | 'not_found' | 'cancelled' | 'error';
    ayah_key?: string;
  };
  adhkar_session_started: {category: string};
  adhkar_session_completed: {
    category: string;
    dhikr_count: number;
    session_seconds: number;
    source: 'app' | 'widget';
  };
  tasbeeh_completed: {
    dhikr_id: string;
    /** The list's category ID; left out when counted outside a list. */
    category?: string;
    count: number;
  };
  dhikr_saved: QfDhikrRef;
  dhikr_unsaved: QfDhikrRef;
  dhikr_copied: QfDhikrRef;

  // --- QuranReflect actions (Tadabbur's names and formats) ---
  post_like_clicked: QfReflectLikeProps;
  post_unlike_clicked: QfReflectLikeProps;
  user_reflection_comment_created: {
    comment_id: string;
    reflection_id: string;
    /** Always false: Bayaan does not reply to comments. */
    is_reply: boolean;
  };
  user_reflection_created: {
    reflection_id: string;
    visibility: 'public';
    origin: 'composer';
    /** The verse, in Tadabbur's form: `2:255`. */
    ranges: string;
    length_chars: number;
    surface: QfReflectSurface;
  };
  user_reflection_edit_clicked: {
    reflection_id: string;
    origin: 'composer';
    surface: QfReflectEditSurface;
  };
  user_reflection_updated: {
    reflection_id: string;
    /** `private`: only the members of a QuranReflect group see it. */
    visibility: 'public' | 'private';
    /** In Tadabbur's form: `2:255`, `2:255-2:257`, comma-separated. */
    ranges?: string;
    surface: QfReflectEditSurface;
  };
  /** A post's comments opened (Tadabbur: a comment's replies opened). */
  reflection_replies_expanded: {
    reflection_id: string;
    /** The post's comment count. */
    reply_count: number;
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
   * wired: sent today (the QF event may fire at a different moment than
   * the PostHog one; see the dictionary). proposed: named, not sent yet.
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
  playback_seeked: {qf: ['audio_seeked'], status: 'wired'},
  meaningful_listen: {qf: [], status: 'not_mapped'},
  rate_changed: {qf: ['audio_speed_changed'], status: 'wired'},
  queue_modified: {qf: ['audio_queue_modified'], status: 'wired'},
  mushaf_page_opened: {qf: ['mushaf_page_changed'], status: 'wired'},
  mushaf_page_read: {qf: [], status: 'not_mapped'},
  mushaf_session_ended: {qf: ['mushaf_closed'], status: 'wired'},
  adhkar_session_started: {qf: ['adhkar_session_started'], status: 'wired'},
  adhkar_session_completed: {
    qf: ['adhkar_session_completed'],
    status: 'wired',
  },
  tasbeeh_completed: {qf: ['tasbeeh_completed'], status: 'wired'},
  reciter_selected: {qf: ['reciter_selected'], status: 'wired'},
  rewayah_changed: {qf: ['rewayah_changed'], status: 'wired'},
  download_started: {qf: ['audio_download_started'], status: 'wired'},
  download_completed: {qf: ['audio_download_completed'], status: 'wired'},
  content_update_applied: {qf: [], status: 'not_mapped'},
  content_withdrawn: {qf: [], status: 'not_mapped'},
  content_update_failed: {qf: [], status: 'not_mapped'},
  // @ai: the data team does not need ambient sound (build list)
  ambient_toggled: {qf: [], status: 'not_mapped'},
  favorite_toggled: {
    qf: ['recitation_loved', 'recitation_unloved'],
    status: 'wired',
  },
  playlist_modified: {
    qf: ['playlist_created', 'playlist_item_added', 'playlist_item_removed'],
    status: 'wired',
  },
  share_created: {
    qf: ['share_clicked', 'share', 'share_dismissed'],
    status: 'wired',
  },
  search_performed: {qf: ['search_query'], status: 'wired'},
  translation_viewed: {qf: ['translation_selected'], status: 'wired'},
  recitation_tracking_started: {
    qf: ['recitation_practice_started'],
    status: 'wired',
  },
  recitation_tracking_locked: {qf: [], status: 'not_mapped'},
  recitation_tracking_stopped: {
    qf: ['recitation_practice_stopped'],
    status: 'wired',
  },
  recitation_model_downloaded: {qf: [], status: 'not_mapped'},
  recitation_tracking_error: {qf: [], status: 'not_mapped'},
  recitation_identify_started: {
    qf: ['ayah_identify_started'],
    status: 'wired',
  },
  recitation_identify_ended: {qf: ['ayah_identify_ended'], status: 'wired'},
  app_opened: {qf: [], status: 'not_mapped'},
  app_backgrounded: {qf: [], status: 'not_mapped'},
};
