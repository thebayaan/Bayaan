import * as Device from 'expo-device';
import * as FileSystem from 'expo-file-system/legacy';
import {
  quarantineKey,
  type DeviceModelPlan,
  type InstalledModelSnapshot,
} from './compatibility';
// @ai-start
import {
  BUNDLED_RECITATION_MANIFEST,
  type RecitationModelFile,
} from './manifest';
// @ai-end

// The files Tilawa v5 (@tilawa/core@2.5.1) needs, downloaded by the app itself
// rather than by the SDK: its default storage on React Native keeps the model
// in memory only (a fresh download every launch). Pinned MIT-licensed files at
// fixed GitHub release/tag URLs, checked by exact byte length and streaming
// native SHA-256, with cloud OTA manifest updates and atomic swap + rollback.
//
// - Acoustic model (device RAM-aware tiering):
//   - >= 6 GB RAM phones: tilawa-v3-full-c16-l256-int8 (68.1 MB, MIT)
//   - <  6 GB RAM phones: tilawa-v3-lite-c16-l256-int8 (24.9 MB, MIT)
// - V5 word verifier: tilawa-v5-word-microscope-int8 (2.29 MB, MIT)
//   verifies Tashkeel (Beta) & Tajweed (Alpha) when toggled on.
// - Quran reference: ref-v3.json from v2.5.1 (8.52 MB, MIT).
//
// Tilawa v5 confirms mistakes directly (matching tilawa.dev), so the legacy
// 36 MB quran-asr-small secondLook model is not needed or downloaded here.

export type V1ModelTier = 'full' | 'lite';

/**
 * Phones with >= 6 GB physical RAM report ~5.6–8 GB usable memory on iOS/Android;
 * 4 GB devices report ~3.8–4.0 GB. Thresholding at 5.5 GB cleanly separates
 * 6 GB+ devices (full tier) from <= 4 GB devices (lite tier).
 */
export const V1_FULL_TIER_MIN_RAM_BYTES = 5_500_000_000;

export const V1_MODEL_FULL = {
  tier: 'full' as const,
  id: 'tilawa-v3-full-c16-l256-int8',
  url: 'https://github.com/yazinsai/tilawa/releases/download/models-v3/tilawa-v3-full-c16-l256-int8-1.onnx',
  file: 'tilawa-v3-full-c16-l256-int8-1.onnx',
  bytes: 68114094,
  sha256: '411d8e8b2767953c456bb0fe1daa937b7de8631f8e88e8fbed647c3b09c4f6b0',
} as const;

export const V1_MODEL_LITE = {
  tier: 'lite' as const,
  id: 'tilawa-v3-lite-c16-l256-int8',
  url: 'https://github.com/yazinsai/tilawa/releases/download/models-v3/tilawa-v3-lite-c16-l256-int8-1.onnx',
  file: 'tilawa-v3-lite-c16-l256-int8-1.onnx',
  bytes: 24869045,
  sha256: '532f6195f75e4801ce4f99797de891debc5dc6bde27d9cfc4d9a8ab87409533a',
} as const;

/** Default full-tier model spec (kept under V1_MODEL for compatibility). */
export const V1_MODEL = V1_MODEL_FULL;

export const V1_VERIFIER = {
  id: 'tilawa-v5-word-microscope-int8',
  url: 'https://github.com/yazinsai/tilawa/releases/download/models-v3/tilawa-v5-word-microscope-int8-1.onnx',
  file: 'tilawa-v5-word-microscope-int8-1.onnx',
  bytes: 2293351,
  sha256: '419d9d508b8898e015043e64611961d63cbcee956f963f965b62f63827058013',
} as const;

export const V1_REFERENCE = {
  url: 'https://raw.githubusercontent.com/yazinsai/tilawa/v2.5.1/packages/tilawa-core/assets/ref-v3.json',
  file: 'ref-v3.json',
  bytes: 8517268,
  sha256: '9e9cdfa8e6cf394306b0980d9a0db33040aa187fbb1ad2c797271eaf555ed077',
} as const;

/** Legacy v2 model file removed automatically after upgrading to v3. */
const LEGACY_V2_MODEL_FILE = 'tilawa-v2-full-c16-l128-int8-1.onnx';

