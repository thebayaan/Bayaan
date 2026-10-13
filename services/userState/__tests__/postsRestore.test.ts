// @ai
// TECH_DEBT #244 (H3 + M4) — the posts pull.
//
// - It waits for the account check (M4), so a different account's data is
//   gone before this account's posts arrive.
// - It first deletes again the old posts whose delete failed (H3), and it
//   never brings a queued post back as a reflection.
// The account check, the QF SDK, the notes DB and the pending-delete helpers
// are mocks.

const mockEnsureAccountVerified = jest.fn();

jest.mock('../accountCleanup', () => ({
  ensureAccountVerified: () => mockEnsureAccountVerified(),
}));

const mockRetryPendingPostDeletes = jest.fn((_hash: string) =>
  Promise.resolve(),
);
let mockPendingIds: string[] = [];

jest.mock('../notesSync', () => ({
  retryPendingPostDeletes: (hash: string) => mockRetryPendingPostDeletes(hash),
  getPendingPostDeleteIds: () => Promise.resolve([...mockPendingIds]),
}));

const mockMyPosts = jest.fn();

jest.mock('@/services/auth/sdkClient', () => ({
  getQfSdk: () => ({
    quranReflect: {
      v1: {raw: {postsControllerGetLoggedinUserPosts: mockMyPosts}},
    },
  }),
}));

jest.mock('@/services/auth/qfOAuth', () => ({
  isSignedIn: () => Promise.resolve(true),
  refreshAfterUnauthorized: jest.fn(),
}));

const mockAddNote = jest.fn(async (verseKey: string) => ({
  id: `local-${verseKey}`,
  verseKey,
}));

jest.mock('@/services/verse-annotations/VerseAnnotationService', () => ({
  verseAnnotationService: {
    getAllNotes: jest.fn(async () => []),
    addNote: (verseKey: string) => mockAddNote(verseKey),
    patchNoteQfIds: jest.fn(async () => undefined),
  },
}));

import {syncQfPostsToLocal} from '../postsRestore';

function post(id: string, verse: number) {
  return {id, body: `body ${id}`, references: [{chapterId: 2, from: verse}]};
}

beforeEach(() => {
  jest.clearAllMocks();
  mockPendingIds = [];
  mockEnsureAccountVerified.mockResolvedValue({
    kind: 'ok',
    accountHash: 'hash-a',
    change: 'same',
  });
  mockMyPosts.mockResolvedValue({
    data: [post('post-42', 255), post('post-7', 1)],
    pages: 1,
  });
});

describe('posts pull', () => {
  it('retries the pending deletes before it reads the posts', async () => {
    await syncQfPostsToLocal();

    expect(mockRetryPendingPostDeletes).toHaveBeenCalledWith('hash-a');
    expect(
      mockRetryPendingPostDeletes.mock.invocationCallOrder[0],
    ).toBeLessThan(mockMyPosts.mock.invocationCallOrder[0]);
  });

  it('does not bring a queued post back as a reflection', async () => {
    mockPendingIds = ['post-42'];

    const result = await syncQfPostsToLocal();

    expect(result).toEqual({
      kind: 'ok',
      matched: 0,
      created: 1,
      alreadyLinked: 0,
    });
    expect(mockAddNote).toHaveBeenCalledTimes(1);
    expect(mockAddNote).toHaveBeenCalledWith('2:1');
  });

  it('pulls nothing while the account check fails', async () => {
    mockEnsureAccountVerified.mockResolvedValue({
      kind: 'error',
      stage: 'userinfo',
      detail: 'network',
    });

    const result = await syncQfPostsToLocal();

    expect(result).toMatchObject({kind: 'error'});
    expect(mockMyPosts).not.toHaveBeenCalled();
  });
});
