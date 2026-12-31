// @ai-generated
// Where the reader opens (RFC-023 step 1). The data loads after the splash, so
// the page of a verse is known only when it is ready, and after the rewayah of
// a saved verse is restored. It is worked out once and kept: a rewayah switch
// in the reader later moves no page and flashes no verse again.
import {useEffect, useState} from 'react';
import {useMushafData, type MushafDataState} from '@/hooks/useMushafData';
import {getServedPageEdition} from '@/hooks/useServedPageEdition';
import {digitalKhattDataService} from '@/services/mushaf/DigitalKhattDataService';
import type {PageEdition} from '@/services/mushaf/mushafLineLayout';
import {convertPage, isPage} from '@/services/mushaf/pageEditions';
import {isRewayahId} from '@/services/rewayah/RewayahIdentity';
import {restoreSavedRewayah} from '@/services/verse-annotations/restoreSavedRewayah';
import {hafsKeyOf, parsePageEdition} from '@/utils/pageEditionParams';
import {parseFlashWords} from '@/utils/search/quranHitParams';

/** The /mushaf params that say where it opens (see MushafScreenParams). */
export type MushafOpenParams = {
  surah?: string;
  page?: string;
  ayah?: string;
  anchor?: string;
  rewayah?: string;
  words?: string;
  playerOptions?: string;
  /** The page edition of `page`; none for a Madani page (page-edition
   *  decision 1, stock-layout.md). */
  edition?: string;
};

export type MushafOpenTarget = {
  /** A page of `edition`. */
  page: number;
  /**
   * The page edition served when the target was worked out, which `page`
   * numbers: a link's page of the other edition is converted to it.
   */
  edition: PageEdition;
  /**
   * The verse ('S:A') that converted the link's page, which keeps it exact
   * when the edition served changes before the reader opens (a settings
   * load at launch): none when the page needed no conversion.
   */
  pageAnchor?: string;
  /**
   * The surah asked for, when the page comes from it. A page can hold the end
   * of one surah and the start of another (or three, on Madani 601-604 and
   * IndoPak 607 and 609; four on IndoPak 608), so the page alone cannot name
   * the surah for the header.
   */
  surahId?: number;
  /** The verse to flash: the surah and ayah params. */
  verseKey?: string;
  /** A stored Hafs anchor to flash instead (MushafScreenParams.anchor). */
  anchor?: string;
  /**
   * Digital Khatt slots of `verseKey` to flash with it: the words a Quran
   * search matched (MushafScreenParams.words).
   */
  words?: readonly number[];
  /** The player's Repeat opened the reader: show the player options. */
  playerOptions?: boolean;
};

export type MushafOpenState =
  | {state: 'loading'}
  | {state: 'failed'; retry: () => void}
  | {
      state: 'ready';
      target: MushafOpenTarget;
      /**
       * The data of the open reader. A failed read of the active rewayah
       * drops it mid-session: the reader stays mounted at its own page, and
       * the screen shows the error with its retry, then the load, over it.
       */
      data: MushafDataState;
      retry: () => void;
    };

// Also used for a link to the open reader (hooks/useReaderLinkPage.ts).
export function resolveTarget(params: MushafOpenParams): MushafOpenTarget {
  const {surah, page, ayah, anchor} = params;
  const verseKey = surah && ayah ? `${surah}:${ayah}` : undefined;
  const flash = parseFlashWords(params.words);
  const words = verseKey && flash.length ? flash : undefined;
  const playerOptions = params.playerOptions === '1' ? true : undefined;
  // The page is a page of the link's edition, a Madani page when it names
  // none (page-edition decision 1, stock-layout.md). The reader flashes the
  // verse and opens the player options on the page it shows, so a page of the
  // other edition is converted here: by the link's verse when it names one,
  // else to the page that holds most of its words. A number that is no page of
  // the link's edition (Madani 605-610) goes to the verse, the surah or page 1
  // below.
  const served = getServedPageEdition();
  const p = page ? parseInt(page, 10) : NaN;
  const linkEdition = parsePageEdition(params.edition) ?? 'madani';
  if (isPage(p, linkEdition)) {
    if (linkEdition === served) {
      return {
        page: p,
        edition: served,
        verseKey,
        anchor,
        words,
        ...(playerOptions ? {playerOptions} : {}),
      };
    }
    const converted = convertPage(
      p,
      linkEdition,
      served,
      hafsKeyOf(anchor) ?? hafsKeyOf(verseKey),
    );
    return {
      page: converted.page,
      edition: served,
      pageAnchor: converted.anchor ?? undefined,
      verseKey,
      anchor,
      words,
      ...(playerOptions ? {playerOptions} : {}),
    };
  }
  const dk = digitalKhattDataService;
  const s = surah ? parseInt(surah, 10) : NaN;
  const surahStart = dk.getSurahStartPages()[s];
  const surahId = !page && surahStart ? s : undefined;
  // A verse with no page: the page of the verse, in the restored rewayah. A
  // search hit opens the page of its first matched word, which is the verse's
  // page unless the verse runs onto the next one.
  const key = surah && ayah ? `${s}:${parseInt(ayah, 10)}` : undefined;
  const wordPage =
    key && words ? dk.getPageForWord(key, Math.min(...words)) : 0;
  const versePage = key ? dk.getPageForVerse(key) : 0;
  return {
    // The data service's pages: the edition served.
    page: wordPage || versePage || surahStart || 1,
    edition: served,
    surahId,
    verseKey,
    anchor,
    words,
    ...(playerOptions ? {playerOptions} : {}),
  };
}

export function useMushafOpenTarget(params: MushafOpenParams): MushafOpenState {
  const data = useMushafData();
  // A saved verse brings its rewayah: restore it before the page is looked up,
  // so no page of another rewayah shows meanwhile.
  const savedRewayah = isRewayahId(params.rewayah) ? params.rewayah : undefined;
  const [restored, setRestored] = useState(!savedRewayah);
  useEffect(() => {
    if (restored || data.state !== 'ready') return;
    let cancelled = false;
    restoreSavedRewayah(savedRewayah).finally(() => {
      if (!cancelled) setRestored(true);
    });
    return () => {
      cancelled = true;
    };
  }, [restored, data.state, savedRewayah]);

  // Worked out in the first render that can, then kept.
  const [target, setTarget] = useState<MushafOpenTarget | null>(null);
  if (!target && restored && data.state === 'ready') {
    setTarget(resolveTarget(params));
  }

  // Failed only while there is no target: once the reader opened, it stays.
  if (target) {
    return {state: 'ready', target, data: data.state, retry: data.retry};
  }
  if (data.state === 'failed') return {state: 'failed', retry: data.retry};
  return {state: 'loading'};
}
