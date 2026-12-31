import {SheetDefinition, registerSheet} from 'react-native-actions-sheet';
import {Surah} from '@/data/surahData';
import type {RewayatStyle} from '@/types/reciter';
import type {Dhikr} from '@/types/adhkar';
import type {UploadedRecitation} from '@/types/uploads';
import type {AvailableReciter} from '@/store/mushafPlayerStore'; // @ai

// Import sheet components
import {SurahOptionsSheet} from './SurahOptionsSheet';
import {RewayatInfoSheet} from './RewayatInfoSheet';
import {FavoriteRecitersSheet} from './FavoriteRecitersSheet';
import {SelectReciterSheet} from './SelectReciterSheet';
import {SelectPlaylistSheet} from './SelectPlaylistSheet';
import {CreatePlaylistSheet} from './CreatePlaylistSheet';
import {PlaylistContextSheet} from './PlaylistContextSheet';
import {PlayerOptionsSheet} from './PlayerOptionsSheet';
import {PlaybackSpeedSheet} from './PlaybackSpeedSheet';
import {SleepTimerSheet} from './SleepTimerSheet';
import {MushafLayoutSheet} from './MushafLayoutSheet';
import {AdhkarLayoutSheet} from './AdhkarLayoutSheet';
import {AdhkarCopyOptionsSheet} from './AdhkarCopyOptionsSheet';
import {OrganizeRecitationSheet} from './OrganizeRecitationSheet';
import {DownloadOptionsSheet} from './DownloadOptionsSheet';
import {UploadOptionsSheet} from './UploadOptionsSheet';
import {AddToCollectionSheet} from './AddToCollectionSheet';
import {AmbientSoundsSheet} from './AmbientSoundsSheet';
import {CollectionOptionsSheet} from './CollectionOptionsSheet';
import {VerseActionsSheet} from './VerseActionsSheet';
import {registerNativeSheet} from './sheetControl'; // @ai
import {VerseNoteSheet} from './VerseNoteSheet';
import {MushafPlayerOptionsSheet} from './MushafPlayerOptionsSheet';
import {MushafReciterPickerSheet} from './MushafReciterPickerSheet'; // @ai
import {MushafRepeatOptionsSheet} from './MushafRepeatOptionsSheet';
import {FollowAlongSheet} from './FollowAlongSheet';
import {RecitationIntroSheet} from './RecitationIntroSheet';
import {WhichAyahSheet} from './WhichAyahSheet';
import {RecitationSummarySheet} from './RecitationSummarySheet';
import {RecitationPracticeSheet} from './RecitationPracticeSheet';
import {RecitationMistakeSheet} from './RecitationMistakeSheet';
import type {WordMark} from '@/services/recitation/wordMarks';
import type {PracticeTarget} from '@/services/recitation/practice/types';
import type {RecitationSummary} from '@/store/recitationTrackingStore';
import {HomeCardOptionsSheet} from './HomeCardOptionsSheet';
import {AdhkarSessionOptionsSheet} from './AdhkarSessionOptionsSheet';
import {ReciterFiltersSheet} from './ReciterFiltersSheet'; // @ai
// @ai-start
import {ViewMenuSheet} from './ViewMenuSheet';
import type {ViewMenuPayload} from './ViewMenuSheet';
// @ai-end
import type {FilterOptions} from '@/components/browse/FilterModal'; // @ai
import {installRewayahFallbackNotice} from './rewayahFallbackNotice'; // @ai
import type {SurahOptionsPayload} from './options/surahOptions'; // @ai
import type {PlayerOptionsPayload} from './options/playerOptions'; // @ai
import type {DownloadOptionsPayload} from './options/downloadOptions'; // @ai
import type {CollectionOptionsPayload} from './options/collectionOptions'; // @ai
import type {UploadOptionsPayload} from './options/uploadOptions'; // @ai
import type {PlaylistOptionsPayload} from './options/playlistOptions'; // @ai
import type {HomeCardOptionsPayload} from './options/homeCardOptions'; // @ai

