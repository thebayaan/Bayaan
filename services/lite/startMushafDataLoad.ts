// @ai Qariah (Lite mode, step 1) — start the Mushaf data load on demand.
//
// Required when a load starts, not at import: the Mushaf service pulls in
// Skia, which does not belong on the Lite boot path. Callers: the route hook
// (hooks/useLiteOnDemandData.ts) and the player's "Show text" button.
export function startMushafDataLoad(): void {
  const {mushafPreloadService} =
    require('@/services/mushaf/MushafPreloadService') as typeof import('@/services/mushaf/MushafPreloadService');
  mushafPreloadService.initialize().catch(() => undefined);
}
