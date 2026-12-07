// @ai-generated
import {router} from 'expo-router';
import {SheetManager} from 'react-native-actions-sheet';
import {quranIndex} from '@/services/hifz/quranIndex';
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
import {RECITATION_AVAILABLE} from '../recitationAvailability';
import {startAyahIdentify, stopAyahIdentify} from './AyahIdentifyService';

// "Which ayah?" from outside the app, the way a song-recognition app works:
// a card at the top while it listens, the ayah as soon as it is placed, then
// straight to that ayah in the Mushaf, flashed. The card stays a moment
// after the Mushaf opens, then goes. Recognition runs in the app itself, so
// the control and Siri open the app first.

/** How long the found card shows before the Mushaf opens. */
export const FOUND_HOLD_MS = 900;
/** How long the card stays once the Mushaf has opened. */
export const FOUND_LINGER_MS = 2500;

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

interface QuickRun {
  unsubscribe: () => void;
  timers: ReturnType<typeof setTimeout>[];
  opened: boolean;
}

let run: QuickRun | null = null;

function end(next: QuickIdentifyCard = {phase: 'off'}): void {
  const r = run;
  run = null;
  if (r) {
    r.unsubscribe();
    r.timers.forEach(clearTimeout);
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

function onIdentify(state: AyahIdentifyState): void {
  const r = run;
  if (!r || r.opened) return;
  const card = cardFor(state);
  if (!card) return;
  useQuickIdentifyStore.setState(card, true);
  if (card.phase === 'failed') {
    // Keep the card (with Try again); stop following the identify store.
    r.unsubscribe();
    return;
  }
  if (card.phase !== 'found') return;
  r.opened = true;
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
 * @returns whether anything was started
 */
export async function startQuickIdentify(): Promise<boolean> {
  if (!RECITATION_AVAILABLE) return false;
  if (run) return false;
  if (useAyahIdentifyStore.getState().status !== 'idle') return false;
  if (await recitationModelNeedsDownload()) {
    void SheetManager.show('which-ayah');
    return true;
  }
  const r: QuickRun = {unsubscribe: () => undefined, timers: [], opened: false};
  run = r;
  useQuickIdentifyStore.setState({phase: 'listening', downloading: null}, true);
  r.unsubscribe = useAyahIdentifyStore.subscribe(onIdentify);
  void startAyahIdentify();
  return true;
}

/** Closes the card and stops listening. */
export function cancelQuickIdentify(): void {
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
