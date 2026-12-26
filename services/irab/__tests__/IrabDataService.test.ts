/**
 * IrabDataService delivery: uses the shared content-addressed importer
 * (services/sqlite/bundledDb.ts), checks `meta.version` and
 * `meta.passages_encoding` instead of probing a column, verifies MD5 once per
 * session, and sweeps legacy copies (`irab-v1.db`, `irab-v2.db`, older
 * content-addressed hashes and sidecars) before importing.
 */
import {
  IRAB_DB_MD5,
  IRAB_DB_VERSION,
  IRAB_ON_DEVICE_DB_NAME,
} from '@/constants/bundledDatabases';
import {IRAB_PASSAGES_ENCODING} from '../irabFormat';

interface FakeFile {
  kind: 'empty' | 'asset' | 'wrong-version' | 'uncompressed';
  md5: string;
}

jest.mock('expo-sqlite', () => {
  const files = new Map<string, FakeFile>();
  const log: string[] = [];
  const disk = {mb: Infinity};
  const COPY_MB = 13;
  return {
    __fake: {files, log, disk},
    defaultDatabaseDirectory: '/data/user/0/app.test/files/SQLite',
    async openDatabaseAsync(name: string) {
      log.push(`open:${name}`);
      if (!files.has(name)) files.set(name, {kind: 'empty', md5: 'empty'});
      return {
        async getAllAsync(sql: string) {
          const file = files.get(name);
          if (!file || file.kind === 'empty') {
            throw new Error('no such table: meta');
          }
          if (sql.includes('FROM meta')) {
            if (file.kind === 'wrong-version') {
              return [
                {key: 'version', value: '1'},
                {key: 'passages_encoding', value: 'deflate-raw'},
              ];
            }
            if (file.kind === 'uncompressed') {
              return [{key: 'version', value: '2'}];
            }
            return [
              {key: 'version', value: '2'},
              {key: 'passages_encoding', value: 'deflate-raw'},
            ];
          }
          return [];
        },
        async closeAsync() {
          log.push(`close:${name}`);
        },
      };
    },
    async importDatabaseFromAssetAsync(name: string) {
      log.push(`import:${name}`);
      if (files.has(name)) return;
      const copies = [...files.values()].filter(file => file.kind !== 'empty');
      if ((copies.length + 1) * COPY_MB > disk.mb) {
        files.set(name, {kind: 'empty', md5: 'partial'});
        throw new Error('ENOSPC: no space left on device');
      }
      const {IRAB_DB_MD5: expectedMd5} = jest.requireActual(
        '@/constants/bundledDatabases',
      );
      files.set(name, {kind: 'asset', md5: expectedMd5});
    },
    async deleteDatabaseAsync(name: string) {
      log.push(`delete:${name}`);
      if (!files.delete(name)) throw new Error(`no database ${name}`);
    },
  };
});

jest.mock('expo-file-system/legacy', () => ({
  documentDirectory: 'file:///data/user/0/app.test/files/',
  readDirectoryAsync: jest.fn(async () => {
    const {__fake} = jest.requireMock('expo-sqlite') as {
      __fake: {files: Map<string, FakeFile>};
    };
    return [...__fake.files.keys()];
  }),
  getInfoAsync: jest.fn(async (uri: string) => {
    const {__fake} = jest.requireMock('expo-sqlite') as {
      __fake: {files: Map<string, FakeFile>};
    };
    const name = decodeURIComponent(uri.split('/').pop() ?? '');
    const file = __fake.files.get(name);
    return file ? {exists: true, md5: file.md5} : {exists: false};
  }),
}));

import {DB_VERSION} from '../../../scripts/irab/build-irab-db';

const fake = (
  jest.requireMock('expo-sqlite') as {
    __fake: {
      files: Map<string, FakeFile>;
      log: string[];
      disk: {mb: number};
    };
  }
).__fake;

const NAME = IRAB_ON_DEVICE_DB_NAME;
const OLD_V1 = 'irab-v1.db';
const OLD_V2 = 'irab-v2.db';
const OLD_HASH = 'irab.deadbeef.db';

function freshService() {
  let service!: typeof import('../IrabDataService').irabDataService;
  jest.isolateModules(() => {
    service = require('../IrabDataService').irabDataService;
  });
  return service;
}

beforeEach(() => {
  fake.files.clear();
  fake.log.length = 0;
  fake.disk.mb = Infinity;
});