const ASSET_DIR = 'recitation/v1/';
const ACTIVE_POINTER_FILE = 'active.json';
const ACTIVE_POINTER_TMP = 'active.json.tmp';
const RELEASES_SUBDIR = 'releases/';
const STAGING_SUBDIR = 'staging/';

// @ai-start
/** A version is quarantined only when it has failed to load this many times:
 *  one failure is often the phone (memory pressure), not the model. */
const QUARANTINE_AFTER_FAILURES = 2;
// @ai-end

/** Picks `'full'` on >= 6 GB RAM phones and `'lite'` on lower-RAM devices. */
export function resolveV1Tier(
  totalMemoryBytes: number | null | undefined = Device.totalMemory,
): V1ModelTier {
  if (typeof totalMemoryBytes === 'number' && totalMemoryBytes > 0) {
    return totalMemoryBytes >= V1_FULL_TIER_MIN_RAM_BYTES ? 'full' : 'lite';
  }
  return 'full';
}

export function v1ModelForTier(tier: V1ModelTier) {
  return tier === 'lite' ? V1_MODEL_LITE : V1_MODEL_FULL;
}

export const V1_FULL_DOWNLOAD_MB = Math.round(
  (V1_MODEL_FULL.bytes + V1_VERIFIER.bytes + V1_REFERENCE.bytes) / 1e6,
);

export const V1_LITE_DOWNLOAD_MB = Math.round(
  (V1_MODEL_LITE.bytes + V1_VERIFIER.bytes + V1_REFERENCE.bytes) / 1e6,
);

/** Total Tilawa v5 download size in MB for `tier` (defaults to current device tier). */
export function v1DownloadMb(tier: V1ModelTier = resolveV1Tier()): number {
  return tier === 'lite' ? V1_LITE_DOWNLOAD_MB : V1_FULL_DOWNLOAD_MB;
}

/** Total Tilawa v5 download size in MB for the current device tier. */
export const V1_DOWNLOAD_MB = v1DownloadMb();

export interface V1AssetPaths {
  modelPath: string;
  referencePath: string;
  verifierPath?: string;
  tier: V1ModelTier;
}

export interface InstalledFileRef {
  name: string;
  path: string;
  sizeBytes: number;
  sha256: string;
}

export interface InstalledModelRelease {
  tier: V1ModelTier;
  bundleVersion: string;
  /** Release directory under `recitation/v1/releases/`, or null for legacy flat files. */
  releaseDir: string | null;
  acoustic: {
    id: string;
    version: string;
    file: InstalledFileRef;
    reference: InstalledFileRef;
  };
  verifier: {
    id: string;
    version: string;
    file: InstalledFileRef;
  } | null;
  totalSizeBytes: number;
  installedAt: number;
}

export interface ActiveModelPointer {
  schemaVersion: 1;
  active: InstalledModelRelease | null;
  previous: InstalledModelRelease | null;
  pendingVerification: boolean;
  quarantinedVersions: string[];
  // @ai-start
  /** Failed loads per quarantine key, for versions not yet quarantined. */
  loadFailures?: Record<string, number>;
  // @ai-end
}

export interface InstalledV1ModelInfo {
  installed: boolean;
  version: string | null;
  tier: V1ModelTier;
  sizeMb: number;
  snapshot: InstalledModelSnapshot | null;
}

export type FileSha256Fn = (uri: string) => Promise<string>;

async function defaultSha256File(uri: string): Promise<string> {
  // Uses expo-file-system v58 native streaming SHA-256 (64 KB chunks via
  // CryptoKit on iOS and MessageDigest on Android) so 68 MB ONNX files never
  // enter the JS heap.
  // @ai-start
  const {File} =
    require('expo-file-system') as typeof import('expo-file-system');
  // @ai-end
  const digest = await new File(uri).digest('SHA-256');
  return digest.toLowerCase();
}

let sha256FileImpl: FileSha256Fn = defaultSha256File;

/** Overrides the SHA-256 file hasher (for Jest tests). */
export function setFileSha256ForTests(fn: FileSha256Fn | null): void {
  sha256FileImpl = fn ?? defaultSha256File;
}

