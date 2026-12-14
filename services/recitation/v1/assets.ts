import * as FileSystem from 'expo-file-system/legacy';
import {ensureSecondLookModel} from '../recitationAssets';

// The files Tilawa 2.1 needs, downloaded by the app itself rather than by the SDK:
// its default storage on React Native keeps the model in memory only (a fresh
// download every launch) and checks no checksum. Pinned files at fixed URLs, checked
// by size as the 0.4 files are. The SDK is then handed the model and the reference,
// so it fetches nothing.
//
// - The listener, tilawa-v2-full-c16-l128-int8 (the full tier; React Native's `auto`
//   would pick the lite one): CC BY 4.0, from Tilawa's models-v2 release.
// - Its Quran reference, ref-v3 (Tanzil text through quran-transcript), from the
//   v2.1.0 tag. It names the words that marks and places point at.
//
// The second look's model (quran-asr-small) checks every mark this engine raises,
// so it is part of this download too.

export const V1_MODEL = {
  url: 'https://github.com/yazinsai/tilawa/releases/download/models-v2/tilawa-v2-full-c16-l128-int8-1.onnx',
  file: 'tilawa-v2-full-c16-l128-int8-1.onnx',
  bytes: 67805289,
  sha256: '755f72bd74d7a1867823ad1a5849c04439454a0fbf571713a49168a01c157f8a',
} as const;

export const V1_REFERENCE = {
  url: 'https://raw.githubusercontent.com/yazinsai/tilawa/v2.1.0/packages/tilawa-core/assets/ref-v3.json',
  file: 'ref-v3.json',
  bytes: 8517218,
  sha256: 'e99a307aec4fd5d5d5bf8f3ad0d9dcb7f6f92c92f3e98c56a0ece874482d1c37',
} as const;

const ASSET_DIR = 'recitation/v1/';

/** Tilawa 2.1's two files, as the UI states them (the second model comes on top). */
export const V1_DOWNLOAD_MB = Math.round(
  (V1_MODEL.bytes + V1_REFERENCE.bytes) / 1e6,
);

export interface V1AssetPaths {
  modelPath: string;
  referencePath: string;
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

/** Both of Tilawa 1.0's files at their pinned sizes, or null. */
export async function getV1Assets(): Promise<V1AssetPaths | null> {
  const modelPath = assetUri(V1_MODEL.file);
  const referencePath = assetUri(V1_REFERENCE.file);
  const ready =
    (await hasFile(modelPath, V1_MODEL.bytes)) &&
    (await hasFile(referencePath, V1_REFERENCE.bytes));
  return ready ? {modelPath, referencePath} : null;
}

/**
 * Downloads what is missing: the reference and the listener. The second look's
 * model is started beside them but never waited on.
 * @param onProgress - Progress of Tilawa's two files, 0 to 1
 */
export async function ensureV1Assets(
  onProgress: (progress: number) => void,
): Promise<V1AssetPaths> {
  await FileSystem.makeDirectoryAsync(
    `${FileSystem.documentDirectory}${ASSET_DIR}`,
    {intermediates: true},
  );
  const total = V1_REFERENCE.bytes + V1_MODEL.bytes;
  let referenceWritten = 0;
  await downloadTo(
    V1_REFERENCE.url,
    assetUri(V1_REFERENCE.file),
    V1_REFERENCE.bytes,
    n => {
      referenceWritten = n;
      onProgress(n / total);
    },
  );
  await downloadTo(V1_MODEL.url, assetUri(V1_MODEL.file), V1_MODEL.bytes, n =>
    onProgress((referenceWritten + n) / total),
  );
  // @ai: the second model is started, not awaited. Its host can stall or fail, and
  // the follower works without it (its marks stay hidden until it arrives; the
  // second look fetches it again on its first check).
  ensureSecondLookModel().catch(error => {
    console.warn('[recitation] could not download the second model', error);
  });
  return {
    modelPath: assetUri(V1_MODEL.file),
    referencePath: assetUri(V1_REFERENCE.file),
  };
}

export async function deleteV1Assets(): Promise<void> {
  await FileSystem.deleteAsync(`${FileSystem.documentDirectory}${ASSET_DIR}`, {
    idempotent: true,
  });
}
