import {
  compareSemver,
  detectModelUpdate,
  isModelCompatible,
  localizedReleaseNote,
  quarantineKey,
  resolveDeviceModelPlan,
  selectLatestCompatibleModel,
  type InstalledModelSnapshot,
  type RuntimeCompatibilityEnv,
} from '../compatibility';
import {
  BUNDLED_RECITATION_MANIFEST,
  type RecitationModelEntry,
  type RecitationModelsManifest,
} from '../manifest';

const V5_ENV: RuntimeCompatibilityEnv = {
  appVersion: '3.0.0',
  runtimeVersion: '2.5.1',
  supportedFamilies: [
    'tilawa-v3-multihead-int8',
    'tilawa-microscope-v5-int8',
  ],
  requiredInventory: 'tilawa-atomic-v3',
};

const V6_ENV: RuntimeCompatibilityEnv = {
  appVersion: '3.2.0',
  runtimeVersion: '3.0.0',
  supportedFamilies: [
    'tilawa-v3-multihead-int8',
    'tilawa-v6-multihead-int8',
    'tilawa-microscope-v5-int8',
  ],
  requiredInventory: 'tilawa-atomic-v4',
};

const REF_V3 = BUNDLED_RECITATION_MANIFEST.models[0].files[1];
const FULL_V5 = BUNDLED_RECITATION_MANIFEST.models[0];
const LITE_V5 = BUNDLED_RECITATION_MANIFEST.models[1];
const VERIFIER_V5 = BUNDLED_RECITATION_MANIFEST.models[2];

function makeInstalledV5(tier: 'full' | 'lite' = 'full'): InstalledModelSnapshot {
  const acoustic = tier === 'full' ? FULL_V5 : LITE_V5;
  return {
    tier,
    bundleVersion: '5.0.0',
    acoustic: {
      id: acoustic.id,
      version: acoustic.version,
      file: {
        name: acoustic.files[0].name,
        sizeBytes: acoustic.files[0].sizeBytes,
        sha256: acoustic.files[0].sha256,
      },
      reference: {
        name: REF_V3.name,
        sizeBytes: REF_V3.sizeBytes,
        sha256: REF_V3.sha256,
      },
    },
    verifier: {
      id: VERIFIER_V5.id,
      version: VERIFIER_V5.version,
      file: {
        name: VERIFIER_V5.files[0].name,
        sizeBytes: VERIFIER_V5.files[0].sizeBytes,
        sha256: VERIFIER_V5.files[0].sha256,
      },
    },
  };
}

describe('compareSemver', () => {
  it('orders major, minor, patch, and prerelease versions accurately', () => {
    expect(compareSemver('5.0.0', '5.0.0')).toBe(0);
    expect(compareSemver('5.0.0', '5.1.0')).toBe(-1);
    expect(compareSemver('6.0.0', '5.9.9')).toBe(1);
    expect(compareSemver('6.0.0-beta.2', '6.0.0-beta.10')).toBe(-1);
    expect(compareSemver('6.0.0-beta.1', '6.0.0')).toBe(-1);
    expect(compareSemver('6.0.0', '6.0.0-beta.1')).toBe(1);
  });
});

