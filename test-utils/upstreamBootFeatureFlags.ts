/**
 * Qariah-only test helper: Qariah's own flags with the boot levers OFF.
 *
 * Upstream has no such levers, so with them off (and upstream's values for
 * upstream's flags, test-utils/upstreamFeatureFlags.ts) AppInitializer
 * registers and runs upstream's full service list (services/qariahInitConfig.ts
 * applies no skip). Upstream's boot suite
 * services/__tests__/AppInitializer.characterization.test.ts runs with both:
 *
 *   jest.mock('@/config/featureFlags', () =>
 *     jest.requireActual('@/test-utils/upstreamFeatureFlags'),
 *   );
 *   jest.mock('@/config/qariahFeatureFlags', () =>
 *     jest.requireActual('@/test-utils/upstreamBootFeatureFlags'),
 *   );
 *
 * Qariah's own boot (the shipping flags) is pinned by
 * services/__tests__/appBoot.qariah.characterization.test.ts (TECH_DEBT #253).
 */
type FlagsModule = typeof import('@/config/qariahFeatureFlags');
type Flag = keyof FlagsModule['qariahFeatureFlags'];

const actual = jest.requireActual<FlagsModule>('@/config/qariahFeatureFlags');

/** The Qariah-only flags that change the AppInitializer service list. */
const QARIAH_BOOT_LEVERS: readonly Flag[] = [
  'deferMushafPreload',
  'deferNonCriticalBootServices',
  'lazyOpenFeatureDbs',
];

export const qariahFeatureFlags: Record<Flag, boolean> = {
  ...actual.qariahFeatureFlags,
  ...Object.fromEntries(QARIAH_BOOT_LEVERS.map(flag => [flag, false])),
};

export function isQariahFeatureEnabled(flag: Flag): boolean {
  return qariahFeatureFlags[flag];
}