it('opens a content-addressed copy matching the build DB_VERSION and encoding', () => {
  expect(IRAB_DB_VERSION).toBe(DB_VERSION);
  expect(IRAB_PASSAGES_ENCODING).toBe('deflate-raw');
  expect(NAME).toMatch(/^irab\.[0-9a-f]{8}\.db$/);
});

it('imports the content-addressed database and sweeps legacy v1/v2/old-hash copies', async () => {
  fake.files.set(OLD_V1, {kind: 'asset', md5: 'old1'});
  fake.files.set(OLD_V2, {kind: 'asset', md5: 'old2'});
  fake.files.set(OLD_HASH, {kind: 'asset', md5: 'old3'});
  fake.files.set(`${OLD_HASH}-wal`, {kind: 'empty', md5: 'wal'});
  await freshService().initialize();
  expect(fake.files.get(NAME)?.kind).toBe('asset');
  expect(fake.files.has(OLD_V1)).toBe(false);
  expect(fake.files.has(OLD_V2)).toBe(false);
  expect(fake.files.has(OLD_HASH)).toBe(false);
  expect(fake.files.has(`${OLD_HASH}-wal`)).toBe(false);
  expect(fake.log).toContain(`import:${NAME}`);
});

it('imports it on a fresh install', async () => {
  await freshService().initialize();
  expect([...fake.files.keys()]).toEqual([NAME]);
  expect(fake.files.get(NAME)?.kind).toBe('asset');
});

it('opens a valid imported copy without importing again', async () => {
  fake.files.set(NAME, {kind: 'asset', md5: IRAB_DB_MD5});
  await freshService().initialize();
  expect(fake.log).not.toContain(`import:${NAME}`);
  expect(fake.log).toContain(`open:${NAME}`);
});

it('re-imports when meta.version or meta.passages_encoding does not match', async () => {
  fake.files.set(NAME, {kind: 'wrong-version', md5: IRAB_DB_MD5});
  await freshService().initialize();
  expect(fake.files.get(NAME)?.kind).toBe('asset');
  expect(fake.log).toContain(`import:${NAME}`);

  fake.log.length = 0;
  fake.files.set(NAME, {kind: 'uncompressed', md5: IRAB_DB_MD5});
  await freshService().initialize();
  expect(fake.files.get(NAME)?.kind).toBe('asset');
  expect(fake.log).toContain(`import:${NAME}`);
});

it('re-imports a torn copy whose MD5 mismatches', async () => {
  const warn = jest.spyOn(console, 'warn').mockImplementation(() => undefined);
  fake.files.set(NAME, {
    kind: 'asset',
    md5: '00000000000000000000000000000000',
  });
  try {
    await freshService().initialize();
    expect(fake.files.get(NAME)?.md5).toBe(IRAB_DB_MD5);
    expect(fake.log).toContain(`import:${NAME}`);
  } finally {
    warn.mockRestore();
  }
});

it('deletes the v2.4.0 copy before importing, so a nearly full phone has room', async () => {
  fake.files.set(OLD_V1, {kind: 'asset', md5: 'old1'});
  fake.disk.mb = 20;
  await freshService().initialize();
  expect([...fake.files.keys()]).toEqual([NAME]);
  expect(fake.log.indexOf(`delete:${OLD_V1}`)).toBeLessThan(
    fake.log.indexOf(`import:${NAME}`),
  );
});

it('frees the v2.4.0 copy and cleans up partial imports on ENOSPC', async () => {
  const warn = jest.spyOn(console, 'warn').mockImplementation(() => undefined);
  fake.files.set(OLD_V1, {kind: 'asset', md5: 'old1'});
  fake.disk.mb = 5;
  try {
    await expect(freshService().initialize()).rejects.toThrow('ENOSPC');
    expect(fake.files.has(OLD_V1)).toBe(false);
    expect(fake.files.has(NAME)).toBe(false);
    expect(fake.log.indexOf(`delete:${OLD_V1}`)).toBeLessThan(
      fake.log.indexOf(`import:${NAME}`),
    );
  } finally {
    warn.mockRestore();
  }
});

it('deletes a v2.4.0 copy an earlier session left, on a later launch', async () => {
  fake.files.set(OLD_V1, {kind: 'asset', md5: 'old1'});
  fake.files.set(NAME, {kind: 'asset', md5: IRAB_DB_MD5});
  await freshService().initialize();
  expect([...fake.files.keys()]).toEqual([NAME]);
  expect(fake.log).toContain(`delete:${OLD_V1}`);
  expect(fake.log).not.toContain(`import:${NAME}`);
});
