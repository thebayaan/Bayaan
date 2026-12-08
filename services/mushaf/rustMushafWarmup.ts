import {Dimensions, Platform} from 'react-native';
import {
  BayaanCore,
  isBayaanCoreAvailable,
  resolveRustMushafScript,
} from '@/modules/bayaan-core';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {useThemeStore} from '@/store/themeStore';
import {mushafSessionStore} from '@/services/mushaf/MushafSessionStore';
import {getMushafLayout} from '@/components/mushaf/constants';
import {PAGE_WIDTH, MARGIN, FONTSIZE} from '@/services/mushaf/QuranTextService';

let warmupPromise: Promise<void> | null = null;

/** True on iOS when the compiled Rust + CoreGraphics BayaanCore module is available. */
export function isRustMushafEnabled(): boolean {
  return Platform.OS === 'ios' && isBayaanCoreAvailable();
}

/**
 * Starts background warmup of the Rust `BayaanEngine`, CoreText fonts, and
 * priority Mushaf pages (Page 1 Al-Fatihah, Page 2, and `lastReadPage` ± 1)
 * into the 16-page native LRU cache.
 *
 * Idempotent: safe to call from `app/_layout.tsx` and `MushafPreloadService`
 * without duplicating native work. Never blocks splash or JS thread.
 */
export function warmupRustMushafEngine(): Promise<void> {
  if (!isRustMushafEnabled()) return Promise.resolve();
  if (warmupPromise) return warmupPromise;

  warmupPromise = (async () => {
    try {
      // Wait briefly for persisted mushaf settings so we pre-warm the user's
      // actual saved rewayah/script/tajweed instead of defaults.
      const persist = useMushafSettingsStore.persist;
      if (!persist.hasHydrated()) {
        await new Promise<void>(resolve => {
          const timer = setTimeout(resolve, 400);
          const unsub = persist.onFinishHydration(() => {
            clearTimeout(timer);
            unsub();
            resolve();
          });
        });
      }

      const settings = useMushafSettingsStore.getState();
      const script = resolveRustMushafScript(
        settings.mushafRenderer,
        settings.uthmaniFont,
      );
      const rewayah = settings.rewayah || 'hafs';
      const tajweedEnabled = settings.showTajweed && rewayah === 'hafs';

      // Match the exact darkMode / metrics that RustMushafPage & BayaanMushafPageExpoView compute
      const darkMode = useThemeStore.getState().theme.isDarkMode;

      const win = Dimensions.get('window');
      const isTablet = Math.min(win.width, win.height) >= 600;
      const layout = getMushafLayout({
        width: win.width,
        height: win.height,
        isTablet,
      });
      const scale = layout.contentWidth / PAGE_WIDTH;
      const dkMargin = MARGIN * scale;
      const lineWidthPx = Math.max(100, layout.contentWidth - 2 * dkMargin);
      const fontSizePx = Math.max(12, FONTSIZE * scale * 0.9);

      const lastPage = mushafSessionStore.getLastReadPage();
      const pagesToPrewarm = [1, 2];
      if (lastPage && lastPage >= 1 && lastPage <= 604) {
        if (!pagesToPrewarm.includes(lastPage)) pagesToPrewarm.push(lastPage);
        if (lastPage + 1 <= 604 && !pagesToPrewarm.includes(lastPage + 1)) {
          pagesToPrewarm.push(lastPage + 1);
        }
      }

      await BayaanCore.warmupMushaf(
        pagesToPrewarm,
        script,
        rewayah,
        lineWidthPx,
        fontSizePx,
        darkMode,
        tajweedEnabled,
      );
    } catch (error) {
      console.warn('[RustMushafWarmup] Warmup failed:', error);
    }
  })();

  return warmupPromise;
}
