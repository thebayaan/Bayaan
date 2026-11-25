// @ai
// TECH_DEBT #255 — `listNotes()` reads ONE page of QF notes.
//
// `GET /auth/v1/notes` is cursor-paginated (`limit` + `cursor`, as QF's own
// client types them in quran.com-frontend-next `GetAllNotesQueryParams`). The
// cursor loop was never proven against the live API, and a truncated listing
// made the restore list again at each launch. Owner decision 2026-11-25: show
// 50 notes or fewer. So the listing sends one request with `{limit: 50}` and
// never a cursor. The SDK is a mock; no test calls QF.

const mockList = jest.fn();

jest.mock('@/services/auth/sdkClient', () => ({
  getQfSdk: () => ({auth: {v1: {notes: {list: mockList}}}}),
}));

jest.mock('@/services/auth/qfOAuth', () => ({
  refreshAfterUnauthorized: jest.fn(),
}));

jest.mock('@sentry/react-native', () => ({captureMessage: jest.fn()}));

import {NOTES_PAGE_LIMIT, listNotes, listNotesPage} from '../notes';

function ids(n: number, prefix = 'n'): string[] {
  return Array.from({length: n}, (_, i) => `${prefix}${i + 1}`);
}

function page(
  noteIds: string[],
  endCursor: string | null,
  hasNextPage: boolean,
) {
  return {
    data: noteIds.map(id => ({id, body: id, ranges: ['1:1-1:1']})),
    pagination: {endCursor, hasNextPage},
  };
}

beforeEach(() => {
  mockList.mockReset();
});

describe('listNotes — one page', () => {
  it('uses a page size of 50, the largest value QF documents', () => {
    expect(NOTES_PAGE_LIMIT).toBe(50);
  });

  it('sends one request with limit only, and no cursor', async () => {
    mockList.mockResolvedValue(page(['n1', 'n2'], 'c1', true));

    const notes = await listNotes();

    expect(notes.map(n => n.id)).toEqual(['n1', 'n2']);
    expect(mockList).toHaveBeenCalledTimes(1);
    expect(mockList.mock.calls[0][0]).toEqual({limit: 50});
  });

  it('does not follow the cursor when QF says more pages exist', async () => {
    mockList.mockResolvedValue(page(ids(50), 'c1', true));

    const notes = await listNotes();

    expect(notes).toHaveLength(50);
    expect(mockList).toHaveBeenCalledTimes(1);
  });

  it('reads one page when the response has no pagination', async () => {
    mockList.mockResolvedValueOnce({data: [{id: 'n1', body: '', ranges: []}]});

    const notes = await listNotes();

    expect(notes).toHaveLength(1);
    expect(mockList).toHaveBeenCalledTimes(1);
  });

  it('keeps the limit when a response holds more than 50 notes', async () => {
    mockList.mockResolvedValue(page(ids(60), null, false));

    const listing = await listNotesPage();

    expect(listing.notes).toHaveLength(50);
    expect(listing.notes[49].id).toBe('n50');
    expect(listing.hasMore).toBe(true);
  });
});

describe('listNotesPage — hasMore', () => {
  // A fresh module per test, so its once-per-process Sentry latch is unset.
  function fresh(): {
    listPage: typeof listNotesPage;
    captureMessage: jest.Mock;
  } {
    jest.resetModules();
    return {
      listPage: require('../notes').listNotesPage,
      captureMessage: require('@sentry/react-native').captureMessage,
    };
  }

  it('is false when the page has no next page, and reports nothing', async () => {
    const {listPage, captureMessage} = fresh();
    mockList.mockResolvedValue(page(['n1', 'n2'], null, false));

    const listing = await listPage();

    expect(listing.hasMore).toBe(false);
    expect(listing.notes.map(n => n.id)).toEqual(['n1', 'n2']);
    expect(captureMessage).not.toHaveBeenCalled();
  });

  it('is true when QF says more pages exist, and reports to Sentry once', async () => {
    const {listPage, captureMessage} = fresh();
    mockList.mockResolvedValue(page(ids(50), 'c1', true));

    const first = await listPage();
    const second = await listPage();

    expect(first.hasMore).toBe(true);
    expect(second.hasMore).toBe(true);
    expect(captureMessage).toHaveBeenCalledTimes(1);
    expect(captureMessage).toHaveBeenCalledWith(
      'qf-notes-list-more-than-one-page',
      expect.objectContaining({
        level: 'info',
        fingerprint: ['qf-notes-list-more-than-one-page'],
      }),
    );
  });
});
