// @ai-generated
import {AppState} from 'react-native';
import {router} from 'expo-router';
import {showSheet} from '@/components/sheets/sheetControl';
import {
  endWhichAyahActivities,
  type WhichAyahActivityState,
} from 'bayaan-widgets';
import {SURAHS} from '@/data/surahData';
import {getSurahDisplayName} from '@/i18n/format';
import {quranIndex} from '@/services/hifz/quranIndex';
import {digitalKhattDataService} from '@/services/mushaf/DigitalKhattDataService';
import {previewOf} from '@/services/widgets/live-activity/planRecitationActivity';
import {
  useAyahIdentifyStore,
  type AyahIdentifyState,
  type IdentifiedAyah,
} from '@/store/ayahIdentifyStore';
import {
  useQuickIdentifyStore,
  type QuickIdentifyCard,
} from '@/store/quickIdentifyStore';
import {recitationModelNeedsDownload} from '../engineHost';
import {micPermissionGranted} from '../micStream';
import {RECITATION_AVAILABLE} from '../recitationAvailability';
import {startAyahIdentify, stopAyahIdentify} from './AyahIdentifyService';

// "Which ayah?" from outside the app, the way a song-recognition app works.
//
// In the app (Siri, the bayaan://which-ayah link, the control where it
// cannot listen in the background): a card at the top while it listens, the
// ayah as soon as it is placed, then straight to that ayah in the Mushaf,
// flashed. The card stays a moment after the Mushaf opens, then goes.
//
// Without opening the app (`background`, the iOS 18 control): the control's
// intent has put up the Which Ayah? Live Activity and woken the app in the
// background. Listening runs here, and the Live Activity names the ayah;
// tapping it opens the ayah in the Mushaf. If the reader opens the app while
// it listens, it goes on as in the app.

/** How long the found card shows before the Mushaf opens. */
export const FOUND_HOLD_MS = 900;
/** How long the card stays once the Mushaf has opened. */
export const FOUND_LINGER_MS = 2500;
/** How long a found ayah stays on the Lock Screen. */
export const FOUND_ACTIVITY_MS = 10 * 60 * 1000;
/** How long "couldn't place it" or "open Bayaan" stays on the Lock Screen. */
export const FAILED_ACTIVITY_MS = 60 * 1000;
/** The control's intent waits at most this long for listening to start. */
export const BACKGROUND_START_WAIT_MS = 14_000;

/** The card for a state of Which ayah?, or null while nothing changed. */
export function cardFor(state: AyahIdentifyState): QuickIdentifyCard | null {
  switch (state.status) {
    case 'idle':
      return null;
    case 'downloading':
      return {phase: 'listening', downloading: state.downloadProgress};
    case 'loading':
    case 'listening':
    case 'paused':
      return {phase: 'listening', downloading: null};
    case 'found':
      return state.match
        ? {phase: 'found', ayah: state.match, twins: state.twins.length}
        : null;
    case 'notFound':
    case 'stopped':
      return {phase: 'failed', reason: state.status};
    case 'error':
      return {phase: 'failed', reason: state.error?.code ?? 'other'};
  }
}

const EMPTY_ACTIVITY: WhichAyahActivityState = {
  phase: 'listening',
  surahName: '',
  surah: 0,
  ayah: 0,
  preview: '',
  twins: 0,
};

/** The Live Activity state for an ayah found. */
export function foundActivity(
  ayah: IdentifiedAyah,
  twins: number,
  surahName: string,
  verseText: string | null,
): WhichAyahActivityState {
  return {
    phase: 'found',
    surahName,
    surah: ayah.surah,
    ayah: ayah.ayah,
    preview: previewOf(verseText),
    twins,
  };
}

function endActivity(
  phase: 'notFound' | 'openApp' | null,
  dismissIn = FAILED_ACTIVITY_MS,
): void {
  void endWhichAyahActivities(
    phase ? {...EMPTY_ACTIVITY, phase} : undefined,
    phase ? Date.now() + dismissIn : undefined,
  ).catch(() => undefined);
}

interface QuickRun {
  unsubscribe: () => void;
  timers: ReturnType<typeof setTimeout>[];
  opened: boolean;
  /** The control's Live Activity is up for this run. */
  activity: boolean;
  /** Resolves the control's wait once listening began, or could not. */
  settle: () => void;
}

let run: QuickRun | null = null;

function end(next: QuickIdentifyCard = {phase: 'off'}): void {
  const r = run;
  run = null;
  if (r) {
    r.unsubscribe();
    r.timers.forEach(clearTimeout);
    r.settle();
  }
  useQuickIdentifyStore.setState(next, true);
}

