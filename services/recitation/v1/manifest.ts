import AsyncStorage from '@react-native-async-storage/async-storage';
import NetInfo from '@react-native-community/netinfo';

// ── Cloud OTA Recitation Model Manifest Client ───────────────────────────────
//
// Fetches `GET /v1/recitation/models` from bayaan-backend with ETag caching,
// soft TTL throttling, strict payload/host validation, and seamless offline
// fallback to the bundled Tilawa v5 manifest.

export type RecitationModelTier = 'full' | 'lite';

export type RecitationModelSlot =
  | 'full'
  | 'lite'
  | 'wordMicroscope'
  | 'tashkeel'
  | 'tajweed'
  | 'reference';

export type RecitationModelFormat =
  | 'onnx'
  | 'onnx-int8'
  | 'onnx-fp16'
  | 'onnx-fp32'
  | 'json';

export type RecitationModelFileRole =
  | 'acoustic'
  | 'encoder'
  | 'decoder'
  | 'ctc'
  | 'lm'
  | 'vocab'
  | 'reference'
  | 'verifier'
  | 'externalData'
  | 'config';

export type RecitationModelCapability =
  | 'follow-along'
  | 'memorization'
  | 'tashkeel'
  | 'tajweed';

export type RecitationLocalizedText = Record<string, string> & {en: string};

export interface RecitationModelFile {
  name: string;
  url: string;
  sha256: string;
  sizeBytes: number;
  role?: RecitationModelFileRole;
}

export interface RecitationModelEntry {
  id: string;
  slot: RecitationModelSlot;
  version: string;
  family: string;
  format: RecitationModelFormat;
  inventory?: string;
  minAppVersion?: string;
  minRuntimeVersion?: string;
  maxRuntimeVersion?: string;
  files: readonly RecitationModelFile[];
  totalSizeBytes: number;
  releaseNotes?: RecitationLocalizedText;
  capabilities?: readonly RecitationModelCapability[];
  license?: string;
  recommended: boolean;
  deprecated: boolean;
  publishedAt?: string;
}

export interface RecitationTierSelection {
  fullTierMinRamBytes: number;
}

export interface RecitationModelsManifest {
  schemaVersion: 1;
  defaultTier: RecitationModelTier;
  tierSelection: RecitationTierSelection;
  models: readonly RecitationModelEntry[];
}

export interface RecitationModelsManifestEnvelope
  extends RecitationModelsManifest {
  revision: number;
  source: 'database' | 'starter' | 'bundled';
  updatedAt: string;
}

export interface CachedRecitationManifest {
  manifest: RecitationModelsManifestEnvelope;
  etag: string | null;
  fetchedAt: number;
}

export const RECITATION_MANIFEST_STORAGE_KEY = 'recitation_model_manifest_v1';
export const DEFAULT_FULL_TIER_MIN_RAM_BYTES = 5_500_000_000;

/** Soft TTL between automatic background checks (6 hours). */
export const MANIFEST_SOFT_TTL_MS = 6 * 60 * 60 * 1000;
/** Minimum cooldown between forced network requests (5 minutes). */
export const MANIFEST_MIN_COOLDOWN_MS = 5 * 60 * 1000;
/** Network timeout so checks never hang recitation or settings UI. */
const MANIFEST_FETCH_TIMEOUT_MS = 5000;

