// @ai Qariah (Lite mode, step 1) — start the Mushaf data load on demand.
//
// Required when a load starts, not at import: the Mushaf service pulls in
// Skia, which does not belong on the Lite boot path. Callers: the route hook
// (hooks/useLiteOnDemandData.ts), the player's "Show text" button, and the
// Lite boot step for a phone that reads the Mushaf (services/qariahBoot.ts).
// It loads what the full boot loads after the splash: the Mushaf data and the
// DigitalKhatt fonts for React Native text.
import {markMushafUsed} from '@/services/lite/liteMode';

/** `opened` is false when the boot starts the load, not a Mushaf screen. */
export function startMushafDataLoad(opened: boolean = true): void {
  if (opened) markMushafUsed();
  const {mushafPreloadService} =
    require('@/services/mushaf/MushafPreloadService') as typeof import('@/services/mushaf/MushafPreloadService');
  const Font = require('expo-font') as typeof import('expo-font');
  Promise.all([
    mushafPreloadService.initialize(),
    Font.loadAsync({
      DigitalKhattV1: require('@/data/mushaf/legacy/DigitalKhattQuranicV1.otf'),
      DigitalKhattV2: require('@/data/mushaf/digitalkhatt/DigitalKhattFont.otf'),
    }),
  ]).catch(() => undefined);
}