function rootDirUri(): string {
  return `${FileSystem.documentDirectory}${ASSET_DIR}`;
}

function assetUri(file: string): string {
  return `${rootDirUri()}${file}`;
}

function activePointerUri(): string {
  return assetUri(ACTIVE_POINTER_FILE);
}

function activePointerTmpUri(): string {
  return assetUri(ACTIVE_POINTER_TMP);
}

async function hasFile(uri: string, bytes: number): Promise<boolean> {
  const info = await FileSystem.getInfoAsync(uri);
  return info.exists && !info.isDirectory && info.size === bytes;
}

function toAssetPaths(release: InstalledModelRelease): V1AssetPaths {
  return {
    modelPath: release.acoustic.file.path,
    referencePath: release.acoustic.reference.path,
    ...(release.verifier ? {verifierPath: release.verifier.file.path} : {}),
    tier: release.tier,
  };
}

function toSnapshot(release: InstalledModelRelease): InstalledModelSnapshot {
  return {
    tier: release.tier,
    bundleVersion: release.bundleVersion,
    acoustic: {
      id: release.acoustic.id,
      version: release.acoustic.version,
      file: {
        name: release.acoustic.file.name,
        sizeBytes: release.acoustic.file.sizeBytes,
        sha256: release.acoustic.file.sha256,
      },
      reference: {
        name: release.acoustic.reference.name,
        sizeBytes: release.acoustic.reference.sizeBytes,
        sha256: release.acoustic.reference.sha256,
      },
    },
    verifier: release.verifier
      ? {
          id: release.verifier.id,
          version: release.verifier.version,
          file: {
            name: release.verifier.file.name,
            sizeBytes: release.verifier.file.sizeBytes,
            sha256: release.verifier.file.sha256,
          },
        }
      : null,
  };
}

function releaseFiles(release: InstalledModelRelease): InstalledFileRef[] {
  return [
    release.acoustic.file,
    release.acoustic.reference,
    ...(release.verifier ? [release.verifier.file] : []),
  ];
}

async function isReleaseIntact(
  release: InstalledModelRelease | null,
): Promise<boolean> {
  if (!release) return false;
  for (const file of releaseFiles(release)) {
    if (!(await hasFile(file.path, file.sizeBytes))) return false;
  }
  return true;
}

// @ai-start
async function readPointerFile(
  uri: string,
): Promise<ActiveModelPointer | null> {
  // @ai-end
  try {
    const info = await FileSystem.getInfoAsync(uri); // @ai
    if (!info.exists || info.isDirectory) return null;
    const text = await FileSystem.readAsStringAsync(uri); // @ai
    const parsed = JSON.parse(text) as Partial<ActiveModelPointer>;
    if (parsed?.schemaVersion !== 1) return null;
    return {
      schemaVersion: 1,
      active: parsed.active ?? null,
      previous: parsed.previous ?? null,
      pendingVerification: parsed.pendingVerification === true,
      quarantinedVersions: Array.isArray(parsed.quarantinedVersions)
        ? parsed.quarantinedVersions.filter(
            (v): v is string => typeof v === 'string',
          )
        : [],
      // @ai-start
      ...(parsed.loadFailures && typeof parsed.loadFailures === 'object'
        ? {loadFailures: parsed.loadFailures}
        : {}),
      // @ai-end
    };
  } catch {
    return null;
  }
}

// @ai-start
async function readRawPointer(): Promise<ActiveModelPointer | null> {
  if (typeof FileSystem.readAsStringAsync !== 'function') return null;
  // A kill between the delete and the move in writePointerAtomically leaves
  // only the finished temporary file.
  return (
    (await readPointerFile(activePointerUri())) ??
    (await readPointerFile(activePointerTmpUri()))
    // @ai-end
  );
}

