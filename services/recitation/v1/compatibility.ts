import Constants from 'expo-constants';
import * as Device from 'expo-device';
import {SDK_VERSION} from '@tilawa/core-v1';
import {
  BUNDLED_RECITATION_MANIFEST,
  type RecitationLocalizedText,
  type RecitationModelEntry,
  type RecitationModelFile,
  type RecitationModelsManifest,
  type RecitationModelSlot,
  type RecitationModelTier,
} from './manifest';

// ── Runtime Compatibility & Update Detection ─────────────────────────────────
//
// Decides which entries from a multi-version cloud manifest can safely run on
// this binary's ONNX Runtime + @tilawa/core-v1 SDK, selects the best full/lite
// plan for the device's RAM, and computes exact delta download sizes.

const SEMVER =
  /^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(?:-([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?$/;

export interface RuntimeCompatibilityEnv {
  appVersion: string;
  runtimeVersion: string;
  supportedFamilies: readonly string[];
  requiredInventory?: string;
}

function normalizeSemver(raw: string | undefined, fallback: string): string {
  if (typeof raw === 'string' && SEMVER.test(raw.trim())) {
    return raw.trim();
  }
  return fallback;
}

/**
 * Compiled capabilities of this app binary. Future v6/v7 entries that require a
 * newer ONNX graph family, phoneme inventory, or `@tilawa/core-v1` runtime
 * coexist safely in the cloud manifest without affecting this binary.
 */
export function getLocalRuntimeEnv(): RuntimeCompatibilityEnv {
  return {
    appVersion: normalizeSemver(Constants.expoConfig?.version, '3.0.0'),
    runtimeVersion: normalizeSemver(SDK_VERSION, '2.5.1'),
    supportedFamilies: [
      'tilawa-v3-multihead-int8',
      'tilawa-microscope-v5-int8',
    ],
    requiredInventory: 'tilawa-atomic-v3',
  };
}

/**
 * Compares two SemVer 2.0.0 strings (major.minor.patch[-prerelease]).
 * Returns -1 when a < b, 0 when a === b, 1 when a > b.
 */
export function compareSemver(a: string, b: string): number {
  const matchA = SEMVER.exec(a);
  const matchB = SEMVER.exec(b);
  if (!matchA || !matchB) {
    throw new Error(`Invalid semver comparison: "${a}" vs "${b}"`);
  }

  for (let i = 1; i <= 3; i++) {
    const diff = Number(matchA[i]) - Number(matchB[i]);
    if (diff !== 0) return diff < 0 ? -1 : 1;
  }

  const preA = matchA[4];
  const preB = matchB[4];
  if (preA === preB) return 0;
  if (preA === undefined) return 1;
  if (preB === undefined) return -1;

  const partsA = preA.split('.');
  const partsB = preB.split('.');
  const len = Math.max(partsA.length, partsB.length);
  for (let i = 0; i < len; i++) {
    const pa = partsA[i];
    const pb = partsB[i];
    if (pa === undefined) return -1;
    if (pb === undefined) return 1;
    if (pa === pb) continue;

    const numA = /^\d+$/.test(pa);
    const numB = /^\d+$/.test(pb);
    if (numA && numB) return Number(pa) < Number(pb) ? -1 : 1;
    if (numA) return -1;
    if (numB) return 1;
    return pa < pb ? -1 : 1;
  }
  return 0;
}

export function quarantineKey(id: string, version: string): string {
  return `${id}@${version}`;
}

export function isModelCompatible(
  entry: RecitationModelEntry,
  env: RuntimeCompatibilityEnv,
  quarantined?: ReadonlySet<string>,
): boolean {
  if (entry.deprecated) return false;
  if (quarantined?.has(quarantineKey(entry.id, entry.version))) return false;
  if (!env.supportedFamilies.includes(entry.family)) return false;
  if (
    env.requiredInventory &&
    entry.inventory &&
    entry.inventory !== env.requiredInventory
  ) {
    return false;
  }
  if (
    entry.minAppVersion &&
    compareSemver(env.appVersion, entry.minAppVersion) < 0
  ) {
    return false;
  }
  if (
    entry.minRuntimeVersion &&
    compareSemver(env.runtimeVersion, entry.minRuntimeVersion) < 0
  ) {
    return false;
  }
  if (
    entry.maxRuntimeVersion &&
    compareSemver(env.runtimeVersion, entry.maxRuntimeVersion) > 0
  ) {
    return false;
  }
  return true;
}

/**
 * Picks the best compatible model for a given slot: highest SemVer first,
 * breaking ties in favor of `recommended: true`, then deterministic id order.
 */
export function selectLatestCompatibleModel(
  models: readonly RecitationModelEntry[],
  slot: RecitationModelSlot,
  env: RuntimeCompatibilityEnv,
  quarantined?: ReadonlySet<string>,
): RecitationModelEntry | null {
  const compatible = models.filter(
    entry =>
      entry.slot === slot && isModelCompatible(entry, env, quarantined),
  );
  if (compatible.length === 0) return null;
  compatible.sort((a, b) => {
    const cmp = compareSemver(b.version, a.version);
    if (cmp !== 0) return cmp;
    if (a.recommended !== b.recommended) return a.recommended ? -1 : 1;
    return a.id.localeCompare(b.id);
  });
  return compatible[0]!;
}

export interface DeviceModelPlan {
  tier: RecitationModelTier;
  bundleVersion: string;
  acoustic: RecitationModelEntry;
  acousticFile: RecitationModelFile;
  referenceFile: RecitationModelFile;
  verifier: RecitationModelEntry | null;
  verifierFile: RecitationModelFile | null;
  totalSizeBytes: number;
  releaseNotes?: RecitationLocalizedText;
}

export interface ResolvePlanOptions {
  totalMemoryBytes?: number | null;
  tierOverride?: RecitationModelTier;
  env?: RuntimeCompatibilityEnv;
  quarantined?: ReadonlySet<string>;
}

function findAcousticFile(entry: RecitationModelEntry): RecitationModelFile | null {
  return (
    entry.files.find(f => f.role === 'acoustic') ??
    entry.files.find(f => f.name.endsWith('.onnx')) ??
    null
  );
}

function findReferenceFile(
  entry: RecitationModelEntry,
  manifest: RecitationModelsManifest,
  env: RuntimeCompatibilityEnv,
  quarantined?: ReadonlySet<string>,
): RecitationModelFile | null {
  const inline =
    entry.files.find(f => f.role === 'reference') ??
    entry.files.find(f => f.name.endsWith('.json'));
  if (inline) return inline;

  const refEntry = selectLatestCompatibleModel(
    manifest.models,
    'reference',
    env,
    quarantined,
  );
  if (refEntry) {
    const file =
      refEntry.files.find(f => f.role === 'reference') ??
      refEntry.files.find(f => f.name.endsWith('.json')) ??
      refEntry.files[0];
    if (file) return file;
  }

  // Fallback to the bundled reference file matching the same inventory.
  const bundledAcoustic = BUNDLED_RECITATION_MANIFEST.models.find(
    m => m.slot === 'full',
  );
  return bundledAcoustic?.files.find(f => f.role === 'reference') ?? null;
}

function findVerifierFile(
  entry: RecitationModelEntry | null,
): RecitationModelFile | null {
  if (!entry) return null;
  return (
    entry.files.find(f => f.role === 'verifier') ??
    entry.files.find(f => f.name.endsWith('.onnx')) ??
    null
  );
}

export function resolveTierForManifest(
  manifest: RecitationModelsManifest,
  totalMemoryBytes: number | null | undefined = Device.totalMemory,
): RecitationModelTier {
  if (typeof totalMemoryBytes === 'number' && totalMemoryBytes > 0) {
    return totalMemoryBytes >= manifest.tierSelection.fullTierMinRamBytes
      ? 'full'
      : 'lite';
  }
  return manifest.defaultTier;
}

/**
 * Resolves the concrete set of acoustic, reference, and verifier files this
 * device should install or update to from `manifest`, safely falling back to
 * the bundled Tilawa v5 entries if no compatible cloud entry exists.
 */
export function resolveDeviceModelPlan(
  manifest: RecitationModelsManifest,
  opts: ResolvePlanOptions = {},
): DeviceModelPlan {
  const env = opts.env ?? getLocalRuntimeEnv();
  const quarantined = opts.quarantined;
  const tier =
    opts.tierOverride ?? resolveTierForManifest(manifest, opts.totalMemoryBytes);

  let acoustic = selectLatestCompatibleModel(
    manifest.models,
    tier,
    env,
    quarantined,
  );
  let acousticFile = acoustic ? findAcousticFile(acoustic) : null;
  let referenceFile = acoustic
    ? findReferenceFile(acoustic, manifest, env, quarantined)
    : null;

  if (!acoustic || !acousticFile || !referenceFile) {
    const fallback = BUNDLED_RECITATION_MANIFEST.models.find(
      m => m.slot === tier,
    )!;
    acoustic = fallback;
    acousticFile = findAcousticFile(fallback)!;
    referenceFile = findReferenceFile(
      fallback,
      BUNDLED_RECITATION_MANIFEST,
      env,
    )!;
  }

  let verifier = selectLatestCompatibleModel(
    manifest.models,
    'wordMicroscope',
    env,
    quarantined,
  );
  if (
    verifier &&
    verifier.inventory &&
    acoustic.inventory &&
    verifier.inventory !== acoustic.inventory
  ) {
    verifier = null;
  }
  let verifierFile = findVerifierFile(verifier);
  if (!verifier || !verifierFile) {
    const fallbackVerifier =
      BUNDLED_RECITATION_MANIFEST.models.find(
        m => m.slot === 'wordMicroscope',
      ) ?? null;
    if (
      fallbackVerifier &&
      (!fallbackVerifier.inventory ||
        !acoustic.inventory ||
        fallbackVerifier.inventory === acoustic.inventory) &&
      !quarantined?.has(
        quarantineKey(fallbackVerifier.id, fallbackVerifier.version),
      )
    ) {
      verifier = fallbackVerifier;
      verifierFile = findVerifierFile(fallbackVerifier);
    } else {
      verifier = null;
      verifierFile = null;
    }
  }

  const bundleVersion =
    verifier && compareSemver(verifier.version, acoustic.version) > 0
      ? verifier.version
      : acoustic.version;

  const totalSizeBytes =
    acousticFile.sizeBytes +
    referenceFile.sizeBytes +
    (verifierFile ? verifierFile.sizeBytes : 0);

  const releaseNotes =
    verifier && compareSemver(verifier.version, acoustic.version) > 0
      ? (verifier.releaseNotes ?? acoustic.releaseNotes)
      : (acoustic.releaseNotes ?? verifier?.releaseNotes);

  return {
    tier,
    bundleVersion,
    acoustic,
    acousticFile,
    referenceFile,
    verifier,
    verifierFile,
    totalSizeBytes,
    ...(releaseNotes ? {releaseNotes} : {}),
  };
}

export interface InstalledFileFingerprint {
  name: string;
  sizeBytes: number;
  sha256: string;
}

export interface InstalledModelSnapshot {
  tier: RecitationModelTier;
  bundleVersion: string;
  acoustic: {
    id: string;
    version: string;
    file: InstalledFileFingerprint;
    reference: InstalledFileFingerprint;
  };
  verifier: {
    id: string;
    version: string;
    file: InstalledFileFingerprint;
  } | null;
}

export interface RecitationModelUpdateInfo {
  installedVersion: string;
  targetVersion: string;
  downloadBytes: number;
  downloadMb: number;
  releaseNotes?: RecitationLocalizedText;
  plan: DeviceModelPlan;
}

function sameFile(
  target: RecitationModelFile,
  installed: InstalledFileFingerprint | undefined,
): boolean {
  return (
    !!installed &&
    installed.sizeBytes === target.sizeBytes &&
    installed.sha256 === target.sha256
  );
}

/**
 * Determines whether `plan` represents a genuine update over `installed` and
 * computes the exact delta download size (reusing unchanged verified files such
 * as `ref-v3.json` or unchanged acoustic/verifier weights).
 */
export function detectModelUpdate(
  installed: InstalledModelSnapshot | null,
  plan: DeviceModelPlan,
  quarantined?: ReadonlySet<string>,
): RecitationModelUpdateInfo | null {
  if (!installed) return null;

  if (quarantined?.has(quarantineKey(plan.acoustic.id, plan.acoustic.version))) {
    return null;
  }
  if (
    plan.verifier &&
    quarantined?.has(quarantineKey(plan.verifier.id, plan.verifier.version))
  ) {
    return null;
  }

  const acousticCmp = compareSemver(
    plan.acoustic.version,
    installed.acoustic.version,
  );
  // Never downgrade acoustic weights automatically unless the installed version was quarantined.
  const installedAcousticQuarantined = quarantined?.has(
    quarantineKey(installed.acoustic.id, installed.acoustic.version),
  );
  if (acousticCmp < 0 && !installedAcousticQuarantined) {
    return null;
  }

  const acousticChanged =
    acousticCmp > 0 ||
    (acousticCmp === 0 &&
      (plan.acoustic.id !== installed.acoustic.id ||
        !sameFile(plan.acousticFile, installed.acoustic.file) ||
        !sameFile(plan.referenceFile, installed.acoustic.reference)));

  let verifierChanged = false;
  if (plan.verifier && plan.verifierFile) {
    if (!installed.verifier) {
      verifierChanged = true;
    } else {
      const verifierCmp = compareSemver(
        plan.verifier.version,
        installed.verifier.version,
      );
      if (verifierCmp > 0) {
        verifierChanged = true;
      } else if (
        verifierCmp === 0 &&
        (plan.verifier.id !== installed.verifier.id ||
          !sameFile(plan.verifierFile, installed.verifier.file))
      ) {
        verifierChanged = true;
      }
    }
  }

  if (!acousticChanged && !verifierChanged) return null;

  const installedFiles: InstalledFileFingerprint[] = [
    installed.acoustic.file,
    installed.acoustic.reference,
    ...(installed.verifier ? [installed.verifier.file] : []),
  ];

  const targetFiles: RecitationModelFile[] = [
    plan.referenceFile,
    plan.acousticFile,
    ...(plan.verifierFile ? [plan.verifierFile] : []),
  ];

  let downloadBytes = 0;
  for (const target of targetFiles) {
    const alreadyPresent = installedFiles.some(f => sameFile(target, f));
    if (!alreadyPresent) {
      downloadBytes += target.sizeBytes;
    }
  }

  // If every single byte is already verified on disk, there is nothing to update.
  if (downloadBytes === 0 && !acousticChanged && !verifierChanged) {
    return null;
  }

  const releaseNotes =
    verifierChanged && !acousticChanged
      ? (plan.verifier?.releaseNotes ?? plan.releaseNotes)
      : (plan.acoustic.releaseNotes ?? plan.releaseNotes);

  return {
    installedVersion: installed.bundleVersion,
    targetVersion: plan.bundleVersion,
    downloadBytes,
    downloadMb: Math.max(1, Math.round(downloadBytes / 1e6)),
    ...(releaseNotes ? {releaseNotes} : {}),
    plan,
  };
}

/** Picks the best localized release note for `language` (falling back to English). */
export function localizedReleaseNote(
  notes: RecitationLocalizedText | undefined,
  language: string,
): string | null {
  if (!notes) return null;
  const exact = notes[language];
  if (exact) return exact;
  const base = language.split('-')[0];
  if (base && notes[base]) return notes[base];
  return notes.en ?? null;
}
