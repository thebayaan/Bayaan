import * as FileSystem from 'expo-file-system/legacy';
import {
  commitPendingV1Release,
  getInstalledV1ModelInfo,
  getQuarantinedV1Versions,
  getV1Assets,
  hasPendingV1Release,
  installOrUpdateV1Assets,
  readActiveModelPointer,
  rollbackPendingV1Release,
  setFileSha256ForTests,
  V1_MODEL_FULL,
  V1_REFERENCE,
  V1_VERIFIER,
} from '../assets';
import {
  resolveDeviceModelPlan,
  type RuntimeCompatibilityEnv,
} from '../compatibility';
import {
  BUNDLED_RECITATION_MANIFEST,
  type RecitationModelsManifest,
} from '../manifest';

jest.mock('expo-device', () => ({
  totalMemory: 8_000_000_000,
}));

jest.mock('expo-file-system/legacy', () => ({
  documentDirectory: 'file:///docs/',
  getInfoAsync: jest.fn(),
  makeDirectoryAsync: jest.fn(async () => undefined),
  deleteAsync: jest.fn(),
  readAsStringAsync: jest.fn(),
  writeAsStringAsync: jest.fn(),
  moveAsync: jest.fn(),
  copyAsync: jest.fn(),
  createDownloadResumable: jest.fn(),
}));

const V5_ENV: RuntimeCompatibilityEnv = {
  appVersion: '3.0.0',
  runtimeVersion: '2.5.1',
  supportedFamilies: ['tilawa-v3-multihead-int8', 'tilawa-microscope-v5-int8'], // @ai
  requiredInventory: 'tilawa-atomic-v3',
};

const DIR = 'file:///docs/recitation/v1/';
const fsMock = FileSystem as unknown as {
  getInfoAsync: jest.Mock;
  deleteAsync: jest.Mock;
  readAsStringAsync: jest.Mock;
  writeAsStringAsync: jest.Mock;
  moveAsync: jest.Mock;
  copyAsync: jest.Mock;
  createDownloadResumable: jest.Mock;
};

interface VirtualFile {
  size: number;
  content?: string;
  sha256?: string;
}

let vfs: Map<string, VirtualFile>;
let downloads: string[];
let urlCatalog: Map<string, {size: number; sha256: string}>;

const NEW_ACOUSTIC_URL =
  'https://cdn.thebayaan.com/models/tilawa-v3-full-5.1.0.onnx';
const NEW_ACOUSTIC_SHA = 'e'.repeat(64);
const NEW_ACOUSTIC_BYTES = 67_500_000;

function makeV51Manifest(): RecitationModelsManifest {
  const fullV5 = BUNDLED_RECITATION_MANIFEST.models[0];
  return {
    ...BUNDLED_RECITATION_MANIFEST,
    models: [
      ...BUNDLED_RECITATION_MANIFEST.models,
      {
        ...fullV5,
        version: '5.1.0',
        files: [
          {
            name: 'tilawa-v3-full-5.1.0.onnx',
            role: 'acoustic',
            url: NEW_ACOUSTIC_URL,
            sha256: NEW_ACOUSTIC_SHA,
            sizeBytes: NEW_ACOUSTIC_BYTES,
          },
          fullV5.files[1],
        ],
        totalSizeBytes: NEW_ACOUSTIC_BYTES + fullV5.files[1].sizeBytes,
      },
    ],
  };
}