function openInMushaf(ayah: IdentifiedAyah): void {
  const page = quranIndex().pageOf(ayah.surah, ayah.ayah);
  router.push({
    pathname: '/mushaf',
    params: {
      surah: String(ayah.surah),
      ayah: String(ayah.ayah),
      ...(page ? {page: String(page)} : {}),
    },
  });
}

const appIsActive = () => AppState.currentState === 'active';

function onIdentify(state: AyahIdentifyState): void {
  const r = run;
  if (!r || r.opened) return;
  const card = cardFor(state);
  if (!card) return;
  if (card.phase === 'listening' && state.status !== 'loading') r.settle();
  useQuickIdentifyStore.setState(card, true);
  if (card.phase === 'failed') {
    r.settle();
    // Keep the in-app card (with Try again); stop following the identify
    // store. Out of the app, the Live Activity says it instead.
    r.unsubscribe();
    if (r.activity) {
      r.activity = false;
      endActivity('notFound');
      if (!appIsActive()) {
        end();
        // No card is left to read the result: a failed identify left in the
        // store would make every later "Which ayah?" return without listening.
        void stopAyahIdentify();
      }
    }
    return;
  }
  if (card.phase !== 'found') return;
  r.settle();
  r.opened = true;
  if (r.activity && !appIsActive()) {
    // Out of the app: the Live Activity names the ayah; a tap opens it.
    const surah = SURAHS[card.ayah.surah - 1];
    void endWhichAyahActivities(
      foundActivity(
        card.ayah,
        card.twins,
        surah ? getSurahDisplayName(surah) : String(card.ayah.surah),
        digitalKhattDataService.tryGetVerseText(
          `${card.ayah.surah}:${card.ayah.ayah}`,
          'hafs',
        ),
      ),
      Date.now() + FOUND_ACTIVITY_MS,
    ).catch(() => undefined);
    void stopAyahIdentify();
    end();
    return;
  }
  if (r.activity) {
    r.activity = false;
    endActivity(null);
  }
  r.timers.push(
    setTimeout(() => {
      void stopAyahIdentify();
      openInMushaf(card.ayah);
      r.timers.push(
        setTimeout(() => {
          if (run === r) end();
        }, FOUND_LINGER_MS),
      );
    }, FOUND_HOLD_MS),
  );
}

/**
 * Starts a quick "Which ayah?". The first time (the model is not on the
 * phone yet) it opens the sheet instead, which asks before downloading.
 *
 * `background`: the control's intent woke the app without opening it and
 * put up the Live Activity. Nothing can ask anything from there, so when
 * the model or the mic permission is missing, the Live Activity says to
 * open Bayaan. Resolves once listening has begun or could not (the intent
 * waits for that), at most BACKGROUND_START_WAIT_MS.
 * @returns whether anything was started
 */
export async function startQuickIdentify(
  options: {background?: boolean} = {},
): Promise<boolean> {
  const background = options.background === true;
  if (!RECITATION_AVAILABLE) {
    if (background) endActivity('openApp');
    return false;
  }
  if (run) {
    // Already listening in the app: this run shows its result there.
    if (background) endActivity(null);
    return false;
  }
  if (useAyahIdentifyStore.getState().status !== 'idle') {
    if (background) endActivity(null);
    return false;
  }
  if (await recitationModelNeedsDownload()) {
    if (background) endActivity('openApp');
    else void showSheet('which-ayah');
    return !background;
  }
  if (background && !(await micPermissionGranted())) {
    endActivity('openApp');
    return false;
  }
  let settle: () => void = () => undefined;
  const settled = new Promise<void>(resolve => {
    settle = resolve;
  });
  const r: QuickRun = {
    unsubscribe: () => undefined,
    timers: [],
    opened: false,
    activity: background,
    settle,
  };
  run = r;
  useQuickIdentifyStore.setState({phase: 'listening', downloading: null}, true);
  r.unsubscribe = useAyahIdentifyStore.subscribe(onIdentify);
  void startAyahIdentify({background});
  if (background) {
    await Promise.race([
      settled,
      new Promise<void>(resolve =>
        setTimeout(resolve, BACKGROUND_START_WAIT_MS),
      ),
    ]);
  }
  return true;
}

/** Closes the card and stops listening. */
export function cancelQuickIdentify(): void {
  if (run?.activity) endActivity(null);
  end();
  void stopAyahIdentify();
}

/** Listens again from a failed card. */
export async function retryQuickIdentify(): Promise<void> {
  end();
  await stopAyahIdentify();
  await startQuickIdentify();
}

/** For tests. */
export function resetQuickIdentifyForTests(): void {
  end();
}