async function writePointerAtomically(
  pointer: ActiveModelPointer,
): Promise<void> {
  if (typeof FileSystem.writeAsStringAsync !== 'function') return;
  await FileSystem.makeDirectoryAsync(rootDirUri(), {intermediates: true});
  const payload = JSON.stringify(pointer);
  const tmpUri = activePointerTmpUri();
  const targetUri = activePointerUri();
  await FileSystem.writeAsStringAsync(tmpUri, payload);
  if (typeof FileSystem.moveAsync === 'function') {
    await FileSystem.deleteAsync(targetUri, {idempotent: true});
    await FileSystem.moveAsync({from: tmpUri, to: targetUri});
  } else {
    await FileSystem.writeAsStringAsync(targetUri, payload);
    await FileSystem.deleteAsync(tmpUri, {idempotent: true}).catch(
      () => undefined,
    );
  }
}

async function detectLegacyFlatRelease(
  tier: V1ModelTier,
): Promise<InstalledModelRelease | null> {
  const model = v1ModelForTier(tier);
  const modelPath = assetUri(model.file);
  const referencePath = assetUri(V1_REFERENCE.file);
  const verifierPath = assetUri(V1_VERIFIER.file);
  const ready =
    (await hasFile(modelPath, model.bytes)) &&
    (await hasFile(referencePath, V1_REFERENCE.bytes)) &&
    (await hasFile(verifierPath, V1_VERIFIER.bytes));
  if (!ready) return null;
  return {
    tier,
    bundleVersion: '5.0.0',
    releaseDir: null,
    acoustic: {
      id: tier === 'lite' ? 'tilawa-v5-lite' : 'tilawa-v5-full',
      version: '5.0.0',
      file: {
        name: model.file,
        path: modelPath,
        sizeBytes: model.bytes,
        sha256: model.sha256,
      },
      reference: {
        name: V1_REFERENCE.file,
        path: referencePath,
        sizeBytes: V1_REFERENCE.bytes,
        sha256: V1_REFERENCE.sha256,
      },
    },
    verifier: {
      id: 'tilawa-v5-word-microscope',
      version: '5.0.0',
      file: {
        name: V1_VERIFIER.file,
        path: verifierPath,
        sizeBytes: V1_VERIFIER.bytes,
        sha256: V1_VERIFIER.sha256,
      },
    },
    totalSizeBytes: model.bytes + V1_REFERENCE.bytes + V1_VERIFIER.bytes,
    installedAt: 0,
  };
}

/**
 * Reads `active.json` (or synthesizes a view over legacy flat Tilawa v5 files
 * so existing users never re-download after upgrading to Bayaan 3.0).
 */
export async function readActiveModelPointer(
  tier: V1ModelTier = resolveV1Tier(),
): Promise<ActiveModelPointer | null> {
  const pointer = await readRawPointer();
  if (pointer) {
    if (pointer.active && (await isReleaseIntact(pointer.active))) {
      return pointer;
    }
    // Active files were removed or corrupted; fall through to check legacy flat
    // files while preserving quarantinedVersions.
    const legacy = await detectLegacyFlatRelease(tier);
    if (legacy) {
      return {
        ...pointer,
        active: legacy,
        pendingVerification: false,
      };
    }
    return {
      ...pointer,
      active: null,
      pendingVerification: false,
    };
  }

  const legacy = await detectLegacyFlatRelease(tier);
  if (!legacy) return null;
  return {
    schemaVersion: 1,
    active: legacy,
    previous: null,
    pendingVerification: false,
    quarantinedVersions: [],
  };
}

export async function getQuarantinedV1Versions(): Promise<Set<string>> {
  const pointer = await readRawPointer();
  return new Set(pointer?.quarantinedVersions ?? []);
}

export async function hasPendingV1Release(): Promise<boolean> {
  const pointer = await readRawPointer();
  return Boolean(pointer?.pendingVerification && pointer.active);
}

/**
 * Returns installed model version, tier, size in MB, and snapshot for UI and
 * update detection.
 */
export async function getInstalledV1ModelInfo(
  tier: V1ModelTier = resolveV1Tier(),
): Promise<InstalledV1ModelInfo> {
  const pointer = await readActiveModelPointer(tier);
  if (pointer?.active) {
    return {
      installed: true,
      version: pointer.active.bundleVersion,
      tier: pointer.active.tier,
      sizeMb: Math.max(1, Math.round(pointer.active.totalSizeBytes / 1e6)),
      snapshot: toSnapshot(pointer.active),
    };
  }
  return {
    installed: false,
    version: null,
    tier,
    sizeMb: v1DownloadMb(tier),
    snapshot: null,
  };
}

