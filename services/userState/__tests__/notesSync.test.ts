// @ai
// TECH_DEBT #244 (H3) — delete and edit of a reflection from the posts pull.
//
// A row from the posts pull has a real `qfPostId` but no `qfNoteId` (the QF
// post has no link back to its note). Before H3, a delete returned early on
// the null `qfNoteId`, so the public post stayed on QF and came back on the
// next pull. An edit pushed the row as a new note and post, so QF showed two
// public posts. The QF calls and the local DB are mocks.

import type {VerseNote} from '@/types/verse-annotations';

const mockCalls: string[] = [];

const mockPatchNoteQfIds = jest.fn(
  (id: string, ids: {qfNoteId?: string | null; qfPostId?: string | null}) => {
    mockCalls.push(`patch ${id} ${JSON.stringify(ids)}`);
    return Promise.resolve();
  },
);

jest.mock('@/services/verse-annotations/VerseAnnotationService', () => ({
  verseAnnotationService: {
    patchNoteQfIds: (
      id: string,
      ids: {qfNoteId?: string | null; qfPostId?: string | null},
    ) => mockPatchNoteQfIds(id, ids),
  },
}));

const mockUnpublishNote = jest.fn((postId: string) => {
  mockCalls.push(`unpublish ${postId}`);
  return Promise.resolve();
});
const mockDeleteNote = jest.fn((noteId: string) => {
  mockCalls.push(`deleteNote ${noteId}`);
  return Promise.resolve();
});
const mockCreateNote = jest.fn((input: {body: string}) => {
  mockCalls.push(`createNote ${input.body}`);
  return Promise.resolve({id: 'new-note', body: input.body, ranges: []});
});
const mockPublishNote = jest.fn((noteId: string) => {
  mockCalls.push(`publish ${noteId}`);
  return Promise.resolve('new-post');
});

jest.mock('../notes', () => ({
  verseKeyToRange: (k: string) => `${k}-${k}`,
  verseKeysToRange: (keys: string[]) => `${keys[0]}-${keys[keys.length - 1]}`,
  unpublishNote: (postId: string) => mockUnpublishNote(postId),
  deleteNote: (noteId: string) => mockDeleteNote(noteId),
  createNote: (input: {body: string}) => mockCreateNote(input),
  publishNote: (noteId: string) => mockPublishNote(noteId),
}));

jest.mock('@/services/auth/qfOAuth', () => ({
  isSignedIn: () => Promise.resolve(true),
}));

import {pushEditOfUnlinkedNoteToQf, syncDeleteToQf} from '../notesSync';

function note(overrides: Partial<VerseNote>): VerseNote {
  return {
    id: 'local-1',
    verseKey: '2:255',
    surahNumber: 2,
    ayahNumber: 255,
    content: 'Original reflection',
    createdAt: 1,
    updatedAt: 1,
    qfNoteId: null,
    qfPostId: null,
    ...overrides,
  };
}

const pulledReflection = note({qfPostId: 'post-42'});

beforeEach(() => {
  mockCalls.length = 0;
  jest.clearAllMocks();
});

describe('H3 — delete of a pulled reflection', () => {
  it('deletes the public post by the id from the pull', async () => {
    await syncDeleteToQf(pulledReflection);

    expect(mockCalls).toEqual(['unpublish post-42']);
  });

  it('still deletes a synced note through its QF note id', async () => {
    await syncDeleteToQf(note({qfNoteId: 'note-7', qfPostId: 'post-7'}));

    expect(mockCalls).toEqual(['deleteNote note-7']);
  });

  it('sends nothing for a pending placeholder or a local-only note', async () => {
    await syncDeleteToQf(note({qfPostId: 'pending:local-1'}));
    await syncDeleteToQf(note({}));

    expect(mockCalls).toEqual([]);
  });
});

describe('H3 — edit of a pulled reflection', () => {
  it('replaces the public post: delete first, then one new post', async () => {
    const edited = {...pulledReflection, content: 'Edited reflection'};

    await pushEditOfUnlinkedNoteToQf(pulledReflection, edited, {
      publish: true,
    });

    expect(mockCalls[0]).toBe('unpublish post-42');
    expect(mockCreateNote).toHaveBeenCalledTimes(1);
    expect(mockPublishNote).toHaveBeenCalledTimes(1);
    expect(mockPatchNoteQfIds).toHaveBeenLastCalledWith('local-1', {
      qfNoteId: 'new-note',
      qfPostId: 'new-post',
    });
  });

  it('sends nothing when the text and the publish state did not change', async () => {
    const edited = {...pulledReflection, content: '  Original reflection '};

    await pushEditOfUnlinkedNoteToQf(pulledReflection, edited, {
      publish: true,
    });

    expect(mockCalls).toEqual([]);
  });

  it('unpublishes: deletes the post and keeps a private QF note', async () => {
    await pushEditOfUnlinkedNoteToQf(pulledReflection, pulledReflection, {
      publish: false,
    });

    expect(mockCalls[0]).toBe('unpublish post-42');
    expect(mockCreateNote).toHaveBeenCalledTimes(1);
    expect(mockPublishNote).not.toHaveBeenCalled();
    expect(mockPatchNoteQfIds).toHaveBeenLastCalledWith('local-1', {
      qfNoteId: 'new-note',
      qfPostId: null,
    });
  });

  it('pushes nothing when the delete of the old post fails', async () => {
    mockUnpublishNote.mockRejectedValueOnce(
      new Error('503 Service Unavailable'),
    );
    const edited = {...pulledReflection, content: 'Edited reflection'};

    await expect(
      pushEditOfUnlinkedNoteToQf(pulledReflection, edited, {publish: true}),
    ).rejects.toThrow('503');

    expect(mockCreateNote).not.toHaveBeenCalled();
    expect(mockPatchNoteQfIds).not.toHaveBeenCalled();
  });

  it('still pushes a note made before sign-in, as before', async () => {
    const local = note({content: 'Made offline'});

    await pushEditOfUnlinkedNoteToQf(local, local, {publish: false});

    expect(mockUnpublishNote).not.toHaveBeenCalled();
    expect(mockCalls).toContain('createNote Made offline');
  });
});
