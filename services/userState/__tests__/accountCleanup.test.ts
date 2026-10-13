// @ai
// TECH_DEBT #244 (M4) — sign-out removes the account's data from the device.
//
// Before M4, sign-out cleared only the tokens. The next account on the device
// saw the previous account's private notes, sent its queued writes, and got no
// notes restore or v1 restore (the done flags were per device). The notes DB,
// the sync DB and Sentry are mocks; AsyncStorage is the package's jest mock.

import AsyncStorage from '@react-native-async-storage/async-storage';
import type {VerseNote} from '@/types/verse-annotations';

let mockNotes: VerseNote[] = [];

jest.mock('@/services/verse-annotations/VerseAnnotationService', () => ({
  verseAnnotationService: {
    getAllNotes: jest.fn(async () => [...mockNotes]),
    deleteNoteById: jest.fn(async (id: string) => {
      mockNotes = mockNotes.filter(n => n.id !== id);
    }),
    getNotesCountForVerse: jest.fn(
      async (key: string) =>
        mockNotes.filter(
          n => n.verseKey === key || (n.verseKeys ?? []).includes(key),
        ).length,
    ),
  },
}));

const mockClearAccountSyncState = jest.fn(() => Promise.resolve());

jest.mock('../db', () => ({
  clearAccountSyncState: () => mockClearAccountSyncState(),
}));

const mockCaptureException = jest.fn();

jest.mock('@sentry/react-native', () => ({
  captureException: (...args: unknown[]) => mockCaptureException(...args),
}));

// notesSync.ts (for `isPendingPostId`) imports these; the tests do not call QF.
jest.mock('../notes', () => ({}));
jest.mock('@/services/auth/qfOAuth', () => ({isSignedIn: jest.fn()}));

// The real modules pull in the QF SDK and the player stores. Only the keys
// matter here.
jest.mock('../notesRestore', () => ({
  NOTES_RESTORED_AT_KEY: '@qariah:notesRestoredAt',
}));
jest.mock('../v1Restore', () => ({
  V1_RESTORE_FLAG_KEY: '@qariah:v1RestoreDone',
}));

import {useVerseAnnotationsStore} from '@/store/verseAnnotationsStore';
import {
  clearAccountDataOnSignOut,
  isAccountLinkedNote,
} from '../accountCleanup';

function note(id: string, overrides: Partial<VerseNote>): VerseNote {
  return {
    id,
    verseKey: '1:1',
    surahNumber: 1,
    ayahNumber: 1,
    content: id,
    createdAt: 1,
    updatedAt: 1,
    qfNoteId: null,
    qfPostId: null,
    ...overrides,
  };
}

beforeEach(async () => {
  jest.clearAllMocks();
  await AsyncStorage.clear();
  mockNotes = [
    // Account A's data: a synced private note, a pulled reflection, and a
    // synced range note.
    note('qf-private', {verseKey: '2:255', qfNoteId: 'note-1'}),
    note('pulled', {verseKey: '3:7', qfPostId: 'post-9'}),
    note('qf-range', {
      verseKey: '4:1',
      verseKeys: ['4:1', '4:2'],
      qfNoteId: 'note-2',
    }),
    // Device data: a local note on 2:255, and an unfinished publish.
    note('local', {verseKey: '2:255'}),
    note('pending', {verseKey: '5:5', qfPostId: 'pending:pending'}),
  ];
  useVerseAnnotationsStore.setState({
    notedVerseKeys: new Set(['2:255', '3:7', '4:1', '4:2', '5:5']),
  });
});

describe('M4 — sign-out cleanup', () => {
  it('removes the QF-linked notes and keeps the device notes', async () => {
    const result = await clearAccountDataOnSignOut();

    expect(result).toEqual({notesRemoved: 3, failedSteps: []});
    expect(mockNotes.map(n => n.id).sort()).toEqual(['local', 'pending']);
  });

  it('removes a verse marker only when no note is left on the verse', async () => {
    await clearAccountDataOnSignOut();

    const keys = useVerseAnnotationsStore.getState().notedVerseKeys;
    expect([...keys].sort()).toEqual(['2:255', '5:5']);
  });

  it('clears the queued writes and the cached QF state', async () => {
    await clearAccountDataOnSignOut();

    expect(mockClearAccountSyncState).toHaveBeenCalledTimes(1);
  });

  it('removes both restore flags and keeps other keys', async () => {
    await AsyncStorage.multiSet([
      ['@qariah:notesRestoredAt', JSON.stringify({at: 1, count: 3})],
      ['@qariah:v1RestoreDone', '1'],
      ['@qariah:unrelated', 'keep'],
    ]);

    await clearAccountDataOnSignOut();

    expect(await AsyncStorage.getItem('@qariah:notesRestoredAt')).toBeNull();
    expect(await AsyncStorage.getItem('@qariah:v1RestoreDone')).toBeNull();
    expect(await AsyncStorage.getItem('@qariah:unrelated')).toBe('keep');
  });

  it('runs every step and does not throw when one step fails', async () => {
    mockClearAccountSyncState.mockRejectedValueOnce(
      new Error('userState DB not initialized'),
    );
    await AsyncStorage.setItem('@qariah:v1RestoreDone', '1');

    const result = await clearAccountDataOnSignOut();

    expect(result.failedSteps).toEqual(['sync-state']);
    expect(result.notesRemoved).toBe(3);
    expect(await AsyncStorage.getItem('@qariah:v1RestoreDone')).toBeNull();
    expect(mockCaptureException).toHaveBeenCalledTimes(1);
  });
});

describe('isAccountLinkedNote', () => {
  it('links a QF note or a real post, not a pending placeholder', () => {
    expect(isAccountLinkedNote({qfNoteId: 'n', qfPostId: null})).toBe(true);
    expect(isAccountLinkedNote({qfNoteId: null, qfPostId: 'p'})).toBe(true);
    expect(isAccountLinkedNote({qfNoteId: null, qfPostId: 'pending:x'})).toBe(
      false,
    );
    expect(isAccountLinkedNote({qfNoteId: null, qfPostId: null})).toBe(false);
  });
});