const SLUG = /^[a-z0-9]+(?:-[a-z0-9]+)*$/;
const SEMVER =
  /^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(?:-([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?$/;
const SHA256 = /^[0-9a-f]{64}$/;
const SAFE_FILENAME = /^[a-zA-Z0-9][a-zA-Z0-9._-]{0,127}$/;

const VALID_TIERS = new Set<string>(['full', 'lite']);
const VALID_SLOTS = new Set<string>([
  'full',
  'lite',
  'wordMicroscope',
  'tashkeel',
  'tajweed',
  'reference',
]);

export const ALLOWED_MODEL_HOSTS: readonly string[] = [
  'github.com',
  'raw.githubusercontent.com',
  'objects.githubusercontent.com',
  'release-assets.githubusercontent.com',
  'tilawa.dev',
  'huggingface.co',
  'bayaan.app',
  'thebayaan.com',
];

export const ALLOWED_MODEL_HOST_SUFFIXES: readonly string[] = [
  '.bayaan.app',
  '.thebayaan.com',
  '.r2.dev',
];

export function isAllowedModelUrl(value: string): boolean {
  let parsed: URL;
  try {
    parsed = new URL(value);
  } catch {
    return false;
  }
  if (parsed.protocol !== 'https:') return false;
  if (parsed.username || parsed.password) return false;
  const host = parsed.hostname.toLowerCase();
  if (!host || host.endsWith('.')) return false;
  if (ALLOWED_MODEL_HOSTS.includes(host)) return true;
  return ALLOWED_MODEL_HOST_SUFFIXES.some(
    suffix => host.length > suffix.length && host.endsWith(suffix),
  );
}

const BUNDLED_REF_V3_FILE: RecitationModelFile = {
  name: 'ref-v3.json',
  role: 'reference',
  url: 'https://raw.githubusercontent.com/yazinsai/tilawa/v2.5.1/packages/tilawa-core/assets/ref-v3.json',
  sha256: '9e9cdfa8e6cf394306b0980d9a0db33040aa187fbb1ad2c797271eaf555ed077',
  sizeBytes: 8517268,
};

/**
 * Baked-in Tilawa v5 (@tilawa/core@2.5.1) manifest matching the backend starter
 * manifest byte-for-byte. Guarantees offline installs and unreachable backends
 * always resolve cleanly without waiting on the network.
 */
export const BUNDLED_RECITATION_MANIFEST: RecitationModelsManifestEnvelope = {
  schemaVersion: 1,
  revision: 0,
  source: 'bundled',
  updatedAt: '2026-12-26T00:00:00Z',
  defaultTier: 'full',
  tierSelection: {
    fullTierMinRamBytes: DEFAULT_FULL_TIER_MIN_RAM_BYTES,
  },
  models: [
    {
      id: 'tilawa-v5-full',
      slot: 'full',
      version: '5.0.0',
      family: 'tilawa-v3-multihead-int8',
      format: 'onnx-int8',
      inventory: 'tilawa-atomic-v3',
      minAppVersion: '2.4.0',
      minRuntimeVersion: '2.5.1',
      license: 'MIT',
      capabilities: ['follow-along', 'memorization'],
      recommended: true,
      deprecated: false,
      publishedAt: '2026-12-26T00:00:00Z',
      releaseNotes: {
        en: 'Tilawa v5 full acoustic model with improved recitation tracking and direct mistake confirmation.',
        ar: 'نموذج تلاوة v5 الكامل بدقة محسّنة لمتابعة التلاوة وتأكيد الأخطاء مباشرة.',
      },
      files: [
        {
          name: 'tilawa-v3-full-c16-l256-int8-1.onnx',
          role: 'acoustic',
          url: 'https://github.com/yazinsai/tilawa/releases/download/models-v3/tilawa-v3-full-c16-l256-int8-1.onnx',
          sha256:
            '411d8e8b2767953c456bb0fe1daa937b7de8631f8e88e8fbed647c3b09c4f6b0',
          sizeBytes: 68114094,
        },
        BUNDLED_REF_V3_FILE,
      ],
      totalSizeBytes: 68114094 + 8517268,
    },
    {
      id: 'tilawa-v5-lite',
      slot: 'lite',
      version: '5.0.0',
      family: 'tilawa-v3-multihead-int8',
      format: 'onnx-int8',
      inventory: 'tilawa-atomic-v3',
      minAppVersion: '2.4.0',
      minRuntimeVersion: '2.5.1',
      license: 'MIT',
      capabilities: ['follow-along', 'memorization'],
      recommended: true,
      deprecated: false,
      publishedAt: '2026-12-26T00:00:00Z',
      releaseNotes: {
        en: 'Tilawa v5 compact acoustic model optimized for devices with under 6 GB of RAM.',
        ar: 'نموذج تلاوة v5 الخفيف المُحسّن للأجهزة بذاكرة أقل من 6 غيغابايت.',
      },
      files: [
        {
          name: 'tilawa-v3-lite-c16-l256-int8-1.onnx',
          role: 'acoustic',
          url: 'https://github.com/yazinsai/tilawa/releases/download/models-v3/tilawa-v3-lite-c16-l256-int8-1.onnx',
          sha256:
            '532f6195f75e4801ce4f99797de891debc5dc6bde27d9cfc4d9a8ab87409533a',
          sizeBytes: 24869045,
        },
        BUNDLED_REF_V3_FILE,
      ],
      totalSizeBytes: 24869045 + 8517268,
    },
    {
      id: 'tilawa-v5-word-microscope',
      slot: 'wordMicroscope',
      version: '5.0.0',
      family: 'tilawa-microscope-v5-int8',
      format: 'onnx-int8',
      inventory: 'tilawa-atomic-v3',
      minAppVersion: '2.4.0',
      minRuntimeVersion: '2.5.1',
      license: 'MIT',
      capabilities: ['tashkeel', 'tajweed'],
      recommended: true,
      deprecated: false,
      publishedAt: '2026-12-26T00:00:00Z',
      releaseNotes: {
        en: 'Tilawa v5 word microscope verifier for Tashkeel (Beta) and Tajweed (Alpha) checking.',
        ar: 'نموذج التحقق الدقيق v5 لمراجعة التشكيل والتجويد.',
      },
      files: [
        {
          name: 'tilawa-v5-word-microscope-int8-1.onnx',
          role: 'verifier',
          url: 'https://github.com/yazinsai/tilawa/releases/download/models-v3/tilawa-v5-word-microscope-int8-1.onnx',
          sha256:
            '419d9d508b8898e015043e64611961d63cbcee956f963f965b62f63827058013',
          sizeBytes: 2293351,
        },
      ],
      totalSizeBytes: 2293351,
    },
  ],
};

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

function validateFile(raw: unknown): RecitationModelFile | null {
  if (!isRecord(raw)) return null;
  const {name, url, sha256, sizeBytes, role} = raw;
  if (
    typeof name !== 'string' ||
    !SAFE_FILENAME.test(name) ||
    name.includes('..')
  ) {
    return null;
  }
  if (typeof url !== 'string' || !isAllowedModelUrl(url)) return null;
  if (typeof sha256 !== 'string' || !SHA256.test(sha256)) return null;
  if (
    typeof sizeBytes !== 'number' ||
    !Number.isInteger(sizeBytes) ||
    sizeBytes <= 0 ||
    sizeBytes > 2_000_000_000
  ) {
    return null;
  }
  const file: RecitationModelFile = {name, url, sha256, sizeBytes};
  if (typeof role === 'string') {
    file.role = role as RecitationModelFileRole;
  }
  return file;
}

function validateLocalizedText(raw: unknown): RecitationLocalizedText | null {
  if (!isRecord(raw) || typeof raw.en !== 'string' || raw.en.trim() === '') {
    return null;
  }
  const out: Record<string, string> = {};
  for (const [k, v] of Object.entries(raw)) {
    if (typeof v === 'string' && v.trim().length > 0) {
      out[k] = v.trim();
    }
  }
  return out as RecitationLocalizedText;
}

function validateEntry(raw: unknown): RecitationModelEntry | null {
  if (!isRecord(raw)) return null;
  const {
    id,
    slot,
    version,
    family,
    format,
    inventory,
    minAppVersion,
    minRuntimeVersion,
    maxRuntimeVersion,
    files,
    totalSizeBytes,
    releaseNotes,
    capabilities,
    license,
    recommended,
    deprecated,
    publishedAt,
  } = raw;

  if (typeof id !== 'string' || !SLUG.test(id)) return null;
  if (typeof slot !== 'string' || !VALID_SLOTS.has(slot)) return null;
  if (typeof version !== 'string' || !SEMVER.test(version)) return null;
  if (typeof family !== 'string' || !SLUG.test(family)) return null;
  if (inventory !== undefined && (typeof inventory !== 'string' || !SLUG.test(inventory))) {
    return null;
  }
  if (
    minAppVersion !== undefined &&
    (typeof minAppVersion !== 'string' || !SEMVER.test(minAppVersion))
  ) {
    return null;
  }
  if (
    minRuntimeVersion !== undefined &&
    (typeof minRuntimeVersion !== 'string' || !SEMVER.test(minRuntimeVersion))
  ) {
    return null;
  }
  if (
    maxRuntimeVersion !== undefined &&
    (typeof maxRuntimeVersion !== 'string' || !SEMVER.test(maxRuntimeVersion))
  ) {
    return null;
  }
  if (!Array.isArray(files) || files.length === 0 || files.length > 32) {
    return null;
  }

  const parsedFiles: RecitationModelFile[] = [];
  const seenNames = new Set<string>();
  let sumBytes = 0;
  for (const rawFile of files) {
    const file = validateFile(rawFile);
    if (!file || seenNames.has(file.name)) return null;
    seenNames.add(file.name);
    sumBytes += file.sizeBytes;
    parsedFiles.push(file);
  }

  if (
    typeof totalSizeBytes !== 'number' ||
    !Number.isInteger(totalSizeBytes) ||
    totalSizeBytes !== sumBytes
  ) {
    return null;
  }

  const isRecommended = recommended === true;
  const isDeprecated = deprecated === true;
  if (isRecommended && isDeprecated) return null;

  let parsedNotes: RecitationLocalizedText | undefined;
  if (releaseNotes !== undefined) {
    const valid = validateLocalizedText(releaseNotes);
    if (!valid) return null;
    parsedNotes = valid;
  }

  return {
    id,
    slot: slot as RecitationModelSlot,
    version,
    family,
    format:
      typeof format === 'string'
        ? (format as RecitationModelFormat)
        : 'onnx-int8',
    ...(inventory !== undefined ? {inventory} : {}),
    ...(minAppVersion !== undefined ? {minAppVersion} : {}),
    ...(minRuntimeVersion !== undefined ? {minRuntimeVersion} : {}),
    ...(maxRuntimeVersion !== undefined ? {maxRuntimeVersion} : {}),
    files: parsedFiles,
    totalSizeBytes,
    ...(parsedNotes ? {releaseNotes: parsedNotes} : {}),
    ...(Array.isArray(capabilities)
      ? {capabilities: capabilities as RecitationModelCapability[]}
      : {}),
    ...(typeof license === 'string' ? {license} : {}),
    recommended: isRecommended,
    deprecated: isDeprecated,
    ...(typeof publishedAt === 'string' ? {publishedAt} : {}),
  };
}

/**
 * Validates an untrusted backend JSON payload into a safe manifest envelope.
 * Returns null if schemaVersion, URLs, SHA-256 digests, or byte totals are invalid.
 */
export function validateRecitationManifest(
  raw: unknown,
): RecitationModelsManifestEnvelope | null {
  if (!isRecord(raw)) return null;
  if (raw.schemaVersion !== 1) return null;

  const defaultTier =
    typeof raw.defaultTier === 'string' && VALID_TIERS.has(raw.defaultTier)
      ? (raw.defaultTier as RecitationModelTier)
      : 'full';

  let fullTierMinRamBytes = DEFAULT_FULL_TIER_MIN_RAM_BYTES;
  if (isRecord(raw.tierSelection)) {
    const threshold = raw.tierSelection.fullTierMinRamBytes;
    if (
      typeof threshold !== 'number' ||
      !Number.isInteger(threshold) ||
      threshold <= 0 ||
      threshold > 64_000_000_000
    ) {
      return null;
    }
    fullTierMinRamBytes = threshold;
  }

  if (!Array.isArray(raw.models) || raw.models.length === 0 || raw.models.length > 100) {
    return null;
  }

  const parsedModels: RecitationModelEntry[] = [];
  const seenIdVersion = new Set<string>();
  for (const rawModel of raw.models) {
    const entry = validateEntry(rawModel);
    if (!entry) return null;
    const key = `${entry.id}@${entry.version}`;
    if (seenIdVersion.has(key)) return null;
    seenIdVersion.add(key);
    parsedModels.push(entry);
  }

  const source =
    raw.source === 'database' ||
    raw.source === 'starter' ||
    raw.source === 'bundled'
      ? raw.source
      : 'database';
  const revision =
    typeof raw.revision === 'number' &&
    Number.isInteger(raw.revision) &&
    raw.revision >= 0
      ? raw.revision
      : 0;
  const updatedAt =
    typeof raw.updatedAt === 'string'
      ? raw.updatedAt
      : BUNDLED_RECITATION_MANIFEST.updatedAt;

  return {
    schemaVersion: 1,
    revision,
    source,
    updatedAt,
    defaultTier,
    tierSelection: {fullTierMinRamBytes},
    models: parsedModels,
  };
}

let memoryCache: CachedRecitationManifest | null = null;
let inFlightFetch: Promise<RecitationModelsManifestEnvelope> | null = null;

async function loadCachedManifest(): Promise<CachedRecitationManifest | null> {
  if (memoryCache) return memoryCache;
  try {
    const raw = await AsyncStorage.getItem(RECITATION_MANIFEST_STORAGE_KEY);
    if (!raw) return null;
    const parsed = JSON.parse(raw) as Partial<CachedRecitationManifest>;
    const valid = validateRecitationManifest(parsed?.manifest);
    if (!valid || typeof parsed.fetchedAt !== 'number') return null;
    memoryCache = {
      manifest: valid,
      etag: typeof parsed.etag === 'string' ? parsed.etag : null,
      fetchedAt: parsed.fetchedAt,
    };
    return memoryCache;
  } catch {
    return null;
  }
}

async function saveCachedManifest(entry: CachedRecitationManifest): Promise<void> {
  memoryCache = entry;
  try {
    await AsyncStorage.setItem(
      RECITATION_MANIFEST_STORAGE_KEY,
      JSON.stringify(entry),
    );
  } catch {
    // Non-fatal: in-memory cache still holds the latest manifest.
  }
}

/** Returns the cached manifest from memory/AsyncStorage, or the bundled v5 fallback. */
export async function getCachedRecitationManifest(): Promise<RecitationModelsManifestEnvelope> {
  const cached = await loadCachedManifest();
  return cached?.manifest ?? BUNDLED_RECITATION_MANIFEST;
}

export interface FetchManifestOptions {
  /** Bypass the 6-hour soft TTL (still respects the 5-minute network cooldown unless `bypassCooldown` is set). */
  force?: boolean;
  /** Bypass the 5-minute network cooldown (used for explicit retries and tests). */
  bypassCooldown?: boolean;
  now?: number;
}

/**
 * Fetches the cloud recitation model manifest with ETag `304` support, soft
 * TTL throttling, offline detection, and safe fallback to cache / bundled v5.
 * Never throws.
 */
export async function fetchRecitationModelManifest(
  opts: FetchManifestOptions = {},
): Promise<RecitationModelsManifestEnvelope> {
  const now = opts.now ?? Date.now();
  const cached = await loadCachedManifest();

  if (cached) {
    const ageMs = now - cached.fetchedAt;
    if (!opts.force && ageMs >= 0 && ageMs < MANIFEST_SOFT_TTL_MS) {
      return cached.manifest;
    }
    if (
      opts.force &&
      !opts.bypassCooldown &&
      ageMs >= 0 &&
      ageMs < MANIFEST_MIN_COOLDOWN_MS
    ) {
      return cached.manifest;
    }
  }

  const apiUrl = process.env.EXPO_PUBLIC_BAYAAN_API_URL?.replace(/\/+$/, '');
  if (!apiUrl) {
    return cached?.manifest ?? BUNDLED_RECITATION_MANIFEST;
  }

  if (inFlightFetch) return inFlightFetch;

  const run = (async (): Promise<RecitationModelsManifestEnvelope> => {
    try {
      const net = await NetInfo.fetch();
      if (net.isConnected === false) {
        return cached?.manifest ?? BUNDLED_RECITATION_MANIFEST;
      }

      const headers: Record<string, string> = {
        Accept: 'application/json',
      };
      const apiKey = process.env.EXPO_PUBLIC_BAYAAN_API_KEY;
      if (apiKey) {
        headers.Authorization = `Bearer ${apiKey}`;
      }
      if (cached?.etag) {
        headers['If-None-Match'] = cached.etag;
      }

      const controller = new AbortController();
      const timeout = setTimeout(
        () => controller.abort(),
        MANIFEST_FETCH_TIMEOUT_MS,
      );
      let response: Response;
      try {
        response = await fetch(`${apiUrl}/v1/recitation/models`, {
          method: 'GET',
          headers,
          signal: controller.signal,
        });
      } finally {
        clearTimeout(timeout);
      }

      if (response.status === 304 && cached) {
        const refreshed: CachedRecitationManifest = {
          manifest: cached.manifest,
          etag: response.headers.get('ETag') ?? cached.etag,
          fetchedAt: now,
        };
        await saveCachedManifest(refreshed);
        return cached.manifest;
      }

      if (!response.ok) {
        return cached?.manifest ?? BUNDLED_RECITATION_MANIFEST;
      }

      const body = (await response.json()) as {data?: unknown};
      const valid = validateRecitationManifest(body?.data);
      if (!valid) {
        console.warn('[recitation] ignoring invalid cloud model manifest');
        return cached?.manifest ?? BUNDLED_RECITATION_MANIFEST;
      }

      const entry: CachedRecitationManifest = {
        manifest: valid,
        etag: response.headers.get('ETag') ?? null,
        fetchedAt: now,
      };
      await saveCachedManifest(entry);
      return valid;
    } catch {
      return cached?.manifest ?? BUNDLED_RECITATION_MANIFEST;
    }
  })();

  inFlightFetch = run;
  try {
    return await run;
  } finally {
    if (inFlightFetch === run) inFlightFetch = null;
  }
}

/** Clears the in-memory manifest cache (for Jest tests). */
export function resetManifestCacheForTests(): void {
  memoryCache = null;
  inFlightFetch = null;
}
