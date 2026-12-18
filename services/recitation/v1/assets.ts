import * as Device from 'expo-device';
import * as FileSystem from 'expo-file-system/legacy';

// The files Tilawa v5 (@tilawa/core@2.5.1) needs, downloaded by the app itself
// rather than by the SDK: its default storage on React Native keeps the model
// in memory only (a fresh download every launch). Pinned MIT-licensed files at
// fixed GitHub release/tag URLs, checked by exact byte length (and SHA-256
// documented for verification tests).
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
  verifierPath: string;
  tier: V1ModelTier;
}

function assetUri(file: string): string {
  return `${FileSystem.documentDirectory}${ASSET_DIR}${file}`;
}

async function hasFile(uri: string, bytes: number): Promise<boolean> {
  const info = await FileSystem.getInfoAsync(uri);
  return info.exists && !info.isDirectory && info.size === bytes;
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

/** All three Tilawa v5 files (reference, acoustic model, word verifier) at their pinned sizes, or null. */
export async function getV1Assets(
  tier: V1ModelTier = resolveV1Tier(),
): Promise<V1AssetPaths | null> {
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
 * Downloads what is missing for Tilawa v5: ref-v3 (2.5.1), the device's
 * acoustic tier (v3 full or lite), and the 2.3 MB V5 word verifier.
 * @param onProgress - Combined progress of all three files, 0 to 1
 */
export async function ensureV1Assets(
  onProgress: (progress: number) => void,
  tier: V1ModelTier = resolveV1Tier(),
): Promise<V1AssetPaths> {
  await FileSystem.makeDirectoryAsync(
    `${FileSystem.documentDirectory}${ASSET_DIR}`,
    {intermediates: true},
  );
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
  await FileSystem.deleteAsync(`${FileSystem.documentDirectory}${ASSET_DIR}`, {
    idempotent: true,
  });
}