async function cleanupRelease(
  release: InstalledModelRelease | null,
  keep: InstalledModelRelease | null,
): Promise<void> {
  if (!release) return;
  const keepPaths = new Set(keep ? releaseFiles(keep).map(f => f.path) : []);
  if (
    release.releaseDir &&
    release.releaseDir.startsWith(`${rootDirUri()}${RELEASES_SUBDIR}`) &&
    release.releaseDir !== keep?.releaseDir
  ) {
    await FileSystem.deleteAsync(release.releaseDir, {idempotent: true}).catch(
      () => undefined,
    );
    return;
  }
  for (const file of releaseFiles(release)) {
    if (!keepPaths.has(file.path)) {
      await FileSystem.deleteAsync(file.path, {idempotent: true}).catch(
        () => undefined,
      );
    }
  }
}

async function downloadTo(
  url: string,
  uri: string,
  bytes: number,
  onProgress: (written: number) => void,
): Promise<void> {
  if (await hasFile(uri, bytes)) {
    onProgress(bytes);
    return;
  }
  const task = FileSystem.createDownloadResumable(url, uri, {}, data =>
    onProgress(data.totalBytesWritten),
  );
  const result = await task.downloadAsync();
  if (!result || result.status !== 200 || !(await hasFile(uri, bytes))) {
    await FileSystem.deleteAsync(uri, {idempotent: true});
    throw new Error(`Download failed: ${url}`);
  }
}

async function verifyStagedFile(
  uri: string,
  file: RecitationModelFile,
): Promise<void> {
  if (!(await hasFile(uri, file.sizeBytes))) {
    throw new Error(
      `Size mismatch for ${file.name}: expected ${file.sizeBytes} bytes`,
    );
  }
  const actualHash = await sha256FileImpl(uri);
  if (actualHash !== file.sha256) {
    throw new Error(
      `SHA-256 mismatch for ${file.name}: expected ${file.sha256}, got ${actualHash}`,
    );
  }
}

export interface InstallOrUpdateCallbacks {
  onDownload?: (progress: number) => void;
  onVerify?: () => void;
}

/**
 * Atomically downloads, SHA-256-verifies, and activates a resolved cloud model
 * plan into `recitation/v1/releases/<releaseKey>/`. Reuses any unchanged files
 * already verified in the active release (zero redundant bytes downloaded),
 * keeps `previous` intact until `commitPendingV1Release()` confirms ONNX load,
 * and cleans up staging on any failure so the active model is never broken.
 */
