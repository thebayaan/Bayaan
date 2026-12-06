// @ai-generated
/**
 * Shared bundled-database delivery primitives (services/sqlite/bundledDb.ts):
 * content-addressed naming, stale-copy selection (including sidecars), pre-import
 * sweeps, partial-file cleanup on error, and MD5 torn-copy re-import.
 */
import {
  contentAddressedDbName,
  dbBaseName,
  openBundledDatabase,
  selectStaleDbFiles,
  sweepStaleDbCopies,
} from '../bundledDb';

interface FakeFileState {
  ready: boolean;
  md5: string;
}

jest.mock('expo-sqlite', () => {
  const files = new Map<string, FakeFileState>();
  const log: string[] = [];
  let importThrows: Error | null = null;
  return {
    __fake: {
      files,
      log,
      setImportThrows(err: Error | null) {
        importThrows = err;
      },
    },
    defaultDatabaseDirectory: '/data/app/SQLite',
    async openDatabaseAsync(name: string) {
      log.push(`open:${name}`);
      if (!files.has(name)) files.set(name, {ready: false, md5: 'empty'});
      return {
        async getFirstAsync() {
          return files.get(name)?.ready ? {ok: 1} : null;
        },
        async closeAsync() {
          log.push(`close:${name}`);
        },
      };
    },
    async importDatabaseFromAssetAsync(name: string) {
      log.push(`import:${name}`);
      if (importThrows) {
        // Simulate a partial file left before ENOSPC.
        files.set(name, {ready: false, md5: 'partial'});
        throw importThrows;
      }
      if (!files.has(name)) {
        files.set(name, {ready: true, md5: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'});
      }
    },
    async deleteDatabaseAsync(name: string) {
      log.push(`delete:${name}`);
      if (!files.delete(name)) throw new Error(`missing ${name}`);
    },
  };
});

jest.mock('expo-file-system/legacy', () => ({
  documentDirectory: 'file:///data/app/',
  readDirectoryAsync: jest.fn(async () => {
    const {__fake} = jest.requireMock('expo-sqlite') as {
      __fake: {files: Map<string, FakeFileState>};
    };
    return [...__fake.files.keys()];
  }),
  getInfoAsync: jest.fn(async (uri: string) => {
    const {__fake} = jest.requireMock('expo-sqlite') as {
      __fake: {files: Map<string, FakeFileState>};
    };
    const name = decodeURIComponent(uri.split('/').pop() ?? '');
    const file = __fake.files.get(name);
    return file ? {exists: true, md5: file.md5} : {exists: false};
  }),
}));

const fake = (
  jest.requireMock('expo-sqlite') as {
    __fake: {
      files: Map<string, FakeFileState>;
      log: string[];
      setImportThrows: (err: Error | null) => void;
    };
  }
).__fake;

beforeEach(() => {
  fake.files.clear();
  fake.log.length = 0;
  fake.setImportThrows(null);
});

describe('bundledDb naming and stale-file selection', () => {
  it('derives content-addressed names and rejects invalid sha256', () => {
    expect(dbBaseName('irab.db')).toBe('irab');
    expect(contentAddressedDbName('irab.db', 'ABCDEF0123456789')).toBe(
      'irab.abcdef01.db',
    );
    expect(() => contentAddressedDbName('irab.db', 'bad')).toThrow(/Invalid/);
  });

  it('selects stale copies and sidecars while keeping current and unrelated DBs', () => {
    const current = new Map([
      ['irab', 'irab.11223344.db'],
      ['irab-v1', ''],
      ['irab-v2', ''],
    ]);
    expect(
      selectStaleDbFiles(
        [
          'irab.11223344.db',
          'irab.11223344.db-wal',
          'irab.deadbeef.db',
          'irab.deadbeef.db-shm',
          'irab.db',
          'irab-v1.db',
          'irab-v1.db-journal',
          'irab-v2.db',
          'wbw-en.db',
        ],
        current,
      ),
    ).toEqual([
      'irab.deadbeef.db',
      'irab.deadbeef.db-shm',
      'irab.db',
      'irab-v1.db',
      'irab-v1.db-journal',
      'irab-v2.db',
    ]);
  });
});

describe('openBundledDatabase', () => {
  const NAME = 'irab.11223344.db';
  const GOOD_MD5 = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
  const isReady = async (db: {
    getFirstAsync: (sql: string) => Promise<unknown>;
  }) => (await db.getFirstAsync('SELECT 1')) !== null;

  it('re-imports an existing copy whose MD5 does not match the bundled asset', async () => {
    const warn = jest
      .spyOn(console, 'warn')
      .mockImplementation(() => undefined);
    fake.files.set(NAME, {
      ready: true,
      md5: 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
    });
    try {
      await openBundledDatabase({
        name: NAME,
        assetId: 1,
        assetLabel: 'irab-v2.db',
        isReady,
        expectedMd5: GOOD_MD5,
        verifiedCopies: new Set(),
      });
      expect(fake.files.get(NAME)?.md5).toBe(GOOD_MD5);
      expect(fake.log).toContain(`import:${NAME}`);
    } finally {
      warn.mockRestore();
    }
  });

  it('cleans up partial files if import fails with ENOSPC', async () => {
    const warn = jest
      .spyOn(console, 'warn')
      .mockImplementation(() => undefined);
    fake.setImportThrows(new Error('ENOSPC: no space left on device'));
    try {
      await expect(
        openBundledDatabase({
          name: NAME,
          assetId: 1,
          assetLabel: 'irab-v2.db',
          isReady,
        }),
      ).rejects.toThrow('ENOSPC');
      expect(fake.files.has(NAME)).toBe(false);
    } finally {
      warn.mockRestore();
    }
  });

  it('sweeps stale copies via sweepStaleDbCopies', async () => {
    fake.files.set('irab-v1.db', {ready: true, md5: 'old'});
    fake.files.set('irab.deadbeef.db', {ready: true, md5: 'old2'});
    fake.files.set(NAME, {ready: true, md5: GOOD_MD5});
    await sweepStaleDbCopies({
      currentNameByBase: new Map([
        ['irab', NAME],
        ['irab-v1', ''],
      ]),
      keep: new Set([NAME]),
      explicitLegacyNames: ['irab-v1.db'],
    });
    expect([...fake.files.keys()]).toEqual([NAME]);
  });
});
