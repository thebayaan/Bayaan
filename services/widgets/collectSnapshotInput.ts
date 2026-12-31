// services/widgets/collectSnapshotInput.ts
import {usePlayerStore} from '@/services/player/store/playerStore';
import {useRecentlyPlayedStore} from '@/services/player/store/recentlyPlayedStore';
import {useReciterStore} from '@/store/reciterStore';
import {useThemeStore} from '@/store/themeStore';
import {mushafSessionStore} from '@/services/mushaf/MushafSessionStore';
import {digitalKhattDataService} from '@/services/mushaf/DigitalKhattDataService';
import {mushafVerseMapService} from '@/services/mushaf/MushafVerseMapService';
import type {PageEdition} from '@/services/mushaf/mushafLineLayout'; // @ai
import {getServedPageEdition} from '@/hooks/useServedPageEdition'; // @ai
import {getSurahOfTheDay} from '@/utils/quranPages';
import {hasArtwork, localDayKey} from 'bayaan-widgets';
import {useAdhkarStore} from '@/store/adhkarStore';
import {useAdhkarSessionStore} from '@/store/adhkarSessionStore'; // @ai
import type {WidgetAdhkarPlayback} from 'bayaan-widgets'; // @ai
import {
  buildTasbeehEntries,
  countsOfToday, // @ai
  TASBEEH_ADHKAR,
} from './buildCatalog';
import {
  artworkFileName,
  surahArtworkFileName,
  SnapshotInput,
} from './buildSnapshot';
import {isWidgetEnabled} from './enabledWidgets';

const OPENING_WORDS = 6;

// @ai-start
function openingTextForPage(page: number, edition: PageEdition): string {
  // Before the data loads, the line the last snapshot published for the page
  // of the edition. After, the served text, whose pages are the served
  // edition's only.
  if (!digitalKhattDataService.initialized)
    return mushafSessionStore.getLastOpeningText(page, edition);
  if (edition !== getServedPageEdition()) return '';
  // @ai-end
  const firstKey = mushafVerseMapService.getOrderedVerseKeysForPage(page)[0];
  if (!firstKey) return '';
  return digitalKhattDataService
    .getVerseText(firstKey)
    .split(' ')
    .slice(0, OPENING_WORDS)
    .join(' ');
}

// @ai-start
// Lets the Adhkar widgets show pause while their list plays.
function adhkarPlayback(): WidgetAdhkarPlayback | null {
  const session = useAdhkarSessionStore.getState().session;
  const dhikrId = session?.items[session.index]?.dhikrId;
  if (!session || !dhikrId) return null;
  return {
    superId: session.listId,
    dhikrId,
    isPlaying: session.status !== 'paused',
  };
}
// @ai-end

// @ai-start
function surahIdForPage(page: number, edition: PageEdition): number | null {
  // The surah the reader named on the last-read page, as "Continue reading"
  // does. The page map alone names the last surah to start on the page,
  // which is another one on the pages that start two or three. The store
  // names it only for the edition the page was read in.
  if (page === mushafSessionStore.getLastReadPage()) {
    const named = mushafSessionStore.getLastReadSurahId(edition);
    if (named) return named;
  }
  // The served map numbers the served edition's pages only.
  if (
    !digitalKhattDataService.initialized ||
    edition !== getServedPageEdition()
  ) {
    return null;
  }
  // @ai-end
  return digitalKhattDataService.getPageToSurah()[page] ?? null;
}

// @ai-start
// The page edition the Continue Reading card shows the last-read page in.
// Which edition the reader serves is settled once the Mushaf data loads (the
// settings hydrate after launch). Until then it is the edition of the page
// the kept opening line was shown on, so a cold start shows the card the
// widget already shows, line included, and the load changes nothing unless
// the font or the page changed since. With no line kept, the page is shown as
// it was read.
function shownEditionOf(
  lastReadPage: number | null,
  lastReadEdition: PageEdition,
): PageEdition {
  if (digitalKhattDataService.initialized) return getServedPageEdition();
  // With no page there is nothing to show, and the store is not asked.
  if (lastReadPage === null) return lastReadEdition;
  return mushafSessionStore.getLastOpeningEdition() ?? lastReadEdition;
}
// @ai-end

export function collectSnapshotInput(now: Date): SnapshotInput {
  const player = usePlayerStore.getState();
  const reciter = useReciterStore.getState().defaultReciter;
  const adhkar = useAdhkarStore.getState(); // @ai
  // @ai-start
  const lastReadPage = mushafSessionStore.getLastReadPage();
  // With no page there is nothing to convert, and the store is not asked.
  const lastReadEdition: PageEdition =
    lastReadPage === null ? 'madani' : mushafSessionStore.getLastReadEdition();
  // @ai-end
  return {
    now: now.getTime(),
    theme: useThemeStore.getState().themeMode,
    queueTracks: player.queue.tracks,
    currentIndex: player.queue.currentIndex,
    isPlaying: player.playback.state === 'playing',
    positionSec: player.playback.position,
    durationSec: player.playback.duration,
    rate: player.playback.rate,
    recentTracks: useRecentlyPlayedStore.getState().recentTracks,
    defaultReciter: reciter.id === '' ? null : reciter,
    // @ai-start
    lastReadPage,
    lastReadEdition,
    shownEdition: shownEditionOf(lastReadPage, lastReadEdition),
    // @ai-end
    openingTextForPage,
    surahIdForPage,
    tasbeeh: isWidgetEnabled('Tasbeeh')
      ? buildTasbeehEntries(
          TASBEEH_ADHKAR,
          // @ai-start
          // The store's day is a Date#toDateString, like the database's.
          countsOfToday(
            adhkar.dhikrCounts,
            adhkar.dhikrCountsDay,
            now.toDateString(),
          ),
          // @ai-end
          localDayKey(now),
        )
      : {},
    artworkFileFor: id => {
      const file = artworkFileName(id);
      return hasArtwork(file) ? file : null;
    },
    surahArtworkFileFor: id => {
      const file = surahArtworkFileName(id);
      return hasArtwork(file) ? file : null;
    },
    surahOfTheDayId: getSurahOfTheDay(now).id,
    adhkar: adhkarPlayback(), // @ai
  };
}