beforeEach(() => {
  jest.clearAllMocks();
  vfs = new Map();
  downloads = [];
  urlCatalog = new Map([
    [V1_REFERENCE.url, {size: V1_REFERENCE.bytes, sha256: V1_REFERENCE.sha256}],
    // @ai-start
    [
      // @ai-end
      // @ai-start
      V1_MODEL_FULL.url,
      {size: V1_MODEL_FULL.bytes, sha256: V1_MODEL_FULL.sha256},
      // @ai-end
    ],
    [V1_VERIFIER.url, {size: V1_VERIFIER.bytes, sha256: V1_VERIFIER.sha256}],
    [NEW_ACOUSTIC_URL, {size: NEW_ACOUSTIC_BYTES, sha256: NEW_ACOUSTIC_SHA}],
  ]);

  setFileSha256ForTests(async uri => {
    const entry = vfs.get(uri);
    if (!entry?.sha256) throw new Error(`Missing hash for ${uri}`);
    return entry.sha256;
  });

  fsMock.getInfoAsync.mockImplementation(async (uri: string) => {
    const entry = vfs.get(uri);
    return entry
      ? {exists: true, isDirectory: false, size: entry.size}
      : {exists: false, isDirectory: false};
  });
  fsMock.readAsStringAsync.mockImplementation(async (uri: string) => {
    const entry = vfs.get(uri);
    if (!entry?.content) throw new Error(`ENOENT ${uri}`);
    return entry.content;
  });
  fsMock.writeAsStringAsync.mockImplementation(
    async (uri: string, content: string) => {
      vfs.set(uri, {size: content.length, content});
    },
  );
  fsMock.copyAsync.mockImplementation(
    async ({from, to}: {from: string; to: string}) => {
      const entry = vfs.get(from);
      if (!entry) throw new Error(`ENOENT copy ${from}`);
      vfs.set(to, {...entry});
    },
  );
  fsMock.moveAsync.mockImplementation(
    async ({from, to}: {from: string; to: string}) => {
      const entry = vfs.get(from);
      if (!entry) throw new Error(`ENOENT move ${from}`);
      vfs.set(to, {...entry});
      vfs.delete(from);
    },
  );
  fsMock.deleteAsync.mockImplementation(async (uri: string) => {
    vfs.delete(uri);
    const dirPrefix = uri.endsWith('/') ? uri : `${uri}/`;
    for (const key of [...vfs.keys()]) {
      if (key.startsWith(dirPrefix)) vfs.delete(key);
    }
  });
  fsMock.createDownloadResumable.mockImplementation(
    (
      url: string,
      uri: string,
      _opts: unknown,
      report: (data: {totalBytesWritten: number}) => void,
    ) => ({
      downloadAsync: async () => {
        downloads.push(url);
        const spec = urlCatalog.get(url);
        if (!spec) return {status: 404};
        report({totalBytesWritten: Math.floor(spec.size / 2)});
        report({totalBytesWritten: spec.size});
        vfs.set(uri, {size: spec.size, sha256: spec.sha256});
        return {status: 200};
      },
    }),
  );
});

afterEach(() => {
  setFileSha256ForTests(null);
});

