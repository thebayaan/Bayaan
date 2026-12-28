// @ai-start
import {Alert} from 'react-native';
import {RECITATION_DOWNLOAD_MB} from '@/constants/recitation';
import i18n from '@/i18n';
import {formatNumber} from '@/i18n/format';
import {recitationModelNeedsDownload} from '../engineHost';
// @ai-end
import type {EngineMessage} from '../recitationEngine';
import {
  PRACTICE_IDLE,
  usePracticeStore,
  type PracticeErrorCode,
  type PracticeState,
} from '@/store/practiceStore';
import {recitationLogDatabase} from '../RecitationLogDatabase';
import {
  activeSessionPurpose,
  startSession,
  stopSession,
  type SessionErrorStage,
  type SessionFinish,
  type SessionHandlers,
  type SessionUpdate,
} from '../sessionRunner';
import {finishTake, startTake, takeEvent, type TakeBuilder} from '../take';
import {judgePractice} from './judge';
import type {PracticeTarget} from './types';

// Short targeted takes: retry an ayah after a memorisation take, answer a
// quiz question, drill a look-alike pair. Correction targets check a
// passage; tracking targets only place what was recited. Every practice
// take is logged, so revision planning counts it.

/** Nothing placed for this long ends the take as "nothing". */
export const PRACTICE_TIMEOUT_MS = 25_000;
/** No practice take runs longer than this. */
export const PRACTICE_MAX_MS = 3 * 60 * 1000;
// @ai-start
/** After the last expected word is reached, let it be said out. */
export const COMPLETE_GRACE_MS = 3_000;
/** Once placed, this long with no newly followed word ends the take. */
export const SILENCE_MS = 10_000;
// @ai-end

const START_ERRORS: Record<SessionErrorStage, PracticeErrorCode> = {
  permission: 'permission',
  download: 'download',
  model_load: 'other',
  mic: 'other',
  engine: 'other',
};

interface PracticeRun {
  target: PracticeTarget;
  builder: TakeBuilder | null;
  dismissed: ReadonlySet<string>;
  placed: boolean;
  // @ai-start
  /** The last word followed, and whether an interruption holds the take. */
  word: string | null;
  paused: boolean;
  /** Waits for something to be placed, then for the next word. */
  // @ai-end
  timeout: ReturnType<typeof setTimeout> | null;
  cap: ReturnType<typeof setTimeout> | null;
  grace: ReturnType<typeof setTimeout> | null;
}

/** The run whose updates own the store; null once the reader stopped it. */
let current: PracticeRun | null = null;

function setState(patch: Partial<PracticeState>): void {
  usePracticeStore.setState(patch);
}

function clearTimers(run: PracticeRun): void {
  for (const timer of [run.timeout, run.cap, run.grace]) {
    if (timer) clearTimeout(timer);
  }
  run.timeout = null;
  run.cap = null;
  run.grace = null;
}

function stopIfOurs(run: PracticeRun, reason: 'not_found' | 'completed') {
  if (current === run && activeSessionPurpose() === 'practice') {
    void stopSession(reason);
  }
}

function armTimeout(run: PracticeRun): void {
  if (run.timeout) clearTimeout(run.timeout);
  run.timeout = setTimeout(
    () => stopIfOurs(run, 'not_found'),
    run.target.timeoutMs ?? PRACTICE_TIMEOUT_MS,
  );
}

// @ai-start
function armSilence(run: PracticeRun): void {
  if (run.timeout) clearTimeout(run.timeout);
  run.timeout = null;
  if (run.paused) return;
  run.timeout = setTimeout(() => stopIfOurs(run, 'completed'), SILENCE_MS);
  // @ai-end
}

/** The ayah that ends the target: the passage's last, or any accepted one. */
function endsTarget(
  target: PracticeTarget,
  ayah: {surah: number; ayah: number},
) {
  if (target.accept)
    return target.accept.includes(`${ayah.surah}:${ayah.ayah}`);
  const passage = target.expected;
  if (!passage) return false;
  return (
    ayah.surah === passage.surah &&
    ayah.ayah === (passage.ayahEnd ?? passage.ayah)
  );
}