describe('multi-version compatibility & tier resolution', () => {
  const v51Full: RecitationModelEntry = {
    ...FULL_V5,
    version: '5.1.0',
    releaseNotes: {
      en: 'Improved surah-edge accuracy and reduced false flags.',
      ar: 'تحسين الدقة وتقليل التنبيهات غير الصحيحة.',
    },
    files: [
      {
        ...FULL_V5.files[0],
        name: 'tilawa-v3-full-c16-l256-int8-2.onnx',
        url: 'https://cdn.thebayaan.com/models/tilawa-v3-full-2.onnx',
        sha256: 'a'.repeat(64),
        sizeBytes: 67_000_000,
      },
      REF_V3,
    ],
    totalSizeBytes: 67_000_000 + REF_V3.sizeBytes,
  };

  const v6Full: RecitationModelEntry = {
    ...FULL_V5,
    id: 'tilawa-v6-full',
    version: '6.0.0',
    family: 'tilawa-v6-multihead-int8',
    inventory: 'tilawa-atomic-v4',
    minAppVersion: '3.2.0',
    minRuntimeVersion: '3.0.0',
    files: [
      {
        ...FULL_V5.files[0],
        name: 'tilawa-v6-full.onnx',
        url: 'https://cdn.thebayaan.com/models/tilawa-v6-full.onnx',
        sha256: 'b'.repeat(64),
        sizeBytes: 72_000_000,
      },
      {
        ...REF_V3,
        name: 'ref-v4.json',
        url: 'https://cdn.thebayaan.com/models/ref-v4.json',
        sha256: 'c'.repeat(64),
        sizeBytes: 9_000_000,
      },
    ],
    totalSizeBytes: 72_000_000 + 9_000_000,
  };

  const multiManifest: RecitationModelsManifest = {
    schemaVersion: 1,
    defaultTier: 'full',
    tierSelection: {fullTierMinRamBytes: 5_500_000_000},
    models: [FULL_V5, v51Full, v6Full, LITE_V5, VERIFIER_V5],
  };

  it('keeps v5 binaries on v5.1.0 while ignoring v6.0.0 entries requiring newer runtime', () => {
    expect(isModelCompatible(v6Full, V5_ENV)).toBe(false);
    expect(isModelCompatible(v51Full, V5_ENV)).toBe(true);

    const v5Picked = selectLatestCompatibleModel(
      multiManifest.models,
      'full',
      V5_ENV,
    );
    expect(v5Picked?.version).toBe('5.1.0');

    const v6Picked = selectLatestCompatibleModel(
      multiManifest.models,
      'full',
      V6_ENV,
    );
    expect(v6Picked?.id).toBe('tilawa-v6-full');
    expect(v6Picked?.version).toBe('6.0.0');
  });

  it('skips quarantined versions and falls back to the previous compatible version', () => {
    const quarantined = new Set([quarantineKey(v51Full.id, v51Full.version)]);
    const plan = resolveDeviceModelPlan(multiManifest, {
      totalMemoryBytes: 8_000_000_000,
      env: V5_ENV,
      quarantined,
    });
    expect(plan.acoustic.version).toBe('5.0.0');
  });

  it('selects full vs lite tier by RAM threshold', () => {
    const fullPlan = resolveDeviceModelPlan(multiManifest, {
      totalMemoryBytes: 6_000_000_000,
      env: V5_ENV,
    });
    expect(fullPlan.tier).toBe('full');
    expect(fullPlan.acoustic.version).toBe('5.1.0');

    const litePlan = resolveDeviceModelPlan(multiManifest, {
      totalMemoryBytes: 4_000_000_000,
      env: V5_ENV,
    });
    expect(litePlan.tier).toBe('lite');
    expect(litePlan.acoustic.id).toBe('tilawa-v5-lite');
  });

  it('computes exact delta downloadBytes reusing unchanged ref-v3.json and verifier', () => {
    const plan = resolveDeviceModelPlan(multiManifest, {
      totalMemoryBytes: 8_000_000_000,
      env: V5_ENV,
    });
    const update = detectModelUpdate(makeInstalledV5('full'), plan);
    expect(update).not.toBeNull();
    expect(update?.installedVersion).toBe('5.0.0');
    expect(update?.targetVersion).toBe('5.1.0');
    // Reuses ref-v3.json (8.5 MB) and verifier (2.3 MB) — only downloads acoustic (67 MB)!
    expect(update?.downloadBytes).toBe(67_000_000);
    expect(update?.downloadMb).toBe(67);
    expect(localizedReleaseNote(update?.releaseNotes, 'ar-SA')).toBe(
      'تحسين الدقة وتقليل التنبيهات غير الصحيحة.',
    );
    expect(localizedReleaseNote(update?.releaseNotes, 'fr')).toBe(
      'Improved surah-edge accuracy and reduced false flags.',
    );
  });

  it('reports only 2.3 MB delta for a verifier-only update', () => {
    const verifierV51: RecitationModelEntry = {
      ...VERIFIER_V5,
      version: '5.1.0',
      files: [
        {
          ...VERIFIER_V5.files[0],
          sha256: 'd'.repeat(64),
          sizeBytes: 2_310_000,
        },
      ],
      totalSizeBytes: 2_310_000,
    };
    const verifierOnlyManifest: RecitationModelsManifest = {
      ...BUNDLED_RECITATION_MANIFEST,
      models: [FULL_V5, LITE_V5, VERIFIER_V5, verifierV51],
    };
    const plan = resolveDeviceModelPlan(verifierOnlyManifest, {
      totalMemoryBytes: 8_000_000_000,
      env: V5_ENV,
    });
    const update = detectModelUpdate(makeInstalledV5('full'), plan);
    expect(update?.targetVersion).toBe('5.1.0');
    expect(update?.downloadBytes).toBe(2_310_000);
    expect(update?.downloadMb).toBe(2);
  });

  it('returns null when nothing is installed or already on the latest compatible version', () => {
    const bundledPlan = resolveDeviceModelPlan(BUNDLED_RECITATION_MANIFEST, {
      totalMemoryBytes: 8_000_000_000,
      env: V5_ENV,
    });
    expect(detectModelUpdate(null, bundledPlan)).toBeNull();
    expect(detectModelUpdate(makeInstalledV5('full'), bundledPlan)).toBeNull();
  });
});