// Register all sheets
registerSheet('surah-options', SurahOptionsSheet);
registerSheet('rewayat-info', RewayatInfoSheet);
registerSheet('favorite-reciters', FavoriteRecitersSheet);
registerSheet('select-reciter', SelectReciterSheet);
registerSheet('select-playlist', SelectPlaylistSheet);
registerSheet('create-playlist', CreatePlaylistSheet);
registerSheet('playlist-context', PlaylistContextSheet);
registerSheet('player-options', PlayerOptionsSheet);
registerSheet('playback-speed', PlaybackSpeedSheet);
registerSheet('sleep-timer', SleepTimerSheet);
registerSheet('mushaf-layout', MushafLayoutSheet);
registerSheet('adhkar-layout', AdhkarLayoutSheet);
registerSheet('adhkar-copy-options', AdhkarCopyOptionsSheet);
registerSheet('organize-recitation', OrganizeRecitationSheet);
registerSheet('download-options', DownloadOptionsSheet);
registerSheet('upload-options', UploadOptionsSheet);
registerSheet('add-to-collection', AddToCollectionSheet);
registerSheet('ambient-sounds', AmbientSoundsSheet);
registerSheet('collection-options', CollectionOptionsSheet);
registerSheet('view-menu', ViewMenuSheet); // @ai
registerSheet('reciter-filters', ReciterFiltersSheet); // @ai
registerSheet('verse-actions', VerseActionsSheet);
// @ai-start
// Copy, share, highlight and similar verses live inside 'verse-actions'.
// Their old standalone sheets were removed: nothing opened them, and the
// copy sheet copied caller-supplied text with no rewayah.
// @ai-end
registerSheet('verse-note', VerseNoteSheet);
registerSheet('mushaf-player-options', MushafPlayerOptionsSheet);
registerSheet('mushaf-reciter-picker', MushafReciterPickerSheet); // @ai
registerSheet('mushaf-repeat-options', MushafRepeatOptionsSheet);
registerSheet('follow-along', FollowAlongSheet);
registerSheet('recitation-intro', RecitationIntroSheet);
registerSheet('which-ayah', WhichAyahSheet);
registerSheet('recitation-summary', RecitationSummarySheet);
registerSheet('recitation-practice', RecitationPracticeSheet);
registerSheet('recitation-mistake', RecitationMistakeSheet);
// @ai-start
// The word sheet ('word-detail') was retired: a word long-press opens
// 'verse-actions' on Word Study at that word.
// @ai-end

// @ai-start
// Presented as native sheets on iPhone (showSheet); every sheet is listed.
registerNativeSheet('verse-actions', VerseActionsSheet, {detents: 'fit'});
registerNativeSheet('mushaf-layout', MushafLayoutSheet);
// Playback settings is a form that needs the room; it opens full height.
registerNativeSheet('mushaf-player-options', MushafPlayerOptionsSheet, {
  detents: ['large'],
});
registerNativeSheet('mushaf-repeat-options', MushafRepeatOptionsSheet, {
  detents: 'fit',
});
registerNativeSheet('mushaf-reciter-picker', MushafReciterPickerSheet);
registerNativeSheet('follow-along', FollowAlongSheet);
registerNativeSheet('ambient-sounds', AmbientSoundsSheet, {
  detents: 'fit',
});
// Menus size to their content.
registerNativeSheet('surah-options', SurahOptionsSheet, {detents: 'fit'});
registerNativeSheet('home-card-options', HomeCardOptionsSheet, {
  detents: 'fit',
});
registerNativeSheet('download-options', DownloadOptionsSheet, {
  detents: 'fit',
});
registerNativeSheet('upload-options', UploadOptionsSheet, {detents: 'fit'});
registerNativeSheet('add-to-collection', AddToCollectionSheet, {
  detents: 'fit',
});
registerNativeSheet('select-playlist', SelectPlaylistSheet, {detents: 'fit'});
// Forms: sized to their content, full height while the keyboard is up.
registerNativeSheet('create-playlist', CreatePlaylistSheet, {detents: 'fit'});
registerNativeSheet('favorite-reciters', FavoriteRecitersSheet, {
  detents: ['large'],
});
registerNativeSheet('select-reciter', SelectReciterSheet, {detents: 'fit'});
registerNativeSheet('collection-options', CollectionOptionsSheet, {
  detents: 'fit',
});
registerNativeSheet('view-menu', ViewMenuSheet, {detents: 'fit'});
registerNativeSheet('playlist-context', PlaylistContextSheet, {detents: 'fit'});
registerNativeSheet('player-options', PlayerOptionsSheet, {detents: 'fit'});
registerNativeSheet('rewayat-info', RewayatInfoSheet);
registerNativeSheet('adhkar-layout', AdhkarLayoutSheet);
registerNativeSheet('adhkar-copy-options', AdhkarCopyOptionsSheet, {
  detents: 'fit',
});
registerNativeSheet('adhkar-session-options', AdhkarSessionOptionsSheet, {
  detents: 'fit',
});
registerNativeSheet('playback-speed', PlaybackSpeedSheet, {detents: 'fit'});
registerNativeSheet('sleep-timer', SleepTimerSheet, {detents: 'fit'});
registerNativeSheet('verse-note', VerseNoteSheet, {detents: 'fit'});
registerNativeSheet('organize-recitation', OrganizeRecitationSheet, {
  detents: ['large'],
});
// Browse › Reciters filters: a form with many chips, full height.
registerNativeSheet('reciter-filters', ReciterFiltersSheet, {
  detents: ['large'],
});
// Recitation tracking: short prompts and results, sized to their content.
registerNativeSheet('recitation-intro', RecitationIntroSheet, {detents: 'fit'});
registerNativeSheet('which-ayah', WhichAyahSheet, {
  detents: 'fit',
  opaque: true, // @ai: not see-through over the Search tab's search bar
});
registerNativeSheet('recitation-summary', RecitationSummarySheet, {
  detents: 'fit',
});
registerNativeSheet('recitation-practice', RecitationPracticeSheet, {
  detents: 'fit',
});
registerNativeSheet('recitation-mistake', RecitationMistakeSheet, {
  detents: 'fit',
});
// @ai-end
registerSheet('home-card-options', HomeCardOptionsSheet);
registerSheet('adhkar-session-options', AdhkarSessionOptionsSheet);