describe('Cloud OTA asset lifecycle', () => {
  it('recognizes existing legacy flat Tilawa v5 files without re-downloading', async () => {
    vfs.set(`${DIR}${V1_MODEL_FULL.file}`, {
      size: V1_MODEL_FULL.bytes,
      sha256: V1_MODEL_FULL.sha256,
    });
    vfs.set(`${DIR}${V1_REFERENCE.file}`, {
      size: V1_REFERENCE.bytes,
      sha256: V1_REFERENCE.sha256,
    });
    vfs.set(`${DIR}${V1_VERIFIER.file}`, {
      size: V1_VERIFIER.bytes,
      sha256: V1_VERIFIER.sha256,
    });

    const info = await getInstalledV1ModelInfo('full');
    expect(info.installed).toBe(true);
    expect(info.version).toBe('5.0.0');
    expect(info.sizeMb).toBe(79);
  });

  it('stages delta update reusing ref-v3 + verifier, swaps atomically, and commits cleanly', async () => {
    // Seed existing v5.0.0 flat install.
    vfs.set(`${DIR}${V1_MODEL_FULL.file}`, {
      size: V1_MODEL_FULL.bytes,
      sha256: V1_MODEL_FULL.sha256,
    });
    vfs.set(`${DIR}${V1_REFERENCE.file}`, {
      size: V1_REFERENCE.bytes,
      sha256: V1_REFERENCE.sha256,
    });
    vfs.set(`${DIR}${V1_VERIFIER.file}`, {
      size: V1_VERIFIER.bytes,
      sha256: V1_VERIFIER.sha256,
    });

    const v51Plan = resolveDeviceModelPlan(makeV51Manifest(), {
      totalMemoryBytes: 8_000_000_000,
      env: V5_ENV,
    });

    const progress: number[] = [];
    let verified = false;
    const paths = await installOrUpdateV1Assets(v51Plan, {
      onDownload: p => progress.push(p),
      onVerify: () => {
        verified = true;
      },
    });

    // Only the changed acoustic model was downloaded!
    expect(downloads).toEqual([NEW_ACOUSTIC_URL]);
    expect(verified).toBe(true);
    expect(progress[progress.length - 1]).toBe(1);
    expect(paths.modelPath).toContain('releases/');
    expect(paths.modelPath).toContain('tilawa-v3-full-5.1.0.onnx');

    // Pending verification preserves previous v5.0.0 files on disk.
    expect(await hasPendingV1Release()).toBe(true);
    expect(vfs.has(`${DIR}${V1_MODEL_FULL.file}`)).toBe(true);

    // Commit frees previous files and clears pendingVerification.
    await commitPendingV1Release();
    expect(await hasPendingV1Release()).toBe(false);
    expect(vfs.has(`${DIR}${V1_MODEL_FULL.file}`)).toBe(false);
    expect(await getV1Assets('full')).toEqual(paths);

    const info = await getInstalledV1ModelInfo('full');
    expect(info.version).toBe('5.1.0');
  });

  it('rejects a SHA-256 mismatch, deletes staged files, and preserves the active release', async () => {
    const v5Plan = resolveDeviceModelPlan(BUNDLED_RECITATION_MANIFEST, {
      totalMemoryBytes: 8_000_000_000,
      env: V5_ENV,
    });
    const initial = await installOrUpdateV1Assets(v5Plan);
    await commitPendingV1Release();

    // Corrupt server bytes for 5.1.0.
    urlCatalog.set(NEW_ACOUSTIC_URL, {
      size: NEW_ACOUSTIC_BYTES,
      sha256: 'f'.repeat(64),
    });

    const v51Plan = resolveDeviceModelPlan(makeV51Manifest(), {
      totalMemoryBytes: 8_000_000_000,
      env: V5_ENV,
    });

    await expect(installOrUpdateV1Assets(v51Plan)).rejects.toThrow(
      /SHA-256 mismatch/,
    );

    // Active v5.0.0 release is completely untouched, and staging is cleaned.
    expect(await getV1Assets('full')).toEqual(initial);
    expect([...vfs.keys()].some(k => k.includes('/staging/'))).toBe(false); // @ai
  });

  // @ai-start
  const planOf = (manifest: RecitationModelsManifest) =>
    resolveDeviceModelPlan(manifest, {
      // @ai-end
      totalMemoryBytes: 8_000_000_000,
      env: V5_ENV,
    });

  // @ai-start
  it('rolls back a release that fails to load, and quarantines it the second time', async () => {
    const initial = await installOrUpdateV1Assets(
      planOf(BUNDLED_RECITATION_MANIFEST),
      // @ai-end
    );
    await commitPendingV1Release();

    const updated = await installOrUpdateV1Assets(planOf(makeV51Manifest())); // @ai
    expect(updated.modelPath).not.toBe(initial.modelPath);
    expect(await hasPendingV1Release()).toBe(true);

    // Simulate ONNX Runtime failing to open the new model.
    const restored = await rollbackPendingV1Release();
    expect(restored).toEqual(initial);
    expect(await hasPendingV1Release()).toBe(false);
    expect(await getV1Assets('full')).toEqual(initial);
    expect(vfs.has(updated.modelPath)).toBe(false);
    // @ai-start
    // Once can be the phone: it may be tried again.
    expect(await getQuarantinedV1Versions()).toEqual(new Set());

    await installOrUpdateV1Assets(planOf(makeV51Manifest()));
    expect(await rollbackPendingV1Release()).toEqual(initial);
    expect(await getQuarantinedV1Versions()).toEqual(
      new Set(['tilawa-v5-full@5.1.0']),
      // @ai-end
    );

    const pointer = await readActiveModelPointer('full');
    expect(pointer?.active?.bundleVersion).toBe('5.0.0');
  });

  // @ai-start
  it('keeps a first bundled download that failed to load once', async () => {
    const first = await installOrUpdateV1Assets(
      planOf(BUNDLED_RECITATION_MANIFEST),
    );
    expect(await rollbackPendingV1Release()).toBeNull();
    expect(await rollbackPendingV1Release()).toBeNull();
    expect(await getV1Assets('full')).toEqual(first);
    expect(first.verifierPath).toBeDefined();
    expect(await getQuarantinedV1Versions()).toEqual(new Set());
  });

  it('keeps the last loaded release to go back to across two unloaded updates', async () => {
    const initial = await installOrUpdateV1Assets(
      planOf(BUNDLED_RECITATION_MANIFEST),
    );
    await commitPendingV1Release();
    const unloaded = await installOrUpdateV1Assets(planOf(makeV51Manifest()));
    await installOrUpdateV1Assets(planOf(makeV51Manifest()));

    expect(vfs.has(unloaded.modelPath)).toBe(false);
    expect(await rollbackPendingV1Release()).toEqual(initial);
  });

  it('ignores a load of the previous release once a new one is in place', async () => {
    const initial = await installOrUpdateV1Assets(
      planOf(BUNDLED_RECITATION_MANIFEST),
    );
    await commitPendingV1Release();
    const updated = await installOrUpdateV1Assets(planOf(makeV51Manifest()));

    // A take that read the old paths finishes loading, or fails to.
    await commitPendingV1Release(initial.modelPath);
    expect(await rollbackPendingV1Release(initial.modelPath)).toBeNull();
    expect(await hasPendingV1Release()).toBe(true);
    expect(vfs.has(initial.modelPath)).toBe(true);

    await commitPendingV1Release(updated.modelPath);
    expect(await hasPendingV1Release()).toBe(false);
  });

  it('recovers the pointer a kill left between the delete and the move', async () => {
    const paths = await installOrUpdateV1Assets(planOf(makeV51Manifest()));
    await commitPendingV1Release();
    vfs.set(`${DIR}active.json.tmp`, vfs.get(`${DIR}active.json`)!);
    vfs.delete(`${DIR}active.json`);

    expect(await getV1Assets('full')).toEqual(paths);
    // @ai-end
  });
});
