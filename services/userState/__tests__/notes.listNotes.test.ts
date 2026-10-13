// @ai
// TECH_DEBT #244 (Stage-2 review) — `listNotes()` follows the QF cursor.
//
// `GET /auth/v1/notes` is cursor-paginated. One call read only the first
// page, so the notes restore lost every note after it. The request uses the
// QF pagination params `first` + `after` (QF docs, user-related APIs,
// pagination section); `limit` and `cursor` are not valid there. The SDK is a
// mock; no test calls QF.

const mockList = jest.fn();

jest.mock('@/services/auth/sdkClient', () => ({
  getQfSdk: () => ({auth: {v1: {notes: {list: mockList}}}}),
}));

jest.mock('@/services/auth/qfOAuth', () => ({
  refreshAfterUnauthorized: jest.fn(),
}));

import {listNotes} from '../notes';

function page(ids: string[], endCursor: string | null, hasNextPage: boolean) {
  return {
    data: ids.map(id => ({id, body: id, ranges: ['1:1-1:1']})),
    pagination: {endCursor, hasNextPage},
  };
}

beforeEach(() => {
  mockList.mockReset();
});

describe('listNotes — cursor pagination', () => {
  it('sends first, then first + after, while hasNextPage is true', async () => {
    mockList
      .mockResolvedValueOnce(page(['n1', 'n2'], 'c1', true))
      .mockResolvedValueOnce(page(['n3', 'n4'], 'c2', true))
      .mockResolvedValueOnce(page(['n5'], null, false));

    const notes = await listNotes();

    expect(notes.map(n => n.id)).toEqual(['n1', 'n2', 'n3', 'n4', 'n5']);
    expect(mockList.mock.calls.map(c => c[0])).toEqual([
      {first: 20},
      {first: 20, after: 'c1'},
      {first: 20, after: 'c2'},
    ]);
  });

  it('sends only QF pagination params (no limit, no cursor)', async () => {
    mockList
      .mockResolvedValueOnce(page(['n1'], 'c1', true))
      .mockResolvedValueOnce(page(['n2'], null, false));

    await listNotes();

    for (const [query] of mockList.mock.calls) {
      expect(
        Object.keys(query).every(k => k === 'first' || k === 'after'),
      ).toBe(true);
    }
  });

  it('reads one page when the response has no pagination', async () => {
    mockList.mockResolvedValueOnce({data: [{id: 'n1', body: '', ranges: []}]});

    const notes = await listNotes();

    expect(notes).toHaveLength(1);
    expect(mockList).toHaveBeenCalledTimes(1);
  });

  it('stops when a page adds no new note (a cursor that does not move)', async () => {
    mockList
      .mockResolvedValueOnce(page(['n1'], 'c1', true))
      .mockResolvedValue(page(['n1'], 'c2', true));

    const notes = await listNotes();

    expect(notes.map(n => n.id)).toEqual(['n1']);
    expect(mockList).toHaveBeenCalledTimes(2);
  });

  it('stops at the page cap (250 pages x 20 = 5000 notes)', async () => {
    let n = 0;
    mockList.mockImplementation(async () => {
      n += 1;
      return page([`n${n}`], `c${n}`, true);
    });

    const notes = await listNotes();

    expect(mockList).toHaveBeenCalledTimes(250);
    expect(notes).toHaveLength(250);
  });
});