export async function installOrUpdateV1Assets(
  plan: DeviceModelPlan,
  callbacks: InstallOrUpdateCallbacks | ((progress: number) => void) = {},
): Promise<V1AssetPaths> {
  const cb: InstallOrUpdateCallbacks =
    typeof callbacks === 'function' ? {onDownload: callbacks} : callbacks;

  const existingPointer = await readActiveModelPointer(plan.tier);
  // @ai-start
  const activeRelease = existingPointer?.active ?? null;
  // An update installed while a take held the old model has not loaded yet:
  // the rollback target stays the last release that did.
  const lastVerified =
    existingPointer?.pendingVerification &&
    (await isReleaseIntact(existingPointer.previous))
      ? existingPointer.previous
      : null;
  const previousRelease = lastVerified ?? activeRelease;
  // @ai-end
  const quarantined = existingPointer?.quarantinedVersions ?? [];

  // @ai-start
  const txId = `${Date.now().toString(36)}-${Math.random()
    .toString(36)
    .slice(2, 8)}`;
  // @ai-end
  const safeId = plan.acoustic.id.replace(/[^a-z0-9_-]/gi, '-');
  const safeVersion = plan.bundleVersion.replace(/[^a-z0-9._-]/gi, '-');
  const stagingDir = `${rootDirUri()}${STAGING_SUBDIR}${txId}/`;
  const releaseDir = `${rootDirUri()}${RELEASES_SUBDIR}${safeId}_${safeVersion}_${txId}/`;

  const requiredFiles: readonly RecitationModelFile[] = [
    plan.referenceFile,
    plan.acousticFile,
    ...(plan.verifierFile ? [plan.verifierFile] : []),
  ];

  // Match reusable files already verified in the currently active release.
  const activeFiles = activeRelease ? releaseFiles(activeRelease) : []; // @ai
  const reusableMap = new Map<string, InstalledFileRef>();
  for (const target of requiredFiles) {
    const match = activeFiles.find(
      f => f.sizeBytes === target.sizeBytes && f.sha256 === target.sha256,
    );
    if (match && (await hasFile(match.path, match.sizeBytes))) {
      reusableMap.set(target.name, match);
    }
  }

  const downloadTotal = requiredFiles.reduce(
    (sum, f) => sum + (reusableMap.has(f.name) ? 0 : f.sizeBytes),
    0,
  );

  await FileSystem.makeDirectoryAsync(stagingDir, {intermediates: true});

  try {
    let completedBytes = 0;
    const downloadedStagedUris: {uri: string; file: RecitationModelFile}[] = [];

    for (const file of requiredFiles) {
      const stagedUri = `${stagingDir}${file.name}`;
      const reusable = reusableMap.get(file.name);
      if (reusable) {
        if (typeof FileSystem.copyAsync === 'function') {
          await FileSystem.copyAsync({from: reusable.path, to: stagedUri});
        } else {
          // Fallback if copyAsync isn't available: download directly.
          await downloadTo(file.url, stagedUri, file.sizeBytes, written => {
            if (downloadTotal > 0) {
              cb.onDownload?.(
                Math.min(1, (completedBytes + written) / downloadTotal),
              );
            }
          });
          downloadedStagedUris.push({uri: stagedUri, file});
        }
        continue;
      }

      await downloadTo(file.url, stagedUri, file.sizeBytes, written => {
        if (downloadTotal > 0) {
          cb.onDownload?.(
            Math.min(1, (completedBytes + written) / downloadTotal),
          );
        }
      });
      completedBytes += file.sizeBytes;
      downloadedStagedUris.push({uri: stagedUri, file});
    }

    cb.onDownload?.(1);
    cb.onVerify?.();

    // Verify SHA-256 of every newly downloaded file before promoting.
    for (const {uri, file} of downloadedStagedUris) {
      await verifyStagedFile(uri, file);
    }

    await FileSystem.makeDirectoryAsync(releaseDir, {intermediates: true});
    for (const file of requiredFiles) {
      const from = `${stagingDir}${file.name}`;
      const to = `${releaseDir}${file.name}`;
      if (typeof FileSystem.moveAsync === 'function') {
        await FileSystem.moveAsync({from, to});
      } else if (typeof FileSystem.copyAsync === 'function') {
        await FileSystem.copyAsync({from, to});
      }
    }

    const nextRelease: InstalledModelRelease = {
      tier: plan.tier,
      bundleVersion: plan.bundleVersion,
      releaseDir,
      acoustic: {
        id: plan.acoustic.id,
        version: plan.acoustic.version,
        file: {
          name: plan.acousticFile.name,
          path: `${releaseDir}${plan.acousticFile.name}`,
          sizeBytes: plan.acousticFile.sizeBytes,
          sha256: plan.acousticFile.sha256,
        },
        reference: {
          name: plan.referenceFile.name,
          path: `${releaseDir}${plan.referenceFile.name}`,
          sizeBytes: plan.referenceFile.sizeBytes,
          sha256: plan.referenceFile.sha256,
        },
      },
      verifier:
        plan.verifier && plan.verifierFile
          ? {
              id: plan.verifier.id,
              version: plan.verifier.version,
              file: {
                name: plan.verifierFile.name,
                path: `${releaseDir}${plan.verifierFile.name}`,
                sizeBytes: plan.verifierFile.sizeBytes,
                sha256: plan.verifierFile.sha256,
              },
            }
          : null,
      totalSizeBytes: plan.totalSizeBytes,
      installedAt: Date.now(),
    };

    await writePointerAtomically({
      schemaVersion: 1,
      active: nextRelease,
      previous: previousRelease,
      pendingVerification: true,
      quarantinedVersions: quarantined,
      loadFailures: existingPointer?.loadFailures, // @ai
    });
    if (lastVerified) await cleanupRelease(activeRelease, nextRelease); // @ai

    // Best-effort cleanup of staging dir and legacy v2 model file.
    await FileSystem.deleteAsync(stagingDir, {idempotent: true}).catch(
      () => undefined,
    );
    await FileSystem.deleteAsync(assetUri(LEGACY_V2_MODEL_FILE), {
      idempotent: true,
    }).catch(() => undefined);

    return toAssetPaths(nextRelease);
  } catch (error) {
    await FileSystem.deleteAsync(stagingDir, {idempotent: true}).catch(
      () => undefined,
    );
    await FileSystem.deleteAsync(releaseDir, {idempotent: true}).catch(
      () => undefined,
    );
    throw error;
  }
}

