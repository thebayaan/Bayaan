// @ai-generated
/**
 * Device ID, sessions and page numbers of the Partner Tracking Standard
 * (§4.1, §4.3), kept in app storage instead of the web's `_qfa` and
 * `_qfa_s` cookies.
 */

/** Synchronous key-value storage (MMKV in the app, a Map in tests). */
export interface QfKeyValueStorage {
  getString(key: string): string | undefined;
  set(key: string, value: string): void;
  remove(key: string): void;
  getAllKeys(): string[];
}

/** `<random 1..2147483647>.<first-launch Unix seconds>` (acceptance §10). */
export const ANONYMOUS_ID_PATTERN = /^\d{1,10}\.\d{10}$/;
/** A gap of this many seconds or more between two events ends a session. */
export const SESSION_TIMEOUT_SECONDS = 30 * 60;
export const MAX_RANDOM = 2_147_483_647;

const ANONYMOUS_ID_KEY = 'anonymous_id';
const SESSION_KEY = 'session';

export function createAnonymousId(nowMs: number, randomInt: number): string {
  if (!Number.isInteger(randomInt) || randomInt < 1 || randomInt > MAX_RANDOM)
    throw new Error('random part out of range');
  return `${randomInt}.${Math.floor(nowMs / 1000)}`;
}

/**
 * The device's ID, created once on first launch and kept in app storage
 * until opt-out or uninstall. It never changes on sign-in, sign-out or a
 * new session.
 */
export function getOrCreateAnonymousId(
  storage: QfKeyValueStorage,
  nowMs: number,
  randomInt: () => number,
): string {
  const stored = storage.getString(ANONYMOUS_ID_KEY);
  if (stored && ANONYMOUS_ID_PATTERN.test(stored)) return stored;
  const id = createAnonymousId(nowMs, randomInt());
  storage.set(ANONYMOUS_ID_KEY, id);
  return id;
}

export function resetIdentity(
  storage: QfKeyValueStorage,
  nowMs: number,
  randomInt: () => number,
): void {
  storage.remove(SESSION_KEY);
  storage.remove(ANONYMOUS_ID_KEY);
  getOrCreateAnonymousId(storage, nowMs, randomInt);
}

export interface QfSession {
  /** Session start in Unix seconds, as a string (the API's session_id). */
  sessionId: string;
  /** Sessions this device has had, this one included, from 1. */
  sessionNumber: number;
  /** The screen (page) of the session the event belongs to, from 1. */
  pageId: number;
  /** This event started the session. */
  isNew: boolean;
}

interface StoredSession {
  start: number;
  number: number;
  last: number;
  page: number;
}

function readSession(storage: QfKeyValueStorage): StoredSession | null {
  const raw = storage.getString(SESSION_KEY);
  if (!raw) return null;
  const [start, number, last, page] = raw.split('.').map(Number);
  if (
    ![start, number, last, page].every(
      value => Number.isInteger(value) && value >= 0,
    ) ||
    number < 1
  )
    return null;
  return {start, number, last, page: Math.max(1, page)};
}

export function sessionExpired(
  storage: QfKeyValueStorage,
  nowMs: number,
): boolean {
  const stored = readSession(storage);
  return (
    !stored || Math.floor(nowMs / 1000) - stored.last >= SESSION_TIMEOUT_SECONDS
  );
}

function writeSession(storage: QfKeyValueStorage, s: StoredSession): void {
  storage.set(SESSION_KEY, `${s.start}.${s.number}.${s.last}.${s.page}`);
}

/**
 * Called just before each event is created: continues the session, or
 * starts the next one after a gap of 30 minutes or more (time in the
 * background counts), and moves the 30-minute window forward. A new session
 * starts on page 1.
 */
export function touchSession(
  storage: QfKeyValueStorage,
  nowMs: number,
): QfSession {
  const now = Math.floor(nowMs / 1000);
  const stored = readSession(storage);
  let session: StoredSession;
  let isNew = false;
  if (!stored || now - stored.last >= SESSION_TIMEOUT_SECONDS) {
    session = {
      start: now,
      number: (stored?.number ?? 0) + 1,
      last: now,
      page: 1,
    };
    isNew = true;
  } else {
    // A clock set back keeps the session; `last` never moves backwards.
    session = {...stored, last: Math.max(stored.last, now)};
  }
  writeSession(storage, session);
  return {
    sessionId: String(session.start),
    sessionNumber: session.number,
    pageId: session.page,
    isNew,
  };
}

/**
 * A new screen was shown in the current session: its page number. Call
 * after touchSession, and not for the screen that started the session
 * (that one is page 1).
 */
export function startNextPage(storage: QfKeyValueStorage): number {
  const stored = readSession(storage);
  if (!stored) return 1;
  const page = stored.page + 1;
  writeSession(storage, {...stored, page});
  return page;
}

/** The current session's start (session_id), if any. */
export function currentSessionId(storage: QfKeyValueStorage): string | null {
  const stored = readSession(storage);
  return stored ? String(stored.start) : null;
}
