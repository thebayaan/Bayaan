// services/adhkar/playback/sessionReducer.ts
// Pure adhkar playback rules (spec section 3.3). The engine and the screens
// only dispatch events; every decision about what plays lives here.
import {hasAudio} from '@/utils/adhkarAudio';
import {adhkarCopyText} from '@/utils/adhkarText';
import type {Dhikr} from '@/types/adhkar';
import type {
  AdhkarSession,
  SessionEvent,
  SessionItem,
  SessionSource,
} from './types';

const PREVIEW_LENGTH = 60;

/** First index at or after `from` whose item has audio, or -1. */
export function nextPlayableIndex(
  items: readonly SessionItem[],
  from: number,
): number {
  for (let i = Math.max(0, from); i < items.length; i++) {
    if (items[i].playable) return i;
  }
  return -1;
}

export function toSessionItems(list: readonly Dhikr[]): SessionItem[] {
  return list.map(dhikr => ({
    dhikrId: dhikr.id,
    audioFile: dhikr.audioFile,
    playable: hasAudio(dhikr.audioFile),
    preview: adhkarCopyText(dhikr.arabic).slice(0, PREVIEW_LENGTH),
  }));
}

export function currentItem(session: AdhkarSession): SessionItem | null {
  return session.items[session.index] ?? null;
}

function startSession(
  source: SessionSource,
  index: number,
  mode: AdhkarSession['mode'],
  previousToken: number,
  now: number,
  loop = false, // @ai
): AdhkarSession {
  return {
    listId: source.listId,
    listTitle: source.listTitle,
    items: source.items,
    index,
    mode,
    loop, // @ai
    status: 'loading',
    error: false,
    trackToken: previousToken + 1,
    positionSec: 0,
    lastActiveAt: now,
  };
}

function moveTo(
  session: AdhkarSession,
  index: number,
  keepPaused: boolean,
  now: number,
): AdhkarSession {
  const playable = session.items[index]?.playable ?? false;
  return {
    ...session,
    index,
    status: !playable || keepPaused ? 'paused' : 'loading',
    error: false,
    trackToken: session.trackToken + 1,
    positionSec: 0,
    durationSec: undefined, // @ai: the previous clip's length
    lastActiveAt: now,
  };
}

// Play on a row without audio in all mode moves on to the next row that has
// audio, or ends the session when none is left.
function resumedOnSilentRow(
  session: AdhkarSession,
  now: number,
): AdhkarSession | null {
  const next = nextPlayableIndex(session.items, session.index);
  if (next < 0) return null;
  return moveTo(session, next, false, now);
}

function isSilentAllRow(session: AdhkarSession): boolean {
  return (
    session.mode === 'all' && !(session.items[session.index]?.playable ?? false)
  );
}

function toggled(session: AdhkarSession, now: number): AdhkarSession | null {
  if (session.status === 'paused') {
    if (isSilentAllRow(session)) return resumedOnSilentRow(session, now);
    return {...session, status: 'loading', error: false, lastActiveAt: now};
  }
  return {...session, status: 'paused', lastActiveAt: now};
}

export type PlayAllState = 'idle' | 'playing' | 'paused';

/** What a list's Play All button shows: only that list's all-mode session
 * counts, since Play All on a single-mode session starts all mode. */
export function playAllState(
  session: AdhkarSession | null,
  listId: string | undefined,
): PlayAllState {
  if (!session || session.mode !== 'all' || session.listId !== listId)
    return 'idle';
  return session.status === 'paused' ? 'paused' : 'playing';
}

export function reduceSession(
  state: AdhkarSession | null,
  event: SessionEvent,
  now: number,
): AdhkarSession | null {
  const token = state?.trackToken ?? 0;
  switch (event.type) {
    case 'pressCard': {
      const target = event.source.items[event.index];
      if (!target?.playable) return state;
      if (
        state &&
        state.listId === event.source.listId &&
        state.items[state.index]?.dhikrId === target.dhikrId
      ) {
        return toggled(state, now);
      }
      if (
        state &&
        state.mode === 'all' &&
        state.listId === event.source.listId
      ) {
        // The screen's list is the fresh one (Saved can lose rows).
        return moveTo(
          {...state, items: event.source.items},
          event.index,
          false,
          now,
        );
      }
      // @ai-start
      // Repeat armed on the card before it played: the new session loops
      // from its first play. The branches above ignore it (the card already
      // has a session, or the press joins Play All, which never loops).
      return startSession(
        event.source,
        event.index,
        'single',
        token,
        now,
        event.loop === true,
      );
      // @ai-end
    }
    case 'pressPlayAll': {
      if (
        state &&
        state.mode === 'all' &&
        state.listId === event.source.listId
      ) {
        // Pause and Resume in the list header: it never ends the session.
        return toggled(state, now);
      }
      const first = nextPlayableIndex(event.source.items, 0);
      if (first < 0) return state;
      // @ai-start
      return {
        ...startSession(event.source, first, 'all', token, now),
        playAllProgress: {startedAt: now, finishedIds: []},
      };
      // @ai-end
    }
    case 'swipedTo':
    case 'trackSkipped': {
      if (!state || state.mode !== 'all' || state.listId !== event.listId)
        return state;
      const index = state.items.findIndex(i => i.dhikrId === event.dhikrId);
      if (index < 0 || index === state.index) return state;
      const keepPaused = event.type === 'swipedTo' && state.status === 'paused';
      return moveTo(state, index, keepPaused, now);
    }
    case 'trackEnded': {
      if (!state || event.token !== state.trackToken) return state;
      if (state.mode === 'single') return null;
      const next = nextPlayableIndex(state.items, state.index + 1);
      if (next < 0) return null;
      // @ai-start
      const advanced = moveTo(state, next, false, now);
      // A skip or a swipe is not a finish. Replaying a row counts only once.
      const progress = state.playAllProgress;
      const item = currentItem(state);
      if (
        progress &&
        item?.playable &&
        !progress.finishedIds.includes(item.dhikrId)
      ) {
        advanced.playAllProgress = {
          ...progress,
          finishedIds: [...progress.finishedIds, item.dhikrId],
        };
      }
      return advanced;
      // @ai-end
    }
    case 'toggle':
      return state ? toggled(state, now) : state;
    case 'stop':
      return null;
    case 'toggleLoop':
      if (!state || state.mode !== 'single') return state;
      return {...state, loop: !state.loop, lastActiveAt: now};
    case 'playStarted':
      if (
        !state ||
        event.token !== state.trackToken ||
        state.status !== 'loading'
      )
        return state;
      return {...state, status: 'playing', error: false};
    case 'playFailed':
      if (!state || event.token !== state.trackToken) return state;
      return {...state, status: 'paused', error: true};
    case 'playerPaused':
      if (!state || state.status !== 'playing') return state;
      return {...state, status: 'paused', lastActiveAt: now};
    case 'playerResumed':
      if (!state || state.status !== 'paused') return state;
      if (isSilentAllRow(state)) return resumedOnSilentRow(state, now);
      return {...state, status: 'playing', error: false, lastActiveAt: now};
    case 'otherAudioStarted':
      if (!state || state.status === 'paused') return state;
      return {...state, status: 'paused', lastActiveAt: now};
    case 'positionSaved':
      if (!state) return state;
      // @ai-start
      return {
        ...state,
        positionSec: event.positionSec,
        durationSec: event.durationSec ?? state.durationSec,
      };
    // @ai-end
    case 'restored':
      return event.session;
  }
}