// @ai-start
// The `modelPath` the three functions below take is the acoustic file the
// caller loads. An update can switch the pointer while a take is loading the
// previous release, and that load says nothing about the new one.
function isAnotherRelease(
  pointer: ActiveModelPointer,
  modelPath: string | undefined,
): boolean {
  return (
    modelPath !== undefined && pointer.active?.acoustic.file.path !== modelPath
  );
}

/**
 * Whether a release waiting to load for the first time would replace a working
 * word verifier: its verifier then has to load too.
 */
export async function pendingV1ReleaseReplacesVerifier(
  modelPath?: string,
): Promise<boolean> {
  const pointer = await readRawPointer();
  if (!pointer || isAnotherRelease(pointer, modelPath)) return false;
  return Boolean(
    pointer.pendingVerification &&
    pointer.active?.verifier &&
    pointer.previous?.verifier &&
    (await isReleaseIntact(pointer.previous)),
    // @ai-end
  );
}

/**
 * Confirms the newly activated release loaded cleanly in ONNX Runtime, clearing
 * `pendingVerification` and reclaiming disk space from the previous release.
 */
// @ai-start
export async function commitPendingV1Release(
  modelPath?: string,
): Promise<void> {
  // @ai-end
  const pointer = await readRawPointer();
  if (!pointer || !pointer.pendingVerification) return;
  if (isAnotherRelease(pointer, modelPath)) return; // @ai
  const previous = pointer.previous;
  // @ai-start
  const loadFailures = {...pointer.loadFailures};
  if (pointer.active) {
    delete loadFailures[
      quarantineKey(pointer.active.acoustic.id, pointer.active.acoustic.version)
    ];
    const verifier = pointer.active.verifier;
    if (verifier) {
      delete loadFailures[quarantineKey(verifier.id, verifier.version)];
      // @ai-end
    }
  }
  await writePointerAtomically({
    ...pointer,
    previous: null,
    pendingVerification: false,
    loadFailures, // @ai
  });
  await cleanupRelease(previous, pointer.active);
}

// @ai-start
/** Bytes this build was released with, which it is known to load. */
function isBundledFile(file: InstalledFileRef): boolean {
  return BUNDLED_RECITATION_MANIFEST.models.some(model =>
    model.files.some(bundled => bundled.sha256 === file.sha256),
  );
}

/** The quarantine keys a failed load of `failed` can be blamed on: what it
 *  changed from `previous`, the bundled files excepted. */
function suspectVersions(
  failed: InstalledModelRelease,
  previous: InstalledModelRelease | null,
): string[] {
  const parts = [
    [failed.acoustic, previous?.acoustic],
    [failed.verifier, previous?.verifier],
  ] as const;
  return parts.flatMap(
    ([part, before]) =>
      part &&
      !isBundledFile(part.file) &&
      part.file.sha256 !== before?.file.sha256
        ? [quarantineKey(part.id, part.version)]
        : [],
    // @ai-end
  );
}

/**
 // @ai-start
 * Rolls back a newly activated release that failed ONNX Runtime load and
 * returns the restored previous `V1AssetPaths` (or null). A version that keeps
 * failing is quarantined so the device won't re-download it. With nothing to
 * go back to and only bundled files, the verified download is kept to try
 * again.
 // @ai-end
 */