// @ai-start
// App-wide notice when the saved rewayah fails to load at startup and Hafs
// is shown instead (the root layout imports this file before startup runs).
installRewayahFallbackNotice();
// @ai-end

// Type definitions for payloads
declare module 'react-native-actions-sheet' {
  interface Sheets {
    // @ai-start
    'reciter-filters': SheetDefinition<{
      payload: {initialFilters: FilterOptions};
      returnValue: FilterOptions | undefined;
    }>;
    // @ai-end
    'surah-options': SheetDefinition<{
      payload: SurahOptionsPayload; // @ai
    }>;
    'rewayat-info': SheetDefinition<{
      payload: {
        rewayat: RewayatStyle[];
        selectedId?: string;
      };
      returnValue: string | undefined;
    }>;
    'favorite-reciters': SheetDefinition;
    'select-reciter': SheetDefinition<{
      payload: {
        surahId: string;
        source?: 'search' | 'home';
      };
    }>;
    'select-playlist': SheetDefinition<{
      payload: {
        surah: Surah;
        reciterId: string;
        rewayatId?: string;
        userRecitationId?: string;
      };
    }>;
    'playlist-context': SheetDefinition<{
      payload: PlaylistOptionsPayload; // @ai
    }>;
    'create-playlist': SheetDefinition<{
      payload: {
        existingColors?: string[];
        isEditMode?: boolean;
        initialName?: string;
        initialColor?: string;
      };
      returnValue:
        | {
            name: string;
            color: string;
          }
        | undefined;
    }>;
    'player-options': SheetDefinition<{
      payload: PlayerOptionsPayload; // @ai
    }>;
    'playback-speed': SheetDefinition<{
      payload: {
        currentSpeed: number;
        onSpeedChange: (speed: number) => void;
      };
    }>;
    'sleep-timer': SheetDefinition<{
      payload: {
        sleepTimer: number;
        remainingTime: number | null;
        onTimerChange: (minutes: number) => void;
        onTurnOffTimer: () => void;
      };
    }>;
    'mushaf-layout': SheetDefinition<{
      payload?: {
        context?: 'mushaf' | 'player';
      };
    }>;
    'adhkar-layout': SheetDefinition;
    'adhkar-copy-options': SheetDefinition<{
      payload: {
        dhikr: Dhikr;
      };
    }>;
    'organize-recitation': SheetDefinition<{
      payload: {
        recitation: UploadedRecitation;
        prefillReciterId?: string;
      };
    }>;
    'download-options': SheetDefinition<{
      payload: DownloadOptionsPayload; // @ai
    }>;
    'upload-options': SheetDefinition<{
      payload: UploadOptionsPayload; // @ai
    }>;
    'add-to-collection': SheetDefinition;
    'ambient-sounds': SheetDefinition;
    'collection-options': SheetDefinition<{
      payload: CollectionOptionsPayload; // @ai
    }>;
    // @ai-start
    'view-menu': SheetDefinition<{
      payload: ViewMenuPayload;
    }>;
    // @ai-end
    'verse-actions': SheetDefinition<{
      payload: {
        // @ai-start
        // Verse fields (verse-units contract 4.1). verseKey / surahNumber /
        // ayahNumber / verseKeys keep their HAFS meaning: the Hafs verse
        // holding the first selected verse's first word, and every Hafs
        // verse the selection reads. A producer showing a rewayah also sends
        // `unitKeys` (with `rewayah`): the selected verses in that rewayah's
        // own numbering. Without it the sheet selects the rewayah verses
        // holding the Hafs verses. For Hafs, unitKeys are the Hafs keys.
        // @ai-end
        verseKey: string;
        surahNumber: number;
        ayahNumber: number;
        verseKeys?: string[];
        unitKeys?: string[]; // @ai
        // @ai-start
        // No Arabic text field: the sheet reads the text from the words DB
        // of `rewayah` itself, so a caller cannot attach one rewayah's text
        // to another rewayah's label.
        // @ai-end
        translation?: string;
        transliteration?: string;
        source?: 'player' | 'mushaf';
        // Override the rewayah used for Arabic text resolution and share
        // disclosure. Defaults to the mushaf's active rewayah.
        // Required with `unitKeys`: their numbering. @ai
        rewayah?: import('@/store/mushafSettingsStore').RewayahId;
        // @ai-start
        /** Open on this screen instead of the action list (Word Study). */
        initialScreen?: 'words';
        /** With initialScreen: the word to open on, as a Hafs verse key and
         *  word-by-word position (the selection's first word when it is not
         *  one of its words). */
        word?: {verseKey: string; position: number};
        /**
         * Word Study only, for words that are no verse of `rewayah`: the
         * unnumbered Fatiha basmala of the Madani and Basri counts (Warsh,
         * Qalun, al-Duri, al-Susi), whose words are Hafs 1:1's. The sheet
         * opens on Word Study at `word` over the words of the Hafs verse(s)
         * verseKey / verseKeys name (captioned "Hafs 1:1", as another
         * rewayah's verse is). It selects no verse, never waits for one
         * and never shows the verse menu, whose actions act on verses; back
         * from Word Study closes the sheet (from root search it returns to
         * Word Study). unitKeys are not read.
         */
        wordStudyOnly?: boolean;
        // @ai-end
      };
    }>;
    'verse-note': SheetDefinition<{
      payload: {
        // @ai-start
        // A saved note (noteId): verseKey / verseKeys are its stored anchors
        // ("S:A" or "S:A:W", Hafs locations) and `rewayah`, when given, is
        // the note's own rewayah (else it is read from the note); the sheet
        // names its verses in that rewayah's numbering. A new note: as
        // 'verse-actions' (Hafs fields, plus `unitKeys` with `rewayah`).
        // @ai-end
        verseKey: string;
        surahNumber: number;
        ayahNumber: number;
        verseKeys?: string[];
        unitKeys?: string[]; // @ai
        noteId?: string;
        rewayah?: import('@/store/mushafSettingsStore').RewayahId;
      };
    }>;
    'mushaf-player-options': SheetDefinition<{
      payload: {
        currentPage: number;
      };
    }>;
    // @ai-start
    'mushaf-reciter-picker': SheetDefinition<{
      payload: {
        selectedRewayatId: string | null;
      };
      returnValue: AvailableReciter | undefined;
    }>;
    // @ai-end
    'mushaf-repeat-options': SheetDefinition<{
      payload: {
        verseKey: string;
        verseKeys?: string[];
        page: number;
        surahNumber: number;
      };
    }>;
    'follow-along': SheetDefinition;
    'recitation-intro': SheetDefinition<{returnValue: boolean}>;
    'which-ayah': SheetDefinition;
    'recitation-summary': SheetDefinition<{
      payload: {summary: RecitationSummary};
    }>;
    'recitation-practice': SheetDefinition<{
      payload: {target: PracticeTarget};
    }>;
    'recitation-mistake': SheetDefinition<{
      payload: {mark: WordMark};
    }>;
    'home-card-options': SheetDefinition<{
      payload: HomeCardOptionsPayload; // @ai
    }>;
    'adhkar-session-options': SheetDefinition<{
      payload: {
        title: string;
        subtitle: string;
      };
    }>;
  }
}

export {};