function handlersFor(run: PracticeRun): SessionHandlers {
  const owns = () => current === run;

  function onUpdate(update: SessionUpdate): void {
    switch (update.status) {
      case 'listening':
        run.builder = startTake({
          id: Date.now().toString(36) + Math.random().toString(36).slice(2),
          purpose: 'practice',
          startedAt: Date.now(),
          hidden: true,
          expected: run.target.expected,
        });
        armTimeout(run);
        run.cap = setTimeout(
          () => stopIfOurs(run, 'completed'),
          PRACTICE_MAX_MS,
        );
        break;
      case 'paused':
        run.paused = true; // @ai
        if (run.timeout) clearTimeout(run.timeout);
        run.timeout = null;
        break;
      case 'resumed':
        // @ai-start
        run.paused = false;
        if (run.placed) armSilence(run);
        else armTimeout(run);
        // @ai-end
        break;
      case 'off':
        clearTimers(run);
        break;
      default:
        break;
    }
    if (!owns()) return;
    switch (update.status) {
      case 'downloading':
        setState({status: 'downloading', downloadProgress: update.progress});
        return;
      case 'loading':
        setState({status: 'loading'});
        return;
      case 'listening':
      case 'resumed':
        setState({status: 'listening'});
        return;
      case 'paused':
        setState({status: 'paused'});
        return;
      case 'error':
        setState({
          ...PRACTICE_IDLE,
          target: run.target,
          status: 'error',
          error: {code: START_ERRORS[update.stage], detail: update.detail},
        });
        return;
      default:
        return;
    }
  }

  function onEvent(msg: EngineMessage): void {
    if (run.builder) run.builder = takeEvent(run.builder, msg, Date.now());
    // @ai-start
    if (msg.type !== 'word_progress' && msg.type !== 'verse_match') return;
    const first = !run.placed;
    run.placed = true;
    // A verse_match comes with half its words still to be said, so the take
    // ends on the last word itself, or once no new word is followed.
    if (msg.type === 'word_progress') {
      const word = `${msg.surah}:${msg.ayah}:${msg.word_index}`;
      if (word !== run.word) {
        run.word = word;
        armSilence(run);
      }
      // A one-word ayah is at its last word from its first sound, which may
      // be a long one, so only the silence ends it.
      if (
        !run.grace &&
        msg.total_words > 1 &&
        msg.word_index >= msg.total_words - 1 &&
        endsTarget(run.target, msg)
      ) {
        run.grace = setTimeout(
          () => stopIfOurs(run, 'completed'),
          COMPLETE_GRACE_MS,
        );
      }
    } else if (first) {
      armSilence(run);
      // @ai-end
    }
    if (owns()) setState({current: {surah: msg.surah, ayah: msg.ayah}}); // @ai
  }

  function onFinish({messages, reason, listened}: SessionFinish): void {
    clearTimers(run);
    const builder = run.builder;
    run.builder = null;
    if (!listened || !builder) {
      if (owns()) setState({...PRACTICE_IDLE, target: run.target});
      return;
    }
    const record = finishTake(builder, messages, reason, Date.now());
    recitationLogDatabase.recordTake(record).catch(error => {
      console.warn('[recitation] could not save the practice take', error);
    });
    if (!owns()) return;
    setState({
      status: 'done',
      // @ai-start
      verdict: {
        ...judgePractice(run.target, record, run.dismissed),
        stopReason: reason,
        // @ai-end
      },
    });
  }

  return {onUpdate, onEvent, onFinish};
}

// @ai-start
/**
 * Practice checks a passage, which only the v0 follower can (Tilawa v5 has no
 * correction mode), so a reader without that model is asked before it downloads.
 */
function confirmDownload(): Promise<boolean> {
  return new Promise(resolve => {
    Alert.alert(
      i18n.t('sheets:practice.download.title'),
      i18n.t('sheets:practice.download.body', {
        size: formatNumber(RECITATION_DOWNLOAD_MB),
      }),
      [
        {
          text: i18n.t('common:actions.cancel'),
          style: 'cancel',
          onPress: () => resolve(false),
        },
        {
          text: i18n.t('common:actions.download'),
          onPress: () => resolve(true),
        },
      ],
      {cancelable: true, onDismiss: () => resolve(false)},
    );
  });
}

/**
 * Listens for `target`, downloading and loading the model first if needed.
 * Resolves false when the reader turned the download down.
 */
export async function startPractice(target: PracticeTarget): Promise<boolean> {
  // @ai-end
  const run: PracticeRun = {
    target,
    builder: null,
    dismissed: new Set(),
    placed: false,
    // @ai-start
    word: null,
    paused: false,
    // @ai-end
    timeout: null,
    cap: null,
    grace: null,
  };
  current = run;
  setState({...PRACTICE_IDLE, status: 'loading', target});
  recitationLogDatabase
    .dismissedKeys()
    .then(keys => {
      run.dismissed = keys;
    })
    .catch(error => {
      console.warn('[recitation] could not read dismissed flags', error);
    });
  // @ai-start
  // A check that fails goes on: starting the session reports what is wrong.
  const needsDownload = await recitationModelNeedsDownload('v0').catch(
    () => false,
  );
  if (current !== run) return true;
  if (needsDownload) {
    const agreed = await confirmDownload();
    if (current !== run) return true;
    if (!agreed) {
      current = null;
      setState({...PRACTICE_IDLE, target});
      return false;
      // @ai-end
    }
  }
  const correction = target.mode === 'correction';
  await startSession(
    {
      purpose: 'practice',
      hint: target.expected
        ? {surah: target.expected.surah, ayah: target.expected.ayah}
        : null,
      mode: target.mode,
      expected: correction ? target.expected : null,
      structural: correction,
    },
    handlersFor(run),
  );
  // @ai-start
  return true;
}

/** "Stop listening": ends the take now and judges what was heard. */
export async function finishPractice(): Promise<void> {
  if (activeSessionPurpose() !== 'practice') return stopPractice();
  await stopSession('user');
  // @ai-end
}

/** Stops listening and clears the result. Safe to call when idle. */
export async function stopPractice(): Promise<void> {
  const run = current;
  current = null;
  if (run) clearTimers(run);
  if (activeSessionPurpose() === 'practice') await stopSession('user');
  if (current === null) setState(PRACTICE_IDLE);
}