// @ai-start
export async function rollbackPendingV1Release(
  modelPath?: string,
): Promise<V1AssetPaths | null> {
  // @ai-end
  const pointer = await readRawPointer();
  if (!pointer || !pointer.pendingVerification || !pointer.active) return null;
  if (isAnotherRelease(pointer, modelPath)) return null; // @ai

  const failed = pointer.active;
  const restored = (await isReleaseIntact(pointer.previous))
    ? pointer.previous
    : null;
  // @ai-start
  const suspects = suspectVersions(failed, pointer.previous);
  if (!restored && suspects.length === 0) return null;

  const quarantined = new Set(pointer.quarantinedVersions);
  const loadFailures = {...pointer.loadFailures};
  for (const key of suspects) {
    loadFailures[key] = (loadFailures[key] ?? 0) + 1;
    if (loadFailures[key] >= QUARANTINE_AFTER_FAILURES) quarantined.add(key);
    // @ai-end
  }

  await writePointerAtomically({
    schemaVersion: 1,
    active: restored,
    previous: null,
    pendingVerification: false,
    quarantinedVersions: [...quarantined],
    loadFailures, // @ai
  });

  await cleanupRelease(failed, restored);
  return restored ? toAssetPaths(restored) : null;
}

/**
 * All active Tilawa v5+ files (from `active.json` or legacy flat layout) at
 * their verified sizes, or null if not yet downloaded.
 */
export async function getV1Assets(
  tier: V1ModelTier = resolveV1Tier(),
): Promise<V1AssetPaths | null> {
  const pointer = await readRawPointer();
  if (pointer?.active && (await isReleaseIntact(pointer.active))) {
    return toAssetPaths(pointer.active);
  }
  const model = v1ModelForTier(tier);
  const modelPath = assetUri(model.file);
  const referencePath = assetUri(V1_REFERENCE.file);
  const verifierPath = assetUri(V1_VERIFIER.file);
  const ready =
    (await hasFile(modelPath, model.bytes)) &&
    (await hasFile(referencePath, V1_REFERENCE.bytes)) &&
    (await hasFile(verifierPath, V1_VERIFIER.bytes));
  return ready ? {modelPath, referencePath, verifierPath, tier} : null;
}

/**
 * Downloads what is missing for the bundled Tilawa v5 files directly into the
 * legacy flat layout (kept for backward compatibility and tests).
 * @param onProgress - Combined progress of all three files, 0 to 1
 */
export async function ensureV1Assets(
  onProgress: (progress: number) => void,
  tier: V1ModelTier = resolveV1Tier(),
): Promise<V1AssetPaths> {
  await FileSystem.makeDirectoryAsync(rootDirUri(), {intermediates: true});
  const model = v1ModelForTier(tier);
  const total = V1_REFERENCE.bytes + model.bytes + V1_VERIFIER.bytes;
  let referenceWritten = 0;
  let modelWritten = 0;

  await downloadTo(
    V1_REFERENCE.url,
    assetUri(V1_REFERENCE.file),
    V1_REFERENCE.bytes,
    n => {
      referenceWritten = n;
      onProgress(n / total);
    },
  );
  await downloadTo(model.url, assetUri(model.file), model.bytes, n => {
    modelWritten = n;
    onProgress((referenceWritten + n) / total);
  });
  await downloadTo(
    V1_VERIFIER.url,
    assetUri(V1_VERIFIER.file),
    V1_VERIFIER.bytes,
    n => onProgress((referenceWritten + modelWritten + n) / total),
  );
  // Best-effort cleanup of legacy v2 model file left from prior versions.
  await FileSystem.deleteAsync(assetUri(LEGACY_V2_MODEL_FILE), {
    idempotent: true,
  }).catch(() => undefined);
  return {
    modelPath: assetUri(model.file),
    referencePath: assetUri(V1_REFERENCE.file),
    verifierPath: assetUri(V1_VERIFIER.file),
    tier,
  };
}

export async function deleteV1Assets(): Promise<void> {
  await FileSystem.deleteAsync(rootDirUri(), {
    idempotent: true,
  });
}
