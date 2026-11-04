// @ai Qariah (A10s plan F1) — the paged words read never drops a word: it
// reads every page in rowid order, and it fails (so the copy is re-imported)
// when a page has no rowid or when it read fewer rows than the table has.
import {readWordRows, WORDS_PAGE_ROWS} from '../DigitalKhattDataService';

interface Row {
  rid?: number;
  id: number;
  text: string;
  location: string;
}

function fakeDb(
  rows: Row[],
  options: {count?: number; dropRid?: boolean} = {},
): {getAllAsync: jest.Mock; getFirstAsync: jest.Mock} {
  return {
    getAllAsync: jest.fn(async (sql: string, params: unknown[] = []) => {
      const after = Number(params[0] ?? 0);
      const limit = Number(/LIMIT (\d+)/.exec(sql)?.[1] ?? rows.length);
      return rows
        .filter(row => (row.rid ?? 0) > after)
        .slice(0, limit)
        .map(row => (options.dropRid ? {...row, rid: undefined} : row));
    }),
    getFirstAsync: jest.fn(async () => ({n: options.count ?? rows.length})),
  };
}

const makeRows = (n: number): Row[] =>
  Array.from({length: n}, (_, i) => ({
    rid: i + 1,
    id: 1000 + i,
    text: `w${i}`,
    location: `1:1:${i + 1}`,
  }));

type Db = Parameters<typeof readWordRows>[0];

describe('readWordRows', () => {
  it('reads every row in rowid order, one page at a time', async () => {
    const rows = makeRows(WORDS_PAGE_ROWS * 2 + 5);
    const db = fakeDb(rows);
    const read = await readWordRows(db as unknown as Db);
    expect(read.map(row => row.id)).toEqual(rows.map(row => row.id));
    expect(db.getAllAsync).toHaveBeenCalledTimes(3);
  });

  it('fails when a full page has no rowid', async () => {
    const db = fakeDb(makeRows(WORDS_PAGE_ROWS + 1), {dropRid: true});
    await expect(readWordRows(db as unknown as Db)).rejects.toThrow(
      'words page has no rowid',
    );
  });

  it('fails when it read fewer rows than the table has', async () => {
    const db = fakeDb(makeRows(10), {count: 11});
    await expect(readWordRows(db as unknown as Db)).rejects.toThrow(
      'words read 10 of 11 rows',
    );
  });
});
