import * as FileSystem from 'expo-file-system/legacy';
import {
  deleteV1Assets,
  ensureV1Assets,
  getV1Assets,
  resolveV1Tier,
  V1_FULL_DOWNLOAD_MB,
  V1_FULL_TIER_MIN_RAM_BYTES,
  V1_LITE_DOWNLOAD_MB,
  V1_MODEL_FULL,
  V1_MODEL_LITE,
  V1_REFERENCE,
  V1_VERIFIER,
} from '../assets';

jest.mock('expo-device', () => ({
  totalMemory: 6_000_000_000,
}));

jest.mock('expo-file-system/legacy', () => ({
  documentDirectory: 'file:///docs/',
  getInfoAsync: jest.fn(),
  makeDirectoryAsync: jest.fn(async () => undefined),
  deleteAsync: jest.fn(async () => undefined),
  createDownloadResumable: jest.fn(),
}));

const DIR = 'file:///docs/recitation/v1/';
const FULL_MODEL = `${DIR}${V1_MODEL_FULL.file}`;
const LITE_MODEL = `${DIR}${V1_MODEL_LITE.file}`;
const VERIFIER = `${DIR}${V1_VERIFIER.file}`;
const REFERENCE = `${DIR}${V1_REFERENCE.file}`;
const LEGACY_V2 = `${DIR}tilawa-v2-full-c16-l128-int8-1.onnx`;

const SIZES: Record<string, number> = {
  [FULL_MODEL]: V1_MODEL_FULL.bytes,
  [LITE_MODEL]: V1_MODEL_LITE.bytes,
  [VERIFIER]: V1_VERIFIER.bytes,
  [REFERENCE]: V1_REFERENCE.bytes,
};

const fs = FileSystem as unknown as {
  getInfoAsync: jest.Mock;
  createDownloadResumable: jest.Mock;
  deleteAsync: jest.Mock;
};

let files: Map<string, number>;
let downloads: string[];
let shortBy: Map<string, number>;

beforeEach(() => {
  jest.clearAllMocks();
  files = new Map();
  downloads = [];
  shortBy = new Map();
  fs.getInfoAsync.mockImplementation(async (uri: string) => {
    const size = files.get(uri);
    return size === undefined
      ? {exists: false, isDirectory: false}
      : {exists: true, isDirectory: false, size};
  });
  fs.createDownloadResumable.mockImplementation(
    (
      url: string,
      uri: string,
      _options: unknown,
      report: (data: {totalBytesWritten: number}) => void,
    ) => ({
      downloadAsync: async () => {
        downloads.push(url);
        const size = SIZES[uri] - (shortBy.get(uri) ?? 0);
        report({totalBytesWritten: size / 2});
        report({totalBytesWritten: size});
        files.set(uri, size);
        return {status: 200};
      },
    }),
  );
});

describe('resolveV1Tier', () => {
  it('picks full for >= 5.5 GB RAM and lite for lower-RAM devices', () => {
    expect(resolveV1Tier(V1_FULL_TIER_MIN_RAM_BYTES)).toBe('full');
    expect(resolveV1Tier(8_000_000_000)).toBe('full');
    expect(resolveV1Tier(4_000_000_000)).toBe('lite');
    expect(resolveV1Tier(3_800_000_000)).toBe('lite');
    expect(resolveV1Tier(null)).toBe('full');
    expect(V1_FULL_DOWNLOAD_MB).toBe(79);
    expect(V1_LITE_DOWNLOAD_MB).toBe(36);
  });
});

describe('getV1Assets', () => {
  it('is null until reference, tier model, and verifier are present at pinned sizes', async () => {
    expect(await getV1Assets('full')).toBeNull();
    files.set(FULL_MODEL, V1_MODEL_FULL.bytes);
    expect(await getV1Assets('full')).toBeNull();
    files.set(REFERENCE, V1_REFERENCE.bytes);
    expect(await getV1Assets('full')).toBeNull();
    files.set(VERIFIER, V1_VERIFIER.bytes - 1);
    expect(await getV1Assets('full')).toBeNull();
    files.set(VERIFIER, V1_VERIFIER.bytes);
    expect(await getV1Assets('full')).toEqual({
      modelPath: FULL_MODEL,
      referencePath: REFERENCE,
      verifierPath: VERIFIER,
      tier: 'full',
    });
  });

  it('checks the lite tier model when resolved to lite', async () => {
    files.set(LITE_MODEL, V1_MODEL_LITE.bytes);
    files.set(REFERENCE, V1_REFERENCE.bytes);
    files.set(VERIFIER, V1_VERIFIER.bytes);
    expect(await getV1Assets('lite')).toEqual({
      modelPath: LITE_MODEL,
      referencePath: REFERENCE,
      verifierPath: VERIFIER,
      tier: 'lite',
    });
    expect(await getV1Assets('full')).toBeNull();
  });
});

describe('ensureV1Assets', () => {
  it('downloads reference, v3 full model, and v5 verifier with monotonic progress to 1', async () => {
    const progress: number[] = [];
    const paths = await ensureV1Assets(p => progress.push(p), 'full');
    expect(paths).toEqual({
      modelPath: FULL_MODEL,
      referencePath: REFERENCE,
      verifierPath: VERIFIER,
      tier: 'full',
    });
    expect(downloads).toEqual([
      V1_REFERENCE.url,
      V1_MODEL_FULL.url,
      V1_VERIFIER.url,
    ]);
    expect(fs.deleteAsync).toHaveBeenCalledWith(LEGACY_V2, {idempotent: true});
    expect(progress[progress.length - 1]).toBeCloseTo(1);
    for (let i = 1; i < progress.length; i++) {
      expect(progress[i]).toBeGreaterThanOrEqual(progress[i - 1]);
    }
  });

  it('downloads v3 lite model on lite-tier devices', async () => {
    const paths = await ensureV1Assets(() => undefined, 'lite');
    expect(paths.tier).toBe('lite');
    expect(paths.modelPath).toBe(LITE_MODEL);
    expect(downloads).toEqual([
      V1_REFERENCE.url,
      V1_MODEL_LITE.url,
      V1_VERIFIER.url,
    ]);
  });

  it('skips files already present at their pinned sizes', async () => {
    files.set(REFERENCE, V1_REFERENCE.bytes);
    files.set(VERIFIER, V1_VERIFIER.bytes);
    await ensureV1Assets(() => undefined, 'full');
    expect(downloads).toEqual([V1_MODEL_FULL.url]);
  });

  it('deletes a truncated download and fails', async () => {
    shortBy.set(FULL_MODEL, 1000);
    await expect(ensureV1Assets(() => undefined, 'full')).rejects.toThrow(
      /Download failed/,
    );
    expect(fs.deleteAsync).toHaveBeenCalledWith(FULL_MODEL, {idempotent: true});
  });
});

describe('deleteV1Assets', () => {
  it('removes only the v1 directory', async () => {
    await deleteV1Assets();
    expect(fs.deleteAsync).toHaveBeenCalledWith(DIR, {idempotent: true});
  });
});
